"""Tests for the copies on the second drive and on the Mac: local folders and `sh` stand in for HomeBox and ssh."""
import calendar
import hashlib
import importlib.util
import io
import json
import os
import pathlib
import plistlib
import shutil
import tempfile
import time
import unittest
from contextlib import redirect_stderr, redirect_stdout
from unittest.mock import patch

spec = importlib.util.spec_from_file_location('fetch_backup', pathlib.Path(__file__).with_name('fetch-backup.py'))
fetch_backup = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fetch_backup)

HOUR, DAY = 3600, 86400
NOW = calendar.timegm((2026, 3, 20, 12, 0, 0))
name_at = lambda at: time.strftime('theater-%Y%m%dT%H%M%SZ.tar.gz.age', time.gmtime(at))
names = fetch_backup.copies

class Case(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory(); self.addCleanup(folder.cleanup)
        self.drive, self.data, self.mac = (pathlib.Path(folder.name) / name for name in ['Platte eins', 'daten/backup', 'kopien'])
        self.sealed = self.data / 'sealed'
        self.drive.mkdir(); self.sealed.mkdir(parents=True); (self.drive / fetch_backup.MARKER).touch()
        self.env = {'THEATER_SSH_HOST': 'example', 'THEATER_SSH_KEY': '/key', 'THEATER_BACKUP_DRIVE': str(self.drive), 'THEATER_BACKUP_DATA': str(self.data), 'THEATER_BACKUP_COPIES': str(self.mac)}

    def backup(self, at, folder=None, data=b'verschluesselt' * 100000, sha256=None, size=None):
        name, folder = name_at(at), folder or self.sealed
        (folder / name).write_bytes(data)
        (folder / f'{name}.sha256').write_text(f'{sha256 or hashlib.sha256(data).hexdigest()}  {name}\n# {size or len(data)} bytes\n')
        return name

    def run_script(self, now=NOW, args=(), ssh=('sh', '-c')):
        """Exit code, output and the notifications shown."""
        output = io.StringIO()
        with patch('sys.argv', ['fetch-backup.py', *args]), patch.dict(os.environ, self.env), patch.object(fetch_backup, 'transport', return_value=list(ssh)) as self.ssh, patch.object(fetch_backup, 'PAUSE', 0), \
                patch.object(fetch_backup, 'notify') as notify, redirect_stdout(output), redirect_stderr(output):
            code = fetch_backup.main(lambda: now)
        return code, output.getvalue(), [call.args[0] for call in notify.call_args_list]

    def listing(self, folder): return sorted(p.name for p in folder.iterdir() if p.name != fetch_backup.MARKER)

class DriveTests(Case):
    """HomeBox: from the server's data folder to the second drive."""
    def run_script(self, now=NOW, ssh=('sh', '-c')): return super().run_script(now, ['--drive'], ssh)

    def confirmation(self):
        path = self.data / 'copied.json'
        return json.loads(path.read_text()) if path.exists() else None

    def test_copies_the_newest_backup_and_confirms_it(self):
        self.backup(NOW - 2 * HOUR); name = self.backup(NOW - 600)
        (self.sealed / f'{name_at(NOW)}.partial').write_bytes(b'unfertig')
        code, output, notes = self.run_script()
        self.assertEqual((code, notes), (0, [])); self.assertIn(name, output)
        self.assertEqual(self.listing(self.drive), [name, f'{name}.sha256'])
        for file in self.listing(self.drive):
            self.assertEqual((self.drive / file).read_bytes(), (self.sealed / file).read_bytes())
            self.assertEqual((self.drive / file).stat().st_mode & 0o777, 0o600)
        self.assertEqual(self.confirmation(), {'name': name, 'at': '2026-03-20T12:00:00Z'})
        # Nothing new: no second copy, but the confirmation is renewed.
        self.assertEqual(self.run_script(NOW + 900), (0, '', []))
        self.assertEqual(self.confirmation(), {'name': name, 'at': '2026-03-20T12:15:00Z'})
        self.assertEqual(self.listing(self.data), ['copied.json', 'sealed'])
        # A copy that lost its end is no copy.
        (self.drive / name).write_bytes(b'kurz'); self.run_script(NOW + 1800)
        self.assertEqual((self.drive / name).read_bytes(), (self.sealed / name).read_bytes())

    def test_without_the_drive_or_its_marker_nothing_is_touched(self):
        self.backup(NOW - 600); old = [self.backup(NOW - days * DAY, self.drive) for days in (40, 50)]
        (self.drive / fetch_backup.MARKER).unlink(); before = self.listing(self.drive)
        code, output, _ = self.run_script()
        self.assertEqual(code, 1); self.assertIn('nicht eingehängt', output)
        self.assertEqual(self.listing(self.drive), before); self.assertEqual(len(old), 2)
        shutil.rmtree(self.drive)
        self.assertEqual(self.run_script()[0], 1)
        self.assertFalse(self.drive.exists()); self.assertIsNone(self.confirmation())

    def test_a_full_drive_keeps_the_old_copies_and_is_not_confirmed(self):
        old = self.backup(NOW - DAY); self.run_script(NOW - DAY + 60); before = self.confirmation()
        self.backup(NOW - 600)
        usage = shutil.disk_usage(self.drive)._replace(free=fetch_backup.RESERVE)
        with patch.object(fetch_backup.shutil, 'disk_usage', return_value=usage):
            code, output, _ = self.run_script()
        self.assertEqual(code, 1); self.assertIn('nicht genug Platz', output)
        # Or it only turns out while writing.
        with patch.object(fetch_backup.os, 'fsync', side_effect=OSError(28, 'No space left on device')):
            code, output, _ = self.run_script()
        self.assertEqual(code, 1); self.assertIn('No space left', output)
        self.assertEqual(self.listing(self.drive), [old, f'{old}.sha256']); self.assertEqual(self.confirmation(), before)

    def test_a_damaged_backup_never_gets_a_name(self):
        for damage in [{'sha256': '0' * 64}, {'size': 5}, {'size': 9999999}]:
            with self.subTest(damage):
                self.backup(NOW - 600, **damage)
                code, output, _ = self.run_script()
                self.assertEqual(code, 1); self.assertIn('Prüfsumme stimmt nicht', output)
                self.assertEqual(self.listing(self.drive), []); self.assertIsNone(self.confirmation())
        name = name_at(NOW - 600)
        for text in ['', 'unlesbar', f'{"0" * 64}  ../{name}\n# 5 bytes\n']:
            (self.sealed / f'{name}.sha256').write_text(text)
            self.assertIn('lesbarer Prüfsumme', self.run_script()[1])

    def test_an_interrupted_copy_is_cleared_away_and_repeated(self):
        name, dead = self.backup(NOW - 600), name_at(NOW - 5 * HOUR)
        for file in [f'{name}.partial', f'{name}.sha256', f'{name}.sha256.partial', f'{dead}.partial', f'{dead}.sha256']:
            (self.drive / file).write_bytes(b'x')
        self.assertEqual(self.run_script()[0], 0)
        self.assertEqual(self.listing(self.drive), [name, f'{name}.sha256'])
        # Killed in the middle, the finished name does not exist.
        later = self.backup(NOW)
        self.assertEqual(self.run_script(NOW + 60, ['sh', '-c', 'case "$1" in for*) eval "$1";; *) eval "$1" | head -c 300000; kill -9 $$;; esac', 'sh'])[0], 1)
        self.assertNotIn(later, self.listing(self.drive)); self.assertEqual(self.confirmation()['name'], name)

    def test_keeps_48_hourly_and_30_daily_copies_and_none_beyond_34_days(self):
        now = NOW + 1800
        hours = [name_at(now - i * HOUR) for i in range(24 * 60)]
        for name in hours: (self.drive / name).touch()
        fetch_backup.prune(self.drive, now, fetch_backup.KEEP_HOURLY)
        left = names(self.drive)
        self.assertEqual(left[:48], hours[:48]); self.assertEqual(len(left), 48 + 27)
        self.assertEqual(len({name[:16] for name in left}), 30)
        self.assertTrue(all('T233000Z' in name for name in left[48:]), 'the last copy of each day')
        # Rarely changed: thirty daily copies would reach back further than allowed.
        for name in left: (self.drive / name).unlink()
        rare = [name_at(now - i * 2 * DAY) for i in range(30)]
        for name in rare: (self.drive / name).touch()
        fetch_backup.prune(self.drive, now, fetch_backup.KEEP_HOURLY)
        self.assertEqual(names(self.drive), rare[:18])
        fetch_backup.prune(self.drive, now + 400 * DAY, fetch_backup.KEEP_HOURLY)
        self.assertEqual(names(self.drive), rare[:1])

    def test_only_our_own_files_are_ever_deleted(self):
        old, newest = self.backup(NOW - 90 * DAY, self.drive), self.backup(NOW - 600)
        foreign = ['Urlaub.jpg', f'{old}.txt', f'kopie-{old}', 'theater-alt.sqlite', 'theater-alt.partial', 'theater-20200101T000000Z-media.tar.gz']
        for name in foreign: (self.drive / name).write_bytes(b'x')
        self.run_script()
        self.assertEqual(self.listing(self.drive), sorted([newest, f'{newest}.sha256', *foreign]))

    def test_old_copies_go_even_if_there_is_nothing_to_copy(self):
        kept = self.backup(NOW - 40 * DAY, self.drive); self.backup(NOW - 41 * DAY, self.drive)
        self.assertEqual(self.run_script()[0], 1)
        self.assertEqual(names(self.drive), [kept]); self.assertIsNone(self.confirmation())

    def test_the_systemd_units_fit_the_script(self):
        folder = fetch_backup.ROOT / 'deploy/homebox'
        service, timer = (folder / 'theater-backup.service').read_text(), (folder / 'theater-backup.timer').read_text()
        self.assertIn('fetch-backup.py --drive\n', service); self.assertIn('Environment=THEATER_BACKUP_DATA=%h/', service)
        self.assertIn('Unit=theater-backup.service\n', timer)
        remote = json.loads((fetch_backup.ROOT / 'config/dokploy.json').read_text())['remotePath']
        self.assertIn(f"THEATER_BACKUP_DATA=%h/{remote.split('/', 3)[3]}/data/backup\n", service)
        with patch.object(fetch_backup, 'ROOT', self.mac):  # Installed, without the repository.
            s = fetch_backup.settings(True, {'THEATER_BACKUP_DATA': '/data/backup'})
            self.assertEqual((s['sources'], str(s['copies'])), (['/data/backup/sealed'], fetch_backup.DRIVE)); self.assertEqual(fetch_backup.transport(s), ['sh', '-c'])
            with self.assertRaisesRegex(RuntimeError, 'data'): fetch_backup.settings(True, {})

class MacTests(Case):
    """The Mac: over SSH, from the drive or else from the data folder."""
    def test_copies_the_newest_backup_once_a_day(self):
        self.backup(NOW - 2 * DAY, self.drive); name = self.backup(NOW - 600, self.drive)
        self.assertEqual(self.run_script()[::2], (0, []))
        self.assertEqual(self.listing(self.mac), [name, f'{name}.sha256'])
        self.assertEqual((self.mac / name).read_bytes(), (self.drive / name).read_bytes())
        self.assertEqual((self.mac / name).stat().st_mode & 0o777, 0o600); self.assertEqual(self.mac.stat().st_mode & 0o777, 0o700)
        later = self.backup(NOW + 13 * HOUR, self.drive)
        self.assertEqual(self.run_script(NOW + 13 * HOUR + 60), (0, '', []))
        self.ssh.assert_not_called()
        self.run_script(NOW + DAY)
        self.assertEqual(names(self.mac), [later, name])

    def test_takes_it_from_the_drive_and_without_it_from_the_data_folder(self):
        data = b'von der Platte' * 100; name = self.backup(NOW - 600, self.drive, data); self.backup(NOW - 600)
        self.run_script(); self.assertEqual((self.mac / name).read_bytes(), data)
        # Full, broken or gone: the data folder has the newer one.
        for i, spoil in enumerate([lambda: None, lambda: (self.drive / f'{name}.sha256').write_text('x'), lambda: shutil.rmtree(self.drive)], 1):
            spoil(); newer = self.backup(NOW + i * DAY)
            self.assertEqual(self.run_script(NOW + i * DAY + 60)[0], 0)
            self.assertEqual(names(self.mac)[0], newer)

    def test_damaged_copies_never_get_a_name(self):
        self.backup(NOW - 600, sha256='0' * 64)
        code, output, _ = self.run_script()
        self.assertEqual(code, 1); self.assertIn('Prüfsumme stimmt nicht', output); self.assertEqual(names(self.mac), [])

    def test_an_unreachable_server_is_no_error(self):
        self.mac.mkdir(); kept = self.mac / name_at(NOW - 2 * DAY); kept.write_bytes(b'alt')
        code, output, notes = self.run_script(ssh=['sh', '-c', 'exit 255'])
        self.assertEqual((code, notes), (0, [])); self.assertIn('nicht erreichbar', output)
        self.assertEqual(self.ssh.call_count, fetch_backup.ATTEMPTS)
        self.assertTrue(kept.exists())

    def test_a_connection_lost_halfway_leaves_nothing(self):
        self.backup(NOW - 600)
        code, output, _ = self.run_script(ssh=['sh', '-c', 'case "$1" in for*) eval "$1";; *) eval "$1" | head -c 300000; exit 255;; esac', 'sh'])
        self.assertEqual(code, 0); self.assertIn('nicht erreichbar', output)
        self.assertEqual(self.listing(self.mac), ['.letzte-mitteilung'])

    def test_a_server_without_backups_is_an_error(self):
        code, output, notes = self.run_script()
        self.assertEqual(code, 1); self.assertIn('keine Sicherung', output)
        self.assertEqual(notes, ['Auf diesem Mac liegt noch keine Kopie.'])

    def test_thirty_daily_copies_stay_and_the_last_one_always(self):
        self.mac.mkdir()
        old = [name_at(NOW - days * DAY) for days in range(1, 45)]
        for name in old: (self.mac / name).write_bytes(b'x')
        newest = self.backup(NOW - 600)
        self.run_script()
        self.assertEqual(names(self.mac), [newest, *old[:29]])
        # Nothing new for months: the last copy stays, the others go.
        self.run_script(NOW + 90 * DAY, ssh=['sh', '-c', 'exit 255'])
        self.assertEqual(names(self.mac), [newest])

    def test_notifies_after_three_days_and_once_a_day(self):
        self.mac.mkdir(); (self.mac / name_at(NOW)).write_bytes(b'x')
        away = ['sh', '-c', 'exit 255']
        self.assertEqual(self.run_script(NOW + 3 * DAY - 60, ssh=away)[2], [])
        self.assertEqual(self.run_script(NOW + 3 * DAY + 60, ssh=away)[2], ['Die letzte Kopie auf diesem Mac ist 3 Tage alt.'])
        self.assertEqual(self.run_script(NOW + 3 * DAY + 3660, ssh=away)[2], [])
        self.assertEqual(len(self.run_script(NOW + 4 * DAY + 120, ssh=away)[2]), 1)

    def test_settings_come_from_the_environment_or_the_repository(self):
        s = fetch_backup.settings(False, {})
        remote = json.loads((fetch_backup.ROOT / 'config/dokploy.json').read_text())['remotePath']
        self.assertEqual(s['sources'], [fetch_backup.DRIVE, f'{remote}/data/backup/sealed'])
        self.assertFalse(s['key'].startswith('~')); self.assertEqual(fetch_backup.transport(s)[0], 'ssh')
        self.assertEqual(fetch_backup.settings(False, self.env)['host'], 'example')
        with patch.object(fetch_backup, 'ROOT', self.sealed), self.assertRaisesRegex(RuntimeError, 'data, host, key'):
            fetch_backup.settings(False, {})

    def test_the_launchd_file_is_complete_and_valid(self):
        output = io.StringIO()
        with patch('sys.argv', ['fetch-backup.py', '--print-agent']), patch.dict(os.environ, {**self.env, 'THEATER_SSH_HOST': 'a&b@example'}), redirect_stdout(output):
            self.assertEqual(fetch_backup.main(), 0)
        agent = plistlib.loads(output.getvalue().encode())
        self.assertEqual(agent['EnvironmentVariables'], {**self.env, 'THEATER_SSH_HOST': 'a&b@example'})
        self.assertNotIn('@HOME@', output.getvalue()); self.assertEqual(agent['StartCalendarInterval'], {'Minute': 17})
        self.assertFalse(self.mac.exists())

if __name__ == '__main__':
    unittest.main()

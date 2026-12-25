"""Offline regression tests for deployment portability; never touch production."""
import json
import os
import pathlib
import tempfile
import unittest
from unittest.mock import patch
import deploy

class DeploymentPortabilityTests(unittest.TestCase):
    def test_explicit_environment_credential_on_linux(self):
        with patch.dict(os.environ, {'DOKPLOY_API_KEY': 'test-value'}, clear=True):
            self.assertEqual(deploy.api_key(), 'test-value')

    def test_explicit_private_credential_file(self):
        with tempfile.TemporaryDirectory() as folder:
            path = pathlib.Path(folder) / 'key'
            path.write_text('test-file-value\n')
            path.chmod(0o600)
            with patch.dict(os.environ, {'DOKPLOY_API_KEY_FILE': str(path)}, clear=True):
                self.assertEqual(deploy.api_key(), 'test-file-value')

    def test_insecure_credential_file_is_rejected(self):
        with tempfile.TemporaryDirectory() as folder:
            path = pathlib.Path(folder) / 'key'
            path.write_text('not-a-real-secret')
            path.chmod(0o644)
            with patch.dict(os.environ, {'DOKPLOY_API_KEY_FILE': str(path)}, clear=True):
                with self.assertRaisesRegex(RuntimeError, 'private file'):
                    deploy.api_key()

    def test_mac_keychain_fallback_is_preserved(self):
        with patch.dict(os.environ, {}, clear=True), patch('sys.platform', 'darwin'), patch.object(deploy.subprocess, 'check_output', return_value='test-keychain\n') as command:
            self.assertEqual(deploy.api_key(), 'test-keychain')
            self.assertEqual(command.call_args.args[0][0], 'security')

    def test_missing_linux_credential_fails_closed(self):
        with patch.dict(os.environ, {}, clear=True), patch('sys.platform', 'linux'):
            with self.assertRaisesRegex(RuntimeError, 'Set DOKPLOY'):
                deploy.api_key()

    def test_backup_failure_prevents_build_and_deployment(self):
        with patch('sys.argv', ['deploy.py']), patch.object(deploy, 'run', side_effect=RuntimeError('backup failed')) as run:
            with self.assertRaisesRegex(RuntimeError, 'backup failed'):
                deploy.main()
        self.assertEqual(run.call_count, 1)
        self.assertEqual(pathlib.Path(run.call_args.args[0][1]).name, 'backup.py')

    def test_outdated_card_pictures_stop_a_local_build(self):
        steps = [None, RuntimeError('out of date')]
        with patch('sys.argv', ['deploy.py']), patch.object(deploy, 'run', side_effect=steps) as run:
            with self.assertRaisesRegex(RuntimeError, 'out of date'):
                deploy.main()
        self.assertEqual(run.call_count, 2)
        self.assertEqual(run.call_args.args[0][1:], ['tool/optimize-sprites.py', '--check'])

    def test_a_ci_build_is_not_checked_again(self):
        steps = [None, RuntimeError('stop here')]
        with patch('sys.argv', ['deploy.py', '--skip-build']), patch.object(deploy, 'run', side_effect=steps) as run:
            with self.assertRaisesRegex(RuntimeError, 'stop here'):
                deploy.main()
        self.assertEqual(run.call_args.args[0], ['node', 'tool/version-web.mjs'])

    def test_local_transport_requires_explicit_opt_in(self):
        config = {'sshKey': '~/.ssh/example', 'sshHost': 'homebox'}
        with patch.dict(os.environ, {}, clear=True):
            self.assertEqual(deploy.host_transport(config)[0], 'ssh')
        with patch.dict(os.environ, {'THEATER_DEPLOY_LOCAL': '1'}, clear=True):
            self.assertEqual(deploy.host_transport(config), ['sh', '-c'])

    def test_dokploy_transport_requires_explicit_opt_in(self):
        with patch.dict(os.environ, {'THEATER_DEPLOY_TRANSPORT': 'dokploy'}, clear=True):
            command = deploy.host_transport({})
            self.assertEqual(command[0], 'node')
            self.assertEqual(pathlib.Path(command[1]).name, 'dokploy-transport.mjs')
        with patch.dict(os.environ, {'THEATER_DEPLOY_TRANSPORT': 'unknown'}, clear=True):
            with self.assertRaisesRegex(RuntimeError, 'must be ssh or dokploy'):
                deploy.host_transport({})

class BackupTests(unittest.TestCase):
    """What the backup section of config/dokploy.json makes of the Compose file."""
    ON = {'ageRecipient': 'age1' + 'q' * 58, 'alertEmail': 'admin@example.com'}

    def compose(self, backup):
        """Runs main() offline and returns the Compose file."""
        config = json.loads((pathlib.Path(__file__).parents[1] / 'config/dokploy.json').read_text())
        config.pop('backup')
        if backup is not None: config['backup'] = backup
        sent = {}
        def api(path, payload=None):
            if path == 'compose.update': sent['compose'] = payload['composeFile']
            return {'domains': [{'host': h} for h in [config['host'], *config['additionalHosts']]]}
        with tempfile.TemporaryDirectory() as folder:
            root = pathlib.Path(folder)
            for name in ['Dockerfile', 'server/package.json', 'server/package-lock.json', 'server/src/index.mjs', *(f'server/scripts/{s}.mjs' for s in ['bootstrap-admin', 'import-website-team', 'perf-report', 'backup-restore'])]:
                (root / name).parent.mkdir(parents=True, exist_ok=True); (root / name).write_text(name)
            (root / 'build/web').mkdir(parents=True); (root / 'build/web/firebase-web-config.js').write_text(config['firebaseProjectId'])
            (root / 'dokploy.json').write_text(json.dumps(config))
            with patch('sys.argv', ['deploy.py', '--skip-build']), patch.object(deploy, 'ROOT', root), patch.object(deploy, 'CFG', root / 'dokploy.json'), patch.object(deploy, 'run') as self.run, patch.object(deploy, 'api', side_effect=api), patch('builtins.print'), \
                    patch.dict(os.environ, {'THEATER_DEPLOY_LOCAL': '1'}):
                deploy.main()
        return sent['compose']

    def test_without_a_key_the_compose_file_stays_the_same(self):
        committed = json.loads((pathlib.Path(__file__).parents[1] / 'config/dokploy.json').read_text())['backup']
        without = self.compose(None)
        self.assertNotIn('BACKUP', without); self.assertNotIn('BOOTSTRAP', without)
        for off in [{}, {'ageRecipient': '', 'alertEmail': ''}, {**self.ON, 'ageRecipient': ''}]:
            self.assertEqual(self.compose(off), without)
        if not committed['ageRecipient']:
            self.assertEqual(self.compose(committed), without)

    def test_a_key_adds_two_settings_and_no_volume(self):
        without, compose = self.compose(None), self.compose(self.ON)
        added = [line.strip() for line in compose.splitlines() if line not in without.splitlines()]
        self.assertEqual(added, [f"BACKUP_AGE_RECIPIENT: {self.ON['ageRecipient']}", 'BOOTSTRAP_ADMIN_EMAIL: "admin@example.com"'])
        self.assertLess(compose.index('BOOTSTRAP_ADMIN_EMAIL'), compose.index('    volumes:'))
        self.assertNotIn('/mnt', compose)

    def test_a_wrong_section_is_refused_before_anything_runs(self):
        for key, values in {'ageRecipient': ['AGE-SECRET-KEY-1ABC', 'age1x\n      X: y'], 'alertEmail': ['', None]}.items():
            for value in values:
                with self.subTest(key=key, value=value), self.assertRaisesRegex(RuntimeError, key):
                    self.compose({**self.ON, key: value})
                self.run.assert_not_called()

if __name__ == '__main__':
    unittest.main()

#!/usr/bin/env python3
"""Copy the newest encrypted server backup to where a broken HomeBox disk cannot reach it.

With --drive on HomeBox, from the server's data folder to the second drive, every few minutes
(deploy/homebox/theater-backup.timer); a small file then tells the server that the copy has arrived.
Without it on the Mac, over SSH, once a day (deploy/mac/); the server knows nothing of the Mac.
A copy gets its name only after size and SHA-256 match the checksum file beside the backup. Standard
library only, for the Python that macOS brings.
"""
import argparse, calendar, hashlib, json, os, pathlib, re, shlex, shutil, subprocess, sys, time, xml.sax.saxutils

ROOT = pathlib.Path(__file__).resolve().parents[1]
NAME = re.compile(r'theater-(\d{8}T\d{6}Z)\.tar\.gz\.age')
CHECKSUM = re.compile(r'([0-9a-f]{64})  (theater-\d{8}T\d{6}Z\.tar\.gz\.age)\n# (\d+) bytes\n')
DRIVE = '/mnt/seagate/theater-backups'
MARKER = '.theater-backup'  # Without it the drive is not mounted, and a copy would land on the system disk.
HOUR, DAY = 3600, 86400
FRESH = 20 * HOUR
WARN_AFTER = 3 * DAY
KEEP_HOURLY, KEEP_DAILY = 48, 30
KEEP_DAYS = 34  # No copy may stay longer than 35 days, deleted data would live on in it.
RESERVE = 64 << 20
ATTEMPTS, PAUSE = 3, 20

class Unreachable(Exception):
    """No connection: away from home, asleep, or a VPN has taken over the address. Not an error."""

def settings(drive, env=os.environ):
    """From the environment, else from config/dokploy.json."""
    path = ROOT / 'config/dokploy.json'
    config = json.loads(path.read_text()) if path.is_file() else {}
    values = {'data': env.get('THEATER_BACKUP_DATA') or config.get('remotePath') and f"{config['remotePath']}/data/backup"}
    if not drive:
        values.update(host=env.get('THEATER_SSH_HOST') or config.get('sshHost'), key=env.get('THEATER_SSH_KEY') or config.get('sshKey'))
    missing = [name for name, value in values.items() if not value]
    if missing:
        raise RuntimeError('Einstellungen fehlen: ' + ', '.join(missing))
    values['drive'] = env.get('THEATER_BACKUP_DRIVE') or DRIVE
    sealed = f"{values['data']}/sealed"
    if drive:
        return {**values, 'sources': [sealed], 'copies': pathlib.Path(values['drive'])}
    values['key'] = str(pathlib.Path(values['key']).expanduser())
    # The newest of both, so a missing or full drive does not stop the Mac as well.
    return {**values, 'sources': [values['drive'], sealed], 'copies': pathlib.Path(env.get('THEATER_BACKUP_COPIES') or '~/Theater-Sicherungen').expanduser()}

def transport(s):
    """What runs a shell command where the backups are."""
    if 'host' not in s:
        return ['sh', '-c']
    # An unknown host key ends the connection: behind a VPN the address may be somebody else's computer.
    return ['ssh', '-i', s['key'], '-o', 'IdentitiesOnly=yes', '-o', 'BatchMode=yes', '-o', 'StrictHostKeyChecking=yes', '-o', 'ConnectTimeout=10', '-o', 'ServerAliveInterval=15', '-o', 'ServerAliveCountMax=4', s['host']]

def finish(process, what):
    if process.returncode == 255:  # ssh itself failed, not the command.
        raise Unreachable()
    if process.returncode:
        raise RuntimeError(what)

def newest(s):
    """The newest backup at the source: name, folder and its checksum file."""
    one = r'''cat "$f/$(ls "$f" | grep -E '^theater-[0-9]{8}T[0-9]{6}Z[.]tar[.]gz[.]age$' | tail -n 1).sha256"; echo ='''
    command = f"for f in {' '.join(map(shlex.quote, s['sources']))}; do {one}; done 2>/dev/null"
    for attempt in range(ATTEMPTS):
        # After waking up, the network takes a moment. And macOS only asks for access to the local
        # network if the program is still running after the first refusal (Apple TN3179).
        if attempt:
            time.sleep(PAUSE)
        result = subprocess.run(transport(s) + [command], stdout=subprocess.PIPE, text=True, timeout=300)
        if result.returncode != 255:
            break
    finish(result, 'Der Ordner mit den Sicherungen ließ sich nicht lesen.')
    found = [(match[2], folder, match) for folder, text in zip(s['sources'], result.stdout.split('=\n')) if (match := CHECKSUM.fullmatch(text))]
    if not found:
        raise RuntimeError('Auf der HomeBox liegt keine Sicherung mit lesbarer Prüfsumme.')
    return max(found, key=lambda one: one[0])  # The first of equal ones: the drive.

def copies(folder):
    return sorted((p.name for p in folder.iterdir() if NAME.fullmatch(p.name)), reverse=True)

def age(name, now):
    return now - calendar.timegm(time.strptime(NAME.fullmatch(name)[1], '%Y%m%dT%H%M%SZ'))

def fetch(s):
    """Copies the newest backup if it is not here yet. Returns its name and whether it is new."""
    name, source, checksum = newest(s)
    final, partial, size = s['copies'] / name, s['copies'] / f'{name}.partial', int(checksum[3])
    if final.exists() and final.stat().st_size == size:
        return name, False
    if shutil.disk_usage(s['copies']).free < size + RESERVE:
        raise RuntimeError(f"Am Ziel ist nicht genug Platz frei: {s['copies']}")
    digest, received = hashlib.sha256(), 0
    try:
        with open(partial, 'wb') as f:
            with subprocess.Popen(transport(s) + ['cat ' + shlex.quote(f'{source}/{name}')], stdout=subprocess.PIPE) as process:
                while received <= size and (chunk := process.stdout.read(1 << 20)):
                    f.write(chunk); digest.update(chunk); received += len(chunk)
                if received > size:
                    process.kill()
            f.flush(); os.fsync(f.fileno())
        if received <= size:
            finish(process, 'Die Sicherung ließ sich nicht übertragen.')
        if received != size or digest.hexdigest() != checksum[1]:
            raise RuntimeError('Größe oder Prüfsumme stimmt nicht. Die Kopie wurde verworfen.')
        write(s['copies'] / f'{name}.sha256', checksum[0])
        os.rename(partial, final)
        sync(s['copies'])
    finally:
        partial.unlink(missing_ok=True)
    return name, True

def sync(folder):
    """A power cut must not take back the new name."""
    handle = os.open(folder, os.O_RDONLY)
    try:
        os.fsync(handle)
    finally:
        os.close(handle)

def write(path, text):
    """Whole or not at all, and made in the same folder: there it gets the SELinux label that the container may read."""
    temp = path.with_name(path.name + '.partial')
    with open(temp, 'w') as f:
        f.write(text); f.flush(); os.fsync(f.fileno())
    os.rename(temp, path)

def prune(folder, now, hourly):
    """The newest `hourly` copies stay and the last one of each day. The newest one always: an old backup is better than none."""
    days = set()
    for i, name in enumerate(copies(folder)):
        last_of_day = name[:16] not in days
        days.add(name[:16])
        if i and (age(name, now) > KEEP_DAYS * DAY or i >= hourly and not (last_of_day and len(days) <= KEEP_DAILY)):
            (folder / name).unlink()
    # What an interrupted run or a deleted copy left.
    for path in folder.glob('theater-*'):
        base = re.sub(r'(\.sha256)?(\.partial)?$', '', path.name)
        if base != path.name and NAME.fullmatch(base) and (path.name.endswith('.partial') or not (folder / base).exists()):
            path.unlink()

def notify(text):
    subprocess.run(['osascript', '-e', 'on run argv', '-e', 'display notification (item 1 of argv) with title "Theater-App: Datensicherung"', '-e', 'end run', text], check=False)

def warn(folder, now):
    """A notification, at most once a day, if the newest copy is old."""
    names, last = copies(folder), folder / '.letzte-mitteilung'
    days = int(age(names[0], now) // DAY) if names else None
    if names and age(names[0], now) <= WARN_AFTER or last.exists() and now - last.stat().st_mtime < DAY:
        return
    notify(f'Die letzte Kopie auf diesem Mac ist {days} Tage alt.' if names else 'Auf diesem Mac liegt noch keine Kopie.')
    last.touch(); os.utime(last, (now, now))

def agent(s):
    """The launchd template with this Mac's settings filled in."""
    text = (ROOT / 'deploy/mac/de.kolpingtheater.theater-backup.plist').read_text()
    for key, value in {'HOME': pathlib.Path.home(), 'SSH_HOST': s['host'], 'SSH_KEY': s['key'], 'DRIVE': s['drive'], 'DATA': s['data'], 'COPIES': s['copies']}.items():
        text = text.replace(f'@{key}@', xml.sax.saxutils.escape(str(value)))
    return text

def to_drive(s, clock):
    """One round on HomeBox. Every error ends it without a confirmation, and the server reports that after three hours."""
    if not os.path.isfile(s['copies'] / MARKER):
        raise RuntimeError(f"Das zweite Laufwerk ist nicht eingehängt, oder {s['copies']}/{MARKER} fehlt. Nichts geschrieben.")
    try:
        name, new = fetch(s)
    finally:
        prune(s['copies'], clock(), KEEP_HOURLY)
    write(pathlib.Path(s['data']) / 'copied.json', json.dumps({'name': name, 'at': time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime(clock()))}))
    if new:
        print(f'Kopie geprüft und abgelegt: {name}')

def to_mac(s, clock):
    now, date = clock(), time.strftime('%d.%m.%Y %H:%M')
    s['copies'].mkdir(mode=0o700, parents=True, exist_ok=True)
    try:
        names = copies(s['copies'])
        if not names or age(names[0], now) >= FRESH:
            name, new = fetch(s)
            print(date, f'Kopie geprüft und abgelegt: {name}' if new else 'Auf der HomeBox liegt nichts Neueres.')
    except (Unreachable, subprocess.TimeoutExpired):
        print(date, 'HomeBox nicht erreichbar, nächster Versuch später.')
    finally:
        prune(s['copies'], now, 0)
        warn(s['copies'], now)

def main(clock=time.time):
    parser = argparse.ArgumentParser(description='Holt die neueste verschlüsselte Sicherung der Theater-App auf diesen Mac.')
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--drive', action='store_true', help='auf der HomeBox: vom Datenordner des Servers auf das zweite Laufwerk kopieren')
    mode.add_argument('--print-agent', action='store_true', help='nur die fertige launchd-Datei ausgeben, nichts holen')
    args = parser.parse_args()
    os.umask(0o077)
    try:
        s = settings(args.drive)
        if args.print_agent:
            print(agent(s), end='')
        else:
            (to_drive if args.drive else to_mac)(s, clock)
        return 0
    except (RuntimeError, OSError, subprocess.TimeoutExpired) as error:
        print(time.strftime('%d.%m.%Y %H:%M'), error, file=sys.stderr)
        return 1

if __name__ == '__main__':
    sys.exit(main())

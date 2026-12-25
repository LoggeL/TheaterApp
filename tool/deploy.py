#!/usr/bin/env python3
"""Build a web release and deploy its immutable Docker image to the existing Dokploy app.
Secrets stay in macOS Keychain / the server's private bind mount.
"""
import argparse, hashlib, json, pathlib, re, shlex, subprocess, tarfile, os, sys, stat

def api_key():
    """Explicit CI/Linux credentials take precedence over the macOS Keychain."""
    key = os.environ.get('DOKPLOY_API_KEY', '').strip()
    if not key and os.environ.get('DOKPLOY_API_KEY_FILE'):
        path = pathlib.Path(os.environ['DOKPLOY_API_KEY_FILE']).expanduser()
        if not path.is_file() or stat.S_IMODE(path.stat().st_mode) & 0o077:
            raise RuntimeError('DOKPLOY_API_KEY_FILE must be a private file (mode 600 or stricter).')
        key = path.read_text().strip()
    if not key and sys.platform == 'darwin':
        key = subprocess.check_output(['security', 'find-generic-password', '-s', 'dokploy.logge.top API Key', '-w'], text=True).strip()
    if not key or '\n' in key or '\r' in key:
        raise RuntimeError('Set DOKPLOY_API_KEY or DOKPLOY_API_KEY_FILE, or configure macOS Keychain.')
    return key

def host_transport(config):
    """Run on HomeBox only after explicit opt-in; SSH remains the default."""
    if os.environ.get('THEATER_DEPLOY_LOCAL') == '1':
        return ['sh', '-c']
    transport = os.environ.get('THEATER_DEPLOY_TRANSPORT', 'ssh')
    if transport == 'dokploy':
        return ['node', str(pathlib.Path(__file__).with_name('dokploy-transport.mjs'))]
    if transport != 'ssh':
        raise RuntimeError('THEATER_DEPLOY_TRANSPORT must be ssh or dokploy.')
    return ['ssh', '-i', str(pathlib.Path(config['sshKey']).expanduser()), '-o', 'IdentitiesOnly=yes', '-o', 'BatchMode=yes', config['sshHost']]
ROOT = pathlib.Path(__file__).resolve().parents[1]
CFG = ROOT / 'config/dokploy.json'

def run(args, **kw):
    return subprocess.run(args, cwd=ROOT, check=True, **kw)

def api(path, payload=None):
    key = api_key()
    config = 'header = ' + json.dumps('x-api-key: ' + key) + '\n'
    if payload is not None:
        config += 'request = "POST"\nheader = "Content-Type: application/json"\ndata = ' + json.dumps(json.dumps(payload)) + '\n'
    r = run(['curl', '--config', '-', '-sS', '--max-time', '45', '-w', '\n%{http_code}', os.environ.get('DOKPLOY_API_URL', 'https://dokploy.logge.top/api').rstrip('/') + '/' + path], input=config, text=True, capture_output=True)
    body, _, status = r.stdout.rpartition('\n')
    if status != '200':
        raise RuntimeError(f'Dokploy {path}: HTTP {status}')
    return json.loads(body)

def backup_env(c):
    """Switches the server's own backups on (docs/operations.md); empty while there is no key."""
    b = c.get('backup', {})
    if not b.get('ageRecipient'):
        return ''
    if not re.fullmatch(r'age1[0-9a-z]+', b['ageRecipient']):
        raise RuntimeError('backup.ageRecipient must be the public key (age1…).')
    if '@' not in (b.get('alertEmail') or ''):
        raise RuntimeError('backup.alertEmail is missing: nobody would learn that the backups have stopped.')
    return f"      BACKUP_AGE_RECIPIENT: {b['ageRecipient']}\n      BOOTSTRAP_ADMIN_EMAIL: {json.dumps(b['alertEmail'])}\n"

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--skip-build', action='store_true', help='Use the existing production build/web after checking config')
    args = parser.parse_args()
    c = json.loads(CFG.read_text())
    backups = backup_env(c)
    hosts = list(dict.fromkeys([c['host'], *c.get('additionalHosts', [])]))
    # Refuse a rollout if the consistent database + referenced-media backup fails.
    run([sys.executable, 'tool/backup.py'])
    if not args.skip_build:
        # CI checks this for what it builds; a build here has not been through CI.
        run([sys.executable, 'tool/optimize-sprites.py', '--check'])
        run(['node', 'tool/configure.mjs', 'config/production.web.json'])
        # --wasm adds a dart2wasm/skwasm build for Chromium; Safari and Firefox keep dart2js with CanvasKit.
        run(['flutter', 'build', 'web', '--release', '--wasm', '--dart-define-from-file=config/production.web.json', '--pwa-strategy=none'])
    run(['node', 'tool/version-web.mjs'])
    # The SW config must belong to the same production project as the backend.
    if c['firebaseProjectId'] not in (ROOT/'build/web/firebase-web-config.js').read_text():
        raise RuntimeError('build/web contains another Firebase configuration; build the production app first.')
    files = [ROOT/'Dockerfile', ROOT/'server/package.json', ROOT/'server/package-lock.json']
    files += sorted(p for p in (ROOT/'server/src').rglob('*') if p.is_file())
    files += [ROOT/'server/scripts/bootstrap-admin.mjs', ROOT/'server/scripts/import-website-team.mjs', ROOT/'server/scripts/perf-report.mjs', ROOT/'server/scripts/backup-restore.mjs']
    files += sorted(p for p in (ROOT/'build/web').rglob('*') if p.is_file())
    digest = hashlib.sha256()
    for f in files:
        digest.update(str(f.relative_to(ROOT)).encode()); digest.update(f.read_bytes())
    release = digest.hexdigest()[:20]
    artifacts = ROOT/'artifacts'; artifacts.mkdir(exist_ok=True)
    archive = artifacts/f'deploy-{release}.tar.gz'
    with tarfile.open(archive, 'w:gz') as tar:
        for f in files: tar.add(f, arcname=str(f.relative_to(ROOT)), recursive=False)
    ssh = host_transport(c)
    remote = c['remotePath']
    # The optional Dokploy transport runs inside the existing manager container. Its /etc/dokploy
    # mount persists build contexts; the production data/secrets still use their host paths below.
    context_root = '/etc/dokploy/theater-app' if os.environ.get('THEATER_DEPLOY_TRANSPORT') == 'dokploy' and os.environ.get('THEATER_DEPLOY_LOCAL') != '1' else remote
    context = f'{context_root}/releases/{release}'
    command = f'mkdir -p {shlex.quote(context)} && tar xzf - -C {shlex.quote(context)} && docker build --build-arg RELEASE_SHA={release} -t theater-app:{release} {shlex.quote(context)}'
    with archive.open('rb') as stream: run(ssh+[command], stdin=stream)
    email = c.get('email', {})
    email_env = ''
    email_volume = ''
    if email.get('enabled'):
        email_env = f"      RESEND_API_KEY_FILE: /run/secrets/resend-api-key\n      EMAIL_FROM: {json.dumps(email['from'])}\n      EMAIL_REPLY_TO: {json.dumps(email['replyTo'])}\n"
        email_volume = f"      - {remote}/secrets/resend-api-key:/run/secrets/resend-api-key:ro,Z\n"
    passkeys = c.get('passkeys', {})
    passkey_env = ''
    if passkeys.get('enabled'):
        passkey_env = f"      PASSKEY_RP_ID: {json.dumps(passkeys['rpId'])}\n      PASSKEY_WEB_ORIGINS: {json.dumps(','.join(passkeys['webOrigins']))}\n      PASSKEY_ANDROID_SHA256: {json.dumps(','.join(passkeys.get('androidSha256', [])))}\n      PASSKEY_APPLE_APP_ID: {json.dumps(passkeys.get('appleAppId', ''))}\n"
    compose = f'''services:
  theater:
    image: theater-app:{release}
    pull_policy: never
    restart: unless-stopped
    environment:
      NODE_ENV: production
      FIREBASE_PROJECT_ID: {c['firebaseProjectId']}
      GOOGLE_APPLICATION_CREDENTIALS: /run/secrets/firebase-service-account.json
      AUTH_PROVIDERS: password,google.com
      ALLOWED_ORIGINS: {','.join('https://' + host for host in hosts)}
      APP_ORIGIN: https://{c['host']}
      SCRIPT_SERVICE_URL: https://skript.logge.top/
      SCRIPT_CACHE_DIR: /data/mobile-script-cache
      SCRIPT_FOCUS_BRIDGE: 'true'
      SCRIPT_DIRECTOR_PASSWORD_FILE: /run/secrets/script-director-password
      MOBILE_PUSH_ENABLED: 'true'
      PLAY_REVIEW_CONFIG_FILE: /run/secrets/play-review.json
      # Cloudflare sets the real client address; the bot check limits attempts per address.
      CLIENT_IP_HEADER: cf-connecting-ip
{email_env}{passkey_env}{backups}    volumes:
      - {remote}/data:/data:Z
      - {remote}/secrets/firebase-service-account.json:/run/secrets/firebase-service-account.json:ro,Z
      - {remote}/secrets/script-director-password:/run/secrets/script-director-password:ro,Z
      - {remote}/secrets/play-review.json:/run/secrets/play-review.json:ro,Z
{email_volume}    expose:
      - '8787'
    mem_limit: 512m
    cpus: 1.0
'''
    compose_id = c.get('composeId')
    if not compose_id:
        # Recover an interrupted first deployment without creating a duplicate.
        matches = [app for p in api('project.all') for e in p.get('environments', []) if e['environmentId'] == c['environmentId'] for app in e.get('compose', []) if app['name'] == 'Theater-App']
        if len(matches) > 1: raise RuntimeError('Multiple Theater-App services found; inspect Dokploy before proceeding.')
        app = matches[0] if matches else api('compose.create', {'name': 'Theater-App', 'environmentId': c['environmentId'], 'description': 'Flutter Theater-App mit Firebase Auth und persistentem Probenbackend', 'sourceType': 'raw', 'composeType': 'docker-compose', 'composeFile': compose})
        compose_id = c['composeId'] = app['composeId']
        CFG.write_text(json.dumps(c, indent=2)+'\n')
    api('compose.update', {'composeId': compose_id, 'composeFile': compose, 'sourceType': 'raw', 'composeType': 'docker-compose'})
    details = api('compose.one?composeId='+compose_id)
    for host in hosts:
        if not any(d['host'] == host for d in details.get('domains', [])):
            origin_https = host not in c.get('httpOriginHosts', [])
            api('domain.create', {'host': host, 'composeId': compose_id, 'serviceName': 'theater', 'domainType': 'compose', 'path': '/', 'internalPath': '/', 'port': 8787, 'https': origin_https, 'certificateType': 'letsencrypt' if origin_https else 'none', 'stripPath': False})
    api('compose.deploy', {'composeId': compose_id, 'title': 'Theater-App '+release, 'description': 'Geprüfter Flutter-Web-Build mit Firebase Auth'})
    (artifacts/'last-deploy.json').write_text(json.dumps({'release': release, 'composeId': compose_id, 'url': 'https://'+c['host']}, indent=2)+'\n')
    print(f'Deployment started: https://{c["host"]} (release {release}). Verify /api/healthz before reporting completion.')

if __name__ == '__main__': main()

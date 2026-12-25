import test from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, mkdirSync, mkdtempSync, readdirSync, rmSync, unlinkSync, utimesSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { generateX25519Identity, identityToRecipient } from 'age-encryption';
import { backupConfig, backupName, listBackups } from '../src/backup-folder.mjs';
import { BackupSchedule, backupEmail, spawnJob } from '../src/backup-schedule.mjs';
import { createHttpServer } from '../src/http.mjs';
import { Store } from '../src/store.mjs';
import { Theater } from '../src/theater.mjs';

const minute = 60000, hour = 60 * minute, day = 24 * hour, start = Date.UTC(2026, 2, 20, 12);

/** A schedule with a clock to set, a job that only leaves an empty file, and a copier for the second drive. */
function setup(t, { alertTo = 'admin@example.com' } = {}) {
  const root = mkdtempSync(join(tmpdir(), 'theater-schedule-')); t.after(() => rmSync(root, { recursive: true, force: true }));
  t.mock.method(console, 'error', () => {}); t.mock.method(console, 'log', () => {});
  const config = backupConfig({ BACKUP_AGE_RECIPIENT: 'age1x', DATABASE_PATH: join(root, 'theater.sqlite') }), { folder } = config; mkdirSync(folder, { recursive: true });
  const it = { root, folder, config, now: start, runs: [], sent: [], failure: null, extra: {}, drive: true };
  it.confirm = (name = readdirSync(folder).sort().at(-1), at = it.now) => writeFileSync(config.confirmation, JSON.stringify({ name, at: new Date(at).toISOString().replace('.000', '') }));
  it.write = () => { writeFileSync(`${config.database}-wal`, 'x'); utimesSync(`${config.database}-wal`, it.now / 1000, it.now / 1000); };
  writeFileSync(config.database, 'x'); utimesSync(config.database, (start - day) / 1000, (start - day) / 1000);
  const run = async () => { it.runs.push(it.now); if (it.failure) return { error: it.failure }; const name = backupName(it.now); writeFileSync(join(folder, name), ''); return { name, at: it.now, size: 1, missing: 0, ...it.extra }; };
  const email = { configured: true, send: async mail => { if (it.mailFails) throw new Error('down'); it.sent.push(mail); return 'id'; } };
  it.restart = () => { it.schedule = new BackupSchedule({ config, run, clock: () => it.now, email, alertTo, appOrigin: 'https://app.example.com' }); };
  it.restart();
  /** Lets time pass, with a tick every minute and a copy every quarter of an hour. */
  it.pass = async ms => { for (const end = it.now + ms; it.now < end;) { it.now += minute; if (it.drive && it.now % (15 * minute) === 0 && readdirSync(folder).length) it.confirm(); await it.schedule.tick(); } };
  it.subjects = () => it.sent.map(mail => mail.subject);
  return it;
}

test('off unless there is a key', () => {
  assert.equal(backupConfig({}), null); assert.equal(backupConfig({ BACKUP_AGE_RECIPIENT: '', BOOTSTRAP_ADMIN_EMAIL: 'a@example.com' }), null);
  assert.deepEqual(backupConfig({ BACKUP_AGE_RECIPIENT: 'age1x', DATABASE_PATH: '/data/theater.sqlite' }), { recipient: 'age1x', database: '/data/theater.sqlite', media: '/data/media', work: '/data/backup', folder: '/data/backup/sealed', confirmation: '/data/backup/copied.json' });
});

test('hourly after a change, otherwise once a day', async t => {
  const it = setup(t);
  assert.equal(it.schedule.health(), 'pending');
  await it.pass(minute); assert.equal(it.runs.length, 1); assert.equal(it.schedule.health(), 'pending', 'not on the drive yet');
  await it.pass(5 * hour); assert.equal(it.runs.length, 1, 'nothing changed');
  assert.equal(it.schedule.health(), 'ok'); assert.deepEqual(it.sent, []);
  it.write(); await it.pass(hour); assert.equal(it.runs.length, 2);
  for (let i = 0; i < 3; i++) { it.write(); await it.pass(hour); }
  assert.equal(it.runs.length, 5);
  await it.pass(day + hour); assert.equal(it.runs.length, 6, 'one a day without a change');
  assert.ok(it.runs.every((at, i) => !i || at - it.runs[i - 1] >= hour));
});

test('a restart neither repeats a fresh backup nor forgets a due one', async t => {
  const it = setup(t); await it.pass(minute); it.write();
  for (let i = 0; i < 10; i++) { it.restart(); await it.pass(minute); }
  assert.equal(it.runs.length, 1); assert.deepEqual(it.sent, []);
  it.now += 7 * hour; it.restart(); await it.pass(minute); assert.equal(it.runs.length, 2);
  // Interrupted by the restart itself: no loop of new attempts.
  it.write(); it.now += 2 * hour; it.schedule.run = () => new Promise(() => {}); it.schedule.tick(); await new Promise(setImmediate); await new Promise(r => setTimeout(r, 20));
  for (let i = 0; i < 20; i++) { it.restart(); await it.pass(minute); }
  assert.equal(it.runs.length, 2); await it.pass(15 * minute); assert.equal(it.runs.length, 3);
  writeFileSync(join(it.config.work, 'state.json'), 'broken'); it.restart(); await it.pass(minute); assert.equal(it.runs.length, 4);
});

test('a missing file is never taken for "nothing changed"', async t => {
  const it = setup(t); await it.pass(minute);
  unlinkSync(join(it.folder, backupName(it.runs[0]))); await it.pass(hour); assert.equal(it.runs.length, 2);
});

test('only one backup runs at a time, and a hanging one still gets reported', async t => {
  const it = setup(t); let runs = 0;
  it.schedule.run = () => { runs++; return new Promise(() => {}); };
  it.now += minute; it.schedule.tick(); await new Promise(setImmediate);
  await it.pass(4 * hour); assert.equal(runs, 1);
  assert.equal(it.schedule.health(), 'error'); assert.equal(it.sent.length, 1);
});

test('one email a day while it fails, and one when it works again', async t => {
  const it = setup(t); await it.pass(minute); it.write(); it.failure = 'ENOSPC';
  await it.pass(3 * hour - minute); assert.equal(it.schedule.health(), 'ok'); assert.deepEqual(it.sent, []);
  const attempts = it.runs.length; assert.equal(attempts, 5, 'every half hour after the first hour');
  await it.pass(5 * minute); assert.equal(it.schedule.health(), 'error'); assert.equal(it.sent.length, 1);
  assert.equal(it.sent[0].to, 'admin@example.com'); assert.match(it.sent[0].text, /keine neuen Sicherungen\. Die letzte ist vom .*20\.03\.2026, 13:01 Uhr\. Auf der Festplatte des Servers ist nicht genug Platz/); assert.doesNotMatch(it.sent[0].text, /Laufwerk/);
  it.restart(); await it.pass(23 * hour); assert.equal(it.sent.length, 1);
  await it.pass(2 * hour); assert.equal(it.sent.length, 2);
  it.failure = null; await it.pass(hour); assert.equal(it.schedule.health(), 'ok');
  assert.deepEqual(it.subjects().map(s => s.includes('läuft wieder')), [false, false, true]);
  await it.pass(3 * day); assert.equal(it.sent.length, 3);
  assert.equal(new Set(it.sent.map(mail => mail.idempotencyKey)).size, 3);
});

test('without the drive the server goes on, and the email names the copying', async t => {
  const it = setup(t); it.drive = false;
  await it.pass(3 * hour); assert.equal(it.schedule.health(), 'pending'); assert.deepEqual(it.sent, []);
  for (let i = 0; i < 4; i++) { it.write(); await it.pass(hour); }
  assert.equal(it.runs.length, 5); assert.equal(it.schedule.health(), 'error'); assert.equal(it.sent.length, 1);
  assert.match(it.sent[0].text, /Kopieren auf das zweite Laufwerk hängt\. Es gibt keine Rückmeldung\./); assert.doesNotMatch(it.sent[0].text, /erstellt keine/);
  it.drive = true; await it.pass(15 * minute); assert.equal(it.schedule.health(), 'ok'); assert.match(it.subjects().at(-1), /läuft wieder/);
  // Nothing to back up is no reason for silence: the confirmation is renewed all the same.
  await it.pass(20 * hour); assert.equal(it.sent.length, 2);
  it.drive = false; await it.pass(3 * hour); assert.equal(it.sent.length, 2); await it.pass(3 * hour); assert.equal(it.schedule.health(), 'error');
  assert.equal(it.sent.length, 3); assert.match(it.sent[2].text, /letzte Rückmeldung ist vom .*21\.03\.2026/);
  it.failure = 'ENOSPC'; it.write(); await it.pass(day); assert.match(it.sent.at(-1).text, /keine neuen Sicherungen.*Kopieren auf das zweite Laufwerk hängt/);
});

test('a broken or missing confirmation is reported once the last good one is old', async t => {
  for (const spoil of [it => writeFileSync(it.config.confirmation, '{"name":'), it => rmSync(it.config.confirmation), it => it.confirm(undefined, it.now + day), it => it.confirm('theater-alt.sqlite')]) {
    const it = setup(t); await it.pass(4 * hour); it.drive = false; spoil(it);
    await it.pass(2 * hour); assert.equal(it.schedule.health(), 'ok'); await it.pass(hour + minute); assert.equal(it.schedule.health(), 'error'); assert.equal(it.sent.length, 1);
  }
});

test('a copier that reads another folder does not count as working', async t => {
  const it = setup(t); await it.pass(hour); const [first] = it.runs; it.drive = false; it.write();
  for (let i = 0; i < 5 * 60; i++) { it.confirm(backupName(first)); await it.pass(minute); }
  assert.equal(it.runs.length, 2); assert.equal(it.schedule.health(), 'error');
});

test('after a power cut nobody gets an email before the copier had its turn', async t => {
  const it = setup(t); await it.pass(hour);
  it.now += 10 * hour; it.restart(); it.now += minute; await it.schedule.tick(); assert.equal(it.schedule.health(), 'pending');
  await it.pass(20 * minute); assert.equal(it.schedule.health(), 'ok'); assert.deepEqual(it.sent, []);
  // Nor the all-clear while it is still open.
  it.drive = false; await it.pass(4 * hour); assert.equal(it.sent.length, 1);
  it.restart(); await it.pass(20 * minute); assert.equal(it.sent.length, 1); await it.pass(20 * minute); assert.equal(it.schedule.health(), 'error');
});

test('lost images are reported as well', async t => {
  const it = setup(t); it.extra = { missing: 2 }; await it.pass(minute);
  assert.equal(it.schedule.health(), 'error'); assert.match(it.sent[0].text, /auf dem Server fehlen: 2\./);
});

test('without an address or while the mail service is down, nothing breaks', async t => {
  const it = setup(t); it.failure = 'ENOSPC'; it.mailFails = true;
  for (let i = 0; i < 300; i++) { it.now += minute; await it.schedule.tick().catch(() => {}); }
  assert.deepEqual(it.sent, []); it.mailFails = false; await it.pass(31 * minute); assert.equal(it.sent.length, 1);
  const silent = setup(t, { alertTo: '' }); silent.failure = 'ENOSPC'; await silent.pass(4 * hour);
  assert.deepEqual(silent.sent, []); assert.equal(silent.schedule.health(), 'error');
});

test('the email is short and escaped', () => {
  const mail = backupEmail(['Problem <b>'], 'https://app.example.com');
  assert.equal(mail.subject, 'Theater-App: Die Datensicherung braucht dich'); assert.match(mail.html, /Problem &lt;b&gt;/); assert.match(mail.text, /https:\/\/app\.example\.com\//);
});

test('healthz carries one word, and nothing at all while backups are off', async t => {
  const store = new Store(); t.after(() => store.close());
  const answer = async options => {
    const server = createHttpServer({ theater: new Theater(store), verifyToken: async () => { throw new Error(); }, ...options });
    await new Promise(done => server.listen(0, '127.0.0.1', done));
    try { const r = await fetch(`http://127.0.0.1:${server.address().port}/api/healthz`); return [r.status, await r.json()]; } finally { server.close(); }
  };
  const [, off] = await answer({}); assert.deepEqual(Object.keys(off), ['ok', 'service', 'firebase', 'release']);
  const it = setup(t); it.failure = 'ENOSPC'; await it.pass(4 * hour);
  // An old backup never makes the server unhealthy: Docker and tool/autodeploy.py would act on it.
  assert.deepEqual(await answer({ backup: it.schedule }), [200, { ...off, backup: 'error' }]);
});

test('the real job runs as a process of its own', async t => {
  const root = mkdtempSync(join(tmpdir(), 'theater-job-')); t.after(() => rmSync(root, { recursive: true, force: true }));
  t.mock.method(console, 'log', () => {});
  const env = { BACKUP_AGE_RECIPIENT: await identityToRecipient(await generateX25519Identity()), DATABASE_PATH: join(root, 'theater.sqlite') };
  const store = new Store(env.DATABASE_PATH); t.after(() => store.close()); store.put('settings', 'a', { b: 1 });
  const before = { ...process.env }; Object.assign(process.env, env); t.after(() => { for (const name of Object.keys(env)) if (name in before) process.env[name] = before[name]; else delete process.env[name]; });
  let nice; const config = backupConfig(env), { folder } = config, schedule = new BackupSchedule({ config, run: onStart => spawnJob(child => { nice = child.spawnargs.slice(0, 3); onStart(child); }) });
  await schedule.tick();
  assert.deepEqual(nice, ['nice', '-n', '19']); assert.equal(schedule.health(), 'pending');
  assert.deepEqual(await listBackups(folder), [schedule.state.name]);
  assert.deepEqual(readdirSync(config.work).sort(), ['sealed', 'state.json']);
  assert.ok(existsSync(join(folder, `${schedule.state.name}.sha256`)));
});

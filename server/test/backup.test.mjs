import test from 'node:test';
import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import { createHash, randomBytes } from 'node:crypto';
import { createReadStream, existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, statSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { Readable } from 'node:stream';
import { fileURLToPath } from 'node:url';
import { gzipSync } from 'node:zlib';
import { Encrypter, generateX25519Identity, identityToRecipient } from 'age-encryption';
import { unpack } from '../src/backup-archive.mjs';
import { backupConfig, backupName, backupTime, listBackups, prune, readConfirmation } from '../src/backup-folder.mjs';
import { runBackup } from '../src/backup-job.mjs';
import { purgeExpired } from '../src/retention.mjs';
import { deletedSince, parseKey, restoreBackup } from '../scripts/backup-restore.mjs';
import { Store } from '../src/store.mjs';
import { Theater } from '../src/theater.mjs';
import { AiDesk } from '../src/ai-desk.mjs';

const dayMs = 24 * 3600000, script = fileURLToPath(new URL('../scripts/backup-restore.mjs', import.meta.url)), jobFile = fileURLToPath(new URL('../src/backup-job.mjs', import.meta.url));
const key = await generateX25519Identity(), recipient = await identityToRecipient(key);
const roomy = async () => ({ bavail: 1e9, bsize: 4096 });

function setup(t) {
  const root = mkdtempSync(join(tmpdir(), 'theater-backup-')); t.after(() => rmSync(root, { recursive: true, force: true }));
  t.mock.method(console, 'error', () => {});
  const media = join(root, 'media'); mkdirSync(media);
  const config = backupConfig({ BACKUP_AGE_RECIPIENT: recipient, DATABASE_PATH: join(root, 'theater.sqlite') }), { folder } = config;
  const store = new Store(config.database); t.after(() => { try { store.close(); } catch {} });
  const image = id => { const bytes = randomBytes(5000); writeFileSync(join(media, `${id}.webp`), bytes); store.put('media', id, { id }); return bytes; };
  const run = (now = Date.now(), options = {}) => runBackup(config, { now: () => now, free: roomy, ...options });
  return { root, folder, media, config, store, image, run, files: () => existsSync(folder) ? readdirSync(folder).sort() : [] };
}
/** Tar files that our own writer never makes. */
function tar(entries) {
  const parts = [];
  for (const { name, data = 'x', type = '0', prefix = '' } of entries) {
    const head = Buffer.alloc(512); head.write(name, 0); head.write('0000600\0', 100); head.write(`${Buffer.byteLength(data).toString(8).padStart(11, '0')}\0`, 124); head.write('        ', 148); head.write(type, 156); head.write('ustar\0' + '00', 257); head.write(prefix, 345);
    head.write(`${head.reduce((a, b) => a + b, 0).toString(8).padStart(6, '0')}\0 `, 148);
    parts.push(head, Buffer.from(data), Buffer.alloc((512 - Buffer.byteLength(data) % 512) % 512));
  }
  return Buffer.concat([...parts, Buffer.alloc(1024)]);
}

test('a backup taken while the app writes restores byte for byte', async t => {
  const { root, folder, config, store, image, run, files } = setup(t);
  const picture = image('a-1');
  for (let i = 0; i < 2000; i++) store.put('lines', i, { text: randomBytes(500).toString('hex') });
  let n = 0; const writing = setInterval(() => store.transaction(() => { n++; store.put('live', 'a', { n }); store.put('live', 'b', { n }); }), 1);
  const at = Date.now(), result = await run(at); clearInterval(writing);
  assert.equal(result.error, undefined); assert.deepEqual(files(), [result.name, `${result.name}.sha256`]);
  assert.equal(statSync(join(folder, result.name)).mode & 0o777, 0o600); assert.equal(statSync(folder).mode & 0o777, 0o700);
  const bytes = readFileSync(join(folder, result.name));
  assert.equal(readFileSync(join(folder, `${result.name}.sha256`), 'utf8'), `${createHash('sha256').update(bytes).digest('hex')}  ${result.name}\n# ${bytes.length} bytes\n`);
  assert.ok(!bytes.includes('SQLite format')); assert.match(bytes.toString('latin1', 0, 40), /^age-encryption\.org\/v1\n-> X25519 /);

  const to = join(root, 'restored', 'new'), manifest = await restoreBackup({ file: join(folder, result.name), key, to });
  assert.deepEqual(readFileSync(join(to, 'media/a-1.webp')), picture);
  assert.equal(manifest.createdAt, new Date(at).toISOString()); assert.deepEqual(manifest.missingMedia, []);
  for (const file of manifest.files) assert.equal(createHash('sha256').update(readFileSync(join(to, file.name))).digest('hex'), file.sha256);
  const restored = new Store(join(to, 'theater.sqlite')); t.after(() => restored.close());
  assert.deepEqual(restored.all('lines'), store.all('lines'));
  assert.deepEqual(restored.get('live', 'a'), restored.get('live', 'b'));
  assert.deepEqual(readdirSync(config.work), ['sealed']); // Nothing unencrypted stays behind.
});

test('orders for a model never get into a backup', async t => {
  const { root, folder, image, run } = setup(t), text = 'Kalt heute, sagt Mia.', to = join(root, 'restored');
  image('a-1');
  // They lie beside the database (ai-desk.mjs), here on their way there and back.
  const desk = new AiDesk(join(root, 'ai')); desk.open();
  const id = desk.send({ prompt: text, schema: {}, effort: 'low' });
  for (const kind of ['run', 'out']) writeFileSync(join(root, 'ai', kind, `${id}.json`), text);
  const { name } = await run(), { files } = await restoreBackup({ file: join(folder, name), key, to });
  assert.deepEqual(files.map(x => x.name).sort(), ['media/a-1.webp', 'theater.sqlite']);
  for (const x of files) assert.ok(!readFileSync(join(to, x.name)).includes(text));
  assert.deepEqual(readdirSync(to).filter(x => x === 'ai'), []);
  await assert.rejects(unpack(Readable.from([tar([{ name: `ai/in/${id}.json` }])]), mkdtempSync(join(root, 'x-'))), { code: 'archive_name' });
  // The copy by hand takes the database and the images, never the whole folder.
  const byHand = readFileSync(new URL('../../tool/backup.py', import.meta.url), 'utf8').replaceAll(/\/data(\/theater\.sqlite|\/media| media)/g, '');
  assert.ok(!byHand.includes('/data'));
});

test('the retention periods catch up after a restore', async t => {
  const { root, folder, store, run } = setup(t);
  const ended = days => new Date(Date.now() - days * dayMs).toISOString().slice(0, 10);
  store.put('absences', 'old', { id: 'old', personId: 1, from: ended(30), to: ended(20) }); store.put('absences', 'new', { id: 'new', personId: 1, from: ended(3), to: ended(1) });
  const { name } = await run(), to = join(root, 'restored'); await restoreBackup({ file: join(folder, name), key, to });
  const restored = new Store(join(to, 'theater.sqlite')); t.after(() => restored.close());
  await purgeExpired(new Theater(restored), { now: new Date(Date.now() + 14 * dayMs) });
  assert.deepEqual(restored.all('absences').map(x => x.id), ['new']);
});

test('what was deleted by hand since the backup is listed, to be deleted again', async t => {
  const { root, folder, config, store, run } = setup(t), theater = new Theater(store, { bootstrapEmail: 'admin@example.com' });
  theater.session({ uid: 'admin', email: 'admin@example.com', email_verified: true });
  const remove = id => theater.action('admin', { action: 'member.delete', id }, `delete-${id}`);
  for (const [id, name] of [[70, 'Früh Gegangen'], [71, 'Spät Gegangen']]) store.put('members', id, { id, name, active: true });
  store.saveAccount({ uid: 'gone', email: 'gone@example.com', status: 'approved', role: 'member' });
  remove(70); const { name } = await run(), to = join(root, 'restored'); await restoreBackup({ file: join(folder, name), key, to });
  const bytes = readFileSync(join(to, 'theater.sqlite'));
  assert.deepEqual(deletedSince(config.database, to), []);
  remove(71); theater.forgetAccount('gone', 'admin');
  assert.deepEqual(deletedSince(config.database, to).map(row => [row.action, row.name]), [['member.delete', 'Spät Gegangen'], ['account.delete', 'gone@example.com']]);
  assert.match(spawnSync(process.execPath, [script, 'deleted', config.database, '--to', to], { encoding: 'utf8' }).stdout, /Spät Gegangen[^]*noch einmal löschen/);
  assert.deepEqual(readFileSync(join(to, 'theater.sqlite')), bytes); assert.equal(store.get('members', 71), null);
});

test('a backup never takes the last half gigabyte from the running database', async t => {
  const { folder, config, run, files } = setup(t);
  await run(Date.now() - 5000); const before = files();
  const full = path => async folder => folder.startsWith(path) ? { bavail: 512 * 256, bsize: 4096 } : roomy();
  for (const path of [folder, config.work]) { assert.equal((await run(Date.now(), { free: full(path) })).error, 'ENOSPC'); assert.deepEqual(files(), before); }
  assert.equal(before.length, 2); assert.deepEqual(readdirSync(config.work), ['sealed']);
});

test('an error in the middle of the archive leaves no file with a finished name', async t => {
  const { media, store, config, run, files, image } = setup(t);
  image('a'); mkdirSync(join(media, 'b.webp')); store.put('media', 'b', { id: 'b' });
  const result = await run();
  assert.equal(result.error, 'EISDIR'); assert.equal(result.name, undefined); assert.deepEqual(files(), []); assert.deepEqual(readdirSync(config.work), ['sealed']);
});

test('a killed run is cleared away by the next one', async t => {
  const { folder, config, store, run, files } = setup(t);
  store.transaction(() => { for (let i = 0; i < 300; i++) store.put('noise', i, { text: randomBytes(50000).toString('base64') }); });
  const child = spawn(process.execPath, [jobFile], { env: { ...process.env, BACKUP_AGE_RECIPIENT: recipient, DATABASE_PATH: config.database }, stdio: 'ignore' });
  const closed = new Promise(done => child.on('close', (code, signal) => done(signal)));
  for (const end = Date.now() + 20000; Date.now() < end && !files().some(name => name.endsWith('.partial') && statSync(join(folder, name)).size > 0);) await new Promise(r => setTimeout(r, 2));
  child.kill('SIGKILL'); assert.equal(await closed, 'SIGKILL');
  assert.equal(files().length, 1); assert.equal(readdirSync(config.work).length, 2);
  writeFileSync(join(folder, `${backupName(5000)}.sha256`), 'without its archive');
  const { name } = await run(Date.now() + 2000);
  assert.deepEqual(files(), [name, `${name}.sha256`]); assert.deepEqual(readdirSync(config.work), ['sealed']);
});

test('images deleted meanwhile are fine, lost ones are reported and do not stop the backup', async t => {
  const { root, folder, media, store, image, run } = setup(t);
  image('kept'); image('lost'); rmSync(join(media, 'lost.webp'));
  const { name, missing, error } = await run();
  assert.equal(error, undefined); assert.equal(missing, 1);
  const manifest = await restoreBackup({ file: join(folder, name), key, to: join(root, 'restored') });
  assert.deepEqual(manifest.missingMedia, ['lost']); assert.deepEqual(manifest.files.map(f => f.name), ['theater.sqlite', 'media/kept.webp']);
  store.delete('media', 'lost'); assert.equal((await run(Date.now() + 2000)).missing, 0);
});

test('a damaged database is never backed up, and an invalid key is named', async t => {
  const { config, store, run, files } = setup(t);
  assert.equal((await runBackup({ ...config, recipient: 'age1wrong' }, { free: roomy })).error, 'recipient_invalid');
  for (let i = 0; i < 500; i++) store.put('lines', i, { text: 'x'.repeat(500) });
  store.close();
  const bytes = readFileSync(config.database); bytes.fill(0x55, 40 * 4096, 60 * 4096); writeFileSync(config.database, bytes);
  const { error } = await run(); assert.ok(error); assert.deepEqual(files(), []);
});

test('damaged, shortened and foreign files and wrong keys restore nothing', async t => {
  const { root, folder, image, run } = setup(t); image('a');
  const { name } = await run(), bytes = readFileSync(join(folder, name)), to = join(root, 'restored'), file = join(root, 'broken.age');
  const refused = async (data, code, secret = key) => { writeFileSync(file, data); await assert.rejects(restoreBackup({ file, key: secret, to }), { code }); assert.ok(!existsSync(to)); };
  const flipped = Buffer.from(bytes); flipped[flipped.length >> 1] ^= 1;
  await refused(flipped, 'archive_damaged'); await refused(bytes.subarray(0, -1), 'archive_damaged'); await refused(bytes.subarray(0, 300), 'archive_damaged'); await refused('no backup at all', 'archive_damaged');
  await refused(bytes, 'key_wrong', await generateX25519Identity()); await refused(bytes, 'key_invalid', 'AGE-SECRET-KEY-1NONSENSE');
  assert.deepEqual(readdirSync(root).filter(n => n.startsWith('.')), []);
  // Encrypted properly, but not one of our archives: anybody can have the public key.
  const encrypter = new Encrypter(); encrypter.addRecipient(recipient);
  await refused(await encrypter.encrypt(gzipSync(tar([{ name: '../theater.sqlite' }]))), 'archive_name');
  await refused(await encrypter.encrypt(new Uint8Array([1, 2, 3])), 'archive_damaged');
});

test('archives with malicious or inconsistent content are refused', async t => {
  const { root } = setup(t);
  const sum = data => createHash('sha256').update(data).digest('hex'), database = { name: 'theater.sqlite', data: 'db' }, listed = { name: 'theater.sqlite', size: 2, sha256: sum('db') };
  const manifest = files => ({ name: 'manifest.json', data: JSON.stringify({ format: 1, files }) });
  let n = 0;
  const open = async entries => { const to = join(root, `t${n++}`); mkdirSync(to); return unpack(Readable.from([Array.isArray(entries) ? tar(entries) : entries]), to); };
  assert.equal((await open([database, manifest([listed])])).files.length, 1);
  for (const name of ['../x', '/etc/passwd', 'media/../../x.webp', 'media/a/b.webp', 'media/.webp', 'media/x.sh', 'theater.sqlite-wal', 'media\\x.webp', '']) await assert.rejects(open([{ name }, database, manifest([listed])]), { code: 'archive_name' }, name);
  for (const type of ['1', '2', '5', 'x', 'L']) await assert.rejects(open([{ ...database, type }]), { code: 'archive_name' }, `type ${type}`);
  await assert.rejects(open([{ ...database, prefix: '../..' }]), { code: 'archive_name' });
  await assert.rejects(open([database, database, manifest([listed])]), { code: 'archive_name' });
  await assert.rejects(open([database, manifest([listed]), { name: 'media/late.webp' }]), { code: 'archive_name' });
  for (const files of [[], [{ ...listed, sha256: sum('other') }], [{ ...listed, size: 3 }], [listed, { ...listed, name: 'media/a.webp' }]]) await assert.rejects(open([database, manifest(files)]), { code: 'archive_damaged' });
  await assert.rejects(open([database]), { code: 'archive_damaged' });
  await assert.rejects(open(tar([database]).subarray(0, 700)), { code: 'archive_damaged' });
  await assert.rejects(open(Buffer.concat([tar([database, manifest([listed])]), Buffer.from('more')])), { code: 'archive_damaged' });
  assert.deepEqual(readdirSync(root).filter(name => ['x', 'x.webp'].includes(name)), []);
});

test('restoring never overwrites: only a new or empty folder will do', async t => {
  const { root, folder, run } = setup(t), { name } = await run(), to = join(root, 'full'), empty = join(root, 'empty');
  mkdirSync(to); writeFileSync(join(to, 'theater.sqlite'), 'precious'); mkdirSync(empty);
  await assert.rejects(restoreBackup({ file: join(folder, name), key, to }), /nicht leer/);
  assert.deepEqual(readdirSync(to), ['theater.sqlite']); assert.equal(readFileSync(join(to, 'theater.sqlite'), 'utf8'), 'precious');
  await restoreBackup({ file: join(folder, name), key, to: empty }); assert.deepEqual(readdirSync(empty), ['theater.sqlite']);
});

test('the last three backups stay, none beyond 34 days, the newest always', async t => {
  const { folder } = setup(t), now = Date.now(); mkdirSync(folder, { recursive: true });
  const left = async (...days) => {
    for (const name of days.map(d => backupName(now - d * dayMs))) for (const file of [name, `${name}.sha256`]) writeFileSync(join(folder, file), 'x');
    await prune(folder, now); const names = readdirSync(folder); for (const name of names) rmSync(join(folder, name));
    return names.length / 2 === names.filter(name => name.endsWith('.sha256')).length ? days.filter(d => names.includes(backupName(now - d * dayMs))) : names;
  };
  assert.deepEqual(await left(0, 1, 2, 3, 4), [0, 1, 2]); assert.deepEqual(await left(1, 33.9, 34.1), [1, 33.9]); assert.deepEqual(await left(80, 90), [80]);
});

test('only files with exactly our name are ever deleted', async t => {
  const { folder } = setup(t), now = Date.now(), old = backupName(now - 90 * dayMs), newest = backupName(now - 80 * dayMs); mkdirSync(folder, { recursive: true });
  const foreign = ['Urlaub.jpg', `${old}.txt`, `kopie-${old}`, old.replace('.tar.gz.age', '.sqlite'), 'theater-20261399T000000Z.tar.gz.age', 'theater-20200101T000000Z-media.tar.gz'];
  for (const name of [old, newest, ...foreign]) writeFileSync(join(folder, name), 'x');
  await prune(folder, now);
  assert.deepEqual(readdirSync(folder).sort(), [newest, ...foreign].sort());
  assert.deepEqual(await listBackups(folder), [newest]); assert.equal(backupTime('theater-20261399T000000Z.tar.gz.age'), null);
});

test('a failed run still removes what is too old, but never the last copy', async t => {
  const { config, folder, store, run } = setup(t); store.close(); rmSync(config.database); mkdirSync(folder, { recursive: true });
  const names = [40, 50].map(days => backupName(Date.now() - days * dayMs)); for (const name of names) writeFileSync(join(folder, name), 'x');
  assert.ok((await run()).error); assert.deepEqual(await listBackups(folder), [names[0]]);
});

test('only a well-formed confirmation of the copier counts', t => {
  const { root } = setup(t), file = join(root, 'copied.json'), now = Date.UTC(2026, 2, 20, 12), name = backupName(now - 60000), good = { name, at: '2026-03-20T12:00:00Z' };
  const read = content => { writeFileSync(file, typeof content === 'string' ? content : JSON.stringify(content)); return readConfirmation(file, now); };
  assert.equal(readConfirmation(file, now), null);
  assert.deepEqual(read(good), { made: now - 60000, at: now });
  for (const bad of ['', '{', 'null', '[]', '"x"', JSON.stringify(good).slice(0, -1), `${JSON.stringify(good)}${' '.repeat(500)}`, { name }, { at: good.at }, { ...good, name: [name] }, { ...good, name: `../${name}` }, { ...good, name: 'theater.sqlite' },
    { ...good, at: now }, { ...good, at: '2026-03-20' }, { ...good, at: '2026-03-20T12:00:01Z' }, { ...good, at: '2026-03-20T11:58:00Z' }, { ...good, at: '2026-02-30T12:00:00Z' }, { ...good, at: null }]) assert.equal(read(bad), null, JSON.stringify(bad));
  rmSync(file); mkdirSync(file); assert.equal(readConfirmation(file, now), null); rmSync(file, { recursive: true });
  writeFileSync(join(root, 'elsewhere'), JSON.stringify(good)); symlinkSync(join(root, 'elsewhere'), file); assert.equal(readConfirmation(file, now), null);
});

test('the restore script makes keys, lists and restores without ever showing the key', async t => {
  const { root, folder, config, run } = setup(t);
  const cli = (args, input = '') => spawnSync(process.execPath, [script, ...args], { input, encoding: 'utf8', cwd: root });
  const shown = cli(['keygen']); assert.match(shown.stdout, /^AGE-SECRET-KEY-1[0-9A-Z]{58}$/m); assert.match(shown.stdout, /^age1[0-9a-z]{58}$/m);
  assert.equal(await identityToRecipient(parseKey(shown.stdout)), shown.stdout.match(/^age1\w+$/m)[0]);
  const file = join(root, 'key.txt'), saved = cli(['keygen', '--out', file]);
  assert.doesNotMatch(saved.stdout, /AGE-SECRET/); assert.equal(statSync(file).mode & 0o777, 0o600); assert.equal(cli(['keygen', '--out', file]).status, 1);
  await run(Date.now() - 60000); const { name } = await run(); writeFileSync(join(root, 'mine.txt'), `# a comment\n${key}\n`);
  assert.match(cli(['list', '--dir', folder]).stdout, new RegExp(`^${name}[^]*2 Sicherungen`));
  const done = cli(['restore', 'latest', '--dir', folder, '--to', 'one', '--key-file', 'mine.txt']); assert.equal(done.status, 0, done.stderr); assert.match(done.stdout, /alle Prüfungen bestanden/);
  assert.equal(cli(['restore', join(folder, name), '--to', 'two'], `${key}\n`).status, 0); assert.ok(existsSync(join(root, 'two/theater.sqlite')));
  const wrong = cli(['restore', name, '--dir', folder, '--to', 'three', '--key-file', file]); assert.equal(wrong.status, 1); assert.match(wrong.stderr, /passt nicht zu dieser Sicherung/); assert.ok(!existsSync(join(root, 'three')));
  for (const run of [done, wrong]) assert.doesNotMatch(run.stdout + run.stderr, /AGE-SECRET-KEY-1/);
  assert.equal(cli(['restore', 'latest', '--dir', folder]).status, 1);
  // In the container it finds the folder by itself.
  assert.match(spawnSync(process.execPath, [script, 'list'], { encoding: 'utf8', env: { ...process.env, DATABASE_PATH: config.database } }).stdout, /2 Sicherungen/);
});

test('standard tools read what is inside', async t => {
  const { root, folder, image, run } = setup(t); image('a'); const { name } = await run();
  const { Decrypter } = await import('age-encryption'), decrypter = new Decrypter(); decrypter.addIdentity(key);
  const plain = await new Response(await decrypter.decrypt(Readable.toWeb(createReadStream(join(folder, name))))).arrayBuffer();
  const { stdout, status } = spawnSync('tar', ['tzf', '-'], { input: Buffer.from(plain), encoding: 'utf8', cwd: root });
  assert.equal(status, 0); assert.deepEqual(stdout.trim().split('\n'), ['theater.sqlite', 'media/a.webp', 'manifest.json']);
});

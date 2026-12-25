#!/usr/bin/env node
// Opens backups (src/backup-job.mjs) and makes the key pair for them. Step by step: docs/operations.md,
// "Backup und Wiederherstellung".
//   node scripts/backup-restore.mjs keygen [--out FILE]
//   node scripts/backup-restore.mjs list [--dir FOLDER]
//   node scripts/backup-restore.mjs restore latest|NAME|FILE --to NEW_FOLDER [--dir FOLDER] [--key-file FILE]
//   node scripts/backup-restore.mjs deleted CURRENT_DATABASE --to RESTORED_FOLDER
// Never overwrites anything and never touches the running database: it unpacks into a new folder,
// which only gets its name once every check has passed. The secret key comes from a file or is
// typed in, never as an argument, and is never printed.
import { createReadStream } from 'node:fs';
import { access, mkdir, mkdtemp, readFile, readdir, rename, rm, stat, writeFile } from 'node:fs/promises';
import { basename, dirname, join, resolve } from 'node:path';
import { createInterface } from 'node:readline/promises';
import { DatabaseSync } from 'node:sqlite';
import { Writable } from 'node:stream';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';
import { generateX25519Identity, identityToRecipient } from 'age-encryption';
import { unseal } from '../src/backup-archive.mjs';
import { backupTime, listBackups } from '../src/backup-folder.mjs';
import { berlinDateTime } from '../src/event-notification.mjs';

const usage = 'Aufruf: backup-restore.mjs keygen [--out DATEI] | list [--dir ORDNER] | restore latest|NAME|DATEI --to NEUER_ORDNER [--dir ORDNER] [--key-file DATEI] | deleted DATENBANK --to ENTPACKTER_ORDNER';
const messages = {
  key_wrong: 'Dieser Schlüssel passt nicht zu dieser Sicherung.',
  key_invalid: 'Das ist kein privater age-Schlüssel. Er beginnt mit AGE-SECRET-KEY-.',
  archive_damaged: 'Diese Sicherung ist beschädigt oder unvollständig. Bitte eine andere nehmen.',
  archive_name: 'Diese Sicherung enthält Dateien, die nicht hineingehören. Sie wurde nicht entpackt.',
  ENOSPC: 'Der Platz reicht nicht. Bitte einen Ordner auf einem anderen Laufwerk nehmen.',
};

/** The key in a file as age-keygen writes it, or typed alone. */
export function parseKey(text) {
  const key = text.split(/\r?\n/).map(line => line.trim()).find(line => /^AGE-SECRET-KEY-(?:PQ-)?1[0-9A-Z]+$/.test(line));
  if (!key) throw Object.assign(new Error('No key'), { code: 'key_invalid' });
  return key;
}

async function askKey() {
  if (!process.stdin.isTTY) { let text = ''; for await (const part of process.stdin.setEncoding('utf8')) text += part; return parseKey(text); }
  process.stderr.write('Privaten Schlüssel einfügen und Enter drücken (er bleibt unsichtbar): ');
  const input = createInterface({ input: process.stdin, output: new Writable({ write(chunk, encoding, done) { done(); } }), terminal: true });
  try { return parseKey(await input.question('')); } finally { input.close(); process.stderr.write('\n'); }
}

/** Unpacks the backup `file` into the folder `to`, which must not exist yet or be empty. Returns the manifest. */
export async function restoreBackup({ file, key, to }) {
  const target = resolve(to);
  if ((await readdir(target).catch(e => { if (e.code === 'ENOENT') return []; throw e; })).length) throw new Error(`Der Ordner ${target} ist nicht leer. Bitte einen neuen angeben.`);
  await mkdir(dirname(target), { recursive: true });
  const work = await mkdtemp(join(dirname(target), `.${basename(target)}-`));
  try {
    const manifest = await unseal(createReadStream(file), key, work);
    const db = new DatabaseSync(join(work, 'theater.sqlite'));
    try { if (db.prepare('PRAGMA integrity_check').get().integrity_check !== 'ok') throw Object.assign(new Error('integrity_check'), { code: 'archive_damaged' }); }
    finally { db.close(); }
    await rename(work, target);
    return manifest;
  } catch (e) { await rm(work, { recursive: true, force: true }); throw e; }
}

/** What was deleted by hand since the backup, by the current database's log: it must be deleted again. */
export function deletedSince(database, folder) {
  const db = new DatabaseSync(database, { readOnly: true });
  try {
    db.prepare('ATTACH ? AS old').run(join(folder, 'theater.sqlite'));
    return db.prepare(`SELECT created_at AS at, action, subject, CASE action
        WHEN 'member.delete' THEN (SELECT json_extract(data, '$.name') FROM old.entities WHERE kind = 'members' AND id = subject)
        WHEN 'account.delete' THEN (SELECT json_extract(data, '$.email') FROM old.accounts WHERE uid = subject) END AS name
      FROM main.audit WHERE (action LIKE '%.delete' OR action LIKE '%.remove') AND id > (SELECT COALESCE(MAX(id), 0) FROM old.audit) ORDER BY id`).all();
  } finally { db.close(); }
}

async function keygen({ out }) {
  const key = await generateX25519Identity(), recipient = await identityToRecipient(key);
  // The format of age-keygen, so that `age -d -i` reads the file as well.
  if (out) { await writeFile(out, `# public key: ${recipient}\n${key}\n`, { flag: 'wx', mode: 0o600 }); console.log(`Privater Schlüssel gespeichert: ${resolve(out)}`); }
  else console.log(`Privater Schlüssel, erscheint nur dieses eine Mal. Jetzt in den Passwortmanager legen:\n\n${key}\n`);
  console.log(`Öffentlicher Schlüssel für config/dokploy.json (backup.ageRecipient):\n\n${recipient}\n\nOhne den privaten Schlüssel lässt sich keine Sicherung öffnen. Niemand kann ihn wiederherstellen.`);
}

async function main() {
  const { positionals: [command, which], values } = parseArgs({ allowPositionals: true, options: { dir: { type: 'string' }, to: { type: 'string' }, out: { type: 'string' }, 'key-file': { type: 'string' } } });
  if (command === 'keygen') return keygen(values);
  const folder = values.dir ?? (process.env.DATABASE_PATH && join(dirname(process.env.DATABASE_PATH), 'backup/sealed'));
  if (command === 'list') {
    if (!folder) throw new Error('Bitte den Ordner mit --dir angeben.');
    const names = await listBackups(folder);
    for (const name of names) console.log(`${name}  ${berlinDateTime(backupTime(name))}  ${((await stat(join(folder, name))).size / 1e6).toFixed(1).replace('.', ',')} MB`);
    console.log(names.length ? `${names.length} Sicherungen in ${folder}, die neueste zuerst.` : `Keine Sicherung in ${folder}.`);
  } else if (command === 'restore' && which && values.to) {
    let file = which;
    if (which === 'latest' || backupTime(which) !== null && await access(which).then(() => false, () => true)) {
      if (!folder) throw new Error('Bitte den Ordner mit --dir angeben.');
      const name = which === 'latest' ? (await listBackups(folder))[0] : which;
      if (!name) throw new Error(`Keine Sicherung in ${folder}.`);
      file = join(folder, name);
    }
    await access(file).catch(() => { throw new Error(`Sicherung nicht gefunden: ${file}`); });
    const key = values['key-file'] ? parseKey(await readFile(values['key-file'], 'utf8')) : await askKey();
    console.log(`Prüfe und entpacke ${file} …`);
    const manifest = await restoreBackup({ file, key, to: values.to });
    console.log(`Fertig, alle Prüfungen bestanden: ${resolve(values.to)}\nStand ${berlinDateTime(manifest.createdAt)}, Release ${manifest.release}, theater.sqlite und ${manifest.files.length - 1} Bilder.${manifest.missingMedia?.length ? `\nAchtung: ${manifest.missingMedia.length} Bilder fehlten schon beim Sichern.` : ''}\nDie laufende App ist unverändert. Weiter mit docs/operations.md, „Backup und Wiederherstellung“.`);
  } else if (command === 'deleted' && which && values.to) {
    await access(which); const rows = deletedSince(which, values.to);
    for (const row of rows) console.log(`${berlinDateTime(row.at)}  ${row.action}  ${row.name ?? row.subject}`);
    console.log(rows.length ? 'Das wurde seit der Sicherung gelöscht. Nach dem Zurückspielen in der App noch einmal löschen.' : 'Seit der Sicherung wurde nichts von Hand gelöscht.');
  } else throw new Error(usage);
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  main().catch(e => { console.error(messages[e.code] ?? e.message); process.exitCode = 1; });
}

// One backup, run by backup-schedule.mjs in a process of its own: SQLite, compression and encryption
// neither block the server's event loop nor grow its memory. Prints its result as one line of JSON.
//
// review.sqlite is left out: it holds only the sample data of Google's reviewer, and the server
// creates it again (review.mjs). So is the script cache.
import { mkdir, mkdtemp, open, readdir, rename, rm, stat, statfs, unlink, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { backup, DatabaseSync } from 'node:sqlite';
import { setTimeout as sleep } from 'node:timers/promises';
import { fileURLToPath } from 'node:url';
import { pack, seal } from './backup-archive.mjs';
import { backupConfig, backupName, checkSpace, prune, removeLeftovers } from './backup-folder.mjs';

const fail = (code, message) => { throw Object.assign(new Error(message), { code }); };

/** The process may use half a CPU: the container has one, and beyond it the server would be throttled as well. */
function breather(share = 0.5) {
  let cpu = process.cpuUsage(), since = performance.now();
  return async () => {
    const { user, system } = process.cpuUsage(cpu), rest = (user + system) / 1000 / share - (performance.now() - since);
    if (rest > 0 && rest < 10) return;
    if (rest > 0) await sleep(rest);
    cpu = process.cpuUsage(); since = performance.now();
  };
}

const mediaIds = db => db.prepare("SELECT id FROM entities WHERE kind = 'media' ORDER BY id").all().map(row => row.id);
const fileSize = path => stat(path).then(s => s.size, e => { if (e.code === 'ENOENT') return null; throw e; });

export async function runBackup({ folder, recipient, database, media, work }, { now = Date.now, free = statfs, release = process.env.RELEASE_SHA ?? 'development' } = {}) {
  const at = now(), name = backupName(at), partial = join(folder, `${name}.partial`), result = { at };
  let run = null;
  try {
    await mkdir(folder, { recursive: true, mode: 0o700 });
    try {
      await removeLeftovers(folder);
      for (const old of await readdir(work)) if (old.startsWith('run-')) await rm(join(work, old), { recursive: true, force: true });
      run = await mkdtemp(join(work, 'run-'));
      const live = new DatabaseSync(database, { readOnly: true, timeout: 5000 }), snapshot = join(run, 'theater.sqlite');
      let ids, missing = [];
      try {
        await checkSpace(run, await fileSize(database) + (await fileSize(`${database}-wal`) ?? 0), free);
        // All pages in one step: in smaller ones, every write of the server would start the copy again.
        await backup(live, snapshot, { rate: 2 ** 31 - 1 });
        const copy = new DatabaseSync(snapshot);
        try {
          if (copy.prepare('PRAGMA integrity_check').get().integrity_check !== 'ok') fail('database_damaged', 'The integrity check failed');
          ids = mediaIds(copy);
        } finally { copy.close(); }
        // Images never change and are written before their record, so every one the copy names is there.
        for (const id of ids) if (await fileSize(join(media, `${id}.webp`)) === null) missing.push(id);
        // Deleted since then is not missing.
        const current = missing.length ? new Set(mediaIds(live)) : null;
        ids = ids.filter(id => !missing.includes(id)); missing = missing.filter(id => current.has(id));
      } finally { live.close(); }
      const files = [{ name: 'theater.sqlite', path: snapshot }, ...ids.map(id => ({ name: `media/${id}.webp`, path: join(media, `${id}.webp`) }))];
      let bytes = 0; for (const file of files) bytes += await fileSize(file.path) + 1024;
      await checkSpace(folder, bytes, free);
      if (await fileSize(join(folder, name)) !== null) fail('EEXIST', 'A backup of this second exists');
      const { size, sha256 } = await seal(pack(files, { format: 1, createdAt: new Date(at).toISOString(), release, missingMedia: missing }, at, breather()), recipient, partial);
      if (await fileSize(partial) !== size) fail('copy_incomplete', 'The archive is incomplete');
      // The checksum comes first (tool/fetch-backup.py reads it), then the finished name for the finished file.
      await writeFile(join(folder, `${name}.sha256`), `${sha256}  ${name}\n# ${size} bytes\n`, { flag: 'wx', mode: 0o600, flush: true });
      await rename(partial, join(folder, name));
      // The names themselves; not every file system can flush a folder.
      const handle = await open(folder); try { await handle.sync().catch(() => {}); } finally { await handle.close(); }
      Object.assign(result, { name, size, missing: missing.length });
    } finally {
      await unlink(partial).catch(() => {});
      if (run) await rm(run, { recursive: true, force: true }).catch(() => {});
      await prune(folder, at);
    }
  } catch (e) { console.error('Backup:', e.message); result.error = e.code ?? 'unknown'; }
  return result;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  process.umask(0o077); // SQLite creates the copy itself.
  // Should the container run out of memory, this process goes and not the server (Linux only).
  await writeFile('/proc/self/oom_score_adj', '1000').catch(() => {});
  process.stdout.write(JSON.stringify(await runBackup(backupConfig())));
}

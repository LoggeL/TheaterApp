// The server's own backup folder, beside the database: names, retention, free space. From here
// tool/fetch-backup.py copies the finished files to the second drive and confirms it in `copied.json`.
// The server never touches that drive, so it runs just the same without it.
import { lstatSync, readFileSync } from 'node:fs';
import { readdir, statfs, unlink } from 'node:fs/promises';
import { dirname, join, resolve } from 'node:path';

const dayMs = 24 * 3600000;
const pattern = /^theater-(\d{4})(\d\d)(\d\d)T(\d\d)(\d\d)(\d\d)Z\.tar\.gz\.age$/;
// The long history is on the drive. Nothing may stay longer than 35 days, deleted data would live on
// in it. Copies go a day earlier: the next run comes within a day at the latest.
const keep = { count: 3, days: 34 };
// It is the disk of the running database, which must never run full because of a backup.
const reserveBytes = 512 * 1024 * 1024;

/** What the environment says about backups, or null if they are off. */
export function backupConfig(env = process.env) {
  if (!env.BACKUP_AGE_RECIPIENT) return null;
  const database = resolve(env.DATABASE_PATH ?? './data/theater.sqlite'), work = join(dirname(database), 'backup');
  return { recipient: env.BACKUP_AGE_RECIPIENT, database, media: resolve(env.MEDIA_DIR ?? join(dirname(database), 'media')), work, folder: join(work, 'sealed'), confirmation: join(work, 'copied.json') };
}

export const backupName = at => `theater-${new Date(at).toISOString().replace(/[-:]|\.\d+/g, '')}.tar.gz.age`;
/** The time in a backup's name, or null for every file that is not ours. */
export function backupTime(name) {
  const m = pattern.exec(name), at = m && Date.parse(`${m[1]}-${m[2]}-${m[3]}T${m[4]}:${m[5]}:${m[6]}Z`);
  return Number.isFinite(at) && backupName(at) === name ? at : null;
}
/** Our finished backups in a folder, newest first. */
export const listBackups = async folder => (await readdir(folder)).filter(name => backupTime(name) !== null).sort().reverse();

/** Deletes what is due. Never the newest: an old backup is better than none. */
export async function prune(folder, now) {
  for (const [i, name] of (await listBackups(folder)).entries()) {
    if (!i || i < keep.count && now - backupTime(name) <= keep.days * dayMs) continue;
    await unlink(join(folder, name)); await unlink(join(folder, `${name}.sha256`)).catch(() => {});
  }
}

/** Removes what an interrupted run left: unfinished archives, and checksums without their archive. */
export async function removeLeftovers(folder) {
  const names = await readdir(folder);
  for (const name of names) {
    const [, base, kind] = /^(.+)\.(partial|sha256)$/.exec(name) ?? [];
    if (base && backupTime(base) !== null && (kind === 'partial' || !names.includes(base))) await unlink(join(folder, name));
  }
}

export async function checkSpace(folder, bytes, free = statfs) {
  const { bavail, bsize } = await free(folder);
  if (bavail * bsize < bytes + reserveBytes) throw Object.assign(new Error('Not enough free space for a backup'), { code: 'ENOSPC' });
}

/** Which backup was on the second drive at what time, by the copier's file. Anything unexpected in it counts as no answer. */
export function readConfirmation(file, now) {
  try {
    const info = lstatSync(file); if (!info.isFile() || info.size > 500) return null;
    const { name, at: text } = JSON.parse(readFileSync(file, 'utf8')), made = backupTime(name), at = Date.parse(text);
    return made !== null && new Date(at).toISOString() === text.replace('Z', '.000Z') && made <= at && at <= now ? { made, at } : null;
  } catch { return null; }
}

// A backup is a tar file (database, images, manifest), compressed with gzip and encrypted with age
// (https://age-encryption.org). It opens without this repository:
//   age -d -i key.txt theater-….tar.gz.age | tar xz
// Everything streams: neither the database nor the archive is ever held in memory.
import { createHash } from 'node:crypto';
import { createReadStream, createWriteStream } from 'node:fs';
import { mkdir, stat } from 'node:fs/promises';
import { join } from 'node:path';
import { Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import { createGunzip, createGzip } from 'node:zlib';
import { Decrypter, Encrypter } from 'age-encryption';

const block = 512, manifestName = 'manifest.json';
// The only names an archive may hold. Restoring refuses every other one, so none can leave the folder.
const entryName = /^(?:theater\.sqlite|manifest\.json|media\/[\w-]{1,80}\.webp)$/;
const fail = (code, message) => { throw Object.assign(new Error(message), { code }); };
const padding = size => Buffer.alloc((block - size % block) % block);
const octal = (value, length) => value.toString(8).padStart(length - 1, '0') + '\0';

function header(name, size, at) {
  if (!entryName.test(name)) fail('archive_name', 'Unexpected file name');
  const head = Buffer.alloc(block);
  // The server runs as user 1000; unpacked as root, the files belong to it again.
  for (const [text, offset] of [[name, 0], [octal(0o600, 8), 100], [octal(1000, 8), 108], [octal(1000, 8), 116], [octal(size, 12), 124], [octal(Math.floor(at / 1000), 12), 136], ['        ', 148], ['0', 156], ['ustar\0' + '00', 257]]) head.write(text, offset, 'latin1');
  head.write(octal(head.reduce((a, b) => a + b, 0), 7) + ' ', 148, 'latin1');
  return head;
}

/** The tar file of `files` ({ name, path }), piece by piece. The manifest comes last, with what was really read. */
export async function* pack(files, manifest, at, breathe = async () => {}) {
  const listed = [];
  for (const { name, path } of files) {
    const { size } = await stat(path), hash = createHash('sha256');
    let read = 0;
    yield header(name, size, at);
    for await (const chunk of createReadStream(path)) { await breathe(); hash.update(chunk); read += chunk.length; yield chunk; }
    if (read !== size) fail('file_changed', 'A file changed while it was read');
    yield padding(size);
    listed.push({ name, size, sha256: hash.digest('hex') });
  }
  const text = Buffer.from(JSON.stringify({ ...manifest, files: listed }, null, 1) + '\n');
  yield header(manifestName, text.length, at); yield text; yield padding(text.length); yield Buffer.alloc(2 * block);
}

/** Writes the encrypted archive to `target`, flushed to the drive, and returns its size and SHA-256. */
export async function seal(source, recipient, target) {
  const encrypter = new Encrypter();
  try { encrypter.addRecipient(recipient); } catch { fail('recipient_invalid', 'The public key is not an age recipient'); }
  const hash = createHash('sha256'); let size = 0;
  const gzip = createGzip();
  const packed = pipeline(Readable.from(source, { objectMode: false }), gzip);
  packed.catch(() => {}); // Awaited below; the encryption sees the same error first.
  const encrypted = await encrypter.encrypt(Readable.toWeb(gzip));
  await pipeline(encrypted, async function* (chunks) { for await (const chunk of chunks) { hash.update(chunk); size += chunk.length; yield chunk; } }, createWriteStream(target, { flags: 'wx', mode: 0o600, flush: true }));
  await packed;
  return { size, sha256: hash.digest('hex') };
}

/** Decrypts and unpacks a backup into the empty folder `target`; returns the manifest after checking every file. */
export async function unseal(source, identity, target) {
  const decrypter = new Decrypter();
  try { decrypter.addIdentity(identity); } catch { fail('key_invalid', 'Not an age secret key'); }
  let plain;
  try { plain = await decrypter.decrypt(Readable.toWeb(source)); }
  catch (e) { fail(/no identity matched/i.test(e.message) ? 'key_wrong' : 'archive_damaged', e.message); }
  const gunzip = createGunzip(), unzipped = pipeline(plain, gunzip);
  unzipped.catch(() => {}); // Awaited below; reading sees the same error first.
  try { const manifest = await unpack(gunzip, target); await unzipped; return manifest; }
  catch (e) { if (e.code && !/^(?:Z_|ERR_)/.test(e.code)) throw e; fail('archive_damaged', e.message); }
  finally { gunzip.destroy(); }
}

/** Unpacks our own tar files and nothing else: known names, plain files, each one once and listed in the manifest. */
export async function unpack(source, target) {
  const chunks = source[Symbol.asyncIterator]();
  let rest = Buffer.alloc(0);
  async function* take(size) {
    while (size > 0) {
      if (!rest.length) { const { value, done } = await chunks.next(); if (done) fail('archive_damaged', 'The archive ends too early'); rest = Buffer.from(value); continue; }
      const part = rest.subarray(0, size); rest = rest.subarray(part.length); size -= part.length;
      yield part;
    }
  }
  const all = async size => { const parts = []; for await (const part of take(size)) parts.push(part); return Buffer.concat(parts); };
  const found = new Map(); let manifest = null;
  for (;;) {
    const head = await all(block);
    if (head.every(byte => byte === 0)) break;
    const field = (offset, length) => head.toString('latin1', offset, offset + length).replace(/[\0 ].*$/s, '');
    const sum = parseInt(field(148, 8), 8), name = head.toString('latin1', 0, 100).replace(/\0.*$/s, ''), size = parseInt(field(124, 12), 8);
    if (sum !== head.reduce((a, b, i) => a + (i >= 148 && i < 156 ? 32 : b), 0)) fail('archive_damaged', 'Damaged tar header');
    if (!entryName.test(name) || head[156] !== 48 || head[345] !== 0 || found.has(name) || manifest) fail('archive_name', 'The archive holds a file that does not belong to a backup');
    if (!Number.isSafeInteger(size) || size < 0) fail('archive_damaged', 'Damaged tar header');
    if (name === manifestName) {
      if (size > 64 * 1024 * 1024) fail('archive_damaged', 'The manifest is too large');
      try { manifest = JSON.parse((await all(size)).toString('utf8')); } catch (e) { fail('archive_damaged', e.message); }
    } else {
      if (name.startsWith('media/')) await mkdir(join(target, 'media'), { recursive: true, mode: 0o700 });
      const hash = createHash('sha256');
      await pipeline(take(size), async function* (parts) { for await (const part of parts) { hash.update(part); yield part; } }, createWriteStream(join(target, name), { flags: 'wx', mode: 0o600, flush: true }));
      found.set(name, `${size}:${hash.digest('hex')}`);
    }
    await all(padding(size).length);
  }
  // Read to the end: only then are the compression's and the encryption's own checks done.
  if (rest.some(byte => byte !== 0)) fail('archive_damaged', 'Unexpected data after the archive');
  for (let next = await chunks.next(); !next.done; next = await chunks.next()) if (Buffer.from(next.value).some(byte => byte !== 0)) fail('archive_damaged', 'Unexpected data after the archive');
  if (manifest?.format !== 1 || !Array.isArray(manifest.files)) fail('archive_damaged', 'The manifest is missing');
  if (!found.has('theater.sqlite') || manifest.files.length !== found.size || manifest.files.some(file => found.get(file.name) !== `${file.size}:${file.sha256}`)) fail('archive_damaged', 'The files do not match the manifest');
  return manifest;
}

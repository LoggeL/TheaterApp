import { randomBytes } from 'node:crypto';
import { chmodSync, lstatSync, mkdirSync, readFileSync, readdirSync, renameSync, rmSync, unlinkSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

// The folder through which the server asks a model (docs/script-editor.md, „Der Auftragsordner“). The
// server has no access to one: it leaves an order there, a small program on the same machine
// (tool/ai_worker.py) takes it to Codex and leaves the answer. Neither knows more of the other than
// these files, and this module knows nothing of what is asked:
//
//   in/<id>.json    an order            run/<id>.json   the order the worker is at
//   out/<id>.json   the answer          cancel/<id>     nobody waits for it any more
//   alive           touched by the worker every ten seconds
//
// Orders and answers are private text. They are there for minutes, for nobody but this user of the
// machine, never in a backup, and nothing of them gets into an error or the log.

const folders = ['in', 'run', 'out', 'cancel'];
const isId = name => /^[a-z0-9]{16,40}$/.test(name);
/** How old the sign of life may be, and when whatever still lies around is thrown away. */
const aliveMs = 45_000, leftoverMs = 15 * 60_000;
const answerMaxBytes = 4 * 1024 * 1024;

export class AiDesk {
  /** `folder` lies beside the database; both sides create what is missing of it. */
  constructor(folder, { now = Date.now } = {}) {
    this.folder = folder; this.now = now;
    this.opened = false; this.pausedUntil = 0;
    this.active = new Set(); this.watchers = new Set(); this.idleListeners = new Set();
  }
  path(kind, id) { return join(this.folder, kind, kind === 'cancel' ? id : `${id}.json`); }
  ids(kind) { return readdirSync(join(this.folder, kind)).map(name => kind === 'cancel' ? name : name.replace(/\.json$/, '')).filter(id => isId(id)); }
  age(path) { return this.now() - lstatSync(path).mtimeMs; }

  /** Makes the folder ready when the server starts. What it finds there belongs to runs nobody remembers. */
  open() {
    if (this.opened) return;
    this.opened = true;
    try {
      this.prepare();
      for (const path of ['', ...folders]) chmodSync(join(this.folder, path), 0o700);
      for (const kind of ['in', 'out']) for (const id of this.ids(kind)) rmSync(this.path(kind, id), { force: true });
      for (const id of this.ids('run')) this.mark(id);
      this.sweep([]);
    } catch (e) { this.complain(e); }
  }
  prepare() { for (const kind of folders) mkdirSync(join(this.folder, kind), { recursive: true, mode: 0o700 }); }
  /** Only what went wrong: the message of a file error is a path, that of a wrong JSON a piece of it. */
  complain(e) { console.error('Auftragsordner:', e.code ?? e.name); }

  /** Whether somebody is there who takes orders. */
  get alive() { try { return Math.abs(this.age(join(this.folder, 'alive'))) <= aliveMs; } catch { return false; } }
  /** Whether an order can be sent right now (worker alive and not paused after a quota limit). */
  get available() { return this.alive && this.now() >= this.pausedUntil; }
  /** Pauses all consumers on this desk after Codex reports a quota limit. */
  pause(ms) { this.pausedUntil = Math.max(this.pausedUntil, this.now() + ms); }
  /** Whether an order sent through this desk is still in flight. */
  get busy() { return this.active.size > 0; }
  /** Registers a provider of active order ids so shared sweeps never delete another consumer's answers. */
  watch(fn) { this.watchers.add(fn); return () => this.watchers.delete(fn); }
  /** Notified via microtask when the desk becomes idle (so synchronous retries take priority). */
  onIdle(fn) { this.idleListeners.add(fn); return () => this.idleListeners.delete(fn); }
  notifyIdle() {
    if (this.active.size || !this.idleListeners.size) return;
    queueMicrotask(() => { if (!this.active.size) for (const fn of this.idleListeners) fn(); });
  }

  /** Leaves an order; its id, or null if that did not work. */
  send({ prompt, schema, effort }) {
    const id = randomBytes(16).toString('hex'), path = this.path('in', id), draft = `${path}.tmp`;
    try {
      this.prepare();
      // Half an order must never be taken.
      writeFileSync(draft, JSON.stringify({ v: 1, id, prompt, schema, effort, at: new Date(this.now()).toISOString() }), { mode: 0o600, flag: 'wx' });
      renameSync(draft, path);
      this.active.add(id);
      return id;
    } catch (e) { this.complain(e); try { unlinkSync(draft); } catch { /* It never was there. */ } return null; }
  }
  /** Whether the worker is at it. */
  running(id) { try { lstatSync(this.path('run', id)); return true; } catch { return false; } }
  /** The answer, once: `{ ok: true, result }` or `{ ok: false, reason }`; null while there is none. */
  take(id) {
    const path = this.path('out', id), failed = { ok: false, reason: 'failed' };
    let info;
    try { info = lstatSync(path); } catch { return null; }
    try {
      if (!info.isFile() || info.size > answerMaxBytes) return failed;
      const answer = JSON.parse(readFileSync(path, 'utf8'));
      if (answer?.v !== 1 || answer.id !== id) return failed;
      return answer.ok === true ? { ok: true, result: answer.result } : { ok: false, reason: ['timeout', 'limit'].includes(answer.reason) ? answer.reason : 'failed' };
    } catch { return failed; } finally {
      this.active.delete(id);
      try { rmSync(path, { recursive: true, force: true }); } catch (e) { this.complain(e); }
      this.notifyIdle();
    }
  }
  /** Nobody waits for this one any more. */
  cancel(id) {
    this.active.delete(id);
    // Still lying there it is gone at once, else the worker has to hear of it.
    try { unlinkSync(this.path('in', id)); this.notifyIdle(); return; } catch (e) { if (e.code !== 'ENOENT') this.complain(e); }
    try { this.mark(id); rmSync(this.path('out', id), { force: true }); } catch (e) { this.complain(e); }
    this.notifyIdle();
  }
  mark(id) { writeFileSync(this.path('cancel', id), '', { mode: 0o600 }); }

  /** Throws away what nobody waits for; `waiting` are the ids somebody does. */
  sweep(waiting = []) {
    const wanted = new Set([...waiting, ...this.active, ...[...this.watchers].flatMap(fn => fn())]);
    for (const kind of folders) {
      let names;
      try { names = readdirSync(join(this.folder, kind)); } catch { continue; }
      for (const name of names) {
        const path = join(this.folder, kind, name), id = name.replace(/\.json$/, '');
        if (wanted.has(id)) continue;
        // An answer to nobody goes at once; the rest may still be of use to the worker.
        try { if ((kind === 'out' && isId(id) && name.endsWith('.json')) || this.age(path) > leftoverMs) rmSync(path, { recursive: true, force: true }); } catch (e) { if (e.code !== 'ENOENT') this.complain(e); }
      }
    }
  }
}

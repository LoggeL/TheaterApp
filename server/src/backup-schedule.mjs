// When to back up, and telling somebody if it does not work. The work itself is done by
// backup-job.mjs in a process of its own, and the way to the second drive by a timer on HomeBox
// (tool/fetch-backup.py). Off unless BACKUP_AGE_RECIPIENT is set.
import { spawn } from 'node:child_process';
import { mkdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import { stat } from 'node:fs/promises';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { backupTime, readConfirmation } from './backup-folder.mjs';
import { berlinDateTime } from './event-notification.mjs';
import { theaterEmailHtml } from './email-template.mjs';

const minuteMs = 60000, hourMs = 60 * minuteMs, dayMs = 24 * hourMs;
// Hourly if something changed, and once a day in any case. A failed or interrupted run waits before
// the next one, so that a server that keeps restarting does not spend its time on backups.
export const schedule = Object.freeze({ everyMs: hourMs, atLeastMs: dayMs, retryMs: 30 * minuteMs, lateMs: 3 * hourMs, mailMs: dayMs });

const causes = {
  ENOSPC: 'Auf der Festplatte des Servers ist nicht genug Platz frei.',
  recipient_invalid: 'Der öffentliche Schlüssel in der Konfiguration ist ungültig.',
  database_damaged: 'Die Datenbank hat die Prüfung nicht bestanden. Bitte sofort nachsehen.',
};

/** Runs backup-job.mjs at the lowest priority. `nice` sets it for all of the process's threads. */
export function spawnJob(onStart = () => {}) {
  return new Promise(done => {
    const child = spawn('nice', ['-n', '19', process.execPath, '--max-old-space-size=128', fileURLToPath(new URL('./backup-job.mjs', import.meta.url))], { stdio: ['ignore', 'pipe', 'inherit'], timeout: hourMs, killSignal: 'SIGKILL' });
    onStart(child);
    let output = '';
    child.stdout.setEncoding('utf8').on('data', text => { output += text; });
    child.on('error', e => done({ error: e.code ?? 'spawn' }));
    child.on('close', (code, signal) => { try { done(JSON.parse(output)); } catch { done({ error: signal ?? `exit_${code}` }); } });
  });
}

export class BackupSchedule {
  constructor({ config, email = null, alertTo = '', appOrigin = null, run = spawnJob, clock = Date.now }) {
    Object.assign(this, { config, email, alertTo, appOrigin, run, clock, running: false, child: null, startedAt: clock() });
    this.stateFile = join(config.work, 'state.json');
    try { this.state = JSON.parse(readFileSync(this.stateFile, 'utf8')); } catch { this.state = {}; }
    if (!this.state || typeof this.state !== 'object') this.state = {};
    if (!this.state.since) this.save({ since: this.clock() });
    this.confirmed = readConfirmation(config.confirmation, this.clock());
  }
  start() { this.timer = setInterval(() => this.tick().catch(e => console.error('Backup:', e.code ?? e.message)), minuteMs); }
  stop() { clearInterval(this.timer); this.child?.kill('SIGKILL'); }
  /** Milliseconds since `at`. A time in the future (the clock was wrong) counts as never. */
  age(at) { const age = this.clock() - (at ?? NaN); return age >= 0 ? age : Infinity; }
  save(change) {
    Object.assign(this.state, change);
    try {
      mkdirSync(this.config.work, { recursive: true, mode: 0o700 });
      writeFileSync(`${this.stateFile}.new`, JSON.stringify(this.state), { mode: 0o600 });
      renameSync(`${this.stateFile}.new`, this.stateFile);
    } catch (e) { console.error('Backup state:', e.code ?? e.message); }
  }

  async tick() {
    this.confirmed = readConfirmation(this.config.confirmation, this.clock()) ?? this.confirmed;
    // A run that hangs must not keep the mail about it back.
    if (!this.running) {
      this.running = true;
      try {
        if (this.age(this.state.triedAt) >= schedule.retryMs && this.age(this.state.checkedAt) >= schedule.everyMs) {
          if (this.age(this.state.at) < schedule.atLeastMs && await this.unchanged()) this.save({ checkedAt: this.clock() });
          else await this.backUp();
        }
      } finally { this.running = false; }
    }
    await this.report();
  }
  /** Whether the last copy is still there and holds everything. SQLite writes to one of these two files. */
  async unchanged() {
    try {
      await stat(join(this.config.folder, this.state.name));
      for (const file of [this.config.database, `${this.config.database}-wal`]) {
        const { mtimeMs } = await stat(file).catch(e => { if (e.code === 'ENOENT') return { mtimeMs: 0 }; throw e; });
        if (mtimeMs > this.state.at - 1000) return false;
      }
      return true;
    } catch { return false; }
  }
  async backUp() {
    this.save({ triedAt: this.clock() });
    const { name, at, size, missing, error } = await this.run(child => { this.child = child; });
    this.child = null;
    if (name) {
      // The copier's time starts with the first backup, there is nothing to copy before.
      this.save({ ...(this.state.at ? {} : { since: at }), at, name, missing, checkedAt: at, triedAt: null, error: null });
      console.log(`Backup: ${name}, ${Math.round(size / 1024)} KiB${missing ? `, ${missing} images missing` : ''}`);
    } else { this.save({ error }); console.error('Backup failed:', error); }
  }

  isLate(at) { return this.age(at) > schedule.lateMs; }
  /** First step: whether the server's own backups have stopped. */
  stopped() { return this.isLate(this.state.checkedAt) && this.isLate(this.state.since); }
  /** Second step: the copier confirms every few minutes that the newest backup is on the drive, also without a new one. */
  copied() {
    const { confirmed, state: { name, at } } = this;
    return !!confirmed && !this.isLate(confirmed.at) && !(confirmed.made < backupTime(name) && this.isLate(at));
  }
  /** What is wrong, in the words of the email. */
  problems() {
    const { at, since, error, missing } = this.state;
    // After a power cut the server is often up before the copier.
    const notCopied = !this.copied() && at && this.isLate(since) && this.age(this.startedAt) >= schedule.retryMs;
    return [
      this.stopped() && `Der Server erstellt keine neuen Sicherungen. ${at ? `Die letzte ist vom ${berlinDateTime(at)}.` : 'Es gibt noch keine.'} ${causes[error] ?? `Letzter Fehler: ${error ?? 'unbekannt'}.`}`,
      notCopied && `Das Kopieren auf das zweite Laufwerk hängt. ${this.confirmed ? `Die letzte Rückmeldung ist vom ${berlinDateTime(this.confirmed.at)}.` : 'Es gibt keine Rückmeldung.'} Meist fehlt das Laufwerk oder es ist voll. Den Grund zeigt auf der HomeBox: journalctl --user -u theater-backup`,
      missing > 0 && `Bilder, die in der Datenbank stehen, aber auf dem Server fehlen: ${missing}. Alles andere ist gesichert.`,
    ].filter(Boolean);
  }
  /** For /api/healthz, which is public: one word. */
  health() { return this.problems().length ? 'error' : this.copied() ? 'ok' : 'pending'; }

  async report() {
    const problems = this.problems();
    if (!this.email?.configured || !this.alertTo || !(problems.length ? this.age(this.state.mailedAt) >= schedule.mailMs : this.state.mailOpen && this.copied())) return;
    if (this.age(this.mailTriedAt) < schedule.retryMs) return;
    this.mailTriedAt = this.clock();
    await this.email.send({ to: this.alertTo, ...backupEmail(problems, this.appOrigin), idempotencyKey: `theater-backup-${this.mailTriedAt}` });
    this.save(problems.length ? { mailedAt: this.clock(), mailOpen: true } : { mailOpen: false });
  }
}

export function backupEmail(problems, appOrigin) {
  const title = problems.length ? 'Die Datensicherung braucht dich.' : 'Die Datensicherung läuft wieder.';
  const body = problems.length ? problems.join(' ') : 'Es gibt wieder eine aktuelle Sicherung. Du musst nichts tun.';
  const footer = problems.length ? 'Diese E-Mail kommt höchstens einmal am Tag, bis die Sicherung wieder läuft. Was zu tun ist, steht in docs/operations.md unter „Backup und Wiederherstellung“.' : 'Diese E-Mail geht an die Adresse, die für die Datensicherung eingerichtet ist.';
  const actionUrl = new URL('/', appOrigin).href;
  return { subject: `Theater-App: ${title.slice(0, -1)}`, text: `${title}\n\n${body}\n\nTheater-App öffnen: ${actionUrl}\n\n${footer}`, html: theaterEmailHtml({ preview: body, eyebrow: 'Datensicherung', title, body, actionLabel: 'Theater-App öffnen', actionUrl, footer }) };
}

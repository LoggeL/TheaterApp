import { randomBytes } from 'node:crypto';
import { AppError, can } from './theater.mjs';
import { aiSourceSnapshot, mayUseStoryAi } from './script-source.mjs';
import { aiActions, aiPromptMaxBytes, buildAiJob, contentHash, resultCount } from './story-ai-prompts.mjs';
import { getAiRun, listAiRuns, saveAiRun } from './story-ai-store.mjs';

// "KI-Hilfe" (docs/script-editor.md): five on-demand AI actions (proofread, logic, figures, strands,
// summary) over the shared AiDesk / Codex CLI worker. Strictly for the owner of a story; never writes
// to the script itself. Completed runs are persisted per (play, action, scope) in `script_ai_runs` so
// the author sees the last run and whether the underlying text has changed since.

export const storyAiLimits = Object.freeze({
  promptBytes: aiPromptMaxBytes,
  perDay: 50,
  /** How long one dispatched order may take, how long an undispatched run may queue, and how long results stay in memory. */
  orderMs: 7 * 60_000,
  runMs: 15 * 60_000,
  queueMs: 30 * 60_000,
  keptMs: 17 * 60_000,
  awayMs: 45_000,
  pauseMs: 10 * 60_000,
  tidyMs: 30 * 60_000,
});

const fail = (status, message, code) => { throw new AppError(status, message, code); };
const isCount = value => Number.isSafeInteger(value) && value >= 0;
const berlinDay = new Intl.DateTimeFormat('sv-SE', { timeZone: 'Europe/Berlin' });
const validSceneId = value => typeof value === 'string' && value.length > 0 && value.length <= 200;

export class StoryAi {
  /** Without a `desk` (ai-desk.mjs) nothing can run, though previously saved runs remain readable. */
  constructor({ desk = null, now = Date.now } = {}) {
    this.desk = desk;
    this.now = now;
    this.runs = new Map();
    this.days = new Map();
    this.pausedUntil = this.swept = 0;
    this.closed = false;
    this.unwatch = desk?.watch?.(() => [...this.runs.values()].filter(run => !run.end && run.order).map(run => run.order));
    this.unidle = desk?.onIdle?.(() => { if (!this.closed) this.dispatchNext(); });
  }

  /** Once at server start; safe to call alongside `SceneStructure.start()` on a shared `AiDesk`. */
  start() { this.desk?.open(); this.watch(); }

  watch() {
    this.busyAt = this.now();
    this.timer ??= setInterval(() => this.tick(), 1000).unref();
  }

  /** Whether a new KI-Hilfe run can start right now. */
  get available() {
    return !this.closed && !!this.desk?.alive && this.now() >= Math.max(this.pausedUntil, this.desk.pausedUntil ?? 0);
  }

  /** Overview for opening the KI menu: availability, active run for this play (if any), and saved last runs. */
  overview(theater, uid, productionId) {
    const { a, source } = aiSourceSnapshot(theater, uid, productionId);
    this.tick();
    const sceneIds = new Set(source.scenes.map(s => s.id));
    const activeEntry = [...this.runs.entries()].find(([, run]) => run.uid === uid && run.productionId === productionId && !run.end);
    const active = activeEntry
      ? { job: activeEntry[0], action: activeEntry[1].action, sceneId: activeEntry[1].sceneId, state: activeEntry[1].state, startedAt: activeEntry[1].startedAt }
      : null;
    const runs = listAiRuns(theater.store, productionId, a.uid)
      .filter(row => row.action !== 'proofread' || sceneIds.has(row.scope))
      .map(row => {
        const sceneId = row.action === 'proofread' ? row.scope : null;
        return {
          action: row.action,
          sceneId,
          at: row.at,
          seq: row.seq,
          changed: contentHash(source, row.action, sceneId) !== row.textHash,
          count: resultCount(row.action, row.result),
        };
      });
    return { available: this.available, active, runs };
  }

  /** Full stored result of the last completed run for `(action, sceneId?)`. */
  last(theater, uid, productionId, { action, sceneId } = {}) {
    const { a, source } = aiSourceSnapshot(theater, uid, productionId);
    if (!aiActions.includes(action)) fail(400, 'Unbekannte KI-Aktion.', 'invalid_action');
    let scope = '', resolvedSceneId = null;
    if (action === 'proofread') {
      if (!validSceneId(sceneId)) fail(400, 'Bitte wähle eine Szene.', 'unknown_scene');
      scope = sceneId;
      resolvedSceneId = sceneId;
    }
    const row = getAiRun(theater.store, productionId, a.uid, action, scope);
    if (!row || (action === 'proofread' && !source.scenes.some(s => s.id === scope))) {
      fail(404, 'Für diese Aktion gibt es noch kein gespeichertes Ergebnis.', 'not_found');
    }
    return {
      action: row.action,
      sceneId: resolvedSceneId,
      at: row.at,
      seq: row.seq,
      changed: contentHash(source, row.action, resolvedSceneId) !== row.textHash,
      result: row.result,
    };
  }

  /** Begins a new on-demand AI run: `{ job, state, action, sceneId, startedAt }`. */
  begin(theater, uid, productionId, body = {}) {
    const { seq, source } = aiSourceSnapshot(theater, uid, productionId);
    const { action, sceneId, seq: clientSeq } = body;
    if (!aiActions.includes(action)) fail(400, 'Unbekannte KI-Aktion.', 'invalid_action');
    if (!isCount(clientSeq)) fail(400, 'Ungültige Angabe des Stands (seq).');
    if (action === 'proofread') {
      if (!validSceneId(sceneId) || !source.scenes.some(s => s.id === sceneId)) fail(400, 'Diese Szene gibt es nicht mehr.', 'unknown_scene');
    } else if (sceneId !== undefined && sceneId !== null) {
      fail(400, 'Diese Aktion prüft immer das ganze Stück.');
    }
    if (clientSeq !== seq) fail(409, 'Das Drehbuch wurde inzwischen geändert. Bitte kurz abgleichen und erneut starten.', 'version_conflict');

    this.tick();
    // Per-account concurrency across all plays (independent of SceneStructure).
    if ([...this.runs.values()].some(run => run.uid === uid && !run.end)) {
      fail(409, 'Es läuft schon eine KI-Prüfung. Bitte warte, bis sie fertig ist.', 'busy');
    }
    const today = berlinDay.format(this.now());
    const used = this.days.get(uid)?.day === today ? this.days.get(uid).runs : 0;
    if (used >= storyAiLimits.perDay) fail(429, 'Für heute sind genug KI-Läufe gelaufen. Morgen geht es weiter.', 'limit');
    const unavailable = () => fail(503, 'Die KI-Hilfe ist gerade nicht erreichbar. Bitte versuche es später noch einmal.', 'unavailable');
    if (!this.available) unavailable();

    const memberNames = theater.store.all('members').map(m => m.name).filter(name => typeof name === 'string');
    const resolvedSceneId = action === 'proofread' ? sceneId : null;
    const built = buildAiJob(source, action, resolvedSceneId, memberNames);
    if (built.error === 'unknown_scene') fail(400, 'Diese Szene gibt es nicht mehr.', 'unknown_scene');
    if (built.error === 'empty_text') {
      fail(400, action === 'proofread' ? 'In dieser Szene steht noch kein Text zum Prüfen.' : 'Im Stück steht noch kein Text zum Prüfen.', 'empty_text');
    }
    if (built.error === 'too_long') fail(413, 'Der Text ist für einen KI-Lauf zu lang.', 'too_long');
    if (built.error) fail(400, 'Ungültige Anfrage.');

    const began = this.now();
    const run = {
      uid,
      productionId,
      store: theater.store,
      action,
      sceneId: resolvedSceneId,
      scope: resolvedSceneId ?? '',
      seq,
      textHash: built.textHash,
      prompt: built.prompt,
      schema: built.schema,
      effort: built.effort,
      parse: built.parse,
      began,
      startedAt: new Date(began).toISOString(),
      dispatchedAt: null,
      endedAt: null,
      order: null,
      state: 'waiting',
      awaySince: null,
      end: null,
    };

    // Keep at most 1 order in-flight on the shared AiDesk so queued jobs never expire on disk.
    if (!this.desk.busy) {
      if (!this.dispatch(run)) unavailable();
    }
    this.days.set(uid, { day: today, runs: used + 1 });
    const job = randomBytes(16).toString('hex');
    this.runs.set(job, run);
    this.watch();
    return { job, state: run.state, action: run.action, sceneId: run.sceneId, startedAt: run.startedAt };
  }

  /** Polls the status of a run: `{ state, action, sceneId, ... }`. */
  look(theater, uid, productionId, job) {
    const { source } = aiSourceSnapshot(theater, uid, productionId);
    const run = this.findChecked(uid, productionId, job);
    if (!run.end) return { state: run.state, action: run.action, sceneId: run.sceneId, startedAt: run.startedAt };
    if (run.end.state === 'done') {
      return { ...run.end, changed: contentHash(source, run.action, run.sceneId) !== run.textHash };
    }
    return run.end;
  }

  /** Cancels an active run (or forgets a finished handle); never deletes persisted last runs. */
  cancel(theater, uid, productionId, job) {
    mayUseStoryAi(theater, uid, productionId);
    const run = this.findChecked(uid, productionId, job);
    if (!run.end && run.order) this.desk.cancel(run.order);
    this.runs.delete(job);
    this.dispatchNext();
    return { ok: true };
  }

  findChecked(uid, productionId, job) {
    this.tick();
    const run = this.runs.get(job);
    return run?.uid === uid && run.productionId === productionId
      ? run
      : fail(404, 'Dieser KI-Lauf ist nicht mehr da.', 'not_found');
  }

  stillAllowed(run) {
    if (this.closed || !run.store) return false;
    const s = run.store;
    const sourceRow = s.db.prepare('SELECT head FROM script_sources WHERE production_id=?').get(run.productionId);
    const storyRow = s.db.prepare('SELECT owner_uid FROM script_stories WHERE production_id=?').get(run.productionId);
    const account = s.account(run.uid);
    const memberActive = account?.personId != null && s.get('members', account.personId)?.active === true;
    if (!sourceRow || storyRow?.owner_uid !== run.uid || !account || account.status !== 'approved' || !memberActive || !can(account, 'author')) return false;
    if (run.action === 'proofread' && !(JSON.parse(sourceRow.head).scenes ?? []).some(x => x.id === run.sceneId)) return false;
    return true;
  }

  dispatch(run) {
    // Re-check ownership/account/draft/scene right before sending a queued run to OpenAI.
    if (!this.stillAllowed(run)) return false;
    const order = this.desk.send({ prompt: run.prompt, schema: run.schema, effort: run.effort });
    if (!order) return false;
    run.order = order;
    run.dispatchedAt = this.now();
    // Free prompt memory once handed to the desk.
    run.prompt = run.schema = null;
    return true;
  }

  dispatchNext() {
    if (this.closed || !this.desk || this.desk.busy || !this.available) return;
    for (const run of this.runs.values()) {
      if (run.end || run.order) continue;
      if (!this.dispatch(run)) this.finishFail(run, 'failed');
      return;
    }
  }

  follow(run) {
    if (run.end) return;
    const { desk } = this, now = this.now();
    if (!run.order) {
      if (now - run.began >= storyAiLimits.queueMs) return this.finishFail(run, 'timeout');
      run.awaySince = desk.alive ? null : run.awaySince ?? now;
      if (run.awaySince !== null && now - run.awaySince >= storyAiLimits.awayMs) return this.finishFail(run, 'failed');
      if (!desk.busy && this.available && !this.dispatch(run)) return this.finishFail(run, 'failed');
      return;
    }
    const answer = desk.take(run.order);
    if (answer) return this.read(run, answer);
    if (now - run.dispatchedAt >= storyAiLimits.runMs) {
      desk.cancel(run.order);
      return this.finishFail(run, 'timeout');
    }
    if (desk.running(run.order)) run.state = 'running';
    run.awaySince = desk.alive ? null : run.awaySince ?? now;
    if (run.awaySince !== null && now - run.awaySince >= storyAiLimits.awayMs) {
      desk.cancel(run.order);
      this.finishFail(run, 'failed');
    }
  }

  read(run, { ok, reason, result }) {
    if (!ok) {
      if (reason === 'limit') {
        this.pausedUntil = this.now() + storyAiLimits.pauseMs;
        this.desk?.pause?.(storyAiLimits.pauseMs);
      }
      return this.finishFail(run, reason === 'timeout' ? 'timeout' : 'failed');
    }
    const parsed = run.parse(result);
    if (!parsed) return this.finishFail(run, 'failed');
    if (this.closed || !run.store) return this.finishFail(run, 'failed');

    const at = new Date(this.now()).toISOString();
    let saved = false;
    try {
      run.store.transaction(() => {
        if (!this.stillAllowed(run)) return;
        saveAiRun(run.store, {
          productionId: run.productionId,
          ownerUid: run.uid,
          action: run.action,
          scope: run.scope,
          at,
          seq: run.seq,
          textHash: run.textHash,
          result: parsed,
        });
        saved = true;
      });
    } catch (e) {
      console.error('KI-Hilfe:', run.action, e.code ?? e.name);
      return this.finishFail(run, 'failed');
    }
    if (!saved) return this.finishFail(run, 'failed');

    run.endedAt = this.now();
    run.end = { state: 'done', action: run.action, sceneId: run.sceneId, at, seq: run.seq, changed: false, result: parsed };
    run.prompt = run.schema = run.parse = run.store = null;
  }

  finishFail(run, reason) {
    console.error('KI-Hilfe:', run.action, reason);
    run.endedAt = this.now();
    run.end = { state: 'failed', action: run.action, sceneId: run.sceneId, reason };
    run.prompt = run.schema = run.parse = run.store = null;
  }

  tick() {
    const now = this.now();
    for (const [job, run] of this.runs) {
      try { this.follow(run); } catch (e) {
        if (run.order) this.desk?.cancel(run.order);
        this.finishFail(run, 'failed');
        console.error('KI-Hilfe:', run.action, e.code ?? e.name);
      }
      if (run.end && now - (run.dispatchedAt ?? run.endedAt ?? run.began) >= storyAiLimits.keptMs) this.runs.delete(job);
    }
    this.dispatchNext();
    if (this.desk && now - this.swept >= 60_000) {
      this.swept = now;
      this.desk.sweep([...this.runs.values()].filter(run => !run.end && run.order).map(run => run.order));
    }
    if (this.timer && !this.runs.size && now - this.busyAt >= storyAiLimits.tidyMs) {
      clearInterval(this.timer);
      this.timer = null;
    }
  }

  close() {
    this.closed = true;
    clearInterval(this.timer);
    this.timer = null;
    this.unwatch?.();
    this.unidle?.();
    for (const run of this.runs.values()) if (!run.end && run.order) this.desk?.cancel(run.order);
    this.runs.clear();
  }
}

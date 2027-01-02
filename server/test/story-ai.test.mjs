import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdirSync, mkdtempSync, readFileSync, readdirSync, renameSync, rmSync, utimesSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { AiDesk } from '../src/ai-desk.mjs';
import { SceneStructure } from '../src/scene-structure.mjs';
import { StoryAi, storyAiLimits } from '../src/story-ai.mjs';
import { apiFeatures } from '../src/theater.mjs';
import { createScript, createScriptTables, deleteScriptDraft } from '../src/script-source.mjs';
import { purgeExpired } from '../src/retention.mjs';
import { aiWorker } from './helpers/ai-worker.mjs';
import { author, desk, serve, writers } from './script-fixture.mjs';

// End-to-end tests for "KI-Hilfe" (docs/script-editor.md): all 5 actions, last-run persistence,
// staleness, access control, dual-consumer shared AiDesk, mid-run deletion races, account deletion,
// and 90-day retention. All plays are invented.

const minute = 60_000;
const dayMs = 24 * 60 * minute;
let plays = 0;

function office(t) {
  const data = mkdtempSync(join(tmpdir(), 'theater-story-ai-test-')), folder = join(data, 'ai');
  t.after(() => rmSync(data, { recursive: true, force: true }));
  let ahead = 0;
  const now = () => Date.now() + ahead;
  const all = kind => readdirSync(join(folder, kind)).filter(name => !name.startsWith('.')).sort();
  const beat = () => {
    mkdirSync(folder, { recursive: true, mode: 0o700 });
    writeFileSync(join(folder, 'alive'), '');
    utimesSync(join(folder, 'alive'), now() / 1000, now() / 1000);
  };
  const worker = {
    beat, all,
    wait: (ms, away = false) => { ahead += ms; if (!away) beat(); },
    take() {
      const [name] = all('in');
      assert.ok(name, 'an order is waiting in in/');
      renameSync(join(folder, 'in', name), join(folder, 'run', name));
      return JSON.parse(readFileSync(join(folder, 'run', name), 'utf8'));
    },
    put(id, answer) {
      writeFileSync(join(folder, 'out', `${id}.tmp`), typeof answer === 'string' ? answer : JSON.stringify({ v: 1, id, ...answer }));
      renameSync(join(folder, 'out', `${id}.tmp`), join(folder, 'out', `${id}.json`));
      rmSync(join(folder, 'run', `${id}.json`), { force: true });
    },
    answer(result) { const order = worker.take(); worker.put(order.id, { ok: true, result }); return order; },
    fail(reason) { const order = worker.take(); worker.put(order.id, { ok: false, reason }); return order; },
    clear() {
      for (const id of all('cancel')) {
        for (const kind of ['in', 'run', 'out']) rmSync(join(folder, kind, `${id}.json`), { force: true });
        rmSync(join(folder, 'cancel', id), { force: true });
      }
    },
  };
  const open = () => {
    const aiDesk = new AiDesk(folder, { now });
    const structure = new SceneStructure({ desk: aiDesk, now });
    const storyAi = new StoryAi({ desk: aiDesk, now });
    structure.start();
    storyAi.start();
    t.after(() => { structure.close(); storyAi.close(); });
    return { aiDesk, structure, storyAi };
  };
  return { data, folder, worker, open, now };
}

async function play(t, { worked = true } = {}) {
  const all = writers(t), { theater, action, people, store } = all, where = office(t);
  for (const name of ['Jana Beispiel', 'Ruben Muster']) action({ action: 'member.save', name });
  people.alia = action({ action: 'member.save', name: 'Alia' }).id;
  theater.session({ uid: 'alia', name: 'Alia', email: 'alia@example.com', email_verified: true });
  action({ action: 'account.approve', uid: 'alia', personId: people.alia, version: 1, role: 'member', permissions: ['author'] });
  author(all, 'sam');

  const beginPlay = (uid, title) => {
    const { id } = createScript(theater, uid, { title, requestId: `ai-${++plays}` });
    desk(theater, uid, id).save([
      { op: 'role.insert', id: 'anna', name: 'Anna', actor: 'Ruben Muster', description: 'Geheime Rolle' },
      { op: 'role.insert', id: 'bruno', name: 'Bruno' },
      { op: 'scene.insert', id: 's1', after: null, number: '1', title: 'Im Garten', setting: 'Morgens' },
      { op: 'scene.insert', id: 's2', after: 's1', number: '2', title: 'Am Tor', draft: 'Anna: Wo ist Janas Brief?' },
      { op: 'block.insert', id: 'b1', sceneId: 's1', after: null, kind: 'direction', roles: [], text: 'Anna kommt herein.' },
      { op: 'block.insert', id: 'b2', sceneId: 's1', after: 'b1', kind: 'dialogue', roles: ['anna'], text: 'Das ist wirklch komisch, Jana.' },
      { op: 'block.insert', id: 'b3', sceneId: 's1', after: 'b2', kind: 'dialogue', roles: ['bruno'], text: 'Ich bin der Bäcker vom Dorf.' },
      { op: 'block.insert', id: 'b4', sceneId: 's1', after: 'b3', kind: 'direction', roles: [], text: 'Bruno geht links ab.' },
      { op: 'note.insert', id: 'n1', on: 'scene', target: 's1', text: 'Geheime Notiz' },
      { op: 'card.insert', id: 'c1', kind: 'page', title: 'Geheime Karte' },
    ]);
    return id;
  };
  const id = beginPlay('sam', 'Das Gartengeheimnis');
  const second = beginPlay('sam', 'Zweites Stück');
  const hers = beginPlay('alia', 'Alias Stück');

  const { aiDesk, structure, storyAi } = where.open();
  if (worked) where.worker.beat();
  const log = [];
  for (const name of ['log', 'error', 'warn', 'info']) t.mock.method(console, name, (...said) => log.push(said.join(' ')));
  const api = await serve(t, { theater, scriptService: all.service, structure, storyAi });
  const seqOf = (uid = 'sam', production = id) => desk(theater, uid, production).read().source.seq;
  const overview = (uid = 'sam', production = id) => api(uid)('GET', `/productions/${production}/script/ai`);
  const last = (qs, uid = 'sam', production = id) => api(uid)('GET', `/productions/${production}/script/ai/last?${qs}`);
  const ask = (body = {}, uid = 'sam', production = id) => api(uid)('POST', `/productions/${production}/script/ai`, { ...('seq' in body ? {} : { seq: seqOf(uid, production) }), ...body });
  const look = (job, uid = 'sam', production = id) => api(uid)('GET', `/productions/${production}/script/ai/jobs/${job}`);
  const drop = (job, uid = 'sam', production = id) => api(uid)('DELETE', `/productions/${production}/script/ai/jobs/${job}`);

  const start = async (body, uid = 'sam', production = id) => {
    const res = await ask(body, uid, production);
    assert.equal(res.status, 200, JSON.stringify(res.body));
    assert.match(res.body.job, /^[a-z0-9]{16,40}$/);
    assert.equal(res.body.state, 'waiting');
    return res.body.job;
  };

  return { ...all, ...where, id, second, hers, aiDesk, structure, storyAi, api, seqOf, overview, last, ask, look, drop, start, log, store };
}
const refused = ({ status, body }) => [status, body.code];

const sampleAnswers = {
  proofread: {
    befunde: [{ zeile: 'Z2', kategorie: 'rechtschreibung', stelle: 'wirklch', umfeld: null, ersatz: 'wirklich', erklaerung: 'Tippfehler.' }],
  },
  logic: {
    befunde: [{ art: 'auftritt', titel: 'Bruno geht ohne Auftritt ab', beschreibung: 'Bruno war nicht hereingekommen.', stellen: [{ szene: 'S1', zeile: 'Z4', zitat: 'Bruno geht links ab.' }] }],
  },
  figures: {
    figuren: [{ rolle: 'R2', name: 'Bruno', vorschlaege: [{ feld: 'job', wert: 'Bäcker', belege: [{ szene: 'S1', zeile: 'Z3', zitat: 'Ich bin der Bäcker vom Dorf.' }] }] }],
  },
  strands: {
    straenge: [{ titel: 'Der Brief', frage: 'Wo ist der Brief?', einsatz: '', konflikt: '', ausgang: '', beschreibung: 'Anna sucht.', schritte: [{ titel: 'Suche', beschreibung: 'Am Tor', szene: 'S2', schritt: 'setup' }] }],
    ereignisse: [{ titel: 'Brief fehlt', wann: '', beschreibung: 'Vor Szene 2.', szene: null }],
  },
  summary: {
    logline: 'Anna sucht im Garten und am Tor nach einem Brief.',
    expose: 'Anna spricht mit Bruno und sucht dann Person1s Brief.',
    szenen: [
      { szene: 'S1', inhalt: 'Anna und Bruno im Garten.' },
      { szene: 'S2', inhalt: 'Anna sucht am Tor nach Person1s Brief.' },
    ],
  },
};

test('feature flag and owner-only availability flag on source/changes/restore', async t => {
  assert.ok(apiFeatures.includes('storyAi'));
  const { api, id, theater, worker, storyAi } = await play(t, { worked: false });
  const flags = async () => [
    (await api('sam')('GET', `/productions/${id}/script/source`)).body.ai,
    (await api('sam')('GET', `/productions/${id}/script/changes?since=0`)).body.ai,
  ];
  assert.deepEqual(await flags(), [false, false]);
  assert.deepEqual((await api('sam')('GET', `/productions/${id}/script/ai`)).body, { available: false, active: null, runs: [] });

  worker.beat();
  assert.deepEqual(await flags(), [true, true]);
  assert.equal(storyAi.available, true);

  // Open script (no story owner) gets no `ai` field and 403 on all AI routes.
  const openId = createScript(theater, 'robin', { title: 'Offen', requestId: 'ai-open' }).id;
  const openSrc = (await api('robin')('GET', `/productions/${openId}/script/source`)).body;
  assert.equal('ai' in openSrc, false);
  assert.equal((await api('robin')('GET', `/productions/${openId}/script/ai`)).status, 403);
  assert.equal((await api('robin')('POST', `/productions/${openId}/script/ai`, { action: 'logic', seq: 0 })).status, 403);
});

test('all 5 actions run end-to-end, persist last runs across restart, and track changed accurately', async t => {
  const { worker, start, look, overview, last, id, theater, folder, now, service, store, log } = await play(t);

  // Run all 5 actions
  for (const [action, body, wantCount] of [
    ['proofread', { action: 'proofread', sceneId: 's1' }, 1],
    ['logic', { action: 'logic' }, 1],
    ['figures', { action: 'figures' }, 1],
    ['strands', { action: 'strands' }, 2],
    ['summary', { action: 'summary' }, 2],
  ]) {
    const job = await start(body);
    assert.equal((await overview()).body.active.job, job);
    const order = worker.take();
    assert.equal((await look(job)).body.state, 'running');
    assert.equal((await overview()).body.active.state, 'running');
    worker.put(order.id, { ok: true, result: sampleAnswers[action] });
    const done = (await look(job)).body;
    assert.equal(done.state, 'done');
    assert.equal(done.changed, false);
    assert.equal(done.action, action);
    if (action === 'summary') assert.ok(done.result.synopsis.includes('Janas Brief'));
    const ov = (await overview()).body;
    assert.equal(ov.active, null);
    const meta = ov.runs.find(r => r.action === action);
    assert.equal(meta.count, wantCount);
    assert.equal(meta.changed, false);
  }
  assert.deepEqual(log, []);

  // Editing notes or adopting a figure card does NOT flip changed!
  desk(theater, 'sam', id).save([
    { op: 'note.insert', id: 'n2', on: 'scene', target: 's1', text: 'Noch eine Notiz' },
    { op: 'card.insert', id: 'figure:bruno', kind: 'figure', role: 'bruno', job: 'Bäcker' },
    { op: 'scene.update', id: 's1', rev: 1, set: { summary: 'Übernommen' } },
  ]);
  for (const run of (await overview()).body.runs) assert.equal(run.changed, false, run.action);

  // Editing a block in s1 flips proofread(s1) AND whole-script actions to changed: true!
  desk(theater, 'sam', id).save([{ op: 'block.update', id: 'b2', rev: 1, set: { text: 'Das ist wirklich komisch, Jana.' } }]);
  for (const run of (await overview()).body.runs) assert.equal(run.changed, true, run.action);

  // Last runs survive server restart (fresh StoryAi instance on same Store)!
  const desk2 = new AiDesk(folder, { now });
  const ai2 = new StoryAi({ desk: desk2, now });
  ai2.start();
  t.after(() => ai2.close());
  const api2 = await serve(t, { theater, scriptService: service, storyAi: ai2 });
  const ov2 = (await api2('sam')('GET', `/productions/${id}/script/ai`)).body;
  assert.equal(ov2.runs.length, 5);
  const lastProof = (await api2('sam')('GET', `/productions/${id}/script/ai/last?action=proofread&sceneId=s1`)).body;
  assert.equal(lastProof.action, 'proofread');
  assert.equal(lastProof.sceneId, 's1');
  assert.equal(lastProof.changed, true);
  assert.equal(lastProof.result.findings[0].replacement, 'wirklich');
  assert.equal((await last('action=proofread&sceneId=s2')).status, 404);
  // Nothing leaked into audit or pushJobs
  assert.ok(!JSON.stringify([store.db.prepare('SELECT * FROM audit').all(), store.all('pushJobs')]).includes('wirklch'));
});

test('failed or cancelled run does NOT overwrite previous successful last run', async t => {
  const { worker, start, look, last, drop } = await play(t);
  const first = await start({ action: 'logic' });
  worker.answer(sampleAnswers.logic);
  assert.equal((await look(first)).body.state, 'done');

  // Second run fails
  const second = await start({ action: 'logic' });
  worker.fail('failed');
  assert.deepEqual((await look(second)).body, { state: 'failed', action: 'logic', sceneId: null, reason: 'failed' });
  assert.equal((await last('action=logic')).body.result.findings[0].title, 'Bruno geht ohne Auftritt ab');

  // Third run cancelled
  const third = await start({ action: 'logic' });
  worker.take();
  assert.deepEqual((await drop(third)).body, { ok: true });
  assert.deepEqual(refused(await look(third)), [404, 'not_found']);
  assert.equal((await last('action=logic')).body.result.findings[0].title, 'Bruno geht ohne Auftritt ab');
});

test('validation, seq version_conflict, per-account busy across productions, daily limit, and access control', async t => {
  const { worker, ask, start, look, drop, overview, last, id, second, hers, seqOf, storyAi, action, store } = await play(t);

  // Bad inputs
  assert.deepEqual(refused(await ask({ action: 'bogus' })), [400, 'invalid_action']);
  assert.deepEqual(refused(await ask({ action: 'proofread' })), [400, 'unknown_scene']);
  assert.deepEqual(refused(await ask({ action: 'proofread', sceneId: 'nope' })), [400, 'unknown_scene']);
  assert.equal((await ask({ action: 'logic', sceneId: 's1' })).status, 400);
  assert.equal((await ask({ action: 'logic', seq: 'bad' })).status, 400);
  assert.deepEqual(refused(await ask({ action: 'logic', seq: seqOf() + 5 })), [409, 'version_conflict']);
  assert.deepEqual(refused(await last('action=bogus')), [400, 'invalid_action']);
  assert.deepEqual(refused(await last('action=proofread')), [400, 'unknown_scene']);

  // Non-owners rejected BEFORE input validation
  for (const uid of ['kim', 'robin', 'admin', 'alia']) {
    const res = await ask({ action: 'bogus', seq: -1 }, uid, id);
    assert.ok([403, 404].includes(res.status), `${uid}: ${res.status}`);
    assert.notEqual(res.body.code, 'invalid_action');
  }
  assert.equal((await ask({ action: 'logic', seq: 1 }, 'sam', hers)).status, 404);

  // Per-account busy across productions, while `active` is scoped per production (Contract #2)
  const job = await start({ action: 'logic' }, 'sam', id);
  assert.deepEqual(refused(await ask({ action: 'summary' }, 'sam', second)), [409, 'busy']);
  assert.equal((await overview('sam', id)).body.active.job, job);
  assert.equal((await overview('sam', second)).body.active, null);

  // Another author cannot access Sam's job
  for (const uid of ['alia', 'admin', 'robin', 'kim']) {
    assert.ok([403, 404].includes((await look(job, uid, id)).status));
    assert.ok([403, 404].includes((await drop(job, uid, id)).status));
  }
  assert.deepEqual(refused(await look(job, 'sam', second)), [404, 'not_found']);

  // Cancel frees busy
  await drop(job);
  worker.clear();

  // Daily limit (50 per Berlin day)
  const today = new Intl.DateTimeFormat('sv-SE', { timeZone: 'Europe/Berlin' }).format(Date.now());
  storyAi.days.set('sam', { day: today, runs: storyAiLimits.perDay });
  assert.deepEqual(refused(await ask({ action: 'logic' })), [429, 'limit']);
  // Another author has her own quota
  const aliaJob = await start({ action: 'logic' }, 'alia', hers);
  await drop(aliaJob, 'alia', hers);
  worker.clear();
  // Next Berlin day resets quota
  worker.wait(dayMs);
  const nextJob = await start({ action: 'logic' });
  // Revoking author permission immediately locks job access (404 hides private draft; removing script -> 403)
  let { version } = store.account('sam');
  action({ action: 'account.permissions', uid: 'sam', permissions: ['script'], known: ['events', 'script', 'author'], version });
  assert.equal((await look(nextJob)).status, 404);
  assert.equal((await overview()).status, 404);
  ({ version } = store.account('sam'));
  action({ action: 'account.permissions', uid: 'sam', permissions: [], known: ['events', 'script', 'author'], version });
  assert.equal((await look(nextJob)).status, 403);
  assert.equal((await overview()).status, 403);
});

test('shared AiDesk: 1-in-flight queue, SceneStructure priority on retry, safe cross-sweeps, and shared quota pause', async t => {
  const { worker, api, id, hers, start, look, structure, storyAi, aiDesk } = await play(t);

  // Start a Gliedern (SceneStructure) run first -> desk is busy with 1 order in in/
  const structRes = await api('sam')('POST', `/productions/${id}/script/structure`, { sceneId: 's1', text: 'Anna: Hallo.' });
  assert.equal(structRes.status, 200);
  const structJob = structRes.body.job;
  assert.equal(worker.all('in').length, 1);
  assert.equal(aiDesk.busy, true);

  // Start a StoryAi run while Gliedern is active -> queued in memory, NOT written to in/!
  const aiJob = await start({ action: 'logic' }, 'alia', hers);
  assert.equal(worker.all('in').length, 1, 'at most 1 order on disk while busy');
  assert.equal((await look(aiJob, 'alia', hers)).body.state, 'waiting');

  // Gliedern gets bad words -> retries synchronously BEFORE queued StoryAi dispatches!
  worker.answer({ zeilen: [{ art: 'dialog', rolle: 'Anna', text: 'Falsch.' }] });
  assert.equal((await api('sam')('GET', `/productions/${id}/script/structure/${structJob}`)).body.state, 'waiting');
  assert.equal(worker.all('in').length, 1);
  const retryOrder = worker.take();
  assert.equal(retryOrder.effort, 'medium', 'SceneStructure retry jumped ahead');
  assert.ok(retryOrder.prompt.includes('Gliedere'));

  // Sweep from StoryAi must NOT delete SceneStructure's ready out/ file!
  worker.put(retryOrder.id, { ok: true, result: { zeilen: [{ art: 'dialog', rolle: 'Anna', text: 'Hallo.' }] } });
  storyAi.swept = 0;
  storyAi.tick();
  assert.equal(worker.all('out').length, 1, 'StoryAi sweep preserved SceneStructure answer');

  // SceneStructure finishes -> desk becomes idle -> queued StoryAi dispatches automatically!
  assert.equal((await api('sam')('GET', `/productions/${id}/script/structure/${structJob}`)).body.state, 'done');
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(worker.all('in').length, 1, 'queued StoryAi dispatched once desk idle');
  const aiOrder = worker.take();
  assert.ok(aiOrder.prompt.includes('Logikfehler'));

  // Sweep from SceneStructure must NOT delete StoryAi's ready out/ file!
  worker.put(aiOrder.id, { ok: true, result: sampleAnswers.logic });
  structure.swept = 0;
  structure.tick();
  assert.equal(worker.all('out').length, 1, 'SceneStructure sweep preserved StoryAi answer');
  assert.equal((await look(aiJob, 'alia', hers)).body.state, 'done');

  // Shared quota limit pauses BOTH SceneStructure and StoryAi!
  const limitJob = await start({ action: 'summary' });
  worker.fail('limit');
  assert.equal((await look(limitJob)).body.state, 'failed');
  assert.deepEqual([storyAi.available, structure.available], [false, false]);
  worker.wait(storyAiLimits.pauseMs);
  assert.deepEqual([storyAi.available, structure.available], [true, true]);
});

test('mid-run draft deletion, mid-run scene deletion, scene delete cleanup, account deletion, retention, and tidyAiRuns', async t => {
  const { worker, start, look, last, overview, id, second, theater, store, action, tick } = await play(t);

  // 1. Mid-run draft deletion: tick() must discard result and write ZERO orphan rows!
  const draftJob = await start({ action: 'logic' }, 'sam', second);
  const draftOrder = worker.take();
  deleteScriptDraft(theater, 'sam', second, { seq: desk(theater, 'sam', second).read().source.seq });
  worker.put(draftOrder.id, { ok: true, result: sampleAnswers.logic });
  // Trigger tick directly
  const rowsBefore = store.db.prepare('SELECT * FROM script_ai_runs WHERE production_id=?').all(second);
  assert.equal(rowsBefore.length, 0);
  // Wait for tick
  worker.wait(1000);
  // Triggering overview on `id` calls `storyAi.tick()`
  await overview('sam', id);
  assert.equal(store.db.prepare('SELECT * FROM script_ai_runs WHERE production_id=?').all(second).length, 0, 'no orphan row after mid-run draft delete');

  // 2. Mid-run scene deletion for proofread -> discards without persisting orphan!
  desk(theater, 'sam', id).save([
    { op: 'scene.insert', id: 'sTemp', after: 's2', number: '3', title: 'Kurz' },
    { op: 'block.insert', id: 'bTemp', sceneId: 'sTemp', after: null, kind: 'dialogue', roles: ['anna'], text: 'Hallo Welt.' },
  ]);
  const tempJob = await start({ action: 'proofread', sceneId: 'sTemp' });
  const tempOrder = worker.take();
  desk(theater, 'sam', id).save([{ op: 'scene.delete', id: 'sTemp' }]);
  worker.put(tempOrder.id, { ok: true, result: { befunde: [] } });
  assert.equal((await look(tempJob)).body.state, 'failed');
  assert.equal(store.db.prepare("SELECT * FROM script_ai_runs WHERE scope='sTemp'").all().length, 0);

  // 3. Completed proofread run is cleaned up when its scene is later deleted!
  const pJob = await start({ action: 'proofread', sceneId: 's2' });
  worker.answer({ befunde: [] });
  assert.equal((await look(pJob)).body.state, 'done');
  assert.equal((await last('action=proofread&sceneId=s2')).status, 200);
  desk(theater, 'sam', id).save([{ op: 'scene.delete', id: 's2' }]);
  assert.equal(store.db.prepare("SELECT * FROM script_ai_runs WHERE production_id=? AND scope='s2'").all(id).length, 0);

  // 4. Retention purges runs older than 90 days while keeping fresh ones!
  const lJob = await start({ action: 'logic' });
  worker.answer(sampleAnswers.logic);
  assert.equal((await look(lJob)).body.state, 'done');
  const sJob = await start({ action: 'summary' });
  worker.answer({ logline: 'Kurz.', expose: 'Länger.', szenen: [{ szene: 'S1', inhalt: 'Garten.' }] });
  assert.equal((await look(sJob)).body.state, 'done');

  // Backdate `logic` to 95 days ago
  const oldAt = new Date(Date.now() - 95 * dayMs).toISOString();
  store.db.prepare("UPDATE script_ai_runs SET at=? WHERE production_id=? AND action='logic'").run(oldAt, id);
  const purged = await purgeExpired(theater, { now: new Date() });
  assert.equal(purged.storyAiRuns, 1);
  assert.equal((await last('action=logic')).status, 404);
  assert.equal((await last('action=summary')).status, 200);

  // 5. tidyAiRuns cleans up orphan / wrong-owner / deleted-scene rows at startup!
  store.db.prepare('INSERT INTO script_ai_runs VALUES(?,?,?,?,?,?,?,?)').run('ghost-play', 'sam', 'logic', '', new Date().toISOString(), 1, 'h', '{"findings":[]}');
  store.db.prepare('INSERT INTO script_ai_runs VALUES(?,?,?,?,?,?,?,?)').run(id, 'alia', 'logic', '', new Date().toISOString(), 1, 'h', '{"findings":[]}');
  store.db.prepare('INSERT INTO script_ai_runs VALUES(?,?,?,?,?,?,?,?)').run(id, 'sam', 'proofread', 'deleted-scene', new Date().toISOString(), 1, 'h', '{"sceneId":"deleted-scene","inDraft":false,"findings":[]}');
  createScriptTables(store);
  assert.deepEqual(store.db.prepare('SELECT production_id, owner_uid, action, scope FROM script_ai_runs').all().map(r => ({ ...r })), [
    { production_id: id, owner_uid: 'sam', action: 'summary', scope: '' },
  ]);

  // 6. Account deletion deletes all script_ai_runs of that owner (B1)!
  tick(1000);
  await theater.deleteAccount('admin', 'sam', store.account('sam').version);
  assert.equal(store.db.prepare("SELECT * FROM script_ai_runs WHERE owner_uid='sam'").all().length, 0);
});

test('works end-to-end with the mock aiWorker helper and cancelling a queued undispatched job', async t => {
  const all = writers(t), { theater } = all;
  author(all, 'sam');
  const { id } = createScript(theater, 'sam', { title: 'Im Hafen', requestId: 'ai-worker-1' });
  desk(theater, 'sam', id).save([
    { op: 'role.insert', id: 'mia', name: 'Mia' },
    { op: 'scene.insert', id: 's1', after: null, number: '1', title: 'Am Kai' },
    { op: 'block.insert', id: 'b1', sceneId: 's1', after: null, kind: 'dialogue', roles: ['mia'], text: 'Das Schiff legt ab.' },
  ]);
  const dir = mkdtempSync(join(tmpdir(), 'theater-ai-helper-'));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const mock = aiWorker(dir, order => (order.prompt.includes('Zusammenfassung')
    ? { result: { logline: 'Ein Schiff legt ab.', expose: 'Mia sieht ein Schiff ablegen.', szenen: [{ szene: 'S1', inhalt: 'Mia beobachtet die Abfahrt.' }] } }
    : { result: { zeilen: [{ art: 'dialog', rolle: 'Mia', text: 'Das Schiff legt ab.' }] } }));
  t.after(() => mock.stop());
  const aiDesk = new AiDesk(dir);
  const structure = new SceneStructure({ desk: aiDesk });
  const storyAi = new StoryAi({ desk: aiDesk });
  structure.start();
  storyAi.start();
  t.after(() => { structure.close(); storyAi.close(); });
  const api = await serve(t, { theater, scriptService: all.service, structure, storyAi });

  const seq = desk(theater, 'sam', id).read().source.seq;
  const started = await api('sam')('POST', `/productions/${id}/script/ai`, { action: 'summary', seq });
  assert.equal(started.status, 200);
  let polled;
  for (let i = 0; i < 60; i++) {
    polled = (await api('sam')('GET', `/productions/${id}/script/ai/jobs/${started.body.job}`)).body;
    if (polled.state === 'done' || polled.state === 'failed') break;
    await new Promise(r => setTimeout(r, 25));
  }
  assert.equal(polled.state, 'done');
  assert.equal(polled.result.logline, 'Ein Schiff legt ab.');
  assert.equal(mock.orders.length, 1);
  // Cancelling a queued undispatched job removes it cleanly without touching disk
  mock.alive = true;
  aiDesk.active.add('0'.repeat(32));
  const queued = await api('sam')('POST', `/productions/${id}/script/ai`, { action: 'summary', seq });
  assert.equal(queued.status, 200);
  assert.equal((await api('sam')('DELETE', `/productions/${id}/script/ai/jobs/${queued.body.job}`)).status, 200);
  assert.equal(mock.orders.length, 1);
  aiDesk.active.delete('0'.repeat(32));
});

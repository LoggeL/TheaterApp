import test from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, lstatSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, renameSync, rmSync, symlinkSync, unlinkSync, utimesSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { AiDesk } from '../src/ai-desk.mjs';
import { SceneStructure, structureLimits } from '../src/scene-structure.mjs';
import { createScript } from '../src/script-source.mjs';
import { author, desk, serve, writers } from './script-fixture.mjs';

// "Gliedern" from the request to the lines, with a worker made of a few file operations in place of
// tool/ai_worker.py. All scenes are invented.

const text = 'Mia kommt.\nmi: Kalt heute …\nto - Geht so.\nBOTE: Ein Brief für Jana Beispiel!\nLICHT: Blau.';
const roles = ['Mia', 'Tom'];
/** What a good model answers to it. Jana is in the ensemble. */
const good = { zeilen: [
  { art: 'regie', rolle: null, text: 'Mia kommt.' }, { art: 'dialog', rolle: 'Mia', text: 'Kalt heute ...' }, { art: 'dialog', rolle: 'Tom', text: 'Geht so.' },
  { art: 'dialog', rolle: 'BOTE', text: 'Ein Brief für Person1!' }, { art: 'regie', rolle: null, text: 'LICHT: Blau.' },
] };
const bad = { zeilen: [{ art: 'regie', rolle: null, text: 'Mia kommt herein.' }] };
const lines = [
  { kind: 'direction', role: null, text: 'Mia kommt.' }, { kind: 'dialogue', role: 'Mia', text: 'Kalt heute …' }, { kind: 'dialogue', role: 'Tom', text: 'Geht so.' },
  { kind: 'dialogue', role: 'BOTE', text: 'Ein Brief für Jana Beispiel!' }, { kind: 'direction', role: null, text: 'LICHT: Blau.' },
];
const minute = 60_000;
let plays = 0;

/** The folder of the orders with a clock of its own, and somebody who answers when told to. */
function office(t) {
  const data = mkdtempSync(join(tmpdir(), 'theater-ai-test-')), folder = join(data, 'ai'), began = Date.now();
  t.after(() => rmSync(data, { recursive: true, force: true }));
  let ahead = 0;
  const now = () => Date.now() + ahead, all = kind => readdirSync(join(folder, kind)).filter(name => !name.startsWith('.')).sort();
  const beat = () => { mkdirSync(folder, { recursive: true, mode: 0o700 }); writeFileSync(join(folder, 'alive'), ''); utimesSync(join(folder, 'alive'), now() / 1000, now() / 1000); };
  const worker = {
    beat, all,
    /** Lets time pass; the worker is there all the while, unless it is `away`. */
    wait: (ms, away = false) => { ahead += ms; if (!away) beat(); },
    /** Takes the next order and says what it is. */
    take() { const [name] = all('in'); assert.ok(name, 'an order is waiting'); renameSync(join(folder, 'in', name), join(folder, 'run', name)); return JSON.parse(readFileSync(join(folder, 'run', name), 'utf8')); },
    put(id, answer) { writeFileSync(join(folder, 'out', `${id}.tmp`), typeof answer === 'string' ? answer : JSON.stringify({ v: 1, id, ...answer })); renameSync(join(folder, 'out', `${id}.tmp`), join(folder, 'out', `${id}.json`)); rmSync(join(folder, 'run', `${id}.json`), { force: true }); },
    answer(result) { const order = worker.take(); worker.put(order.id, { ok: true, result }); return order; },
    fail(reason) { const order = worker.take(); worker.put(order.id, { ok: false, reason }); return order; },
    /** What the real one does with cancelled orders. */
    clear() { for (const id of all('cancel')) { for (const kind of ['in', 'run', 'out']) rmSync(join(folder, kind, `${id}.json`), { force: true }); unlinkSync(join(folder, 'cancel', id)); } },
  };
  const open = () => { const structure = new SceneStructure({ desk: new AiDesk(folder, { now }), now }); structure.start(); t.after(() => structure.close()); return structure; };
  return { data, folder, worker, open, now, began };
}

/** A play of Sam's with one scene, a second author with one of her own, and people in the ensemble. */
async function play(t, { worked = true } = {}) {
  const all = writers(t), { theater, action, people, store } = all, where = office(t);
  for (const name of ['Jana Beispiel', 'Ruben Muster']) action({ action: 'member.save', name });
  people.alia = action({ action: 'member.save', name: 'Alia' }).id;
  theater.session({ uid: 'alia', name: 'Alia', email: 'alia@example.com', email_verified: true });
  action({ action: 'account.approve', uid: 'alia', personId: people.alia, version: 1, role: 'member', permissions: ['author'] });
  author(all, 'sam');
  const begin = (uid, title) => {
    const { id } = createScript(theater, uid, { title, requestId: `lines-${++plays}` });
    desk(theater, uid, id).save([
      { op: 'role.insert', id: 'x', name: 'Xaver' }, { op: 'role.insert', id: 'mia', name: 'Mia', actor: 'Ruben Muster', description: 'Geheime Tochter' }, { op: 'role.insert', id: 'tom', name: 'Tom' },
      { op: 'scene.insert', id: 's1', after: null, number: '1', title: 'Am geheimen Ufer', summary: 'Geheimer Plan', draft: text },
      { op: 'block.insert', id: 'l1', sceneId: 's1', after: null, kind: 'dialogue', roles: ['tom'], text: 'Alte Zeile' }, { op: 'block.insert', id: 'l2', sceneId: 's1', after: 'l1', kind: 'dialogue', roles: ['mia'], text: 'Noch eine' },
      { op: 'note.insert', id: 'n1', on: 'scene', target: 's1', text: 'Geheime Notiz' }, { op: 'card.insert', id: 'c1', kind: 'page', title: 'Geheime Karte' },
    ]);
    return id;
  };
  const id = begin('sam', 'Das geheime Stück'), hers = begin('alia', 'Ihr Stück');
  const structure = where.open(); if (worked) where.worker.beat();
  // Whatever is written to the log during the test.
  const log = []; for (const name of ['log', 'error', 'warn', 'info']) t.mock.method(console, name, (...said) => log.push(said.join(' ')));
  const api = await serve(t, { theater, scriptService: all.service, structure });
  const path = (job = '', production = id) => `/productions/${production}/script/structure${job && `/${job}`}`;
  const ask = (body = {}, uid = 'sam', production = id) => api(uid)('POST', path('', production), { sceneId: 's1', text, ...body });
  const look = (job, uid = 'sam', production = id) => api(uid)('GET', path(job, production)), drop = (job, uid = 'sam', production = id) => api(uid)('DELETE', path(job, production));
  /** Asks and says which job it is. */
  const start = async (...args) => { const { status, body } = await ask(...args); assert.equal(status, 200, JSON.stringify(body)); assert.match(body.job, /^[a-z0-9]{16,40}$/); assert.deepEqual(body, { job: body.job, state: 'waiting' }); return body.job; };
  return { ...all, ...where, id, hers, structure, api, ask, look, drop, start, path, log, store };
}
const refused = ({ status, body }) => [status, body.code];

test('free text becomes lines with the words of the author', async t => {
  const { worker, start, look, folder, log, store } = await play(t);
  const job = await start();
  assert.deepEqual(await look(job), { status: 200, body: { state: 'waiting' } });
  const order = worker.take();
  assert.deepEqual((await look(job)).body, { state: 'running' });
  worker.put(order.id, { ok: true, result: good });
  assert.deepEqual((await look(job)).body, { state: 'done', lines });
  // It can be fetched again, and nothing is left in the folder or anywhere else.
  assert.deepEqual((await look(job)).body, { state: 'done', lines });
  for (const kind of ['in', 'run', 'out', 'cancel']) assert.deepEqual(worker.all(kind), [], kind);
  assert.deepEqual(readdirSync(folder).sort(), ['alive', 'cancel', 'in', 'out', 'run']);
  assert.deepEqual(log, []);
  assert.ok(!JSON.stringify([store.db.prepare('SELECT * FROM audit').all(), store.all('pushJobs')]).includes('Kalt heute'));
});

test('the order has the text and the names of the roles, and nothing else of the play', async t => {
  const { worker, start, folder } = await play(t);
  await start();
  const [name] = worker.all('in');
  assert.equal(lstatSync(join(folder, 'in', name)).mode & 0o777, 0o600);
  for (const path of ['', 'in', 'run', 'out', 'cancel']) assert.equal(lstatSync(join(folder, path)).mode & 0o777, 0o700, path);
  const order = worker.take();
  assert.deepEqual(Object.keys(order).sort(), ['at', 'effort', 'id', 'prompt', 'schema', 'v']);
  assert.deepEqual([order.v, `${order.id}.json`, order.effort, Math.abs(Date.parse(order.at) - Date.now()) < minute], [1, name, 'low', true]);
  assert.match(order.id, /^[a-z0-9]{16,40}$/);
  assert.ok(order.prompt.endsWith(`\n\n${text.replace('Jana Beispiel', 'Person1')}`));
  // Those of the scene come first.
  assert.match(order.prompt, /Bekannte Rollen: Mia, Tom, Xaver\. /);
  assert.ok(!/\b(Jana|Beispiel|Ruben|Muster|Alte Zeile|Noch eine|Ufer|Sam)\b|geheim/i.test(order.prompt), order.prompt);
  assert.deepEqual([order.schema.required, order.schema.additionalProperties, order.schema.properties.zeilen.items.properties.art.enum], [['zeilen'], false, ['dialog', 'regie']]);
});

test('an answer with other words gets one more try, which takes its time', async t => {
  const { worker, start, look, log } = await play(t);
  let job = await start();
  const first = worker.answer(bad);
  assert.deepEqual((await look(job)).body, { state: 'waiting' });
  const second = worker.take();
  assert.notEqual(second.id, first.id);
  assert.deepEqual([first.effort, second.effort], ['low', 'medium']);
  assert.ok(second.prompt.length > first.prompt.length && second.prompt.split('\n\n').at(-1) === first.prompt.split('\n\n').at(-1));
  assert.deepEqual((await look(job)).body, { state: 'running' });
  worker.put(second.id, { ok: true, result: good });
  assert.deepEqual((await look(job)).body, { state: 'done', lines });
  // Twice wrong is enough, and what it was is not said anywhere.
  job = await start();
  worker.answer(bad); await look(job); worker.answer(bad);
  assert.deepEqual((await look(job)).body, { state: 'failed', reason: 'words' });
  assert.deepEqual([worker.all('in'), log], [[], ['Gliedern: words']]);
});

test('an answer in another form is none', async t => {
  const { worker, start, look, folder, log } = await play(t);
  for (const result of [null, 'Mia kommt.', { zeilen: 'Mia kommt.' }, { zeilen: [{ art: 'lied', rolle: null, text }] }, { zeilen: [{ art: 'regie', text }] }, { zeilen: [null] }, { lines: [] }]) {
    const job = await start();
    worker.answer(result); await look(job); worker.answer(result);
    assert.deepEqual((await look(job)).body, { state: 'failed', reason: 'failed' }, JSON.stringify(result));
  }
  // Files that are no answers: broken, for another order, of another version, too large, a link, a folder.
  for (const file of [id => `{"v":1,"id":"${id}","ok":true,"result":"Kalt heute`, () => '', () => '[]', () => JSON.stringify({ v: 1, id: 'a'.repeat(32), ok: true, result: good }), id => JSON.stringify({ v: 2, id, ok: true, result: good }), id => JSON.stringify({ v: 1, id, ok: 'ja', result: good }), id => JSON.stringify({ v: 1, id, ok: true, result: good }).padEnd(4 * 1024 * 1024 + 1)]) {
    const job = await start(), { id } = worker.take();
    worker.put(id, file(id));
    assert.deepEqual((await look(job)).body, { state: 'failed', reason: 'failed' });
  }
  const elsewhere = join(folder, 'elsewhere.json'); let job = await start(), { id } = worker.take();
  writeFileSync(elsewhere, JSON.stringify({ v: 1, id, ok: true, result: good })); symlinkSync(elsewhere, join(folder, 'out', `${id}.json`));
  assert.deepEqual((await look(job)).body, { state: 'failed', reason: 'failed' });
  assert.ok(existsSync(elsewhere));
  job = await start(); ({ id } = worker.take());
  mkdirSync(join(folder, 'out', `${id}.json`));
  assert.deepEqual((await look(job)).body, { state: 'failed', reason: 'failed' });
  assert.deepEqual(worker.all('out'), []);
  assert.ok(log.every(line => line === 'Gliedern: failed'), log.join('\n'));
});

test('without a worker nothing begins, and the author sees it beforehand', async t => {
  const { worker, ask, api, id, structure, start, look, folder } = await play(t, { worked: false });
  const told = async () => [(await api('sam')('GET', `/productions/${id}/script/source`)).body.structure, (await api('sam')('GET', `/productions/${id}/script/changes?since=0`)).body.structure];
  assert.deepEqual([await told(), refused(await ask())], [[false, false], [503, 'unavailable']]);
  worker.beat();
  assert.deepEqual(await told(), [true, true]);
  // Its sign of life may be 45 seconds old.
  worker.wait(44_000, true);
  assert.equal(structure.available, true);
  worker.wait(2_000, true);
  assert.deepEqual([await told(), refused(await ask())], [[false, false], [503, 'unavailable']]);
  worker.beat();
  await start();
  // One that has ended takes it away.
  rmSync(join(folder, 'alive'));
  assert.deepEqual(await told(), [false, false]);
  assert.deepEqual(worker.all('in').length, 1);
});

test('a server without a folder for orders says that nobody is there', async t => {
  const all = writers(t); author(all, 'sam');
  const { id } = createScript(all.theater, 'sam', { title: 'Am See', requestId: 'lines-none' }), api = await serve(t, { theater: all.theater, scriptService: all.service });
  assert.equal((await api('sam')('GET', `/productions/${id}/script/source`)).body.structure, false);
  assert.deepEqual(refused(await api('sam')('POST', `/productions/${id}/script/structure`, { sceneId: 's1', text })), [503, 'unavailable']);
  assert.deepEqual(refused(await api('sam')('GET', `/productions/${id}/script/structure/${'a'.repeat(32)}`)), [404, 'not_found']);
  assert.deepEqual(refused(await api('sam')('DELETE', `/productions/${id}/script/structure/${'a'.repeat(32)}`)), [404, 'not_found']);
});

test('a worker that goes away during a run', async t => {
  const { worker, start, look, folder } = await play(t);
  // Started anew it takes what is waiting.
  let job = await start();
  rmSync(join(folder, 'alive'));
  assert.deepEqual((await look(job)).body, { state: 'waiting' });
  worker.wait(30_000, true);
  assert.deepEqual((await look(job)).body, { state: 'waiting' });
  worker.wait(10_000); worker.answer(good);
  assert.deepEqual((await look(job)).body, { state: 'done', lines });
  // It stays away: the order is taken back.
  job = await start(); worker.take();
  worker.wait(46_000, true);
  assert.deepEqual((await look(job)).body, { state: 'running' });
  worker.wait(46_000, true);
  assert.deepEqual((await look(job)).body, { state: 'failed', reason: 'failed' });
  assert.equal(worker.all('cancel').length, 1);
});

test('what the worker says went wrong', async t => {
  const { worker, start, look, ask, structure } = await play(t);
  for (const [said, reason] of [['timeout', 'timeout'], ['failed', 'failed'], ['Kalt heute', 'failed']]) {
    const job = await start(); worker.fail(said);
    assert.deepEqual((await look(job)).body, { state: 'failed', reason });
    assert.deepEqual(worker.all('in'), [], 'no second try');
  }
  // Codex has had enough for now: nobody is asked for a while.
  const job = await start(); worker.fail('limit');
  assert.deepEqual((await look(job)).body, { state: 'failed', reason: 'failed' });
  assert.deepEqual([structure.available, refused(await ask())], [false, [503, 'unavailable']]);
  worker.wait(structureLimits.pauseMs);
  assert.equal(structure.available, true);
  await start();
});

test('a run takes fifteen minutes at most and is forgotten after seventeen', async t => {
  const { worker, start, look, structure } = await play(t);
  let job = await start();
  const { id } = worker.take();
  worker.wait(15 * minute - 5000);
  assert.deepEqual((await look(job)).body, { state: 'running' });
  worker.wait(5000);
  assert.deepEqual((await look(job)).body, { state: 'failed', reason: 'timeout' });
  assert.deepEqual(worker.all('cancel'), [id], 'the worker hears of it');
  worker.clear();
  worker.wait(2 * minute);
  assert.deepEqual(refused(await look(job)), [404, 'not_found']);
  // A wrong answer after more than eight minutes gets no second try: that would take too long.
  job = await start(); worker.wait(8 * minute + 5000); worker.answer(bad);
  assert.deepEqual([(await look(job)).body, worker.all('in')], [{ state: 'failed', reason: 'words' }, []]);
  // The lines are there until then, too, and the text is no longer in memory.
  job = await start(); worker.answer(good); await look(job);
  worker.wait(16 * minute);
  assert.equal((await look(job)).body.state, 'done');
  assert.ok(!JSON.stringify([...structure.runs.values()].map(({ end, ...rest }) => rest)).includes('Kalt heute'));
  worker.wait(minute);
  assert.deepEqual(refused(await look(job)), [404, 'not_found']);
  assert.equal(structure.runs.size, 0);
});

test('a run goes on without anybody looking', async t => {
  const { worker, start, structure } = await play(t);
  await start();
  worker.answer(bad);
  for (let i = 0; i < 40 && !worker.all('in').length; i++) await new Promise(resolve => setTimeout(resolve, 100));
  worker.answer(good);
  for (let i = 0; i < 40 && ![...structure.runs.values()][0].end; i++) await new Promise(resolve => setTimeout(resolve, 100));
  assert.equal([...structure.runs.values()][0].end.state, 'done');
});

test('a run can be called off, before and while it is worked on, and afterwards', async t => {
  const { worker, start, look, drop } = await play(t);
  let job = await start();
  assert.deepEqual(await drop(job), { status: 200, body: { ok: true } });
  assert.deepEqual([worker.all('in'), worker.all('cancel'), refused(await look(job)), refused(await drop(job))], [[], [], [404, 'not_found'], [404, 'not_found']]);
  job = await start();
  const { id } = worker.take();
  await drop(job);
  assert.deepEqual(worker.all('cancel'), [id]);
  // Too late to stop it: the answer to nobody is thrown away.
  worker.put(id, { ok: true, result: good }); worker.clear(); worker.wait(2 * minute);
  job = await start();
  assert.deepEqual([worker.all('out'), worker.all('in').length], [[], 1], 'and the next one can begin');
  worker.answer(good); await look(job);
  assert.deepEqual((await drop(job)).body, { ok: true });
  assert.deepEqual([worker.all('cancel'), refused(await look(job))], [[], [404, 'not_found']]);
});

test('two accounts have a run each, and nobody gets at that of the other', async t => {
  const { worker, start, look, drop, ask, id, hers } = await play(t);
  const his = await start();
  assert.deepEqual(refused(await ask()), [409, 'busy']);
  const other = await start({ text: 'Mia: Nur meins.' }, 'alia', hers);
  for (const [uid, production, job] of [['alia', hers, his], ['alia', id, his], ['sam', id, other], ['sam', hers, other], ['sam', hers, his], ['kim', id, his], ['robin', id, his], ['admin', id, his]]) for (const way of [look, drop]) {
    const { status, body } = await way(job, uid, production);
    assert.ok([403, 404].includes(status), `${uid} ${status}`);
    assert.ok(!JSON.stringify(body).includes('meins'));
  }
  // One after the other, each gets their own.
  const first = worker.take(); assert.ok(first.prompt.includes('Mia: Nur meins.') !== first.prompt.includes('Kalt heute'));
  const mine = { zeilen: [{ art: 'dialog', rolle: 'Mia', text: 'Nur meins.' }] }, of = order => order.prompt.includes('Nur meins.') ? mine : good;
  worker.put(first.id, { ok: true, result: of(first) });
  const second = worker.take(); worker.put(second.id, { ok: true, result: of(second) });
  assert.deepEqual((await look(other, 'alia', hers)).body, { state: 'done', lines: [{ kind: 'dialogue', role: 'Mia', text: 'Nur meins.' }] });
  assert.deepEqual((await look(his)).body, { state: 'done', lines });
  await start();
});

test('who may ask, and for what', async t => {
  const { ask, hers, worker, action, store, look, start } = await play(t);
  // Without the right, without a part in the play, and not without the story being theirs.
  assert.deepEqual([refused(await ask({}, 'kim')), refused(await ask({}, 'robin')), refused(await ask({}, 'admin')), refused(await ask({}, 'alia')), refused(await ask({}, 'sam', hers)), refused(await ask({}, 'sam', 'nie'))].map(([status]) => status), [403, 404, 404, 404, 404, 404]);
  for (const body of [{ text: 7 }, { sceneId: '' }, { sceneId: 7 }, { sceneId: 'x'.repeat(201) }, { text: undefined }]) assert.equal((await ask(body)).status, 400, JSON.stringify(body));
  assert.deepEqual([refused(await ask({ text: ' \n ' })), refused(await ask({ text: 'a'.repeat(30_001) }))], [[400, 'empty_text'], [413, 'too_long']]);
  assert.deepEqual(worker.all('in'), []);
  // A scene that has not reached the server yet is one all the same.
  const job = await start({ sceneId: 'neu', text: 'a'.repeat(30_000) });
  assert.match(worker.take().prompt, /Bekannte Rollen: Xaver, Mia, Tom\. /);
  // Whoever is no author any more loses the run as well.
  const { version } = store.account('sam');
  action({ action: 'account.permissions', uid: 'sam', permissions: [], known: ['events', 'script', 'author'], version });
  assert.equal((await look(job)).status, 403);
});

test('only the owner of a story hears whether it works', async t => {
  const { api, theater, structure } = await play(t);
  // A play all who edit scripts write together: it has no owner, so nobody can hand it over.
  const { id } = createScript(theater, 'robin', { title: 'Offen', requestId: 'lines-open' });
  const { body } = await api('robin')('GET', `/productions/${id}/script/source`);
  assert.ok(body.source && !('structure' in body));
  assert.ok(!('structure' in (await api('robin')('GET', `/productions/${id}/script/changes?since=0`)).body));
  assert.deepEqual((await api('robin')('POST', `/productions/${id}/script/structure`, { sceneId: 's1', text })).status, 403);
  assert.equal(structure.runs.size, 0);
});

test('a hundred scenes a day', async t => {
  const { worker, start, ask, drop, structure, now, hers } = await play(t);
  await drop(await start());
  const day = new Intl.DateTimeFormat('sv-SE', { timeZone: 'Europe/Berlin' }).format(now());
  assert.deepEqual(structure.days.get('sam'), { day, runs: 1 });
  structure.days.get('sam').runs = 99;
  await drop(await start());
  assert.deepEqual(refused(await ask()), [429, 'limit']);
  await start({}, 'alia', hers);
  worker.wait(24 * 60 * minute);
  await start();
});

test('after a restart nobody knows of the runs from before, and nothing is left of them', async t => {
  const { worker, start, look, structure, open, theater, id, service } = await play(t);
  const running = await start(), order = worker.take();
  // Struck down: it could not tell the worker, and an answer comes in after it.
  clearInterval(structure.timer);
  worker.put('b'.repeat(32), { ok: true, result: good });
  const next = open(), api = await serve(t, { theater, scriptService: service, structure: next });
  assert.deepEqual([worker.all('in'), worker.all('out'), worker.all('cancel')], [[], [], [order.id]]);
  assert.deepEqual(refused(await api('sam')('GET', `/productions/${id}/script/structure/${running}`)), [404, 'not_found']);
  worker.clear();
  const { body } = await api('sam')('POST', `/productions/${id}/script/structure`, { sceneId: 's1', text });
  worker.answer(good);
  assert.deepEqual((await api('sam')('GET', `/productions/${id}/script/structure/${body.job}`)).body, { state: 'done', lines });
  // Stopped in an orderly way it takes back what is waiting.
  await api('sam')('POST', `/productions/${id}/script/structure`, { sceneId: 's1', text });
  next.close();
  assert.deepEqual([worker.all('in'), next.available], [[], false]);
  assert.equal((await look(running)).status, 200, 'the old one would still have it');
});

test('whatever lies around is thrown away after a quarter of an hour', async t => {
  const { worker, folder, structure } = await play(t), old = 'c'.repeat(20);
  for (const kind of ['in', 'run', 'out', 'cancel']) writeFileSync(join(folder, kind, kind === 'cancel' ? old : `${old}.json.tmp`), 'Kalt heute');
  writeFileSync(join(folder, 'run', `${old}.json`), 'Kalt heute');
  writeFileSync(join(folder, 'out', `${old}.json`), 'Kalt heute');
  worker.wait(2 * minute); structure.tick();
  assert.deepEqual(['in', 'run', 'out', 'cancel'].map(kind => worker.all(kind).length), [1, 2, 1, 1], 'an answer to nobody goes at once');
  worker.wait(14 * minute); structure.tick();
  assert.deepEqual(['in', 'run', 'out', 'cancel'].map(kind => worker.all(kind).length), [0, 0, 0, 0]);
  // And then nobody looks any more.
  assert.ok(structure.timer);
  worker.wait(20 * minute); structure.tick();
  assert.equal(structure.timer, null);
});

test('a folder nobody can write to is no reason to fail', async t => {
  const { data, folder, now } = office(t), said = t.mock.method(console, 'error', () => {});
  writeFileSync(folder, 'eine Datei');
  const broken = new AiDesk(folder, { now });
  broken.open();
  assert.deepEqual([broken.alive, broken.send({ prompt: 'Kalt heute', schema: {}, effort: 'low' }), broken.take('a'.repeat(32)), broken.running('a'.repeat(32))], [false, null, null, false]);
  broken.cancel('a'.repeat(32)); broken.sweep([]);
  assert.ok(said.mock.calls.length && said.mock.calls.every(({ arguments: [, what] }) => /^E[A-Z]+$/.test(what)), JSON.stringify(said.mock.calls.map(c => c.arguments)));
  assert.deepEqual(readdirSync(data), ['ai']);
});

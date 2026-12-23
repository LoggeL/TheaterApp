import test from 'node:test';
import assert from 'node:assert/strict';
import { toScriptDocument } from '../src/mobile-scripts.mjs';
import { purgeExpired, retention } from '../src/retention.mjs';
import { productionEnsemble } from '../src/theater.mjs';
import { ScriptFocusBridge } from '../src/script-focus.mjs';
import { planImport } from '../src/website-team.mjs';
import { MediaService } from '../src/media.mjs';
import { createScript, deleteScriptDraft, publishScript, restoreScript, saveScriptOps, scriptChanges, scriptEditions, scriptSource, scriptVersion, startScript, takeOverScript } from '../src/script-source.mjs';
import { seedExampleScript } from '../fixtures/example-script.mjs';
import { oddTable, plainTable, random, row, serve, writers } from './script-fixture.mjs';

let n = 0;
/** Working with one play as `uid`, always from its present state unless `base` says otherwise. */
function desk(theater, uid, id) {
  const read = () => scriptSource(theater, uid, id);
  return {
    read, id,
    block: text => read().source.blocks.find(b => b.text === text),
    save: (ops, { base = read().source.seq, live, batchId = `batch-${++n}` } = {}) => saveScriptOps(theater, uid, id, { batchId, base, ops: [ops].flat(), ...(live === undefined ? {} : { live }) }),
    publish: (note, seq = read().source.seq) => publishScript(theater, uid, id, { seq, note }),
    restore: (which, seq = read().source.seq) => restoreScript(theater, uid, id, { ...which, seq }),
    changes: (since, editing) => scriptChanges(theater, uid, id, { since: String(since), editing }),
  };
}
const insert = (id, sceneId, after, text, extra = {}) => ({ op: 'block.insert', id, sceneId, after, kind: 'dialogue', roles: ['r1'], text, microphone: '', ...extra });
const update = (b, set) => ({ op: 'block.update', id: b.id, rev: b.rev, set });
/** The published document, and a play that was taken over. */
const shown = (store, id) => store.get('scripts', id);
async function takenOver(t, rows = plainTable()) {
  const all = writers(t, { rows }), { theater, service } = all;
  theater.importScript('admin', { id: 'garten', title: 'Der Garten' }, toScriptDocument('garten', rows));
  await takeOverScript(theater, 'admin', 'garten', service);
  return { ...all, sam: desk(theater, 'sam', 'garten'), robin: desk(theater, 'robin', 'garten') };
}
/** A play written in the app: two roles, two scenes, some lines. */
function written(t) {
  const all = writers(t), { theater } = all, { id } = createScript(theater, 'sam', { title: 'Neues Stück', subtitle: 'Eine Komödie', requestId: `new-${++n}` });
  const sam = desk(theater, 'sam', id);
  sam.save([{ op: 'role.insert', id: 'r1', name: 'Mia' }, { op: 'role.insert', id: 'r2', name: 'Tom', actor: 'Gast' },
    { op: 'scene.insert', id: 's-eins', after: null, number: '1', title: 'Am See' }, { op: 'scene.insert', id: 's-zwei', after: 's-eins', number: '2' },
    insert('l1', 's-eins', null, 'Mia kommt.', { kind: 'direction', roles: [] }), insert('l2', 's-eins', 'l1', 'Kalt heute.'), insert('l3', 's-eins', 'l2', 'Sehr.', { roles: ['r2'] }), insert('l4', 's-zwei', null, 'Zusammen!', { roles: ['r1', 'r2'] })]);
  return { ...all, id, sam, robin: desk(theater, 'robin', id) };
}

test('two people write at the same time and end up with the same script', async t => {
  const { sam, robin, people } = await takenOver(t), { source } = robin.read(), [a, b] = ['Die Tomaten sind weg.', 'Schon wieder?'].map(sam.block);
  const first = sam.save([update(a, { text: 'Die Gurken sind weg.' }), insert('neu', '1', b.id, 'Von Sam', { roles: ['ANNA'] })]);
  // Robin knows nothing of it: another field of the same line, another line, a line behind the same one.
  const second = robin.save([update(a, { microphone: '5' }), update(b, { text: 'Nein!' }), insert('auch', '1', b.id, 'Von Robin', { roles: ['BRUNO'] })], { base: source.seq });
  assert.deepEqual([first.rejected, second.rejected], [[], []]);
  assert.deepEqual(second.batches.map(x => [x.seq, x.by]), [[source.seq + 1, { id: people.sam, name: 'Sam' }], [source.seq + 2, { id: people.robin, name: 'Robin' }]]);
  const now = sam.read().source;
  assert.equal(now.seq, source.seq + 2);
  assert.deepEqual([now.blocks.find(x => x.id === a.id).text, now.blocks.find(x => x.id === a.id).microphone], ['Die Gurken sind weg.', '5']);
  assert.deepEqual(now.blocks.filter(x => x.text.startsWith('Von')).map(x => x.id), ['auch', 'neu']);
  // Sam hears of it, and only of it.
  assert.deepEqual(sam.changes(first.seq).batches, second.batches.slice(1));
  assert.deepEqual(sam.changes(second.seq).batches, []);
});

test('the same field changed by two is a conflict that shows the present line', async t => {
  const { sam, robin } = await takenOver(t), line = sam.block('Schon wieder?'), base = sam.read().source.seq;
  sam.save(update(line, { text: 'Schon wieder!' }));
  const { rejected, batches, seq } = robin.save([update(line, { text: 'Immer noch?' }), update(sam.block('Ich war es nicht.'), { text: 'Ich doch nicht.' })], { base });
  assert.deepEqual(rejected.map(x => [x.index, x.reason, x.current.text, x.current.rev]), [[0, 'conflict', 'Schon wieder!', 2]]);
  assert.deepEqual(Object.keys(rejected[0].current).sort(), ['id', 'kind', 'microphone', 'rev', 'roles', 'sceneId', 'text']);
  assert.deepEqual(batches.at(-1).ops.map(o => o.set.text), ['Ich doch nicht.'], 'the rest of the batch went through');
  assert.equal(robin.save([update(rejected[0].current, { text: 'Immer noch?' })], { base: seq }).rejected.length, 0);
});

test('a batch sent twice counts once, and its id is good for nothing else', async t => {
  const { sam, robin, store } = await takenOver(t), base = sam.read().source.seq, line = sam.block('Schon wieder?');
  const ops = [insert('neu', '1', null, 'Einmal', { roles: ['ANNA'] }), update(line, { text: 'x' }), { op: 'block.delete', ids: ['weg'] }], first = sam.save(ops, { base, batchId: 'eins' });
  robin.save(insert('spaeter', '1', 'neu', 'Danach', { roles: ['ANNA'] }));
  const second = sam.save(ops, { base, batchId: 'eins' });
  assert.deepEqual(second.rejected, first.rejected);
  assert.deepEqual(first.rejected.map(x => [x.index, x.reason]), [[2, 'missing']]);
  assert.deepEqual(second.batches[0], first.batches[0]);
  assert.equal(second.batches.length, 2);
  assert.equal(sam.read().source.blocks.filter(b => b.text === 'Einmal').length, 1);
  assert.throws(() => sam.save([insert('b', '1', null, 'y')], { base, batchId: 'eins' }), { status: 409, code: 'request_reused' });
  assert.throws(() => robin.save(ops, { base, batchId: 'eins' }), { status: 409, code: 'request_reused' });
  assert.equal(store.db.prepare('SELECT count(*) AS n FROM requests WHERE result LIKE \'%batches%\'').get().n, 0);
  assert.equal(store.db.prepare("SELECT count(*) AS n FROM audit WHERE action LIKE 'script.ops%'").get().n, 0, 'saving goes on all the time and is no matter of the audit');
});

test('batches say what took effect, so every device can follow', async t => {
  const { sam, robin } = await takenOver(t), base = sam.read().source.seq, [a, b] = ['Die Tomaten sind weg.', 'Schon wieder?'].map(sam.block);
  sam.save({ op: 'block.delete', ids: [b.id] });
  const { batches } = robin.save([insert('neu', '1', b.id, 'Hinter dem Gelöschten', { roles: ['ANNA'] }), { op: 'block.move', ids: [b.id, a.id], sceneId: '2', after: null }, update(b, { text: 'weg' })], { base });
  assert.deepEqual(batches.at(-1).ops.map(o => [o.op, o.after, o.ids]), [['block.insert', a.id, undefined], ['block.move', null, [a.id]]]);
  // A batch of which nothing was left is there all the same: its sender waits for it.
  const none = robin.save(update(b, { text: 'weg' }));
  assert.deepEqual([none.batches.map(x => x.ops), none.rejected[0].reason], [[[]], 'missing']);
  // Deleted and undone, also from another device: with all it had.
  const back = robin.save(insert(b.id, '1', a.id, b.text, { roles: b.roles }));
  assert.equal(back.batches[0].ops[0].rev, 2);
});

test('a device that is too far behind starts again from the whole script', async t => {
  const { sam, store, theater } = await takenOver(t), { seq } = sam.read().source, [line] = sam.read().source.blocks;
  assert.deepEqual(Object.keys(sam.changes(0)).sort(), ['editors', 'published', 'reset', 'seq'], 'before the takeover');
  assert.equal(sam.changes(seq + 5).reset, true, 'ahead of the server, after a restored backup of the database');
  sam.save(update(line, { text: 'x' })); sam.save(update(line, { microphone: '1' }));
  assert.equal(sam.changes(seq).batches.length, 2);
  store.db.prepare('DELETE FROM script_batches WHERE seq=?').run(seq + 1);
  assert.equal(sam.changes(seq).reset, true);
  assert.equal(sam.changes(seq + 1).batches.length, 1);
  const saved = sam.save(insert('neu', '1', null, 'Trotzdem', { roles: ['ANNA'] }), { base: 0 });
  assert.deepEqual([saved.reset, saved.batches, saved.rejected, saved.seq], [true, [], [], seq + 3], 'what it wrote is saved');
  for (const since of [undefined, '', '-1', '1.5', 'x']) assert.throws(() => scriptChanges(theater, 'sam', 'garten', { since }), { status: 400 });
});

test('who writes where is seen for half a minute, by others with the right only', async t => {
  const { sam, robin, people, tick, action } = await takenOver(t), { seq, blocks: [line] } = sam.read().source;
  assert.deepEqual(sam.changes(seq, line.id).editors, []);
  assert.deepEqual(robin.changes(seq).editors, [{ id: people.sam, name: 'Sam', blockId: line.id }]);
  assert.deepEqual(sam.read().editors, [{ id: people.robin, name: 'Robin', blockId: null }]);
  tick(20000); sam.changes(seq);
  tick(20000);
  assert.deepEqual([sam.read().editors, robin.read().editors.map(e => [e.id, e.blockId])], [[], [[people.sam, null]]]);
  action({ action: 'account.permissions', uid: 'sam', permissions: [], known: ['events', 'script'], version: 3 });
  assert.deepEqual(robin.read().editors, []);
});

test('a new play is created once and is a draft', t => {
  const { theater, store } = writers(t), create = (requestId, extra) => createScript(theater, 'sam', { title: ' Neues Stück ', subtitle: 'x', requestId, ...extra });
  const { id } = create('eins');
  assert.deepEqual(create('eins'), { id });
  assert.notEqual(create('zwei').id, id);
  assert.notEqual(createScript(theater, 'robin', { title: 'Von Robin', requestId: 'eins' }).id, id);
  assert.equal(store.all('productions').length, 3);
  assert.deepEqual(scriptSource(theater, 'sam', id), { source: { productionId: id, seq: 0, roles: [], scenes: [], blocks: [], notes: [] }, status: 'draft', canDelete: true, published: null, editors: [] });
  assert.deepEqual(theater.snapshot('sam').productions.find(p => p.id === id).title, 'Neues Stück');
  for (const wrong of [{ title: '' }, { title: '  ' }, { title: 5 }, { title: 'x'.repeat(201) }, { subtitle: {} }]) assert.throws(() => create('drei', wrong), { status: 400 }, JSON.stringify(wrong));
  for (const requestId of [undefined, '', 5, 'x'.repeat(151)]) assert.throws(() => create(requestId), { status: 400 });
  assert.deepEqual(store.db.prepare("SELECT actor, subject FROM audit WHERE action='script.create' ORDER BY id LIMIT 1").get().subject, id);
});

test('a script for a production that has none: only those who write see it before it is published', async t => {
  const { theater, store, action, people } = writers(t), media = new MediaService(theater), event = { action: 'event.save', title: 'Probe', startsAt: '2026-12-08T17:00:00Z', endsAt: '2026-12-08T19:00:00Z' };
  theater.pushEnabled = true;
  const [plain, started] = ['ohne', 'mit'].map(() => action({ action: 'production.save', title: 'Winterstück', directorMemberIds: [people.kim], memberIds: [people.robin] }).id);
  const before = action({ ...event, productionId: started, productionIds: [started] }).id, seen = uid => theater.snapshot(uid).productions.find(p => p.id === started), kims = JSON.stringify([seen('kim'), theater.snapshot('kim').user]);
  assert.deepEqual(startScript(theater, 'sam', started), { id: started });
  assert.deepEqual([seen('sam'), seen('admin'), theater.adminData('admin').productions.find(p => p.id === started)].map(p => [p.scriptSource, p.scriptEdition, p.scriptDraft, p.version]), Array(3).fill(['app', undefined, undefined, 1]));
  // Writing goes on and starting again, by whomever, changes nothing.
  const sam = desk(theater, 'sam', started);
  assert.deepEqual([sam.read().status, sam.read().source.seq, desk(theater, 'robin', started).read().canDelete], ['draft', 0, false]);
  sam.save([{ op: 'role.insert', id: 'r1', name: 'Geheim' }, { op: 'scene.insert', id: 's', after: null, number: '1' }, insert('l', 's', null, 'Geheim')]);
  const { source } = sam.read();
  for (const uid of ['sam', 'robin']) assert.deepEqual(startScript(theater, uid, started), { id: started });
  assert.deepEqual(sam.read().source, source);
  assert.equal(store.db.prepare("SELECT count(*) AS n FROM audit WHERE action='script.start'").get().n, 1);
  assert.equal(JSON.stringify([seen('kim'), theater.snapshot('kim').user]), kims, 'the ensemble sees no difference');
  assert.equal(seen('admin').roles.length, 0);
  // Whatever others do with it goes like with a production without a script.
  const ways = id => [{ ...event, productionId: id }, { ...event, productionIds: [id] }, { ...event, productionId: id, sceneIds: ['s'] }, { action: 'event.script', eventId: before, productionId: id, sceneIds: [] }, { action: 'poll.save', title: 'Wann?', options: [{ label: 'A' }, { label: 'B' }], productionIds: [id] },
    { action: 'message.send', title: 'x', body: 'x', audience: 'selected', productionIds: [id] }, { action: 'push.send', title: 'x', body: 'x', audience: 'selected', productionIds: [id] }, { action: 'slotPool.save', title: 'x', slots: [{ startsAt: '2026-12-08T17:00:00Z', endsAt: '2026-12-08T18:00:00Z', capacity: 1 }], productionIds: [id] },
    { action: 'comment.save', productionId: id, cueId: 'l', revision: '', text: 'x' }, { action: 'production.scopeEvents', productionId: id, dryRun: true }, { action: 'production.cast', id, changes: [{ kind: 'member', personId: people.sam }] }, { action: 'production.cast', id, changes: [{ kind: 'role', roleId: 'r1', personId: people.sam }] },
    { action: 'production.save', id, version: 2, title: 'Anders', memberIds: [people.sam] }, { action: 'production.archive', id, version: 3, archived: true }, { action: 'production.archive', id, version: 4, archived: false }].map(body => () => action(body));
  const outcome = async run => { try { const { id: _, eventIds, ...answer } = await run(); return answer; } catch (error) { return [error.status, error.code, error.message]; } };
  const outcomes = async id => { const all = []; for (const run of [...ways(id), () => media.saveGallery('admin', { title: 'Bilder', productionId: id }).then(() => ({})), () => theater.script('kim', id), () => theater.script('sam', id), () => theater.focus('admin', id), () => theater.focus('admin', id, { cueId: 'l' })]) all.push(await outcome(run)); return all; };
  const [without, withOne] = [await outcomes(plain), await outcomes(started)];
  assert.deepEqual(withOne, without);
  assert.deepEqual([0, 2, 3, 15, 16].map(i => without[i][0] ?? 'geht'), ['geht', 400, 400, 'geht', 404]);
  assert.deepEqual([seen('sam').scriptSource, seen('sam').title, seen('kim').scriptSource, JSON.stringify(theater.snapshot('kim')).includes('Geheim')], ['app', 'Anders', undefined, false]);
  // Published, it is there for all, and the event from before takes its scenes.
  sam.publish();
  assert.deepEqual([seen('kim').scriptSource, seen('kim').scriptEdition, seen('kim').roles.length, theater.script('kim', started).scenes[0].id], ['app', 1, 1, 's']);
  action({ action: 'event.script', eventId: before, productionId: started, sceneIds: ['s'] });
  assert.equal(startScript(theater, 'robin', started).id, started);
  assert.equal(sam.read().published.edition, 1);
});

test('a script is started only where there is none', async t => {
  const { theater, store, action } = writers(t);
  theater.importScript('admin', { id: 'garten', title: 'Der Garten' }, toScriptDocument('garten', plainTable()));
  assert.throws(() => startScript(theater, 'sam', 'garten'), { status: 409, code: 'legacy_script' });
  // A document without a revision is a script as well.
  store.put('productions', 'garten', { ...store.get('productions', 'garten'), revision: '' });
  assert.throws(() => startScript(theater, 'sam', 'garten'), { status: 409, code: 'legacy_script' });
  assert.throws(() => startScript(theater, 'sam', 'nirgends'), { status: 404 });
  const { id } = action({ action: 'production.save', title: 'Ohne' });
  assert.throws(() => startScript(theater, 'kim', id), { status: 403 });
  assert.equal(store.get('productions', id).scriptSource, undefined);
  assert.equal(store.db.prepare('SELECT count(*) AS n FROM script_sources').get().n, 0);
});

test('a draft can be deleted by who created it and by admins, with everything of it', async t => {
  const { theater, store, action, id, sam, robin } = written(t), tables = ['script_sources', 'script_scenes', 'script_batches', 'script_gone', 'script_editions', 'script_backups'];
  const left = productionId => tables.map(x => store.db.prepare(`SELECT count(*) AS n FROM ${x} WHERE production_id=?`).get(productionId).n), { id: other } = createScript(theater, 'robin', { title: 'Bleibt', requestId: 'bleibt' });
  desk(theater, 'robin', other).save({ op: 'scene.insert', id: 's', after: null });
  const { seq } = sam.read().source, kept = left(other);
  assert.deepEqual(['sam', 'robin', 'admin'].map(uid => scriptSource(theater, uid, id).canDelete), [true, false, true]);
  assert.throws(() => deleteScriptDraft(theater, 'robin', id, { seq }), { status: 403 });
  for (const wrong of [undefined, null, '1', -1, 1.5]) assert.throws(() => deleteScriptDraft(theater, 'sam', id, { seq: wrong }), { status: 400 });
  // Robin wrote on meanwhile, and Sam has not seen it.
  robin.save({ op: 'block.delete', ids: ['l3'] });
  assert.throws(() => deleteScriptDraft(theater, 'sam', id, { seq }), { status: 409, code: 'version_conflict' });
  assert.equal(robin.read().source.blocks.length, 3);
  assert.deepEqual(deleteScriptDraft(theater, 'sam', id, { seq: seq + 1 }), { ok: true });
  assert.deepEqual([left(id), store.get('productions', id), left(other)], [tables.map(() => 0), null, kept]);
  for (const late of [() => robin.read(), () => robin.save({ op: 'scene.renumber' }, { base: seq }), () => robin.changes(seq), () => deleteScriptDraft(theater, 'sam', id, { seq: seq + 1 })]) assert.throws(late, { status: 404 });
  assert.deepEqual(deleteScriptDraft(theater, 'admin', other, { seq: 1 }), { ok: true });
  assert.deepEqual(store.all('productions'), []);
  assert.deepEqual(store.db.prepare("SELECT actor, subject FROM audit WHERE action='script.delete' ORDER BY id").all().map(x => [x.actor, x.subject]), [['sam', id], ['admin', other]]);
});

test('the snapshot says which drafts one may delete, and nothing of it to others', async t => {
  const { theater, action, id, sam } = written(t), { id: begun } = action({ action: 'production.save', title: 'Winterstück' });
  const deletable = uid => theater.snapshot(uid).productions.filter(p => p.canDelete).map(p => p.id).sort();
  assert.deepEqual(['sam', 'robin', 'admin'].map(deletable), [[id], [], [id]]);
  startScript(theater, 'robin', begun);
  assert.deepEqual(['sam', 'robin', 'admin'].map(deletable), [[id], [begun], [id, begun].sort()]);
  for (const uid of ['sam', 'robin', 'admin']) for (const p of theater.snapshot(uid).productions) assert.equal(p.canDelete ?? false, scriptSource(theater, uid, p.id).canDelete);
  assert.equal(JSON.stringify(theater.snapshot('kim')).includes('canDelete'), false);
  // Neither without the right, nor once it is published.
  action({ action: 'account.permissions', uid: 'robin', permissions: [], known: ['events', 'script'], version: 3 });
  assert.deepEqual(deletable('robin'), []);
  sam.publish();
  assert.deepEqual(['sam', 'admin'].map(deletable), [[], [begun]]);
});

test('deleting the script of a production that was there before leaves the production', async t => {
  const { theater, store, action, people } = writers(t), { id } = action({ action: 'production.save', title: 'Winterstück', memberIds: [people.kim] }), event = action({ action: 'event.save', title: 'Probe', startsAt: '2026-12-08T17:00:00Z', endsAt: '2026-12-08T19:00:00Z', productionId: id }).id;
  const production = store.get('productions', id);
  startScript(theater, 'sam', id);
  const sam = desk(theater, 'sam', id);
  sam.save({ op: 'scene.insert', id: 's', after: null });
  // Without the right nobody deletes, not even what was one's own.
  action({ action: 'account.permissions', uid: 'sam', permissions: [], known: ['events', 'script'], version: 3 });
  assert.throws(() => deleteScriptDraft(theater, 'sam', id, { seq: 1 }), { status: 403 });
  action({ action: 'account.permissions', uid: 'sam', permissions: ['script'], version: 4 });
  deleteScriptDraft(theater, 'sam', id, { seq: 1 });
  assert.deepEqual([store.get('productions', id), theater.snapshot('kim').events.find(e => e.id === event).productionId], [production, id]);
  assert.throws(() => deleteScriptDraft(theater, 'sam', id, { seq: 1 }), { status: 404, code: 'no_script' });
  // It can be started anew and knows nothing of the time before.
  startScript(theater, 'robin', id);
  assert.deepEqual([sam.read().source.seq, sam.read().source.scenes, sam.read().canDelete], [0, [], false]);
  const robin = desk(theater, 'robin', id);
  robin.save([{ op: 'scene.insert', id: 's', after: null }, insert('l', 's', null, 'x', { kind: 'direction', roles: [] })]);
  robin.publish();
  for (const uid of ['robin', 'admin']) assert.throws(() => deleteScriptDraft(theater, uid, id, { seq: 1 }), { status: 409, code: 'already_published' });
  assert.equal(robin.read().canDelete, false);
  assert.equal(theater.script('kim', id).edition, 1);
});

test('nobody without the right meets a draft, by whatever way', async t => {
  const { theater, store, action, people, id, sam } = written(t), api = await serve(t, { theater });
  action({ action: 'production.cast', id, changes: [{ kind: 'director', personId: people.kim }, { kind: 'role', roleId: 'r1', personId: people.kim }] });
  for (const uid of ['admin', 'sam', 'robin']) assert.deepEqual(theater.snapshot(uid).productions.map(p => [p.id, p.scriptDraft, p.scriptSource]), [[id, true, 'app']]);
  const snapshot = theater.snapshot('kim');
  assert.equal(JSON.stringify(snapshot).includes(id), false);
  assert.deepEqual([snapshot.productions, snapshot.user.directorProductionIds], [[], []]);
  assert.deepEqual((await api('kim')('GET', '/auth/session')).body.user.directorProductionIds, []);
  for (const path of [`/productions/${id}/script`, `/productions/${id}/comments`, `/productions/${id}/focus`]) { const { status, body } = await api('kim')('GET', path); assert.equal(status, 404, path); assert.equal(JSON.stringify(body).includes('Neues Stück'), false); }
  assert.equal((await api('kim')('POST', `/productions/${id}/focus`, { cueId: 'l1' })).status, 404);
  assert.throws(() => action({ action: 'comment.save', productionId: id, cueId: 'l1', revision: '', text: 'x' }, 'kim'), { status: 409 });
  // Nothing others see can point to it.
  theater.pushEnabled = true;
  const refused = { status: 400, code: 'script_draft' }, event = { action: 'event.save', title: 'Probe', startsAt: '2026-12-08T17:00:00Z', endsAt: '2026-12-08T19:00:00Z' };
  for (const body of [{ ...event, productionId: id }, { ...event, productionIds: [id] }, { action: 'poll.save', title: 'Wann?', options: [{ label: 'A' }, { label: 'B' }], productionIds: [id] },
    { action: 'message.send', title: 'x', body: 'x', audience: 'selected', productionIds: [id] }, { action: 'push.send', title: 'x', body: 'x', audience: 'selected', productionIds: [id] },
    { action: 'slotPool.save', title: 'x', slots: [{ startsAt: '2026-12-08T17:00:00Z', endsAt: '2026-12-08T18:00:00Z', capacity: 1 }], productionIds: [id] }]) assert.throws(() => action(body), refused, body.action);
  const plan = action(event).id;
  assert.throws(() => action({ action: 'event.script', eventId: plan, productionId: id, sceneIds: [] }), { status: 400 });
  await assert.rejects(new MediaService(theater).saveGallery('admin', { title: 'Bilder', productionId: id }), refused);
  const team = { plays: [{ slug: 'neu', title: 'Neues Stück', year: null, cast: [] }], profiles: [], skipped: 0 };
  assert.equal(planImport(store, team).playLinks.get('neu')?.productionId ?? null, null);
  // Published, it is a play like any other.
  sam.publish();
  assert.deepEqual(theater.snapshot('kim').user.directorProductionIds, [id]);
  assert.equal(theater.snapshot('kim').productions[0].scriptDraft, undefined);
  assert.equal(planImport(store, team).playLinks.get('neu').productionId, id);
  assert.equal(theater.script('kim', id).roles.find(r => r.id === 'r1').personId, people.kim, 'the casting of the draft is kept');
});

test('every way asks for the right, also after it was withdrawn', async t => {
  const { theater, action, service, sam } = await takenOver(t), api = await serve(t, { theater, scriptService: service }), { seq } = sam.read().source;
  const ways = [['POST', '/scripts', { title: 'x', requestId: 'x' }], ['GET', '/productions/garten/script/source'], ['POST', '/productions/garten/script/ops', { batchId: 'recht', base: seq, ops: [{ op: 'scene.renumber' }] }],
    ['GET', `/productions/garten/script/changes?since=${seq}`], ['POST', '/productions/garten/script/publish', { seq: seq + 1 }], ['GET', '/productions/garten/script/editions'], ['GET', '/productions/garten/script/editions/1'],
    ['POST', '/productions/garten/script/restore', { seq: seq + 1, edition: 1 }], ['GET', '/productions/garten/script/backups/2'], ['POST', '/productions/garten/script/start']];
  for (const [method, path, body] of ways) { const answer = await api('kim')(method, path, body); assert.deepEqual([path, answer.status], [path, 403]); }
  assert.equal((await api('niemand')('GET', '/productions/garten/script/source')).status, 403);
  for (const [id, body] of [['garten', { seq }], ['garten', {}], ['nirgends', { seq }]]) assert.equal((await api('kim')('DELETE', `/productions/${id}/script/draft`, body)).status, 403);
  for (const [method, path, body] of ways) { const answer = await api('sam')(method, path, body); assert.deepEqual([path, answer.status, answer.body.error], [path, 200, undefined]); }
  assert.equal((await api('sam')('POST', '/productions/garten/script/takeover', {})).status, 403, 'admins only');
  action({ action: 'account.permissions', uid: 'sam', permissions: ['events'], known: ['events', 'script'], version: 3 });
  for (const [method, path, body] of ways) assert.equal((await api('sam')(method, path, body)).status, 403, path);
  assert.equal((await api('admin')('GET', '/productions/garten/script/source')).status, 200);
  assert.equal(theater.script('sam', 'garten').edition, 1, 'reading is for everybody');
});

test('scripts that are not in the app say so', async t => {
  const { theater, action } = writers(t);
  theater.importScript('admin', { id: 'garten', title: 'Der Garten' }, toScriptDocument('garten', plainTable()));
  const { id } = action({ action: 'production.save', title: 'Ohne Drehbuch' });
  assert.throws(() => scriptSource(theater, 'sam', 'garten'), { status: 409, code: 'legacy_script' });
  assert.throws(() => scriptSource(theater, 'sam', id), { status: 404, code: 'no_script' });
  assert.throws(() => scriptSource(theater, 'sam', 'nirgends'), { status: 404 });
  assert.throws(() => saveScriptOps(theater, 'sam', 'garten', { batchId: 'x', base: 0, ops: [{ op: 'scene.renumber' }] }), { status: 409, code: 'legacy_script' });
});

test('publishing makes a document older apps can read', t => {
  const { theater, store, id, sam } = written(t);
  sam.save([{ op: 'scene.update', id: 's-eins', rev: 1, set: { summary: 'Geheim', setting: 'Steg, abends', status: 'draft' } }, { op: 'role.update', id: 'r1', rev: 1, set: { description: 'Geheim', microphone: '3' } }, { op: 'note.insert', id: 'n1', on: 'block', target: 'l2', text: 'Geheim' },
    { op: 'scene.insert', id: 's-weg', after: null, parked: true, title: 'Geheim' }, insert('l9', 's-weg', null, 'Geheim')]);
  const answer = sam.publish(' Erste Fassung ');
  const document = theater.script('kim', id);
  assert.deepEqual(answer, { edition: 1, revision: document.revision });
  assert.ok(document.revision);
  assert.equal(JSON.stringify(document).includes('Geheim'), false);
  assert.equal(JSON.stringify(document).includes('Steg'), false);
  assert.deepEqual(document.cues.map(c => c.ordinal), document.cues.map((_, i) => i));
  assert.deepEqual(document.scenes, [{ id: 's-eins', title: 'Am See', number: '1', ordinal: 0 }, { id: 's-zwei', title: 'Szene 2', number: '2', ordinal: 1 }]);
  assert.deepEqual(document.cues.filter(c => !c.isAutoMic).map(c => [c.id, c.sceneId, c.category, c.role, c.text]), [
    ['scene-s-eins', 's-eins', 'scene', '', 'Am See'], ['l1', 's-eins', 'direction', '', 'Mia kommt.'], ['l2', 's-eins', 'dialogue', 'MIA', 'Kalt heute.'], ['l3', 's-eins', 'dialogue', 'TOM', 'Sehr.'],
    ['scene-s-zwei', 's-zwei', 'scene', '', 'Szene 2'], ['l4', 's-zwei', 'dialogue', 'MIA & TOM', 'Zusammen!']]);
  assert.deepEqual(document.cues.find(c => c.id === 'l4').roles, ['r1', 'r2']);
  assert.deepEqual(document.cues.filter(c => c.isAutoMic).map(c => [c.sceneId, c.micCueType, c.text]), [['s-eins', 'EIN', 'TOM'], ['s-eins', 'EIN', 'MIA'], ['s-eins', 'AUS', 'MIA, TOM'], ['s-zwei', 'EIN', 'MIA, TOM'], ['s-zwei', 'AUS', 'MIA, TOM']]);
  assert.ok(document.cues.every(c => c.changedIn === undefined));
  assert.deepEqual(document.roles.map(r => [r.id, r.name, r.actor]), [['r1', 'MIA', ''], ['r2', 'TOM', 'Gast']]);
  const production = theater.snapshot('kim').productions[0];
  assert.deepEqual([production.scriptEdition, production.sceneCount, production.revision, production.version], [1, 2, document.revision, 1]);
  assert.deepEqual(sam.read().published, { edition: 1, seq: 2, at: '2026-12-01T18:00:00.000Z', by: sam.read().source.notes[0].by, note: 'Erste Fassung' });
  assert.equal(sam.read().status, 'published');
  assert.equal(store.db.prepare("SELECT count(*) AS n FROM audit WHERE action='script.publish'").get().n, 1);
});

test('the snapshot names published scenes whose id is not their number', async t => {
  const { theater, id, sam } = written(t), numbers = uid => theater.snapshot(uid).productions.find(p => p.id === id)?.sceneNumbers;
  assert.deepEqual([numbers('sam'), numbers('kim')], [undefined, undefined]);
  sam.publish();
  for (const uid of ['sam', 'kim']) assert.deepEqual(numbers(uid), { 's-eins': '1', 's-zwei': '2' });
  // What is not published yet nobody gets, neither new scenes nor new numbers. A change out of the reader leaves them.
  const scene = sam.read().source.scenes[1];
  sam.save([{ op: 'scene.insert', id: 's-neu', after: 's-eins', number: '1a' }, { op: 'scene.insert', id: 's-weg', after: null, parked: true, number: '9' }, { op: 'scene.update', id: scene.id, rev: scene.rev, set: { number: '3' } }]);
  sam.save(update(sam.block('Kalt heute.'), { text: 'Kalt!' }), { live: true });
  for (const uid of ['admin', 'sam', 'kim']) assert.deepEqual(numbers(uid), { 's-eins': '1', 's-zwei': '2' });
  sam.publish();
  for (const uid of ['sam', 'kim']) assert.deepEqual(numbers(uid), { 's-eins': '1', 's-neu': '1a', 's-zwei': '3' });
});

test('scenes of a play taken over are named only after they got another number', async t => {
  const { theater, sam } = await takenOver(t), play = () => theater.snapshot('kim').productions.find(p => p.id === 'garten');
  assert.equal('sceneNumbers' in play(), false);
  const renumber = number => { const { id, rev } = sam.read().source.scenes[1]; sam.save({ op: 'scene.update', id, rev, set: { number } }); sam.publish(); };
  renumber('2a');
  assert.deepEqual(play().sceneNumbers, { 2: '2a' });
  renumber('2');
  assert.equal('sceneNumbers' in play(), false);
});

test('publishing wants the present state, a role for every spoken line, and a scene', t => {
  const { theater, id, sam, robin } = written(t), { seq } = sam.read().source;
  robin.save([insert('ohne', 's-eins', 'l2', 'Wer bin ich?', { roles: [] }), insert('auch', 's-zwei', null, 'Und ich?', { roles: [] })]);
  assert.throws(() => sam.publish('', seq), { status: 409, code: 'version_conflict' });
  assert.throws(() => sam.publish(), error => error.status === 409 && error.code === 'missing_role' && /2 Zeilen/.test(error.message) && assert.deepEqual(error.details, { blocks: ['ohne', 'auch'] }) === undefined);
  assert.equal(sam.read().published, null);
  // Parked, nobody asks who speaks.
  sam.save([{ op: 'scene.insert', id: 'p', after: null, parked: true }, { op: 'block.move', ids: ['ohne', 'auch'], sceneId: 'p', after: null }]);
  const first = sam.publish();
  assert.deepEqual(sam.publish('noch einmal'), first, 'without a change the edition stays');
  assert.throws(() => publishScript(theater, 'sam', id, { seq: '1' }), { status: 400 });
  assert.throws(() => sam.publish('x'.repeat(501)), { status: 400 });
  const empty = desk(theater, 'sam', createScript(theater, 'sam', { title: 'Leer', requestId: 'leer' }).id);
  assert.throws(() => empty.publish(), { status: 400, code: 'empty_script' });
});

test('lines, scenes and roles keep their ids, and changed lines are marked', async t => {
  const { sam, store } = await takenOver(t), before = shown(store, 'garten'), ids = d => d.cues.filter(c => !c.isAutoMic).map(c => c.id).sort(), line = sam.block('Schon wieder?'), other = sam.block('Ich war es nicht.');
  sam.save([update(line, { text: 'Immer wieder!' }), update(other, { roles: ['BRUNO'] }), { op: 'scene.move', id: '2', after: null }, { op: 'scene.renumber' }, { op: 'role.update', id: 'ANNA', rev: 1, set: { name: 'Annette' } }, insert('neu', '1', null, 'Los!', { roles: ['BRUNO'] })]);
  assert.equal(sam.publish('Zweite').edition, 2);
  const after = shown(store, 'garten'), cue = id => after.cues.find(c => c.id === id);
  assert.notEqual(after.revision, before.revision);
  assert.deepEqual(ids(after), [...ids(before), 'neu'].sort());
  // Moved, renumbered or spoken by somebody with a new name is not changed.
  assert.deepEqual(after.cues.filter(c => c.changedIn).map(c => [c.id, c.changedIn]).sort(), [[line.id, 2], [other.id, 2], ['neu', 2]].sort());
  assert.deepEqual(after.scenes.map(s => [s.id, s.number, s.title]), [['2', '1', 'Szene 1'], ['1', '2', 'Im Garten']], 'in the order of the play');
  assert.equal(cue(sam.block('Und der Korb?').id).role, 'ANNETTE');
  assert.deepEqual(cue(sam.block('Und der Korb?').id).roles, ['ANNA']);
  // In the edition after that, only what changed since is new.
  sam.save(update(sam.block('Los!'), { text: 'Auf!' }));
  sam.publish();
  assert.deepEqual(shown(store, 'garten').cues.filter(c => c.changedIn).map(c => c.changedIn).sort(), [2, 2, 3]);
});

test('lines spoken together switch on the microphone of everybody who speaks, once', t => {
  const { sam, store, id } = written(t), mics = () => shown(store, id).cues.filter(c => c.isAutoMic).map(c => [c.sceneId, c.micCueType, c.text]);
  // Tom only speaks together with Mia, and is on longer by it; the microphone noted there is of nobody in particular.
  sam.save([update(sam.block('Kalt heute.'), { microphone: '4' }), update(sam.block('Sehr.'), { roles: ['r1', 'r2'], microphone: '9' }),
    insert('ab', 's-eins', 'l3', 'Tom geht ab.', { kind: 'direction', roles: [] }), insert('ende', 's-eins', 'ab', 'Und weg.')]);
  sam.publish();
  assert.deepEqual(mics(), [['s-eins', 'EIN', 'TOM'], ['s-eins', 'EIN', 'MIA (4)'], ['s-eins', 'AUS', 'TOM'], ['s-eins', 'AUS', 'MIA (4)'], ['s-zwei', 'EIN', 'MIA, TOM'], ['s-zwei', 'AUS', 'MIA, TOM']]);
});

test('a play taken over keeps the microphone cues of the table until its next edition', async t => {
  const rows = [...plainTable(), row('2', 'Schauspieler', 'BRUNO UND CLARA', 'Wir waren es nicht.')], { store, theater, service } = writers(t, { rows });
  theater.importScript('admin', { id: 'garten', title: 'Der Garten' }, toScriptDocument('garten', rows));
  const mics = () => shown(store, 'garten').cues.filter(c => c.isAutoMic && c.sceneId === '2').map(c => [c.id, c.micCueType, c.text]), imported = mics();
  assert.deepEqual(imported.map(c => c[2]), ['CLARA, ANNA, BRUNO UND CLARA', 'CLARA, ANNA, BRUNO UND CLARA']);
  await takeOverScript(theater, 'admin', 'garten', service);
  assert.deepEqual(mics(), imported);
  // A change out of the reader changes that line and nothing else.
  const sam = desk(theater, 'sam', 'garten');
  sam.save(update(sam.block('Und der Korb?'), { text: 'Und der Korb da?' }), { live: true });
  assert.deepEqual(mics(), imported);
  sam.save(update(sam.block('Ein leerer Korb'), { text: 'Zwei Körbe' })); sam.publish();
  // Now for each of them, still under the ids that bookmarks and comments know.
  assert.deepEqual(mics(), imported.map(([id, type]) => [id, type, 'CLARA, ANNA, BRUNO']));
  const old = () => JSON.parse(store.db.prepare('SELECT head FROM script_sources').get().head).jointMics;
  assert.equal(old(), undefined, 'the working copy is what was published, in this as well');
  // Taking the first edition back brings its text back, not the old way to count.
  restoreScript(theater, 'sam', 'garten', { edition: 1, seq: sam.read().source.seq }); sam.publish();
  assert.deepEqual(mics(), imported.map(([id, type]) => [id, type, 'CLARA, ANNA, BRUNO']));
});

test('automatic microphone cues keep their ids while they are for the same people', async t => {
  const { sam, store } = await takenOver(t), auto = () => shown(store, 'garten').cues.filter(c => c.isAutoMic), before = auto();
  assert.deepEqual(before.map(c => [c.sceneId, c.micCueType, c.text]), [['1', 'EIN', 'BRUNO'], ['1', 'EIN', 'ANNA'], ['1', 'AUS', 'BRUNO'], ['1', 'AUS', 'ANNA'], ['2', 'EIN', 'CLARA, ANNA'], ['2', 'AUS', 'CLARA, ANNA']]);
  // All the lines around them are new or different, and one of the people has another name.
  sam.save([insert('neu', '1', sam.block('Die Tomaten sind weg.').id, 'Alle.', { roles: ['ANNA'] }), { op: 'role.update', id: 'BRUNO', rev: 1, set: { name: 'Beet' } }, insert('regie', '2', null, 'Es regnet.', { kind: 'direction', roles: [] }), update(sam.block('Morgenlicht'), { text: 'Dämmerung' }), update(sam.block('Bruno geht ab.'), { text: 'Beet geht ab.' }),
    update(sam.block('Vogelstimmen'), { text: 'Donner' }), { op: 'block.delete', ids: [sam.block('Vorhang').id] }]);
  sam.publish();
  assert.deepEqual(auto().map(c => c.id), before.map(c => c.id));
  assert.deepEqual(auto().slice(0, 3).map(c => c.text), ['BEET', 'ANNA', 'BEET']);
  assert.ok(auto().every(c => c.changedIn === undefined));
  // Clara joins Bruno: still his cue. Anna goes earlier than Clara: a cue of her own.
  sam.save([insert('clara', '1', sam.block('Schon wieder?').id, 'Ich auch.', { roles: ['CLARA'] }), insert('ab', '2', sam.block('Und der Korb?').id, 'Anna geht.', { kind: 'direction', roles: [] }), insert('ende', '2', 'ab', 'Dunkel', { kind: 'lighting', roles: [] })]);
  sam.publish();
  const ids = auto().map(c => c.id), known = before.map(c => c.id);
  assert.deepEqual(auto().map(c => [c.sceneId, c.micCueType, c.text, known.indexOf(c.id)]), [['1', 'EIN', 'BEET, CLARA', 0], ['1', 'EIN', 'ANNA', 1], ['1', 'AUS', 'BEET', 2], ['1', 'AUS', 'ANNA, CLARA', 3], ['2', 'EIN', 'CLARA, ANNA', 4], ['2', 'AUS', 'ANNA', 5], ['2', 'AUS', 'CLARA', -1]]);
  assert.equal(new Set(ids).size, ids.length);
});

test('a small change out of the reader is there for everybody, the rest of the draft is not', async t => {
  const { sam, store, theater, people } = await takenOver(t), before = theater.snapshot('kim').productions[0], line = sam.block('Schon wieder?'), draftOnly = sam.block('Ich war es nicht.');
  sam.save([update(draftOnly, { text: 'Entwurf' }), insert('entwurf', '1', line.id, 'Nur im Entwurf', { roles: ['ANNA'] })]);
  const answer = sam.save([update(line, { text: 'Schon wieder, Anna?' }), { op: 'block.insert', id: 'licht', sceneId: '1', after: 'entwurf', kind: 'lighting', roles: [], text: 'Licht aus', microphone: '' }], { live: true });
  assert.deepEqual(answer.rejected, []);
  const document = shown(store, 'garten'), text = id => document.cues.find(c => c.id === id)?.text;
  assert.deepEqual([text(line.id), text('licht'), text(draftOnly.id), text('entwurf')], ['Schon wieder, Anna?', 'Licht aus', 'Ich war es nicht.', undefined]);
  // Behind the line that stands before it in both.
  assert.equal(document.cues.filter(c => !c.isAutoMic).findIndex(c => c.id === 'licht'), document.cues.filter(c => !c.isAutoMic).findIndex(c => c.id === line.id) + 1);
  assert.deepEqual(document.cues.filter(c => c.changedIn).map(c => c.id).sort(), [line.id, 'licht'].sort());
  assert.equal(document.edition, 1);
  const { source, published } = sam.read(), after = theater.snapshot('kim').productions[0];
  assert.deepEqual(['Schon wieder, Anna?', 'Licht aus', 'Entwurf', 'Nur im Entwurf'].map(x => source.blocks.some(b => b.text === x)), [true, true, true, true]);
  assert.ok(published.seq < source.seq, 'the draft has more than what is published');
  assert.notEqual(after.revision, before.revision);
  assert.equal(after.version, before.version);
  // The edition itself has it as well: going back to it loses nothing.
  assert.ok(scriptVersion(theater, 'sam', 'garten', { edition: 1 }).source.blocks.some(b => b.id === 'licht'));
  assert.deepEqual(scriptEditions(theater, 'sam', 'garten').editions.map(e => [e.edition, e.blocks, e.scenes, e.by.id]), [[1, 11, 2, people.admin]]);
});

test('without a draft, live changes and notes leave both versions the same', async t => {
  const { sam } = await takenOver(t), even = () => { const { source, published } = sam.read(); return source.seq === published.seq; }, line = sam.block('Schon wieder?');
  assert.ok(even());
  sam.save(update(line, { text: 'Neu' }), { live: true }); assert.ok(even());
  sam.save({ op: 'note.insert', id: 'n', on: 'scene', target: '1', text: 'x' }); assert.ok(even());
  assert.deepEqual(sam.publish(), { edition: 1, revision: sam.publish().revision });
  sam.save(update(sam.block('Neu'), { text: 'Im Entwurf' })); assert.ok(!even());
  sam.save(update(sam.block('Ich war es nicht.'), { text: 'Beides' }), { live: true }); assert.ok(!even());
  sam.publish(); assert.ok(even());
});

test('live changes of a line the draft has differently', async t => {
  const { sam, robin, store } = await takenOver(t), line = sam.block('Schon wieder?'), text = () => shown(store, 'garten').cues.find(c => c.id === line.id)?.text;
  sam.save(update(line, { text: 'Entwurf' }));
  // Written against the text the reader shows: somebody has to look first.
  const { rejected } = robin.save(update(line, { text: 'Aus dem Leser' }), { live: true });
  assert.deepEqual([rejected[0].reason, rejected[0].current.text, text()], ['conflict', 'Entwurf', 'Schon wieder?']);
  // Decided, having seen both.
  assert.deepEqual(robin.save(update(rejected[0].current, { text: 'Aus dem Leser' }), { live: true }).rejected, []);
  assert.deepEqual([text(), sam.block('Aus dem Leser').id], ['Aus dem Leser', line.id]);
  // Other fields do not carry the text of the draft along.
  sam.save(update(sam.block('Aus dem Leser'), { text: 'Wieder Entwurf' }));
  sam.save(update(sam.block('Wieder Entwurf'), { roles: ['CLARA'] }), { live: true });
  const cue = shown(store, 'garten').cues.find(c => c.id === line.id);
  assert.deepEqual([cue.text, cue.roles], ['Aus dem Leser', ['CLARA']]);
  // Cut in the draft: it goes with the next edition, not now.
  sam.save({ op: 'block.delete', ids: [line.id] });
  assert.deepEqual(robin.save({ op: 'block.delete', ids: [line.id] }, { live: true }).rejected.map(x => x.reason), ['missing']);
  assert.equal(text(), 'Aus dem Leser');
});

test('live changes put lines where they stand in the published version', async t => {
  const { sam, store } = await takenOver(t), cues = () => shown(store, 'garten').cues.filter(c => !c.isAutoMic), [a, b] = ['Die Tomaten sind weg.', 'Schon wieder?'].map(sam.block), light = { kind: 'lighting', roles: [] };
  const after = id => cues()[cues().findIndex(c => c.id === id) - 1].id;
  // The draft has moved the line into the other scene, and has a scene nobody can see yet: a cue
  // for that one would not be there for anybody.
  sam.save([{ op: 'block.move', ids: [b.id], sceneId: '2', after: null }, { op: 'scene.insert', id: 'neu', after: '2', number: '3' }, insert('versteckt', 'neu', null, 'x', { roles: ['ANNA'] })]);
  assert.deepEqual(sam.save([insert('eins', '2', b.id, 'Blitz', light), insert('zwei', 'neu', 'versteckt', 'Dunkel', light)], { live: true }).rejected.map(x => [x.index, x.reason]), [[1, 'missing']]);
  assert.deepEqual([after('eins'), cues().find(c => c.id === 'eins').sceneId, sam.block('Dunkel')], [b.id, '1', undefined]);
  // Deleted and undone in the reader, it is what it was.
  const before = JSON.stringify(cues()), line = sam.block('Blitz');
  sam.save({ op: 'block.delete', ids: [line.id] }, { live: true });
  assert.equal(cues().some(c => c.id === line.id), false);
  sam.save({ op: 'block.insert', ...line, after: a.id }, { live: true });
  assert.equal(JSON.stringify(cues()), before);
});

test('live changes of lines the draft has made into something else', async t => {
  const { sam, store } = await takenOver(t), cue = id => shown(store, 'garten').cues.find(c => c.id === id), b = sam.block('Ich war es nicht.'), even = () => { const { source, published } = sam.read(); return source.seq === published.seq; };
  // Parked scenes are nobody else's business, so both versions still count as the same.
  sam.save([{ op: 'scene.insert', id: 'p', after: null, parked: true }, insert('lose', 'p', null, 'Lose Zeile', { roles: ['ANNA'] })]);
  sam.save(update(sam.block('Vorhang'), { text: 'Vorhang zu' }), { live: true });
  assert.ok(even());
  // In the draft the line is a direction now. Whoever says it speaks again gets both, kind and role.
  sam.save(update(b, { kind: 'direction', text: 'Clara schüttelt den Kopf.' }));
  assert.deepEqual([cue(b.id).category, cue(b.id).roles], ['dialogue', ['CLARA']]);
  sam.save(update(sam.block('Clara schüttelt den Kopf.'), { kind: 'dialogue', roles: ['ANNA'] }), { live: true });
  assert.deepEqual([cue(b.id).category, cue(b.id).roles, cue(b.id).text], ['dialogue', ['ANNA'], 'Ich war es nicht.']);
});

/** What the ensemble has, apart from when it was fetched. */
const readable = store => { const { cache, ...document } = shown(store, 'garten'); return document; };
const plain = ({ rev, ...block }) => block;

test('a line deleted in the reader comes back as everybody knew it, and into the draft as it was there', async t => {
  const { sam, robin, store } = await takenOver(t), line = sam.block('Die Tomaten sind weg.'), order = () => sam.read().source.blocks.map(plain);
  sam.publish();
  sam.save([update(sam.block('Schon wieder?'), { text: 'Schon wieder, Anna?' })]); sam.publish('Zweite');
  // The draft has another text by another role in another place.
  sam.save([update(line, { text: 'Geheim', roles: ['BRUNO'] }), { op: 'block.move', ids: [line.id], sceneId: '2', after: null }]);
  const before = readable(store), draft = order(), secret = sam.block('Geheim');
  assert.deepEqual(robin.save({ op: 'block.delete', ids: [line.id] }, { live: true }).rejected, []);
  assert.equal(readable(store).cues.some(c => c.id === line.id), false);
  // Whatever the app sends along: nobody has decided to publish the text of the draft.
  const { rev, ...sent } = secret, undo = { op: 'block.insert', ...sent, after: null }, { batches, rejected } = robin.save(undo, { live: true });
  assert.deepEqual(rejected, []);
  assert.deepEqual(readable(store), before, 'the ensemble has what it had, unmarked');
  assert.deepEqual(order(), draft);
  assert.equal(batches.at(-1).ops[0].text, 'Geheim', 'other devices follow the draft');
  assert.ok(sam.block('Geheim').rev > rev);
  assert.ok(sam.read().published.seq < sam.read().source.seq, 'the draft still waits for the next edition');
});

test('a deletion in the reader can be undone after the next edition, too', async t => {
  const { sam, robin, store } = await takenOver(t), line = sam.block('Vogelstimmen'), text = () => readable(store).cues.find(c => c.id === line.id)?.text;
  sam.save(update(line, { text: 'Donner' }));
  robin.save({ op: 'block.delete', ids: [line.id] }, { live: true });
  sam.publish();
  assert.equal(text(), undefined);
  assert.deepEqual(robin.save({ op: 'block.insert', ...line, after: null }, { live: true }).rejected, []);
  assert.deepEqual([text(), sam.block('Donner')?.id], ['Vogelstimmen', line.id]);
  const { source, published } = sam.read();
  assert.ok(published.seq < source.seq, 'the two differ, so there is something to publish');
  sam.publish(); assert.equal(text(), 'Donner');
  // Without its scene there is no place for it, and that is said.
  robin.save({ op: 'block.delete', ids: [line.id] }, { live: true });
  sam.save({ op: 'scene.delete', id: '1' });
  const was = readable(store);
  assert.deepEqual(robin.save({ op: 'block.insert', ...line, after: null }, { live: true }).rejected.map(x => x.reason), ['missing']);
  assert.deepEqual(readable(store), was);
});

test('a line that comes back to the reader but stays put aside in the draft is not up to date', async t => {
  const { sam, robin, store } = await takenOver(t), line = sam.block('Vogelstimmen'), there = () => readable(store).cues.some(c => c.id === line.id);
  sam.save([{ op: 'scene.insert', id: 'p', after: null, parked: true }, { op: 'block.move', ids: [line.id], sceneId: 'p', after: null }]);
  robin.save({ op: 'block.delete', ids: [line.id] }, { live: true });
  sam.publish(); assert.equal(there(), false);
  assert.deepEqual(robin.save({ op: 'block.insert', ...line, after: null }, { live: true }).rejected, []);
  // The next edition would take it away again, so nobody may be told that this one is all there is.
  const { source, published } = sam.read();
  assert.deepEqual([there(), source.blocks.find(b => b.id === line.id).sceneId, published.seq < source.seq], [true, 'p', true]);
  sam.publish(); assert.equal(there(), false);
});

test('what was put aside does not change the order of the scenes for the ensemble', async t => {
  const { sam, store } = await takenOver(t, [...plainTable().slice(0, 3), ...plainTable().slice(10), ...plainTable().slice(3, 10)]), scenes = () => readable(store).scenes.map(x => x.id), even = () => { const { source, published } = sam.read(); return source.seq === published.seq; };
  // The table has scene 2 first; its list goes by the numbers until somebody changes the scenes.
  assert.deepEqual([sam.read().source.scenes.map(x => x.id), scenes()], [['2', '1'], ['1', '2']]);
  sam.save([{ op: 'scene.insert', id: 'p', after: null, parked: true }, { op: 'scene.insert', id: 'q', after: 'p', parked: true }, { op: 'scene.move', id: 'q', after: null }, insert('lose', 'p', null, 'Lose Zeile', { roles: ['ANNA'] })]);
  assert.ok(even());
  sam.save(update(sam.block('Vorhang'), { text: 'Vorhang zu' })); sam.publish();
  assert.deepEqual(scenes(), ['1', '2']);
  // Back in the play it is a change of the scenes.
  sam.save({ op: 'scene.update', id: 'q', rev: 1, set: { parked: false } }); sam.publish();
  assert.deepEqual(scenes(), ['2', '1', 'q']);
});

test('the role of a small change is the one of that name in the published version', async t => {
  const { sam, store } = await takenOver(t), line = sam.block('Schon wieder?'), names = () => readable(store).roles.map(r => r.name);
  // In the draft Clara is another one now, and Emil is new.
  sam.save([{ op: 'role.update', id: 'CLARA', rev: 1, set: { name: 'Clara die Erste' } }, { op: 'role.insert', id: 'neu', name: 'Emil' }]);
  sam.save([update(sam.block('Ich war es nicht.'), { roles: ['BRUNO'] }), { op: 'role.delete', id: 'CLARA' }, { op: 'role.insert', id: 'clara', name: 'Clara' }]);
  sam.save(update(line, { roles: ['clara', 'neu'] }), { live: true });
  assert.deepEqual([readable(store).cues.find(c => c.id === line.id).roles, names()], [['CLARA', 'neu'], ['ANNA', 'BRUNO', 'CLARA', 'EMIL']]);
  assert.deepEqual(sam.block('Schon wieder?').roles, ['clara', 'neu']);
});

test('a line comes back to the reader with whoever its role has become', async t => {
  const { sam, robin, store } = await takenOver(t), line = sam.block('Ich war es nicht.');
  robin.save({ op: 'block.delete', ids: [line.id] }, { live: true });
  sam.save({ op: 'role.delete', id: 'CLARA' }); sam.publish();
  // Only the draft knows that Clara came back and is Anna now.
  sam.save([{ op: 'role.insert', id: 'CLARA', name: 'Clara' }, { op: 'role.merge', from: 'CLARA', into: 'ANNA' }]);
  assert.deepEqual(robin.save({ op: 'block.insert', ...line, after: null }, { live: true }).rejected, []);
  assert.deepEqual([readable(store).cues.find(c => c.id === line.id).roles, readable(store).roles.map(r => r.name)], [['ANNA'], ['ANNA', 'BRUNO']]);
});

test('a line nobody speaks only comes back into the first edition of a table that had it', async t => {
  const { sam, robin, store } = await takenOver(t, [...plainTable(), row('2', 'Schauspieler', '', 'Wer spricht das?')]), line = sam.block('Wer spricht das?'), there = () => readable(store).cues.some(c => c.id === line.id);
  const remove = () => robin.save({ op: 'block.delete', ids: [line.id] }, { live: true }), undo = () => robin.save({ op: 'block.insert', ...line, after: null }, { live: true }).rejected.map(x => x.reason);
  remove(); assert.deepEqual([undo(), there()], [[], true]);
  remove(); sam.save(update(sam.block('Vorhang'), { text: 'Vorhang zu' })); sam.publish();
  assert.deepEqual([undo(), there(), sam.block('Wer spricht das?')], [['missing_role'], false, undefined]);
});

test('a change out of the reader leaves the kind of a line alone unless it is sent', async t => {
  const { sam, store } = await takenOver(t), [spoken, light] = ['Schon wieder?', 'Morgenlicht'].map(sam.block), cue = id => { const { category, roles = [], text } = readable(store).cues.find(c => c.id === id); return [category, roles, text]; };
  sam.save([update(spoken, { kind: 'direction', text: 'Bruno seufzt.' }), update(light, { kind: 'dialogue', roles: ['CLARA'] })]);
  sam.save([update(sam.block('Bruno seufzt.'), { text: 'Schon wieder??', roles: ['BRUNO', 'ANNA'] }), update(sam.block('Morgenlicht'), { text: 'Abendlicht' })], { live: true });
  assert.deepEqual([cue(spoken.id), cue(light.id)], [['dialogue', ['BRUNO', 'ANNA'], 'Schon wieder??'], ['lighting', [], 'Abendlicht']]);
  assert.deepEqual([sam.block('Schon wieder??').kind, sam.block('Abendlicht').kind], ['direction', 'dialogue'], 'nor does it decide about the draft');
  // With its kind the line is the same in both again.
  sam.save(update(sam.block('Schon wieder??'), { kind: 'dialogue', roles: ['BRUNO'], text: 'Schon wieder?' }), { live: true });
  assert.deepEqual([cue(spoken.id), sam.block('Schon wieder?').kind], [['dialogue', ['BRUNO'], 'Schon wieder?'], 'dialogue']);
});

test('a role the draft has merged or renamed stays what the reader shows', async t => {
  const { sam, store } = await takenOver(t), line = sam.block('Schon wieder?'), names = () => readable(store).roles.map(r => r.name);
  sam.save([{ op: 'role.merge', from: 'CLARA', into: 'ANNA' }, { op: 'role.update', id: 'BRUNO', rev: 1, set: { name: 'Beet' } }]);
  sam.save(update(line, { roles: ['BRUNO', 'CLARA'] }), { live: true });
  assert.deepEqual([readable(store).cues.find(c => c.id === line.id).roles, names()], [['BRUNO', 'CLARA'], ['ANNA', 'BRUNO', 'CLARA']]);
  assert.deepEqual(sam.block('Schon wieder?').roles, ['BRUNO', 'ANNA']);
});

test('roles that only speak in scenes put aside are no business of the ensemble', async t => {
  const { sam, store, theater, action, people } = await takenOver(t), names = () => [readable(store).roles, theater.snapshot('kim').productions[0].roles].map(roles => roles.map(r => r.name));
  const both = (...expected) => assert.deepEqual(names(), [expected, expected]);
  sam.save([{ op: 'role.insert', id: 'geist', name: 'Der Geist' }, { op: 'role.insert', id: 'stumm', name: 'Ein Diener' }, { op: 'scene.insert', id: 'ende', after: '2', title: 'Das andere Ende' }, insert('buh', 'ende', null, 'Buh!', { roles: ['geist', 'ANNA'] })]);
  sam.publish(); both('ANNA', 'BRUNO', 'CLARA', 'DER GEIST', 'EIN DIENER');
  const park = parked => { const scene = sam.read().source.scenes.find(x => x.id === 'ende'); sam.save({ op: 'scene.update', id: 'ende', rev: scene.rev, set: { parked } }); };
  park(true); sam.publish();
  // Who has no line at all is on stage without a word.
  both('ANNA', 'BRUNO', 'CLARA', 'EIN DIENER');
  // A small change out of the reader does not tell either, and nothing is lost for those who write.
  sam.save(update(sam.block('Schon wieder?'), { text: 'Ach was?' }), { live: true });
  both('ANNA', 'BRUNO', 'CLARA', 'EIN DIENER');
  const { edition } = sam.read().published;
  assert.ok(scriptVersion(theater, 'sam', 'garten', { edition }).source.roles.some(r => r.id === 'geist'));
  park(false); sam.publish(); both('ANNA', 'BRUNO', 'CLARA', 'DER GEIST', 'EIN DIENER');
  // Somebody is cast already: they know, and must not lose the role without a word.
  action({ action: 'production.save', id: 'garten', version: store.get('productions', 'garten').version, title: 'Der Garten', casting: { geist: people.kim } });
  park(true); sam.publish();
  both('ANNA', 'BRUNO', 'CLARA', 'DER GEIST', 'EIN DIENER');
  assert.equal(store.get('productions', 'garten').casting.geist, people.kim);
  // Without anybody it can still be cast anew: neither what is written for it aside nor a small
  // change out of the reader takes a role off the list, only the next edition does.
  action({ action: 'production.cast', id: 'garten', changes: [{ kind: 'role', roleId: 'geist', personId: null }] });
  sam.save(insert('aside', 'ende', null, 'Hier!', { roles: ['stumm'] }));
  assert.equal(sam.read().published.seq, sam.read().source.seq);
  sam.save(update(sam.block('Ach was?'), { text: 'Na dann.' }), { live: true });
  both('ANNA', 'BRUNO', 'CLARA', 'DER GEIST', 'EIN DIENER');
  sam.save(update(sam.block('Na dann.'), { text: 'Schluss.' })); sam.publish();
  both('ANNA', 'BRUNO', 'CLARA');
});

test('a play nobody has published yet shows those who cast it all its roles', t => {
  const { sam, store, id } = written(t);
  sam.save([{ op: 'role.insert', id: 'geist', name: 'Der Geist' }, { op: 'scene.insert', id: 'ende', after: null, parked: true }, insert('buh', 'ende', null, 'Buh!', { roles: ['geist'] })]);
  sam.save(update(sam.block('Sehr.'), { text: 'Ja.' }));
  assert.deepEqual(store.get('productions', id).roles.map(r => r.name), ['MIA', 'TOM', 'DER GEIST']);
  sam.publish();
  assert.deepEqual(store.get('productions', id).roles.map(r => r.name), ['MIA', 'TOM']);
});

test('a cue goes beside the line it was put next to, wherever the draft has that line', async t => {
  const { sam, store } = await takenOver(t), [a, b, c] = ['Die Tomaten sind weg.', 'Schon wieder?', 'Bruno geht ab.'].map(sam.block), light = { kind: 'lighting', roles: [] };
  const around = id => { const ids = readable(store).cues.filter(x => !x.isAutoMic).map(x => x.id), i = ids.indexOf(id); return [ids[i - 1], ids[i + 1]]; };
  // In the draft the line above is gone, another one has come in between, and one stands elsewhere.
  sam.save([{ op: 'block.delete', ids: [a.id] }, insert('nur-entwurf', '1', null, 'x', { kind: 'direction', roles: [] }), { op: 'block.move', ids: [c.id], sceneId: '2', after: null }]);
  const put = (id, fields) => ({ ...insert(id, '1', null, id, light), ...fields });
  assert.deepEqual(sam.save([put('davor', { before: b.id }), put('danach', { after: a.id }), put('anderswo', { before: c.id })], { live: true }).rejected, []);
  assert.deepEqual([around('danach')[0], around('davor'), around('anderswo')], [a.id, ['danach', b.id], [b.id, c.id]]);
  const { blocks } = sam.read().source, place = id => blocks.findIndex(x => x.id === id);
  assert.equal(place('davor'), place(b.id) - 1);
  assert.deepEqual([place('anderswo'), blocks[place('anderswo')].sceneId], [place(c.id) - 1, '2'], 'and in the draft beside it as well');
});

test('what nobody can see in the reader cannot be changed out of it', async t => {
  const { sam, store } = await takenOver(t), light = { kind: 'lighting', roles: [] };
  const [, second] = sam.read().source.scenes, line = sam.block('Die Tomaten sind weg.'), aside = sam.block('Ich war es nicht.');
  sam.save({ op: 'scene.update', id: second.id, rev: second.rev, set: { parked: true } }); sam.publish();
  // The next edition brings the scene back, and one more.
  sam.save([{ op: 'scene.update', id: second.id, rev: 9, set: { parked: false } }, { op: 'scene.insert', id: 'neu', after: '1' }, insert('entwurf', 'neu', null, 'Noch geheim', { roles: ['ANNA'] })]);
  const before = readable(store), draft = sam.read().source.blocks;
  const { rejected } = sam.save([insert('x', second.id, null, 'Blitz', light), insert('y', second.id, aside.id, 'Blitz', light), insert('z', 'neu', 'entwurf', 'Blitz', light), update(aside, { text: 'x' }), update(sam.block('Noch geheim'), { text: 'x' }), { op: 'block.delete', ids: [aside.id, 'entwurf'] }], { live: true });
  assert.deepEqual(rejected.map(x => [x.index, x.reason]), [0, 1, 2, 3, 4, 5].map(i => [i, 'missing']));
  assert.throws(() => sam.save({ op: 'block.move', ids: [line.id], sceneId: second.id, after: null }, { live: true }), { status: 400 });
  assert.deepEqual([readable(store), sam.read().source.blocks], [before, draft]);
});

test('whatever the draft looks like, a change out of the reader is all that changes for the ensemble', async t => {
  let made = 0;
  const next = random(23), pick = list => list[next(list.length)];
  const count = { saved: 0, refused: 0, undone: 0 };
  for (let round = 0; round < 6; round++) {
    const { sam, robin, store } = await takenOver(t), gone = new Map();
    // The published lines as a reader has them: `[id, kind, roles, text]` per scene.
    const lines = () => { const document = shown(store, 'garten'); return new Map(document.scenes.map(x => [x.id, document.cues.filter(c => c.sceneId === x.id && !c.isAutoMic && c.category !== 'scene').map(c => [c.id, c.category, c.roles ?? [], c.text])])); };
    for (let i = 0; i < 40; i++) {
      const { source } = sam.read(), some = () => pick(source.blocks)?.id ?? 'weg', scene = () => pick(source.scenes).id;
      const anything = { kind: pick(['dialogue', 'direction', 'audio']), roles: [pick(source.roles).id] };
      sam.save([pick([
        () => ({ op: 'block.update', id: some(), rev: 1e6, set: { text: `Geheim ${++made}`, ...(next(2) ? anything : {}) } }), () => ({ op: 'block.move', ids: [some(), some()], sceneId: scene(), after: next(3) ? some() : null }),
        () => ({ op: 'block.delete', ids: [some()] }), () => insert(`geheim-${++made}`, scene(), next(3) ? some() : null, `Geheim ${made}`, anything), () => ({ op: 'scene.insert', id: `s-${++made}`, after: scene(), title: 'Geheim' }),
        () => ({ op: 'scene.update', id: scene(), rev: 1e6, set: { parked: !next(3) } }), () => ({ op: 'scene.move', id: scene(), after: scene() }), () => ({ op: 'role.update', id: anything.roles[0], rev: 1e6, set: { name: `Geheim ${++made}` } }),
        () => ({ op: 'role.merge', from: anything.roles[0], into: pick(source.roles).id }), () => ({ op: 'role.insert', id: `r-${++made}`, name: `Geheim ${made}` }),
      ])()].flat());
      if (!next(9)) { try { sam.publish(); } catch (error) { assert.ok(['missing_role', 'empty_script'].includes(error.code)); } }
      const expected = lines(), all = [...expected].flatMap(([id, own]) => own.map(line => ({ sceneId: id, own, line }))), roles = readable(store).roles.map(r => r.id);
      if (!all.length) break;
      const { sceneId, own, line } = pick(all), at = own.indexOf(line), [id, kind] = line, what = next(4), draft = robin.read().source.blocks.find(b => b.id === id);
      let op;
      if (what === 0) {
        const text = `Leser ${++made}`, set = kind === 'dialogue' && next(2) ? { text, roles: [pick(roles)] } : { text };
        op = { op: 'block.update', id, rev: draft?.rev ?? 1, set };
        own[at] = [id, kind, set.roles ?? line[2], text];
      } else if (what === 1) {
        const added = `leser-${++made}`, before = !next(2);
        op = { ...insert(added, sceneId, before ? null : id, added, { kind: 'lighting', roles: [] }), ...(before ? { before: id } : {}) };
        own.splice(before ? at : at + 1, 0, [added, 'lighting', [], added]);
      } else if (what === 2 || !gone.size) {
        op = { op: 'block.delete', ids: [id] };
        own.splice(at, 1);
      } else {
        const [back, was] = pick([...gone]);
        op = { op: 'block.insert', ...was.sent, after: null };
        // The next edition may have the line again, or no longer the role that spoke it.
        if (all.some(x => x.line[0] === back) || was.line[2].some(r => !roles.includes(r))) { gone.delete(back); continue; }
        const place = expected.get(was.sceneId), i = was.after === null ? 0 : place?.findIndex(x => x[0] === was.after) + 1;
        if (place && (was.after === null || i > 0)) place.splice(i, 0, was.line); else gone.delete(back);
        if (!gone.has(back)) continue;
      }
      const now = lines(), known = shown(store, 'garten'), { rejected } = robin.save(op, { live: true });
      if (rejected.length) { count.refused++; assert.deepEqual(shown(store, 'garten'), known); continue; }
      count.saved++;
      assert.deepEqual(lines(), expected, JSON.stringify([op, now.get(sceneId)]));
      if (op.op === 'block.delete') gone.set(id, { sent: draft, sceneId, line, after: own[at - 1]?.[0] ?? null });
      if (op.op === 'block.insert' && gone.delete(op.id)) count.undone++;
      const after = shown(store, 'garten');
      assert.ok(!JSON.stringify([after.roles.filter(r => !known.roles.some(x => x.id === r.id)), after.scenes]).includes('Geheim') || JSON.stringify(known.scenes).includes('Geheim'));
    }
  }
  assert.ok(count.saved > 80 && count.undone > 5, JSON.stringify(count));
});

test('live changes are for lines of a published play that have somebody to speak them', async t => {
  const { theater, sam, id, store } = written(t);
  assert.throws(() => sam.save(update(sam.block('Sehr.'), { text: 'x' }), { live: true }), { status: 409, code: 'not_published' });
  sam.publish();
  assert.throws(() => sam.save({ op: 'scene.renumber' }, { live: true }), { status: 400 });
  sam.save({ op: 'role.insert', id: 'r3', name: 'Neu im Entwurf' });
  const { rejected } = sam.save([insert('a', 's-eins', null, 'Wer?', { roles: [] }), update(sam.block('Sehr.'), { roles: [] }), update(sam.block('Mia kommt.'), { kind: 'dialogue' }), insert('b', 's-eins', null, 'Ich!', { roles: ['r3'] }), update(sam.block('Kalt heute.'), { text: 'Warm heute.' })], { live: true });
  assert.deepEqual(rejected.map(x => [x.index, x.reason]), [[0, 'missing_role'], [1, 'missing_role'], [2, 'missing_role']]);
  const document = theater.script('kim', id);
  assert.deepEqual(document.cues.filter(c => c.changedIn).map(c => [c.id, c.role]), [['b', 'NEU IM ENTWURF'], ['l2', 'MIA']]);
  assert.ok(document.roles.some(r => r.id === 'r3'), 'the role comes along');
  assert.ok(store.get('productions', id).roles.some(r => r.id === 'r3'));
});

test('an edition goes back into the working copy, which stays as a backup', async t => {
  const { sam, robin, theater, store } = await takenOver(t), first = sam.read().source, line = sam.block('Schon wieder?');
  sam.save([update(line, { text: 'Zweite Fassung' }), { op: 'scene.delete', id: '2' }, insert('neu', '1', null, 'Neu', { roles: ['ANNA'] }), { op: 'note.insert', id: 'n', on: 'block', target: line.id, text: 'Bleibt' }, { op: 'scene.insert', id: 'p', after: null, parked: true, title: 'Abgelegt' }, insert('lose', 'p', null, 'Lose Zeile', { roles: ['CLARA'] })]);
  sam.publish('Zweite');
  const { seq } = sam.read().source, text = () => shown(store, 'garten').cues.find(c => c.id === line.id).text;
  assert.throws(() => sam.restore({ edition: 1 }, seq - 1), { status: 409, code: 'version_conflict' });
  for (const which of [{ edition: 9 }, { backup: 9 }, {}, { edition: '1' }, { backup: 1 }]) assert.throws(() => sam.restore(which), { status: 404 }, JSON.stringify(which));
  const { source, published } = sam.restore({ edition: 1 }), plain = x => x.blocks.filter(b => b.sceneId !== 'p').map(({ rev, ...b }) => b);
  assert.deepEqual(plain(source), plain(first));
  assert.deepEqual(source.scenes.map(s => s.id), ['1', '2', 'p'], 'what was put aside stays aside');
  assert.deepEqual([source.notes.map(x => x.text), source.blocks.some(b => b.text === 'Lose Zeile')], [['Bleibt'], true]);
  assert.equal(source.seq, seq + 1);
  assert.equal(published.edition, 2);
  assert.equal(text(), 'Zweite Fassung', 'nothing is published by it');
  assert.ok(source.blocks.find(b => b.id === line.id).rev > 2);
  // Everybody else starts again, and what they wrote before counts as old.
  assert.equal(robin.changes(seq).reset, true);
  assert.deepEqual(robin.save(update({ ...line, rev: 2 }, { text: 'Aus der alten Fassung' }), { base: seq }).rejected.map(x => x.reason), ['conflict']);
  // Published again, the first version is exactly what it was, with the same microphone cues.
  sam.publish('Zurück');
  const ids = shown(store, 'garten').cues.map(c => c.id);
  assert.deepEqual(ids, toScriptDocument('garten', plainTable()).cues.map(c => c.id));
  // And the second is not lost either.
  const { editions, backups } = scriptEditions(theater, 'sam', 'garten');
  assert.deepEqual(editions.map(e => [e.edition, e.note, e.scenes]), [[3, 'Zurück', 2], [2, 'Zweite', 1], [1, 'Aus der Tabelle übernommen', 2]]);
  assert.equal(backups.length, 1);
  assert.ok(scriptVersion(theater, 'sam', 'garten', { backup: backups[0].backup }).source.blocks.some(b => b.text === 'Zweite Fassung'));
  assert.ok(sam.restore({ backup: backups[0].backup }).source.blocks.some(b => b.text === 'Zweite Fassung'));
  assert.deepEqual(sam.read().source.scenes.map(s => s.id), ['1', 'p']);
});

test('undoing what a restore removed continues the rev, and only so many backups are kept', async t => {
  const { sam, theater, store } = await takenOver(t);
  sam.save(insert('neu', '1', null, 'Neu', { roles: ['ANNA'] }));
  sam.restore({ edition: 1 });
  assert.equal(sam.read().source.seq, sam.read().published.seq, 'back at what is published');
  assert.equal(sam.save(insert('neu', '1', null, 'Neu', { roles: ['ANNA'] })).batches[0].ops[0].rev, 2);
  for (let i = 0; i < 25; i++) sam.restore({ edition: 1 });
  assert.equal(scriptEditions(theater, 'sam', 'garten').backups.length, 20);
  assert.equal(store.db.prepare("SELECT count(*) AS n FROM script_backups WHERE kind='takeover'").get().n, 1);
});

test('casting follows merged roles and comes back with a role', async t => {
  const { sam, theater, action, people, store } = await takenOver(t), cast = () => store.get('productions', 'garten');
  action({ action: 'production.cast', id: 'garten', changes: [{ kind: 'role', roleId: 'ANNA', personId: people.sam }, { kind: 'role', roleId: 'CLARA', personId: people.kim }] });
  const { version } = cast();
  sam.save({ op: 'role.merge', from: 'ANNA', into: 'BRUNO' });
  assert.deepEqual(cast().casting, { ANNA: people.sam, CLARA: people.kim }, 'not before it is published');
  sam.publish();
  assert.deepEqual([cast().casting, cast().version], [{ CLARA: people.kim, BRUNO: people.sam }, version + 1]);
  assert.equal(theater.script('kim', 'garten').roles.find(r => r.id === 'BRUNO').actor, 'Sam');
  // Into a role that is cast already: she keeps it. He leaves the ensemble, as `production.cast` does it.
  sam.save({ op: 'role.merge', from: 'BRUNO', into: 'CLARA' }); sam.publish();
  assert.deepEqual([cast().casting, productionEnsemble(cast())], [{ CLARA: people.kim }, [people.kim]]);
  // A role leaves the play and comes back.
  const lines = sam.read().source.blocks.filter(b => b.kind === 'dialogue');
  sam.save([{ op: 'role.insert', id: 'neu', name: 'DORA' }, ...lines.map(b => update(b, { roles: ['neu'] })), { op: 'role.delete', id: 'CLARA' }]); sam.publish();
  assert.deepEqual([cast().casting, productionEnsemble(cast())], [{}, []]);
  sam.restore({ edition: 3 }); sam.publish();
  assert.deepEqual([cast().casting, productionEnsemble(cast())], [{ CLARA: people.kim }, [people.kim]]);
  // Publishing without any of this leaves the version alone, so open forms stay valid.
  const now = cast().version;
  sam.save(update(sam.block('Schon wieder?'), { text: 'x' })); sam.publish();
  assert.equal(cast().version, now);
});

test('a role that goes takes its person along like one that is cast anew', async t => {
  const members = [];
  for (const way of ['cast', 'delete', 'merge']) {
    const { sam, theater, action, people, store } = await takenOver(t), garden = () => store.get('productions', 'garten');
    theater.pushEnabled = true;
    // Sam only plays Clara; Kim plays her second role and belongs to the crew by hand.
    action({ action: 'production.cast', id: 'garten', changes: [{ kind: 'role', roleId: 'CLARA', personId: people.sam }, { kind: 'role', roleId: 'ANNA', personId: people.robin }, { kind: 'member', personId: people.kim, function: 'Licht' }] });
    const rehearsal = action({ action: 'event.save', title: 'Probe', startsAt: '2026-12-08T17:00:00Z', endsAt: '2026-12-08T19:00:00Z', productionId: 'garten', productionIds: ['garten'] }).id, invited = uid => theater.snapshot(uid).events.some(e => e.id === rehearsal && e.addressedToMe !== false);
    const pushes = store.all('pushJobs').length, { version } = garden();
    assert.deepEqual(['sam', 'robin', 'kim'].map(invited), [true, true, true]);
    if (way === 'cast') action({ action: 'production.cast', id: 'garten', changes: [{ kind: 'role', roleId: 'CLARA', personId: null }] });
    else {
      sam.save(way === 'merge' ? { op: 'role.merge', from: 'CLARA', into: 'ANNA' } : [...sam.read().source.blocks.filter(b => b.roles.includes('CLARA')).map(b => update(b, { roles: ['ANNA'] })), { op: 'role.delete', id: 'CLARA' }]);
      sam.publish();
    }
    assert.equal(garden().version, version + 1);
    assert.equal(store.all('pushJobs').length, pushes, 'silent');
    members.push([garden().casting, garden().memberIds, garden().memberFunctions, garden().directorMemberIds, productionEnsemble(garden()), ['sam', 'robin', 'kim'].map(invited)]);
  }
  assert.deepEqual(members[1], members[0]);
  assert.deepEqual(members[2], members[0]);
});

test('the mark of the live session stays on its line or goes to the next', async t => {
  const { sam, theater } = await takenOver(t), line = sam.block('Schon wieder?'), next = sam.block('Bruno geht ab.'), mark = () => theater.focus('admin', 'garten');
  theater.focus('admin', 'garten', { cueId: line.id, revision: 'von gestern' });
  const first = mark();
  sam.save(insert('neu', '1', null, 'Davor', { kind: 'direction', roles: [] })); sam.publish();
  const second = mark();
  assert.deepEqual([second.cueId, second.sequence], [line.id, first.sequence + 1]);
  assert.ok(second.cueOrdinal > first.cueOrdinal);
  assert.equal(second.revision, theater.script('kim', 'garten').revision);
  sam.save({ op: 'block.delete', ids: [line.id] }, { live: true });
  assert.deepEqual([mark().cueId, mark().sequence], [theater.script('kim', 'garten').cues.find(c => c.ordinal === mark().cueOrdinal).id, first.sequence + 2]);
  assert.equal(mark().cueId, next.id);
  // The line is what counts, the version it was seen in is not.
  assert.equal(theater.focus('admin', 'garten', { cueId: next.id, revision: 'alt' }).cueId, next.id);
  assert.throws(() => theater.focus('admin', 'garten', { cueId: line.id }), { status: 400 });
  // Everything cut: no mark, no error.
  sam.save([{ op: 'scene.delete', id: '1' }, { op: 'scene.delete', id: '2' }, { op: 'scene.insert', id: 'leer', after: null, number: '1' }]); sam.publish();
  assert.equal(mark().cueId, null);
  assert.equal(mark().sequence, first.sequence + 4);
});

test('plays in the app are directed in the app, whatever the old service does', async t => {
  t.mock.method(console, 'error', () => {});
  const { sam, theater, store } = await takenOver(t);
  const bridge = new ScriptFocusBridge(theater, { url: 'https://skript.example', password: 'x', socketFactory: () => { throw new Error('no connection'); } });
  t.after(() => bridge.close());
  const line = sam.block('Schon wieder?');
  assert.equal((await bridge.focus('admin', 'garten', null)).canDirect, true);
  assert.equal((await bridge.focus('admin', 'garten', { cueId: line.id, revision: 'x' })).cueId, line.id);
  // A room left open from before the takeover does not count until it was joined again.
  bridge.accept('garten', { lastSequence: null }, { playId: 'garten', cueId: null }, true);
  bridge.accept('garten', { lastSequence: null }, { playId: 'garten', scriptRevision: shown(store, 'garten').revision, cueId: store.get('scripts', 'garten').cues[0].id });
  assert.equal(theater.focus('admin', 'garten').cueId, line.id);
  await assert.rejects(bridge.focus('kim', 'garten', { cueId: line.id }), { status: 403 });
});

test('comments and events survive cut lines and scenes', async t => {
  const { sam, theater, action, store } = await takenOver(t), line = sam.block('Schon wieder?'), comment = extra => action({ action: 'comment.save', productionId: 'garten', cueId: line.id, revision: 'von gestern', text: 'Lauter!', ...extra }, 'kim');
  const saved = comment().id, plan = { action: 'event.save', title: 'Probe', startsAt: '2026-12-08T17:00:00Z', endsAt: '2026-12-08T19:00:00Z', productionId: 'garten', sceneIds: ['1', '2'] }, { id } = action(plan);
  sam.save([{ op: 'block.delete', ids: [line.id] }, { op: 'scene.delete', id: '2' }]); sam.publish();
  assert.throws(() => comment(), { status: 409 }, 'nothing new on a line that is gone');
  assert.equal(store.get('comments', saved).text, 'Lauter!');
  // The event can still be edited and may keep the scene it had.
  action({ ...plan, id, version: 1, title: 'Neue Probe' });
  assert.deepEqual(store.get('events', id).sceneIds, ['1', '2']);
  action({ action: 'event.script', eventId: id, version: 2, productionId: 'garten', sceneIds: ['2'] });
  assert.throws(() => action({ action: 'event.script', eventId: id, version: 3, productionId: 'garten', sceneIds: ['1', '9'] }), { status: 400 });
  assert.throws(() => action(plan), { status: 400 }, 'a new event cannot have it');
  // Back again, the comment is where it was.
  sam.restore({ edition: 1 }); sam.publish();
  assert.ok(theater.script('kim', 'garten').cues.some(c => c.id === store.get('comments', saved).cueId));
});

test('a person who leaves is forgotten as author, the script stays', async t => {
  const { sam, robin, theater, store, action, people } = await takenOver(t), { id: play } = createScript(theater, 'sam', { title: 'Entwurf', requestId: 'entwurf' });
  sam.save([{ op: 'note.insert', id: 'n1', on: 'scene', target: '1', text: 'Von Sam' }, insert('neu', '1', null, 'Neu', { roles: ['ANNA'] })]);
  sam.save({ op: 'note.insert', id: 'n2', on: 'scene', target: '1', text: 'Gelöscht' }); sam.save({ op: 'note.delete', id: 'n2' });
  sam.save([{ op: 'note.insert', id: 'n1', on: 'scene', target: '1', text: 'Anderer Text' }]);
  action({ action: 'production.cast', id: 'garten', changes: [{ kind: 'role', roleId: 'CLARA', personId: people.sam }] });
  sam.save([...sam.read().source.blocks.filter(b => b.roles.includes('CLARA')).map(b => update(b, { roles: ['ANNA'] })), { op: 'role.delete', id: 'CLARA' }]);
  sam.publish('Von Sam'); sam.restore({ edition: 1 }); sam.save({ op: 'role.delete', id: 'BRUNO' });
  const { seq } = robin.read().source;
  store.transaction(() => theater.forgetMember(people.sam));
  const former = { id: null, name: 'Ehemaliges Mitglied' }, { source, published } = robin.read();
  assert.deepEqual([source.notes[0].text, source.notes[0].by], ['Von Sam', former]);
  assert.deepEqual([published.by, published.note], [former, 'Von Sam']);
  assert.deepEqual(robin.changes(seq - 1).batches[0].by, former);
  assert.deepEqual(scriptEditions(theater, 'robin', 'garten').backups[0].by, former);
  assert.deepEqual([scriptSource(theater, 'robin', play).canDelete, scriptSource(theater, 'admin', play).canDelete], [false, true]);
  // His number is in none of the tables any more.
  for (const [table, columns] of [['script_sources', 'head'], ['script_sources', "coalesce(created_by, '')"], ['script_batches', "ops || rejected || coalesce(person_id, '')"], ['script_gone', "coalesce(entry, '')"], ['script_editions', "coalesce(person_id, '')"], ['script_backups', "coalesce(person_id, '')"]])
    for (const { x } of store.db.prepare(`SELECT ${columns} AS x FROM ${table}`).all()) assert.ok(!new RegExp(`"by":${people.sam}\\b|"CLARA":${people.sam}\\b`).test(x) && String(x) !== String(people.sam), `${table}: ${x}`);
});

test('old changes are deleted some day, the script and its editions are not', async t => {
  const { sam, theater, store, tick } = await takenOver(t), { seq } = sam.read().source, line = sam.block('Schon wieder?');
  sam.save([update(line, { text: 'Früher' }), { op: 'block.delete', ids: [sam.block('Und der Korb?').id] }]);
  tick((retention.scriptChangeDays + 1) * 86400000);
  sam.save({ op: 'block.delete', ids: [sam.block('Ich war es nicht.').id] });
  const counts = await purgeExpired(theater, { now: theater.clock() });
  assert.equal(counts.scriptChanges, 1);
  assert.equal(sam.changes(seq).reset, true);
  assert.equal(sam.changes(seq + 1).batches.length, 1);
  assert.equal(store.db.prepare('SELECT count(*) AS n FROM script_gone').get().n, 1);
  assert.ok(sam.block('Früher'));
  assert.equal(scriptEditions(theater, 'sam', 'garten').editions.length, 1);
  tick((retention.scriptChangeDays + 1) * 86400000);
  assert.equal((await purgeExpired(theater, { now: theater.clock() })).scriptChanges, 1);
  assert.equal(store.db.prepare('SELECT count(*) AS n FROM script_gone').get().n, 0);
  assert.deepEqual(sam.changes(seq + 2).batches, []);
});

test('over HTTP: the whole way from the takeover to the reader, with its errors', async t => {
  const { theater, service } = writers(t), api = await serve(t, { theater, scriptService: service }), sam = api('sam');
  theater.importScript('admin', { id: 'garten', title: 'Der Garten' }, toScriptDocument('garten', plainTable()));
  assert.deepEqual([(await sam('GET', '/productions/garten/script/source')).status, (await sam('GET', '/productions/garten/script/source')).body.code], [409, 'legacy_script']);
  assert.equal((await api('admin')('POST', '/productions/garten/script/takeover', {})).status, 200);
  const again = await api('admin')('POST', '/admin/import-script', { productionId: 'garten' });
  assert.deepEqual([again.status, again.body.code], [409, 'already_taken_over']);
  const { source } = (await sam('GET', '/productions/garten/script/source')).body, silent = { ...source.blocks[2], id: 'neu', roles: [], kind: 'dialogue' };
  const saved = await sam('POST', '/productions/garten/script/ops', { batchId: 'http', base: source.seq, ops: [{ op: 'block.insert', ...silent, after: null, rev: undefined, spaeter: 'ein neues Feld' }] });
  assert.deepEqual([saved.status, saved.body.rejected, saved.body.batches[0].ops[0].rev], [200, [], 1]);
  const refused = await sam('POST', '/productions/garten/script/publish', { seq: saved.body.seq });
  assert.deepEqual(refused, { status: 409, body: { error: 'Bei einer Zeile Sprechtext fehlt die Rolle.', code: 'missing_role', blocks: ['neu'] } });
  await sam('POST', '/productions/garten/script/ops', { batchId: 'http2', base: saved.body.seq, ops: [{ op: 'block.delete', ids: ['neu'] }] });
  assert.equal((await sam('POST', '/productions/garten/script/publish', { seq: saved.body.seq })).body.code, 'version_conflict');
  assert.equal((await sam('POST', '/productions/garten/script/publish', { seq: saved.body.seq + 1, note: 'x' })).body.edition, 2);
  assert.equal((await api('kim')('GET', '/productions/garten/script')).body.edition, 2);
  const changes = await sam('GET', `/productions/garten/script/changes?since=${saved.body.seq}&editing=x`);
  assert.deepEqual([changes.body.batches.length, changes.body.editors], [1, []]);
  // A script for a production without one, and away with it.
  const { id: bare } = theater.action('admin', { action: 'production.save', title: 'Ohne Drehbuch' }, 'bare'), at = `/productions/${bare}/script`;
  assert.deepEqual(await sam('GET', `${at}/source`), { status: 404, body: { error: 'Für dieses Stück gibt es kein Drehbuch.', code: 'no_script' } });
  assert.deepEqual([await sam('POST', `${at}/start`), await sam('POST', `${at}/start`, {})], Array(2).fill({ status: 200, body: { id: bare } }));
  assert.deepEqual([(await sam('GET', `${at}/source`)).body.canDelete, (await api('robin')('DELETE', `${at}/draft`, { seq: 0 })).status, (await sam('DELETE', `${at}/draft`)).status, (await sam('DELETE', `${at}/draft`, { seq: 3 })).body.code], [true, 403, 400, 'version_conflict']);
  assert.deepEqual([await sam('DELETE', `${at}/draft`, { seq: 0 }), (await sam('DELETE', '/productions/garten/script/draft', { seq: saved.body.seq + 1 })).body.code], [{ status: 200, body: { ok: true } }, 'already_published']);
  // Whatever is wrong, the answer says so in words and shows nothing of the inside.
  for (const [method, path, body, status] of [
    ['POST', '/productions/garten/script/ops', {}, 400], ['POST', '/productions/garten/script/ops', { batchId: 'x', base: 1, ops: [{ op: 'x' }] }, 400], ['POST', '/productions/garten/script/ops', { batchId: "'; DROP", base: 1, ops: [] }, 400],
    ['POST', '/productions/garten/script/ops', { batchId: 'x', base: 1, live: 'ja', ops: [{ op: 'scene.renumber' }] }, 400], ['GET', '/productions/garten/script/changes', undefined, 400], ['GET', '/productions/garten/script/editions/77', undefined, 404],
    ['GET', '/productions/garten/script/nichts', undefined, 404], ['DELETE', '/productions/garten/script/editions/1', undefined, 404], ['GET', '/productions/__proto__/script/source', undefined, 404], ['POST', '/scripts', {}, 400], ['POST', '/productions/garten/script/restore', { edition: 1 }, 400]]) {
    const answer = await sam(method, path, body);
    assert.equal(answer.status, status, `${method} ${path} ${JSON.stringify(answer.body)}`);
    assert.doesNotMatch(answer.body.error, /SQL|undefined|null|\bat \b|TypeError|script_/);
  }
});

test('a whole play goes into one batch, more than that is refused', async t => {
  const { theater, id, sam: desk } = written(t), sam = (await serve(t, { theater }))('sam'), path = `/productions/${id}/script/ops`;
  const ops = Array.from({ length: 2000 }, (_, i) => insert(`p${i}`, 's-zwei', i ? `p${i - 1}` : 'l4', `Zeile ${i}. ${'Etwas Text dazu, wie er eben vorkommt. '.repeat(3)}`));
  const pasted = await sam('POST', path, { batchId: 'paste', base: 1, ops });
  assert.deepEqual([pasted.status, pasted.body.rejected, pasted.body.batches[0].ops.length], [200, [], 2000]);
  assert.deepEqual(desk.read().source.blocks.slice(-2000).map(b => b.id), ops.map(o => o.id));
  assert.equal((await sam('POST', path, { batchId: 'viele', base: 2, ops: Array.from({ length: 10001 }, () => ({ op: 'scene.renumber' })) })).status, 413);
  const large = await sam('POST', path, { batchId: 'gross', base: 2, ops: [insert('x', 's-eins', null, 'x'.repeat(8 * 1024 * 1024))] }).catch(error => ({ status: error.cause?.code ?? error.message }));
  assert.ok([413, 'EPIPE', 'ECONNRESET', 'UND_ERR_SOCKET'].includes(large.status), String(large.status));
  assert.equal((await sam('POST', `/productions/${id}/script/publish`, { seq: 2, note: 'x'.repeat(3 * 1024 * 1024) }).catch(() => ({ status: 413 }))).status, 413, 'other routes keep their limit');
  assert.equal(desk.read().source.seq, 2);
});

/** Another device: it knows nothing but the script it loaded and the changes as the server tells them. */
function device(source) {
  const all = structuredClone(source), of = { role: all.roles, scene: all.scenes, note: all.notes }, blocks = new Map(all.blocks.map(b => [b.id, b])), lines = new Map(all.scenes.map(x => [x.id, all.blocks.filter(b => b.sceneId === x.id).map(b => b.id)]));
  const behind = (list, id, after) => { const i = after === null ? -1 : list.indexOf(after); assert.ok(after === null || i >= 0, 'the anchor is there'); list.splice(i + 1, 0, ...[id].flat()); };
  const out = (list, id) => { const i = list.indexOf(id); assert.ok(i >= 0, 'what goes away was there'); return list.splice(i, 1)[0]; };
  const drop = ids => { for (const id of ids) out(lines.get(blocks.get(id).sceneId), id); };
  const order = () => all.scenes.map(x => x.id);
  const sort = ids => all.scenes.sort((a, b) => ids.indexOf(a.id) - ids.indexOf(b.id));
  return {
    follow({ op, ...fields }) {
      const [type, what] = op.split('.'), { after, ...entry } = fields;
      if (op === 'block.insert') { assert.ok(!blocks.has(entry.id)); blocks.set(entry.id, entry); return behind(lines.get(entry.sceneId), entry.id, after); }
      if (op === 'block.delete') { drop(entry.ids); for (const id of entry.ids) blocks.delete(id); return; }
      if (op === 'block.move') { drop(entry.ids); behind(lines.get(entry.sceneId), entry.ids, after); for (const id of entry.ids) blocks.get(id).sceneId = entry.sceneId; return; }
      if (op === 'scene.renumber') { let i = 0; for (const x of all.scenes) if (!x.parked && x.number !== String(++i)) { x.number = String(i); x.rev++; } return; }
      if (op === 'role.merge') { for (const b of blocks.values()) if (b.roles.includes(entry.from)) { b.roles = [...new Set(b.roles.map(r => r === entry.from ? entry.into : r))]; b.rev++; } return void of.role.splice(of.role.findIndex(r => r.id === entry.from), 1); }
      if (what === 'update') return void Object.assign(type === 'block' ? blocks.get(entry.id) : of[type].find(x => x.id === entry.id), entry.set, { rev: entry.rev });
      if (what === 'insert') { of[type].push(entry); if (type !== 'scene') return; lines.set(entry.id, []); const ids = order().slice(0, -1); behind(ids, entry.id, after); return void sort(ids); }
      if (op === 'scene.move') { const ids = order(); out(ids, entry.id); behind(ids, entry.id, after); return void sort(ids); }
      if (what === 'delete') { if (type === 'scene') { for (const id of lines.get(entry.id)) blocks.delete(id); lines.delete(entry.id); } of[type].splice(of[type].findIndex(x => x.id === entry.id), 1); return; }
      assert.fail(op);
    },
    get source() { return { ...all, blocks: all.scenes.flatMap(x => lines.get(x.id).map(id => blocks.get(id))) }; },
  };
}
const sorted = ({ seq, roles, notes, ...x }) => { const by = (a, b) => (a.id < b.id ? -1 : 1); return { ...x, roles: [...roles].sort(by), notes: [...notes].sort(by) }; };

/** What the ensemble would read if the working copy was published now, even if there seems to be nothing to publish. */
function publishedNow(store, writer) {
  const { seq } = writer.read().source;
  store.db.exec('BEGIN');
  // Everything takes part in this one transaction, which leaves no trace.
  store.transaction = fn => fn();
  try { store.db.prepare('UPDATE script_editions SET seq=-1').run(); writer.publish(undefined, seq); return readable(store); }
  finally { delete store.transaction; store.db.exec('ROLLBACK'); }
}
/** What counts for that: not which edition it is, and of the roles those that speak; publishing decides about the others. */
function asRead({ cues, roles, scenes }, { mics = true } = {}) {
  const speaking = new Set(cues.flatMap(c => (c.category === 'dialogue' && c.roles) || []));
  return { cues: cues.filter(c => mics || !c.isAutoMic).map(({ ordinal, changedIn, ...c }) => c), roles: roles.filter(r => speaking.has(r.id)), scenes };
}
/** The microphone cues the ensemble has: who each is for, and its id. */
function micsOf(store) {
  const { auto } = JSON.parse(store.db.prepare('SELECT published FROM script_editions ORDER BY edition DESC LIMIT 1').get().published), there = new Set(readable(store).cues.filter(c => c.isAutoMic).map(c => c.id));
  return new Map(auto.filter(x => there.has(x.id)).map(x => [JSON.stringify([x.scene, x.type, x.keys.toSorted()]), x.id]));
}

test('whatever is changed in whatever order, all devices and the reader keep up', async t => {
  let made = 0;
  const next = random(11), pick = list => list[next(list.length)];
  for (let round = 0; round < 6; round++) {
    // Every other time with a table that has everything odd about it.
    const odd = round % 2 === 1, { theater, sam, robin, store, action, people } = await takenOver(t, odd ? oddTable() : undefined), begin = sam.read().source, known = { block: begin.blocks.map(b => b.id), scene: begin.scenes.map(x => x.id), role: begin.roles.map(r => r.id), note: ['weg'] };
    let follower = device(begin), mics = micsOf(store);
    // Private notes and bookmarks hang on these ids: from one version to the next, a cue for the
    // same people never gets another.
    const steady = () => { const had = mics; mics = micsOf(store); for (const [who, id] of mics) if (had.has(who)) assert.equal(id, had.get(who), who); };
    const fresh = type => { const id = `${type}${++made}`; known[type].push(id); return id; }, at = type => next(5) ? pick(known[type]) : null, roles = () => Array.from({ length: next(3) }, () => pick(known.role));
    // Ids of things long gone and revs of long ago: what devices send that were offline.
    const some = {
      'block.insert': () => ({ id: next(4) ? fresh('block') : pick(known.block), sceneId: pick(known.scene), after: at('block'), kind: pick(['dialogue', 'dialogue', 'direction', 'audio']), roles: roles(), text: pick(['Eins', 'Anna kommt.', 'Bruno ab.', '']), microphone: pick(['', '4']) }),
      'block.update': () => ({ id: pick(known.block), rev: 1 + next(6), set: pick([{ text: `Neu ${++made}` }, { kind: pick(['dialogue', 'direction']) }, { roles: roles() }, { kind: 'dialogue', roles: roles() }, { microphone: '9' }]) }),
      'block.move': () => ({ ids: [pick(known.block), pick(known.block)], sceneId: pick(known.scene), after: at('block') }), 'block.delete': () => ({ ids: [pick(known.block), pick(known.block)] }),
      'scene.insert': () => ({ id: next(4) ? fresh('scene') : pick(known.scene), after: at('scene'), number: pick(['', '1', '7.5']), title: pick(['', 'Titel']), parked: !next(4) }),
      'scene.update': () => ({ id: pick(known.scene), rev: 1 + next(4), set: pick([{ parked: !next(2) }, { number: '3' }, { title: 'Anders' }, { summary: 'x' }]) }), 'scene.move': () => ({ id: pick(known.scene), after: at('scene') }), 'scene.renumber': () => ({}),
      'scene.delete': () => (next(3) ? { op: 'scene.renumber' } : { id: pick(known.scene) }),
      'role.insert': () => ({ id: fresh('role'), name: pick(['Dora', 'Emil', `Rolle ${made}`]) }), 'role.update': () => ({ id: pick(known.role), rev: 1 + next(4), set: pick([{ name: `Name ${++made}` }, { actor: 'y' }, { description: 'z' }]) }),
      'role.merge': () => ({ from: pick(known.role), into: pick(known.role) }), 'role.delete': () => ({ id: pick(known.role) }),
      'note.insert': () => ({ id: fresh('note'), on: 'scene', target: pick(known.scene), text: 'n' }), 'note.update': () => ({ id: pick(known.note), rev: 1, set: { done: true } }), 'note.delete': () => ({ id: pick(known.note) }),
    };
    for (let i = 0; i < 80; i++) {
      const live = !next(4), writer = pick([sam, robin]), { seq } = writer.read().source;
      const lines = ['block.insert', 'block.update', 'block.delete', ...(live ? [] : ['block.move'])];
      const ops = Array.from({ length: 1 + next(5) }, () => { const op = live || next(2) ? pick(lines) : pick(Object.keys(some)); return { op, ...some[op]() }; });
      for (const op of writer.save(ops, { live }).batches.at(-1).ops) follower.follow(op);
      steady();
      const { source, published } = writer.read(), was = published.seq;
      assert.deepEqual(sorted(follower.source), sorted(source));
      assert.equal(source.seq, seq + 1);
      assert.deepEqual(source.scenes.map(x => x.parked), source.scenes.map(x => x.parked).sort(), 'parked scenes are the last');
      assert.equal(new Set(source.roles.map(r => r.name.toUpperCase())).size, source.roles.length);
      const names = new Set(source.roles.map(r => r.id));
      assert.ok(source.blocks.every(b => b.roles.every(r => names.has(r)) && (b.kind === 'dialogue' || !b.roles.length)));
      if (!next(15)) { writer.restore({ edition: 1 + next(writer.read().published.edition) }); follower = device(writer.read().source); }
      const part = pick(store.get('productions', 'garten').roles);
      if (part && !next(15)) action({ action: 'production.cast', id: 'garten', changes: [{ kind: 'role', roleId: part.id, personId: pick([people.kim, null]) }] });
      if (!next(12)) { try { writer.publish(); } catch (error) { assert.ok(['missing_role', 'empty_script'].includes(error.code), error.stack); } }
      const document = theater.script('kim', 'garten'), ids = document.cues.map(c => c.id), playing = new Set(document.scenes.map(x => x.id)), speaking = new Set(document.roles.map(r => r.id));
      assert.equal(new Set(ids).size, ids.length);
      assert.deepEqual(document.cues.map(c => c.ordinal), ids.map((_, k) => k));
      // The odd table has lines without a scene and, until it is published again, one that nobody speaks.
      assert.ok(document.cues.every(c => (playing.has(c.sceneId) || (odd && ['', '0'].includes(c.sceneId))) && (c.category !== 'dialogue' || (c.roles?.length ? c.roles.every(r => speaking.has(r)) : odd && document.edition === 1))));
      steady();
      // Up to date means: publishing now would change nothing for the reader.
      const current = writer.read();
      if (current.published.seq === current.source.seq) {
        // The first edition of a play taken over counts for microphones like the table did.
        const what = { mics: document.edition > 1 };
        let next;
        try { next = publishedNow(store, writer); } catch (error) { assert.deepEqual([error.code, document.edition], ['missing_role', 1], error.stack); }
        if (next) assert.deepEqual(asRead(readable(store), what), asRead(next, what), `round ${round}, change ${i}`);
      }
      assert.ok(current.published.seq >= was);
    }
    assert.equal(store.db.prepare("SELECT count(*) AS n FROM audit WHERE action='script.ops'").get().n, 0);
  }
});

test('the example play for local work has something of everything', t => {
  const { theater, store } = writers(t), id = seedExampleScript(theater, 'sam'), { source, published } = scriptSource(theater, 'robin', id);
  assert.deepEqual([published.edition, published.seq < source.seq, source.notes.length], [2, true, 2]);
  assert.ok(source.roles.some(r => r.description) && source.scenes.every(x => x.summary && x.status) && source.scenes.filter(x => x.parked).length === 1 && source.scenes.some(x => x.setting));
  assert.equal(new Set(source.blocks.map(b => b.kind)).size, 6);
  assert.equal(theater.script('kim', id).cues.filter(c => c.changedIn === 2).length, 1);
  assert.equal(seedExampleScript(theater, 'sam'), id);
  assert.deepEqual([store.all('productions').length, scriptSource(theater, 'sam', id).source.seq], [1, source.seq]);
});

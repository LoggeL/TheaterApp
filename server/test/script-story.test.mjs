import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { ScriptDraft, readOps, scriptLimits } from '../src/script-ops.mjs';
import { createScript, saveScriptOps, scriptEditions, scriptVersion } from '../src/script-source.mjs';
import { desk, device, random, serve, sorted, writers, writeTogether } from './script-fixture.mjs';

// The cards of the story behind a script (docs/story-writer.md).

const role = (id, extra = {}) => ({ id, name: id, actor: '', microphone: '', description: '', rev: 1, ...extra });
const draftOf = (cards = [], from = {}) => new ScriptDraft({ roles: [role('ANNA'), role('BRUNO'), role('CLARA')], scenes: [], blocks: [], cards: structuredClone(cards), ...from }, { author: 7, at: '2026-12-01T18:00:00.000Z' });
/** Applies `ops` as one batch: what took effect and what was refused. */
function run(draft, ...ops) {
  const applied = [], rejected = [];
  readOps(ops).forEach((op, index) => { const r = draft.apply(op); if (r.reason) rejected.push([index, r.reason, r.current?.id ?? null]); else applied.push(...structuredClone(r.applied)); });
  return { applied, rejected };
}
const insert = (id, kind, fields = {}) => ({ op: 'card.insert', id, kind, ...fields });
const update = (id, rev, set) => ({ op: 'card.update', id, rev, set });
const remove = id => ({ op: 'card.delete', id });

test('a card is stored and sent without what is empty', () => {
  const draft = draftOf(), beat = { title: 'Der Schlüssel ist weg', strand: 'st', links: ['role:ANNA'] };
  assert.deepEqual(run(draft, insert('b', 'beat', { ...beat, text: '', scene: null, done: false, people: [], neu: 'x' })).applied, [{ op: 'card.insert', id: 'b', kind: 'beat', ...beat, rev: 1 }]);
  assert.deepEqual(draft.source.cards, [{ id: 'b', kind: 'beat', ...beat, rev: 1 }]);
  // An update says what it empties, or nobody would hear of it.
  assert.deepEqual(run(draft, update('b', 1, { title: '', done: true, links: [] })).applied, [{ op: 'card.update', id: 'b', rev: 2, set: { title: '', done: true, links: [] } }]);
  assert.deepEqual(draft.card('b'), { id: 'b', kind: 'beat', strand: 'st', rev: 2, fields: { title: 2, done: 2, links: 2 }, done: true });
  // Emptying what is empty changes nothing.
  assert.deepEqual(run(draft, update('b', 2, { title: '', scene: '', pinned: false, people: [] })), { applied: [{ op: 'card.update', id: 'b', rev: 2, set: { title: '', scene: '', pinned: false, people: [] } }], rejected: [] });
  assert.deepEqual(run(draft, remove('b')).applied, [{ op: 'card.delete', id: 'b' }]);
  assert.deepEqual(draft.source.cards, []);
  assert.deepEqual(run(draft, remove('b'), update('b', 2, { title: 'x' })).rejected, [[0, 'missing', null], [1, 'missing', null]]);
});

test('two people change a card at the same time', () => {
  const draft = draftOf();
  run(draft, insert('f', 'figure', { want: 'Ruhe', traits: 'still' }));
  run(draft, update('f', 1, { want: 'Ruhe im Haus' }));
  const other = draftOf(draft.source.cards);
  assert.deepEqual(run(other, update('f', 1, { want: 'Streit' })).rejected, [[0, 'conflict', 'f']]);
  assert.deepEqual(run(other, update('f', 1, { fear: 'Stille' })).applied[0].rev, 3, 'another field is no conflict');
  assert.deepEqual(run(other, update('f', 1, { want: 'Ruhe im Haus' })).rejected, [], 'nor is the same text');
  // Also against a field somebody has emptied, and one nobody had filled.
  run(other, update('f', 3, { traits: '' }));
  assert.deepEqual(run(draftOf(other.source.cards), update('f', 3, { traits: 'laut' })).rejected, [[0, 'conflict', 'f']]);
  assert.deepEqual(run(draftOf(other.source.cards), update('f', 1, { people: ['7'] })).rejected, []);
  // Several updates of one batch may name the rev they started from.
  assert.deepEqual(run(draftOf(other.source.cards), update('f', 4, { want: 'a' }), update('f', 4, { want: 'ab' }), update('f', 4, { need: 'c' })).applied.map(x => x.rev), [5, 6, 7]);
});

test('the same insert again is fine, another card under its id is not', () => {
  const draft = draftOf(), sheet = insert('scene:1', 'scene', { scene: '1', goal: 'Weg hier' });
  run(draft, sheet);
  assert.deepEqual(run(draft, sheet, { ...sheet, text: '' }), { applied: [], rejected: [] });
  assert.deepEqual(run(draft, { ...sheet, goal: 'Bleiben' }, { ...sheet, level: '3' }, { op: 'card.insert', id: 'scene:1', kind: 'scene', scene: '1' }, { ...sheet, kind: 'page' }).rejected, [0, 1, 2, 3].map(i => [i, 'exists', 'scene:1']));
  assert.equal(draft.source.cards.length, 1);
});

test('a deleted card comes back and its rev goes on', () => {
  const draft = draftOf();
  run(draft, insert('p', 'page', { title: 'Titel', text: 'Eins' }), update('p', 1, { text: 'Zwei' }));
  // Undone by a device that did not know of the second text.
  const { applied, rejected } = run(draft, remove('p'), insert('p', 'page', { title: 'Titel', text: 'Eins' }));
  assert.deepEqual([rejected, applied[1]], [[], { op: 'card.insert', id: 'p', kind: 'page', title: 'Titel', text: 'Eins', rev: 3 }]);
  assert.deepEqual(run(draftOf(draft.source.cards), update('p', 2, { text: 'Drei' })).rejected, [[0, 'conflict', 'p']]);
  assert.deepEqual(run(draftOf(draft.source.cards), update('p', 2, { title: 'Neuer Titel' })).rejected, []);
  // In a later batch, out of what the server remembers.
  const later = new ScriptDraft(draftOf().source, { memory: { deleted: (type, id) => (type === 'card' && id === 'p' ? structuredClone(draft.card('p')) : null), before: () => null } });
  assert.equal(run(later, insert('p', 'page', { title: 'Titel' })).applied[0].rev, 4);
});

test('a kind is for good, and a value nobody can use refuses its op only', () => {
  const draft = draftOf(), { applied, rejected } = run(draft,
    insert('a', 'page', { title: ' Im\r\nGarten ', text: 'Eins\r\nZwei\u0007', order: 'k', links: ['role:x', 'role:x'] }),
    insert('b', 'poem', { title: 'Von einer neueren App' }), insert('c', 'constructor'), update('a', 1, { kind: 'figure' }), update('a', 1, { colour: 'red', text: 'Neu' }),
    update('a', 1, { title: 'x'.repeat(301) }), insert('d', 'page', { links: Array.from({ length: 201 }, (_, i) => `card:${i}`) }), insert('e', 'page'));
  assert.deepEqual(applied.map(x => x.id), ['a', 'e']);
  assert.deepEqual([applied[0].title, applied[0].text, applied[0].links], ['Im Garten', 'Eins\nZwei', ['role:x']]);
  assert.deepEqual(rejected, [[1, 'invalid', null], [2, 'invalid', null], [3, 'invalid', 'a'], [4, 'invalid', 'a'], [5, 'invalid', 'a'], [6, 'invalid', null]]);
  assert.equal(draft.card('a').kind, 'page');
  for (const op of [insert('x', undefined), insert('x', 5), insert('', 'page'), insert('__x', 'page'), insert('x', 'page', { title: 5 }), insert('x', 'page', { pinned: 'ja' }), insert('x', 'page', { links: 'role:a' }), insert('x', 'page', { links: [7] }), insert('x', 'page', { links: [''] }), insert('x', 'figure', { people: [7] }),
    update('x', 1, {}), update('x', 1, { done: 1 }), update('x', 1, { text: null }), update('x', undefined, { text: '' }), { op: 'card.delete' }, { op: 'card.move', id: 'x' }])
    assert.throws(() => readOps([op]), { status: 400 }, JSON.stringify(op));
});

test('the app and the server know the same fields', async () => {
  const dart = await readFile(new URL('../../lib/features/script_editor/domain/story/story_card.dart', import.meta.url), 'utf8');
  const fields = [...dart.match(/const cardFields = .*?\{(.*?)\n\};/s)[1].matchAll(/'(\w+)': CardFieldKind\.(\w+)/g)].map(m => m.slice(1));
  assert.ok(fields.length > 40);
  const most = field => (field === 'text' ? 20000 : 5000), values = { text: field => ['x'.repeat(most(field)), 'x'.repeat(most(field) + 1)], line: () => ['x'.repeat(300), 'x'.repeat(301)], choice: () => ['x'.repeat(200), 'x'.repeat(201)], flag: () => [true], ids: () => [200, 201].map(length => Array.from({ length }, (_, i) => `${i}`)) };
  const draft = draftOf();
  run(draft, insert('alles', 'figure'));
  for (const [field, kind] of fields) {
    const [longest, tooLong] = values[kind](field);
    assert.deepEqual(run(draft, update('alles', draft.card('alles').rev, { [field]: longest })).rejected, [], field);
    if (tooLong) assert.deepEqual(run(draft, update('alles', draft.card('alles').rev, { [field]: tooLong })).rejected, [[0, 'invalid', 'alles']], field);
  }
  // And the server no more than those: an insert passes over a field it does not know.
  const known = readOps([insert('x', 'page')])[0].values;
  assert.deepEqual(Object.keys(known).sort(), fields.map(([field]) => field).sort());
  const kinds = dart.match(/enum CardKind \{(.*?)\bother;/s)[1].replace(/\/\/\/.*/g, '').match(/\w+/g);
  assert.deepEqual(run(draft, ...kinds.map(kind => insert(`k-${kind}`, kind))).rejected, []);
});

test('there is an end to how many cards a play has', () => {
  const draft = draftOf(), page = i => insert(`c${i}`, 'page', { title: 'x' });
  assert.deepEqual(run(draft, ...Array.from({ length: scriptLimits.cards }, (_, i) => page(i))).rejected, []);
  assert.equal(scriptLimits.cards, 5000);
  assert.throws(() => run(draft, page('mehr')), { status: 413 });
  assert.deepEqual(run(draft, page(0), remove('c1'), page('mehr')).rejected, []);
});

test('merging roles takes along what the story says about them', () => {
  const sheet = (id, of, extra = {}) => insert(id, 'figure', { role: of, ...extra }), merge = { op: 'role.merge', from: 'ANNA', into: 'BRUNO' };
  const cards = [sheet('figure:ANNA', 'ANNA', { want: 'Mehr Text' }), insert('rel', 'relation', { links: ['role:ANNA', 'role:CLARA'] }), insert('both', 'relation', { links: ['role:ANNA', 'role:BRUNO', 'card:x'] }), insert('page', 'page', { role: 'ANNA', links: ['scene:ANNA', 'card:ANNA'] })];
  // The other one has no sheet: it gets this one.
  const draft = draftOf();
  run(draft, ...cards);
  assert.deepEqual(run(draft, merge).applied, [merge,
    { op: 'card.update', id: 'figure:ANNA', rev: 2, set: { role: 'BRUNO' } }, { op: 'card.update', id: 'rel', rev: 2, set: { links: ['role:BRUNO', 'role:CLARA'] } }, { op: 'card.update', id: 'both', rev: 2, set: { links: ['role:BRUNO', 'card:x'] } }]);
  assert.equal(draft.card('page').rev, 1, 'links to other things and other cards stay');
  // Written against the time before, the link is a conflict, the text beside it is not.
  assert.deepEqual(run(draftOf(draft.source.cards), update('rel', 1, { links: [] }), update('rel', 1, { text: 'Geschwister' })).rejected, [[0, 'conflict', 'rel']]);
  // It has one: the other stays as somebody without a role, under the old name.
  const full = draftOf([], { roles: [role('ANNA', { name: 'Anna Maria', description: 'Die Ältere' }), role('BRUNO'), role('CLARA')] });
  run(full, sheet('figure:BRUNO', 'BRUNO'), ...cards, sheet('second', 'ANNA', { title: 'Die Tante', links: ['role:ANNA'] }));
  assert.deepEqual(run(full, merge).applied.slice(0, 3), [merge, { op: 'role.update', id: 'BRUNO', rev: 2, set: { description: 'Die Ältere' } }, { op: 'card.update', id: 'figure:ANNA', rev: 2, set: { role: '', title: 'Anna Maria' } }]);
  assert.deepEqual([full.card('figure:BRUNO').rev, full.card('figure:ANNA').role, full.card('second')], [1, undefined, { id: 'second', kind: 'figure', title: 'Die Tante', links: ['role:BRUNO'], rev: 2, fields: { role: 2, links: 2 } }]);
  // Two sheets of the merged role: the first one goes along.
  const two = draftOf();
  run(two, sheet('eins', 'ANNA'), sheet('zwei', 'ANNA'));
  assert.deepEqual(run(two, merge).applied.slice(1).map(x => x.set), [{ role: 'BRUNO' }, { role: '', title: 'ANNA' }]);
  assert.deepEqual(run(two, merge), { applied: [], rejected: [] }, 'merged again it changes nothing');
});

test('what was written for a role that was merged meanwhile, or added twice, goes to the one that is there', () => {
  const draft = draftOf(), sheet = insert('figure:ANNA', 'figure', { title: 'ANNA', role: 'ANNA', links: ['role:ANNA', 'role:BRUNO', 'role:WEG'] });
  run(draft, { op: 'role.merge', from: 'ANNA', into: 'BRUNO' });
  assert.deepEqual(run(draft, sheet).applied, [{ op: 'card.insert', id: 'figure:ANNA', kind: 'figure', title: 'ANNA', role: 'BRUNO', links: ['role:BRUNO', 'role:WEG'], rev: 1 }]);
  assert.deepEqual(run(draft, sheet), { applied: [], rejected: [] });
  // There is a sheet by now.
  assert.deepEqual(run(draft, insert('spät', 'figure', { title: 'ANNA', role: 'ANNA' })).applied[0], { op: 'card.insert', id: 'spät', kind: 'figure', title: 'ANNA', rev: 1 });
  const both = run(draft, { op: 'role.insert', id: 'neu', name: 'Clara' }, insert('figure:neu', 'figure', { role: 'neu', want: 'x' }), update('spät', 1, { links: ['role:neu'] }));
  assert.deepEqual([both.rejected, both.applied.map(x => x.role ?? x.set.links)], [[[0, 'duplicate', 'CLARA']], ['CLARA', ['role:CLARA']]]);
});

test('cards count for nobody but those who write', () => {
  const draft = draftOf();
  run(draft, insert('a', 'figure', { role: 'ANNA', links: ['role:ANNA'] }), update('a', 1, { title: 'x' }), insert('b', 'page'), remove('b'));
  assert.deepEqual([draft.changed, draft.published], [true, false]);
  // What a card is about may go; the link waits for it to come back.
  assert.deepEqual(run(draft, { op: 'role.delete', id: 'ANNA' }), { applied: [{ op: 'role.delete', id: 'ANNA' }], rejected: [] });
  assert.deepEqual([draft.card('a').role, draft.card('a').links], ['ANNA', ['role:ANNA']]);
  assert.throws(() => readOps([insert('c', 'page')], { live: true }), { status: 400 });
});

// --- with the store ---

const line = (id, sceneId, after, text) => ({ op: 'block.insert', id, sceneId, after, kind: 'dialogue', roles: ['mia'], text });
let plays = 0;
/** A play in the app with two roles and two scenes, published if `edition` says so. */
function play(t, { edition = true } = {}) {
  const all = writers(t), { theater } = all, { id } = createScript(theater, 'sam', { title: 'Am See', requestId: `story-${++plays}` }), sam = desk(theater, 'sam', id);
  writeTogether(all, id);
  sam.save([{ op: 'role.insert', id: 'mia', name: 'Mia' }, { op: 'role.insert', id: 'tom', name: 'Tom' }, { op: 'scene.insert', id: 's1', after: null, number: '1' }, { op: 'scene.insert', id: 's2', after: 's1', number: '2' }, line('l1', 's1', null, 'Kalt heute.'), line('l2', 's2', null, 'Immer noch.')]);
  if (edition) sam.publish('Erste');
  return { ...all, id, sam, robin: desk(theater, 'robin', id), card: cardId => sam.read().source.cards.find(c => c.id === cardId) };
}
/** Everything the database holds about the story of a play, table by table. */
const tables = store => Object.fromEntries(['script_sources', 'script_batches', 'script_gone', 'script_editions', 'script_backups'].map(table => [table, JSON.stringify(store.db.prepare(`SELECT * FROM ${table}`).all())]));
const opsOf = (store, productionId) => store.db.prepare('SELECT seq, ops FROM script_batches WHERE production_id=? ORDER BY seq').all(productionId).map(r => [r.seq, JSON.parse(r.ops)]);

test('the story is there for all who write it, and scripts from before it have none', async t => {
  const { sam, robin, store, id, theater } = play(t);
  const head = JSON.parse(store.db.prepare('SELECT head FROM script_sources WHERE production_id=?').get(id).head);
  delete head.cards;
  store.db.prepare('UPDATE script_sources SET head=? WHERE production_id=?').run(JSON.stringify(head), id);
  assert.deepEqual(sam.read().source.cards, []);
  store.db.prepare("UPDATE script_editions SET source=json_remove(source, '$.cards') WHERE production_id=?").run(id);
  assert.deepEqual(scriptVersion(theater, 'sam', id, { edition: 1 }).source.cards, []);
  const saved = sam.save(insert('concept', 'concept', { logline: 'Zwei warten.' }));
  assert.deepEqual(saved.batches[0].ops, [{ op: 'card.insert', id: 'concept', kind: 'concept', logline: 'Zwei warten.', rev: 1 }]);
  assert.deepEqual(robin.read().source.cards, [{ id: 'concept', kind: 'concept', logline: 'Zwei warten.', rev: 1 }]);
  // Refused: the answer shows the card as it is, also the second time.
  robin.save(update('concept', 1, { logline: 'Zwei warten am See.' }));
  const again = () => sam.save(update('concept', 1, { logline: 'Drei warten.' }), { batchId: 'zu-spaet', base: saved.seq });
  assert.deepEqual(again().rejected, [{ index: 0, reason: 'conflict', current: { id: 'concept', kind: 'concept', logline: 'Zwei warten am See.', rev: 2 } }]);
  assert.deepEqual(again(), again());
  // Over HTTP, for those with the right.
  const api = await serve(t, { theater }), path = `/productions/${id}/script`;
  assert.equal((await api('robin')('GET', `${path}/source`)).body.source.cards.length, 1);
  assert.deepEqual([(await api('kim')('GET', `${path}/source`)).status, (await api('kim')('POST', `${path}/ops`, { batchId: 'kim', base: 0, ops: [remove('concept')] })).status], [403, 403]);
});

test('nothing of the story is ever published, and it does not wait to be', t => {
  const { sam, theater, store, id } = play(t), secret = 'Der Gärtner ist der Vater', before = JSON.stringify(store.get('scripts', id));
  sam.save([insert('p', 'page', { title: secret }), insert('figure:mia', 'figure', { role: 'mia', title: 'Mia', secret }), insert('i', 'figure', { title: secret })]);
  sam.save(update('p', 1, { text: secret })); sam.save(remove('i'));
  let { source, published } = sam.read();
  assert.equal(published.seq, source.seq, 'there is nothing to publish');
  assert.equal(JSON.stringify(store.get('scripts', id)), before);
  sam.save(line('l3', 's1', 'l1', 'Sehr.'));
  sam.save(update('p', 2, { done: true }));
  assert.equal(sam.publish('Zweite').edition, 2);
  sam.save({ op: 'block.update', id: 'l1', rev: 1, set: { text: 'Kalt.' } }, { live: true });
  assert.throws(() => sam.save(update('p', 3, { text: 'x' }), { live: true }), { status: 400 });
  assert.throws(() => sam.save(insert('q', 'page'), { live: true }), { status: 400 });
  const cards = sam.read().source.cards;
  assert.deepEqual(cards.map(c => c.id), ['p', 'figure:mia']);
  // Going back to an edition leaves the story alone.
  assert.deepEqual(sam.restore({ edition: 1 }).source.cards, cards);
  const { backups } = scriptEditions(theater, 'sam', id);
  sam.save(remove('p'));
  assert.deepEqual(sam.restore({ backup: backups[0].backup }).source.cards.map(c => c.id), ['figure:mia']);
  for (const which of [{ edition: 1 }, { edition: 2 }, { backup: backups[0].backup }]) assert.deepEqual(scriptVersion(theater, 'sam', id, which).source.cards, []);
  const { script_editions: editions, script_backups: kept } = tables(store);
  for (const text of [JSON.stringify([store.get('scripts', id), store.get('productions', id), theater.snapshot('kim'), theater.script('kim', id)]), editions, kept]) assert.ok(!text.includes(secret));
});

test('back at an edition the story follows a role that has another id there', t => {
  const { sam, card } = play(t);
  sam.save([{ op: 'block.delete', ids: ['l1', 'l2'] }, { op: 'role.delete', id: 'mia' }, { op: 'role.insert', id: 'mia2', name: 'MIA' }]);
  sam.save([insert('figure:mia2', 'figure', { title: 'MIA', role: 'mia2', want: 'Weg hier' }), insert('b', 'beat', { links: ['role:mia2', 'role:tom'] }), insert('p', 'page', { text: 'Bleibt.' })]);
  sam.restore({ edition: 1 });
  assert.deepEqual([card('figure:mia2'), card('b').links, card('p').rev], [{ id: 'figure:mia2', kind: 'figure', title: 'MIA', role: 'mia', want: 'Weg hier', rev: 2 }, ['role:mia', 'role:tom'], 1]);
  assert.deepEqual(sam.save(update('b', 1, { links: [] })).rejected.map(r => r.reason), ['conflict'], 'as after any other change');
});

test('of what somebody types on a card only the last text stays in the history', t => {
  const { sam, robin, store, id } = play(t);
  sam.save([insert('p', 'page', { title: 'Seite' }), insert('q', 'page')]);
  const { source } = sam.read(), start = source.seq, typed = ['Es', 'Es war', 'Es war kalt.'], sent = i => ({ base: start + i, batchId: `getippt-${i}` });
  const answers = typed.map((text, i) => sam.save(update('p', 1 + i, { text }), sent(i)));
  assert.deepEqual(answers.map(x => [x.rejected, x.batches.map(b => b.ops.map(op => op.set.text))]), typed.map(text => [[], [[text]]]));
  assert.deepEqual(opsOf(store, id).slice(-3), [[start + 1, []], [start + 2, []], [start + 3, [{ op: 'card.update', id: 'p', rev: 4, set: { text: typed[2] } }]]]);
  // From wherever a device goes on, it comes to the same card.
  for (let since = start; since <= start + 3; since++) {
    const follower = device(source);
    if (since > start) for (const op of answers[since - start - 1].batches.at(-1).ops) follower.follow(op);
    const { seq, batches } = robin.changes(since);
    assert.deepEqual([seq, batches.map(b => b.seq)], [start + 3, Array.from({ length: start + 3 - since }, (_, k) => since + 1 + k)]);
    for (const { ops } of batches) for (const op of ops) follower.follow(op);
    assert.deepEqual(sorted(follower.source), sorted(sam.read().source), `from ${since}`);
  }
  // The answer got lost and the first batch comes again: it counts once and brings what is there now.
  const again = sam.save(update('p', 1, { text: typed[0] }), sent(0));
  assert.deepEqual([again.seq, again.rejected, again.batches.map(b => [b.id, b.ops.length])], [start + 3, [], [['getippt-0', 0], ['getippt-1', 0], ['getippt-2', 1]]]);
  assert.throws(() => sam.save(update('p', 1, { text: 'Etwas anderes' }), sent(0)), { status: 409, code: 'request_reused' });
  assert.equal(sam.read().source.cards[0].text, typed[2]);
  // Whoever wrote against a text that is no longer in the history still meets it.
  assert.deepEqual(robin.save(update('p', 1, { text: 'Es war warm.' }), { base: start }).rejected.map(x => [x.reason, x.current.text]), [['conflict', typed[2]]]);
});

test('the history only gives up what the next change says anew', t => {
  const { sam, robin, store, id } = play(t);
  sam.save([insert('p', 'page'), insert('q', 'page')]);
  const rev = cardId => sam.read().source.cards.find(c => c.id === cardId).rev, type = (who, cardId, set) => who.save(update(cardId, rev(cardId), set));
  const cases = {
    'another person': [() => type(sam, 'p', { text: 'a' }), () => type(robin, 'p', { text: 'ab' })],
    'another card': [() => type(sam, 'p', { text: 'b' }), () => type(sam, 'q', { text: 'b' })],
    'another field': [() => type(sam, 'p', { text: 'c' }), () => type(sam, 'p', { title: 'c' })],
    'fewer fields': [() => type(sam, 'p', { text: 'd', title: 'd' }), () => type(sam, 'p', { text: 'de' })],
    'more fields': [() => type(sam, 'p', { text: 'e' }), () => type(sam, 'p', { text: 'ef', title: 'e' })],
    'a choice': [() => type(sam, 'p', { state: 'task' }), () => type(sam, 'p', { state: 'question' })],
    'a list with it': [() => type(sam, 'p', { text: 'f', links: ['card:q'] }), () => type(sam, 'p', { text: 'fg', links: [] })],
    'something between': [() => type(sam, 'p', { text: 'g' }), () => sam.save(line('l9', 's1', null, 'Oh.')), () => type(sam, 'p', { text: 'gh' })],
    'more in the batch': [() => sam.save([update('p', rev('p'), { text: 'h' }), update('q', rev('q'), { text: 'h' })]), () => type(sam, 'p', { text: 'hi' })],
    'more in the next': [() => type(sam, 'p', { text: 'i' }), () => sam.save([update('p', rev('p'), { text: 'ij' }), update('q', rev('q'), { text: 'i' })])],
    'a line of the script': [() => sam.save({ op: 'scene.update', id: 's1', rev: 1, set: { summary: 'x' } }), () => sam.save({ op: 'scene.update', id: 's1', rev: 2, set: { summary: 'xy' } })],
    'a refused change': [() => type(sam, 'p', { text: 'j' }), () => sam.save(update('p', 1, { text: 'jk' }))],
  };
  for (const [name, steps] of Object.entries(cases)) {
    // A deletion and its undoing between the cases, so that they do not meet.
    sam.save({ op: 'scene.renumber' });
    const { seq } = steps[0]();
    for (const step of steps.slice(1)) step();
    assert.notDeepEqual(opsOf(store, id).find(x => x[0] === seq)[1], [], name);
  }
  // The same fields in any order are the same, and going back to an older text is one, too.
  sam.save({ op: 'scene.renumber' });
  const first = type(sam, 'p', { text: 'k', title: 'k' }).seq, second = type(sam, 'p', { title: 'k', text: 'kl' }).seq;
  type(sam, 'p', { text: 'k', title: 'k' });
  assert.deepEqual([first, second].map(seq => opsOf(store, id).find(x => x[0] === seq)[1]), [[], []]);
  // Nothing to take back across a restored version: there is no batch for it.
  const { seq } = type(sam, 'p', { text: 'l' });
  sam.restore({ edition: 1 });
  type(sam, 'p', { text: 'lm' });
  assert.equal(opsOf(store, id).find(x => x[0] === seq)[1].length, 1);
});

test('a person who leaves is in no wish any more, and open devices hear of it', t => {
  const { sam, robin, theater, store, people, action, card } = play(t), nora = action({ action: 'member.save', name: 'Nora' }).id, who = String(nora), other = String(people.robin);
  sam.save([insert('figure:mia', 'figure', { role: 'mia', people: [who, other], guest: 'Noras Schwester' }), insert('figure:tom', 'figure', { role: 'tom', people: [who] }), insert('weg', 'figure', { people: [who, other] }), insert('p', 'page', { text: `Nummer ${who}` })]);
  sam.save(update('figure:mia', 1, { people: [other, who] }));
  // A refused change shows the card as it was, a deleted one could come back.
  const late = { batchId: 'zu-spaet', base: 0 }, refused = () => robin.save([update('figure:mia', 1, { people: [other] }), insert('figure:tom', 'figure', { people: [other] })], late);
  assert.deepEqual(refused().rejected.map(x => [x.reason, x.current.people]), [['conflict', [other, who]], ['exists', [who]]]);
  sam.save(remove('weg'));
  sam.save(insert('kurz', 'figure', { people: [other] }));
  const short = sam.save(update('kurz', 1, { people: [who] })).seq;
  sam.save(update('kurz', 2, { people: [other] }));
  const { source } = robin.read(), follower = device(source), early = device({ ...source, cards: [] });
  const { id: elsewhere } = createScript(theater, 'sam', { title: 'Ohne Wünsche', requestId: 'ohne' });

  action({ action: 'member.delete', id: nora });

  assert.deepEqual([card('figure:mia').people, card('figure:tom').people, card('p').text], [[other], undefined, `Nummer ${who}`]);
  const named = new RegExp(`"people\\\\*":\\[[^\\]]*"${who}\\\\*"`);
  for (const [table, rows] of Object.entries(tables(store))) assert.doesNotMatch(rows, named, table);
  assert.deepEqual(refused().rejected.map(x => x.current.people), [[other], undefined]);
  // One change more, made by nobody; the script is as published as before.
  const { seq, batches, published } = robin.changes(source.seq);
  assert.deepEqual([seq, batches.map(b => [b.seq, b.by]), published.seq], [source.seq + 1, [[source.seq + 1, { id: null, name: 'Ehemaliges Mitglied' }]], seq]);
  assert.deepEqual(batches[0].ops, [{ op: 'card.update', id: 'figure:mia', rev: 3, set: { people: [other] } }, { op: 'card.update', id: 'figure:tom', rev: 2, set: { people: [] } }]);
  for (const op of batches[0].ops) follower.follow(op);
  assert.deepEqual(sorted(follower.source), sorted(robin.read().source));
  assert.deepEqual(robin.changes(short - 1).batches[0].ops, [{ op: 'card.update', id: 'kurz', rev: 2, set: { people: [] } }], 'the change stays one');
  // A device that has slept through all of it: the older changes do not name them either.
  for (const batch of robin.changes(1).batches) for (const op of batch.ops) early.follow(op);
  assert.deepEqual(sorted(early.source), sorted(robin.read().source));
  assert.equal(desk(theater, 'sam', elsewhere).read().source.seq, 0, 'other scripts have nothing to say');

  // Whoever was offline or takes something back cannot bring them in again.
  assert.deepEqual(sam.save(update('figure:mia', 2, { people: [other, who] }), { base: source.seq }).rejected, []);
  assert.deepEqual(sam.save(insert('weg', 'figure', { people: [who, other] })).batches[0].ops, [{ op: 'card.insert', id: 'weg', kind: 'figure', people: [other], rev: 2 }]);
  sam.save(update('figure:tom', 2, { people: [who, '0', 'niemand', other] }));
  assert.deepEqual([card('figure:mia').people, card('figure:tom').people], [[other], [other]]);
  for (const [table, rows] of Object.entries(tables(store))) assert.doesNotMatch(rows, named, table);
});

test('a draft that is not published and an edition that is behind stay so when somebody leaves', t => {
  const { sam, store, theater, people, robin } = play(t), who = String(people.kim);
  sam.save([insert('f', 'figure', { people: [who] }), line('l3', 's1', null, 'Neu.')]);
  const { published, source } = sam.read();
  store.transaction(() => theater.forgetMember(people.kim));
  assert.deepEqual([sam.read().published.seq, sam.read().source.seq], [published.seq, source.seq + 1]);
  // Somebody has the text of that card open meanwhile.
  assert.deepEqual(robin.save(update('f', 1, { want: 'Ans Meer' }), { base: source.seq }).rejected, []);
  const fresh = play(t, { edition: false });
  fresh.sam.save(insert('f', 'figure', { people: [String(fresh.people.kim)] }));
  fresh.store.transaction(() => fresh.theater.forgetMember(fresh.people.kim));
  assert.deepEqual([fresh.sam.read().published, fresh.card('f')], [null, { id: 'f', kind: 'figure', rev: 2 }]);
});

test('whatever happens to the story in whatever order, every device comes to the same', t => {
  const next = random(27), pick = list => list[next(list.length)];
  for (let round = 0; round < 8; round++) {
    const { theater, store, sam, robin, people, id } = play(t), known = { role: ['mia', 'tom'], card: ['nie'] }, fixed = ['concept', 'figure:mia', 'figure:tom', 'scene:s1'];
    // Members who may be wished for, and leave one after the other.
    const wished = ['Ada', 'Ben', 'Cem'].map((name, i) => { store.put('members', 900 + i, { id: 900 + i, name, active: true, version: 1 }); return String(900 + i); }), left = [];
    let made = 0;
    const fresh = type => { const key = `${type}-${++made}`; known[type].push(key); return key; };
    const ref = () => pick([`role:${pick(known.role)}`, `card:${pick(known.card)}`, 'scene:s1']), wishes = () => Array.from({ length: next(3) }, () => pick([...wished, ...left, String(people.robin)]));
    const fields = () => Object.assign({}, ...Array.from({ length: 1 + next(3) }, () => pick([{ title: pick(['', 'Titel', `T${++made}`]) }, { text: pick(['', `Text ${++made}`]) }, { role: pick(['', ...known.role]) }, { links: Array.from({ length: next(4) }, ref) }, { people: wishes() }, { done: !next(2) }, { order: pick(['i', 'k', '']) }])));
    const some = {
      insert: () => insert(next(3) ? fresh('card') : pick([...known.card, ...fixed]), pick(['figure', 'figure', 'page', 'relation']), fields()),
      update: () => update(pick([...known.card, ...fixed]), 1 + next(5), fields()),
      delete: () => remove(pick([...known.card, ...fixed])),
      role: () => ({ op: 'role.insert', id: next(3) ? fresh('role') : pick(known.role), name: pick(['Mia', 'Tom', 'Uli', `Rolle ${made}`]) }),
      merge: () => ({ op: 'role.merge', from: pick(known.role), into: pick(known.role) }),
      gone: () => ({ op: 'role.delete', id: pick(known.role) }),
    };
    // Devices look for changes now and then, some of them seldom; one follows from the beginning.
    const devices = [1, 4, 15, 1000].map(every => ({ every, seq: sam.read().source.seq, script: device(sam.read().source) })), sent = [];
    const follow = d => {
      const { reset, seq, batches } = robin.changes(d.seq);
      if (reset) d.script = device(robin.read().source); else for (const { ops } of batches) for (const op of ops) d.script.follow(op);
      d.seq = seq;
      assert.deepEqual(sorted(d.script.source), sorted(robin.read().source), `round ${round}, every ${d.every}`);
    };
    for (let i = 0; i < 120; i++) {
      const [uid, writer] = pick([['sam', sam], ['robin', robin]]), before = writer.read();
      const typing = pick(before.source.cards);
      if (typing && !next(3)) {
        // Somebody writes for a while.
        for (let k = 0, { rev } = typing; k < 1 + next(5); k++) { const batch = { batchId: `t-${round}-${i}-${k}`, base: writer.read().source.seq, ops: [update(typing.id, rev++, { text: `Getippt ${++made}` })] }; assert.deepEqual(saveScriptOps(theater, uid, id, batch).rejected, []); sent.push([uid, batch]); }
      } else {
        const batch = { batchId: `s-${round}-${i}`, base: before.source.seq, ops: Array.from({ length: 1 + next(4) }, () => some[pick(['insert', 'insert', 'update', 'update', 'update', 'delete', 'role', 'merge', 'gone'])]()) };
        saveScriptOps(theater, uid, id, batch); sent.push([uid, batch]);
      }
      // A batch whose answer got lost comes again, and changes nothing.
      if (!next(4)) {
        const [whose, batch] = pick(sent.slice(-6)), now = JSON.stringify(sam.read().source), answer = saveScriptOps(theater, whose, id, batch);
        assert.equal(JSON.stringify(sam.read().source), now);
        if (!answer.reset) assert.deepEqual([answer.batches[0].id, answer.batches.at(-1).seq], [batch.batchId, answer.seq]);
      }
      if (!next(40) && wished.length) { const gone = wished.pop(); left.push(gone); store.transaction(() => theater.forgetMember(Number(gone))); }
      if (!next(60)) sam.restore({ edition: 1 });
      const { source } = sam.read();
      for (const card of source.cards) {
        assert.ok(Object.values(card).every(x => x !== '' && x !== false && x !== null && !(Array.isArray(x) && !x.length)), JSON.stringify(card));
        assert.ok(!card.people?.some(x => left.includes(x)));
      }
      const once = source.cards.filter(c => c.kind === 'figure' && c.role && !source.roles.some(r => r.id === c.role) && source.roles.length);
      assert.ok(once.every(c => known.role.includes(c.role)));
      for (const d of devices) if (i % d.every === 0) follow(d);
    }
    devices.forEach(follow);
    const text = Object.values(tables(store)).join('\n');
    for (const gone of left) assert.ok(!new RegExp(`\\\\*"${gone}\\\\*"`).test(text), 'nobody who has left is named anywhere');
    assert.ok(opsOf(store, id).some(([, ops]) => !ops.length), 'some of the history was given up');
  }
});

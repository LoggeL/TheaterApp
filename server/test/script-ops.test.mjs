import test from 'node:test';
import assert from 'node:assert/strict';
import { ScriptDraft, readOps, scriptLimits } from '../src/script-ops.mjs';

const block = (id, sceneId, text, extra = {}) => ({ id, sceneId, kind: 'dialogue', roles: ['ANNA'], text, microphone: '', rev: 1, ...extra });
const scene = (id, number, extra = {}) => ({ id, number, title: '', summary: '', setting: '', status: '', parked: false, rev: 1, ...extra });
const role = (id, extra = {}) => ({ id, name: id, actor: '', microphone: '', description: '', rev: 1, ...extra });
const source = () => ({
  roles: [role('ANNA'), role('BRUNO', { actor: 'Kim' }), role('CLARA')],
  scenes: [scene('s1', '1'), scene('s2', '2'), scene('s3', '3')], notes: [],
  blocks: [block('a', 's1', 'A'), block('b', 's1', 'B'), block('c', 's1', 'C'), block('d', 's2', 'D', { roles: ['BRUNO'] }), block('e', 's2', 'E', { kind: 'direction', roles: [] })],
});
const draftOf = (from = source()) => new ScriptDraft(from, { author: 7, at: '2026-12-01T18:00:00.000Z' });
/** Applies `ops` as one batch: what took effect and what was refused. */
function run(draft, ...ops) {
  const applied = [], rejected = [];
  readOps(ops).forEach((op, index) => { const r = draft.apply(op); if (r.reason) rejected.push([index, r.reason, r.current?.id ?? null]); else applied.push(...structuredClone(r.applied)); });
  return { applied, rejected };
}
const lines = (draft, sceneId) => draft.lists.get(sceneId).map(b => b.id).join('');
const insert = (id, sceneId, after, extra = {}) => ({ op: 'block.insert', id, sceneId, after, kind: 'dialogue', roles: ['ANNA'], text: id, microphone: '', ...extra });
const scenes = draft => draft.scenes.map(s => `${s.id}:${s.number}`).join(' ');

test('lines go behind their anchor, or to the nearest place that is left', () => {
  const draft = draftOf();
  assert.deepEqual(run(draft, insert('x', 's1', 'a')).applied, [{ op: 'block.insert', id: 'x', sceneId: 's1', kind: 'dialogue', roles: ['ANNA'], text: 'x', microphone: '', rev: 1, after: 'a' }]);
  assert.equal(lines(draft, 's1'), 'axbc');
  run(draft, insert('y', 's1', null));
  assert.equal(lines(draft, 's1'), 'yaxbc');
  // b and x are gone: behind a, the line before them. The op says where it really went.
  run(draft, { op: 'block.delete', ids: ['b', 'x'] });
  assert.equal(run(draft, insert('z', 's1', 'b')).applied[0].after, 'a');
  assert.equal(lines(draft, 's1'), 'yazc');
  // Everything before it is gone, too: the start of the scene.
  run(draft, { op: 'block.delete', ids: ['y', 'a', 'z'] });
  assert.equal(run(draft, insert('w', 's1', 'b')).applied[0].after, null);
  // An anchor nobody knows, or one in another scene: the end of the scene.
  assert.equal(run(draft, insert('v', 's1', 'nie')).applied[0].after, 'c');
  assert.equal(run(draft, insert('u', 's1', 'd')).applied[0].after, 'v');
  assert.deepEqual(run(draft, insert('t', 'weg', null)).rejected, [[0, 'missing', null]]);
});

test('an anchor that was moved to another scene leaves its place behind', () => {
  const draft = draftOf();
  run(draft, { op: 'block.move', ids: ['b'], sceneId: 's2', after: null });
  assert.equal(run(draft, insert('x', 's1', 'b')).applied[0].after, 'a');
  assert.deepEqual([lines(draft, 's1'), lines(draft, 's2')], ['axc', 'bde']);
});

test('moving lines keeps them together, wherever they stood, and themselves out of the way', () => {
  const draft = draftOf();
  assert.deepEqual(run(draft, { op: 'block.move', ids: ['c', 'd', 'weg'], sceneId: 's1', after: 'a' }).applied, [{ op: 'block.move', ids: ['c', 'd'], sceneId: 's1', after: 'a' }]);
  assert.equal(lines(draft, 's1'), 'acdb');
  assert.equal(run(draft, { op: 'block.move', ids: ['c', 'd'], sceneId: 's1', after: 'd' }).applied[0].after, 'a');
  assert.equal(lines(draft, 's1'), 'acdb');
  assert.equal(draft.blocks.get('d').sceneId, 's1');
  assert.deepEqual(run(draft, { op: 'block.move', ids: ['weg'], sceneId: 's1', after: null }, { op: 'block.move', ids: ['a'], sceneId: 'weg', after: null }).rejected, [[0, 'missing', null], [1, 'missing', null]]);
  assert.deepEqual(run(draft, { op: 'block.delete', ids: ['a', 'weg'] }).applied, [{ op: 'block.delete', ids: ['a'] }]);
});

test('an update of the same field in between is a conflict, one of another field is not', () => {
  const draft = draftOf();
  assert.deepEqual(run(draft, { op: 'block.update', id: 'a', rev: 1, set: { text: 'Neu' } }).applied, [{ op: 'block.update', id: 'a', rev: 2, set: { text: 'Neu' } }]);
  // The next batch, from a device that has not seen it.
  const other = draftOf(draft.source);
  assert.deepEqual(run(other, { op: 'block.update', id: 'a', rev: 1, set: { text: 'Anders' } }).rejected, [[0, 'conflict', 'a']]);
  assert.deepEqual(run(other, { op: 'block.update', id: 'a', rev: 1, set: { microphone: '3' } }).applied[0].rev, 3);
  assert.equal(other.blocks.get('a').text, 'Neu');
  // Both wrote the same: nothing to choose.
  assert.deepEqual(run(other, { op: 'block.update', id: 'a', rev: 1, set: { text: 'Neu' } }), { applied: [{ op: 'block.update', id: 'a', rev: 3, set: { text: 'Neu' } }], rejected: [] });
  assert.deepEqual(run(other, { op: 'block.update', id: 'weg', rev: 1, set: { text: 'x' } }).rejected, [[0, 'missing', null]]);
});

test('several updates of one entry in a batch may all name the rev they started from', () => {
  const draft = draftOf(), { applied, rejected } = run(draft,
    { op: 'block.update', id: 'a', rev: 1, set: { text: 'Neu' } }, { op: 'block.update', id: 'a', rev: 1, set: { roles: ['BRUNO'] } }, { op: 'block.update', id: 'a', rev: 1, set: { text: 'Neuer' } });
  assert.deepEqual(rejected, []);
  assert.deepEqual(applied.map(x => x.rev), [2, 3, 4]);
  assert.deepEqual([draft.blocks.get('a').text, draft.blocks.get('a').roles], ['Neuer', ['BRUNO']]);
});

test('only spoken lines have roles, and one without a role may wait for it', () => {
  const draft = draftOf();
  assert.deepEqual(run(draft, insert('x', 's1', 'c', { roles: [] })).rejected, []);
  assert.deepEqual(run(draft, { op: 'block.update', id: 'a', rev: 1, set: { kind: 'lighting' } }).applied[0].set, { kind: 'lighting', roles: [] });
  assert.deepEqual(run(draft, insert('y', 's1', 'c', { kind: 'audio', roles: ['ANNA'] })).applied[0].roles, []);
  // The text of a line is never lost because nobody knows its role any more.
  assert.deepEqual(run(draft, insert('z', 's1', 'c', { roles: ['WEG', 'BRUNO'] })).applied[0].roles, ['BRUNO']);
  assert.deepEqual(run(draft, insert('w', 's1', 'c', { roles: ['WEG'] })).applied[0].roles, []);
  assert.deepEqual(run(draft, { op: 'block.update', id: 'b', rev: 1, set: { roles: ['WEG'] } }).rejected, [[0, 'missing', 'b']]);
});

test('deleted entries come back under their id, even in the same batch, with what only the server knows', () => {
  const from = source();
  from.blocks[1].legacy = { speaker: 'ANNA UND BRUNO' };
  const draft = draftOf(from), again = insert('b', 's1', 'a', { text: 'B' });
  const { applied, rejected } = run(draft, { op: 'block.delete', ids: ['b'] }, again);
  assert.deepEqual(rejected, []);
  assert.equal(applied[1].rev, 2, 'the rev goes on, so nothing old slips through');
  assert.deepEqual(draft.blocks.get('b').legacy, { speaker: 'ANNA UND BRUNO' });
  assert.equal(lines(draft, 's1'), 'abc');
  // The same insert again changes nothing, another text under this id is refused.
  assert.deepEqual(run(draft, again), { applied: [], rejected: [] });
  assert.deepEqual(run(draft, { ...again, text: 'Anders' }).rejected, [[0, 'exists', 'b']]);
  // A whole scene, and a role.
  const undone = run(draft, { op: 'scene.delete', id: 's2' }, { op: 'scene.insert', id: 's2', after: 's1', number: '2' }, insert('d', 's2', null, { text: 'D', roles: ['BRUNO'] }), { op: 'role.delete', id: 'CLARA' }, { op: 'role.insert', id: 'CLARA', name: 'CLARA', rev: 1, extra: 'x' });
  assert.deepEqual(undone.rejected, []);
  assert.equal(scenes(draft), 's1:1 s2:2 s3:3');
  assert.equal(lines(draft, 's2'), 'd');
});

test('scenes keep their numbers until they are numbered again', () => {
  const draft = draftOf();
  run(draft, { op: 'scene.insert', id: 'n', after: 's1', number: '1.5', title: 'Dazwischen' }, { op: 'scene.move', id: 's3', after: null });
  assert.equal(scenes(draft), 's3:3 s1:1 n:1.5 s2:2');
  assert.deepEqual(run(draft, { op: 'scene.renumber' }).applied, [{ op: 'scene.renumber' }]);
  assert.equal(scenes(draft), 's3:1 s1:2 n:3 s2:4');
  assert.equal(draft.scene('s3').rev, 2);
  // Somebody set a number before hearing of it.
  assert.deepEqual(run(draftOf(draft.source), { op: 'scene.update', id: 's3', rev: 1, set: { number: '7' } }).rejected, [[0, 'conflict', 's3']]);
  assert.deepEqual(run(draft, { op: 'scene.delete', id: 'n' }).applied, [{ op: 'scene.delete', id: 'n' }]);
  // Behind a scene that is gone: behind the one before it.
  assert.equal(run(draft, { op: 'scene.insert', id: 'm', after: 'n', number: '9' }).applied[0].after, 's1');
});

test('parked scenes stand at the end, have no number and are left out when numbering', () => {
  const draft = draftOf();
  assert.deepEqual(run(draft, { op: 'scene.update', id: 's1', rev: 1, set: { parked: true } }).applied, [
    { op: 'scene.update', id: 's1', rev: 2, set: { parked: true, number: '' } }, { op: 'scene.move', id: 's1', after: 's3' }]);
  assert.equal(scenes(draft), 's2:2 s3:3 s1:');
  run(draft, { op: 'scene.renumber' });
  assert.equal(scenes(draft), 's2:1 s3:2 s1:');
  // Neither new nor moved scenes get behind it, and it does not get in front.
  run(draft, { op: 'scene.insert', id: 'n', after: 's1', number: '3' }, { op: 'scene.move', id: 's2', after: 's1' }, { op: 'scene.move', id: 's1', after: null });
  assert.equal(scenes(draft), 's3:2 n:3 s2:1 s1:');
  assert.equal(run(draft, { op: 'scene.insert', id: 'p', after: 's3', parked: true, number: '8' }).applied[0].after, 's1');
  assert.equal(scenes(draft), 's3:2 n:3 s2:1 s1: p:');
  // A number does not take it out again, only `parked` does: then it is the last scene.
  assert.deepEqual(run(draft, { op: 'scene.update', id: 's1', rev: 2, set: { number: '4' } }).applied[0].set, { number: '' });
  assert.equal(run(draft, { op: 'scene.update', id: 's1', rev: 2, set: { parked: false, number: '4' } }).applied[1].after, 's2');
  assert.equal(scenes(draft), 's3:2 n:3 s2:1 s1:4 p:');
  assert.equal(lines(draft, 's1'), 'abc');
});

test('role names are unique, and what was written for the second one goes to the first', () => {
  const draft = draftOf(), { applied, rejected } = run(draft, { op: 'role.insert', id: 'neu', name: ' clara ' }, insert('x', 's1', 'c', { roles: ['neu'] }));
  assert.deepEqual(rejected, [[0, 'duplicate', 'CLARA']]);
  assert.deepEqual(applied[0].roles, ['CLARA']);
  assert.deepEqual(run(draft, { op: 'role.update', id: 'ANNA', rev: 1, set: { name: 'Bruno' } }).rejected, [[0, 'duplicate', 'ANNA']]);
  assert.deepEqual(run(draft, { op: 'role.update', id: 'ANNA', rev: 1, set: { name: 'Anna Maria' } }).rejected, []);
  // The id of a renamed role stays taken: readers find a role by either.
  assert.deepEqual(run(draft, { op: 'role.insert', id: 'zwei', name: 'Anna' }).rejected, [[0, 'duplicate', 'ANNA']]);
  assert.deepEqual(run(draft, { op: 'role.update', id: 'ANNA', rev: 1, set: { name: ' ' } }).rejected, [[0, 'invalid', 'ANNA']]);
  assert.deepEqual(draft.blocks.get('a').roles, ['ANNA'], 'lines follow the id, not the name');
});

test('merging roles moves the lines and what the other one lacks; a role with lines cannot be deleted', () => {
  const draft = draftOf();
  run(draft, { op: 'block.update', id: 'a', rev: 1, set: { roles: ['ANNA', 'BRUNO'] } });
  assert.deepEqual(run(draft, { op: 'role.delete', id: 'BRUNO' }).rejected, [[0, 'used', 'BRUNO']]);
  assert.deepEqual(run(draft, { op: 'role.merge', from: 'BRUNO', into: 'ANNA' }).applied, [{ op: 'role.merge', from: 'BRUNO', into: 'ANNA' }, { op: 'role.update', id: 'ANNA', rev: 2, set: { actor: 'Kim' } }]);
  assert.deepEqual([draft.blocks.get('a').roles, draft.blocks.get('d').roles], [['ANNA'], ['ANNA']]);
  // Lines written for the merged role meanwhile, and the merge again.
  assert.deepEqual(run(draft, insert('x', 's1', 'c', { roles: ['BRUNO'] })).applied[0].roles, ['ANNA']);
  assert.deepEqual(run(draft, { op: 'role.merge', from: 'BRUNO', into: 'ANNA' }), { applied: [], rejected: [] });
  assert.deepEqual(run(draft, { op: 'role.merge', from: 'weg', into: 'ANNA' }, { op: 'role.merge', from: 'ANNA', into: 'ANNA' }, { op: 'role.merge', from: 'ANNA', into: 'BRUNO' }).rejected, [[0, 'missing', null], [1, 'invalid', 'ANNA'], [2, 'invalid', 'ANNA']]);
  assert.deepEqual(run(draft, { op: 'role.delete', id: 'CLARA' }).applied, [{ op: 'role.delete', id: 'CLARA' }]);
});

test('notes hang on something that is there and outlive it', () => {
  const draft = draftOf(), note = { op: 'note.insert', id: 'n', on: 'block', target: 'a', text: 'Pointe schärfen', by: { id: 99, name: 'x' }, at: 'x' };
  assert.deepEqual(run(draft, note).applied, [{ op: 'note.insert', id: 'n', on: 'block', target: 'a', by: 7, at: '2026-12-01T18:00:00.000Z', text: 'Pointe schärfen', done: false, rev: 1 }], 'who and when is said by the server');
  assert.deepEqual(run(draft, { ...note, id: 'm', target: 'weg' }).rejected, [[0, 'missing', null]]);
  assert.equal(run(draft, { op: 'note.update', id: 'n', rev: 1, set: { done: true } }).applied[0].rev, 2);
  run(draft, { op: 'block.delete', ids: ['a'] });
  assert.equal(draft.note('n').done, true);
  assert.deepEqual(run(draft, { op: 'note.delete', id: 'n' }, { op: 'note.delete', id: 'n' }).rejected, [[1, 'missing', null]]);
  // Undone by somebody else: it stays the note of its author.
  const other = new ScriptDraft(draft.source, { author: 8, at: '2026-12-02T00:00:00.000Z', memory: { deleted: () => draft.deletedEntry('note', 'n'), before: () => null } });
  const back = run(other, { ...note, text: 'Pointe schärfen', done: true, target: 'b' }).applied[0];
  assert.deepEqual([back.by, back.at, back.done], [7, '2026-12-01T18:00:00.000Z', true]);
});

test('only changes the ensemble can see count as unpublished', () => {
  const seen = (...ops) => { const draft = draftOf(); run(draft, { op: 'scene.update', id: 's3', rev: 1, set: { parked: true } }); draft.changed = draft.published = false; const { rejected } = run(draft, ...ops); assert.deepEqual(rejected, []); return [draft.changed, draft.published]; };
  assert.deepEqual(seen({ op: 'block.update', id: 'a', rev: 1, set: { text: 'Neu' } }), [true, true]);
  assert.deepEqual(seen({ op: 'block.update', id: 'a', rev: 1, set: { text: 'A' } }), [false, false]);
  assert.deepEqual(seen({ op: 'scene.update', id: 's1', rev: 1, set: { summary: 'x', setting: 'y', status: 'done' } }), [true, false]);
  assert.deepEqual(seen({ op: 'role.update', id: 'ANNA', rev: 1, set: { description: 'x', microphone: '3' } }), [true, false]);
  assert.deepEqual(seen(insert('x', 's3', null)), [true, false]);
  assert.deepEqual(seen({ op: 'block.move', ids: ['a'], sceneId: 's3', after: null }), [true, true]);
  assert.deepEqual(seen({ op: 'note.insert', id: 'n', on: 'scene', target: 's1', text: 'x' }), [true, false]);
  assert.deepEqual(seen({ op: 'scene.update', id: 's3', rev: 2, set: { parked: false } }), [true, true]);
});

test('values are cleaned, and a value nobody can use refuses its op only', () => {
  const draft = draftOf(), { applied, rejected } = run(draft,
    insert('x', 's1', null, { text: 'Eins\r\nZwei\u0007', microphone: ' 3 ' }),
    insert('y', 's1', null, { kind: 'dance' }),
    { op: 'block.update', id: 'a', rev: 1, set: { text: 'x'.repeat(20001) } },
    { op: 'scene.update', id: 's1', rev: 1, set: { status: 'fast fertig' } },
    { op: 'block.update', id: 'b', rev: 1, set: { colour: 'red', text: 'Neu' } },
    { op: 'scene.update', id: 's2', rev: 1, set: { title: ' Im\nGarten ' } });
  assert.deepEqual([applied[0].text, applied[0].microphone], ['Eins\nZwei', '3']);
  assert.deepEqual(rejected, [[1, 'invalid', null], [2, 'invalid', 'a'], [3, 'invalid', 's1'], [4, 'invalid', 'b']]);
  assert.equal(draft.scene('s2').title, 'Im Garten');
});

test('a batch in the wrong form is refused as a whole', () => {
  const update = { op: 'block.update', id: 'a', rev: 1, set: { text: 'x' } };
  for (const ops of [undefined, null, {}, [], [null], ['x'], [[]], [{}], [{ op: 'block' }], [{ op: 'block.paint' }], [{ op: 'constructor.insert', id: 'x' }], [{ op: '__proto__.update' }],
    [{ ...update, rev: '1' }], [{ ...update, rev: -1 }], [{ ...update, set: {} }], [{ ...update, set: [] }], [{ ...update, set: { text: 5 } }], [{ ...update, set: { roles: 'ANNA' } }], [{ ...update, id: '' }], [{ ...update, id: 'x'.repeat(201) }], [{ ...update, id: 'a\n' }],
    [insert('cue-a-1', 's1', null)], [insert('scene-1', 's1', null)], [insert('ü', 's1', null)], [insert('x', undefined, null)], [insert('x', 's1', 5)], [{ op: 'scene.insert', id: '0' }], [{ op: 'scene.insert', id: '__proto__' }],
    [{ op: 'block.delete', ids: [] }], [{ op: 'block.delete', ids: 'a' }], [{ op: 'role.merge', from: 'a' }], [{ op: 'note.insert', id: 'n', on: 'play', target: 'x', text: '' }], [{ op: 'scene.update', id: 's1', rev: 1, set: { parked: 'ja' } }]])
    assert.throws(() => readOps(ops), { status: 400 }, JSON.stringify(ops));
  assert.throws(() => readOps(Array.from({ length: scriptLimits.ops + 1 }, () => update)), { status: 413 });
  assert.throws(() => readOps([{ op: 'scene.renumber' }], { live: true }), { status: 400 });
  const full = draftOf();
  assert.throws(() => { for (let i = 0; i <= scriptLimits.blocks; i++) full.apply(readOps([insert(`n${i}`, 's1', null)])[0]); }, { status: 413 });
});

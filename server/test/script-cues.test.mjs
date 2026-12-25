import test from 'node:test';
import assert from 'node:assert/strict';
import { apiFeatures } from '../src/theater.mjs';
import { toScriptDocument } from '../src/mobile-scripts.mjs';
import { createScript, takeOverScript } from '../src/script-source.mjs';
import { openCopy, shareStory, sharedStories } from '../src/story-access.mjs';
import { author, desk, oddTable, plainTable, serve, writers } from './script-fixture.mjs';

// The right `cues` ("Technik"): cues of the published version and nothing else (docs/script-editor.md).
// Tessa has it, Sam and Robin may edit scripts, Kim may do nothing but read.

const cueOf = (id, after, text, rest = {}) => ({ op: 'block.insert', id, sceneId: '1', after, kind: 'lighting', roles: [], text, microphone: '', ...rest });
const onlyCues = { status: 403, code: 'only_cues' }, closed = { status: 404, code: 'private_script' };
let n = 0;

async function stage(t, { rows = plainTable(), secret = false } = {}) {
  const all = writers(t, { rows }), { theater, store, action, people, service } = all;
  people.tessa = action({ action: 'member.save', name: 'Tessa' }).id;
  theater.session({ uid: 'tessa', name: 'Tessa', email: 'tessa@example.com', email_verified: true });
  action({ action: 'account.approve', uid: 'tessa', personId: people.tessa, version: 1, role: 'member', permissions: ['cues'] });
  let id = 'garten';
  if (secret) {
    author(all, 'sam');
    id = createScript(theater, 'sam', { title: 'Im Garten', requestId: `cues-${++n}` }).id;
    desk(theater, 'sam', id).save([{ op: 'role.insert', id: 'mia', name: 'Mia' }, { op: 'scene.insert', id: '1', after: null, number: '1', title: 'Garten' }, { op: 'scene.insert', id: '2', after: '1', number: '2', title: 'Haus' },
      cueOf('l1', null, 'Licht an'), cueOf('l2', 'l1', 'Wer ist da?', { kind: 'dialogue', roles: ['mia'] }), cueOf('l3', 'l2', 'Mia geht ab.', { kind: 'direction' }), cueOf('l4', 'l3', 'Klingeln', { kind: 'audio' }),
      cueOf('l5', null, 'Niemand.', { sceneId: '2', kind: 'dialogue', roles: ['mia'] }), cueOf('l6', 'l5', 'Licht aus', { sceneId: '2' })]);
    desk(theater, 'sam', id).publish('Erste');
  } else {
    theater.importScript('admin', { id, title: 'Der Garten' }, toScriptDocument(id, rows));
    await takeOverScript(theater, 'admin', id, service);
  }
  /** What everybody reads: `[id, kind, text]` of the written lines. */
  const lines = () => store.get('scripts', id).cues.filter(c => !c.isAutoMic && c.category !== 'scene').map(c => [c.id, c.category, c.text]);
  /** As the app sends it: without knowing how far the script is, but what the line said before. */
  const send = (uid, ops, batchId = `cues-${++n}`) => desk(theater, uid, id).save(ops, { base: 0, live: true, batchId });
  const change = (line, set, was = Object.fromEntries(Object.keys(set).map(f => [f, line[f] ?? '']))) => ({ op: 'block.update', id: line.id, rev: 0, set, was });
  const sam = desk(theater, 'sam', id), tables = ['script_sources', 'script_scenes', 'script_batches', 'script_gone', 'script_editions', 'script_backups', 'script_copies'];
  return {
    ...all, id, sam, lines, change, line: x => lines().find(l => l[0] === x || l[2] === x), tessa: (ops, batchId) => send('tessa', ops, batchId), send,
    stored: () => JSON.stringify([store.get('productions', id), store.get('scripts', id), ...tables.map(table => store.db.prepare(`SELECT * FROM ${table}`).all())]),
  };
}

test('the right comes with scripts and with being an author, and is granted like the others', async t => {
  const { theater, store, action } = await stage(t), rights = uid => theater.snapshot(uid).user.permissions;
  assert.ok(apiFeatures.includes('cueEditing'));
  assert.deepEqual([rights('tessa'), rights('kim')], [['cues'], []]);
  for (const uid of ['admin', 'sam', 'tessa']) assert.equal(theater.permitted(uid, 'cues').uid, uid);
  assert.throws(() => theater.permitted('kim', 'cues'), { status: 403, message: 'Hierfür fehlt das Recht „Technik“.' });
  assert.throws(() => theater.permitted('tessa', 'script'), { status: 403 });
  const set = (permissions, known) => action({ action: 'account.permissions', uid: 'kim', permissions, ...(known ? { known } : {}), version: store.account('kim').version });
  set(['cues'], ['events', 'cues', 'script', 'author']);
  assert.deepEqual(rights('kim'), ['cues']);
  // An app that does not know the right leaves it alone.
  set(['events'], ['events', 'script', 'author']);
  assert.deepEqual(store.account('kim').permissions, ['cues', 'events']);
  set([]);
  assert.deepEqual(store.account('kim').permissions, ['cues']);
  set([], ['events', 'cues', 'script', 'author']);
  assert.deepEqual(store.account('kim').permissions, []);
});

test('the crew changes, adds and removes cues of the published version, and the author sees who it was', async t => {
  const { theater, id, sam, lines, line, change, tessa, people, store } = await stage(t), before = lines(), { seq: from } = sam.read().source;
  const light = sam.block('Morgenlicht'), spoken = sam.block('Schon wieder?');
  assert.deepEqual(tessa(change(light, { text: 'Morgenlicht, langsam' })), { rejected: [] });
  assert.deepEqual(tessa([cueOf('neu-1', spoken.id, 'Blitz'), cueOf('neu-2', null, 'Donner', { kind: 'audio', before: spoken.id })]), { rejected: [] });
  const at = lines().findIndex(l => l[0] === spoken.id);
  assert.deepEqual(lines().slice(at - 1, at + 2), [['neu-2', 'audio', 'Donner'], [spoken.id, 'dialogue', 'Schon wieder?'], ['neu-1', 'lighting', 'Blitz']]);
  // One kind of cue may become another.
  tessa(change({ id: 'neu-1', kind: 'lighting' }, { kind: 'technical' }));
  assert.equal(line('neu-1')[1], 'technical');
  // The working copy has it all, and both are still the same.
  const { source, published } = sam.read();
  assert.deepEqual([source.seq, source.blocks.map(b => [b.id, b.kind, b.text])], [published.seq, lines()]);
  const { batches } = sam.changes(from);
  assert.deepEqual(batches.map(b => b.by), Array(3).fill({ id: people.tessa, name: 'Tessa' }));
  assert.deepEqual(batches[0].ops, [{ op: 'block.update', id: light.id, rev: light.rev + 1, set: { text: 'Morgenlicht, langsam' } }]);
  // Gone and taken back, it is what it was.
  const was = lines(), document = JSON.stringify(theater.script('kim', id).cues);
  tessa({ op: 'block.delete', ids: ['neu-2', light.id] });
  assert.deepEqual(lines().map(l => l[0]), was.map(l => l[0]).filter(x => x !== 'neu-2' && x !== light.id));
  assert.deepEqual(tessa([cueOf(light.id, null, 'egal'), cueOf('neu-2', null, 'egal')]), { rejected: [] });
  assert.deepEqual(lines(), was);
  assert.equal(JSON.stringify(theater.script('kim', id).cues), document);
  assert.deepEqual(sam.read().source.blocks.map(b => [b.id, b.kind, b.text]), was);
  // Repeating a batch is no second change.
  const { seq } = sam.read().source;
  tessa({ op: 'block.delete', ids: ['neu-1'] }, 'einmal'); tessa({ op: 'block.delete', ids: ['neu-1'] }, 'einmal');
  assert.equal(sam.read().source.seq, seq + 1);
  assert.equal(before.length, lines().length - 1);
  assert.equal(store.get('productions', id).scriptEdition, 1, 'no new edition');
});

test('nothing but cues can be changed, and a line of text stays one', async t => {
  const { sam, tessa, change, stored, line } = await stage(t), was = stored();
  const [light, spoken, direction] = ['Morgenlicht', 'Schon wieder?', 'Bruno geht ab.'].map(sam.block), ok = cueOf('gut', null, 'Blitz');
  for (const [name, op] of Object.entries({
    'the text of a line': change(spoken, { text: 'Anders' }), 'a direction': change(direction, { text: 'Anders' }),
    'who speaks': { ...change(spoken, {}), set: { roles: ['CLARA'] } }, 'a line into a cue': change(spoken, { kind: 'lighting' }), 'a direction into a cue': change(direction, { kind: 'audio' }),
    'a cue into a line': change(light, { kind: 'dialogue' }), 'a cue into a line somebody speaks': { ...change(light, { kind: 'dialogue' }), set: { kind: 'dialogue', roles: ['ANNA'] } }, 'a cue into a direction': change(light, { kind: 'direction' }), 'a cue with roles': { ...change(light, {}), set: { roles: ['ANNA'] } },
    'a new line': cueOf('x', null, 'Hallo', { kind: 'dialogue', roles: ['ANNA'] }), 'a new direction': cueOf('x', null, 'Hallo', { kind: 'direction' }), 'a new cue with roles': cueOf('x', null, 'Hallo', { roles: ['ANNA'] }), 'a new line of no kind': (({ kind, ...x }) => x)(cueOf('x', null, 'Hallo')),
    'deleting a line': { op: 'block.delete', ids: [spoken.id] }, 'deleting one among cues': { op: 'block.delete', ids: [light.id, direction.id] },
  })) {
    assert.throws(() => tessa(op), onlyCues, name);
    // All of the batch or nothing.
    assert.throws(() => tessa([ok, op]), onlyCues, name);
    assert.equal(stored(), was, name);
  }
  assert.throws(() => tessa({ op: 'block.update', id: light.id, rev: 0, set: { text: 'x' } }), { status: 400 });
  // Everything else a batch can hold is not for the reader at all.
  for (const op of [
    { op: 'block.move', ids: [light.id], sceneId: '2', after: null }, { op: 'scene.insert', id: 'x', after: null }, { op: 'scene.update', id: '1', rev: 1, set: { title: 'x' } }, { op: 'scene.update', id: '1', rev: 1, set: { parked: true } }, { op: 'scene.move', id: '1', after: '2' }, { op: 'scene.delete', id: '1' }, { op: 'scene.renumber' },
    { op: 'role.insert', id: 'x', name: 'X' }, { op: 'role.update', id: 'ANNA', rev: 1, set: { name: 'X' } }, { op: 'role.merge', from: 'ANNA', into: 'BRUNO' }, { op: 'role.delete', id: 'ANNA' },
    { op: 'note.insert', id: 'x', on: 'block', target: light.id, text: 'x' }, { op: 'note.update', id: 'x', rev: 1, set: { text: 'x' } }, { op: 'note.delete', id: 'x' }, { op: 'card.insert', id: 'x', kind: 'page', title: 'x' }, { op: 'card.update', id: 'x', rev: 1, set: { title: 'x' } }, { op: 'card.delete', id: 'x' },
  ]) { assert.throws(() => tessa(op), { status: 400 }, op.op); assert.equal(stored(), was, op.op); }
  // An id cannot be used to get at something that is there.
  assert.deepEqual(tessa([cueOf(spoken.id, null, 'x'), cueOf(light.id, null, 'x')]).rejected.map(x => x.reason), ['exists', 'exists']);
  assert.deepEqual([line(spoken.id)[2], line(light.id)[2]], ['Schon wieder?', 'Morgenlicht']);
});

test('rows of the old table that are no known kind of cue stay as they are', async t => {
  const { sam, tessa, change, stored } = await stage(t, { rows: oddTable() }), was = stored();
  for (const text of ['Eine unbekannte Kategorie', 'Eine Zeile ohne Kategorie']) {
    const odd = sam.block(text);
    assert.ok(odd, text);
    assert.throws(() => tessa(change(odd, { text: 'x' })), onlyCues, text);
    assert.throws(() => tessa({ op: 'block.delete', ids: [odd.id] }), onlyCues, text);
  }
  assert.equal(stored(), was);
  assert.deepEqual(tessa(change(sam.block('Dunkel'), { text: 'Ganz dunkel' })), { rejected: [] });
});

test('somebody else was faster: the crew gets to see the published cue and decides', async t => {
  const { sam, tessa, change, line } = await stage(t), light = sam.block('Morgenlicht');
  sam.save({ op: 'block.update', id: light.id, rev: light.rev, set: { text: 'Abendlicht' } }, { live: true });
  const { rejected } = tessa(change(light, { text: 'Mittagslicht' }));
  assert.deepEqual(rejected, [{ index: 0, reason: 'conflict', current: { id: light.id, sceneId: '1', kind: 'lighting', roles: [], text: 'Abendlicht', microphone: '' } }]);
  assert.equal(line(light.id)[2], 'Abendlicht');
  assert.deepEqual(tessa(change(rejected[0].current, { text: 'Mittagslicht' })).rejected, []);
  assert.equal(line(light.id)[2], 'Mittagslicht');
  // Another field does not carry the text along, and spaces the reader does not show are no difference.
  sam.save({ op: 'block.update', id: light.id, rev: sam.block('Mittagslicht').rev, set: { text: 'Mittags  licht ' } }, { live: true });
  assert.deepEqual(tessa([change(light, { kind: 'technical' }), change({ id: light.id, text: 'Mittags licht' }, { text: 'Nacht' })]).rejected, []);
  assert.deepEqual(line(light.id), [light.id, 'technical', 'Nacht']);
  assert.deepEqual(tessa([change({ id: 'nie', text: '' }, { text: 'x' }), { op: 'block.delete', ids: ['nie'] }, cueOf('x', null, 'x', { sceneId: 'nie' })]).rejected.map(x => [x.reason, x.current]), Array(3).fill(['missing', null]));
});

test('every other way into the script stays closed for the crew and answers like for everybody', async t => {
  const all = await stage(t, { secret: true }), { theater, id, sam, stored } = all;
  sam.save(cueOf('g1', 'l1', 'Geheimer Entwurf', { kind: 'audio' }));
  const api = await serve(t, { theater }), was = stored(), { seq } = sam.read().source;
  const op = cueOf('x', 'l1', 'Blitz');
  for (const [method, path, body] of [
    ['GET', 'source'], ['GET', 'changes?since=0'], ['GET', 'editions'], ['GET', 'editions/1'], ['GET', 'backups/1'], ['POST', 'ops', { batchId: 'a', base: 0, ops: [op] }], ['POST', 'ops', { batchId: 'b', base: seq, ops: [op], live: false }], ['POST', 'ops', {}],
    ['POST', 'publish', { seq }], ['POST', 'restore', { edition: 1, seq }], ['POST', 'start', {}], ['PUT', 'title', { title: 'Meiner', version: 1 }], ['POST', 'takeover', {}], ['POST', 'reopen', {}], ['DELETE', 'draft', { seq }],
    ['GET', 'story?scenes=1'], ['GET', 'story/shares'], ['PUT', 'story/shares', { scenes: [{ id: 's1', readers: 'all' }] }], ['GET', 'story/remarks'], ['POST', 'story/remarks', { id: 'r', sceneId: 's1', blockId: 'l1', text: 'Von der Technik' }], ['PUT', 'story/remarks/r/done', { done: true }],
  ]) {
    const at = `/productions/${id}/${path.startsWith('story') ? '' : 'script/'}${path}`, [kim, tessa] = [await api('kim')(method, at, body), await api('tessa')(method, at, body)];
    assert.ok([403, 404].includes(tessa.status), `${method} ${path}: ${tessa.status}`);
    assert.deepEqual(tessa, kim, `${method} ${path}`);
  }
  assert.equal(stored(), was);
  const production = uid => theater.snapshot(uid).productions.find(p => p.id === id);
  assert.deepEqual(production('tessa'), production('kim'));
  assert.equal((await api('kim')('POST', `/productions/${id}/script/ops`, { batchId: 'c', base: 0, ops: [op], live: true })).status, 403);
  assert.deepEqual(await api('tessa')('POST', `/productions/${id}/script/ops`, { batchId: 'c', base: 0, ops: [op], live: true }), { status: 200, body: { rejected: [] } });
});

test('what is not published does not exist for the crew, and in the archive everything stays', async t => {
  const all = await stage(t), { theater, action, store, tessa, stored, people } = all;
  author(all, 'sam');
  const draft = createScript(theater, 'sam', { title: 'Geheim', requestId: 'geheim' }).id, begun = action({ action: 'production.save', title: 'Offen' }).id;
  const told = id => { try { desk(theater, 'tessa', id).save(cueOf('x', null, 'x'), { base: 0, live: true }); return null; } catch ({ status, code, message }) { return [status, code, message]; } };
  assert.deepEqual(told(draft), told('gibt-es-nicht'));
  // Nor to be changed, if it was given to them to read.
  desk(theater, 'sam', draft).save([{ op: 'scene.insert', id: '1', after: null, title: 'Garten' }, cueOf('l1', null, 'Licht an')]);
  shareStory(theater, 'sam', draft, { scenes: [{ id: '1', readers: 'review' }], reviewers: [{ id: people.tessa, reviews: true }] });
  assert.ok(JSON.stringify(sharedStories(theater, 'tessa')).includes(draft));
  assert.deepEqual(told(draft), told('gibt-es-nicht'));
  const none = told(begun);
  assert.equal(none[0], 404);
  store.put('productions', begun, { ...store.get('productions', begun), scriptSource: 'app' });
  assert.deepEqual(told(begun), none, 'that somebody has begun one is not said');
  action({ action: 'production.archive', id: 'garten', archived: true, version: store.get('productions', 'garten').version });
  const was = stored();
  assert.throws(() => tessa(cueOf('x', null, 'x')), { status: 409, code: 'archived' });
  assert.equal(stored(), was);
});

test('a private working copy: the crew changes the edition, the draft follows, and nobody hears of it', async t => {
  const all = await stage(t, { secret: true }), { sam, tessa, change, line, lines, stored, theater, id } = all;
  // In the draft: l1 rewritten, l4 struck, l6 as everybody knows it, a scene and a cue nobody else has.
  sam.save([{ op: 'block.update', id: 'l1', rev: 1, set: { text: 'Geheimlicht' } }, { op: 'block.delete', ids: ['l4'] }, { op: 'scene.insert', id: '3', after: '2', number: '3', title: 'Geheim' }, cueOf('g1', null, 'Geheimton', { sceneId: '3', kind: 'audio' }), cueOf('g2', 'l1', 'Geheimnebel', { kind: 'technical' })]);
  const answers = [], say = ops => { const answer = tessa(ops); answers.push(answer); return answer; };
  assert.deepEqual(say(change({ id: 'l6', text: 'Licht aus' }, { text: 'Licht langsam aus' })), { rejected: [] });
  assert.deepEqual(say(change({ id: 'l1', text: 'Licht an' }, { text: 'Licht langsam an' })), { rejected: [] });
  assert.deepEqual(say(change({ id: 'l4', text: 'Klingeln' }, { text: 'Zweimal klingeln' })), { rejected: [] });
  assert.deepEqual(say([cueOf('neu', 'l4', 'Blitz'), cueOf('neu-2', 'l5', 'Donner', { kind: 'audio', sceneId: '2' })]), { rejected: [] });
  assert.deepEqual(lines().map(l => l[2]), ['Licht langsam an', 'Wer ist da?', 'Mia geht ab.', 'Zweimal klingeln', 'Blitz', 'Niemand.', 'Donner', 'Licht langsam aus']);
  const texts = () => sam.read().source.blocks.map(b => b.text);
  // The author's own words stay; next to a struck line the new cue goes to the next one above it.
  assert.deepEqual(texts(), ['Geheimlicht', 'Geheimnebel', 'Wer ist da?', 'Mia geht ab.', 'Blitz', 'Niemand.', 'Donner', 'Licht langsam aus', 'Geheimton']);
  // What only the draft has is not there, by any name.
  assert.deepEqual(say([change({ id: 'g1', text: 'x' }, { text: 'y' }), { op: 'block.delete', ids: ['g2'] }, cueOf('y', null, 'y', { sceneId: '3' })]).rejected.map(x => [x.reason, x.current]), Array(3).fill(['missing', null]));
  assert.deepEqual(say(change({ id: 'l1', text: 'Licht an' }, { text: 'z' })).rejected[0].current.text, 'Licht langsam an');
  assert.ok(!JSON.stringify(answers).includes('eheim'));
  // Taken away and back: what the author had struck or rewritten stays theirs.
  for (const id of ['l1', 'l4', 'neu']) say({ op: 'block.delete', ids: [id] });
  assert.deepEqual(texts(), ['Geheimlicht', 'Geheimnebel', 'Wer ist da?', 'Mia geht ab.', 'Niemand.', 'Donner', 'Licht langsam aus', 'Geheimton']);
  for (const id of ['neu', 'l4', 'l1']) say(cueOf(id, null, ''));
  assert.deepEqual(lines().slice(0, 5).map(l => l[2]), ['Licht langsam an', 'Wer ist da?', 'Mia geht ab.', 'Zweimal klingeln', 'Blitz']);
  assert.deepEqual(texts(), ['Geheimlicht', 'Geheimnebel', 'Wer ist da?', 'Mia geht ab.', 'Blitz', 'Niemand.', 'Donner', 'Licht langsam aus', 'Geheimton']);
  // The author still has something to publish, and what they publish is what they saw.
  const { source, published } = sam.read();
  assert.ok(published.seq < source.seq);
  sam.publish('Zweite');
  assert.deepEqual(lines().map(l => l[2]), texts());
  assert.ok(line('neu') && line('neu-2'));
  // An admin has no part in it either, but the same right to cues.
  assert.throws(() => desk(theater, 'admin', id).read(), closed);
  assert.deepEqual(all.send('admin', change({ id: 'l6', text: 'Licht langsam aus' }, { text: 'Black' })), { rejected: [] });
  const was = stored();
  assert.throws(() => all.send('admin', change({ id: 'l2', text: 'Wer ist da?' }, { text: 'x' })), closed);
  assert.throws(() => all.send('admin', { op: 'block.update', id: 'l6', rev: 9, set: { text: 'x' } }), closed, 'as an app from before sends it');
  assert.equal(stored(), was);
  assert.equal(sam.block('Black').id, 'l6');
});

test('a cue finds its place in a draft that has struck, moved or put aside what was around it', async t => {
  const { sam, tessa, line } = await stage(t, { secret: true }), scene = () => { const { scenes, blocks } = sam.read().source; return scenes.map(x => [x.id, blocks.filter(b => b.sceneId === x.id).map(b => b.id)]); };
  sam.save([{ op: 'block.delete', ids: ['l2', 'l3', 'l4'] }, { op: 'block.move', ids: ['l1'], sceneId: '2', after: 'l5' }]);
  // Beside a line that was moved it goes along; where nothing is left it stays in its scene.
  tessa([cueOf('a', 'l1', 'A'), cueOf('b', null, 'B', { before: 'l1' }), cueOf('c', 'l3', 'C')]);
  assert.deepEqual(scene(), [['1', ['c']], ['2', ['l5', 'b', 'l1', 'a', 'l6']]]);
  // Without its scene it goes with the lines that were rescued from it.
  sam.save({ op: 'scene.delete', id: '1' });
  tessa(cueOf('d', 'l2', 'D'));
  assert.deepEqual(scene(), [['2', ['l5', 'b', 'l1', 'a', 'd', 'l6']]]);
  // With the scene all struck it goes, too. Everybody still reads it until the next edition.
  sam.save({ op: 'block.delete', ids: ['b', 'l1', 'a', 'd'] });
  assert.deepEqual(tessa(cueOf('e', 'l2', 'E')), { rejected: [] });
  assert.deepEqual([scene(), line('e')?.[2]], [[['2', ['l5', 'l6']]], 'E']);
  assert.deepEqual(tessa([{ op: 'block.delete', ids: ['e'] }]), { rejected: [] });
  assert.deepEqual(tessa(cueOf('e', null, '')), { rejected: [] });
  assert.equal(line('e')[2], 'E');
  const { source, published } = sam.read();
  assert.ok(published.seq < source.seq, 'there is something to publish, so the author looks at the differences');
});

test('an open working copy: whoever edits scripts goes the way they always went', async t => {
  const { store, id, sam, send, tessa, change, line } = await stage(t, { secret: true });
  openCopy(store, id);
  sam.save({ op: 'block.update', id: 'l2', rev: 1, set: { text: 'Wer da?' } });
  const answer = send('admin', { op: 'block.update', id: 'l6', rev: 1, set: { text: 'Black' } });
  assert.deepEqual([answer.rejected, typeof answer.seq], [[], 'number']);
  assert.deepEqual(tessa(change({ id: 'l6', text: 'Black' }, { text: 'Blackout' })), { rejected: [] });
  assert.deepEqual([line('l6')[2], line('l2')[2]], ['Blackout', 'Wer ist da?']);
});

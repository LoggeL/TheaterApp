import test from 'node:test';
import assert from 'node:assert/strict';
import { ScriptDraft, readOps } from '../src/script-ops.mjs';
import { createScript, reopenScript, takeOverScript } from '../src/script-source.mjs';
import { shareStory, sharedStory } from '../src/story-access.mjs';
import { apiFeatures } from '../src/theater.mjs';
import { author, desk, device, serve, sorted, writers } from './script-fixture.mjs';

// The free text of a scene (docs/script-editor.md, „Frei schreiben“): `draft` belongs to the working
// copy alone, and it does not get lost without anybody noticing.

const free = 'Mia kommt.\n\nmia: Kalt heute.\ntom: Geht so.';
const line = (id, after, text, rest = {}) => ({ op: 'block.insert', id, sceneId: 's1', after, kind: 'dialogue', roles: ['mia'], text, ...rest });
const write = (draft, rev, id = 's1') => ({ op: 'scene.update', id, rev, set: { draft } });
let plays = 0;

/** A draft of Sam's with two scenes, the second one without a line; `robin` writes along unless Sam is an author. */
function play(t, { secret = false } = {}) {
  const all = writers(t), { theater, store } = all;
  if (secret) author(all, 'sam');
  const { id } = createScript(theater, 'sam', { title: 'Am See', requestId: `free-${++plays}` }), sam = desk(theater, 'sam', id);
  sam.save([
    { op: 'role.insert', id: 'mia', name: 'Mia' }, { op: 'role.insert', id: 'tom', name: 'Tom' },
    { op: 'scene.insert', id: 's1', after: null, number: '1', title: 'Am Ufer' }, line('l1', null, 'Kalt heute.'), line('l2', 'l1', 'Geht so.', { roles: ['tom'] }),
    { op: 'scene.insert', id: 's2', after: 's1', number: '2', title: 'Im Boot' }, line('m1', null, 'Wir sinken.', { sceneId: 's2' }),
  ]);
  const scene = (sceneId, of = sam) => of.read().source.scenes.find(x => x.id === sceneId);
  return { ...all, id, sam, robin: desk(theater, 'robin', id), scene, history: () => store.db.prepare('SELECT seq, ops FROM script_batches WHERE production_id=? ORDER BY seq').all(id).map(b => JSON.parse(b.ops)), rev: sceneId => scene(sceneId).rev };
}
/** A working copy in memory with one scene. */
const alone = (scene = {}) => new ScriptDraft({ roles: [], scenes: [{ id: 's1', number: '1', title: 'Am Ufer', rev: 1, ...scene }], blocks: [], notes: [], cards: [] });
const apply = (draft, ...ops) => readOps(ops).map(op => draft.apply(op));

test('the server says that it knows free text', () => assert.ok(apiFeatures.includes('scriptDraft')));

test('free text is a field of the scene, kept as it was written', () => {
  const draft = alone(), text = '  Mia kommt.\r\n\r\n\tmia:  Kalt …\n';
  const [{ applied }] = apply(draft, write(text, 1));
  assert.deepEqual(applied, [{ op: 'scene.update', id: 's1', rev: 2, set: { draft: '  Mia kommt.\n\n\tmia:  Kalt …\n' } }]);
  assert.equal(draft.source.scenes[0].draft, '  Mia kommt.\n\n\tmia:  Kalt …\n');
  // Nobody but the author sees that something has changed.
  assert.equal(draft.published, false);
  assert.equal(apply(draft, write('a'.repeat(60000), 2))[0].reason, undefined);
  const [{ reason, current }] = apply(draft, write('a'.repeat(60001), 3));
  assert.deepEqual([reason, current.draft.length], ['invalid', 60000]);
  assert.throws(() => apply(draft, { op: 'scene.update', id: 's1', rev: 3, set: { draft: 7 } }), { status: 400 });
});

test('the free text of two devices is a conflict that shows both, other fields are none', () => {
  const first = alone({ draft: 'Anfang', rev: 4 });
  assert.equal(apply(first, write('Anfang von hier', 4))[0].reason, undefined);
  const draft = new ScriptDraft(first.source);
  const [{ reason, current }] = apply(draft, write('Anfang von dort', 4));
  assert.deepEqual([reason, current.draft, current.rev], ['conflict', 'Anfang von hier', 5]);
  assert.equal(apply(draft, { op: 'scene.update', id: 's1', rev: 4, set: { title: 'Am Steg' } })[0].reason, undefined);
  assert.equal(draft.source.scenes[0].draft, 'Anfang von hier');
});

test('putting a scene into lines is one batch, and whoever goes on typing hears of it', t => {
  const { sam, robin, scene, rev } = play(t);
  sam.save(write(free, 1));
  const base = sam.read().source.seq, started = rev('s1'), other = device(robin.read().source);
  const { rejected } = sam.save([line('l0', null, 'Mia kommt.', { kind: 'direction', roles: [] }), write('', started)]);
  assert.deepEqual([rejected, scene('s1').draft, sam.read().source.blocks.map(b => b.id)], [[], '', ['l0', 'l1', 'l2', 'm1']]);
  const late = robin.save(write(`${free}\nmia: Brr.`, started), { base });
  assert.deepEqual(late.rejected.map(({ reason, current }) => [reason, current.draft]), [['conflict', '']]);
  for (const batch of late.batches) batch.ops.forEach(other.follow);
  assert.deepEqual(sorted(other.source), sorted(sam.read().source));
  // One step back for both, the lines and the text.
  assert.deepEqual(sam.save([{ op: 'block.delete', ids: ['l0'] }, write(free, rev('s1'))]).rejected, []);
  assert.deepEqual([scene('s1').draft, sam.read().source.blocks.length], [free, 3]);
});

test('of what somebody types only the last text stays in the history', t => {
  const { sam, robin, history, rev, store, id } = play(t), before = device(sam.read().source), { seq } = sam.read().source;
  const type = (text, who = sam, sceneId = 's1') => assert.deepEqual(who.save(write(text, rev(sceneId), sceneId)).rejected, []);
  const texts = () => history().slice(seq).map(ops => ops.map(op => op.set?.draft));
  type('M'); type('Mi'); type('Mia');
  assert.deepEqual(texts(), [[], [], ['Mia']]);
  // Somebody else, another scene and another field do not count as the same typing.
  type('Mia k', robin); type('Mia ko'); type('Boot', sam, 's2');
  sam.save({ op: 'scene.update', id: 's2', rev: rev('s2'), set: { title: 'Boot' } });
  sam.save({ op: 'scene.update', id: 's2', rev: rev('s2'), set: { draft: 'Boote', summary: 'Mit Boot' } });
  type('Boote!', sam, 's2');
  assert.deepEqual(texts(), [[], [], ['Mia'], ['Mia k'], ['Mia ko'], ['Boot'], [undefined], ['Boote'], ['Boote!']]);
  // Whoever was away comes to the same script.
  for (const { ops } of sam.changes(seq).batches) ops.forEach(before.follow);
  assert.deepEqual(sorted(before.source), sorted(sam.read().source));
  // Thrown away it is still in the change before.
  type('Mia ko.'); type('');
  assert.deepEqual(texts().slice(-2), [['Mia ko.'], ['']]);
  assert.ok(!history().some(ops => ops.some(op => op.set?.draft === 'M')));
  // Neither are the changes that were not taken over.
  assert.equal(sam.save(write('Zu spät', 1)).rejected[0].reason, 'conflict');
  assert.ok(!JSON.stringify(store.db.prepare('SELECT ops FROM script_batches WHERE production_id=?').all(id)).includes('Zu spät'));
});

test('free text is nothing that waits to be published', t => {
  const { sam, scene, rev } = play(t);
  const { edition } = sam.publish('Erste');
  sam.save(write(free, rev('s1')));
  let { source, published } = sam.read();
  assert.deepEqual([published.seq, scene('s1').draft], [source.seq, free]);
  assert.equal(sam.publish('Noch einmal').edition, edition, 'nothing new to publish');
  sam.save({ op: 'block.update', id: 'l1', rev: 1, set: { text: 'Kalt.' } });
  ({ source, published } = sam.read());
  assert.ok(published.seq < source.seq);
  // Publishing leaves it where it is.
  assert.equal(sam.publish('Zweite').edition, edition + 1);
  assert.equal(scene('s1').draft, free.replace('Kalt heute.', 'Kalt.'));
});

test('no reader gets free text, whether published, shared or read as cues', async t => {
  const mark = 'Unfertiges', text = `mia: ${mark} von heute`, { theater, sam, id, rev, store, people, action, service } = play(t, { secret: true });
  sam.save([write(text, 1), { op: 'scene.insert', id: 's3', after: 's2', number: '3', title: 'Am Steg', draft: `${mark} im Entwurf` }]);
  const share = () => shareStory(theater, 'sam', id, { scenes: ['s1', 's2', 's3'].map(x => ({ id: x, readers: 'all' })), reviewers: [{ id: people.robin, reviews: true }] });
  const api = await serve(t, { theater, scriptService: { ...service, getProductions: async () => [] } });
  const everywhere = async what => {
    for (const uid of ['admin', 'robin', 'kim']) for (const path of ['/snapshot', '/stories', '/stories?scenes=1', '/notices', ...['script', 'story', 'story?scenes=1', 'story/remarks', 'script/source', 'script/changes?since=0', 'script/editions', 'script/editions/1', 'script/backups/1'].map(x => `/productions/${id}/${x}`)]) {
      const { body } = await api(uid)('GET', path), answer = JSON.stringify(body);
      assert.ok(!answer.includes(mark) && !answer.includes('"draft":"'), `${what}: ${uid} ${path}`);
    }
    for (const table of ['script_editions', 'script_stands']) assert.ok(!JSON.stringify(store.db.prepare(`SELECT * FROM ${table}`).all()).includes(mark), `${what}: ${table}`);
    assert.ok(!JSON.stringify([store.all('scripts'), store.all('productions'), store.all('pushJobs'), store.all('emailJobs'), store.db.prepare('SELECT * FROM audit').all()]).includes(mark), what);
  };
  share();
  await everywhere('shared');
  // What is shared are the lines as they last were.
  assert.deepEqual(sharedStory(theater, 'kim', id).script.cues.filter(c => c.sceneId === 's1' && c.category === 'dialogue').map(c => c.text), ['Kalt heute.', 'Geht so.']);
  sam.publish('Erste');
  await everywhere('published');
  assert.deepEqual(theater.script('kim', id).cues.filter(c => c.category === 'dialogue').map(c => c.text), ['Kalt heute.', 'Geht so.', 'Wir sinken.']);
  sam.save(write(`${text}, neu`, rev('s1')));
  await everywhere('typed after publishing');
  // Somebody with the right for cues changes one, out of the reader.
  const { permissions = [], version } = store.account('kim');
  action({ action: 'account.permissions', uid: 'kim', permissions: [...permissions, 'cues'], known: ['events', 'script', 'author', 'cues'], version });
  const cue = await api('kim')('POST', `/productions/${id}/script/ops`, { batchId: 'cue-1', base: 0, live: true, ops: [{ op: 'block.insert', id: 'q1', sceneId: 's1', after: 'l1', kind: 'lighting', roles: [], text: 'Blau', microphone: '' }] });
  assert.deepEqual(cue, { status: 200, body: { rejected: [] } });
  await everywhere('a cue in the reader');
  sam.restore({ edition: 1 });
  await everywhere('restored');
  assert.equal(sam.read().source.scenes[0].draft, `${text}, neu`, 'the author still has it');
});

test('going back to an edition leaves free text where it is', t => {
  const { sam, scene, rev } = play(t);
  sam.publish('Erste');
  sam.save([write(free, rev('s1')), { op: 'block.update', id: 'l1', rev: 1, set: { text: 'Ganz anders' } }]);
  assert.equal(sam.editions().editions.length, 1);
  sam.restore({ edition: 1 });
  assert.deepEqual([sam.block('Kalt heute.')?.id, scene('s1').draft], ['l1', free]);
  // Like the edition except for the text nobody else sees.
  const { source, published } = sam.read();
  assert.equal(published.seq, source.seq);
});

test('a scene the edition does not have is put aside if it has free text', t => {
  const { sam, scene } = play(t);
  sam.publish('Erste');
  sam.save([
    { op: 'role.insert', id: 'ute', name: 'Ute' }, { op: 'scene.insert', id: 's3', after: 's1', number: '9', title: 'Am Steg', draft: 'ute: Wartet!' }, line('n1', null, 'Wartet doch.', { sceneId: 's3', roles: ['ute'] }),
    { op: 'scene.insert', id: 's4', after: 's3', number: '10', title: 'Ohne Text' }, line('o1', null, 'Weg damit.', { sceneId: 's4' }),
  ]);
  const { rev } = scene('s3');
  sam.restore({ edition: 1 });
  const { source, published } = sam.read();
  assert.deepEqual(source.scenes.map(x => [x.id, x.number, x.parked]), [['s1', '1', false], ['s2', '2', false], ['s3', '', true]]);
  assert.deepEqual([scene('s3').draft, scene('s3').rev, source.blocks.filter(b => b.sceneId === 's3').map(b => b.text), source.roles.map(r => r.name).sort()], ['ute: Wartet!', rev + 1, ['Wartet doch.'], ['Mia', 'Tom', 'Ute']]);
  assert.equal(published.seq, source.seq, 'and the play is the published one');
  // It can go back to its place like any other.
  assert.deepEqual(sam.save([{ op: 'scene.update', id: 's3', rev: rev + 1, set: { parked: false, number: '3' } }]).rejected, []);
});

test('a copy that was put aside has its free text, and comes back with it', t => {
  const { sam, scene, rev } = play(t);
  sam.publish('Erste');
  sam.save(write('Erster Versuch', rev('s1')));
  sam.restore({ edition: 1 });
  const [{ backup }] = sam.editions().backups;
  sam.save(write('Zweiter Versuch', rev('s1')));
  sam.save(write('Im Boot', rev('s2'), 's2'));
  sam.restore({ backup });
  // The text of the copy where it has one, the present one elsewhere.
  assert.deepEqual([scene('s1').draft, scene('s2').draft], ['Erster Versuch', 'Im Boot']);
  sam.restore({ backup: sam.editions().backups[0].backup });
  assert.equal(scene('s1').draft, 'Zweiter Versuch', 'and what was there is in the copy that was made then');
});

test('a scene that comes back has its free text, also from an app that does not know of any', t => {
  const { sam, scene, rev } = play(t);
  sam.save(write(free, rev('s1')));
  sam.save({ op: 'scene.delete', id: 's1' });
  assert.equal(scene('s1'), undefined);
  assert.deepEqual(sam.save({ op: 'scene.insert', id: 's1', after: null, number: '1', title: 'Am Ufer' }).rejected, []);
  assert.equal(scene('s1').draft, free);
  // Whoever knows of it says what is to be there.
  sam.save({ op: 'scene.delete', id: 's1' });
  sam.save({ op: 'scene.insert', id: 's1', after: null, number: '1', title: 'Am Ufer', draft: '' });
  assert.equal(scene('s1').draft, '');
});

test('whoever takes a play over gets no free text of its author, who finds it again', t => {
  const { theater, id, sam, rev, action, store } = play(t, { secret: true });
  sam.publish('Erste');
  sam.save([write(free, rev('s1')), { op: 'block.update', id: 'l1', rev: 1, set: { text: 'Geheim' } }]);
  // Sam is no author any more: then an admin may go on with the play.
  const { version } = store.account('sam');
  action({ action: 'account.permissions', uid: 'sam', permissions: ['script'], known: ['events', 'script', 'author'], version });
  if (!store.db.prepare('SELECT 1 FROM script_sources WHERE production_id=?').get(id)) takeOverScript(theater, 'admin', id);
  else reopenScript(theater, 'admin', id);
  const { source } = desk(theater, 'admin', id).read();
  assert.ok(source.scenes.every(x => !x.draft) && source.blocks.some(b => b.text === 'Kalt heute.'));
  const kept = store.db.prepare("SELECT data FROM script_backups WHERE production_id=? AND kind='sealed'").all(id);
  assert.ok(kept.some(({ data }) => data.includes(JSON.stringify(free).slice(1, -1))), 'the copy put aside has it');
});

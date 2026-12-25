import test from 'node:test';
import assert from 'node:assert/strict';
import { createPasswordResetLink } from '../src/password-reset.mjs';
import { createScript, createScriptTables, deleteScriptDraft, startScript, takeOverScript } from '../src/script-source.mjs';
import { openWorkingCopy, releaseScenes, shareStory, sharedStories, sharedStory, storyAreas, storyShares } from '../src/story-access.mjs';
import { finishRemark, remarkLimits, removeRemark, storyRemarks, writeRemark } from '../src/story-remarks.mjs';
import { toScriptDocument } from '../src/mobile-scripts.mjs';
import { apiFeatures } from '../src/theater.mjs';
import { author, desk, oddTable, serve, writers } from './script-fixture.mjs';

// Single scenes for actors and reviewers, and what reviewers remark on them (docs/story-writer.md).
// Sam is the author, Robin may edit scripts, Kim is a member like any other, `admin` is an admin.

/** Stands in every place readers must not hear of. */
const secret = 'Geheimnis';
const block = (id, sceneId, after, kind, roles, text) => ({ op: 'block.insert', id, sceneId, after, kind, roles, text });
const set = (id, fields, rev) => ({ op: 'block.update', id, rev, set: fields });
let plays = 0;
/**
 * Three scenes: Mia and Tom in the first, Mia in the second, the third and everything around them
 * is a secret. A draft, unless it is `published`.
 */
function play(t, { published = false, push = false } = {}) {
  const all = writers(t), { theater, people, store } = all;
  theater.pushEnabled = push;
  author(all, 'sam');
  const { id } = createScript(theater, 'sam', { title: 'Am See', requestId: `scenes-${++plays}` }), sam = desk(theater, 'sam', id);
  const { rejected } = sam.save([
    { op: 'role.insert', id: 'mia', name: 'Mia', actor: `${secret} Mara`, description: `${secret} Tochter` }, { op: 'role.insert', id: 'tom', name: 'Tom' }, { op: 'role.insert', id: 'geist', name: `${secret} Geist` },
    { op: 'scene.insert', id: 's1', after: null, number: '1', title: 'Am Ufer', summary: `${secret} Plan`, setting: `${secret} Ort` }, { op: 'scene.insert', id: 's2', after: 's1', number: '2', title: 'Im Boot' }, { op: 'scene.insert', id: 's3', after: 's2', number: '3', title: `${secret} Titel` },
    block('a1', 's1', null, 'direction', [], 'Mia kommt.'), block('a2', 's1', 'a1', 'dialogue', ['mia'], 'Kalt heute.'), block('a3', 's1', 'a2', 'dialogue', ['tom'], 'Geht so.'),
    block('b1', 's2', null, 'dialogue', ['mia'], 'Wir sinken.'),
    block('c1', 's3', null, 'dialogue', ['geist'], `${secret} Satz`), block('c2', 's3', 'c1', 'dialogue', ['tom'], 'Hilfe!'),
    { op: 'note.insert', id: 'n1', on: 'block', target: 'a2', text: `${secret} Notiz` }, { op: 'note.insert', id: 'n2', on: 'scene', target: 's1', text: `${secret} Notiz` },
    { op: 'card.insert', id: 'f', kind: 'figure', title: `${secret} Figur`, role: 'mia', people: [String(people.robin)] }, { op: 'card.insert', id: 'scene:s1', kind: 'scene', goal: `${secret} Ziel` },
  ]);
  assert.deepEqual(rejected, []);
  if (published) sam.publish('Erste');
  const share = (...wishes) => shareStory(theater, 'sam', id, { people: wishes.map(([who, mode, scenes = [], areas = []]) => ({ personId: people[who], mode, areas, scenes })) });
  const read = uid => sharedStory(theater, uid, id, { withScenes: true }), stories = uid => sharedStories(theater, uid, { withScenes: true }).stories;
  return {
    ...all, id, sam, share, read, stories, shares: () => storyShares(theater, 'sam', id),
    release: (...scenes) => releaseScenes(theater, 'sam', id, { scenes }),
    /** The scenes and lines somebody reads: `{ s1: ['Mia kommt.', …] }`. */
    texts: uid => { const { script } = read(uid); return Object.fromEntries((script?.scenes ?? []).map(x => [x.id, script.cues.filter(c => c.sceneId === x.id && c.category !== 'scene' && !c.isAutoMic).map(c => c.text)])); },
    remark: (uid, rest) => writeRemark(theater, uid, id, { id: 'r1', sceneId: 's1', blockId: 'a2', text: 'Zu knapp', ...rest }).remark,
    cast: casting => store.put('productions', id, { ...store.get('productions', id), casting: Object.fromEntries(Object.entries(casting).map(([role, who]) => [role, people[who]])) }),
    rows: table => store.db.prepare(`SELECT count(*) AS n FROM ${table} WHERE production_id=?`).get(id).n,
  };
}
const gone = { status: 404, code: 'not_shared' };
const first = { s1: ['Mia kommt.', 'Kalt heute.', 'Geht so.'] }, second = { s2: ['Wir sinken.'] };

test('the server says that it can share scenes', () => assert.ok(apiFeatures.includes('sceneShares')));

test('an actor reads the chosen scenes, in the form of a script', t => {
  const { share, read, stories, people, id, texts, shares } = play(t);
  const answer = share(['kim', 'cast', ['s2', 's1', 's1']]);
  assert.deepEqual(answer.shares, [{ id: people.kim, name: 'Kim', mode: 'cast', areas: [], writes: false, scenes: ['s1', 's2'] }]);
  assert.deepEqual(answer.scenes, ['s1', 's2'].map(x => ({ id: x, at: '2026-12-01T18:00:00.000Z', changed: false })));
  assert.deepEqual(answer, shares());
  assert.deepEqual(stories('kim'), [{ productionId: id, title: 'Am See', subtitle: '', by: { id: people.sam, name: 'Sam' }, owner: false, writes: false, areas: [], mode: 'cast', scenes: 2, updatedAt: '2026-12-01T18:00:00.000Z' }]);
  const { script, cards, roles, scenes, people: named, remarks, mode, myRoleIds } = read('kim');
  assert.deepEqual([mode, cards, roles, scenes, named, remarks, myRoleIds], ['cast', [], [], [], [], [], []]);
  assert.deepEqual(texts('kim'), { ...first, ...second });
  assert.deepEqual(script.scenes, [{ id: 's1', title: 'Am Ufer', number: '1', ordinal: 0, releasedAt: '2026-12-01T18:00:00.000Z' }, { id: 's2', title: 'Im Boot', number: '2', ordinal: 1, releasedAt: '2026-12-01T18:00:00.000Z' }]);
  assert.deepEqual(script.roles.map(r => [r.id, r.name, r.personId, r.actor]), [['mia', 'MIA', null, ''], ['tom', 'TOM', null, '']]);
  assert.deepEqual(script.cues.map(c => c.ordinal), script.cues.map((_, i) => i));
  assert.equal(script.productionId, id);
  assert.match(script.revision, /^shared-[0-9a-f]{16}$/);
});

test('a scene reads like in the edition it becomes, also in a script of the old service', async t => {
  const all = writers(t, { rows: oddTable() }), { theater, service, people } = all;
  theater.importScript('admin', { id: 'garten', title: 'Der Garten' }, toScriptDocument('garten', oddTable()));
  await takeOverScript(theater, 'admin', 'garten', service);
  author(all, 'sam');
  const sam = desk(theater, 'sam', 'garten');
  sam.save({ op: 'card.insert', id: 'c', kind: 'page', title: 'Meins' });
  // Scenes the table takes up again later are two in the editor, but one in the script.
  const scenes = sam.read().source.scenes.filter(x => !x.parked).map(x => x.id), look = c => [c.id, c.category, c.role, c.roles, c.text, c.microphone];
  shareStory(theater, 'sam', 'garten', { people: [{ personId: people.kim, mode: 'cast', areas: [], scenes }] });
  const published = theater.script('kim', 'garten'), { script } = sharedStory(theater, 'kim', 'garten', { withScenes: true });
  assert.deepEqual(script.cues.filter(c => !c.isAutoMic).map(look).sort(), published.cues.filter(c => !c.isAutoMic).map(look).sort());
  assert.ok(script.cues.length > 10 && new Set(script.cues.map(c => c.id)).size === script.cues.length, 'every line once');
  const order = published.scenes.map(x => x.id), shown = script.scenes.map(x => x.id);
  assert.deepEqual([[...shown].sort(), shown.filter(x => order.includes(x))], [[...scenes].sort(), order], 'in the order everybody knows');
  for (const c of script.cues) assert.ok(scenes.includes(c.sceneId), c.sceneId);
});

test('readers and everybody else hear nothing of the rest', async t => {
  const { share, sam, theater, store, id, people, remark } = play(t, { push: true }), api = await serve(t, { theater });
  share(['kim', 'review', ['s1']], ['robin', 'cast', ['s1']], ['admin', 'cast', ['s2']]);
  remark('kim', { text: 'Nur für Sam' });
  // Written, but not released.
  sam.save([set('a2', { text: `${secret} Neufassung` }, 1), { op: 'scene.update', id: 's1', rev: 1, set: { title: `${secret} Neu` } }, { op: 'role.update', id: 'mia', rev: 1, set: { name: `${secret} Name` } }]);
  const paths = ['/snapshot', '/stories', '/stories?scenes=1', '/admin/accounts', '/admin/push', '/admin/email', '/admin/feedback', ...['script', 'script/source', 'script/changes?since=0', 'script/editions', 'script/editions/1', 'script/backups/1', 'story', 'story?scenes=1', 'story/shares', 'story/remarks', 'comments'].map(x => `/productions/${id}/${x}`)];
  for (const uid of ['kim', 'robin', 'admin']) for (const path of paths) {
    const { status, body } = await api(uid)('GET', path), text = JSON.stringify(body);
    assert.ok(!text.toLowerCase().includes(secret.toLowerCase()), `${uid} ${path}`);
    // Neither the ids of other scenes, lines and roles.
    for (const hidden of ['"s3"', '"c1"', '"geist"', 'Hilfe', ...(uid === 'admin' ? ['"s1"', '"tom"'] : ['"s2"', 'sinken'])]) assert.ok(!text.includes(hidden), `${uid} ${path} ${hidden}`);
    if (uid !== 'kim') assert.ok(!text.includes('Nur für Sam'), `${uid} ${path}`);
    if (/story\/|script|comments/.test(path)) assert.ok(status >= 400, `${uid} ${path} ${status}`);
    // The play itself is only named to those who read some of it.
    if (/snapshot|admin/.test(path)) assert.ok(!text.includes(id) && !text.includes('Am See'), `${uid} ${path}`);
  }
  // A scene that is there and not theirs looks like one that is not, whatever they try.
  const said = await Promise.all(['s2', 's3', 'nie'].map(sceneId => api('kim')('POST', `/productions/${id}/story/remarks`, { id: 'x', sceneId, blockId: null, text: 'Hallo' })));
  assert.deepEqual(said.map(x => x.status), [404, 404, 404]);
  assert.equal(new Set(said.map(x => JSON.stringify(x.body))).size, 1);
  const unknown = await api('kim')('POST', '/productions/nie/story/remarks', { id: 'x', sceneId: 's1', blockId: null, text: 'Hallo' });
  assert.deepEqual(unknown.body, said[0].body);
  for (const [method, path, body] of [['PUT', 'shares', { people: [{ personId: people.kim, mode: 'cast', areas: [], scenes: ['s3'] }] }], ['POST', 'scenes/release', { scenes: ['s1'] }], ['PUT', 'remarks/r1/done', { done: true }]]) for (const uid of ['kim', 'robin', 'admin']) {
    const { status, body: answer } = await api(uid)(method, `/productions/${id}/story/${path}`, body);
    assert.deepEqual([status, JSON.stringify(answer).includes('not_your_story')], [404, true], `${uid} ${path}`);
  }
  assert.ok(!JSON.stringify([store.all('pushJobs'), store.all('emailJobs'), store.db.prepare('SELECT * FROM audit').all()]).match(new RegExp(`${secret}|Am See|Am Ufer`)));
  // What is kept for readers holds none of it either.
  assert.ok(!JSON.stringify(store.db.prepare('SELECT * FROM script_stands').all()).toLowerCase().includes(secret.toLowerCase()));
});

test('microphone cues come from the shared scenes alone', t => {
  const { share, read, sam } = play(t), mics = () => read('kim').script.cues.filter(c => c.isAutoMic).map(c => [c.sceneId, c.micCueType, c.text]);
  share(['kim', 'cast', ['s2']]);
  const alone = mics();
  assert.ok(alone.length && alone.every(([scene, , text]) => scene === 's2' && text === 'MIA'));
  sam.save([{ op: 'scene.delete', id: 's1' }, block('c0', 's3', null, 'dialogue', ['mia'], 'Noch da.')]);
  assert.deepEqual(mics(), alone, 'what happens before and after says nothing');
});

test('everybody reads the released state until the author releases a new one', t => {
  const { share, sam, texts, shares, release, read, tick, stories } = play(t), changed = () => shares().scenes.filter(x => x.changed).map(x => x.id);
  share(['kim', 'cast', ['s1', 's2']]);
  const { revision } = read('kim').script;
  tick(60000);
  sam.save(set('a2', { text: 'Warm heute.' }, 1));
  assert.deepEqual([texts('kim'), changed()], [{ ...first, ...second }, ['s1']]);
  // Whoever comes later reads the same.
  share(['admin', 'review', ['s1']]);
  assert.deepEqual([texts('admin'), changed()], [first, ['s1']]);
  assert.equal(read('kim').script.revision, revision);
  const answer = release('s1');
  assert.deepEqual(answer.scenes, [{ id: 's1', at: '2026-12-01T18:01:00.000Z', changed: false }, { id: 's2', at: '2026-12-01T18:00:00.000Z', changed: false }]);
  for (const uid of ['kim', 'admin']) assert.deepEqual(texts(uid).s1, ['Mia kommt.', 'Warm heute.', 'Geht so.']);
  assert.notEqual(read('kim').script.revision, revision);
  assert.equal(stories('kim')[0].updatedAt, '2026-12-01T18:01:00.000Z');
  // Changed and changed back is not changed.
  sam.save(set('b1', { text: 'x' }, 1)); assert.deepEqual(changed(), ['s2']);
  sam.save(set('b1', { text: 'Wir sinken.' }, 2)); assert.deepEqual(changed(), []);
  // What readers do not see is no change to them.
  sam.save([{ op: 'scene.update', id: 's1', rev: 1, set: { summary: 'Anders' } }, { op: 'role.update', id: 'mia', rev: 1, set: { description: 'Anders' } }, { op: 'note.insert', id: 'n9', on: 'scene', target: 's2', text: 'Anders' }]);
  assert.deepEqual(changed(), []);
  sam.save({ op: 'role.update', id: 'tom', rev: 1, set: { name: 'Tim' } });
  assert.deepEqual([changed(), read('kim').script.roles.map(r => r.name)], [['s1'], ['MIA', 'TOM']]);
});

test('along with sharing, the author can release the scenes as they are now', t => {
  const { share, sam, texts, shares, people, theater, id, tick, store } = play(t);
  const give = (wishes, rest) => shareStory(theater, 'sam', id, { people: wishes.map(([who, mode, scenes = []]) => ({ personId: people[who], mode, areas: [], scenes })), ...rest });
  share(['kim', 'cast', ['s1', 's2']]);
  tick(60000);
  sam.save([set('a2', { text: 'Warm heute.' }, 1), set('b1', { text: 'Wir schwimmen.' }, 1)]);
  const newer = ['Mia kommt.', 'Warm heute.', 'Geht so.'];
  const answer = give([['robin', 'review', ['s1', 's2']]], { release: ['s1'] });
  assert.deepEqual(answer.scenes, [{ id: 's1', at: '2026-12-01T18:01:00.000Z', changed: false }, { id: 's2', at: '2026-12-01T18:00:00.000Z', changed: true }]);
  for (const uid of ['kim', 'robin']) assert.deepEqual(texts(uid), { s1: newer, ...second }, `${uid}, only the scene that was named`);
  // What cannot be released is refused, and then nobody is given anything.
  sam.save([{ op: 'scene.update', id: 's2', rev: 1, set: { parked: true } }]);
  for (const [release, status, code] of [['s1', 400], [[7], 400], [['nie'], 400, 'unknown_scene'], [['s2'], 400, 'parked_scene'], [['s3'], 400, 'unshared_scene']]) assert.throws(() => give([['admin', 'cast', ['s1']]], { release }), { status, ...(code && { code }) }, JSON.stringify(release));
  assert.deepEqual(shares().shares.map(x => x.name), ['Kim', 'Robin']);
  assert.deepEqual(store.db.prepare("SELECT action, count(*) AS n FROM audit WHERE action LIKE 'story.%' GROUP BY action ORDER BY action").all().map(x => [x.action, x.n]), [['story.release', 1], ['story.share', 2]]);
});

test('what somebody else wrote meanwhile is not released unseen', t => {
  const { share, sam, texts, theater, id, people } = play(t), seq = () => sam.read().source.seq, conflict = { status: 409, code: 'version_conflict' };
  const give = (who, mode, scenes, rest) => shareStory(theater, 'sam', id, { people: [{ personId: people[who], mode, areas: [], scenes }], ...rest });
  share(['kim', 'cast', ['s1']], ['robin', 'write', [], ['notebook']]);
  sam.save(set('a2', { text: 'Warm heute.' }, 1));
  const seen = seq();
  desk(theater, 'robin', id).save(set('a2', { text: 'Warm heu' }, 2));
  assert.throws(() => releaseScenes(theater, 'sam', id, { scenes: ['s1'], seq: seen }), conflict);
  assert.throws(() => give('admin', 'cast', ['s1'], { release: ['s1'], seq: seen }), conflict);
  assert.throws(() => give('admin', 'cast', ['s2'], { seq: seen }), conflict, 'a scene nobody had is kept as it is now, too');
  assert.deepEqual(texts('kim'), first);
  assert.throws(() => texts('admin'), gone);
  // Where nothing is kept anew there is nothing to have seen.
  give('admin', 'cast', ['s1'], { seq: seen }); give('admin', 'cast', [], { seq: seen });
  releaseScenes(theater, 'sam', id, { scenes: ['s1'], seq: seq() });
  assert.deepEqual(texts('kim').s1[1], 'Warm heu');
  // An app that does not say what it has seen.
  releaseScenes(theater, 'sam', id, { scenes: ['s1'] });
});

test('scenes that are new, moved, put aside or deleted', t => {
  const { share, sam, texts, shares, read, release, stories, rows } = play(t);
  share(['kim', 'cast', ['s1', 's2']], ['robin', 'cast', ['s2']]);
  // "All scenes" are those of now.
  sam.save([{ op: 'scene.insert', id: 's0', after: null, title: 'Vorspiel' }, { op: 'scene.renumber' }]);
  assert.deepEqual([texts('kim'), read('kim').script.scenes.map(x => x.number)], [{ ...first, ...second }, ['2', '3']], 'the number is that of the play now');
  assert.deepEqual(shares().scenes.map(x => x.changed), [false, false], 'a number is no new text');
  sam.save({ op: 'scene.move', id: 's2', after: null });
  assert.deepEqual(read('kim').script.scenes.map(x => x.id), ['s2', 's1']);
  // Aside nobody reads it, and it cannot be given to anybody.
  const rev = () => sam.read().source.scenes.find(x => x.id === 's2').rev;
  sam.save({ op: 'scene.update', id: 's2', rev: rev(), set: { parked: true } });
  assert.deepEqual([texts('kim'), stories('kim')[0].scenes, stories('robin')], [first, 1, []]);
  assert.throws(() => read('robin'), gone);
  assert.throws(() => share(['admin', 'cast', ['s2']]), { status: 400 });
  assert.throws(() => release('s2'), { status: 400 });
  share(['kim', 'review', ['s1', 's2']]);
  assert.deepEqual(shares().shares.map(x => x.scenes.length), [2, 1], 'who had it keeps it');
  sam.save({ op: 'scene.update', id: 's2', rev: rev(), set: { parked: false } });
  assert.deepEqual([texts('robin'), texts('kim')], [second, { ...first, ...second }]);
  // Deleted it is gone, and does not come back with the scene.
  sam.save({ op: 'scene.delete', id: 's2' });
  assert.deepEqual([shares().shares.map(x => [x.name, x.scenes]), shares().scenes.map(x => x.id), rows('script_stands')], [[['Kim', ['s1']]], ['s1'], 1]);
  sam.save([{ op: 'scene.insert', id: 's2', after: 's1', number: '9', title: 'Im Boot' }, block('b1', 's2', null, 'dialogue', ['mia'], 'Wir sinken.')]);
  assert.deepEqual(texts('kim'), first);
  assert.throws(() => read('robin'), gone);
});

test('an edition brought back takes the scenes along that are not in it', t => {
  const { sam, share, shares, texts, rows } = play(t, { published: true });
  sam.save([{ op: 'scene.insert', id: 's4', after: 's3', number: '4', title: 'Zugabe' }, block('d1', 's4', null, 'direction', [], 'Vorhang.'), set('a2', { text: 'Warm heute.' }, 1)]);
  share(['kim', 'cast', ['s1', 's4']], ['robin', 'cast', ['s4']]);
  sam.restore({ edition: 1 });
  assert.deepEqual([shares().shares.map(x => [x.name, x.scenes]), rows('script_stands')], [[['Kim', ['s1']]], 1]);
  assert.deepEqual([texts('kim').s1[1], shares().scenes], ['Warm heute.', [{ id: 's1', at: '2026-12-01T18:00:00.000Z', changed: true }]], 'what was released stays until the next time');
});

test('a merged role reads as before and is still whose it is', t => {
  const { sam, share, read, cast, shares, release } = play(t), names = () => read('kim').script.roles.map(r => [r.id, r.name]);
  cast({ tom: 'kim' });
  share(['kim', 'cast', ['s1']]);
  assert.deepEqual([read('kim').myRoleIds, shares().people.find(x => x.name === 'Kim').plays], [['tom'], ['tom']]);
  sam.save([{ op: 'role.insert', id: 'neu', name: 'Tim' }, { op: 'role.merge', from: 'tom', into: 'neu' }]);
  assert.deepEqual([names(), read('kim').myRoleIds, shares().people.find(x => x.name === 'Kim').plays, shares().scenes[0].changed], [[['mia', 'MIA'], ['tom', 'TOM']], ['tom'], ['neu'], true]);
  release('s1');
  assert.deepEqual([names(), read('kim').myRoleIds], [[['mia', 'MIA'], ['neu', 'TIM']], ['neu']]);
});

test('whose role it is comes from the casting alone, and a secret draft names no others', t => {
  const { share, read, cast, id, theater, shares, sam, action, people } = play(t), who = uid => read(uid).script.roles.map(r => [r.id, r.personId, r.actor]);
  // Sam wishes for Robin as Mia; that is nobody's business.
  share(['robin', 'cast', ['s1', 's2']], ['kim', 'cast', ['s1']]);
  assert.deepEqual([read('robin').myRoleIds, shares().people.map(x => x.plays)], [[], [[], [], []]]);
  cast({ mia: 'kim', tom: 'robin', geist: 'kim' });
  assert.deepEqual([read('kim').myRoleIds, who('kim')], [['mia'], [['mia', people.kim, 'Kim'], ['tom', null, '']]]);
  assert.deepEqual(who('robin'), [['mia', null, ''], ['tom', people.robin, 'Robin']]);
  assert.deepEqual(shares().people.map(x => [x.name, x.editor, x.plays]), [['Alex', true, []], ['Kim', false, ['mia', 'geist']], ['Robin', true, ['tom']]]);
  // Published, everybody sees who plays what anyway.
  sam.publish('Erste'); releaseScenes(theater, 'sam', id, { scenes: ['s1'] });
  assert.deepEqual(who('kim').map(x => x[2]), ['Kim', 'Robin']);
  action({ action: 'production.cast', id, changes: [{ kind: 'role', roleId: 'mia', personId: null, previous: people.kim }] });
  assert.deepEqual(read('kim').myRoleIds, []);
});

test('published, the play is read as an edition, and only a new release opens scenes again', t => {
  const { sam, share, shares, read, stories, release, texts, rows } = play(t);
  share(['kim', 'cast', ['s1', 's2']], ['robin', 'review', ['s1'], ['concept']]);
  sam.publish('Erste');
  assert.deepEqual([rows('script_stands'), shares().scenes, shares().shares.map(x => [x.name, x.scenes])], [0, [], [['Kim', ['s1', 's2']], ['Robin', ['s1']]]]);
  assert.deepEqual([stories('kim'), stories('robin').map(x => [x.mode, x.scenes, x.updatedAt])], [[], [['review', 0, null]]]);
  assert.throws(() => read('kim'), gone);
  assert.deepEqual([read('robin').script, read('robin').remarks, read('robin').myRoleIds], [null, [], []]);
  sam.save(set('a2', { text: 'Warm heute.' }, 1));
  // Neither saving the same choice nor adding somebody shows the others newer words.
  share(['kim', 'cast', ['s1', 's2']]); share(['admin', 'cast', ['s1']]);
  assert.deepEqual([rows('script_stands'), stories('kim'), stories('admin')], [0, [], []]);
  release('s1');
  for (const uid of ['kim', 'admin', 'robin']) assert.deepEqual(texts(uid), { s1: ['Mia kommt.', 'Warm heute.', 'Geht so.'] });
  // A scene nobody had opens by itself.
  share(['admin', 'cast', ['s1', 's3']]);
  assert.deepEqual(Object.keys(texts('admin')), ['s1', 's3']);
});

test('a message comes with the first scenes and says nothing of the play', t => {
  const { share, store, release, sam, remark, theater, id, people } = play(t, { push: true }), sent = () => store.all('pushJobs').filter(j => /freigegeben$/.test(j.title)).map(j => [j.title, j.body, j.recipientPersonIds, j.data]).sort((a, b) => a[2][0] - b[2][0]);
  const scenes = who => ['Szenen freigegeben', 'Sam hat dir Szenen aus einem Stück freigegeben.', [people[who]], {}];
  share(['kim', 'cast', ['s1']], ['robin', 'review', ['s1'], ['concept']]);
  assert.deepEqual(sent(), [scenes('robin'), scenes('kim')], 'one each, also with areas');
  share(['kim', 'review', ['s1', 's2']]); share(['kim', 'review', ['s1'], ['concept']]);
  sam.save(set('a2', { text: 'Warm heute.' }, 1)); release('s1'); remark('kim');
  finishRemark(theater, 'sam', id, 'r1', { done: true });
  assert.equal(sent().length, 2, 'nothing for more scenes, new words or remarks');
  share(['admin', 'review', [], ['concept']]);
  const admins = () => sent().filter(x => x[2][0] === people.admin).map(x => x.slice(0, 2)).sort();
  assert.deepEqual(admins(), [['Story freigegeben', 'Sam hat dir etwas aus einem Stück freigegeben.']]);
  share(['admin', 'review', ['s2'], ['concept']]);
  assert.deepEqual(admins(), [['Story freigegeben', 'Sam hat dir etwas aus einem Stück freigegeben.'], scenes('admin').slice(0, 2)]);
});

test('there is no message as long as there is nothing to read', t => {
  const { share, sam, store, theater, id, people, stories } = play(t, { push: true }), sent = () => store.all('pushJobs').filter(j => /freigegeben$/.test(j.title)).map(j => `${j.title} ${j.recipientPersonIds[0]}`).sort();
  share(['robin', 'cast', ['s1']]);
  sam.publish('Erste');
  const before = [`Szenen freigegeben ${people.robin}`], areas = `Story freigegeben ${people.admin}`;
  share(['kim', 'cast', ['s1']]);
  assert.deepEqual([sent(), stories('kim')], [before, []]);
  share(['admin', 'review', ['s1'], ['concept']]);
  assert.deepEqual(sent(), [...before, areas].sort(), 'only of the areas');
  share(['kim', 'cast']);
  shareStory(theater, 'sam', id, { people: [{ personId: people.kim, mode: 'cast', areas: [], scenes: ['s1'] }], release: ['s1'] });
  assert.deepEqual(sent(), [...before, areas, `Szenen freigegeben ${people.kim}`].sort());
});

test('taken back, a scene is closed at once', t => {
  const { share, read, stories, rows, texts, sam } = play(t);
  share(['kim', 'cast', ['s1', 's2']], ['robin', 'cast', ['s1']]);
  share(['kim', 'cast', ['s1']]);
  assert.deepEqual([texts('kim'), rows('script_stands')], [first, 1]);
  assert.deepEqual(share(['kim', 'cast']).shares.map(x => x.name), ['Robin']);
  assert.throws(() => read('kim'), gone);
  assert.deepEqual(stories('kim'), []);
  share(['robin', 'review']);
  assert.deepEqual([rows('script_stands'), rows('script_readers')], [0, 0]);
  // Shared with nobody in between, it begins anew.
  sam.save(set('a2', { text: 'Warm heute.' }, 1));
  share(['robin', 'cast', ['s1']]);
  assert.equal(texts('robin').s1[1], 'Warm heute.');
});

test('what does not go is refused, and then nothing of it counts', t => {
  const { share, shares, theater, id, people, release, store, action } = play(t), before = shares(), put = body => shareStory(theater, 'sam', id, body);
  const good = { personId: people.robin, mode: 'cast', areas: [], scenes: ['s1'] };
  for (const [bad, error] of [
    [{ scenes: ['nie'] }, { status: 400, code: 'unknown_scene' }], [{ scenes: [7] }, { status: 400 }], [{ scenes: undefined }, { status: 400 }], [{ scenes: 's1' }, { status: 400 }], [{ areas: undefined }, { status: 400 }],
    [{ mode: 'cast', areas: ['concept'] }, { status: 400 }], [{ mode: 'write', areas: ['concept'], scenes: [] }, { status: 409, code: 'not_an_editor' }], [{ mode: 'write', areas: ['concept'], scenes: ['s1'] }, { status: 400 }],
    [{ mode: 'admin' }, { status: 400 }], [{ mode: undefined }, { status: 400 }], [{ mode: 'review', areas: ['wishes'] }, { status: 400 }], [{ mode: 'review', areas: ['alles'] }, { status: 400 }],
    [{ personId: 999 }, { status: 400 }], [{ personId: people.sam }, { status: 400 }], [{ personId: people.robin }, { status: 400 }],
  ]) assert.throws(() => put({ people: [good, { ...good, personId: people.kim, ...bad }] }), error, JSON.stringify(bad));
  for (const wrong of [[], 'kim', [null]]) assert.throws(() => put({ people: wrong }), { status: 400 });
  assert.throws(() => put({ people: Array.from({ length: 201 }, (_, i) => ({ ...good, personId: i })) }), { status: 413 });
  assert.deepEqual(shares(), before);
  for (const scenes of [[], undefined, ['s1'], ['nie']]) assert.throws(() => releaseScenes(theater, 'sam', id, { scenes }), { status: 400 }, 'nobody has it');
  share(['kim', 'cast', ['s1']]);
  assert.throws(() => release('s1', 's2'), { status: 400, code: 'unshared_scene' });
  // Whoever has no access any more is not in the list and reads nothing.
  action({ action: 'account.status', uid: 'kim', status: 'suspended', version: store.account('kim').version });
  assert.deepEqual(shares().shares, []);
  assert.throws(() => sharedStory(theater, 'kim', id, { withScenes: true }), { status: 403 });
});

test('actor, reviewer and co-author, one after the other', t => {
  const { share, theater, id, people, sam, read, shares, texts } = play(t), robin = desk(theater, 'robin', id), of = () => { const { id: _, name, ...rest } = shares().shares[0]; return rest; };
  share(['robin', 'cast', ['s1']]);
  assert.throws(() => robin.read(), { status: 404 }, 'the right to edit scripts opens nothing');
  share(['robin', 'review', ['s1'], ['concept', 'figures']]);
  assert.deepEqual([of(), read('robin').cards.map(c => [c.id, 'people' in c]), texts('robin')], [{ mode: 'review', areas: ['concept', 'figures'], writes: false, scenes: ['s1'] }, [['f', false]], first]);
  assert.throws(() => robin.read(), { status: 404 });
  const { seq } = sam.read().source;
  share(['robin', 'write', [], ['concept']]);
  assert.deepEqual([of(), robin.read().source.blocks.length, robin.changes(seq).reset], [{ mode: 'write', areas: ['concept'], writes: true, scenes: [] }, 6, true]);
  assert.deepEqual([read('robin').mode, read('robin').script], ['write', null], 'the editor has the text');
  share(['robin', 'cast', ['s2']]);
  assert.deepEqual([of(), texts('robin')], [{ mode: 'cast', areas: [], writes: false, scenes: ['s2'] }, second]);
  assert.throws(() => robin.read(), { status: 404 });
  share(['robin', 'write', [], []]);
  assert.deepEqual(shares().shares, []);
  assert.throws(() => share(['kim', 'write', [], ['concept']]), { status: 409 });
  assert.equal(people.robin, shares().people.find(x => x.editor && x.name === 'Robin').id);
});

test('apps from before the scenes get and send what they always did', async t => {
  const { share, theater, id, people, shares, stories, texts } = play(t), api = await serve(t, { theater }), old = body => api('sam')('PUT', `/productions/${id}/story/shares`, body);
  share(['kim', 'cast', ['s1']], ['robin', 'review', ['s1'], ['figures']]);
  // A play with nothing but scenes is not there for them.
  assert.deepEqual((await api('kim')('GET', '/stories')).body, { stories: [] });
  assert.equal((await api('kim')('GET', `/productions/${id}/story`)).status, 404);
  const head = { productionId: id, title: 'Am See', subtitle: '', by: { id: people.sam, name: 'Sam' }, owner: false, writes: false, areas: ['figures'] };
  assert.deepEqual((await api('robin')('GET', '/stories')).body, { stories: [head] });
  const story = { ...head, cards: [{ id: 'f', kind: 'figure', title: `${secret} Figur`, role: 'mia', rev: 1 }], roles: [{ id: 'mia', name: 'Mia' }], scenes: [], people: [] };
  assert.deepEqual((await api('robin')('GET', `/productions/${id}/story`)).body, story);
  const now = (await api('robin')('GET', `/productions/${id}/story?scenes=1`)).body;
  assert.deepEqual(Object.keys(now).filter(key => !(key in story)).sort(), ['mode', 'myRoleIds', 'remarks', 'script', 'updatedAt']);
  // They set areas and leave the scenes alone. Who gets to see some of the story is a reviewer.
  assert.equal((await old({ personId: people.kim, areas: ['concept'], writes: false })).status, 200);
  assert.deepEqual(shares().shares.map(x => [x.name, x.mode, x.areas, x.scenes]), [['Kim', 'review', ['concept'], ['s1']], ['Robin', 'review', ['figures'], ['s1']]]);
  await old({ personId: people.kim, areas: [], writes: false });
  assert.deepEqual([shares().shares[0].mode, stories('kim').length, texts('kim')], ['cast', 1, first]);
  assert.equal((await old({ personId: people.kim, areas: ['concept'] })).status, 400);
  await old({ personId: people.robin, areas: ['concept'], writes: true });
  assert.deepEqual(shares().shares.find(x => x.name === 'Robin'), { id: people.robin, name: 'Robin', mode: 'write', areas: ['concept'], writes: true, scenes: [] });
});

test('a reviewer remarks on lines and scenes, and has only their own', t => {
  const { share, remark, read, theater, id, people, sam, release, tick } = play(t), own = uid => read(uid).remarks.map(x => x.id), all = uid => storyRemarks(theater, uid, id).remarks;
  share(['kim', 'review', ['s1']], ['admin', 'review', ['s1', 's2']], ['robin', 'write', [], ['concept']]);
  const made = remark('kim', { text: '  Zu knapp \n', quote: 'Erfunden', done: true, at: 'x' });
  assert.deepEqual(made, { id: 'r1', sceneId: 's1', blockId: 'a2', quote: 'Kalt heute.', text: 'Zu knapp', at: '2026-12-01T18:00:00.000Z', done: false }, 'quote, time and state are the server\'s');
  assert.deepEqual(read('kim').remarks, [made]);
  tick(1000);
  assert.deepEqual(remark('admin', { id: 'r2', blockId: null, text: 'Schön' }), { id: 'r2', sceneId: 's1', blockId: null, quote: '', text: 'Schön', at: '2026-12-01T18:00:01.000Z', done: false });
  assert.deepEqual(remark('admin', { id: 'r3', blockId: 'scene-s1', text: 'Titel?' }).blockId, null, 'the heading is the scene');
  assert.deepEqual([own('kim'), own('admin')], [['r1'], ['r2', 'r3']]);
  // The author and who writes along have all of them, with names.
  for (const uid of ['sam', 'robin']) assert.deepEqual(all(uid).map(x => [x.id, x.by]), [['r1', { id: people.kim, name: 'Kim' }], ['r2', { id: people.admin, name: 'Alex' }], ['r3', { id: people.admin, name: 'Alex' }]]);
  for (const uid of ['kim', 'admin']) { assert.throws(() => all(uid), { status: 404, code: 'not_your_story' }); assert.throws(() => finishRemark(theater, uid, id, 'r1', { done: true }), { status: 404, code: 'not_your_story' }); }
  // Ticked off by the author, open again with new words.
  assert.deepEqual(finishRemark(theater, 'robin', id, 'r1', { done: true }).remark, { ...made, done: true, by: { id: people.kim, name: 'Kim' } });
  assert.equal(read('kim').remarks[0].done, true);
  assert.equal(remark('kim', { text: 'Zu knapp' }).done, true, 'the same words change nothing');
  assert.deepEqual(remark('kim', { text: 'Viel zu knapp', sceneId: 's2', blockId: null }), { ...made, text: 'Viel zu knapp', at: '2026-12-01T18:00:01.000Z' }, 'it stays where it was');
  // Nobody touches those of others.
  assert.throws(() => remark('admin', { text: 'Meins' }), { status: 400 });
  removeRemark(theater, 'admin', id, 'r1');
  assert.deepEqual(own('kim'), ['r1']);
  // Quoted is what was read, not what is written by now.
  sam.save(set('a3', { text: 'Anders.' }, 1));
  assert.equal(remark('kim', { id: 'r4', blockId: 'a3' }).quote, 'Geht so.');
  sam.save({ op: 'block.delete', ids: ['a3'] }); release('s1');
  assert.throws(() => remark('kim', { id: 'r5', blockId: 'a3' }), { status: 409, code: 'line_gone' });
  assert.deepEqual(own('kim'), ['r1', 'r4'], 'one on a line that is gone stays');
  removeRemark(theater, 'kim', id, 'r4'); removeRemark(theater, 'kim', id, 'r4');
  assert.deepEqual(own('kim'), ['r1']);
  assert.throws(() => finishRemark(theater, 'sam', id, 'r4', { done: true }), { status: 404 });
  assert.throws(() => finishRemark(theater, 'sam', id, 'r1', { done: 'ja' }), { status: 400 });
});

test('of a very long line a remark quotes the beginning', t => {
  const { share, sam, remark } = play(t), long = `${'Wort '.repeat(59)}Ende🎭${' und weiter'.repeat(500)}`;
  sam.save([set('a2', { text: long }, 1), set('a3', { text: 'x'.repeat(remarkLimits.quote) }, 1)]);
  share(['kim', 'review', ['s1']]);
  assert.equal(remark('kim').quote, `${long.slice(0, 299)}…`.replace(/[\ud800-\udbff]…$/, '…'));
  assert.ok(remark('kim').quote.isWellFormed());
  assert.equal(remark('kim', { id: 'r2', blockId: 'a3' }).quote, 'x'.repeat(remarkLimits.quote));
});

test('only a reviewer of the scene remarks on it, within limits', t => {
  const { share, remark, theater, id, store, rows, texts } = play(t);
  share(['kim', 'review', ['s1']], ['admin', 'cast', ['s1']], ['robin', 'write', [], ['concept']]);
  for (const uid of ['admin', 'robin', 'sam']) assert.throws(() => remark(uid), gone, uid);
  assert.throws(() => remark('kim', { sceneId: 's2', blockId: 'b1' }), gone);
  for (const bad of [{ text: '' }, { text: '  ' }, { text: 7 }, { id: '' }, { id: 7 }, { id: 'a b' }]) assert.throws(() => remark('kim', bad), { status: 400 }, JSON.stringify(bad));
  assert.throws(() => remark('kim', { text: 'x'.repeat(remarkLimits.text + 1) }), { status: 413 });
  assert.throws(() => remark('kim', { blockId: 'b1' }), { status: 409 }, 'a line of another scene');
  assert.equal(rows('script_remarks'), 0);
  assert.equal(remark('kim', { text: 'x'.repeat(remarkLimits.text) }).text.length, 2000);
  const add = store.db.prepare('INSERT INTO script_remarks SELECT production_id, ?, uid, person_id, scene_id, block_id, quote, text, at, done FROM script_remarks WHERE id=?');
  for (let i = 1; i < remarkLimits.perPerson; i++) add.run(`v${i}`, 'r1');
  assert.throws(() => remark('kim', { id: 'mehr' }), { status: 413 });
  assert.equal(remark('kim', { text: 'Geht noch' }).text, 'Geht noch');
  // Without the scene nothing goes any more, and the author keeps what was said.
  share(['kim', 'review', ['s2']]);
  assert.throws(() => remark('kim', { text: 'Doch' }), gone);
  assert.throws(() => removeRemark(theater, 'kim', id, 'r1'), gone);
  assert.deepEqual([sharedStory(theater, 'kim', id, { withScenes: true }).remarks, storyRemarks(theater, 'sam', id).remarks.length, texts('kim')], [[], 500, second]);
  share(['kim', 'cast', ['s1']]);
  assert.deepEqual(sharedStory(theater, 'kim', id, { withScenes: true }).remarks, [], 'an actor has none');
  share(['kim', 'cast']);
  assert.equal(storyRemarks(theater, 'sam', id).remarks.length, 500);
});

test('open editors notice remarks, others do not hear of them', async t => {
  const { share, remark, theater, id, sam } = play(t, { published: true }), robin = desk(theater, 'robin', id), admin = desk(theater, 'admin', id), api = await serve(t, { theater });
  share(['kim', 'review', ['s1']], ['robin', 'write', [], ['concept']]);
  // Whoever only edits scripts gets at an open working copy, not at the remarks.
  openWorkingCopy(theater, 'sam', id, { open: true });
  const { seq } = sam.read().source, count = () => sam.read().remarks;
  assert.deepEqual([sam.read().remarks, robin.read().remarks, 'remarks' in admin.read(), 'remarks' in admin.changes(0)], [0, 0, false, false]);
  const steps = [() => remark('kim'), () => remark('kim', { text: 'Anders' }), () => finishRemark(theater, 'sam', id, 'r1', { done: true }), () => finishRemark(theater, 'sam', id, 'r1', { done: false }), () => removeRemark(theater, 'kim', id, 'r1')];
  for (const step of steps) { const before = count(); step(); assert.ok(count() > before); assert.deepEqual([sam.changes(seq).remarks, robin.changes(seq).remarks], [count(), count()]); }
  const same = count();
  assert.deepEqual([sam.changes(seq).batches, sam.read().source.seq], [[], seq], 'the script itself is as it was');
  removeRemark(theater, 'kim', id, 'r1');
  assert.equal(count(), same);
  // The same over the wire.
  const path = `/productions/${id}/story/remarks`;
  assert.deepEqual((await api('kim')('POST', path, { id: 'a:b', sceneId: 's1', blockId: null, text: 'Ja' })).body.remark.id, 'a:b');
  assert.equal((await api('robin')('PUT', `${path}/a%3Ab/done`, { done: true })).body.remark.done, true);
  assert.equal((await api('sam')('GET', path)).body.remarks.length, 1);
  assert.equal((await api('admin')('GET', path)).status, 404);
  assert.deepEqual([(await api('kim')('DELETE', `${path}/a%3Ab`)).status, (await api('sam')('GET', path)).body.remarks], [200, []]);
  for (const [method, wrong] of [['GET', `${path}/a`], ['PUT', `${path}/a`], ['POST', `${path}/a/done`], ['DELETE', `/productions/${id}/story/shares`], ['GET', `/productions/${id}/story/nichts`]]) assert.equal((await api('sam')(method, wrong)).status, 404, `${method} ${wrong}`);
});

test('deleted logins, people and plays leave nothing behind that opens anything', async t => {
  const { share, remark, theater, id, store, people, action, shares, sam, rows } = play(t);
  share(['kim', 'review', ['s1', 's2']], ['robin', 'review', ['s1']]);
  remark('kim'); remark('robin', { id: 'r2' });
  await theater.deleteAccount('admin', 'kim', store.account('kim').version);
  assert.deepEqual([shares().shares.map(x => x.name), shares().scenes.map(x => x.id)], [['Robin'], ['s1']]);
  const by = () => storyRemarks(theater, 'sam', id).remarks.map(x => x.by);
  assert.deepEqual(by(), [{ id: people.kim, name: 'Kim' }, { id: people.robin, name: 'Robin' }]);
  // Another login of the same person begins with nothing, and so does the same login again.
  for (const uid of ['kim2', 'kim']) {
    theater.session({ uid, name: 'Kim', email: `${uid}@example.com`, email_verified: true });
    action({ action: 'account.approve', uid, personId: people.kim, version: 1, role: 'member' });
    assert.throws(() => sharedStory(theater, uid, id, { withScenes: true }), gone);
    share(['kim', 'review', ['s1']]);
    assert.deepEqual(sharedStory(theater, uid, id, { withScenes: true }).remarks, []);
    await theater.deleteAccount('admin', uid, store.account(uid).version);
  }
  const { remarks } = sam.read();
  action({ action: 'member.delete', id: people.kim });
  assert.deepEqual([by()[0], sam.read().remarks > remarks], [{ id: null, name: 'Ehemaliges Mitglied' }, true]);
  assert.ok(!JSON.stringify(store.db.prepare('SELECT * FROM script_remarks').all()).includes('kim'));
  deleteScriptDraft(theater, 'sam', id, { seq: sam.read().source.seq });
  for (const table of ['script_readers', 'script_stands', 'script_remarks', 'script_remark_counts']) assert.equal(rows(table), 0, table);
  assert.deepEqual(sharedStories(theater, 'robin', { withScenes: true }).stories, []);
});

test('nobody gets at the scenes through somebody else\'s login', async t => {
  const { share, theater, store, sam } = play(t), auth = { getUser: async () => ({}), generatePasswordResetLink: async () => assert.fail('no link') };
  const link = () => createPasswordResetLink(theater, 'admin', 'kim', store.account('kim').version, auth);
  share(['kim', 'cast', ['s1']]);
  await assert.rejects(link(), { status: 409, code: 'story_protected' });
  // Published there is nothing left to protect.
  sam.publish('Erste');
  await assert.rejects(link(), error => error.code !== 'story_protected');
});

test('scenes of a script for a production that was there before', t => {
  const all = writers(t), { theater, action, people } = all;
  author(all, 'sam');
  const { id } = action({ action: 'production.save', title: 'Winterstück' });
  startScript(theater, 'sam', id);
  desk(theater, 'sam', id).save([{ op: 'role.insert', id: 'mia', name: 'Mia' }, { op: 'scene.insert', id: 's1', after: null, number: '1', title: 'Am Ufer' }, block('a1', 's1', null, 'dialogue', ['mia'], 'Kalt heute.')]);
  const before = JSON.stringify([theater.snapshot('kim').productions, theater.snapshot('admin').productions]);
  shareStory(theater, 'sam', id, { people: [{ personId: people.kim, mode: 'cast', areas: [], scenes: ['s1'] }] });
  assert.equal(sharedStory(theater, 'kim', id, { withScenes: true }).script.scenes.length, 1);
  assert.equal(JSON.stringify([theater.snapshot('kim').productions, theater.snapshot('admin').productions]), before, 'the production looks as if there was no script');
  assert.throws(() => theater.script('kim', id), { status: 404 });
});

test('a start of the server changes nothing, unless an older one was at it in between', t => {
  const { share, store, shares, sam, rows, id, remark, texts, people, stories, theater } = play(t), tables = ['script_shares', 'script_readers', 'script_stands', 'script_remarks', 'script_remark_counts', 'script_sources', 'script_scenes', 'script_stories'];
  const now = () => JSON.stringify(tables.map(x => store.db.prepare(`SELECT * FROM ${x}`).all()));
  share(['kim', 'review', ['s1', 's2']], ['robin', 'review', ['s1'], ['concept']]); remark('kim');
  const before = now();
  createScriptTables(store); createScriptTables(store);
  assert.equal(now(), before);
  // 0.21.1 lets somebody write along, deletes a scene and publishes, and knows nothing of all this.
  store.db.prepare("UPDATE script_shares SET writes=1 WHERE uid='robin'").run();
  store.db.prepare("DELETE FROM script_scenes WHERE scene_id='s2'").run();
  const head = JSON.parse(store.db.prepare('SELECT head FROM script_sources').get().head);
  store.db.prepare('UPDATE script_sources SET head=?').run(JSON.stringify({ ...head, scenes: head.scenes.filter(x => x.id !== 's2') }));
  createScriptTables(store);
  assert.deepEqual([shares().shares.map(x => [x.name, x.mode, x.scenes]), rows('script_stands'), texts('kim')], [[['Kim', 'review', ['s1']], ['Robin', 'write', []]], 1, first]);
  store.db.prepare("INSERT INTO script_editions VALUES(?,1,?,NULL,'2026-12-02T10:00:00.000Z','',2,5,'{}','{}')").run(id, sam.read().source.seq);
  createScriptTables(store);
  assert.deepEqual([rows('script_stands'), stories('kim'), shares().shares[0].scenes], [0, [], ['s1']]);
  // It deleted a login and a person.
  store.db.prepare("DELETE FROM accounts WHERE uid='kim'").run(); store.delete('members', people.kim);
  createScriptTables(store);
  assert.deepEqual([rows('script_readers'), storyRemarks(theater, 'sam', id).remarks.map(x => x.by.name)], [0, ['Ehemaliges Mitglied']]);
  // And the play itself, which somebody else began again under the same id.
  store.db.prepare("UPDATE script_stories SET created_at='2026-12-03T10:00:00.000Z'").run();
  createScriptTables(store);
  assert.equal(rows('script_remarks'), 0);
});

test('a cleaned-up area list is complete for a reviewer', t => {
  const { share, read } = play(t);
  share(['kim', 'review', ['s1', 's2', 's3'], [...storyAreas]]);
  assert.deepEqual([read('kim').areas, read('kim').cards.length, read('kim').script.scenes.length, 'notes' in read('kim')], [[...storyAreas], 2, 3, false]);
});

import test from 'node:test';
import assert from 'node:assert/strict';
import { createPasswordResetLink } from '../src/password-reset.mjs';
import { createScript, createScriptTables, deleteScriptDraft, startScript, takeOverScript } from '../src/script-source.mjs';
import { openCopy, shareStory, sharedStories, sharedStory, storyShares } from '../src/story-access.mjs';
import { finishRemark, remarkLimits, removeRemark, storyRemarks, writeRemark } from '../src/story-remarks.mjs';
import { toScriptDocument } from '../src/mobile-scripts.mjs';
import { apiFeatures } from '../src/theater.mjs';
import { author, desk, oddTable, serve, writers } from './script-fixture.mjs';

// Scenes for reviewers and the ensemble, and what reviewers remark on them (docs/story-writer.md). Sam is
// the author, Robin may edit scripts, Kim is a member like any other, `admin` is an admin.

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
    { op: 'scene.insert', id: 's1', after: null, number: '1', title: 'Am Ufer', summary: `${secret} Plan`, setting: `${secret} Ort`, draft: `mia: ${secret} frei geschrieben` }, { op: 'scene.insert', id: 's2', after: 's1', number: '2', title: 'Im Boot' }, { op: 'scene.insert', id: 's3', after: 's2', number: '3', title: `${secret} Titel` },
    block('a1', 's1', null, 'direction', [], 'Mia kommt.'), block('a2', 's1', 'a1', 'dialogue', ['mia'], 'Kalt heute.'), block('a3', 's1', 'a2', 'dialogue', ['tom'], 'Geht so.'),
    block('b1', 's2', null, 'dialogue', ['mia'], 'Wir sinken.'),
    block('c1', 's3', null, 'dialogue', ['geist'], `${secret} Satz`), block('c2', 's3', 'c1', 'dialogue', ['tom'], 'Hilfe!'),
    { op: 'note.insert', id: 'n1', on: 'block', target: 'a2', text: `${secret} Notiz` }, { op: 'note.insert', id: 'n2', on: 'scene', target: 's1', text: `${secret} Notiz` },
    { op: 'card.insert', id: 'f', kind: 'figure', title: `${secret} Figur`, role: 'mia', people: [String(people.robin)] }, { op: 'card.insert', id: 'scene:s1', kind: 'scene', goal: `${secret} Ziel` },
  ]);
  assert.deepEqual(rejected, []);
  if (published) sam.publish('Erste');
  /** `share({ s1: 'review', s2: null }, ['kim', '-robin'], { release: ['s1'] })`: who reads which scenes, and who reviews. */
  const share = (scenes = {}, reviewers = [], rest) => shareStory(theater, 'sam', id, { scenes: Object.entries(scenes).map(([scene, readers]) => ({ id: scene, readers })), reviewers: reviewers.map(who => ({ id: people[who.replace('-', '')], reviews: !who.startsWith('-') })), ...rest });
  const read = uid => sharedStory(theater, uid, id), stories = uid => sharedStories(theater, uid).stories;
  return {
    ...all, id, sam, share, read, stories, shares: () => storyShares(theater, 'sam', id),
    release: (...scenes) => share({}, [], { release: scenes }),
    /** The scenes and lines somebody reads: `{ s1: ['Mia kommt.', …] }`. */
    texts: uid => { const { script } = read(uid); return Object.fromEntries(script.scenes.map(x => [x.id, script.cues.filter(c => c.sceneId === x.id && c.category !== 'scene' && !c.isAutoMic).map(c => c.text)])); },
    remark: (uid, rest) => writeRemark(theater, uid, id, { id: 'r1', sceneId: 's1', blockId: 'a2', text: 'Zu knapp', ...rest }).remark,
    cast: casting => store.put('productions', id, { ...store.get('productions', id), casting: Object.fromEntries(Object.entries(casting).map(([role, who]) => [role, people[who]])) }),
    rows: table => store.db.prepare(`SELECT count(*) AS n FROM ${table} WHERE production_id=?`).get(id).n,
  };
}
const gone = { status: 404, code: 'not_shared' }, everybody = ['kim', 'robin', 'admin'];
const first = { s1: ['Mia kommt.', 'Kalt heute.', 'Geht so.'] }, second = { s2: ['Wir sinken.'] };

test('the server says that it can share scenes', () => assert.ok(apiFeatures.includes('sceneShares')));

test('who reads what goes by the state of each scene and by who reviews', t => {
  const { share, theater, id, people, texts, shares, sam, stories, read } = play(t), at = '2026-12-01T18:00:00.000Z';
  const seen = () => Object.fromEntries(everybody.map(uid => { try { return [uid, Object.keys(texts(uid))]; } catch ({ status, code }) { assert.deepEqual({ status, code }, gone); return [uid, []]; } }));
  assert.deepEqual(shares(), { people: [{ id: people.admin, name: 'Alex' }, { id: people.kim, name: 'Kim' }, { id: people.robin, name: 'Robin' }], reviewers: [], scenes: [] });
  assert.deepEqual(seen(), { kim: [], robin: [], admin: [] }, 'at first everything is the author\'s alone');
  // Scenes for reviewers are read by nobody as long as there is none.
  share({ s1: 'review' });
  assert.deepEqual(seen(), { kim: [], robin: [], admin: [] });
  const answer = share({}, ['kim']);
  assert.deepEqual(answer, shares());
  assert.deepEqual([answer.reviewers, answer.scenes], [[{ id: people.kim, name: 'Kim' }], [{ id: 's1', readers: 'review', at, changed: false }]]);
  assert.deepEqual(seen(), { kim: ['s1'], robin: [], admin: [] });
  // The ensemble is everybody, and reviewers belong to it.
  share({ s2: 'all' });
  assert.deepEqual(seen(), { kim: ['s1', 's2'], robin: ['s2'], admin: ['s2'] });
  // What is not named stays as it is.
  share({}, ['robin']);
  assert.deepEqual([seen(), shares().scenes.map(x => [x.id, x.readers])], [{ kim: ['s1', 's2'], robin: ['s1', 's2'], admin: ['s2'] }, [['s1', 'review'], ['s2', 'all']]]);
  share({ s1: 'all', s2: 'review' }, ['-robin']);
  assert.deepEqual(seen(), { kim: ['s1', 's2'], robin: ['s1'], admin: ['s1'] });
  share({ s1: null, s2: null });
  assert.deepEqual([seen(), shares().scenes, shares().reviewers.length], [{ kim: [], robin: [], admin: [] }, [], 1]);
  // Whoever gets their access later reads with the ensemble, too.
  share({ s1: 'all' });
  theater.session({ uid: 'neu', name: 'Nele', email: 'nele@example.com', email_verified: true });
  assert.throws(() => stories('neu'), { status: 403 });
  theater.action('admin', { action: 'account.approve', uid: 'neu', personId: theater.action('admin', { action: 'member.save', name: 'Nele' }, 'nele-1').id, version: 1, role: 'member' }, 'nele-2');
  assert.deepEqual([Object.keys(texts('neu')), stories('neu').length, read('neu').reviewer], [['s1'], 1, false]);
  assert.deepEqual([stories('sam'), sam.read().story.owner], [[], true]);
  assert.throws(() => read('sam'), gone, 'the author has the editor');
});

test('the scenes come in the form of a script', t => {
  const { share, read, stories, people, id, texts } = play(t), at = '2026-12-01T18:00:00.000Z';
  share({ s2: 'all', s1: 'all' });
  assert.deepEqual(stories('kim'), [{ productionId: id, title: 'Am See', subtitle: '', by: { id: people.sam, name: 'Sam' }, reviewer: false, scenes: 2, updatedAt: at }]);
  const { script, remarks, myRoleIds, ...head } = read('kim');
  assert.deepEqual([head, remarks, myRoleIds], [stories('kim')[0], [], []]);
  assert.deepEqual(texts('kim'), { ...first, ...second });
  assert.deepEqual(script.scenes, [{ id: 's1', title: 'Am Ufer', number: '1', ordinal: 0, releasedAt: at }, { id: 's2', title: 'Im Boot', number: '2', ordinal: 1, releasedAt: at }]);
  assert.deepEqual(script.roles.map(r => [r.id, r.name, r.personId, r.actor]), [['mia', 'MIA', null, ''], ['tom', 'TOM', null, '']]);
  assert.deepEqual(script.cues.map(c => c.ordinal), script.cues.map((_, i) => i));
  assert.equal(script.productionId, id);
  assert.match(script.revision, /^shared-[0-9a-f]{16}$/);
});

test('a scene reads like in the edition it becomes, also in a script of the old service', async t => {
  const all = writers(t, { rows: oddTable() }), { theater, service } = all;
  theater.importScript('admin', { id: 'garten', title: 'Der Garten' }, toScriptDocument('garten', oddTable()));
  await takeOverScript(theater, 'admin', 'garten', service);
  author(all, 'sam');
  const sam = desk(theater, 'sam', 'garten');
  sam.save({ op: 'card.insert', id: 'c', kind: 'page', title: 'Meins' });
  // Scenes the table takes up again later are two in the editor, but one in the script.
  const scenes = sam.read().source.scenes.filter(x => !x.parked).map(x => x.id), look = c => [c.id, c.category, c.role, c.roles, c.text, c.microphone];
  shareStory(theater, 'sam', 'garten', { scenes: scenes.map(id => ({ id, readers: 'all' })) });
  const published = theater.script('kim', 'garten'), { script } = sharedStory(theater, 'kim', 'garten');
  assert.deepEqual(script.cues.filter(c => !c.isAutoMic).map(look).sort(), published.cues.filter(c => !c.isAutoMic).map(look).sort());
  assert.ok(script.cues.length > 10 && new Set(script.cues.map(c => c.id)).size === script.cues.length, 'every line once');
  const order = published.scenes.map(x => x.id), shown = script.scenes.map(x => x.id);
  assert.deepEqual([[...shown].sort(), shown.filter(x => order.includes(x))], [[...scenes].sort(), order], 'in the order everybody knows');
  for (const c of script.cues) assert.ok(scenes.includes(c.sceneId), c.sceneId);
});

test('readers and everybody else hear nothing of the rest', async t => {
  const { share, sam, theater, store, id, people, remark } = play(t, { push: true }), api = await serve(t, { theater });
  // Kim reviews and reads both scenes, Robin and the admin read with the ensemble.
  share({ s1: 'review', s2: 'all' }, ['kim']);
  remark('kim', { text: 'Nur für Sam' });
  // Written, but not released.
  sam.save([set('a2', { text: `${secret} Neufassung` }, 1), { op: 'scene.update', id: 's1', rev: 1, set: { title: `${secret} Neu` } }, { op: 'role.update', id: 'mia', rev: 1, set: { name: `${secret} Name` } }]);
  const paths = ['/snapshot', '/stories', '/stories?scenes=1', '/admin/accounts', '/admin/push', '/admin/email', '/admin/feedback', ...['script', 'script/source', 'script/changes?since=0', 'script/editions', 'script/editions/1', 'script/backups/1', 'story', 'story?scenes=1', 'story/shares', 'story/remarks', 'comments', 'focus'].map(x => `/productions/${id}/${x}`)];
  for (const uid of everybody) for (const path of paths) {
    const { status, body } = await api(uid)('GET', path), text = JSON.stringify(body);
    assert.ok(!text.toLowerCase().includes(secret.toLowerCase()), `${uid} ${path}`);
    // Neither the ids of other scenes, lines and roles.
    for (const hidden of ['"s3"', '"c1"', '"geist"', 'Hilfe', ...(uid === 'kim' ? [] : ['"s1"', '"tom"', 'Kalt', 'Am Ufer'])]) assert.ok(!text.includes(hidden), `${uid} ${path} ${hidden}`);
    if (uid !== 'kim') assert.ok(!text.includes('Nur für Sam'), `${uid} ${path}`);
    if (/story\/|script|comments|focus/.test(path)) assert.ok(status >= 400, `${uid} ${path} ${status}`);
    // The play itself is only named to those who read some of it.
    if (/snapshot|admin/.test(path)) assert.ok(!text.includes(id) && !text.includes('Am See'), `${uid} ${path}`);
  }
  // A scene that is there and not theirs looks like one that is not, whatever they try.
  const said = await Promise.all(['s3', 'nie'].map(sceneId => api('kim')('POST', `/productions/${id}/story/remarks`, { id: 'x', sceneId, blockId: null, text: 'Hallo' })));
  assert.deepEqual(said.map(x => x.status), [404, 404]);
  assert.equal(new Set(said.map(x => JSON.stringify(x.body))).size, 1);
  const unknown = await api('kim')('POST', '/productions/nie/story/remarks', { id: 'x', sceneId: 's1', blockId: null, text: 'Hallo' });
  assert.deepEqual(unknown.body, said[0].body);
  for (const [method, path, body] of [['PUT', 'shares', { scenes: [{ id: 's3', readers: 'all' }] }], ['PUT', 'shares', { reviewers: [{ id: people.robin, reviews: true }] }], ['PUT', 'shares', { release: ['s1'] }], ['PUT', 'remarks/r1/done', { done: true }]]) for (const uid of everybody) {
    const { status, body: answer } = await api(uid)(method, `/productions/${id}/story/${path}`, body);
    assert.deepEqual([status, JSON.stringify(answer).includes('not_your_story')], [404, true], `${uid} ${path}`);
  }
  assert.ok(!JSON.stringify([store.all('pushJobs'), store.all('emailJobs'), store.db.prepare('SELECT * FROM audit').all()]).match(new RegExp(`${secret}|Am See|Am Ufer`)));
  // What is kept for readers holds none of it either.
  assert.ok(!JSON.stringify(store.db.prepare('SELECT * FROM script_stands').all()).toLowerCase().includes(secret.toLowerCase()));
});

test('microphone cues come from the shared scenes alone', t => {
  const { share, read, sam } = play(t), mics = () => read('kim').script.cues.filter(c => c.isAutoMic).map(c => [c.sceneId, c.micCueType, c.text]);
  share({ s2: 'all' });
  const alone = mics();
  assert.ok(alone.length && alone.every(([scene, , text]) => scene === 's2' && text === 'MIA'));
  sam.save([{ op: 'scene.delete', id: 's1' }, block('c0', 's3', null, 'dialogue', ['mia'], 'Noch da.')]);
  assert.deepEqual(mics(), alone, 'what happens before and after says nothing');
});

test('everybody reads the released state until the author releases a new one', t => {
  const { share, sam, texts, shares, release, read, tick, stories } = play(t), changed = () => shares().scenes.filter(x => x.changed).map(x => x.id);
  share({ s1: 'review', s2: 'review' }, ['kim']);
  const { revision } = read('kim').script;
  tick(60000);
  sam.save(set('a2', { text: 'Warm heute.' }, 1));
  assert.deepEqual([texts('kim'), changed()], [{ ...first, ...second }, ['s1']]);
  // Whoever comes later reads the same, also when the whole ensemble gets the scene.
  share({}, ['admin']); share({ s1: 'all' });
  for (const uid of ['admin', 'robin']) assert.deepEqual([texts(uid).s1, changed()], [first.s1, ['s1']], uid);
  assert.equal(read('kim').script.revision, revision);
  const answer = release('s1');
  assert.deepEqual(answer.scenes, [{ id: 's1', readers: 'all', at: '2026-12-01T18:01:00.000Z', changed: false }, { id: 's2', readers: 'review', at: '2026-12-01T18:00:00.000Z', changed: false }]);
  for (const uid of everybody) assert.deepEqual(texts(uid).s1, ['Mia kommt.', 'Warm heute.', 'Geht so.']);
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
  const { share, sam, texts, shares, tick, store } = play(t);
  share({ s1: 'review', s2: 'review' }, ['kim']);
  tick(60000);
  sam.save([set('a2', { text: 'Warm heute.' }, 1), set('b1', { text: 'Wir schwimmen.' }, 1)]);
  const newer = ['Mia kommt.', 'Warm heute.', 'Geht so.'];
  const answer = share({ s1: 'all', s2: 'all' }, ['robin'], { release: ['s1'] });
  assert.deepEqual(answer.scenes, [{ id: 's1', readers: 'all', at: '2026-12-01T18:01:00.000Z', changed: false }, { id: 's2', readers: 'all', at: '2026-12-01T18:00:00.000Z', changed: true }]);
  for (const uid of everybody) assert.deepEqual(texts(uid), { s1: newer, ...second }, `${uid}, only the scene that was named`);
  // What cannot be released is refused, and then nothing else counts either.
  sam.save([{ op: 'scene.update', id: 's2', rev: 1, set: { parked: true } }]);
  const before = shares();
  for (const [release, status, code] of [['s1', 400], [[7], 400], [['nie'], 400, 'unknown_scene'], [['s2'], 400, 'parked_scene'], [['s3'], 400, 'unshared_scene']]) assert.throws(() => share({ s1: 'review' }, ['admin'], { release }), { status, ...(code && { code }) }, JSON.stringify(release));
  assert.throws(() => share({ s1: null }, [], { release: ['s1'] }), { status: 400, code: 'unshared_scene' });
  assert.deepEqual(shares(), before);
  assert.deepEqual(store.db.prepare("SELECT action, count(*) AS n FROM audit WHERE action LIKE 'story.%' GROUP BY action ORDER BY action").all().map(x => [x.action, x.n]), [['story.release', 1], ['story.share', 2]]);
});

test('what was written meanwhile on another device is not released unseen', t => {
  const { share, sam, texts } = play(t), seq = () => sam.read().source.seq, conflict = { status: 409, code: 'version_conflict' };
  share({ s1: 'review' }, ['kim']);
  sam.save(set('a2', { text: 'Warm heute.' }, 1));
  const seen = seq();
  sam.save(set('a2', { text: 'Warm heu' }, 2));
  assert.throws(() => share({}, [], { release: ['s1'], seq: seen }), conflict);
  assert.throws(() => share({ s1: 'all' }, ['admin'], { release: ['s1'], seq: seen }), conflict);
  assert.throws(() => share({ s2: 'all' }, [], { seq: seen }), conflict, 'a scene nobody had is kept as it is now, too');
  assert.deepEqual(texts('kim'), first);
  assert.throws(() => texts('admin'), gone);
  // Where nothing is kept anew there is nothing to have seen.
  share({ s1: 'all' }, ['admin'], { seq: seen }); share({ s1: 'review' }, ['-admin'], { seq: seen });
  share({}, [], { release: ['s1'], seq: seq() });
  assert.deepEqual(texts('kim').s1[1], 'Warm heu');
  // An app that does not say what it has seen.
  share({}, [], { release: ['s1'] });
});

test('a scene that reads the same keeps its day when it is released again', t => {
  const { share, sam, shares, tick } = play(t), at = () => shares().scenes[0].at;
  share({ s1: 'review' }, ['kim']);
  const first = at();
  tick(60000);
  share({ s1: 'all' }, [], { release: ['s1'] });
  assert.equal(at(), first);
  sam.save(set('a2', { text: 'Warm heute.' }, 1));
  share({}, [], { release: ['s1'] });
  assert.notEqual(at(), first);
});

test('scenes that are new, moved, put aside or deleted', t => {
  const { share, sam, texts, shares, read, release, stories, rows } = play(t);
  share({ s1: 'review', s2: 'all' }, ['kim']);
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
  sam.save({ op: 'scene.insert', id: 's5', after: null, title: 'Beiseite', parked: true });
  assert.throws(() => share({ s5: 'all' }), { status: 400, code: 'parked_scene' });
  assert.throws(() => release('s2'), { status: 400, code: 'parked_scene' });
  share({ s2: 'review' }); share({ s2: 'all' });
  assert.deepEqual(shares().scenes.find(x => x.id === 's2'), { id: 's2', readers: 'all', at: '2026-12-01T18:00:00.000Z', changed: false }, 'what it was before stays, and can be changed');
  sam.save({ op: 'scene.update', id: 's2', rev: rev(), set: { parked: false } });
  assert.deepEqual([texts('robin'), texts('kim')], [second, { ...first, ...second }]);
  // Deleted it is gone, and does not come back with the scene.
  sam.save({ op: 'scene.delete', id: 's2' });
  assert.deepEqual([shares().scenes.map(x => x.id), rows('script_shown'), rows('script_stands')], [['s1'], 1, 1]);
  sam.save([{ op: 'scene.insert', id: 's2', after: 's1', number: '9', title: 'Im Boot' }, block('b1', 's2', null, 'dialogue', ['mia'], 'Wir sinken.')]);
  assert.deepEqual(texts('kim'), first);
  assert.throws(() => read('robin'), gone);
});

test('an edition brought back takes the scenes along that are not in it', t => {
  const { sam, share, shares, texts, rows } = play(t, { published: true });
  sam.save([{ op: 'scene.insert', id: 's4', after: 's3', number: '4', title: 'Zugabe' }, block('d1', 's4', null, 'direction', [], 'Vorhang.'), set('a2', { text: 'Warm heute.' }, 1)]);
  share({ s1: 'all', s4: 'all' });
  sam.restore({ edition: 1 });
  assert.deepEqual([rows('script_shown'), rows('script_stands')], [1, 1]);
  assert.deepEqual([texts('kim').s1[1], shares().scenes], ['Warm heute.', [{ id: 's1', readers: 'all', at: '2026-12-01T18:00:00.000Z', changed: true }]], 'what was released stays until the next time');
});

test('a merged role reads as before and is still whose it is', t => {
  const { sam, share, read, cast, shares, release } = play(t), names = () => read('kim').script.roles.map(r => [r.id, r.name]);
  cast({ tom: 'kim' });
  share({ s1: 'all' });
  assert.deepEqual(read('kim').myRoleIds, ['tom']);
  sam.save([{ op: 'role.insert', id: 'neu', name: 'Tim' }, { op: 'role.merge', from: 'tom', into: 'neu' }]);
  assert.deepEqual([names(), read('kim').myRoleIds, shares().scenes[0].changed], [[['mia', 'MIA'], ['tom', 'TOM']], ['tom'], true]);
  release('s1');
  assert.deepEqual([names(), read('kim').myRoleIds], [[['mia', 'MIA'], ['neu', 'TIM']], ['neu']]);
});

test('whose role it is comes from the casting alone, and a secret draft names no others', t => {
  const { share, read, cast, id, sam, action, people, release } = play(t), who = uid => read(uid).script.roles.map(r => [r.id, r.personId, r.actor]);
  // Sam wishes for Robin as Mia; that is nobody's business.
  share({ s1: 'all', s2: 'all' });
  assert.deepEqual(read('robin').myRoleIds, []);
  cast({ mia: 'kim', tom: 'robin', geist: 'kim' });
  assert.deepEqual([read('kim').myRoleIds, who('kim')], [['mia'], [['mia', people.kim, 'Kim'], ['tom', null, '']]]);
  assert.deepEqual(who('robin'), [['mia', null, ''], ['tom', people.robin, 'Robin']]);
  // Published, everybody sees who plays what anyway.
  sam.publish('Erste'); release('s1');
  assert.deepEqual(who('kim').map(x => x[2]), ['Kim', 'Robin']);
  action({ action: 'production.cast', id, changes: [{ kind: 'role', roleId: 'mia', personId: null, previous: people.kim }] });
  assert.deepEqual(read('kim').myRoleIds, []);
});

test('published, the play is read as an edition, and only a new release opens scenes again', t => {
  const { sam, share, shares, read, stories, release, texts, rows } = play(t);
  share({ s1: 'review', s2: 'all' }, ['kim']);
  sam.publish('Erste');
  assert.deepEqual([rows('script_stands'), shares().scenes, shares().reviewers.length], [0, [{ id: 's1', readers: 'review', at: null, changed: false }, { id: 's2', readers: 'all', at: null, changed: false }], 1]);
  for (const uid of everybody) { assert.deepEqual(stories(uid), []); assert.throws(() => read(uid), gone); }
  sam.save(set('a2', { text: 'Warm heute.' }, 1));
  // Neither saving the same choice, nor others who read it, nor a new reviewer shows newer words.
  share({ s1: 'review', s2: 'all' }); share({ s1: 'all' }, ['admin']);
  assert.deepEqual([rows('script_stands'), ...everybody.map(stories)], [0, [], [], []]);
  release('s1');
  for (const uid of everybody) assert.deepEqual(texts(uid), { s1: ['Mia kommt.', 'Warm heute.', 'Geht so.'] });
  // A scene nobody had opens by itself.
  share({ s3: 'review' });
  assert.deepEqual(everybody.map(uid => Object.keys(texts(uid))), [['s1', 's3'], ['s1'], ['s1', 's3']]);
});

test('reviewers get a message with their first scenes, the ensemble gets none, and it says nothing of the play', t => {
  const { share, store, release, sam, remark, theater, id, people } = play(t, { push: true }), sent = () => store.all('pushJobs').filter(j => /freigegeben/.test(`${j.title}${j.body}`)).map(j => [j.title, j.body, j.recipientPersonIds, j.data]).sort((a, b) => a[2][0] - b[2][0]);
  const news = (...who) => who.map(x => ['Szenen freigegeben', 'Sam hat dir Szenen aus einem Stück freigegeben.', [people[x]], {}]).sort((a, b) => a[2][0] - b[2][0]);
  share({ s2: 'all' });
  assert.deepEqual(sent(), [], 'they stand in the list of plays');
  share({ s1: 'review' }, ['kim', 'robin']);
  assert.deepEqual(sent(), news('kim', 'robin'), 'one each');
  share({ s3: 'review', s2: 'review' }); share({ s1: 'all' });
  sam.save(set('a2', { text: 'Warm heute.' }, 1)); release('s1'); remark('kim');
  finishRemark(theater, 'sam', id, 'r1', { done: true });
  assert.equal(sent().length, 2, 'nothing for more scenes, new words or remarks');
  share({}, ['admin']);
  assert.deepEqual(sent(), news('kim', 'robin', 'admin'), 'whoever comes later hears of it, too');
});

test('there is no message as long as there is nothing to read', t => {
  const { share, sam, store, people, stories, release } = play(t, { push: true }), sent = () => store.all('pushJobs').filter(j => j.title === 'Szenen freigegeben').map(j => j.recipientPersonIds[0]).sort();
  share({}, ['robin']);
  assert.deepEqual(sent(), []);
  share({ s1: 'review' });
  assert.deepEqual(sent(), [people.robin]);
  sam.publish('Erste');
  share({}, ['kim']);
  assert.deepEqual([sent(), stories('kim')], [[people.robin], []]);
  release('s1');
  assert.deepEqual(sent(), [people.robin, people.robin, people.kim].sort(), 'after the edition there is something new for all reviewers');
});

test('taken back, a scene is closed at once', t => {
  const { share, read, stories, rows, texts, sam, shares } = play(t);
  share({ s1: 'review', s2: 'all' }, ['kim', 'robin']);
  assert.deepEqual(share({}, ['-kim']).reviewers.map(x => x.name), ['Robin']);
  assert.deepEqual([texts('kim'), read('kim').reviewer], [second, false], 'what everybody reads is left');
  share({ s2: null });
  assert.throws(() => read('kim'), gone);
  assert.deepEqual([stories('kim'), Object.keys(texts('robin')), rows('script_stands')], [[], ['s1'], 1]);
  share({ s1: null });
  assert.throws(() => read('robin'), gone);
  assert.deepEqual([rows('script_stands'), rows('script_shown'), shares().reviewers.map(x => x.name)], [0, 0, ['Robin']]);
  // Read by nobody in between, it begins anew.
  sam.save(set('a2', { text: 'Warm heute.' }, 1));
  share({ s1: 'review' });
  assert.equal(texts('robin').s1[1], 'Warm heute.');
});

test('what does not go is refused, and then nothing of it counts', t => {
  const { share, shares, theater, id, people, release, store, action } = play(t), before = shares(), put = body => shareStory(theater, 'sam', id, body);
  const good = { scenes: [{ id: 's1', readers: 'all' }], reviewers: [{ id: people.robin, reviews: true }] };
  for (const [bad, error] of [
    [{ scenes: [...good.scenes, { id: 'nie', readers: 'all' }] }, { status: 400, code: 'unknown_scene' }], [{ scenes: [...good.scenes, { id: 'nie', readers: null }] }, { status: 400, code: 'unknown_scene' }],
    ...['s1', ['s1'], [null], [{ id: 7, readers: 'all' }], [{ id: 's1' }], [{ id: 's1', readers: 'write' }], [{ id: 's1', readers: 'cast' }], [...good.scenes, ...good.scenes]].map(scenes => [{ scenes }, { status: 400 }]),
    ...[people.kim, [people.kim], [null], [{ id: people.kim }], [{ id: people.kim, reviews: 1 }], [...good.reviewers, ...good.reviewers], [...good.reviewers, { id: 999, reviews: true }], [...good.reviewers, { id: people.sam, reviews: true }]].map(reviewers => [{ reviewers }, { status: 400 }]),
    [{ reviewers: Array.from({ length: 201 }, (_, i) => ({ id: i, reviews: true })) }, { status: 413 }],
  ]) assert.throws(() => put({ ...good, ...bad }), error, JSON.stringify(bad));
  assert.deepEqual(put({}), before);
  assert.deepEqual(shares(), before);
  for (const scenes of ['s1', ['s1'], ['nie']]) assert.throws(() => put({ release: scenes }), { status: 400 }, 'nobody has it');
  share({ s1: 'review' }, ['kim']);
  assert.throws(() => release('s1', 's2'), { status: 400, code: 'unshared_scene' });
  // Whoever has no access any more is not in the list and reads nothing, and can still be taken off.
  action({ action: 'account.status', uid: 'kim', status: 'suspended', version: store.account('kim').version });
  assert.deepEqual([shares().reviewers, shares().people.map(x => x.name)], [[], ['Alex', 'Robin']]);
  assert.throws(() => sharedStory(theater, 'kim', id), { status: 403 });
  assert.throws(() => share({}, ['kim']), { status: 400 });
  share({}, ['-kim']);
  action({ action: 'account.status', uid: 'kim', status: 'approved', version: store.account('kim').version });
  assert.throws(() => sharedStory(theater, 'kim', id), gone);
});

test('apps from before the scenes open nothing and are told why', async t => {
  const { share, theater, id, people, shares, sam } = play(t), api = await serve(t, { theater }), path = `/productions/${id}/story`, old = body => api('sam')('PUT', `${path}/shares`, body);
  share({ s1: 'review', s2: 'all' }, ['kim']);
  // What they know how to show is not there any more, for nobody.
  for (const uid of everybody) assert.deepEqual([(await api(uid)('GET', '/stories')).body, (await api(uid)('GET', path)).status], [{ stories: [] }, 404], uid);
  assert.equal((await api('sam')('GET', `${path}/shares`)).body.shares, undefined, 'nobody is listed with areas');
  const before = JSON.stringify([shares(), sam.read()]);
  for (const [body, words] of [[{ areas: ['concept'], writes: true }, /Reviewer/], [{ areas: [], writes: true }, /Reviewer/], [{ areas: ['notebook', 'figures'], writes: false }, /einzelne Szenen/], [{ areas: 'concept', writes: false }, /einzelne Szenen/], [{ areas: ['concept'] }, /einzelne Szenen/]]) for (const who of ['kim', 'robin']) {
    const { status, body: answer } = await old({ personId: people[who], ...body });
    assert.deepEqual([status, answer.code ?? answer.error?.code], [409, 'app_outdated'], JSON.stringify(body));
    assert.match(JSON.stringify(answer), words);
    assert.match(JSON.stringify(answer), /aktualisiere/);
  }
  assert.equal(JSON.stringify([shares(), sam.read()]), before);
  // Taking everything back from somebody goes on working.
  assert.equal((await old({ personId: people.robin, areas: [], writes: false })).status, 200);
  assert.deepEqual(shares().reviewers.map(x => x.name), ['Kim']);
  await old({ personId: people.kim, areas: [], writes: false });
  assert.deepEqual(shares().reviewers, []);
});

test('a reviewer remarks on lines and scenes, and has only their own', t => {
  const { share, remark, read, theater, id, people, sam, release, tick } = play(t), own = uid => read(uid).remarks.map(x => x.id), all = uid => storyRemarks(theater, uid, id).remarks;
  share({ s1: 'review', s2: 'all' }, ['kim', 'admin']);
  const made = remark('kim', { text: '  Zu knapp \n', quote: 'Erfunden', done: true, at: 'x' });
  assert.deepEqual(made, { id: 'r1', sceneId: 's1', blockId: 'a2', quote: 'Kalt heute.', text: 'Zu knapp', at: '2026-12-01T18:00:00.000Z', done: false }, 'quote, time and state are the server\'s');
  assert.deepEqual(read('kim').remarks, [made]);
  tick(1000);
  assert.deepEqual(remark('admin', { id: 'r2', blockId: null, text: 'Schön' }), { id: 'r2', sceneId: 's1', blockId: null, quote: '', text: 'Schön', at: '2026-12-01T18:00:01.000Z', done: false });
  assert.deepEqual(remark('admin', { id: 'r3', sceneId: 's2', blockId: 'scene-s2', text: 'Titel?' }).blockId, null, 'the heading is the scene, and reviewers remark on what everybody reads, too');
  assert.deepEqual([own('kim'), own('admin'), own('robin')], [['r1'], ['r2', 'r3'], []]);
  // The author has all of them, with names.
  assert.deepEqual(all('sam').map(x => [x.id, x.by]), [['r1', { id: people.kim, name: 'Kim' }], ['r2', { id: people.admin, name: 'Alex' }], ['r3', { id: people.admin, name: 'Alex' }]]);
  for (const uid of everybody) { assert.throws(() => all(uid), { status: 404, code: 'not_your_story' }); assert.throws(() => finishRemark(theater, uid, id, 'r1', { done: true }), { status: 404, code: 'not_your_story' }); }
  // Ticked off by the author, open again with new words.
  assert.deepEqual(finishRemark(theater, 'sam', id, 'r1', { done: true }).remark, { ...made, done: true, by: { id: people.kim, name: 'Kim' } });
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
  share({ s1: 'review' }, ['kim']);
  assert.equal(remark('kim').quote, `${long.slice(0, 299)}…`.replace(/[\ud800-\udbff]…$/, '…'));
  assert.ok(remark('kim').quote.isWellFormed());
  assert.equal(remark('kim', { id: 'r2', blockId: 'a3' }).quote, 'x'.repeat(remarkLimits.quote));
});

test('only a reviewer remarks on a scene, within limits', t => {
  const { share, remark, theater, id, store, rows, texts, read } = play(t), readsOnly = { status: 403, code: 'not_a_reviewer' };
  share({ s1: 'review' }, ['kim']);
  for (const uid of ['admin', 'robin', 'sam']) { assert.throws(() => remark(uid), gone, uid); assert.throws(() => removeRemark(theater, uid, id, 'r1'), gone, uid); }
  assert.throws(() => remark('kim', { sceneId: 's2', blockId: 'b1' }), gone);
  share({ s2: 'all' });
  for (const uid of ['admin', 'robin']) for (const sceneId of ['s1', 's2', 'nie']) assert.throws(() => remark(uid, { sceneId, blockId: null }), readsOnly, `${uid} ${sceneId}`);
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
  share({ s1: null });
  assert.throws(() => remark('kim', { text: 'Doch' }), gone);
  assert.throws(() => removeRemark(theater, 'kim', id, 'r1'), gone);
  assert.deepEqual([read('kim').remarks, storyRemarks(theater, 'sam', id).remarks.length, texts('kim')], [[], 500, second]);
  share({ s1: 'all' }, ['-kim']);
  assert.deepEqual([Object.keys(texts('kim')), read('kim').remarks], [['s1', 's2'], []], 'who only reads has none');
  assert.throws(() => removeRemark(theater, 'kim', id, 'r1'), readsOnly);
  assert.equal(storyRemarks(theater, 'sam', id).remarks.length, 500);
});

test('open editors of the author notice remarks, others do not hear of them', async t => {
  const { share, remark, theater, id, sam, store } = play(t, { published: true }), admin = desk(theater, 'admin', id), api = await serve(t, { theater });
  share({ s1: 'review' }, ['kim']);
  // Whoever edits an open script gets at the text, not at the remarks.
  openCopy(store, id);
  const { seq } = sam.read().source, count = () => sam.read().remarks;
  assert.deepEqual([count(), 'remarks' in admin.read(), 'remarks' in admin.changes(0)], [0, false, false]);
  const steps = [() => remark('kim'), () => remark('kim', { text: 'Anders' }), () => finishRemark(theater, 'sam', id, 'r1', { done: true }), () => finishRemark(theater, 'sam', id, 'r1', { done: false }), () => removeRemark(theater, 'kim', id, 'r1')];
  for (const step of steps) { const before = count(); step(); assert.ok(count() > before); assert.equal(sam.changes(seq).remarks, count()); }
  const same = count();
  assert.deepEqual([sam.changes(seq).batches, sam.read().source.seq], [[], seq], 'the script itself is as it was');
  removeRemark(theater, 'kim', id, 'r1');
  assert.equal(count(), same);
  // The same over the wire.
  const path = `/productions/${id}/story/remarks`;
  assert.deepEqual((await api('kim')('POST', path, { id: 'a:b', sceneId: 's1', blockId: null, text: 'Ja' })).body.remark.id, 'a:b');
  assert.equal((await api('sam')('PUT', `${path}/a%3Ab/done`, { done: true })).body.remark.done, true);
  assert.equal((await api('sam')('GET', path)).body.remarks.length, 1);
  for (const uid of ['admin', 'robin', 'kim']) assert.equal((await api(uid)('GET', path)).status, 404);
  assert.deepEqual([(await api('kim')('DELETE', `${path}/a%3Ab`)).status, (await api('sam')('GET', path)).body.remarks], [200, []]);
  for (const [method, wrong] of [['GET', `${path}/a`], ['PUT', `${path}/a`], ['POST', `${path}/a/done`], ['DELETE', `/productions/${id}/story/shares`], ['GET', `/productions/${id}/story/nichts`], ['PUT', `/productions/${id}/script/access`]]) assert.equal((await api('sam')(method, wrong)).status, 404, `${method} ${wrong}`);
});

test('deleted logins, people and plays leave nothing behind that opens anything', async t => {
  const { share, remark, theater, id, store, people, action, shares, sam, rows } = play(t);
  share({ s1: 'review', s2: 'review' }, ['kim', 'robin']);
  remark('kim'); remark('robin', { id: 'r2' });
  await theater.deleteAccount('admin', 'kim', store.account('kim').version);
  assert.deepEqual([shares().reviewers.map(x => x.name), shares().scenes.map(x => x.id)], [['Robin'], ['s1', 's2']]);
  const by = () => storyRemarks(theater, 'sam', id).remarks.map(x => x.by);
  assert.deepEqual(by(), [{ id: people.kim, name: 'Kim' }, { id: people.robin, name: 'Robin' }]);
  // Another login of the same person begins with nothing, and so does the same login again.
  for (const uid of ['kim2', 'kim']) {
    theater.session({ uid, name: 'Kim', email: `${uid}@example.com`, email_verified: true });
    action({ action: 'account.approve', uid, personId: people.kim, version: 1, role: 'member' });
    assert.throws(() => sharedStory(theater, uid, id), gone);
    share({}, ['kim']);
    assert.deepEqual(sharedStory(theater, uid, id).remarks, []);
    await theater.deleteAccount('admin', uid, store.account(uid).version);
  }
  const { remarks } = sam.read();
  action({ action: 'member.delete', id: people.kim });
  assert.deepEqual([by()[0], sam.read().remarks > remarks], [{ id: null, name: 'Ehemaliges Mitglied' }, true]);
  assert.ok(!JSON.stringify(store.db.prepare('SELECT * FROM script_remarks').all()).includes('kim'));
  deleteScriptDraft(theater, 'sam', id, { seq: sam.read().source.seq });
  for (const table of ['script_shown', 'script_reviewers', 'script_stands', 'script_remarks', 'script_remark_counts']) assert.equal(rows(table), 0, table);
  assert.deepEqual(sharedStories(theater, 'robin').stories, []);
});

test('nobody gets at the scenes through somebody else\'s login', async t => {
  const { share, theater, store, sam } = play(t), auth = { getUser: async () => ({}), generatePasswordResetLink: async () => assert.fail('no link') };
  const link = () => createPasswordResetLink(theater, 'admin', 'kim', store.account('kim').version, auth);
  share({ s2: 'all' });
  await assert.rejects(link(), error => error.code !== 'story_protected', 'what everybody reads needs no protection');
  share({ s1: 'review' }, ['kim']);
  await assert.rejects(link(), { status: 409, code: 'story_protected' });
  // Published there is nothing left to protect.
  sam.publish('Erste');
  await assert.rejects(link(), error => error.code !== 'story_protected');
});

test('scenes of a script for a production that was there before', t => {
  const all = writers(t), { theater, action } = all;
  author(all, 'sam');
  const { id } = action({ action: 'production.save', title: 'Winterstück' });
  startScript(theater, 'sam', id);
  desk(theater, 'sam', id).save([{ op: 'role.insert', id: 'mia', name: 'Mia' }, { op: 'scene.insert', id: 's1', after: null, number: '1', title: 'Am Ufer' }, block('a1', 's1', null, 'dialogue', ['mia'], 'Kalt heute.')]);
  const before = JSON.stringify([theater.snapshot('kim').productions, theater.snapshot('admin').productions]);
  shareStory(theater, 'sam', id, { scenes: [{ id: 's1', readers: 'all' }] });
  assert.equal(sharedStory(theater, 'kim', id).script.scenes.length, 1);
  assert.equal(JSON.stringify([theater.snapshot('kim').productions, theater.snapshot('admin').productions]), before, 'the production looks as if there was no script');
  assert.throws(() => theater.script('kim', id), { status: 404 });
});

test('a start of the server changes nothing, unless an older one was at it in between', t => {
  const { share, store, shares, sam, rows, id, remark, texts, people, stories, theater } = play(t), tables = ['script_shown', 'script_reviewers', 'script_stands', 'script_remarks', 'script_remark_counts', 'script_sources', 'script_scenes', 'script_stories'];
  const now = () => JSON.stringify(tables.map(x => store.db.prepare(`SELECT * FROM ${x}`).all()));
  share({ s1: 'review', s2: 'all' }, ['kim']); remark('kim');
  const before = now();
  createScriptTables(store); createScriptTables(store);
  assert.equal(now(), before);
  // One up to 0.21.1 deletes a scene and publishes, and knows nothing of all this.
  store.db.prepare("DELETE FROM script_scenes WHERE scene_id='s2'").run();
  const head = JSON.parse(store.db.prepare('SELECT head FROM script_sources').get().head);
  store.db.prepare('UPDATE script_sources SET head=?').run(JSON.stringify({ ...head, scenes: head.scenes.filter(x => x.id !== 's2') }));
  createScriptTables(store);
  assert.deepEqual([shares().scenes.map(x => x.id), rows('script_shown'), rows('script_stands'), texts('kim')], [['s1'], 1, 1, first]);
  store.db.prepare("INSERT INTO script_editions VALUES(?,1,?,NULL,'2026-12-02T10:00:00.000Z','',2,5,'{}','{}')").run(id, sam.read().source.seq);
  createScriptTables(store);
  assert.deepEqual([rows('script_stands'), stories('kim'), shares().scenes.map(x => [x.id, x.at])], [0, [], [['s1', null]]]);
  // It deleted a login and a person.
  store.db.prepare("DELETE FROM accounts WHERE uid='kim'").run(); store.delete('members', people.kim);
  createScriptTables(store);
  assert.deepEqual([rows('script_reviewers'), storyRemarks(theater, 'sam', id).remarks.map(x => x.by.name)], [0, ['Ehemaliges Mitglied']]);
  // And the play itself, which somebody else began again under the same id.
  store.db.prepare("UPDATE script_stories SET created_at='2026-12-03T10:00:00.000Z'").run();
  createScriptTables(store);
  assert.deepEqual([rows('script_remarks'), rows('script_shown')], [0, 0]);
});

test('whoever wrote along on an older server becomes a reviewer, and no scene opens by itself', async t => {
  const all = play(t), { store, sam, id, theater, shares, read, share, texts, people, rows, tick } = all, api = await serve(t, { theater }), areas = JSON.stringify(['concept', 'notebook', 'figures']);
  const tables = () => store.db.prepare("SELECT name FROM sqlite_master WHERE name LIKE 'script_%' ORDER BY name").all().map(x => x.name);
  /** The database as 0.21.0 leaves it: Robin writes along, the admin reads areas, and nobody has written it down. */
  const older = () => {
    store.db.exec('CREATE TABLE IF NOT EXISTS script_shares(production_id TEXT NOT NULL, uid TEXT NOT NULL, areas TEXT NOT NULL, writes INTEGER NOT NULL, at TEXT NOT NULL, PRIMARY KEY(production_id, uid)); CREATE INDEX IF NOT EXISTS script_shares_uid ON script_shares(uid)');
    for (const [uid, writes] of [['robin', 1], ['admin', 0], ['sam', 1], ['weg', 1]]) store.db.prepare('INSERT INTO script_shares VALUES(?,?,?,?,?)').run(id, uid, areas, writes, '2026-12-01T18:30:00.000Z');
  };
  const closed = async () => {
    for (const uid of everybody) {
      for (const path of ['/snapshot', '/stories', '/stories?scenes=1', ...['script/source', 'script/changes?since=0', 'story', 'story?scenes=1', 'story/remarks', 'story/shares'].map(x => `/productions/${id}/${x}`)]) { const { body } = await api(uid)('GET', path); assert.ok(!JSON.stringify(body).includes('Am See') && !JSON.stringify(body).includes(secret) && !JSON.stringify(body).includes('Kalt'), `${uid} ${path}`); }
      assert.throws(() => read(uid), gone, uid);
    }
  };
  // Robin wrote in it while that was possible.
  store.db.prepare('UPDATE script_copies SET private=0').run();
  desk(theater, 'robin', id).save(set('a3', { text: 'Von Robin.' }, 1));
  const { seq } = sam.read().source;
  older(); store.db.exec('DROP TABLE script_copies');
  tick(3600_000);
  createScriptTables(store);
  assert.ok(!tables().includes('script_shares') && !tables().includes('script_readers'));
  assert.deepEqual([shares().reviewers, shares().scenes, sam.read().source.blocks.find(b => b.id === 'a3').text], [[{ id: people.robin, name: 'Robin' }], [], 'Von Robin.']);
  assert.equal(sam.changes(seq).reset, true, 'open devices load it again');
  await closed();
  const done = JSON.stringify([shares(), sam.read()]);
  createScriptTables(store);
  assert.equal(JSON.stringify([shares(), sam.read()]), done, 'once');
  // Now the author decides, and Robin reads it like any other reviewer.
  share({ s1: 'review' });
  assert.deepEqual([texts('robin').s1.at(-1), read('robin').reviewer], ['Von Robin.', true]);
  assert.throws(() => read('admin'), gone);
  // Back on an older server for a while: it finds nothing shared, and what is shared there ends the same way.
  share({ s1: null }, ['-robin']);
  assert.equal(rows('script_reviewers'), 0);
  older(); createScriptTables(store);
  assert.deepEqual(shares().reviewers.map(x => x.name), ['Robin']);
  await closed();
});

test('in an open script who wrote along goes on writing, without the story', t => {
  const { store, id, theater, sam } = play(t, { published: true }), robin = desk(theater, 'robin', id);
  store.db.exec('CREATE TABLE script_shares(production_id TEXT, uid TEXT, areas TEXT, writes INTEGER, at TEXT)');
  store.db.prepare('INSERT INTO script_shares VALUES(?,?,?,?,?)').run(id, 'robin', JSON.stringify(['notebook']), 1, '2026-12-01T18:30:00.000Z');
  const { seq } = sam.read().source;
  store.db.exec('DROP TABLE script_copies');
  createScriptTables(store);
  // Up to 0.22 whatever is published is open.
  assert.deepEqual([robin.read().source.cards, robin.read().story, robin.changes(seq).reset], [[], { owner: false, writes: false, areas: [] }, true], 'and the cards leave the device');
  assert.deepEqual(robin.save(set('a1', { text: 'Mia geht.' }, 1)).rejected, []);
  assert.equal(sam.read().source.cards.length, 2);
});

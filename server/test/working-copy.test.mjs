import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createScript, createScriptTables, deleteScriptDraft, purgeScriptChanges, reopenScript, startScript, takeOverScript } from '../src/script-source.mjs';
import { openWorkingCopy, releaseScenes, shareStory, sharedStories, sharedStory, storyShares } from '../src/story-access.mjs';
import { author, desk, serve, writers } from './script-fixture.mjs';

// Who gets at the working copy of a play that is published (docs/story-writer.md, „Wer was sieht“).
// Sam is the author, Alia another one, Robin may edit scripts, `admin` is an admin, Rita reviews
// and Kim acts.

/** Stands in everything the author has not published. */
const secret = 'Geheimnis';
const line = (id, after, text, rest = {}) => ({ op: 'block.insert', id, sceneId: 's1', after, kind: 'dialogue', roles: ['mia'], text, ...rest });
const outsiders = ['admin', 'alia', 'robin', 'rita', 'kim'], known = ['events', 'script', 'author'];
const closed = { status: 404, code: 'private_script' };
let plays = 0;

/** A play that was private until its first edition; `begun` in a production that was there before. */
function play(t, { begun = false } = {}) {
  const all = writers(t), { theater, store, action, people } = all;
  for (const [uid, name, permissions] of [['alia', 'Alia', ['author']], ['rita', 'Rita', []]]) {
    people[uid] = action({ action: 'member.save', name }).id;
    theater.session({ uid, name, email: `${uid}@example.com`, email_verified: true });
    action({ action: 'account.approve', uid, personId: people[uid], version: 1, role: 'member', permissions });
  }
  author(all, 'sam');
  const id = begun ? action({ action: 'production.save', title: 'Am See' }).id : createScript(theater, 'sam', { title: 'Am See', requestId: `copy-${++plays}` }).id;
  if (begun) startScript(theater, 'sam', id);
  const sam = desk(theater, 'sam', id), of = uid => desk(theater, uid, id);
  sam.save([
    { op: 'role.insert', id: 'mia', name: 'Mia' }, { op: 'role.insert', id: 'tom', name: 'Tom' },
    { op: 'scene.insert', id: 's1', after: null, number: '1', title: 'Am Ufer' }, { op: 'scene.insert', id: 's2', after: 's1', number: '2', title: 'Im Boot' },
    line('l1', null, 'Kalt heute.'), line('l2', 'l1', 'Geht so.', { roles: ['tom'] }), line('l3', null, 'Wir sinken.', { sceneId: 's2' }),
  ]);
  sam.publish('Erste');
  const set = (uid, permissions) => action({ action: 'account.permissions', uid, permissions, known, version: store.account(uid).version });
  return {
    ...all, id, sam, of, set, open: open => openWorkingCopy(theater, 'sam', id, { open }),
    share: (who, mode, scenes = [], areas = []) => shareStory(theater, 'sam', id, { people: [{ personId: people[who], mode, scenes, areas }] }),
    shown: uid => theater.snapshot(uid).productions.find(p => p.id === id),
    /** Whether somebody gets at the working copy. */
    gets: uid => { try { of(uid).read(); return true; } catch (e) { assert.ok([403, 404].includes(e.status)); return false; } },
  };
}
/** Everything somebody can write into a script without publishing it. */
function secrets({ sam }) {
  const { rejected } = sam.save([
    { op: 'block.update', id: 'l1', rev: 1, set: { text: `${secret} statt Wetter` } }, { op: 'scene.update', id: 's1', rev: 1, set: { title: `${secret} am Ufer`, summary: `${secret} Plan`, setting: `${secret} Ort` } },
    { op: 'role.insert', id: 'geist', name: `${secret} Geist`, description: `${secret} Vater` }, { op: 'role.update', id: 'tom', rev: 1, set: { name: `${secret} Tom` } },
    { op: 'scene.insert', id: 's3', after: 's2', number: '3', title: `${secret} Szene` }, line('g1', null, `${secret} Satz`, { sceneId: 's3', roles: ['geist'] }),
    { op: 'scene.insert', id: 's4', after: 's3', number: '', title: `${secret} Ablage`, parked: true }, line('g2', null, `${secret} gestrichen`, { sceneId: 's4', kind: 'direction', roles: [] }),
    { op: 'note.insert', id: 'n1', on: 'block', target: 'l2', text: `${secret} Randnotiz` }, { op: 'card.insert', id: 'c1', kind: 'page', title: `${secret} Karte` },
    { op: 'block.delete', ids: ['l3'] },
  ]);
  assert.deepEqual(rejected, []);
  // A working copy that was replaced, and one that differs again.
  sam.restore({ edition: 1 });
  sam.restore({ backup: sam.editions().backups[0].backup });
  sam.save(line('g3', 'l1', `${secret} noch einer`));
  sam.changes(0, 'g3');
}
const steady = body => JSON.stringify(body, (key, value) => ['serverTime', 'fetchedAt'].includes(key) ? undefined : value);

/** Whatever there is to ask of a play and around it, `[method, path, body]`. */
const reads = id => [
  ...['snapshot', 'stories', 'stories?scenes=1', 'galleries', 'notices', 'participation', 'calendar-feed', 'feedback', 'admin/accounts', 'admin/push', 'admin/email', 'admin/feedback', 'admin/script-source'].map(path => ['GET', `/${path}`]),
  ...['script', 'comments', 'focus', 'story', 'story?scenes=1', 'story/shares', 'story/remarks', 'script/source', 'script/changes?since=0', 'script/changes?since=2&editing=l1', 'script/changes?since=99', 'script/editions', 'script/editions/1', 'script/editions/2', 'script/backups/1', 'script/backups/2'].map(path => ['GET', `/productions/${id}/${path}`]),
];
const writes = (id, uid, seq) => [
  ['POST', 'script/start', {}], ['PUT', 'script/title', { title: 'Meiner', version: 1 }], ['DELETE', 'script/draft', { seq }], ['POST', 'script/publish', { seq, note: 'x' }], ['POST', 'script/restore', { edition: 1, seq }], ['POST', 'script/restore', { backup: 1, seq }], ['POST', 'script/takeover', {}], ['POST', 'script/reopen', {}], ['PUT', 'script/access', { open: true }], ['PUT', 'script/access', { open: false }],
  ['POST', 'script/ops', { batchId: `a-${uid}`, base: 0, ops: [line(`x-${uid}`, 'l1', 'Von außen')] }], ['POST', 'script/ops', { batchId: `b-${uid}`, base: seq, ops: [{ op: 'block.update', id: 'l2', rev: 1, set: { text: 'Von außen' } }], live: true }],
  ['POST', 'script/ops', { batchId: `c-${uid}`, base: seq, ops: [{ op: 'note.insert', id: `n-${uid}`, on: 'block', target: 'l1', text: 'Von außen' }, { op: 'block.delete', ids: ['g1'] }] }],
  ['PUT', 'story/shares', { people: [{ personId: 1, mode: 'cast', areas: [], scenes: ['s1'] }] }], ['POST', 'story/scenes/release', { scenes: ['s1'] }], ['POST', 'story/remarks', { id: `r-${uid}`, sceneId: 's1', blockId: 'l1', text: 'Von außen' }], ['DELETE', 'story/remarks/r1'], ['PUT', 'story/remarks/r1/done', { done: true }],
].map(([method, path, body]) => [method, `/productions/${id}/${path}`, body]);
/** The tables of the script and the production: what nobody else may change. */
const stored = (store, id) => JSON.stringify([store.get('productions', id), store.get('scripts', id), ...['script_sources', 'script_scenes', 'script_batches', 'script_gone', 'script_editions', 'script_backups', 'script_copies', 'script_shares', 'script_readers', 'script_stands', 'script_remarks'].map(table => store.db.prepare(`SELECT * FROM ${table} WHERE production_id=?`).all(id))]);

for (const begun of [false, true]) test(`published, the working copy stays with who writes it, and nobody notices what happens in it${begun ? ' (a script for a production that was there)' : ''}`, async t => {
  const all = play(t, { begun }), { theater, store, id, sam, shown } = all, api = await serve(t, { theater, scriptService: { ...all.service, getProductions: async () => [] } });
  const ask = async () => { const answers = {}; for (const uid of outsiders) for (const [method, path] of reads(id)) { const { status, body } = await api(uid)(method, path); answers[`${uid} ${path}`] = `${status} ${steady(body)}`; } return answers; };
  const before = await ask();
  secrets(all);
  const after = await ask();
  for (const [key, answer] of Object.entries(after)) { assert.ok(!answer.includes(secret), key); assert.equal(answer, before[key], key); }
  // Everybody reads the edition, and the editor is closed for all alike.
  for (const uid of outsiders) {
    assert.deepEqual(theater.script(uid, id).cues.filter(c => c.category === 'dialogue').map(c => c.text), ['Kalt heute.', 'Geht so.', 'Wir sinken.']);
    assert.equal(all.gets(uid), false, uid);
  }
  for (const uid of ['admin', 'alia', 'robin']) assert.throws(() => all.of(uid).read(), closed);
  assert.deepEqual([...outsiders, 'sam'].map(uid => { const p = shown(uid); return [p.scriptEdition, p.scriptClosed, p.scriptPrivate, p.scriptSecret, p.scriptLeft]; }), [...Array(3).fill([1, true, undefined, undefined, undefined]), ...Array(2).fill([1, undefined, undefined, undefined, undefined]), [1, undefined, true, undefined, undefined]]);
  // Whatever they send, it is refused, says nothing and changes nothing.
  const { seq } = sam.read().source, was = stored(store, id);
  for (const uid of outsiders) for (const [method, path, body] of writes(id, uid, seq)) {
    const answer = await api(uid)(method, path, body), what = `${uid} ${method} ${path}`;
    assert.ok([403, 404, 409].includes(answer.status), `${what}: ${answer.status}`);
    assert.ok(!steady(answer.body).includes(secret), what);
  }
  assert.equal(stored(store, id), was);
  // Neither do the log and the messages, whose list admins can see.
  assert.ok(!JSON.stringify([store.db.prepare('SELECT * FROM audit').all(), store.all('pushJobs'), store.all('emailJobs')]).includes(secret));
  assert.ok(steady(sam.read()).includes(secret), 'the author still has all of it');
});

test('every route of the editor and the story is asked above', () => {
  const routes = [...readFileSync(new URL('../src/script-routes.mjs', import.meta.url), 'utf8').matchAll(/case '([A-Z]+) ([^']*)'/g)].map(([, method, what]) => `${method} ${what}`);
  const asked = [...reads('x').map(([method, path]) => [method, path]), ...writes('x', 'x', 0)].map(([method, path]) => `${method} ${path.replace(/\?.*/, '')}`);
  assert.ok(routes.length > 15);
  for (const route of routes) { const [method, what] = route.split(' '); assert.ok(asked.some(x => [`${method} /productions/x/script/${what}`, `${method} /productions/x/story${what ? `/${what}` : ''}`].includes(x)), route); }
});

test('a wrong question gets the same answer as a right one', async t => {
  const all = play(t), { theater, id } = all, api = await serve(t, { theater });
  secrets(all);
  const told = async (method, path, body) => { const { status, body: answer } = await api('robin')(method, `/productions/${id}/script/${path}`, body); return [status, answer.code, answer.error]; };
  const same = await told('GET', 'source');
  assert.deepEqual(same.slice(0, 2), [404, 'private_script']);
  const { seq } = all.sam.read().source, edit = (batchId, op) => ({ batchId, base: 0, ops: [op] });
  // Right or wrong state, lines that are there, were there or never were, versions that exist or not.
  for (const [method, path, body] of [
    ['GET', 'changes?since=0'], ['GET', `changes?since=${seq}`], ['GET', 'changes?since=9999'], ['GET', 'editions'], ['GET', 'editions/1'], ['GET', 'editions/7'], ['GET', 'backups/1'], ['GET', 'backups/77'],
    ['POST', 'publish', { seq }], ['POST', 'publish', { seq: 0 }], ['POST', 'restore', { seq, edition: 1 }], ['POST', 'restore', { seq: 0, backup: 99 }], ['DELETE', 'draft', { seq }], ['POST', 'start', {}],
    ...['g1', 'l3', 'nie'].flatMap((line, i) => [['POST', 'ops', edit(`u${i}`, { op: 'block.update', id: line, rev: 1, set: { text: 'x' } })], ['POST', 'ops', { ...edit(`v${i}`, { op: 'block.update', id: line, rev: 1, set: { text: 'x' } }), live: true }]]),
    ['POST', 'ops', { ...edit('w', { op: 'block.delete', ids: ['l3'] }), live: true }],
  ]) assert.deepEqual(await told(method, path, body), same, `${method} ${path}`);
  // Cues they may change where they read them (script-cues.test.mjs); a line of the draft is none there.
  for (const line of ['g1', 'nie']) assert.deepEqual((await api('robin')('POST', `/productions/${id}/script/ops`, { ...edit(`x-${line}`, { op: 'block.delete', ids: [line] }), live: true })).body, { rejected: [{ index: 0, reason: 'missing', current: null }] });
});

test('co-authors write along and correct what everybody reads, but only the author publishes', t => {
  const { sam, of, share, theater, id, shown, gets } = play(t), robin = of('robin');
  share('robin', 'write', [], ['concept']);
  assert.deepEqual([gets('robin'), shown('robin').scriptPrivate, shown('robin').scriptClosed, gets('admin')], [true, true, undefined, false]);
  robin.save(line('r1', 'l1', 'Von Robin'));
  assert.deepEqual(robin.save({ op: 'block.update', id: 'l2', rev: 1, set: { text: 'Es geht.' } }, { live: true }).rejected, []);
  const read = uid => theater.script(uid, id).cues.filter(c => c.category === 'dialogue').map(c => c.text);
  assert.deepEqual(read('kim'), ['Kalt heute.', 'Es geht.', 'Wir sinken.']);
  assert.throws(() => of('admin').save({ op: 'block.update', id: 'l2', rev: 2, set: { text: 'x' } }, { base: 0, live: true }), closed);
  assert.throws(() => robin.publish('Meine'), { status: 403, code: 'not_your_story' });
  assert.equal(sam.publish('Zweite').edition, 2);
  assert.deepEqual([read('kim'), gets('admin'), gets('robin')], [['Kalt heute.', 'Von Robin', 'Es geht.', 'Wir sinken.'], false, true]);
  share('robin', 'write');
  assert.equal(gets('robin'), false, 'taken back it is closed at once');
});

test('who is seen writing is somebody who may', t => {
  const { sam, of, share, open } = play(t), here = () => sam.changes(0).editors.map(e => e.name);
  share('robin', 'write', [], ['concept']);
  of('robin').changes(0, 'l1');
  assert.deepEqual(here(), ['Robin']);
  share('robin', 'write');
  assert.deepEqual(here(), []);
  open(true); of('admin').changes(0, 'l1');
  assert.deepEqual(here().sort(), ['Alex', 'Robin']);
  open(false);
  assert.deepEqual(here(), []);
});

test('an actor and a reviewer read the scenes they have, and nothing else of what is new', t => {
  const all = play(t), { sam, share, theater, id } = all, asked = uid => JSON.stringify([theater.snapshot(uid), theater.script(uid, id), sharedStories(theater, uid, { withScenes: true }), sharedStory(theater, uid, id, { withScenes: true })]);
  sam.save({ op: 'block.update', id: 'l3', rev: 1, set: { text: 'Für euch.' } });
  share('kim', 'cast', ['s2']); share('rita', 'review', ['s2']);
  releaseScenes(theater, 'sam', id, { scenes: ['s2'] });
  secrets(all);
  for (const uid of ['kim', 'rita']) { assert.ok(asked(uid).includes('Für euch.')); assert.ok(!asked(uid).includes(secret)); assert.equal(all.gets(uid), false); }
});

// --- opening and closing it ---

test('the author opens the working copy to all who edit scripts, and closes it again', t => {
  const all = play(t), { sam, open, of, gets, theater, id, shown, store, share } = all;
  secrets(all);
  assert.deepEqual(storyShares(theater, 'sam', id).workingCopy, { open: false, published: true });
  assert.equal(open(true).workingCopy.open, true);
  assert.deepEqual(outsiders.map(gets), [true, true, true, false, false]);
  assert.deepEqual(['robin', 'sam', 'kim'].map(uid => [shown(uid).scriptClosed, shown(uid).scriptPrivate]), Array(3).fill([undefined, undefined]));
  const robin = of('robin');
  assert.ok(robin.read().source.notes.length === 1 && robin.editions().backups.length > 0);
  assert.deepEqual([robin.read().source.cards, robin.read().story.areas], [[], []], 'the story stays with the author');
  assert.equal(robin.publish('Auch das').edition, 2, 'and whoever edits it publishes, like with any other play');
  // Nobody wrote in it meanwhile: a switch that was on by mistake is off again.
  assert.equal(open(false).workingCopy.open, false);
  assert.deepEqual(outsiders.map(gets), Array(5).fill(false));
  assert.equal(open(false).workingCopy.open, false, 'again it changes nothing');
  assert.deepEqual(store.db.prepare("SELECT action FROM audit WHERE action IN ('story.open','story.close') ORDER BY id").all().map(x => x.action), ['story.open', 'story.close']);
  // With words of somebody else in it, it stays open to them.
  open(true);
  robin.save(line('r1', 'l1', 'Von Robin'));
  assert.throws(() => open(false), { status: 409, code: 'copy_in_use', message: /Robin/ });
  assert.equal(gets('robin'), true);
  share('robin', 'write', [], ['concept']);
  open(false);
  assert.deepEqual(outsiders.map(gets), [false, false, true, false, false], 'as a co-author Robin goes on');
  assert.equal(sam.read().source.blocks.some(b => b.id === 'r1'), true);
});

test('only the author opens and closes it, and only once there is an edition', t => {
  const { theater, id, share, set, open } = play(t), foreign = { status: 404, code: 'not_your_story' };
  share('robin', 'write', [], ['concept']);
  for (const uid of ['admin', 'alia', 'robin']) for (const wanted of [true, false]) assert.throws(() => openWorkingCopy(theater, uid, id, { open: wanted }), foreign, uid);
  assert.throws(() => open('ja'), { status: 400 });
  const draft = createScript(theater, 'sam', { title: 'Entwurf', requestId: 'entwurf' }).id;
  assert.throws(() => openWorkingCopy(theater, 'sam', draft, { open: true }), { status: 409, code: 'not_published' });
  assert.deepEqual(storyShares(theater, 'sam', draft).workingCopy, { open: false, published: false });
  set('sam', ['script']);
  assert.throws(() => open(true), foreign);
});

test('who would lose nothing does not keep it open, and what nobody can tell does', t => {
  const { open, of, set, theater, action, store, people, gets } = play(t);
  open(true);
  of('robin').save(line('r1', 'l1', 'Von Robin')); of('alia').save(line('a1', 'l1', 'Von Alia'));
  assert.throws(() => open(false), { message: /Alia und Robin|Robin und Alia/ });
  // Without the right it is closed to them anyway.
  set('robin', []);
  assert.throws(() => open(false), { message: /Alia/ });
  // A login that is only suspended comes back.
  action({ action: 'account.status', uid: 'alia', status: 'suspended', version: store.account('alia').version });
  assert.throws(() => open(false), { code: 'copy_in_use' });
  store.deleteAccount('alia'); theater.forgetMember(people.alia);
  open(false);
  assert.equal(gets('admin'), false);
});

test('that nobody else has written is still known when the changes are deleted, and that somebody has, too', t => {
  const { open, sam, of, store, tick } = play(t), purge = () => { tick(100 * 86400000); return purgeScriptChanges(store, '2099-01-01T00:00:00Z'); };
  open(true);
  sam.save(line('m1', 'l1', 'Meins'));
  assert.ok(purge() > 0);
  open(false); open(true);
  sam.save(line('m2', 'l1', 'Meins auch')); of('robin').save(line('r1', 'l1', 'Von Robin'));
  purge();
  assert.throws(() => open(false), { status: 409, code: 'copy_in_use' });
  createScriptTables(store);
  assert.throws(() => open(false), { status: 409, code: 'copy_in_use' });
});

// --- databases from before ---

test('what is open today stays open, what is a secret stays one, and it is decided once', async t => {
  const all = play(t, {}), { theater, store, id, of, action, gets } = all, now = () => JSON.stringify(store.db.prepare('SELECT * FROM script_copies ORDER BY production_id').all());
  const make = (uid, title) => createScript(theater, uid, { title, requestId: title }).id;
  const draft = make('sam', 'Entwurf'), robins = make('robin', 'Offen'), begun = action({ action: 'production.save', title: 'Winterstück' }).id;
  startScript(theater, 'sam', begun);
  await takeOverScript(theater, 'admin', all.productionId, all.service).catch(() => {});
  const may = (uid, play) => { try { desk(theater, uid, play).read(); return true; } catch { return false; } };
  // As a server up to 0.22 left it: there, everything that is published is open.
  store.db.exec('DROP TABLE script_copies');
  createScriptTables(store);
  assert.deepEqual([id, draft, begun, robins].map(x => may('robin', x)), [true, false, false, true]);
  assert.deepEqual([id, draft, begun].map(x => may('sam', x)), [true, true, true]);
  const decided = now();
  createScriptTables(store); createScriptTables(store);
  assert.equal(now(), decided);
  // The drafts stay closed when they are published, the others open.
  for (const [play, open] of [[draft, false], [begun, false], [robins, true]]) {
    const who = desk(theater, play === robins ? 'robin' : 'sam', play);
    who.save([{ op: 'scene.insert', id: 's1', after: null, number: '1', title: 'Eins' }]); who.publish('Erste');
    createScriptTables(store);
    assert.equal(may('admin', play), open);
  }
  // Its author can close it, as nobody else has written in it.
  openWorkingCopy(theater, 'sam', id, { open: false });
  createScriptTables(store);
  assert.deepEqual([gets('robin'), gets('sam')], [false, true]);
  assert.throws(() => of('robin').save(line('x', 'l1', 'x'), { base: 0 }), closed);
});

test('a script begun anew by a server from before is another one', t => {
  const { theater, store, action, tick } = play(t), { id } = action({ action: 'production.save', title: 'Winterstück' });
  startScript(theater, 'sam', id);
  // Deleted there and begun again by somebody who is no author.
  for (const table of ['script_sources', 'script_stories', 'script_secrets']) store.db.prepare(`DELETE FROM ${table} WHERE production_id=?`).run(id);
  const { scriptSource: _, ...rest } = store.get('productions', id);
  store.put('productions', id, rest); tick(1000);
  const kept = store.db.prepare('SELECT * FROM script_copies WHERE production_id=?').get(id);
  startScript(theater, 'robin', id);
  store.db.prepare('UPDATE script_copies SET private=1, since=NULL, begun=? WHERE production_id=?').run(kept.begun, id);
  createScriptTables(store);
  assert.equal(desk(theater, 'admin', id).read().source.seq, 0);
});

const begin = (all, uid, title, fresh) => { if (fresh) return createScript(all.theater, uid, { title, requestId: title }).id; const { id } = all.action({ action: 'production.save', title }); startScript(all.theater, uid, id); return id; };
const page = { op: 'card.insert', id: 'c', kind: 'page', title: secret }, eins = { op: 'scene.insert', id: 's1', after: null, number: '1', title: 'Eins' };

for (const fresh of [true, false]) test(`a ${fresh ? 'draft' : 'script'} somebody else began stays theirs, too, when an author writes the first card`, t => {
  const all = play(t), { theater, store } = all;
  for (const [title, write] of [['Leer', () => {}], ['Geschrieben', robin => robin.save([eins, line('r1', null, 'Von Robin', { kind: 'direction', roles: [] })])], ['Verlauf weg', robin => { robin.save([eins]); store.db.exec('DELETE FROM script_batches'); }]]) {
    const id = begin(all, 'robin', title, fresh), robin = desk(theater, 'robin', id), sam = desk(theater, 'sam', id);
    write(robin);
    sam.save(page);
    const check = () => {
      assert.deepEqual([sam.read().story.owner, storyShares(theater, 'sam', id).workingCopy], [true, { open: true, published: false }], title);
      for (const uid of ['robin', 'admin', 'alia']) assert.deepEqual([desk(theater, uid, id).read().source.cards, desk(theater, uid, id).read().canDelete], [[], uid !== 'alia'], `${title} ${uid}`);
      assert.deepEqual([sam.read().canDelete, theater.snapshot('robin').productions.find(p => p.id === id).scriptSecret], [false, undefined], title);
      assert.ok(!steady([robin.read(), robin.changes(0), theater.snapshot('robin')]).includes(secret), title);
    };
    check(); createScriptTables(store); check();
    assert.throws(() => deleteScriptDraft(theater, 'sam', id, { seq: sam.read().source.seq }), { status: 403 });
    if (title === 'Leer') { assert.deepEqual(deleteScriptDraft(theater, 'robin', id, { seq: robin.read().source.seq }), { ok: true }); continue; }
    assert.equal(robin.publish('Erste').edition, 1);
    // Whoever began it is not shut out later, either.
    assert.throws(() => openWorkingCopy(theater, 'sam', id, { open: false }), { code: 'copy_in_use' });
  }
});

test('an update opens a draft again for whoever its first card had shut out, and no other', t => {
  const all = play(t), { theater, store, people, tick } = all, may = (uid, id) => { try { desk(theater, uid, id).read(); return true; } catch { return false; } };
  const wrote = (uid, id) => { store.db.prepare('UPDATE script_copies SET private=0 WHERE production_id=?').run(id); desk(theater, uid, id).save(line(`von-${uid}`, null, 'Von außen')); };
  const share = (id, mode, areas = []) => shareStory(theater, 'sam', id, { people: [{ personId: people.robin, mode, scenes: [], areas }] });
  const ids = {};
  for (const fresh of [true, false]) {
    const name = x => `${x} ${fresh}`, make = (x, uid = 'sam') => { const id = ids[name(x)] = begin(all, uid, name(x), fresh); desk(theater, uid, id).save(eins); return id; };
    // Up to 0.22 the first card of an author made each of these secret.
    for (const x of ['robins', 'gelöscht']) { const id = make(x, 'robin'); tick(1000); desk(theater, 'sam', id).save(page); }
    desk(theater, 'sam', ids[name('gelöscht')]).save({ op: 'card.delete', id: 'c' });
    make('allein');
    const co = make('mit Co-Autor'); share(co, 'write', ['concept']); desk(theater, 'robin', co).save(line('r', null, 'Von Robin'));
    const was = make('mit früherem Co-Autor'); share(was, 'write', ['concept']); desk(theater, 'robin', was).save(line('r', null, 'Von Robin')); share(was, 'write');
    // Written in while an older server, which showed it to all, had taken over again.
    wrote('robin', make('Rückfall'));
  }
  for (const id of Object.values(ids)) store.db.prepare('INSERT INTO script_secrets VALUES(?) ON CONFLICT DO NOTHING').run(id);
  store.db.exec('DROP TABLE script_copies');
  for (let i = 0; i < 2; i++) {
    createScriptTables(store);
    const seen = Object.fromEntries(Object.entries(ids).map(([x, id]) => [x, ['sam', 'robin', 'admin'].map(uid => may(uid, id))]));
    for (const fresh of [true, false]) assert.deepEqual(['robins', 'gelöscht', 'Rückfall', 'allein', 'mit Co-Autor', 'mit früherem Co-Autor'].map(x => seen[`${x} ${fresh}`]), [...Array(3).fill([true, true, true]), [true, false, false], [true, true, false], [true, false, false]]);
    for (const [x, id] of Object.entries(ids)) if (may('admin', id)) assert.ok(!steady(desk(theater, 'admin', id).read()).includes(secret), x);
  }
});

test('a private draft is no other than one that does not exist, wherever others name a play', async t => {
  const all = play(t), { theater, set, people } = all, { id } = createScript(theater, 'sam', { title: secret, requestId: 'geheim' }), { id: open } = createScript(theater, 'robin', { title: 'Offen', requestId: 'offen' });
  desk(theater, 'sam', id).save(eins);
  set('robin', ['script', 'events']);
  const time = { startsAt: '2027-01-05T18:00:00.000Z', endsAt: '2027-01-05T20:00:00.000Z' }, api = await serve(t, { theater });
  const asks = {
    event: x => ['robin', { action: 'event.save', title: 'P', productionId: x, ...time }], scenes: x => ['robin', { action: 'event.save', title: 'P', productionId: x, sceneIds: ['s1'], ...time }], group: x => ['robin', { action: 'event.save', title: 'P', productionIds: [x], ...time }],
    message: x => ['admin', { action: 'message.send', title: 'P', body: 'x', audience: 'selected', productionIds: [x] }], poll: x => ['admin', { action: 'poll.save', question: 'P', options: ['a', 'b'], productionIds: [x] }], cast: x => ['admin', { action: 'production.cast', id: x, changes: [{ kind: 'member', personId: people.kim }] }],
  };
  let n = 0;
  const told = (ask, x) => { const [uid, body] = asks[ask](x); try { theater.action(uid, body, `nenn-${++n}`); return 'ging'; } catch (e) { return [e.status, e.code, e.message]; } };
  for (const ask of Object.keys(asks)) {
    const answer = told(ask, id);
    assert.deepEqual(answer, told(ask, 'gibt-es-nicht'), ask);
    assert.ok([400, 404].includes(answer[0]), `${ask}: ${answer}`);
  }
  assert.equal(told('event', open)[1], 'script_draft', 'who knows of a draft is told why');
  const gallery = async productionId => { const { status, body } = await api('admin')('POST', '/galleries', { title: 'Fotos', productionId, date: '2027-01-05' }); return [status, body.code, body.error]; };
  assert.deepEqual(await gallery(id), await gallery('gibt-es-nicht'));
});

// --- when the author is gone ---

test('without its author a published play goes on from the edition, and nothing else opens', async t => {
  for (const [name, leave] of Object.entries({
    right: ({ set }) => set('sam', ['script']),
    login: ({ theater, store }) => theater.deleteAccount('admin', 'sam', store.account('sam').version),
    person: ({ action, store, people }) => action({ action: 'member.save', id: people.sam, name: 'Sam', active: false, version: store.get('members', people.sam).version }),
  })) {
    const all = play(t), { theater, store, id, sam, of, shown, gets } = all, api = await serve(t, { theater });
    secrets(all);
    assert.throws(() => reopenScript(theater, 'admin', id), closed, 'not as long as the author is there');
    assert.equal(shown('admin').scriptLeft, undefined);
    await leave(all);
    assert.deepEqual([shown('admin').scriptLeft, shown('robin').scriptLeft, gets('admin'), gets('robin')], [true, undefined, false, false], name);
    for (const uid of ['robin', 'alia', 'kim']) assert.equal((await api(uid)('POST', `/productions/${id}/script/reopen`, {})).status, 403);
    const read = JSON.stringify(theater.script('kim', id).cues);
    assert.deepEqual([(await api('admin')('POST', `/productions/${id}/script/reopen`, {})).body, reopenScript(theater, 'admin', id)], [{ ok: true }, { ok: true }], 'twice is once');
    assert.deepEqual([gets('admin'), gets('robin'), gets('kim'), shown('admin').scriptLeft], [true, true, false, undefined], name);
    // It is the edition, and whatever they ask, nothing of the rest shows.
    const { source, published } = of('robin').read();
    assert.deepEqual([source.blocks.map(b => b.text), source.scenes.map(x => x.title), source.roles.map(r => r.name), source.notes, source.cards, published.seq], [['Kalt heute.', 'Geht so.', 'Wir sinken.'], ['Am Ufer', 'Im Boot'], ['Mia', 'Tom'], [], [], source.seq], name);
    const search = async () => { for (const uid of outsiders) for (const [method, path] of [...reads(id), ...Array.from({ length: 6 }, (_, i) => ['GET', `/productions/${id}/script/backups/${i}`]), ...Array.from({ length: source.seq + 1 }, (_, i) => ['GET', `/productions/${id}/script/changes?since=${i}`])]) { const { body } = await api(uid)(method, path); assert.ok(!steady(body).includes(secret), `${name} ${uid} ${path}`); } };
    await search();
    assert.deepEqual(of('robin').editions().backups, []);
    for (const { id: backup } of store.db.prepare('SELECT id FROM script_backups WHERE production_id=?').all(id)) assert.throws(() => of('robin').restore({ backup }), { status: 404 });
    // Not even under the ids of what is gone.
    const back = [line('g1', null, 'Geraten'), { op: 'role.insert', id: 'geist', name: 'Neu' }, { op: 'scene.insert', id: 's3', after: null, number: '9' }];
    assert.ok(!steady(of('robin').save(back)).includes(secret));
    assert.ok(!steady(of('robin').save({ op: 'block.update', id: 'l1', rev: 1, set: { text: 'Warm heute.' } }, { live: true })).includes(secret));
    of('robin').publish('Zweite');
    await search();
    assert.ok(!JSON.stringify(theater.script('kim', id)).includes(secret));
    assert.notEqual(JSON.stringify(theater.script('kim', id).cues), read);
    if (name !== 'right') continue;
    // The right comes back, and with it all the author had: to look at, and to go on with.
    all.set('sam', ['author']);
    assert.equal(sam.read().source.cards.length, 1);
    const [mine] = sam.editions().backups;
    assert.deepEqual([mine.sealed, sam.editions().backups.length > 1], [true, true]);
    assert.ok(steady(await api('sam')('GET', `/productions/${id}/script/backups/${mine.backup}`)).includes(`${secret} noch einer`));
    await search();
    sam.restore({ backup: mine.backup });
    const now = sam.read().source;
    assert.deepEqual([now.blocks.some(b => b.id === 'g3'), now.scenes.find(x => x.id === 's4').parked, now.notes.map(n => n.text)], [true, true, [`${secret} Randnotiz`]]);
  }
});

test('the right taken away and given back changes nothing, unless somebody went on meanwhile', t => {
  const all = play(t), { sam, set, gets, store, id, share } = all, copy = () => JSON.stringify([store.db.prepare('SELECT head FROM script_sources WHERE production_id=?').get(id), store.db.prepare('SELECT * FROM script_scenes WHERE production_id=?').all(id), store.db.prepare('SELECT * FROM script_copies WHERE production_id=?').get(id)]);
  secrets(all);
  share('robin', 'write', [], ['concept']);
  const before = copy();
  set('sam', []);
  assert.deepEqual([gets('sam'), gets('admin'), gets('robin')], [false, false, true], 'co-authors go on');
  set('sam', ['author']);
  assert.deepEqual([copy(), gets('sam'), gets('admin')], [before, true, false]);
  assert.ok(steady(sam.read()).includes(secret));
});

test('a draft nobody published stays closed when its author is gone', t => {
  const { theater, set } = play(t), id = createScript(theater, 'sam', { title: secret, requestId: 'nie' }).id;
  set('sam', []);
  assert.throws(() => reopenScript(theater, 'admin', id), { status: 404 });
  assert.ok(!JSON.stringify(theater.snapshot('admin')).includes(secret));
});

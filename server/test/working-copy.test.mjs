import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createScript, createScriptTables, deleteScriptDraft, reopenScript, startScript, takeOverScript } from '../src/script-source.mjs';
import { openCopy, shareStory, sharedStories, sharedStory, storyShares } from '../src/story-access.mjs';
import { author, desk, serve, writers } from './script-fixture.mjs';

// Who gets at the working copy of a play that is published (docs/story-writer.md, „Wer was sieht“).
// Sam is the author, Alia another one, Robin may edit scripts, `admin` is an admin, Rita reviews
// and Kim is a member like any other.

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
    ...all, id, sam, of, set, open: () => openCopy(store, id),
    share: (scenes, reviewers = [], rest) => shareStory(theater, 'sam', id, { scenes: Object.entries(scenes).map(([scene, readers]) => ({ id: scene, readers })), reviewers: reviewers.map(who => ({ id: people[who], reviews: true })), ...rest }),
    shown: uid => theater.snapshot(uid).productions.find(p => p.id === id),
    /** Whether somebody gets at the working copy. */
    gets: uid => { try { of(uid).read(); return true; } catch (e) { assert.ok([403, 404].includes(e.status)); return false; } },
  };
}
/** Everything somebody can write into a script without publishing it. */
function secrets({ sam }) {
  const { rejected } = sam.save([
    { op: 'block.update', id: 'l1', rev: 1, set: { text: `${secret} statt Wetter` } }, { op: 'scene.update', id: 's1', rev: 1, set: { title: `${secret} am Ufer`, summary: `${secret} Plan`, setting: `${secret} Ort`, draft: `mia: ${secret} frei geschrieben` } },
    { op: 'role.insert', id: 'geist', name: `${secret} Geist`, description: `${secret} Vater` }, { op: 'role.update', id: 'tom', rev: 1, set: { name: `${secret} Tom` } },
    { op: 'scene.insert', id: 's3', after: 's2', number: '3', title: `${secret} Szene` }, line('g1', null, `${secret} Satz`, { sceneId: 's3', roles: ['geist'] }),
    { op: 'scene.insert', id: 's4', after: 's3', number: '', title: `${secret} Ablage`, parked: true, draft: `${secret} abgelegt` }, line('g2', null, `${secret} gestrichen`, { sceneId: 's4', kind: 'direction', roles: [] }),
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
  ...['script', 'comments', 'focus', 'story', 'story?scenes=1', 'story/shares', 'story/remarks', 'script/source', 'script/changes?since=0', 'script/changes?since=2&editing=l1', 'script/changes?since=99', 'script/editions', 'script/editions/1', 'script/editions/2', 'script/backups/1', 'script/backups/2', `script/structure/${'a'.repeat(32)}`, 'script/ai', 'script/ai/last?action=logic', 'script/ai/last?action=proofread&sceneId=s1', `script/ai/jobs/${'a'.repeat(32)}`].map(path => ['GET', `/productions/${id}/${path}`]),
];
const writes = (id, uid, seq) => [
  ['POST', 'script/start', {}], ['PUT', 'script/title', { title: 'Meiner', version: 1 }], ['DELETE', 'script/draft', { seq }], ['POST', 'script/publish', { seq, note: 'x' }], ['POST', 'script/publishscenes', { seq, sceneIds: ['s1'], note: 'x' }], ['POST', 'script/restore', { edition: 1, seq }], ['POST', 'script/restore', { backup: 1, seq }], ['POST', 'script/takeover', {}], ['POST', 'script/reopen', {}], ['POST', 'script/structure', { sceneId: 's1', text: 'mia: Von außen' }], ['DELETE', `script/structure/${'a'.repeat(32)}`], ['POST', 'script/ai', { action: 'logic', seq }], ['DELETE', `script/ai/jobs/${'a'.repeat(32)}`],
  ['POST', 'script/ops', { batchId: `a-${uid}`, base: 0, ops: [line(`x-${uid}`, 'l1', 'Von außen')] }], ['POST', 'script/ops', { batchId: `b-${uid}`, base: seq, ops: [{ op: 'block.update', id: 'l2', rev: 1, set: { text: 'Von außen' } }], live: true }],
  ['POST', 'script/ops', { batchId: `c-${uid}`, base: seq, ops: [{ op: 'note.insert', id: `n-${uid}`, on: 'block', target: 'l1', text: 'Von außen' }, { op: 'block.delete', ids: ['g1'] }] }],
  ['PUT', 'story/shares', { scenes: [{ id: 's1', readers: 'all' }] }], ['PUT', 'story/shares', { personId: 1, areas: ['concept'], writes: true }], ['POST', 'story/remarks', { id: `r-${uid}`, sceneId: 's1', blockId: 'l1', text: 'Von außen' }], ['DELETE', 'story/remarks/r1'], ['PUT', 'story/remarks/r1/done', { done: true }],
].map(([method, path, body]) => [method, `/productions/${id}/${path}`, body]);
/** The tables of the script and the production: what nobody else may change. */
const stored = (store, id) => JSON.stringify([store.get('productions', id), store.get('scripts', id), ...['script_sources', 'script_scenes', 'script_batches', 'script_gone', 'script_editions', 'script_backups', 'script_copies', 'script_shown', 'script_reviewers', 'script_stands', 'script_remarks', 'script_ai_runs'].map(table => store.db.prepare(`SELECT * FROM ${table} WHERE production_id=?`).all(id))]);

for (const begun of [false, true]) test(`published, the working copy stays with its author, and nobody notices what happens in it${begun ? ' (a script for a production that was there)' : ''}`, async t => {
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
  assert.ok(routes.length > 12);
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
    ['POST', 'publish', { seq }], ['POST', 'publish', { seq: 0 }], ['POST', 'publishscenes', { seq, sceneIds: ['s1'] }], ['POST', 'publishscenes', { seq: 0, sceneIds: ['nie'] }], ['POST', 'restore', { seq, edition: 1 }], ['POST', 'restore', { seq: 0, backup: 99 }], ['DELETE', 'draft', { seq }], ['POST', 'start', {}],
    ...['g1', 'l3', 'nie'].flatMap((line, i) => [['POST', 'ops', edit(`u${i}`, { op: 'block.update', id: line, rev: 1, set: { text: 'x' } })], ['POST', 'ops', { ...edit(`v${i}`, { op: 'block.update', id: line, rev: 1, set: { text: 'x' } }), live: true }]]),
    ['POST', 'structure', { sceneId: 's1', text: 'mia: Kalt.' }], ['POST', 'structure', { sceneId: 'nie', text: '' }], ['GET', `structure/${'a'.repeat(32)}`], ['DELETE', `structure/${'a'.repeat(32)}`],
    ['GET', 'ai'], ['GET', 'ai/last?action=logic'], ['GET', 'ai/last?action=unsinn'], ['POST', 'ai', { action: 'logic', seq }], ['POST', 'ai', { action: 'unsinn', seq: 999 }], ['GET', `ai/jobs/${'a'.repeat(32)}`], ['DELETE', `ai/jobs/${'a'.repeat(32)}`],
    ['POST', 'ops', { ...edit('w', { op: 'block.delete', ids: ['l3'] }), live: true }],
  ]) assert.deepEqual(await told(method, path, body), same, `${method} ${path}`);
  // Cues they may change where they read them (script-cues.test.mjs); a line of the draft is none there.
  for (const line of ['g1', 'nie']) assert.deepEqual((await api('robin')('POST', `/productions/${id}/script/ops`, { ...edit(`x-${line}`, { op: 'block.delete', ids: [line] }), live: true })).body, { rejected: [{ index: 0, reason: 'missing', current: null }] });
});

test('only the author writes, corrects and publishes', t => {
  const { sam, of, share, theater, id, shown, gets } = play(t);
  share({ s1: 'all' }, ['robin']);
  assert.deepEqual([shown('sam').scriptPrivate, ...outsiders.map(gets)], [true, ...Array(5).fill(false)]);
  assert.deepEqual(sam.save({ op: 'block.update', id: 'l2', rev: 1, set: { text: 'Es geht.' } }, { live: true }).rejected, []);
  const read = uid => theater.script(uid, id).cues.filter(c => c.category === 'dialogue').map(c => c.text);
  assert.deepEqual(read('kim'), ['Kalt heute.', 'Es geht.', 'Wir sinken.']);
  for (const uid of ['robin', 'admin', 'alia']) {
    assert.throws(() => of(uid).save({ op: 'block.update', id: 'l2', rev: 2, set: { text: 'x' } }, { base: 0, live: true }), closed);
    assert.throws(() => of(uid).publish('Meine', sam.read().source.seq), closed);
  }
  sam.save(line('m1', 'l1', 'Noch eine.'));
  assert.equal(sam.publish('Zweite').edition, 2);
  assert.equal(gets('admin'), false);
});

test('who is seen writing is somebody who may', t => {
  const { sam, of, open, set } = play(t), here = () => sam.changes(0).editors.map(e => e.name);
  open(); of('admin').changes(0, 'l1'); of('robin').changes(0, 'l1');
  assert.deepEqual(here().sort(), ['Alex', 'Robin']);
  set('robin', []);
  assert.deepEqual(here(), ['Alex']);
});

test('reviewers and the ensemble read the scenes they have, and nothing else of what is new', async t => {
  const all = play(t), { sam, share, theater, id, set } = all, api = await serve(t, { theater });
  const asked = uid => JSON.stringify([theater.snapshot(uid), theater.script(uid, id), sharedStories(theater, uid), sharedStory(theater, uid, id)]);
  sam.save({ op: 'block.update', id: 'l3', rev: 1, set: { text: 'Für euch.' } });
  sam.save({ op: 'block.update', id: 'l2', rev: 1, set: { text: 'Für Rita.' } });
  share({ s1: 'review', s2: 'all' }, ['rita']);
  secrets(all);
  for (const uid of outsiders) { assert.ok(asked(uid).includes('Für euch.')); assert.equal(asked(uid).includes('Für Rita.'), uid === 'rita', uid); assert.ok(!asked(uid).includes(secret)); assert.equal(all.gets(uid), false); }
  // Changing cues of the edition tells a reviewer of the crew nothing about the rest either.
  set('rita', ['cues']);
  const send = async (batchId, op) => (await api('rita')('POST', `/productions/${id}/script/ops`, { batchId, base: 0, ops: [op], live: true })).body;
  assert.deepEqual(await send('r1', line('neu', 'l1', 'Licht aus', { kind: 'lighting', roles: [] })), { rejected: [] });
  const tries = known => [{ op: 'block.delete', ids: [known] }, { op: 'block.update', id: known, rev: 1, set: { text: 'x' }, was: { text: '' } }], answers = [];
  for (const known of ['nie', 'g1', 'g2']) answers.push(await Promise.all(tries(known).map(op => send(`r-${known}-${op.op}`, op))));
  assert.deepEqual(answers, Array(3).fill(answers[0]));
});

// --- databases from before ---

test('what is open today stays open, what is a secret stays one, and it is decided once', async t => {
  const all = play(t, {}), { theater, store, id, action } = all, now = () => JSON.stringify(store.db.prepare('SELECT * FROM script_copies ORDER BY production_id').all());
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
  store.db.prepare('UPDATE script_copies SET private=1, begun=? WHERE production_id=?').run(kept.begun, id);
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
      assert.equal(sam.read().story.owner, true, title);
      for (const uid of ['robin', 'admin', 'alia']) assert.deepEqual([desk(theater, uid, id).read().source.cards, desk(theater, uid, id).read().canDelete], [[], uid !== 'alia'], `${title} ${uid}`);
      assert.deepEqual([sam.read().canDelete, theater.snapshot('robin').productions.find(p => p.id === id).scriptSecret], [false, undefined], title);
      assert.ok(!steady([robin.read(), robin.changes(0), theater.snapshot('robin')]).includes(secret), title);
    };
    check(); createScriptTables(store); check();
    assert.throws(() => deleteScriptDraft(theater, 'sam', id, { seq: sam.read().source.seq }), { status: 403 });
    if (title === 'Leer') { assert.deepEqual(deleteScriptDraft(theater, 'robin', id, { seq: robin.read().source.seq }), { ok: true }); continue; }
    assert.equal(robin.publish('Erste').edition, 1);
    // Whoever began it is not shut out later, either.
    createScriptTables(store);
    assert.equal(robin.read().published.edition, 1);
  }
});

test('an update opens a draft again for whoever its first card had shut out, and no other', t => {
  const all = play(t), { theater, store, people, tick } = all, may = (uid, id) => { try { desk(theater, uid, id).read(); return true; } catch { return false; } };
  const wrote = (uid, id) => { store.db.prepare('UPDATE script_copies SET private=0 WHERE production_id=?').run(id); desk(theater, uid, id).save(line(`von-${uid}`, null, 'Von außen')); };
  // Those let others write along (`writes`), and said so in the log.
  store.db.exec('CREATE TABLE script_shares(production_id TEXT, uid TEXT, areas TEXT, writes INTEGER, at TEXT)');
  const coauthor = (id, now) => { tick(1000); wrote('robin', id); store.audit('sam', 'story.share', id); if (now) store.db.prepare('INSERT INTO script_shares VALUES(?,?,?,1,?)').run(id, 'robin', '["concept"]', new Date(+theater.clock()).toISOString()); };
  const ids = {};
  for (const fresh of [true, false]) {
    const name = x => `${x} ${fresh}`, make = (x, uid = 'sam') => { const id = ids[name(x)] = begin(all, uid, name(x), fresh); desk(theater, uid, id).save(eins); return id; };
    // Up to 0.22 the first card of an author made each of these secret.
    for (const x of ['robins', 'gelöscht']) { const id = make(x, 'robin'); tick(1000); desk(theater, 'sam', id).save(page); }
    desk(theater, 'sam', ids[name('gelöscht')]).save({ op: 'card.delete', id: 'c' });
    make('allein');
    coauthor(make('mit Co-Autor'), true); coauthor(make('mit früherem Co-Autor'), false);
    // Written in while an older server, which showed it to all, had taken over again.
    wrote('robin', make('Rückfall'));
  }
  for (const id of Object.values(ids)) store.db.prepare('INSERT INTO script_secrets VALUES(?) ON CONFLICT DO NOTHING').run(id);
  store.db.exec('DROP TABLE script_copies');
  for (let i = 0; i < 2; i++) {
    createScriptTables(store);
    const seen = Object.fromEntries(Object.entries(ids).map(([x, id]) => [x, ['sam', 'robin', 'admin'].map(uid => may(uid, id))]));
    for (const fresh of [true, false]) assert.deepEqual(['robins', 'gelöscht', 'Rückfall', 'allein', 'mit Co-Autor', 'mit früherem Co-Autor'].map(x => seen[`${x} ${fresh}`]), [...Array(3).fill([true, true, true]), ...Array(3).fill([true, false, false])]);
    // Who wrote along until now reviews from now on.
    for (const [x, id] of Object.entries(ids)) assert.deepEqual(storyShares(theater, 'sam', id).reviewers.map(r => r.id), x.startsWith('mit Co-Autor') ? [people.robin] : [], x);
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
  const all = play(t), { sam, set, gets, store, id } = all, copy = () => JSON.stringify([store.db.prepare('SELECT head FROM script_sources WHERE production_id=?').get(id), store.db.prepare('SELECT * FROM script_scenes WHERE production_id=?').all(id), store.db.prepare('SELECT * FROM script_copies WHERE production_id=?').get(id)]);
  secrets(all);
  const before = copy();
  set('sam', []);
  assert.deepEqual([gets('sam'), gets('admin'), gets('robin')], [false, false, false]);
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

import test from 'node:test';
import assert from 'node:assert/strict';
import { createPasswordResetLink } from '../src/password-reset.mjs';
import { createScript, createScriptTables, deleteScriptDraft, purgeScriptChanges, renameScript, startScript, takeOverScript } from '../src/script-source.mjs';
import { assignStories, openWorkingCopy, shareStory, sharedStories, sharedStory, storyAreas, storyShares } from '../src/story-access.mjs';
import { toScriptDocument } from '../src/mobile-scripts.mjs';
import { author, desk, plainTable, serve, writers } from './script-fixture.mjs';

// Whose a story is and who else sees any of it (docs/story-writer.md). Sam is the author, Robin may
// edit scripts, Kim is a member like any other, and `admin` is an admin.

const secret = 'Der Gärtner ist der Vater';
const card = (id, kind, fields = {}) => ({ op: 'card.insert', id, kind, title: secret, ...fields });
const change = (id, rev, set) => ({ op: 'card.update', id, rev, set });
const cards = people => [
  card('concept', 'concept'), card('p', 'page'), card('f', 'figure', { role: 'mia', want: 'Weg hier', people: [String(people.kim)], guest: 'Noras Schwester' }), card('r', 'relation', { links: ['card:f', 'role:tom'] }),
  card('scene:s1', 'scene', { goal: 'Bleiben' }), card('st', 'strand'), card('b', 'beat', { strand: 'st', scene: 's2' }), card('a', 'act', { scene: 's1' }), card('e', 'event', { when: 'Gestern' }),
];
let plays = 0;
/** A play everybody knows (`published`) or a draft, with a story of Sam's in it. */
function story(t, { published = true, push = false } = {}) {
  const all = writers(t), { theater, people } = all;
  theater.pushEnabled = push;
  if (!published) author(all, 'sam');
  const { id } = createScript(theater, 'sam', { title: 'Am See', requestId: `access-${++plays}` }), sam = desk(theater, 'sam', id);
  sam.save([{ op: 'role.insert', id: 'mia', name: 'Mia' }, { op: 'role.insert', id: 'tom', name: 'Tom' }, { op: 'scene.insert', id: 's1', after: null, number: '1', title: 'Am Ufer' }, { op: 'scene.insert', id: 's2', after: 's1', number: '2' }, { op: 'block.insert', id: 'l1', sceneId: 's1', after: null, kind: 'dialogue', roles: ['mia'], text: 'Kalt heute.' }]);
  if (published) { sam.publish('Erste'); author(all, 'sam'); }
  sam.save(cards(people));
  const share = (who, areas, writes = false) => shareStory(theater, 'sam', id, { personId: people[who], areas, writes });
  return { ...all, id, sam, robin: desk(theater, 'robin', id), admin: desk(theater, 'admin', id), share, kinds: d => d.read().source.cards.map(c => c.kind) };
}
const secretIn = value => JSON.stringify(value).includes(secret);

test('nobody but the author sees anything of a story, and an admin is nobody', async t => {
  const { sam, robin, admin, theater, store, id, kinds } = story(t), api = await serve(t, { theater });
  assert.equal(kinds(sam).length, 9);
  assert.deepEqual(sam.read().story, { owner: true, writes: true, areas: [...storyAreas] });
  for (const [uid, other] of [['robin', robin], ['admin', admin]]) {
    assert.deepEqual([kinds(other), other.read().story], [[], { owner: false, writes: false, areas: [] }]);
    // The script itself is there as before, and of the changes only that there were some.
    assert.equal(other.read().source.blocks.length, 1);
    const all = other.changes(0).batches;
    assert.deepEqual([all.length, all.at(-1).ops], [sam.read().source.seq, []]);
    // Whatever they ask for.
    for (const path of ['script/source', 'script/changes?since=0', 'script/editions', 'script/editions/1', 'story', 'story/shares']) assert.ok(!secretIn((await api(uid)('GET', `/productions/${id}/${path}`)).body), `${uid} ${path}`);
    for (const path of ['/snapshot', '/stories']) assert.ok(!secretIn((await api(uid)('GET', path)).body), path);
    assert.deepEqual([(await api(uid)('GET', `/productions/${id}/story`)).status, (await api(uid)('GET', `/productions/${id}/story/shares`)).status], [404, 404]);
  }
  for (const path of ['accounts', 'push', 'email', 'feedback']) assert.ok(!secretIn((await api('admin')('GET', `/admin/${path}`)).body), path);
  assert.deepEqual([(await api('kim')('GET', `/productions/${id}/script/source`)).status, (await api('kim')('GET', `/productions/${id}/story`)).status], [403, 404]);
  assert.ok(!secretIn([store.all('pushJobs'), store.db.prepare('SELECT * FROM audit').all()]));
});

test('nobody writes into it either, and a refusal gives nothing away', t => {
  const { sam, admin, kinds } = story(t), before = JSON.stringify(sam.read().source.cards);
  const sent = [change('p', 1, { text: 'x' }), change('nie', 1, { text: 'x' }), { op: 'card.delete', id: 'p' }, card('p', 'page', { title: 'Raten' }), card('neu', 'page'), { op: 'scene.update', id: 's1', rev: 1, set: { summary: 'Am Ufer' } }];
  const { rejected, batches } = admin.save(sent, { batchId: 'raten' });
  assert.deepEqual(rejected, [0, 1, 2, 3, 4].map(index => ({ index, reason: 'missing', current: null })), 'a card that is there looks like one that is not');
  assert.deepEqual(batches.at(-1).ops.map(op => op.op), ['scene.update'], 'the rest of the batch counts');
  assert.deepEqual(admin.save(sent, { batchId: 'raten' }).rejected, rejected);
  assert.equal(JSON.stringify(sam.read().source.cards), before);
  // What the script does to the story by itself is nobody's business.
  const merged = admin.save({ op: 'role.merge', from: 'tom', into: 'mia' });
  assert.deepEqual(merged.batches.at(-1).ops.map(op => op.op), ['role.merge']);
  assert.deepEqual(sam.read().source.cards.find(c => c.id === 'r').links, ['card:f', 'role:mia']);
  assert.deepEqual(kinds(admin), []);
});

test('an admin who becomes an author has stories of their own, not those of others', t => {
  const all = story(t), { admin, sam, theater, store, action, kinds, id } = all;
  author(all, 'admin');
  assert.ok(theater.snapshot('admin').user.permissions.includes('author'));
  assert.deepEqual([kinds(admin), admin.read().story.areas], [[], []]);
  assert.deepEqual(admin.save(card('meins', 'page')).rejected.map(x => x.reason), ['missing']);
  assert.throws(() => shareStory(theater, 'admin', id, { personId: all.people.admin, areas: ['concept'], writes: false }), { status: 404 });
  const own = desk(theater, 'admin', createScript(theater, 'admin', { title: 'Meins', requestId: 'admin-eigenes' }).id);
  own.save(card('meins', 'page'));
  assert.deepEqual([kinds(own).length, own.read().story.owner], [1, true]);
  assert.throws(() => desk(theater, 'sam', own.id).read(), { status: 404 }, 'and the author does not see that draft');
  // Without the role the author stands before a closed door like all others, and with it all is back.
  const set = permissions => action({ action: 'account.permissions', uid: 'sam', permissions, known: ['events', 'script', 'author'], version: store.account('sam').version });
  const { seq } = sam.read().source;
  set(['script']);
  assert.deepEqual([kinds(sam), sam.changes(seq).reset], [[], true]);
  set(['author']);
  assert.deepEqual([kinds(sam).length, sam.changes(seq).reset], [9, true]);
});

test('the author shares single areas to read', t => {
  const { sam, robin, theater, people, id, share, store } = story(t, { push: true }), read = uid => sharedStory(theater, uid, id), ids = uid => read(uid).cards.map(c => c.id);
  assert.deepEqual(share('kim', ['figures', 'notebook']).shares, [{ id: people.kim, name: 'Kim', mode: 'review', areas: ['notebook', 'figures'], writes: false, scenes: [] }]);
  assert.deepEqual(sharedStories(theater, 'kim').stories, [{ productionId: id, title: 'Am See', subtitle: '', by: { id: people.sam, name: 'Sam' }, owner: false, writes: false, areas: ['notebook', 'figures'] }]);
  assert.deepEqual(ids('kim'), ['p', 'f']);
  // Who is wished for is an area of its own, and only names somebody needs come along.
  assert.deepEqual([read('kim').cards[1], read('kim').roles, read('kim').scenes, read('kim').people], [{ id: 'f', kind: 'figure', title: secret, role: 'mia', want: 'Weg hier', rev: 1 }, [{ id: 'mia', name: 'Mia' }], [], []]);
  share('kim', ['figures', 'wishes', 'scenes']);
  assert.deepEqual([read('kim').cards[0].people, read('kim').people, read('kim').scenes, ids('kim')], [[String(people.kim)], [{ id: people.kim, name: 'Kim' }], [{ id: 's1', number: '1', title: 'Am Ufer' }], ['f', 'scene:s1']]);
  // Reading does not open the editor to it.
  share('robin', [...storyAreas]);
  assert.deepEqual([robin.read().source.cards, robin.read().story.areas, ids('robin').length], [[], [], 9]);
  assert.deepEqual(robin.save(change('p', 1, { text: 'x' })).rejected.map(x => x.reason), ['missing']);
  // Taken back, it is gone with the next question.
  share('kim', []);
  assert.throws(() => read('kim'), { status: 404 });
  assert.deepEqual([sharedStories(theater, 'kim').stories, sam.read().source.cards.length], [[], 9]);
  assert.deepEqual(store.all('pushJobs').filter(j => j.title === 'Story freigegeben').map(j => j.body), ['Sam hat dir etwas aus einem Stück freigegeben.', 'Sam hat dir etwas aus einem Stück freigegeben.'], 'once per person, without the name of the play');
});

test('a co-author writes along where the author wants it, and does not see the rest', t => {
  const { sam, robin, share, kinds } = story(t), { seq } = sam.read().source;
  share('robin', ['figures', 'strands'], true);
  assert.equal(robin.changes(seq).reset, true, 'open devices load what they see now');
  assert.deepEqual([kinds(robin), robin.read().story], [['figure', 'strand', 'beat'], { owner: false, writes: true, areas: ['figures', 'strands'] }]);
  assert.ok(!('people' in robin.read().source.cards[0]) && !('guest' in robin.read().source.cards[0]));
  const at = robin.read().source.seq;
  assert.deepEqual(robin.save([change('f', 1, { want: 'Ans Meer' }), card('neu', 'beat'), change('p', 1, { text: 'x' }), change('f', 1, { people: [] }), card('n', 'page'), { op: 'card.delete', id: 'e' }]).rejected.map(x => [x.index, x.reason, x.current]), [[2, 'missing', null], [3, 'missing', null], [4, 'missing', null], [5, 'missing', null]]);
  const figure = () => sam.read().source.cards.find(c => c.id === 'f');
  assert.deepEqual([figure().want, figure().guest], ['Ans Meer', 'Noras Schwester']);
  // The changes of the author, as far as they are any of Robin's business.
  sam.save([change('f', 2, { guest: 'Uli', want: 'Heim' }), change('f', 3, { guest: '' }), change('p', 1, { text: secret }), { op: 'card.delete', id: 'e' }, { op: 'card.delete', id: 'b' }]);
  assert.deepEqual(robin.changes(at + 1).batches.map(b => b.ops), [[{ op: 'card.update', id: 'f', rev: 3, set: { want: 'Heim' } }, { op: 'card.delete', id: 'b' }]]);
  assert.deepEqual(robin.save(change('f', 2, { want: 'Bleiben' })).rejected.map(x => [x.reason, x.current.want, 'people' in x.current]), [['conflict', 'Heim', false]]);
  // Deleted and brought back, the character still knows who was wished for.
  const { people } = figure();
  robin.save({ op: 'card.delete', id: 'f' }); robin.save(card('f', 'figure', { role: 'mia', want: 'Heim' }));
  assert.deepEqual([figure().people, robin.read().source.cards.some(c => 'people' in c)], [people, false]);
  // A deleted page does not come back under a name one knows.
  sam.save({ op: 'card.delete', id: 'p' });
  assert.deepEqual(robin.save(card('p', 'strand')).rejected.map(x => [x.reason, x.current]), [['missing', null]]);
  const before = robin.read().source.seq;
  share('robin', []);
  assert.deepEqual([robin.changes(before).reset, kinds(robin)], [true, []]);
});

test('only what makes sense can be shared', t => {
  const { share, theater, id, people, store, sam, action } = story(t), { seq } = sam.read().published;
  assert.deepEqual(storyShares(theater, 'sam', id).people.map(x => [x.name, x.editor]), [['Alex', true], ['Kim', false], ['Robin', true]]);
  for (const [who, areas, writes, status] of [['kim', ['figures'], true, 409], ['kim', ['wishes'], false, 400], ['kim', ['relations', 'concept'], false, 400], ['kim', ['alles'], false, 400], ['sam', ['concept'], false, 400]]) assert.throws(() => share(who, areas, writes), { status }, `${who} ${areas}`);
  assert.throws(() => shareStory(theater, 'sam', id, { personId: 999, areas: ['concept'], writes: false }), { status: 400 });
  assert.throws(() => shareStory(theater, 'sam', id, { personId: people.kim, areas: 'concept', writes: false }), { status: 400 });
  assert.throws(() => shareStory(theater, 'robin', id, { personId: people.kim, areas: ['concept'], writes: false }), { status: 404 });
  share('robin', ['concept'], true);
  assert.equal(sam.read().published.seq, sam.read().source.seq, 'there is nothing to publish because of it');
  assert.ok(sam.read().published.seq > seq);
  // Somebody without access to the app has none to the story, and is not in the list.
  action({ action: 'account.status', uid: 'robin', status: 'suspended', version: store.account('robin').version });
  assert.deepEqual(storyShares(theater, 'sam', id).shares, []);
});

test('a draft with a story is a secret of those who write it', async t => {
  const { sam, robin, admin, theater, action, id, share, people, store } = story(t, { published: false }), api = await serve(t, { theater });
  const listed = async uid => JSON.stringify([(await api(uid)('GET', '/snapshot')).body.productions, uid === 'admin' && (await api(uid)('GET', '/admin/accounts')).body.productions]).includes('Am See');
  assert.deepEqual([await listed('sam'), await listed('robin'), await listed('admin')], [true, false, false]);
  for (const other of [robin, admin]) for (const ask of [() => other.read(), () => other.changes(0), () => other.publish('', 0), () => other.restore({ edition: 1 }, 0)]) assert.throws(ask, { status: 404 });
  assert.throws(() => startScript(theater, 'admin', id), { status: 404 });
  for (const body of [{ action: 'production.save', id, title: 'x', version: 1 }, { action: 'production.archive', id, archived: true, version: 1 }, { action: 'production.cast', id, changes: [{ roleId: 'mia', personId: people.kim }] }, { action: 'production.scopeEvents', productionId: id }]) assert.throws(() => action(body), { status: 404 }, body.action);
  for (const uid of ['robin', 'admin']) assert.equal((await api(uid)('DELETE', `/productions/${id}/script/draft`, { seq: sam.read().source.seq })).status, 404);
  // Reading a part does not open the text; writing along does, but not the curtain.
  share('admin', ['concept']);
  assert.equal(await listed('admin'), false);
  assert.equal(sharedStory(theater, 'admin', id).cards.length, 1);
  share('robin', ['concept'], true);
  assert.deepEqual([await listed('robin'), robin.read().source.blocks.length, robin.read().canDelete], [true, 1, false]);
  assert.throws(() => robin.publish('Meine'), { status: 403, code: 'not_your_story' });
  assert.equal((await api('robin')('DELETE', `/productions/${id}/script/draft`, { seq: robin.read().source.seq })).status, 403);
  sam.publish('Erste');
  assert.equal(await listed('admin'), true);
  assert.throws(() => admin.read(), { status: 404, code: 'private_script' }, 'everybody reads the edition, not what comes next (working-copy.test.mjs)');
  const second = createScript(theater, 'sam', { title: 'Zweites', requestId: 'zweites' }).id;
  assert.equal((await api('sam')('DELETE', `/productions/${second}/script/draft`, { seq: 0 })).status, 200);
  assert.equal(store.db.prepare('SELECT count(*) AS n FROM script_stories WHERE production_id=?').get(second).n, 0);
});

test('there is no way in through the login of the author', async t => {
  const { theater, store, action, people, id, sam } = story(t), version = uid => store.account(uid).version;
  const auth = { getUser: async () => assert.fail('not asked'), generatePasswordResetLink: async () => assert.fail('no link') };
  const link = uid => createPasswordResetLink(theater, 'admin', uid, version(uid), auth);
  await assert.rejects(link('sam'), { status: 409, code: 'story_protected' });
  shareStory(theater, 'sam', id, { personId: people.robin, areas: ['concept'], writes: false });
  await assert.rejects(link('robin'), { status: 409, code: 'story_protected' });
  // Taking the role away first does not help.
  action({ action: 'account.permissions', uid: 'sam', permissions: [], known: ['events', 'script', 'author'], version: version('sam') });
  await assert.rejects(link('sam'), { status: 409, code: 'story_protected' });
  // Another login for the same person, even as an author, begins with nothing.
  assert.equal(theater.adminData('admin').accounts.find(x => x.uid === 'sam').stories, 1);
  await theater.deleteAccount('admin', 'sam', version('sam'));
  theater.session({ uid: 'falsch', name: 'Sam', email: 'falsch@example.com', email_verified: true });
  action({ action: 'account.approve', uid: 'falsch', personId: people.sam, version: 1, role: 'member', permissions: ['author'] });
  assert.deepEqual([desk(theater, 'falsch', id).read().source.cards, desk(theater, 'falsch', id).read().story.areas], [[], []]);
  assert.throws(() => storyShares(theater, 'falsch', id), { status: 404 });
  assert.equal(sharedStory(theater, 'robin', id).cards.length, 1, 'what was shared stays shared');
  assert.throws(() => sam.read(), { status: 403 });
});

test('the role goes through every way of giving rights, and older apps leave it alone', t => {
  const { store, action, theater } = writers(t), of = uid => store.account(uid), send = (name, uid, rest) => action({ action: name, uid, version: of(uid).version, ...rest }), all = ['events', 'script', 'author'];
  theater.pushEnabled = true;
  send('account.permissions', 'kim', { permissions: ['author'], known: all });
  assert.deepEqual(store.all('pushJobs').at(-1).title, 'Du bist jetzt Autor');
  send('account.permissions', 'kim', { permissions: ['events'], known: ['events', 'script'] });
  assert.deepEqual(of('kim').permissions, ['author', 'events']);
  send('account.role', 'kim', { role: 'admin' });
  assert.deepEqual(of('kim').permissions, ['author']);
  send('account.role', 'kim', { role: 'member', permissions: ['script'] });
  assert.deepEqual(of('kim').permissions, ['author', 'script']);
  send('account.role', 'kim', { role: 'admin', permissions: [], known: all });
  assert.deepEqual(of('kim').permissions, []);
  send('account.permissions', 'kim', { permissions: ['author'], known: ['author'] });
  assert.deepEqual(of('kim').permissions, ['author']);
  assert.throws(() => send('account.permissions', 'kim', { permissions: ['script'], known: all }), { code: 'admin_has_all' });
  send('account.permissions', 'kim', { permissions: [], known: ['author'] });
  assert.deepEqual(of('kim').permissions, []);
});

test('stories from before belong to whoever wrote the first card', t => {
  const { store, theater, id, sam, robin, admin, kinds } = story(t);
  const forget = () => store.db.exec('DELETE FROM script_stories');
  forget();
  robin.save({ op: 'scene.update', id: 's1', rev: 1, set: { summary: 'x' } });
  const { seq } = sam.read().source;
  assignStories(store);
  assert.deepEqual([kinds(sam).length, kinds(robin), kinds(admin), robin.changes(seq).reset], [9, [], [], true]);
  const now = sam.read().source.seq;
  assignStories(store);
  assert.equal(sam.read().source.seq, now, 'once');
  // Nobody can say any more whose it was: closed, not open.
  forget(); store.db.exec('DELETE FROM script_batches');
  assignStories(store);
  author({ store, action: body => theater.action('admin', body, 'autor-admin') }, 'admin');
  assert.deepEqual([kinds(sam), kinds(admin)], [[], []]);
  // A play without a story is nobody's, and the first author to write a card has it.
  const { id: other } = createScript(theater, 'robin', { title: 'Ohne', requestId: 'ohne-story' });
  assignStories(store);
  assert.equal(store.db.prepare('SELECT 1 FROM script_stories WHERE production_id=?').get(other), undefined);
  assert.deepEqual(desk(theater, 'sam', other).read().story, { owner: false, writes: true, areas: [...storyAreas] });
  desk(theater, 'sam', other).save(card('c', 'page'));
  assert.equal(desk(theater, 'sam', other).read().story.owner, true);
  assert.deepEqual([desk(theater, 'robin', other).read().source.cards, desk(theater, 'robin', other).read().story.owner], [[], false], 'the script Robin began stays open');
});

// --- drafts of an author, before and without any story ---

const title = 'Der Schatten im Orchestergraben', scene = { op: 'scene.insert', id: 's1', after: null, number: '1', title: secret }, line = { op: 'block.insert', id: 'l1', sceneId: 's1', after: null, kind: 'direction', roles: [], text: secret };
const rights = ({ action, store }, uid, permissions) => action({ action: 'account.permissions', uid, permissions, known: ['events', 'script', 'author'], version: store.account(uid).version });
/** What the app of `uid` knows of a production: null, or where its script comes from. */
const shown = (theater, uid, id) => { const p = theater.snapshot(uid).productions.find(x => x.id === id); return p ? p.scriptSource ?? 'keins' : null; };
const marked = (theater, uid) => theater.snapshot(uid).productions.filter(p => p.scriptSecret).map(p => p.id);
const everybody = ['sam', 'robin', 'admin', 'kim'];

test('a draft an author creates is a secret before there is a card or a word in it', async t => {
  const all = writers(t), { theater, store, action } = all, api = await serve(t, { theater });
  author(all, 'sam');
  const { id } = createScript(theater, 'sam', { title, requestId: 'leer' }), sam = desk(theater, 'sam', id);
  const closed = async () => {
    for (const uid of ['robin', 'admin', 'kim']) {
      for (const path of ['/snapshot', '/stories', ...(uid === 'admin' ? ['accounts', 'push', 'email', 'feedback'].map(x => `/admin/${x}`) : [])]) { const { body } = await api(uid)('GET', path); assert.ok(!JSON.stringify(body).includes(title) && !JSON.stringify(body).includes(id), `${uid} ${path}`); }
      for (const [method, path, body] of [['GET', 'source'], ['GET', 'changes?since=0'], ['GET', 'editions'], ['POST', 'start', {}], ['POST', 'ops', { batchId: `x-${uid}`, base: 0, ops: [scene] }], ['POST', 'publish', { seq: 0 }], ['DELETE', 'draft', { seq: 0 }]]) assert.ok([403, 404].includes((await api(uid)(method, `/productions/${id}/script/${path}`, body)).status), `${uid} ${path}`);
      for (const path of ['story', 'story/shares']) assert.equal((await api(uid)('GET', `/productions/${id}/${path}`)).status, 404);
    }
    await assert.rejects(takeOverScript(theater, 'admin', id, all.service), { status: 404 });
    for (const body of [{ action: 'production.save', id, title: 'x', version: 1 }, { action: 'production.archive', id, archived: true, version: 1 }, { action: 'production.cast', id, changes: [{ kind: 'member', personId: all.people.kim }] }]) assert.throws(() => action(body), { status: 404 }, body.action);
  };
  await closed();
  assert.deepEqual([sam.read().story.owner, sam.read().source.seq, shown(theater, 'sam', id)], [true, 0, 'app']);
  // The same with text and still without a story.
  sam.save([scene, line]);
  assert.deepEqual(sam.read().source.cards, []);
  await closed();
  assert.ok(!JSON.stringify([store.all('pushJobs'), store.all('emailJobs')]).includes(title));
  // Whoever writes without being an author shares the draft with all who may, as before.
  const open = createScript(theater, 'robin', { title: 'Für alle', requestId: 'offen' }).id;
  assert.deepEqual(everybody.map(uid => shown(theater, uid, open)), ['app', 'app', 'app', null]);
  assert.deepEqual(everybody.map(uid => marked(theater, uid)), [[id], [], [], []]);
});

test('a script an author begins for a production that is there is theirs, the production everybody\'s', async t => {
  const all = writers(t), { theater, store, action, people } = all, api = await serve(t, { theater });
  author(all, 'sam');
  const { id } = action({ action: 'production.save', title: 'Winterstück' }), sam = desk(theater, 'sam', id), before = ['robin', 'admin', 'kim'].map(uid => JSON.stringify([theater.snapshot(uid).productions, uid === 'admin' && theater.adminData(uid).productions]));
  assert.deepEqual(startScript(theater, 'sam', id), { id });
  sam.save([scene, line]);
  assert.deepEqual(['robin', 'admin', 'kim'].map(uid => JSON.stringify([theater.snapshot(uid).productions, uid === 'admin' && theater.adminData(uid).productions])), before, 'nobody sees a difference');
  assert.deepEqual([shown(theater, 'sam', id), sam.read().story.owner, sam.read().canDelete], ['app', true, true]);
  for (const uid of ['robin', 'admin']) {
    const other = desk(theater, uid, id);
    for (const ask of [() => other.read(), () => other.changes(0), () => other.save(scene, { base: 0 }), () => other.publish('', 2), () => other.restore({ edition: 1 }, 2), () => deleteScriptDraft(theater, uid, id, { seq: 2 })]) assert.throws(ask, { status: 404, code: 'no_script' });
    for (const path of ['editions', 'editions/1', 'backups/1']) assert.equal((await api(uid)('GET', `/productions/${id}/script/${path}`)).status, 404);
    // There can only be one, so this much has to be said, and no more.
    const { status, body } = await api(uid)('POST', `/productions/${id}/script/start`, {});
    assert.deepEqual([status, body.error?.code ?? body.code, JSON.stringify(body).includes('Sam')], [409, 'secret_script', false]);
  }
  await assert.rejects(takeOverScript(theater, 'admin', id, all.service), { status: 409, code: 'secret_script' });
  assert.throws(() => theater.importScript('admin', { id, title: 'x' }, { revision: 'r', cues: [], scenes: [], roles: [] }), { status: 409 });
  // Admins go on with the production, and nothing that was written is lost by it.
  const { source } = sam.read();
  let version = 1;
  action({ action: 'production.save', id, title: 'Winterstück 2027', version: version++, premiereAt: '2027-01-30T18:00:00Z' });
  action({ action: 'production.cast', id, changes: [{ kind: 'member', personId: people.kim }, { kind: 'director', personId: people.admin }] }); version++;
  action({ action: 'production.scopeEvents', productionId: id });
  for (const archived of [true, false]) action({ action: 'production.archive', id, archived, version: version++ });
  assert.deepEqual([sam.read().source, shown(theater, 'sam', id), shown(theater, 'admin', id)], [source, 'app', 'keins']);
  // Reading a part of the story does not open the script; writing along does, but not the curtain.
  shareStory(theater, 'sam', id, { personId: people.admin, areas: ['concept'], writes: false });
  assert.equal(shown(theater, 'admin', id), 'keins');
  shareStory(theater, 'sam', id, { personId: people.robin, areas: ['concept'], writes: true });
  const robin = desk(theater, 'robin', id);
  assert.deepEqual([shown(theater, 'robin', id), robin.read().source.blocks.length, robin.read().canDelete, startScript(theater, 'robin', id), marked(theater, 'robin')], ['app', 1, false, { id }, [id]]);
  assert.throws(() => robin.publish('Meine'), { status: 403, code: 'not_your_story' });
  assert.throws(() => deleteScriptDraft(theater, 'robin', id, { seq: robin.read().source.seq }), { status: 403 });
  shareStory(theater, 'sam', id, { personId: people.robin, areas: [], writes: false });
  assert.equal(shown(theater, 'robin', id), 'keins');
  // Without the right the owner is like everybody else, and with it all is back.
  rights(all, 'sam', ['script']);
  assert.deepEqual([shown(theater, 'sam', id), shown(theater, 'robin', id)], ['keins', 'keins']);
  assert.throws(() => sam.read(), { status: 404, code: 'no_script' });
  rights(all, 'sam', ['author']);
  assert.equal(sam.read().source.blocks.length, 1);
  // Published everybody reads it, also after a restart, and it is still Sam's to write.
  sam.publish('Erste');
  createScriptTables(store);
  assert.deepEqual(everybody.map(uid => shown(theater, uid, id)), Array(4).fill('app'));
  assert.deepEqual(marked(theater, 'sam'), []);
  assert.throws(() => robin.read(), { status: 404, code: 'private_script' });
  // Opened, it is a script like all others.
  openWorkingCopy(theater, 'sam', id, { open: true });
  assert.deepEqual([robin.read().source.blocks.length, robin.save({ op: 'scene.update', id: 's1', rev: 1, set: { title: 'Am Ufer' } }).rejected, robin.publish('Zweite').edition], [1, [], 2]);
});

test('deleted by its author a secret script leaves the production free for the next one', t => {
  const all = writers(t), { theater, store, action } = all;
  author(all, 'sam');
  const { id } = action({ action: 'production.save', title: 'Winterstück' });
  startScript(theater, 'sam', id);
  assert.throws(() => startScript(theater, 'robin', id), { code: 'secret_script' });
  assert.deepEqual(deleteScriptDraft(theater, 'sam', id, { seq: 0 }), { ok: true });
  assert.deepEqual(['script_stories', 'script_secrets'].map(x => store.db.prepare(`SELECT count(*) AS n FROM ${x}`).get().n), [0, 0]);
  assert.deepEqual(startScript(theater, 'robin', id), { id });
  assert.deepEqual(everybody.map(uid => shown(theater, uid, id)), ['app', 'app', 'app', 'keins']);
});

test('whoever becomes an author gets the drafts they created, whichever way the right comes', t => {
  const ways = {
    permissions: all => rights(all, 'sam', ['script', 'author']),
    role: ({ action, store }) => action({ action: 'account.role', uid: 'sam', role: 'admin', permissions: ['author'], known: ['events', 'script', 'author'], version: store.account('sam').version }),
    approve: ({ action, store, people }) => {
      const send = (name, rest) => action({ action: name, uid: 'sam', version: store.account('sam').version, ...rest });
      send('account.status', { status: 'rejected' }); send('account.reconsider');
      send('account.approve', { personId: people.sam, role: 'member', permissions: ['author'] });
    },
    // The right was given while the login was suspended: nobody could open the draft until it is back.
    status: ({ action, store, theater, drafts }) => {
      const send = (name, rest) => action({ action: name, uid: 'sam', version: store.account('sam').version, ...rest });
      send('account.status', { status: 'suspended' }); send('account.permissions', { permissions: ['author'], known: ['events', 'script', 'author'] });
      assert.equal(shown(theater, 'robin', drafts[0]), 'app');
      send('account.status', { status: 'approved' });
    },
    // Whoever had it before the server knew this rule.
    restart: ({ store }) => { const sam = store.account('sam'); store.saveAccount({ ...sam, permissions: ['author'] }); createScriptTables(store); },
  };
  for (const [name, give] of Object.entries(ways)) {
    const all = writers(t), { theater, store, action } = all;
    const empty = createScript(theater, 'sam', { title: 'Leer', requestId: 'leer' }).id, text = createScript(theater, 'sam', { title: 'Text', requestId: 'text' }).id, begun = action({ action: 'production.save', title: 'Winterstück' }).id;
    startScript(theater, 'sam', begun);
    for (const id of [text, begun]) desk(theater, 'sam', id).save([scene, line]);
    // Not theirs, written in by somebody else, or out already.
    const robins = createScript(theater, 'robin', { title: 'Robins', requestId: 'robins' }).id, both = createScript(theater, 'sam', { title: 'Beide', requestId: 'beide' }).id, out = createScript(theater, 'sam', { title: 'Draußen', requestId: 'aus' }).id;
    desk(theater, 'sam', both).save([scene]); desk(theater, 'robin', both).save([line]);
    desk(theater, 'sam', out).save([scene, line]); desk(theater, 'sam', out).publish('Erste');
    const drafts = [empty, text, begun], open = [robins, both, out], { seq } = desk(theater, 'sam', text).read().source;
    for (const id of [...drafts, ...open]) assert.deepEqual([shown(theater, 'robin', id), shown(theater, 'admin', id)], ['app', 'app'], name);
    give({ ...all, drafts });
    for (const id of drafts) {
      assert.deepEqual(['sam', 'robin', 'admin'].map(uid => shown(theater, uid, id)), ['app', ...Array(2).fill(id === begun ? 'keins' : null)], name);
      assert.equal(desk(theater, 'sam', id).read().story.owner, true, name);
      assert.throws(() => desk(theater, 'robin', id).read(), { status: 404 }, name);
    }
    for (const id of open) assert.deepEqual([shown(theater, 'robin', id), desk(theater, 'robin', id).read().story.owner], ['app', false], name);
    assert.equal(desk(theater, 'sam', text).read().source.blocks.length, 1);
    assert.equal(desk(theater, 'sam', text).changes(seq).reset, true, 'open devices load it again');
    // Once: another start of the server finds nothing to do.
    const now = () => JSON.stringify(['script_sources', 'script_stories', 'script_secrets', 'script_batches'].map(x => store.db.prepare(`SELECT * FROM ${x}`).all())), before = now();
    createScriptTables(store); createScriptTables(store);
    assert.equal(now(), before, name);
  }
});

test('a script others have written in stays open, also with a story and when its first changes are gone', t => {
  const all = writers(t), { theater, store, action } = all, started = who => { const { id } = action({ action: 'production.save', title: 'Winterstück' }); startScript(theater, who, id); return id; };
  const [shared, begun, old, alone] = [started('robin'), started('robin'), started('sam'), started('sam')];
  desk(theater, 'robin', shared).save([scene, line]);
  // What was refused is nothing written.
  desk(theater, 'admin', alone).save({ op: 'scene.update', id: 'nie', rev: 1, set: { title: 'x' } });
  desk(theater, 'sam', old).save([scene]); desk(theater, 'sam', old).save([line]);
  store.db.prepare('DELETE FROM script_batches WHERE production_id=? AND seq=1').run(old);
  author(all, 'sam');
  assert.equal(shown(theater, 'robin', old), 'app', 'nobody can say any more who wrote in it');
  desk(theater, 'sam', shared).save(card('c', 'page'));
  desk(theater, 'sam', begun).save(card('c', 'page'));
  // Written in by somebody else, only begun by them, and by nobody else.
  const seen = () => [shared, begun, alone].map(id => shown(theater, 'robin', id));
  assert.deepEqual(seen(), ['app', 'app', 'keins']);
  assert.deepEqual([desk(theater, 'robin', shared).read().source.blocks.length, desk(theater, 'robin', shared).read().source.cards], [1, []], 'the script stays open, the story does not');
  createScriptTables(store);
  assert.deepEqual(seen(), ['app', 'app', 'keins']);
  purgeScriptChanges(store, '2027-06-01T00:00:00Z');
  createScriptTables(store);
  assert.deepEqual([...seen(), desk(theater, 'sam', shared).read().story.owner], ['app', 'app', 'keins', true]);
});

// --- the list of one's own plays ---

/** What the app of `uid` is told of its scripts: `[title, own, since when]`, the last written one first. */
const listed = (theater, uid) => theater.snapshot(uid).productions.filter(p => 'scriptMine' in p || 'scriptEditedAt' in p).sort((x, y) => (y.scriptEditedAt ?? '').localeCompare(x.scriptEditedAt ?? '')).map(p => [p.title, p.scriptMine, p.scriptEditedAt ?? null]);

test('everybody hears which scripts are their own and which they wrote in last, and nothing of others', async t => {
  const all = writers(t), { theater, people, tick } = all, hour = 3600_000;
  author(all, 'sam');
  const begin = (uid, name) => desk(theater, uid, createScript(theater, uid, { title: name, requestId: name }).id);
  const bus = begin('sam', 'Bus'); tick(26 * hour + 60_000);
  begin('sam', 'Schnee'); tick(2 * hour);
  begin('robin', 'Offen'); tick(hour);
  bus.save([scene, line]);
  // Of the last one only the hour.
  assert.deepEqual(listed(theater, 'sam'), [['Bus', true, '2026-12-02T23:00:00.000Z'], ['Schnee', true, '2026-12-02T20:01:00.000Z'], ['Offen', false, null]]);
  assert.deepEqual([listed(theater, 'robin'), listed(theater, 'admin'), listed(theater, 'kim')], [[['Offen', true, '2026-12-02T22:00:00.000Z']], [['Offen', false, null]], []]);
  // Writing on is no news every time: the app would start over with everything it has.
  const before = JSON.stringify(theater.snapshot('sam').productions);
  tick(20 * 60_000); bus.save({ op: 'block.update', id: 'l1', rev: 1, set: { text: 'Weiter' } });
  assert.equal(JSON.stringify(theater.snapshot('sam').productions), before);
  // Changing over within the hour still puts the other one first.
  const snow = theater.snapshot('sam').productions.find(p => p.title === 'Schnee').id;
  tick(60_000); desk(theater, 'sam', snow).save(scene);
  assert.deepEqual(listed(theater, 'sam').map(x => x[0]), ['Schnee', 'Bus', 'Offen']);
  // Whoever writes along works on it, but it is not theirs; readers hear nothing here.
  shareStory(theater, 'sam', bus.id, { personId: people.robin, areas: ['concept'], writes: true });
  shareStory(theater, 'sam', bus.id, { personId: people.admin, areas: ['concept'], writes: false });
  assert.deepEqual([listed(theater, 'robin').map(x => x.slice(0, 2)), listed(theater, 'admin').map(x => x[0]), listed(theater, 'kim')], [[['Bus', false], ['Offen', true]], ['Offen'], []]);
  // Published it stays the author's. That somebody works on it is still nobody else's business.
  shareStory(theater, 'sam', bus.id, { personId: people.robin, areas: [], writes: false });
  bus.save([{ op: 'role.insert', id: 'mia', name: 'Mia' }]); bus.publish();
  const others = () => ['robin', 'admin'].map(uid => listed(theater, uid).find(x => x[0] === 'Bus'));
  assert.deepEqual(others(), [undefined, undefined]);
  openWorkingCopy(theater, 'sam', bus.id, { open: true });
  assert.deepEqual(others(), Array(2).fill(['Bus', false, null]));
  assert.deepEqual([listed(theater, 'sam').find(x => x[0] === 'Bus')[1], listed(theater, 'kim')], [true, []]);
  // The cards of an author in it take nobody's play off their list.
  const open = theater.snapshot('robin').productions.find(p => p.title === 'Offen').id;
  desk(theater, 'sam', open).save(card('mine', 'page'));
  assert.deepEqual(['robin', 'sam', 'admin'].map(uid => listed(theater, uid).find(x => x[0] === 'Offen')[1]), [true, true, false]);
});

test('a script from the old table is nobody\'s own until somebody writes its story', async t => {
  const all = writers(t), { theater, service } = all, table = toScriptDocument('garten', plainTable());
  theater.importScript('admin', { id: 'garten', title: 'Der Garten' }, table);
  await takeOverScript(theater, 'admin', 'garten', service);
  author(all, 'sam');
  assert.deepEqual(['admin', 'sam'].map(uid => listed(theater, uid)), Array(2).fill([['Der Garten', false, null]]));
  desk(theater, 'sam', 'garten').save(card('p', 'page'));
  assert.deepEqual(['admin', 'sam'].map(uid => listed(theater, uid)[0][1]), [false, true]);
});

test('opening an empty play is no work on it', async t => {
  const all = writers(t), { theater, store, tick } = all, api = await serve(t, { theater });
  author(all, 'sam');
  for (const uid of ['sam', 'robin']) {
    const { id } = createScript(theater, uid, { title: `Leer ${uid}`, requestId: uid }), stored = () => ['script_sources', 'script_batches', 'script_stories'].map(table => store.db.prepare(`SELECT * FROM ${table} WHERE production_id=?`).all(id));
    const before = JSON.stringify(stored()), list = JSON.stringify(theater.snapshot(uid).productions);
    tick(3 * 3600_000);
    for (const path of ['source', 'changes?since=0&editing=l1', 'editions']) assert.equal((await api(uid)('GET', `/productions/${id}/script/${path}`)).status, 200);
    assert.deepEqual([JSON.stringify(stored()), JSON.stringify(theater.snapshot(uid).productions)], [before, list], uid);
    const [[source], batches, stories] = stored();
    // The author's is theirs from the start, the other one nobody's story.
    assert.deepEqual([source.seq, batches.length, stories.length], [0, 0, uid === 'sam' ? 1 : 0]);
  }
});

test('whose draft it is changes its title, and nobody else hears of it', async t => {
  const all = writers(t), { theater, store, people, action } = all, api = await serve(t, { theater }), old = 'Der letzte Bus', name = 'Der erste Bus';
  author(all, 'sam');
  const { id } = createScript(theater, 'sam', { title: old, requestId: 'bus' }), sam = desk(theater, 'sam', id), of = uid => theater.snapshot(uid).productions.find(p => p.id === id);
  const put = (uid, body, play = id) => api(uid)('PUT', `/productions/${play}/script/title`, body), code = ({ status, body }) => [status, body.error?.code ?? body.code];
  sam.save([scene, line]);
  const elsewhere = async () => { const seen = []; for (const uid of ['robin', 'admin', 'kim']) { const { serverTime, ...body } = (await api(uid)('GET', '/snapshot')).body; seen.push(body); } return seen; };
  await elsewhere();
  const rest = ({ title, version, ...p }) => p, before = of('sam'), others = await elsewhere();
  const written = JSON.stringify([sam.read().source, store.db.prepare('SELECT * FROM script_sources').all(), store.db.prepare('SELECT * FROM script_batches').all()]);
  const log = () => JSON.stringify(['audit', 'requests'].map(table => store.db.prepare(`SELECT * FROM ${table}`).all())), logged = log();
  // A secret looks like a play there is not, also when the title is right or everything about the request is wrong.
  for (const uid of ['robin', 'admin']) for (const body of [{ title: name, version: 1 }, { title: old, version: 1 }, { title: name, version: 7 }, { title: '', version: 1 }]) assert.deepEqual(await put(uid, body), await put(uid, body, 'gibt-es-nicht'), uid);
  assert.equal((await put('kim', { title: name, version: 1 })).status, 403);
  assert.deepEqual(of('sam'), before);
  for (const body of [{ title: ' \n ', version: 1 }, { version: 1 }, { title: 7, version: 1 }, { title: 'x'.repeat(201), version: 1 }, { title: name }, { title: name, version: '1' }]) assert.equal((await put('sam', body)).status, 400, JSON.stringify(body));
  assert.deepEqual(await put('sam', { title: ` ${name}\n`, version: 1 }), { status: 200, body: { version: 2 } });
  assert.deepEqual([of('sam').title, of('sam').version, rest(of('sam'))], [name, 2, rest(before)]);
  // After a lost answer the same again is no conflict, another title out of date is.
  assert.deepEqual((await put('sam', { title: name, version: 1 })).body, { version: 2 });
  assert.deepEqual(code(await put('sam', { title: 'Der Nachtbus', version: 1 })), [409, 'version_conflict']);
  assert.equal(of('sam').title, name);
  // Neither the others nor the log know of it, and to the script nothing happened.
  assert.deepEqual(await elsewhere(), others);
  assert.equal(log(), logged);
  assert.ok(![old, name].some(title => log().includes(title)));
  assert.equal(JSON.stringify([sam.read().source, store.db.prepare('SELECT * FROM script_sources').all(), store.db.prepare('SELECT * FROM script_batches').all()]), written);
  // Whoever writes along sees the title, but it is not their play.
  shareStory(theater, 'sam', id, { personId: people.robin, areas: ['concept'], writes: true });
  assert.deepEqual([of('robin').title, (await put('robin', { title: 'Meiner', version: 2 })).status, of('sam').title], [name, 403, name]);
  // Without the right it is nobody's.
  rights(all, 'sam', ['script']);
  assert.equal((await put('sam', { title: 'Meiner', version: 2 })).status, 404);
  rights(all, 'sam', ['author']);
  // Published it belongs to everybody, and its title to the admins.
  sam.publish('Erste');
  assert.deepEqual(code(await put('sam', { title: 'Der Nachtbus', version: of('sam').version })), [409, 'not_a_draft']);
  assert.deepEqual(code(await put('admin', { title: 'Der Nachtbus', version: of('admin').version })), [404, 'private_script']);
  action({ action: 'production.save', id, title: 'Der Nachtbus', version: of('admin').version });
  assert.deepEqual(everybody.map(uid => of(uid).title), Array(4).fill('Der Nachtbus'));
  // An open draft everybody sees who writes, but only who began it names it; and a production that was
  // there before its script keeps the name the admins gave it.
  const open = createScript(theater, 'robin', { title: 'Offen', requestId: 'offen' }).id;
  assert.deepEqual([(await put('admin', { title: 'Zu', version: 1 }, open)).status, (await put('sam', { title: 'Zu', version: 1 }, open)).status, (await put('robin', { title: 'Weit offen', version: 1 }, open)).status], [403, 403, 200]);
  assert.equal(theater.snapshot('admin').productions.find(p => p.id === open).title, 'Weit offen');
  const winter = action({ action: 'production.save', title: 'Winterstück' }).id;
  startScript(theater, 'sam', winter);
  assert.deepEqual(code(await put('sam', { title: 'Sommerstück', version: 1 }, winter)), [409, 'not_a_draft']);
  assert.throws(() => renameScript(theater, 'admin', winter, { title: 'Sommerstück', version: 1 }), { status: 404 });
});

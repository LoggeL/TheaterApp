import test from 'node:test';
import assert from 'node:assert/strict';
import { createPasswordResetLink } from '../src/password-reset.mjs';
import { createScript, startScript } from '../src/script-source.mjs';
import { assignStories, shareStory, sharedStories, sharedStory, storyAreas, storyShares } from '../src/story-access.mjs';
import { author, desk, serve, writers } from './script-fixture.mjs';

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
  assert.deepEqual(share('kim', ['figures', 'notebook']).shares, [{ id: people.kim, name: 'Kim', areas: ['notebook', 'figures'], writes: false }]);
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
  assert.deepEqual([admin.read().source.blocks.length, admin.read().source.cards], [1, []]);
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
  assert.throws(() => desk(theater, 'robin', other).read(), { status: 404 });
});

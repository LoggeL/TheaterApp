import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { Store } from '../src/store.mjs';
import { Theater, apiFeatures } from '../src/theater.mjs';
import { createHttpServer } from '../src/http.mjs';
import { loadCatalog } from '../src/runner-wardrobe.mjs';

// Server notices (notices.mjs): the Advent rules popup comes from catalog.json's
// `adventNotice`, is handed out from Dec 1 00:00 Berlin until Dec 25 00:00 Berlin, and once
// confirmed never again for that person.

const raw = () => JSON.parse(readFileSync(new URL('../src/wardrobe/catalog.json', import.meta.url), 'utf8'));
const bundledNotice = raw().adventNotice;

function setup(t, start) {
  const store = new Store(); t.after(() => store.close());
  const clock = { at: new Date(start) };
  const app = new Theater(store, { bootstrapEmail: 'admin@example.invalid', clock: () => clock.at });
  app.session({ uid: 'admin', name: 'Admin', email: 'admin@example.invalid', email_verified: true });
  let n = 0;
  const member = (uid, name) => {
    const personId = app.action('admin', { action: 'member.save', name }, `m-${++n}`).id;
    app.session({ uid, name, email: `${uid}@example.invalid`, email_verified: true });
    app.action('admin', { action: 'account.approve', uid, personId, version: 1, role: 'member' }, `m-${++n}`);
    return personId;
  };
  return { store, app, clock, sam: member('sam', 'Sam Beispiel'), kim: member('kim', 'Kim Beispiel') };
}

test('servers announce serverNotices; the bundled catalog has one rules notice', () => {
  assert.ok(apiFeatures.includes('serverNotices'));
  assert.equal(typeof bundledNotice.id, 'string');
  assert.ok(bundledNotice.title.trim());
  assert.ok(bundledNotice.points.length >= 1 && bundledNotice.points.every(p => p.trim()));
});

test('the rules notice is not handed out before Dec 1 00:00 Berlin, then once per person until confirmed', t => {
  const { app, clock, store, sam } = setup(t, '2026-11-30T22:59:59.999Z'); // Nov 30, 23:59:59.999 Berlin
  // Before day 1: nothing, not even the id; it cannot be confirmed ahead either.
  const before = app.notices('sam');
  assert.deepEqual(before, { notices: [] });
  assert.ok(!JSON.stringify(before).includes(bundledNotice.id));
  assert.throws(() => app.noticeSeen('sam', { id: bundledNotice.id }), { status: 404 });
  assert.equal(store.get('noticesSeen', sam), null);

  // Dec 1, 00:00:00.000 Berlin (= Nov 30, 23:00 UTC): due for everyone.
  clock.at = new Date('2026-11-30T23:00:00.000Z');
  const due = app.notices('sam');
  assert.equal(due.notices.length, 1);
  assert.deepEqual(due.notices[0], {
    id: bundledNotice.id, title: bundledNotice.title, points: bundledNotice.points,
    ...(bundledNotice.button ? { button: bundledNotice.button } : {}),
    startsAt: '2026-11-30T23:00:00.000Z', endsAt: '2026-12-24T23:00:00.000Z',
  });
  assert.equal(app.notices('sam').notices.length, 1, 'showing alone does not count as seen');

  // Confirmed: never again for Sam (also later that month), still due for Kim.
  clock.at = new Date('2026-12-01T09:00:00+01:00');
  assert.deepEqual(app.noticeSeen('sam', { id: bundledNotice.id }), { notices: [] });
  assert.deepEqual(app.notices('sam'), { notices: [] });
  assert.deepEqual(app.noticeSeen('sam', { id: bundledNotice.id }), { notices: [] }, 'a second confirmation changes nothing');
  assert.equal(store.get('noticesSeen', sam).seen[bundledNotice.id], '2026-12-01T08:00:00.000Z');
  clock.at = new Date('2026-12-20T12:00:00+01:00');
  assert.deepEqual(app.notices('sam'), { notices: [] });
  assert.equal(app.notices('kim').notices.length, 1);

  // Until Dec 24, 23:59:59.999 Berlin; from Dec 25 00:00 Berlin it is over (and cannot be confirmed).
  clock.at = new Date('2026-12-24T22:59:59.999Z');
  assert.equal(app.notices('kim').notices.length, 1);
  clock.at = new Date('2026-12-24T23:00:00.000Z');
  assert.deepEqual(app.notices('kim'), { notices: [] });
  assert.throws(() => app.noticeSeen('kim', { id: bundledNotice.id }), { status: 404 });
});

test('notices need an approved account and a valid id', t => {
  const { app } = setup(t, '2026-12-02T12:00:00+01:00');
  assert.throws(() => app.notices('nobody'), { status: 403 });
  for (const id of [undefined, '', 'Bad Id', 'x'.repeat(65), 42]) assert.throws(() => app.noticeSeen('sam', { id }), { status: 400 }, String(id));
  assert.throws(() => app.noticeSeen('sam', { id: 'something-else' }), { status: 404 });
});

test('deleting a person removes what they confirmed', async t => {
  const { app, store, sam } = setup(t, '2026-12-02T12:00:00+01:00');
  app.noticeSeen('sam', { id: bundledNotice.id });
  assert.ok(store.get('noticesSeen', sam));
  await app.deleteAccount('admin', 'sam', store.account('sam').version);
  app.action('admin', { action: 'member.delete', id: sam }, 'delete-sam');
  assert.equal(store.get('noticesSeen', sam), null);
});

test('a malformed adventNotice is refused when the catalog loads; without one there is no notice', () => {
  const images = new URL('../src/wardrobe/images/', import.meta.url);
  for (const notice of [[], { ...bundledNotice, id: 'Leer zeichen' }, { ...bundledNotice, title: ' ' }, { ...bundledNotice, points: [] }, { ...bundledNotice, points: [''] }, { ...bundledNotice, button: '' }]) {
    assert.throws(() => loadCatalog({ ...raw(), adventNotice: notice }, images), /adventNotice/, JSON.stringify(notice));
  }
  const { adventNotice, ...without } = raw();
  assert.equal(loadCatalog(without, images).adventCalendar.notice, null);
});

test('over HTTP: GET /notices and PUT /notices/seen', async t => {
  const { app, clock } = setup(t, '2026-11-30T22:59:59.000Z');
  const server = createHttpServer({ theater: app, verifyToken: async token => ({ uid: token }) });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  t.after(() => new Promise(resolve => server.close(resolve)));
  const baseUrl = `http://127.0.0.1:${server.address().port}/api/mobile/v1`;
  const call = (path, init = {}) => fetch(`${baseUrl}${path}`, { ...init, headers: { Authorization: 'Bearer sam', 'Content-Type': 'application/json', ...init.headers } });

  assert.deepEqual(await (await call('/notices')).json(), { notices: [] });
  clock.at = new Date('2026-11-30T23:00:00.000Z');
  const due = await (await call('/notices')).json();
  assert.equal(due.notices[0].id, bundledNotice.id);
  const seen = await call('/notices/seen', { method: 'PUT', body: JSON.stringify({ id: bundledNotice.id }) });
  assert.equal(seen.status, 200);
  assert.deepEqual(await seen.json(), { notices: [] });
  assert.deepEqual(await (await call('/notices')).json(), { notices: [] });
});

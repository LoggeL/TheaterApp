import test from 'node:test';
import assert from 'node:assert/strict';
import { createHash, randomBytes } from 'node:crypto';
import { startOAuthDev } from './helpers/oauth-dev.mjs';
import { OAuth, oauthClients, oauthFromEnvironment, oauthLimits } from '../src/oauth.mjs';
import { purgeExpired } from '../src/retention.mjs';
import { createHttpServer } from '../src/http.mjs';
import { Store } from '../src/store.mjs';
import { Theater } from '../src/theater.mjs';

const site = 'https://curtainfall.logge.top/', previousSite = 'https://blatt.logge.top/', local = 'http://127.0.0.1:4173/';
const verifier = randomBytes(32).toString('base64url'), challenge = createHash('sha256').update(verifier).digest('base64url');
const asked = { response_type: 'code', client_id: 'theaterblatt', redirect_uri: site, scope: 'profile runner', state: 'zustand-1', code_challenge: challenge, code_challenge_method: 'S256' };

async function setup(t, options = {}) {
  let at = Date.now();
  const dev = await startOAuthDev({ redirectUris: [local], clock: () => at, ...options });
  t.after(dev.close);
  const call = async (method, path, { token, body, headers = {} } = {}) => {
    const response = await fetch(dev.base + path, { method, headers: { ...(token ? { Authorization: `Bearer ${token}` } : {}), ...(typeof body === 'object' && !(body instanceof URLSearchParams) ? { 'Content-Type': 'application/json' } : {}), ...headers }, body: body === undefined || typeof body === 'string' || body instanceof URLSearchParams ? body : JSON.stringify(body) });
    const bytes = Buffer.from(await response.arrayBuffer());
    return { status: response.status, headers: response.headers, bytes, body: response.headers.get('content-type')?.startsWith('application/json') ? JSON.parse(bytes) : null };
  };
  const look = (fields = asked, token = 'test-token') => call('GET', `/oauth/authorize?${new URLSearchParams(fields)}`, { token });
  const confirm = (fields = asked, token = 'test-token') => call('POST', '/oauth/authorize', { token, body: fields });
  const code = async (fields = asked, token = 'test-token') => { const { status, body } = await confirm(fields, token); assert.equal(status, 200, JSON.stringify(body)); return new URL(body.redirectUri).searchParams.get('code'); };
  const exchange = (code, changes = {}) => call('POST', '/oauth/token', { body: { grant_type: 'authorization_code', code, redirect_uri: site, client_id: 'theaterblatt', code_verifier: verifier, ...changes } });
  const signIn = async (fields = asked, token = 'test-token') => { const { status, body } = await exchange(await code(fields, token), { redirect_uri: fields.redirect_uri }); assert.equal(status, 200, JSON.stringify(body)); return body.access_token; };
  const userinfo = token => call('GET', '/oauth/userinfo', { token });
  return { ...dev, call, look, confirm, code, exchange, signIn, userinfo, advance: ms => { at += ms; }, rows: table => dev.store.db.prepare(`SELECT * FROM ${table}`).all() };
}

test('the whole way: confirm in the app, redeem with PKCE, read name, picture and figures', async t => {
  const { call, look, confirm, exchange, userinfo, theater } = await setup(t);
  const shown = await look();
  assert.equal(shown.status, 200);
  assert.deepEqual(shown.body, { client: { id: 'theaterblatt', name: 'Curtainfall', host: 'curtainfall.logge.top' }, scopes: ['profile', 'runner'] });
  assert.equal(shown.headers.get('cache-control'), 'no-store');
  const state = 'a b+c&d=%?';
  const yes = await confirm({ ...asked, state });
  assert.equal(yes.status, 200);
  assert.deepEqual(Object.keys(yes.body), ['redirectUri']);
  assert.match(yes.body.redirectUri, /^https:\/\/curtainfall\.logge\.top\/\?code=[\w-]{43}&state=/);
  const back = new URL(yes.body.redirectUri);
  assert.deepEqual([...back.searchParams.keys()], ['code', 'state']);
  assert.equal(back.searchParams.get('state'), state);
  const answer = await exchange(back.searchParams.get('code'));
  assert.equal(answer.status, 200);
  assert.equal(answer.headers.get('cache-control'), 'no-store');
  assert.equal(answer.headers.get('pragma'), 'no-cache');
  const { access_token: token, ...rest } = answer.body;
  assert.match(token, /^[\w-]{43}$/);
  assert.deepEqual(rest, { token_type: 'Bearer', expires_in: 300, scope: 'profile runner' });
  const me = await userinfo(token);
  assert.equal(me.status, 200);
  assert.equal(me.headers.get('cache-control'), 'no-store');
  const wardrobe = await call('GET', '/games/runner/wardrobe?roles=1&unique=1', { token: 'test-token' });
  assert.deepEqual(me.body, { sub: 'toni', name: 'Toni Test', picture: true, runner: { owned: wardrobe.body.owned } });
  assert.ok(me.body.runner.owned.length > 12);
  const picture = await call('GET', '/oauth/picture', { token });
  assert.equal(picture.status, 200);
  assert.equal(picture.headers.get('content-type'), 'image/webp');
  assert.match(picture.headers.get('cache-control'), /no-store/);
  const own = await call('GET', `/media/${theater.profile(theater.account('toni')).avatarId}`, { token: 'test-token' });
  assert.deepEqual(picture.bytes, own.bytes);
});

test('the previous Curtainfall address is still a valid, distinct return address', async t => {
  const { look, signIn, userinfo } = await setup(t);
  const fields = { ...asked, redirect_uri: previousSite };
  assert.equal((await look(fields)).body.client.host, 'blatt.logge.top');
  assert.equal((await userinfo(await signIn(fields))).status, 200);
});

test('runner_sync: only figures, with consent, beyond the login and only while approved', async t => {
  const { call, look, code, exchange, userinfo, rows, store, theater, advance } = await setup(t);
  const fields = { ...asked, scope: 'profile runner_sync' };
  assert.deepEqual((await look(fields)).body.scopes, ['profile', 'runner_sync']);
  for (const scope of ['runner_sync', 'profile runner runner_sync']) assert.equal((await look({ ...asked, scope })).status, 400);
  const plain = await exchange(await code());
  assert.ok(!plain.body.runner_token);
  const runner = token => call('GET', '/oauth/runner', { token });
  const { body } = await exchange(await code(fields));
  const { access_token: login, runner_token: sync } = body;
  assert.equal(body.runner_expires_in, 90 * 86400);
  assert.notEqual(login, sync);
  assert.ok(!JSON.stringify(rows('oauth_tokens')).includes(sync));
  for (const token of [login, plain.body.access_token, 'test-token', undefined]) assert.equal((await runner(token)).status, 401);
  for (const path of ['/oauth/userinfo', '/oauth/picture', '/games/runner/wardrobe', '/snapshot']) assert.equal((await call('GET', path, { token: sync })).status, 401);
  assert.equal((await call('GET', '/oauth/runner', { token: sync, headers: { Origin: site.slice(0, -1) } })).status, 403);
  const figures = () => theater.runnerWardrobe('toni', { roles: true, unique: true }).owned.filter(id => id.startsWith('character.'));
  const owned = figures();
  assert.ok(owned.length > 0);
  assert.deepEqual((await userinfo(login)).body.runner, { owned });
  assert.deepEqual((await runner(sync)).body, { sub: 'toni', runner: { owned } });
  advance(301_000);
  assert.equal((await userinfo(login)).status, 401);
  const account = store.account('toni'), progress = store.get('runnerProgress', account.personId);
  const next = theater.runnerCatalog.items.find(i => i.kind === 'character' && !i.unique && !i.reward && !owned.includes(i.id));
  store.put('runnerProgress', account.personId, { ...progress, owned: [...progress.owned, next.id] });
  const after = await runner(sync);
  assert.ok(after.body.runner.owned.includes(next.id));
  assert.deepEqual(after.body.runner.owned, figures());
  store.saveAccount({ ...account, status: 'suspended' });
  assert.equal((await runner(sync)).status, 403);
  store.saveAccount(account);
  advance(oauthLimits.runnerMs - 301_001);
  assert.equal((await runner(sync)).status, 200);
  advance(1);
  assert.equal((await runner(sync)).status, 401);
});

test('runner_sync: no first run, no enrollment; reused code also revokes sync', async t => {
  const { call, code, exchange, store, advance } = await setup(t);
  const once = await code({ ...asked, scope: 'profile runner_sync' }, 'test-token-neu');
  const { body } = await exchange(once);
  const read = () => call('GET', '/oauth/runner', { token: body.runner_token });
  assert.deepEqual((await read()).body, { sub: 'nele', runner: { owned: [] } });
  assert.equal(store.get('runnerProgress', store.account('nele').personId), null);
  advance(600_000);
  assert.equal((await exchange(once)).status, 400);
  assert.equal((await read()).status, 401);
});

test('the token route takes a form as well as JSON', async t => {
  const { call, code } = await setup(t);
  const form = extra => new URLSearchParams([...Object.entries({ grant_type: 'authorization_code', redirect_uri: site, client_id: 'theaterblatt', code_verifier: verifier }), ...extra]);
  assert.equal((await call('POST', '/oauth/token', { body: form([['code', await code()]]) })).status, 200);
  const twice = await code();
  const repeated = await call('POST', '/oauth/token', { body: form([['code', twice], ['code', twice]]) });
  assert.equal(repeated.status, 400);
  assert.equal(repeated.body.error, 'invalid_request');
  for (const body of ['no json', '[]', 'null', '"text"', '']) {
    const { status, body: answer } = await call('POST', '/oauth/token', { body, headers: { 'Content-Type': 'application/json' } });
    assert.deepEqual([status, answer.error], [400, 'invalid_request'], body);
  }
  const large = await call('POST', '/oauth/token', { body: { code: 'x'.repeat(oauthLimits.bodyBytes) } });
  assert.deepEqual([large.status, large.body.error], [413, 'invalid_request']);
});

test('an unknown client or return address is named as such and gets no code', async t => {
  const { look, confirm, rows, call } = await setup(t);
  const wrong = [
    { client_id: 'fremd' }, { client_id: '' }, { client_id: '__proto__' }, { redirect_uri: '' },
    ...['https://curtainfall.logge.top', 'https://curtainfall.logge.top/x', 'https://curtainfall.logge.top/?a=1', 'https://curtainfall.logge.top/#a', 'http://curtainfall.logge.top/', 'https://CURTAINFALL.logge.top/', 'https://curtainfall.logge.top.evil.example/', 'https://curtainfall.logge.top@evil.example/', 'https://evil.example/?https://curtainfall.logge.top/', 'javascript:alert(1)', 'http://127.0.0.1:9999/'].map(redirect_uri => ({ redirect_uri })),
  ];
  for (const change of wrong) for (const send of [look, confirm]) {
    const { status, body } = await send({ ...asked, ...change });
    assert.deepEqual([status, body.code, Object.keys(body)], [400, 'oauth_client', ['error', 'code']], JSON.stringify(change));
  }
  for (const missing of ['client_id', 'redirect_uri']) {
    const { [missing]: _, ...fields } = asked;
    assert.equal((await look(fields)).body.code, 'oauth_client');
    assert.equal((await confirm(fields)).body.code, 'oauth_client');
  }
  // A repeated field could mean one thing here and another in the app.
  const twice = await call('GET', `/oauth/authorize?${new URLSearchParams(asked)}&redirect_uri=${encodeURIComponent('https://evil.example/')}`, { token: 'test-token' });
  assert.deepEqual([twice.status, twice.body.code], [400, 'oauth_client']);
  assert.equal((await confirm({ ...asked, redirect_uri: [site] })).body.code, 'oauth_client');
  assert.equal(rows('oauth_codes').length, 0);
});

test('every other flaw of the request is refused', async t => {
  const { look, confirm, rows } = await setup(t);
  const wrong = [
    { response_type: 'token' }, { response_type: '' }, { code_challenge_method: 'plain' }, { code_challenge_method: '' },
    { code_challenge: '' }, { code_challenge: challenge.slice(1) }, { code_challenge: `${challenge}A` }, { code_challenge: `${challenge.slice(1)}=` }, { code_challenge: `${challenge.slice(1)}+` },
    { state: '' }, { state: 'x'.repeat(201) }, { state: 'zeile\nzwei' }, { state: 'ä' },
    { scope: '' }, { scope: 'runner' }, { scope: 'profile admin' }, { scope: 'profile  runner' }, { scope: 'PROFILE' },
  ];
  for (const change of wrong) for (const send of [look, confirm]) {
    const { status, body } = await send({ ...asked, ...change });
    assert.deepEqual([status, body.code], [400, 'oauth_request'], JSON.stringify(change));
  }
  for (const missing of ['response_type', 'scope', 'state', 'code_challenge', 'code_challenge_method']) {
    const { [missing]: _, ...fields } = asked;
    assert.equal((await look(fields)).body.code, 'oauth_request', missing);
    assert.equal((await confirm(fields)).body.code, 'oauth_request', missing);
  }
  assert.equal((await confirm({ ...asked, state: { a: 1 } })).body.code, 'oauth_request');
  assert.equal(rows('oauth_codes').length, 0);
  assert.equal((await look({ ...asked, state: 'x'.repeat(200) })).status, 200);
});

test('only an approved account of the ensemble gets a code', async t => {
  const { call, look, confirm, rows, store, code } = await setup(t);
  assert.equal((await call('GET', `/oauth/authorize?${new URLSearchParams(asked)}`)).status, 401);
  assert.equal((await call('POST', '/oauth/authorize', { body: asked })).status, 401);
  assert.equal((await look(asked, 'erfunden')).status, 401);
  // Somebody who waits sees who asked, so the app can offer the way back; there is no code.
  assert.equal((await look(asked, 'test-token-wartet')).status, 200);
  assert.deepEqual([(await confirm(asked, 'test-token-wartet'))].map(x => [x.status, x.body.code]), [[403, 'access']]);
  // The review account of the app stores is approved, but only in its own database.
  assert.equal((await call('GET', '/snapshot', { token: 'test-token-pruefung' })).status, 200);
  assert.deepEqual([(await confirm(asked, 'test-token-pruefung'))].map(x => [x.status, x.body.code]), [[403, 'access']]);
  store.saveAccount({ ...store.account('nele'), status: 'suspended' });
  assert.equal((await confirm(asked, 'test-token-neu')).status, 403);
  assert.equal(rows('oauth_codes').length, 0);
  await code();
  assert.equal(rows('oauth_codes').length, 1);
});

test('a code confirms the login with Google\'s current answer', async t => {
  const calls = [], store = new Store(); t.after(() => store.close());
  const theater = new Theater(store, { bootstrapEmail: 'a@theater.test' }), identity = { uid: 'a', name: 'A', email: 'a@theater.test', email_verified: true };
  theater.session(identity);
  const server = createHttpServer({ theater, oauth: new OAuth({ theater }), verifyToken: async (token, options) => { calls.push(options); return identity; } });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve)); t.after(() => server.close());
  const response = await fetch(`http://127.0.0.1:${server.address().port}/api/mobile/v1/oauth/authorize`, { method: 'POST', headers: { Authorization: 'Bearer x', 'Content-Type': 'application/json' }, body: JSON.stringify(asked) });
  assert.equal(response.status, 200); await response.json();
  assert.deepEqual(calls, [{ fresh: true }]);
});

test('a code lives for a minute, a token for five', async t => {
  const { code, exchange, userinfo, call, advance, signIn } = await setup(t);
  const early = await code(), late = await code();
  advance(59_999);
  const { status, body } = await exchange(early);
  assert.equal(status, 200);
  advance(1);
  assert.deepEqual([(await exchange(late))].map(x => [x.status, x.body.error]), [[400, 'invalid_grant']]);
  advance(299_998);
  assert.equal((await userinfo(body.access_token)).status, 200);
  advance(1);
  const gone = await userinfo(body.access_token);
  assert.deepEqual([gone.status, gone.body.error, gone.headers.get('www-authenticate')], [401, 'invalid_token', 'Bearer error="invalid_token"']);
  assert.equal((await call('GET', '/oauth/picture', { token: body.access_token })).status, 401);
  assert.equal((await userinfo(await signIn())).status, 200);
});

test('a second redemption fails and takes back the token of the first, at any time in its life', async t => {
  const { code, exchange, userinfo, advance, signIn } = await setup(t);
  const other = await signIn();
  for (const [wait, changes] of [[0, {}], [100_000, {}], [0, { code_verifier: 'x'.repeat(43) }]]) {
    const once = await code(), { body } = await exchange(once);
    assert.equal((await userinfo(body.access_token)).status, 200);
    advance(wait);
    const again = await exchange(once, changes);
    assert.deepEqual([again.status, again.body.error, again.body.access_token], [400, 'invalid_grant', undefined]);
    assert.equal((await userinfo(body.access_token)).status, 401);
  }
  assert.equal((await userinfo(other)).status, 200, 'other sign-ins stay');
});

test('redeemed twice at once, no token survives', async t => {
  const { code, exchange, userinfo } = await setup(t);
  const once = await code(), answers = await Promise.all(Array.from({ length: 8 }, () => exchange(once)));
  const won = answers.filter(x => x.status === 200);
  assert.equal(won.length, 1);
  assert.equal((await userinfo(won[0].body.access_token)).status, 401);
});

test('a code belongs to its verifier, return address and client, and one attempt uses it up', async t => {
  const { code, exchange, rows } = await setup(t);
  for (const changes of [{ code_verifier: randomBytes(32).toString('base64url') }, { code_verifier: challenge }, { redirect_uri: local }, { redirect_uri: previousSite }, { redirect_uri: 'https://curtainfall.logge.top' }]) {
    const once = await code(), { status, body } = await exchange(once, changes);
    assert.deepEqual([status, body.error], [400, 'invalid_grant'], JSON.stringify(changes));
    assert.equal((await exchange(once)).body.error, 'invalid_grant', 'the right answer comes too late');
  }
  for (const unknown of ['falsch', randomBytes(32).toString('base64url'), 'x'.repeat(5000)]) assert.equal((await exchange(unknown)).body.error, 'invalid_grant');
  assert.equal(rows('oauth_tokens').length, 0);
});

test('a code of one client is worth nothing to another', async t => {
  const store = new Store(); t.after(() => store.close());
  const theater = new Theater(store, { bootstrapEmail: 'a@theater.test' });
  theater.session({ uid: 'a', name: 'A', email: 'a@theater.test', email_verified: true });
  const oauth = new OAuth({ theater, clients: [...oauthClients, { id: 'zweite', name: 'Zweite', redirectUris: [site] }] });
  const code = new URL(oauth.authorize('a', asked).redirectUri).searchParams.get('code');
  assert.throws(() => oauth.token({ grant_type: 'authorization_code', code, redirect_uri: site, client_id: 'zweite', code_verifier: verifier }, '1'), { error: 'invalid_grant' });
});

test('flawed token requests get the errors of RFC 6749 and leave the code alone', async t => {
  const { code, exchange, call } = await setup(t), once = await code();
  for (const [error, changes] of [
    ['invalid_request', { grant_type: undefined }], ['unsupported_grant_type', { grant_type: 'refresh_token' }], ['unsupported_grant_type', { grant_type: 'password' }],
    ['invalid_request', { client_id: undefined }], ['invalid_client', { client_id: 'fremd' }], ['invalid_client', { client_id: 'constructor' }],
    ['invalid_request', { code: undefined }], ['invalid_request', { code: 5 }], ['invalid_request', { redirect_uri: undefined }],
    ['invalid_request', { code_verifier: undefined }], ['invalid_request', { code_verifier: 'x'.repeat(42) }], ['invalid_request', { code_verifier: 'x'.repeat(129) }], ['invalid_request', { code_verifier: `${'x'.repeat(43)}!` }],
  ]) {
    const { status, body, headers } = await exchange(once, changes);
    assert.deepEqual([status, body.error, Object.keys(body)], [400, error, ['error', 'error_description']], JSON.stringify(changes));
    assert.match(body.error_description, /^[\x20-\x7e]+$/);
    assert.equal(headers.get('cache-control'), 'no-store');
  }
  assert.equal((await exchange(once)).status, 200);
  assert.equal((await call('GET', '/oauth/token')).status, 401);
});

test('failed redemptions are limited per address, good codes always go through', async t => {
  const { code, exchange, advance } = await setup(t);
  for (let i = 0; i < oauthLimits.misses; i++) assert.equal((await exchange('falsch')).status, 400);
  const limited = await exchange('falsch');
  assert.equal(limited.status, 429);
  assert.ok(Number(limited.headers.get('retry-after')) > 0);
  // The site's server calls for everybody: garbage sent through it must not lock the others out.
  assert.equal((await exchange(await code())).status, 200);
  advance(10 * 60_000);
  assert.equal((await exchange('falsch')).status, 400);
});

test('one account gets a limited number of codes, others are not affected', async t => {
  const { confirm } = await setup(t);
  for (let i = 0; i < oauthLimits.codes; i++) assert.equal((await confirm()).status, 200);
  const { status, body, headers } = await confirm();
  assert.deepEqual([status, body.code], [429, 'rate_limited']);
  assert.ok(Number(headers.get('retry-after')) > 0);
  assert.equal((await confirm(asked, 'test-token-neu')).status, 200);
});

test('the two kinds of token never stand in for each other', async t => {
  const { call, signIn, code, userinfo, look, confirm } = await setup(t), token = await signIn();
  for (const wrong of [undefined, 'test-token', await code(), 'x'.repeat(43)]) for (const path of ['/oauth/userinfo', '/oauth/picture']) {
    const { status, body } = await call('GET', path, { token: wrong });
    assert.deepEqual([status, body.error], [401, 'invalid_token'], `${path} ${wrong}`);
  }
  assert.equal((await call('GET', '/oauth/userinfo')).headers.get('www-authenticate'), 'Bearer');
  assert.equal((await call('GET', `/oauth/userinfo?access_token=${token}`)).status, 401);
  for (const [method, path] of [['GET', '/snapshot'], ['GET', '/auth/session'], ['POST', '/auth/session'], ['GET', '/games/runner/wardrobe'], ['PUT', '/profile'], ['POST', '/actions'], ['GET', '/admin/accounts'], ['GET', '/passkeys'], ['POST', '/devices']]) {
    assert.equal((await call(method, path, { token, ...(method === 'GET' ? {} : { body: {} }) })).status, 401, path);
  }
  assert.equal((await look(asked, token)).status, 401);
  assert.equal((await confirm(asked, token)).status, 401);
  assert.equal((await userinfo(token)).status, 200);
});

test('no figures without the scope, none for somebody who never played, and no record for them', async t => {
  const { signIn, userinfo, store, theater, call } = await setup(t);
  const plain = await userinfo(await signIn({ ...asked, scope: 'profile' }));
  assert.deepEqual(plain.body, { sub: 'toni', name: 'Toni Test', picture: true });
  const nele = store.account('nele').personId, me = async () => (await call('GET', '/games/runner/collection', { token: 'test-token-neu' })).body.entries.some(e => e.me === true);
  const token = await signIn(asked, 'test-token-neu');
  assert.deepEqual((await userinfo(token)).body, { sub: 'nele', name: 'Nele Neu', picture: false, runner: { owned: [] } });
  assert.equal(await me(), false);
  assert.equal(store.get('runnerProgress', nele), null);
  const picture = await call('GET', '/oauth/picture', { token });
  assert.deepEqual([picture.status, picture.body.code], [404, 'not_found']);
  // The first run changes that, with the same figures the app shows.
  const { roundId } = theater.runnerStart('nele');
  theater.runnerScore('nele', { roundId, score: 0, meters: 0 });
  assert.equal(await me(), true);
  const { owned } = (await userinfo(token)).body.runner;
  assert.ok(owned.length);
  assert.deepEqual(owned, (await call('GET', '/games/runner/wardrobe?roles=1&unique=1', { token: 'test-token-neu' })).body.owned);
});

test('a picture whose file or entry is gone is no picture', async t => {
  const { signIn, userinfo, store, call, media } = await setup(t), token = await signIn();
  const id = store.get('members', store.account('toni').personId).avatarId, entry = store.get('media', id);
  media.directory = `${media.directory}-weg`;
  assert.equal((await call('GET', '/oauth/picture', { token })).status, 404);
  store.put('media', id, { ...entry, hidden: true });
  assert.equal((await userinfo(token)).body.picture, false);
  assert.equal((await call('GET', '/oauth/picture', { token })).status, 404);
});

test('approval counts at every step, not only at the first', async t => {
  const { signIn, code, exchange, userinfo, call, store } = await setup(t), token = await signIn(), once = await code();
  const account = store.account('toni');
  store.saveAccount({ ...account, status: 'suspended' });
  for (const path of ['/oauth/userinfo', '/oauth/picture']) assert.deepEqual([(await call('GET', path, { token }))].map(x => [x.status, x.body.code]), [[403, 'access']]);
  assert.equal((await exchange(once)).body.error, 'invalid_grant');
  store.saveAccount(account);
  assert.equal((await userinfo(token)).status, 200);
  store.put('members', account.personId, { ...store.get('members', account.personId), active: false });
  assert.equal((await userinfo(token)).status, 403);
});

test('codes and tokens are kept as hashes only and leave with the account or their time', async t => {
  const { signIn, code, rows, theater, store, advance, userinfo } = await setup(t);
  const token = await signIn(), open = await code(), dump = JSON.stringify([rows('oauth_codes'), rows('oauth_tokens'), rows('audit')]);
  assert.equal(rows('oauth_codes').length, 2); assert.equal(rows('oauth_tokens').length, 1);
  assert.ok(!dump.includes(token) && !dump.includes(open));
  assert.deepEqual(rows('audit').filter(x => x.action === 'oauth.authorize').map(x => [x.actor, x.subject]), [['toni', 'theaterblatt'], ['toni', 'theaterblatt']]);
  await signIn(asked, 'test-token-neu');
  await theater.deleteAccount('leitung', 'toni', store.account('toni').version);
  assert.deepEqual(rows('oauth_codes').map(x => x.uid), ['nele']);
  assert.deepEqual(rows('oauth_tokens').map(x => x.uid), ['nele']);
  assert.equal((await userinfo(token)).status, 401);
  // The next sign-in and the daily clean-up both remove what is past its time.
  advance(300_000);
  await code(asked, 'test-token-neu');
  assert.deepEqual([rows('oauth_codes').length, rows('oauth_tokens').length], [1, 0]);
  await purgeExpired(theater, { now: new Date(Date.now() + 86_400_000) });
  assert.equal(rows('oauth_codes').length, 0);
});

test('nothing of a code, token or request reaches the log', async t => {
  const lines = [], keep = {};
  for (const level of ['log', 'warn', 'error']) { keep[level] = console[level]; console[level] = (...args) => lines.push(args.join(' ')); }
  t.after(() => Object.assign(console, keep));
  const { signIn, code, exchange, userinfo, look, call } = await setup(t), token = await signIn(), once = await code();
  await exchange(once); await exchange(once); await userinfo(token); await userinfo('x'.repeat(43)); await look({ ...asked, client_id: 'fremd' }); await call('GET', '/snapshot', { token });
  const text = lines.join('\n');
  for (const secret of [token, once, verifier, challenge, asked.state]) assert.ok(!text.includes(secret));
});

test('browsers of other sites get nothing, and no frame can hold the page', async t => {
  const { origin, call, code, signIn } = await setup(t), token = await signIn(), once = await code();
  for (const from of ['https://curtainfall.logge.top', 'null', origin]) {
    const redeem = await call('POST', '/oauth/token', { headers: { Origin: from }, body: { grant_type: 'authorization_code', code: once, redirect_uri: site, client_id: 'theaterblatt', code_verifier: verifier } });
    assert.equal(redeem.status, 403, from);
    const read = await call('GET', '/oauth/userinfo', { token, headers: { Origin: from } });
    assert.equal(read.status, 403, from);
    if (from !== origin) assert.equal(read.headers.get('access-control-allow-origin'), null);
  }
  assert.equal((await call('OPTIONS', '/oauth/userinfo', { headers: { Origin: 'https://curtainfall.logge.top' } })).status, 403);
  for (const path of ['/oauth/authorize', `/oauth/authorize?${new URLSearchParams(asked)}`, '/oauth/authorize/', '/oauth%2Fauthorize']) {
    const page = await fetch(origin + path);
    assert.equal(page.status, 200, path);
    assert.match(page.headers.get('content-type'), /^text\/html/);
    assert.equal(page.headers.get('x-frame-options'), 'DENY', path);
    assert.equal(page.headers.get('content-security-policy'), "frame-ancestors 'none'", path);
    assert.match(page.headers.get('cache-control'), /no-store/);
    assert.equal(page.headers.get('referrer-policy'), 'same-origin');
    await page.arrayBuffer();
  }
  const start = await fetch(origin); await start.arrayBuffer();
  assert.equal(start.headers.get('x-frame-options'), null, 'the rest of the app stays as it was');
});

test('config tells other sites that there is a way, and only then', async t => {
  const { call } = await setup(t);
  assert.deepEqual((await call('GET', '/config')).body.oauth, { authorizePath: '/oauth/authorize', runnerSync: true });
  const store = new Store(); t.after(() => store.close());
  const server = createHttpServer({ theater: new Theater(store), verifyToken: async () => { throw new Error('no'); } });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve)); t.after(() => server.close());
  const base = `http://127.0.0.1:${server.address().port}/api/mobile/v1`;
  assert.equal((await (await fetch(`${base}/config`)).json()).oauth, undefined);
  const missing = await fetch(`${base}/oauth/token`, { method: 'POST', body: '{}' }); await missing.arrayBuffer();
  assert.equal(missing.status, 401);
});

test('local return addresses come only from the environment, never into production', t => {
  const store = new Store(); t.after(() => store.close());
  const theater = new Theater(store), uris = env => oauthFromEnvironment(theater, env).clients.get('theaterblatt').redirectUris;
  assert.deepEqual(uris({}), [site, previousSite]);
  assert.deepEqual(uris({ OAUTH_EXTRA_REDIRECT_URIS: `theaterblatt=${local}, theaterblatt=http://localhost:5000/` }), [site, previousSite, local, 'http://localhost:5000/']);
  assert.deepEqual(uris({ NODE_ENV: 'production' }), [site, previousSite]);
  for (const env of [{ OAUTH_EXTRA_REDIRECT_URIS: `theaterblatt=${local}`, NODE_ENV: 'production' }, ...['fremd=https://x.example/', 'https://x.example/', 'theaterblatt=http://x.example/', 'theaterblatt=https://x.example', 'theaterblatt=https://x.example/?a=1', 'theaterblatt=https://x.example/#a', 'theaterblatt=javascript:alert(1)'].map(OAUTH_EXTRA_REDIRECT_URIS => ({ OAUTH_EXTRA_REDIRECT_URIS }))]) assert.throws(() => uris(env), JSON.stringify(env));
  assert.deepEqual(oauthClients.flatMap(client => client.redirectUris).filter(uri => !uri.startsWith('https:')), []);
});

test('the test server refuses to run in production', async t => {
  const before = process.env.NODE_ENV; process.env.NODE_ENV = 'production';
  t.after(() => { if (before === undefined) delete process.env.NODE_ENV; else process.env.NODE_ENV = before; });
  await assert.rejects(startOAuthDev(), /tests only/);
});

import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, mkdir, readFile, writeFile, rm, readdir } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';
import { runInNewContext } from 'node:vm';
import sharp from 'sharp';
import { createHttpServer } from '../src/http.mjs';
import { writePwaWorker } from '../../tool/pwa-assets.mjs';
import { versionWebAssetPaths } from '../../tool/web-asset-paths.mjs';

const source = name => new URL('../../web/' + name, import.meta.url);
async function temporary(t) {
  const directory = await mkdtemp(join(tmpdir(), 'theater-pwa-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  return directory;
}

test('install manifest and brand icons have a stable identity and valid platform sizes', async () => {
  const manifest = JSON.parse(await readFile(source('manifest.json'), 'utf8'));
  assert.equal(manifest.id, '/');
  assert.equal(manifest.start_url, '/');
  assert.equal(manifest.scope, '/');
  assert.equal(manifest.display, 'standalone');
  assert.equal(manifest.prefer_related_applications, false);
  for (const size of [192, 512]) for (const purpose of ['any', 'maskable']) {
    const icon = manifest.icons.find(icon => icon.sizes === `${size}x${size}` && (icon.purpose ?? 'any') === purpose);
    assert(icon, `Missing ${size}px ${purpose} icon`);
    const metadata = await sharp(await readFile(source(icon.src))).metadata();
    assert.equal(metadata.width, size); assert.equal(metadata.height, size);
    assert.equal(metadata.format, 'png');
  }
  const index = await readFile(source('index.html'), 'utf8');
  assert(index.includes('name="apple-mobile-web-app-capable" content="yes"'));
  assert(index.includes('name="theme-color"'));
});

test('public build cache changes with asset contents and remains stable when finalized twice', async t => {
  const directory = await temporary(t);
  for (const dir of ['assets/assets/auth', 'assets/assets/games/stage_runner', 'canvaskit', 'vendor']) await mkdir(join(directory, dir), {recursive: true});
  const fixtures = {
    'index.html': '<meta name="theater-pwa-version" content="development"><script src="vendor/passkeys.js"></script>',
    'vendor/passkeys.js': 'passkey bridge',
    'privacy.html': 'privacy', 'manifest.json': '{"icons":[]}',
    'main.1234.dart.js': 'main', 'pwa.1234.js': 'install',
    'assets/FontManifest.json': 'fonts', 'assets/font.ttf': 'font version one',
    'assets/assets/auth/no_bots.webp': 'picture',
    'assets/assets/games/stage_runner/music.mp3': 'tune',
    'canvaskit/canvaskit.wasm': 'renderer', 'canvaskit/skwasm.wasm': 'unused renderer',
    'firebase-web-config.js': 'client config',
    'firebase-messaging-sw.js': "importScripts('https://www.gstatic.com/firebasejs/12.18.0/firebase-app-compat.js')",
  };
  for (const [path, bytes] of Object.entries(fixtures)) await writeFile(join(directory, path), bytes);
  const root = pathToFileURL(directory + '/');
  const entries = {main: 'main.1234.dart.js', pwa: 'pwa.1234.js'};
  const first = await writePwaWorker(root, entries);
  assert.deepEqual(await writePwaWorker(root, entries), first);
  const worker = await readFile(join(directory, first.worker), 'utf8');
  assert(worker.includes('/assets/font.ttf'));
  assert(worker.includes('/vendor/passkeys.js'), 'the plugin bridge must survive an offline start');
  // The first screen's picture is small and works offline.
  assert(worker.includes('/assets/assets/auth/no_bots.webp'));
  assert(worker.includes('/canvaskit/canvaskit.wasm'));
  assert(!worker.includes('/canvaskit/skwasm.wasm'));
  assert(!worker.includes('/firebase-web-config.js'));
  // The game's pictures and sounds load on demand only.
  assert(!worker.includes('games/stage_runner'));
  assert(worker.includes('https://www.gstatic.com/firebasejs/12.18.0/firebase-auth.js'));
  await writeFile(join(directory, 'assets/font.ttf'), 'font version two');
  assert.notEqual((await writePwaWorker(root, entries)).version, first.version);
  const paths = await versionWebAssetPaths(root);
  await writePwaWorker(root,entries,paths);
  const versionedWorker=await readFile(join(directory,first.worker),'utf8');
  assert(versionedWorker.includes('/'+paths.assetBase+'assets/font.ttf'));
  assert(versionedWorker.includes('/'+paths.canvasKitBaseUrl+'canvaskit.wasm'));
  assert(!versionedWorker.includes('"/assets/font.ttf"'));
  assert(!versionedWorker.includes('games/stage_runner'));
});

test('asset URLs change with font contents while renderer URLs and prior files remain stable', async t => {
  const directory = await temporary(t);
  await mkdir(join(directory,'assets/fonts'),{recursive:true});
  await mkdir(join(directory,'canvaskit'));
  await writeFile(join(directory,'assets/fonts/icons.otf'),'old font');
  await writeFile(join(directory,'canvaskit/canvaskit.wasm'),'renderer');
  const root=pathToFileURL(directory+'/');
  const old=await versionWebAssetPaths(root);
  assert.deepEqual(await versionWebAssetPaths(root),old);
  await writeFile(join(directory,'assets/fonts/icons.otf'),'new font');
  const next=await versionWebAssetPaths(root);
  assert.notEqual(next.assetBase,old.assetBase);
  assert.equal(next.canvasKitBaseUrl,old.canvasKitBaseUrl);
  assert.equal(await readFile(join(directory,old.assetBase,'assets/fonts/icons.otf'),'utf8'),'old font');
  assert.equal(await readFile(join(directory,next.assetBase,'assets/fonts/icons.otf'),'utf8'),'new font');
});

const ORIGIN = 'https://theater.example';
const cacheKey = key => typeof key === 'string' ? new URL(key, ORIGIN).href : key.url;
/** The page as version-web.mjs writes it: it names the version its files belong to. */
const pageOf = version => `<meta name="theater-pwa-version" content="${version}">offline app`;
const basic = (body, init) => Object.defineProperty(new Response(body, init), 'type', {value: 'basic'});
function workerRuntime({networkFails = false, installFails = false, userAgent = '', network = null, seed = {}, timeoutMs = null, pages = [], installed = pageOf('new'), stores = new Map([['unrelated-private-cache', new Map()], ['theater-app-shell-old', new Map()]])} = {}) {
  const handlers = {};
  for (const [name, entries] of Object.entries(seed)) {
    stores.set(name, new Map(Object.entries(entries).map(([key, body]) => [cacheKey(key), new Response(body)])));
  }
  const removed = [], additions = [], fetched = [];
  let skipped = false, claimed = false, preload = null;
  const cache = async name => {
    if (!stores.has(name)) stores.set(name, new Map());
    const store = () => stores.get(name);
    return {
      addAll: async requests => { additions.push(...requests); if (installFails) throw new Error('Unavailable asset'); for (const added of requests) store().set(cacheKey(added), new Response(new URL(added.url).pathname === '/index.html' ? installed : 'installed ' + new URL(added.url).pathname)); },
      match: async key => store()?.get(cacheKey(key))?.clone(),
      // Like the Cache API, a new entry for an existing key moves to the end of keys().
      put: async (key, response) => { store().delete(cacheKey(key)); store().set(cacheKey(key), response.clone()); },
      keys: async () => [...store().keys()].map(url => new Request(url)),
      delete: async key => store().delete(cacheKey(key)),
    };
  };
  const context = {
    URL, Request, Response, Headers, MessageChannel, WebAssembly, TextEncoder, TextDecoder, atob, crypto,
    setTimeout: (callback, ms, ...args) => setTimeout(callback, timeoutMs ?? ms, ...args), clearTimeout,
    self: {location: {origin: ORIGIN}, navigator: {userAgent}, addEventListener: (name, handler) => { handlers[name] = handler; }, skipWaiting: async () => { skipped = true; }, clients: {claim: async () => { claimed = true; }, matchAll: async () => pages},
      registration: {navigationPreload: {enable: async () => { preload = true; }, disable: async () => { preload = false; }}}},
    caches: {open: cache, keys: async () => [...stores.keys()], delete: async key => { removed.push(key); return stores.delete(key); },
      match: async (key, {cacheName} = {}) => { for (const [name, store] of stores) { const hit = (!cacheName || name === cacheName) && store.get(cacheKey(key)); if (hit) return hit.clone(); } }},
    fetch: async request => {
      fetched.push(request);
      if (network) return network(request);
      if (networkFails) throw new Error('Offline');
      return basic('current network app');
    },
  };
  return {handlers, context, removed, additions, fetched, stores, skipped: () => skipped, claimed: () => claimed, preload: () => preload};
}
async function loadWorker(options = {}) {
  const runtime = workerRuntime(options);
  let script = await readFile(source('theater-service-worker.js'), 'utf8');
  script = script.replace("{version: 'development', assets: []}", JSON.stringify(options.build ?? {version: 'new', assets: ['/index.html', '/main.js'], fresh: ['/index.html']}));
  runInNewContext(script, runtime.context);
  return runtime;
}
async function lifecycle(runtime, type) {
  let operation;
  runtime.handlers[type]({waitUntil: promise => { operation = promise; }});
  return operation;
}
// Returns the response promise (undefined when the worker leaves the request to the browser);
// `waits` collects what the worker keeps running in the background.
function request(runtime, path, extra = {}, waits = []) {
  let response;
  runtime.handlers.fetch({request: {url: ORIGIN + path, method: 'GET', mode: 'cors', headers: new Headers(), ...extra}, respondWith: promise => { response = promise; }, waitUntil: promise => { waits.push(promise); }});
  return response;
}

test('worker completes public precache and only removes its own old app caches', async () => {
  const runtime = await loadWorker();
  await lifecycle(runtime, 'install'); await lifecycle(runtime, 'activate');
  assert(runtime.skipped()); assert(runtime.claimed());
  // Workers of earlier versions switched the preload on, and it would ask the server at every start.
  assert.equal(runtime.preload(), false);
  assert.deepEqual(runtime.removed, ['theater-app-shell-old']);
  assert(runtime.stores.has('unrelated-private-cache'));
  assert(runtime.additions.every(request => request.credentials === 'omit'));
});
test('incomplete precache is rejected while the previous working version stays intact', async () => {
  const runtime = await loadWorker({installFails: true});
  await assert.rejects(lifecycle(runtime, 'install'), /Unavailable asset/);
  assert(!runtime.skipped());
  assert(runtime.stores.has('theater-app-shell-old'));
  assert(!runtime.stores.has('theater-app-shell-new'));
});
test('install copies unchanged hashed files from the previous version and reloads only unhashed ones', async () => {
  const h = '0123456789abcdef';
  const build = {version: 'new', assets: ['/index.html', '/manifest.json', `/web-assets/${h}/assets/font.ttf`, `/web-assets/${'f'.repeat(16)}/assets/logo.png`], fresh: ['/index.html', '/manifest.json'],
    renderers: {canvaskit: [`/main.${h}.dart.js`, `/web-renderer/${h}/canvaskit.js`, `/web-renderer/${h}/canvaskit.wasm`]}};
  const runtime = await loadWorker({build, userAgent: 'Safari', seed: {'theater-app-shell-old': {
    '/index.html': 'old app', '/manifest.json': 'old manifest', [`/web-assets/${h}/assets/font.ttf`]: 'font',
    [`/main.${h}.dart.js`]: 'main', [`/web-renderer/${h}/canvaskit.js`]: 'engine', [`/web-renderer/${h}/canvaskit.wasm`]: 'wasm',
  }}});
  await lifecycle(runtime, 'install');
  // Only the unhashed entry points and the one new file are downloaded.
  assert.deepEqual(runtime.additions.map(request => [new URL(request.url).pathname, request.cache]),
    [['/index.html', 'reload'], ['/manifest.json', 'reload'], [`/web-assets/${'f'.repeat(16)}/assets/logo.png`, 'default']]);
  assert.equal(runtime.fetched.length, 0);
  const current = runtime.stores.get('theater-app-shell-new');
  for (const path of [`/main.${h}.dart.js`, `/web-renderer/${h}/canvaskit.wasm`, `/web-assets/${h}/assets/font.ttf`]) assert(current.has(ORIGIN + path), path);
  assert.equal(await current.get(ORIGIN + `/web-renderer/${h}/canvaskit.wasm`).clone().text(), 'wasm');
  assert.equal(await current.get(ORIGIN + '/index.html').clone().text(), pageOf('new'));
});
test('API, authorized media and mutations bypass the worker; without a cached app navigation uses the server', async () => {
  const runtime = await loadWorker({seed: {'theater-app-shell-new': {'/main.js': 'cached main'}}});
  assert.equal(request(runtime, '/api/mobile/v1/snapshot'), undefined);
  assert.equal(request(runtime, '/main.js', {headers: new Headers({Authorization: 'Bearer synthetic-test'})}), undefined);
  assert.equal(request(runtime, '/main.js', {method: 'POST'}), undefined);
  assert.equal(request(runtime, '/missing.js'), undefined);
  assert.equal(await (await request(runtime, '/main.js')).text(), 'cached main');
  assert.equal(await (await request(runtime, '/', {mode: 'navigate'})).text(), 'current network app');
  // Other private API files, even with a version, stay with the network.
  assert.equal(request(runtime, '/api/mobile/v1/media/abc/?v=1', {headers: new Headers({Authorization: `Bearer ${jwt('member')}`})}), undefined);
  // The admins' pictures of unreleased and secret skins never reach the wardrobe's cache.
  assert.equal(request(runtime, '/api/mobile/v1/admin/runner/skins/character-secret.webp?v=abc123', {headers: new Headers({Authorization: `Bearer ${jwt('admin')}`})}), undefined);
});
test('worker precaches the renderer the Flutter loader starts with and keeps another one once loaded', async () => {
  const build = {version: 'new', assets: ['/index.html'], fresh: ['/index.html'], renderers: {
    canvaskit: ['/main.1.dart.js', '/r/canvaskit.js', '/r/canvaskit.wasm'],
    chromium: ['/main.1.dart.js', '/r/chromium/canvaskit.js', '/r/chromium/canvaskit.wasm'],
    skwasm: ['/main.1.dart.mjs', '/main.1.dart.wasm', '/r/skwasm.js', '/r/skwasm.wasm'],
  }};
  const precached = async userAgent => {
    const runtime = await loadWorker({build, userAgent});
    await lifecycle(runtime, 'install');
    return runtime.additions.map(request => new URL(request.url).pathname);
  };
  const chrome = await precached('Mozilla/5.0 (Linux; Android 15) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0.0.0 Mobile Safari/537.36');
  assert.deepEqual(chrome, ['/index.html', ...build.renderers.skwasm]);
  const safari = await precached('Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1');
  assert.deepEqual(safari, ['/index.html', ...build.renderers.canvaskit]);
  // Chrome on iOS is WebKit as well.
  assert.deepEqual(await precached('Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/141.0 Mobile/15E148 Safari/604.1'), safari);
  const runtime = await loadWorker({build, userAgent: 'Safari'});
  await lifecycle(runtime, 'install');
  assert.equal(await (await request(runtime, '/main.1.dart.wasm')).text(), 'current network app');
  await new Promise(resolve => setTimeout(resolve));
  assert(runtime.stores.get('theater-app-shell-new').has('https://theater.example/main.1.dart.wasm'));
  assert.equal(request(runtime, '/r/skwasm_heavy.wasm'), undefined);
});
const START = 'theater-app-shell-start-new';
/** What pwa.js does once Flutter shows its first picture, in the page of [version]. */
const firstPicture = (runtime, version = 'new') => runtime.stores.delete('theater-app-shell-start-' + version);
/** Opens the app: the page it gets, after everything the worker does in the background. */
async function open(runtime, path = '/') {
  const waits = [], response = await request(runtime, path, {mode: 'navigate'}, waits);
  await Promise.all(waits);
  return response.text();
}

test('an installed app starts from its cache without asking the server, including a deep link', async () => {
  for (const options of [{}, {networkFails: true}]) {
    const runtime = await loadWorker(options);
    await lifecycle(runtime, 'install');
    for (const path of ['/', '/events/123', '/index.html', '/?source=pwa']) {
      assert.equal(await open(runtime, path), pageOf('new'), path);
      firstPicture(runtime);
    }
    assert.equal(runtime.fetched.length, 0);
  }
  // The first visit has nothing kept yet.
  const first = await loadWorker();
  assert.equal(await open(first), 'current network app');
  assert(!first.stores.has(START));
});
test('the page that confirms a sign-in for another site always comes from the server', async () => {
  const runtime = await loadWorker({seed: {'theater-app-shell-new': {'/index.html': pageOf('new')}}});
  for (const path of ['/oauth/authorize', '/oauth/authorize?client_id=theaterblatt&state=x']) assert.equal(request(runtime, path, {mode: 'navigate'}), undefined, path);
  // Only this address: the app does not know any other as that page.
  for (const path of ['/oauth/authorize/', '/oauth', '/?next=/oauth/authorize']) {
    assert.equal(await open(runtime, path), pageOf('new'), path);
    firstPicture(runtime);
  }
});
test('a version from before that page is made to open it anew, one that knows it stays', async () => {
  const opened = [], asked = 'https://theater.example/oauth/authorize?state=x';
  const page = (url, answers) => ({url, postMessage: (message, [port]) => { assert.deepEqual({...message}, {type: 'theater-authorize-known'}); if (answers) port.postMessage(true); }, navigate: async to => { opened.push(to); }});
  const pages = [page(asked, false), page(`${asked}2`, true), page('https://theater.example/', false)];
  const runtime = await loadWorker({pages, timeoutMs: 50, seed: {'theater-app-shell-old': {'/index.html': pageOf('old')}}});
  await lifecycle(runtime, 'install'); await lifecycle(runtime, 'activate');
  assert.deepEqual(opened, [asked]);
  // The first worker on a device finds only pages that came from the server.
  const first = await loadWorker({pages, timeoutMs: 50, stores: new Map()});
  await lifecycle(first, 'install'); await lifecycle(first, 'activate');
  assert.equal(opened.length, 1);
  // A browser that cannot do it keeps the page, and the new version starts all the same.
  const refusing = await loadWorker({pages: [{url: asked, postMessage: () => {}}], timeoutMs: 50, seed: {'theater-app-shell-old': {'/index.html': pageOf('old')}}});
  await lifecycle(refusing, 'install'); await lifecycle(refusing, 'activate');
  assert(refusing.claimed());
});
test('the page answers a new worker that it knows the address', async () => {
  const page = pageRuntime(), answers = [];
  runInNewContext(await readFile(source('pwa.js'), 'utf8'), {window: page.window, navigator: page.navigator});
  const ports = [{postMessage: value => answers.push(value)}];
  page.fire('worker message', {data: {isFirebaseMessaging: true}, ports});
  page.fire('worker message', {data: null, ports});
  assert.deepEqual(answers, []);
  page.fire('worker message', {data: {type: 'theater-authorize-known'}, ports});
  assert.deepEqual(answers, [true]);
});
test('pages that are files of their own still come from the server first', async () => {
  const runtime = await loadWorker();
  await lifecycle(runtime, 'install');
  for (const path of ['/shader-check.html', '/privacy.html']) assert.equal(await open(runtime, path), 'current network app', path);
  assert(!runtime.stores.has(START));
});

test('after a start that never got to a picture the page comes from the server', async () => {
  // A version whose page does not start, delivered to everyone; the next one repairs it.
  let served = pageOf('new');
  const runtime = await loadWorker({network: () => basic(served)});
  await lifecycle(runtime, 'install');
  assert.equal(await open(runtime), pageOf('new'));
  assert.equal(runtime.fetched.length, 0);
  served = pageOf('repaired');
  // This worker still belongs to the broken version, and yet the second start is the repaired one.
  assert.equal(await open(runtime), pageOf('repaired'));
  // The repaired page works, but the broken version's worker stays in charge until the next one is installed:
  // it must not go back to its own page.
  firstPicture(runtime, 'repaired');
  assert.equal(await open(runtime), pageOf('repaired'));
  // Only a picture of its own version counts.
  firstPicture(runtime);
  assert.equal(await open(runtime), pageOf('new'), 'the cache is trusted again');
});
test('there a slow server gives way to the cached app, and its answer still completes', async () => {
  let answer;
  const pending = new Promise(resolve => { answer = resolve; });
  const runtime = await loadWorker({network: () => pending, timeoutMs: 0});
  await lifecycle(runtime, 'install');
  await open(runtime);
  const waits = [];
  assert.equal(await (await request(runtime, '/events/123', {mode: 'navigate'}, waits)).text(), pageOf('new'));
  assert.equal(waits.length, 1);
  answer(basic('late app'));
  await Promise.all(waits);
  const offline = await loadWorker({networkFails: true});
  await lifecycle(offline, 'install');
  for (let i = 0; i < 3; i++) assert.equal(await open(offline), pageOf('new'));
});
test('a server error on navigation gives way to the cached app shell, the error page stays the last resort', async () => {
  const status = code => () => basic('server says ' + code, {status: code});
  const runtime = await loadWorker({network: status(502)});
  await lifecycle(runtime, 'install');
  await open(runtime);
  assert.equal(await open(runtime, '/events/123'), pageOf('new'));
  assert.equal(runtime.fetched.length, 1);
  // Without a cached shell the answer itself is all there is.
  const uncached = await loadWorker({network: status(503)});
  const error = await request(uncached, '/', {mode: 'navigate'});
  assert.equal(error.status, 503);
  assert.equal(await error.text(), 'server says 503');
  // Only 5xx: the server's other answers still count.
  const missing = await loadWorker({network: status(404)});
  await lifecycle(missing, 'install');
  await open(missing);
  assert.equal((await request(missing, '/privacy', {mode: 'navigate'})).status, 404);
});

test('a new version shows at the next start, and the page still open keeps the files of its own', async () => {
  const h = 'a'.repeat(16), part = `/main.${h}.part.js`;
  const runtime = await loadWorker({pages: [{id: 'open page'}], network: () => basic('gone', {status: 404}), seed: {
    'theater-app-shell-old': {'/index.html': pageOf('old')},
    'theater-app-shell-previous': {'/index.html': pageOf('previous'), [part]: 'part of the previous version'},
  }});
  await lifecycle(runtime, 'install'); await lifecycle(runtime, 'activate');
  assert.deepEqual(runtime.removed, ['theater-app-shell-old']);
  // The server has deleted the old files, the open page may still load them.
  assert.equal(await (await request(runtime, part)).text(), 'part of the previous version');
  assert.equal(runtime.fetched.length, 0);
  assert.equal(await open(runtime), pageOf('new'));
  // The next worker finds no page of an older version open any more.
  const next = await loadWorker({build: {version: 'newer', assets: ['/index.html'], fresh: ['/index.html']}, installed: pageOf('newer')});
  next.stores.clear();
  for (const [name, store] of runtime.stores) next.stores.set(name, store);
  await lifecycle(next, 'install'); await lifecycle(next, 'activate');
  assert.deepEqual([...next.stores.keys()].filter(name => name.startsWith('theater-app-shell-')), ['theater-app-shell-newer']);
});
test('as long as a new version fails to install the server is asked first, with the cache behind it', async () => {
  const build = version => ({version, assets: ['/index.html', '/main.js'], fresh: ['/index.html']});
  const mark = 'theater-app-shell-start-current';
  let answer = () => basic(pageOf('new'));
  const options = {network: () => answer(), timeoutMs: 0};
  const current = await loadWorker({...options, build: build('current'), installed: pageOf('current'), stores: new Map()});
  await lifecycle(current, 'install'); await lifecycle(current, 'activate');
  const {stores} = current;
  /** A start as pwa.js sees it: the first picture, then the attempt to install the new version. */
  async function start(installFails = true) {
    const page = await open(current);
    firstPicture(current, page === pageOf('new') ? 'new' : 'current');
    const next = await loadWorker({...options, build: build('new'), installFails, stores});
    if (installFails) await assert.rejects(lifecycle(next, 'install'), /Unavailable asset/);
    else { await lifecycle(next, 'install'); await lifecycle(next, 'activate'); }
    return {page, next};
  }

  assert.equal((await start()).page, pageOf('current'), 'the first start does not wait for the server');
  assert.equal(current.fetched.length, 0);
  for (let i = 0; i < 3; i++) assert.equal((await start()).page, pageOf('new'));
  assert.equal(current.fetched.length, 3);
  // Without an answer the version in use starts, be it offline, slow or an error.
  for (const failure of [() => { throw new Error('Offline'); }, () => basic('Bad gateway', {status: 502}), () => new Promise(() => {})]) {
    answer = failure;
    // Not open(): it also waits for the answer that comes after the page.
    assert.equal(await (await request(current, '/', {mode: 'navigate'})).text(), pageOf('current'));
    assert(stores.has(mark), 'the attempt after the next picture is still ahead');
  }
  // Offline there is no attempt either, and the start after that one asks nobody.
  firstPicture(current, 'current');
  const asked = current.fetched.length;
  assert.equal(await open(current), pageOf('current'));
  assert.equal(current.fetched.length, asked);

  // Once it is installed, the new version starts from its cache.
  answer = () => basic(pageOf('new'));
  const {next} = await start(false);
  assert(!stores.has(mark));
  assert.equal(await open(next), pageOf('new'));
  assert.equal(next.fetched.length, 0);
});
test('a file neither the browser nor the server has any more sends the next start to the server', async () => {
  const waits = [], gone = '/main.' + 'b'.repeat(16) + '.part.js';
  const runtime = await loadWorker({network: () => basic('gone', {status: 404})});
  await lifecycle(runtime, 'install');
  assert.equal((await request(runtime, gone, {}, waits)).status, 404);
  await Promise.all(waits);
  assert(runtime.stores.has(START));
  // The game's pictures and sounds, also of other versions, stay with the browser: audio asks for ranges.
  assert.equal(request(runtime, `/web-assets/${'b'.repeat(16)}/assets/assets/games/stage_runner/music.mp3`), undefined);
  assert.equal(request(runtime, '/web-assets/old/assets/font.ttf'), undefined);
});
test('a version the server replaces while it installs is given up, and the previous one stays', async () => {
  const runtime = await loadWorker({installed: pageOf('newer still')});
  await assert.rejects(lifecycle(runtime, 'install'), /another version/);
  assert(!runtime.skipped());
  assert(runtime.stores.has('theater-app-shell-old'));
  assert(!runtime.stores.has('theater-app-shell-new'));
});
test('installing the same version again downloads nothing and never drops what is in use', async () => {
  const build = {version: 'new', assets: ['/index.html', '/manifest.json', '/font.ttf'], fresh: ['/index.html', '/manifest.json']};
  const complete = {'/index.html': pageOf('new'), '/manifest.json': 'manifest', '/font.ttf': 'font'};
  const again = await loadWorker({build, seed: {'theater-app-shell-new': complete}});
  await lifecycle(again, 'install');
  assert.equal(again.additions.length, 0);
  assert(again.skipped());
  // Cut short before: only the rest is loaded. A failure leaves the files there are.
  const {'/font.ttf': _, ...partial} = complete;
  const resumed = await loadWorker({build, seed: {'theater-app-shell-new': partial}});
  await lifecycle(resumed, 'install');
  assert.deepEqual(resumed.additions.map(added => new URL(added.url).pathname), ['/font.ttf']);
  const failed = await loadWorker({build, installFails: true, seed: {'theater-app-shell-new': partial}});
  await assert.rejects(lifecycle(failed, 'install'), /Unavailable asset/);
  assert.equal(await open(failed), pageOf('new'));
  // A page of another version in there is replaced at the next attempt.
  const mixed = await loadWorker({build, seed: {'theater-app-shell-new': {...complete, '/index.html': pageOf('newer')}}});
  await assert.rejects(lifecycle(mixed, 'install'), /another version/);
  await lifecycle(mixed, 'install');
  assert.equal(await open(mixed), pageOf('new'));
});

const jwt = (sub, extra = {}) => ['eyJhbGciOiJSUzI1NiJ9', Buffer.from(JSON.stringify({sub, ...extra})).toString('base64url'), 'c2lnbmF0dXJl'].join('.');
const skinName = sub => 'theater-skins-v1-' + createHash('sha256').update(sub).digest('hex');
function skinNetwork(cacheControl = 'private, max-age=31536000, immutable') {
  let served = 0;
  const network = request => {
    served++;
    return basic(`picture ${served} for ${new URL(request.url).pathname}`, {headers: {'Content-Type': 'image/webp', 'Cache-Control': cacheControl, Vary: 'Authorization, Origin', 'Server-Timing': 'auth;dur=2, app;dur=3'}});
  };
  return {network, served: () => served};
}
const skin = (runtime, file, token, extra = {}) => {
  const waits = [];
  const response = request(runtime, `/api/mobile/v1/games/runner/skins/${file}/?v=abc123`, {headers: new Headers({Authorization: `Bearer ${token}`, ...extra}), mode: 'cors'}, waits);
  return {response, settled: async () => { await response; await Promise.all(waits); }};
};

test('wardrobe pictures come from a per-account cache, also with a renewed token', async () => {
  const net = skinNetwork();
  const runtime = await loadWorker({network: net.network});
  const first = skin(runtime, 'character-anna.webp', jwt('member-a', {iat: 1}));
  const fromServer = await first.response;
  assert.equal(await fromServer.text(), 'picture 1 for /api/mobile/v1/games/runner/skins/character-anna.webp/');
  assert.equal(fromServer.headers.get('Server-Timing'), 'auth;dur=2, app;dur=3');
  await first.settled();
  const renewed = skin(runtime, 'character-anna.webp', jwt('member-a', {iat: 2}));
  const cached = await renewed.response;
  assert.equal(await cached.text(), 'picture 1 for /api/mobile/v1/games/runner/skins/character-anna.webp/');
  assert.equal(cached.headers.get('Content-Type'), 'image/webp');
  assert.equal(cached.headers.get('Cache-Control'), 'private, max-age=31536000, immutable');
  // A hit did not reach the server, so it carries no server timing.
  assert.equal(cached.headers.get('Server-Timing'), null);
  assert.equal(net.served(), 1);
  // The cache is separated per account and outlives a new app version.
  assert.deepEqual([...runtime.stores.get(skinName('member-a')).keys()], [ORIGIN + '/api/mobile/v1/games/runner/skins/character-anna.webp/?v=abc123']);
  const other = skin(runtime, 'character-anna.webp', jwt('member-b'));
  assert.equal(await (await other.response).text(), 'picture 2 for /api/mobile/v1/games/runner/skins/character-anna.webp/');
  await other.settled();
  assert.equal(net.served(), 2);
  await lifecycle(runtime, 'install'); await lifecycle(runtime, 'activate');
  assert(runtime.stores.has(skinName('member-a')) && runtime.stores.has(skinName('member-b')));
});
test('wardrobe pictures without a stable version, ranges and unreadable tokens are not cached', async () => {
  const net = skinNetwork('private, no-cache');
  const runtime = await loadWorker({network: net.network});
  for (let i = 0; i < 2; i++) await skin(runtime, 'character-anna.webp', jwt('member-a')).settled();
  assert.equal(net.served(), 2);
  assert.equal(runtime.stores.get(skinName('member-a')).size, 0);
  // Partial requests and requests without a version or a readable account go straight to the browser.
  assert.equal(skin(runtime, 'music.m4a', jwt('member-a'), {Range: 'bytes=0-'}).response, undefined);
  assert.equal(request(runtime, '/api/mobile/v1/games/runner/skins/character-anna.webp/', {headers: new Headers({Authorization: `Bearer ${jwt('member-a')}`})}), undefined);
  assert.equal(skin(runtime, 'character-anna.webp', 'not-a-jwt').response, undefined);
  assert.equal(skin(runtime, 'character-anna.webp', jwt('')).response, undefined);
  assert.equal(request(runtime, '/api/mobile/v1/games/runner/skins/character-anna.webp/?v=abc123'), undefined);
  assert.equal(request(runtime, '/api/mobile/v1/games/runner/skins/character-anna.webp/?v=abc123', {method: 'POST', headers: new Headers({Authorization: `Bearer ${jwt('member-a')}`})}), undefined);
});
test('wardrobe pictures still come from the server when the browser storage fails', async () => {
  for (const broken of ['open', 'match']) {
    const net = skinNetwork();
    const runtime = await loadWorker({network: net.network});
    const open = runtime.context.caches.open;
    runtime.context.caches.open = broken === 'open' ? async () => { throw new Error('UnknownError'); }
      : async name => ({...await open(name), match: async () => { throw new Error('UnknownError'); }});
    const attempt = skin(runtime, 'character-anna.webp', jwt('member-a'));
    assert.equal(await (await attempt.response).text(), 'picture 1 for /api/mobile/v1/games/runner/skins/character-anna.webp/', broken);
    await attempt.settled();
    assert.equal(net.served(), 1);
  }
});
test('the per-account picture cache keeps only the newest 600 entries', async () => {
  const net = skinNetwork();
  const runtime = await loadWorker({network: net.network});
  for (let i = 0; i < 602; i++) await skin(runtime, `item-${i}.webp`, jwt('member-a')).settled();
  const keys = [...runtime.stores.get(skinName('member-a')).keys()];
  assert.equal(keys.length, 600);
  assert(keys[0].includes('/item-2.webp/'));
  assert(keys.at(-1).includes('/item-601.webp/'));
});
test('logging out removes every account\'s picture cache while the request still reaches the server', async () => {
  const net = skinNetwork();
  const runtime = await loadWorker({network: net.network});
  await skin(runtime, 'character-anna.webp', jwt('member-a')).settled();
  await skin(runtime, 'character-anna.webp', jwt('member-b')).settled();
  const waits = [];
  assert.equal(request(runtime, '/api/mobile/v1/auth/logout/', {method: 'POST', headers: new Headers({Authorization: `Bearer ${jwt('member-a')}`})}, waits), undefined);
  await Promise.all(waits);
  assert(![...runtime.stores.keys()].some(name => name.startsWith('theater-skins-v1-')));
  assert(runtime.stores.has('unrelated-private-cache') && runtime.stores.has('theater-app-shell-old'));
});

test('web server serves the manifest and worker correctly, and missing assets are real 404s', async t => {
  const directory = await temporary(t);
  for (const [name, value] of [['index.html', 'app'], ['manifest.json', '{"name":"Theater-App"}'], ['theater-service-worker.js', 'self.addEventListener("fetch",()=>{})']]) await writeFile(join(directory, name), value);
  await mkdir(join(directory, 'assets/games'), {recursive: true});
  for (const name of ['atlas.webp', 'music.mp3']) await writeFile(join(directory, 'assets/games', name), 'bytes');
  const server = createHttpServer({theater: {}, verifyToken: async () => ({}), webDir: directory});
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  t.after(() => new Promise(resolve => server.close(resolve)));
  const base = `http://127.0.0.1:${server.address().port}`;
  const manifest = await fetch(base + '/manifest.json');
  assert.match(manifest.headers.get('content-type'), /^application\/manifest\+json/);
  assert.match(manifest.headers.get('cache-control'), /no-store/);
  const worker = await fetch(base + '/theater-service-worker.js', {method: 'HEAD'});
  assert.equal(worker.status, 200);
  assert.equal(worker.headers.get('service-worker-allowed'), '/');
  assert.match(worker.headers.get('content-type'), /javascript/);
  assert.equal(await worker.text(), '');
  // The game's pictures and sounds come with their media types.
  assert.equal((await fetch(base + '/assets/games/atlas.webp')).headers.get('content-type'), 'image/webp');
  assert.equal((await fetch(base + '/assets/games/music.mp3')).headers.get('content-type'), 'audio/mpeg');
  for (const path of ['/missing.js', '/icons/missing.png', '/canvaskit/missing.wasm', '/assets/missing', '/web-assets/old/assets/missing', '/web-renderer/old/missing', '/api/unknown']) assert.equal((await fetch(base + path)).status, 404);
  assert.equal(await (await fetch(base + '/events/123')).text(), 'app');
});

test('content-addressed web files are cached for a year; entry points and unhashed files are not cached', async t => {
  const directory = await temporary(t);
  const h = '0123456789abcdef';
  const files = {
    immutable: [`main.${h}.dart.js`, `main.${h}.part.js`, `main.${h}.dart.mjs`, `main.${h}.dart.wasm`, `web-renderer/${h}/skwasm.wasm`, `flutter_bootstrap.${h}.js`, `pwa.${h}.js`, `shader-warmup.${h}.js`, `shader-seed.${h}.json`, `shader-seed-webgl1.${h}.json`, `favicon.${h}.png`, `icons/Icon-maskable-192.${h}.png`, `web-renderer/${h}/canvaskit.wasm`, `web-renderer/${h}/canvaskit.js`, `web-assets/${h}/assets/FontManifest.json`, `web-assets/${h}/assets/fonts/Roboto.ttf`],
    noStore: ['index.html', 'main.dart.js', 'main.dart.js_1.part.js', 'main.dart.mjs', 'flutter_bootstrap.js', 'flutter.js', 'pwa.js', 'shader-warmup.js', 'shader-seed.json', 'shader-seed-webgl1.json', 'manifest.json', `manifest.${h}.json`, 'theater-service-worker.js', 'firebase-messaging-sw.js', 'firebase-web-config.js', 'release-assets.json', 'version.json', 'assets/FontManifest.json', 'canvaskit/canvaskit.js', `main.${h.slice(0, 8)}.dart.js`, `other.${h}.js`],
    hour: ['favicon.png', 'icons/Icon-192.png', 'assets/fonts/Roboto.ttf', 'assets/assets/games/stage_runner/atlas.webp', 'canvaskit/canvaskit.wasm'],
  };
  for (const name of Object.values(files).flat()) {
    await mkdir(join(directory, name, '..'), {recursive: true});
    await writeFile(join(directory, name), name);
  }
  const server = createHttpServer({theater: {}, verifyToken: async () => ({}), webDir: directory});
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  t.after(() => new Promise(resolve => server.close(resolve)));
  const base = `http://127.0.0.1:${server.address().port}/`;
  const cacheControl = async name => { const response = await fetch(base + name); assert.equal(response.status, 200, name); await response.arrayBuffer(); return response.headers.get('cache-control'); };
  for (const name of files.immutable) assert.equal(await cacheControl(name), 'public, max-age=31536000, immutable', name);
  for (const name of files.noStore) assert.match(await cacheControl(name), /no-store/, name);
  for (const name of files.hour) assert.equal(await cacheControl(name), 'public, max-age=3600', name);
  // Module imports and streaming Wasm compilation need their exact types.
  assert.equal((await fetch(base + `main.${h}.dart.mjs`)).headers.get('content-type'), 'text/javascript');
  assert.equal((await fetch(base + `main.${h}.dart.wasm`)).headers.get('content-type'), 'application/wasm');
  // A missing hashed file is a 404, and the app fallback for deep links is never cached.
  assert.equal((await fetch(base + `main.${'f'.repeat(16)}.dart.js`)).status, 404);
  assert.equal((await fetch(base + `web-assets/${'f'.repeat(16)}/assets/missing.ttf`)).status, 404);
  // An app one version behind gets today's file for what it does not keep offline, and nobody caches that.
  const games = `web-assets/${'f'.repeat(16)}/assets/assets/games/`;
  const picture = await fetch(base + games + 'stage_runner/atlas.webp');
  assert.equal(await picture.text(), 'assets/assets/games/stage_runner/atlas.webp');
  assert.equal(picture.headers.get('content-type'), 'image/webp');
  assert.match(picture.headers.get('cache-control'), /no-store/);
  for (const missing of ['stage_runner/missing.webp', 'stage_runner/%2e%2e/%2e%2e/%2e%2e/%2e%2e/index.html']) assert.equal((await fetch(base + games + missing)).status, 404, missing);
  assert.match((await fetch(base + 'events/123')).headers.get('cache-control'), /no-store/);
});

test('installation prompt is consumed once and installed windows do not offer it again', async () => {
  const events = {}, listeners = {}, display = {matches: false, addEventListener: (name, handler) => { listeners[name] = handler; }};
  const window = {isSecureContext: false, matchMedia: () => display, addEventListener: (name, handler) => { events[name] = handler; }};
  runInNewContext(await readFile(source('pwa.js'), 'utf8'), {window, navigator: {userAgent: 'Chrome', platform: 'Linux', maxTouchPoints: 0}});
  let prompted = 0, prevented = false;
  events.beforeinstallprompt({preventDefault: () => { prevented = true; }, prompt: async () => { prompted++; }, userChoice: Promise.resolve({outcome: 'accepted'})});
  assert(prevented); assert(window.theaterPwa.canPrompt);
  assert.equal(await window.theaterPwa.install(), true);
  assert.equal(await window.theaterPwa.install(), false);
  assert.equal(prompted, 1); assert(window.theaterPwa.installed);
  events.appinstalled(); assert(!window.theaterPwa.canPrompt);
});

function pageRuntime({secure = true, readyState = 'loading', idle = true} = {}) {
  const listeners = {}, timers = [], registrations = [];
  let splash = true;
  const window = {
    isSecureContext: secure,
    matchMedia: () => ({matches: false, addEventListener: () => {}}),
    addEventListener: (name, handler) => { (listeners[name] ??= []).push(handler); },
    setTimeout: (callback, ms) => { timers.push({callback, ms}); },
    ...(idle ? {requestIdleCallback: callback => callback()} : {}),
    document: {readyState, querySelector: () => ({content: 'abc123'}), getElementById: id => id === 'theater-splash' && splash ? {remove: () => { splash = false; }} : null},
  };
  const navigator = {userAgent: 'Chrome', platform: 'Linux', maxTouchPoints: 0, serviceWorker: {addEventListener: (name, handler) => { (listeners[`worker ${name}`] ??= []).push(handler); }, register: async (url, options) => { registrations.push({url, options}); return {update: async () => {}}; }}};
  const fire = (name, event) => { for (const handler of listeners[name] ?? []) handler(event); };
  return {window, navigator, timers, registrations, fire, splash: () => splash};
}

test('the service worker registers after the first frame, or 10 s after load without one', async () => {
  const script = await readFile(source('pwa.js'), 'utf8');
  const page = pageRuntime();
  runInNewContext(script, {window: page.window, navigator: page.navigator});
  // Nothing competes with the app's own start.
  assert.equal(page.registrations.length, 0);
  page.fire('load');
  assert.deepEqual(page.timers.map(timer => timer.ms), [10000]);
  assert.equal(page.registrations.length, 0);
  assert(page.splash());
  const names = new Set(['theater-app-shell-start-abc123', 'theater-app-shell-start-other', 'theater-app-shell-new']);
  page.window.caches = {delete: async name => names.delete(name)};
  page.fire('flutter-first-frame');
  assert.equal(page.registrations.length, 1);
  assert(!page.splash());
  // The first picture is the worker's sign that this version may start from the cache again.
  assert.deepEqual([...names], ['theater-app-shell-start-other', 'theater-app-shell-new']);
  assert.equal(page.registrations[0].url, 'theater-service-worker.js?v=abc123');
  assert.equal(JSON.stringify(page.registrations[0].options), '{"scope":"./","updateViaCache":"none"}');
  page.timers[0].callback();
  assert.equal(page.registrations.length, 1);

  const stuck = pageRuntime({readyState: 'complete', idle: false});
  runInNewContext(script, {window: stuck.window, navigator: stuck.navigator});
  assert.deepEqual(stuck.timers.map(timer => timer.ms), [10000]);
  stuck.timers[0].callback();
  assert.equal(stuck.registrations.length, 1);

  // Without a secure context there is no worker, but the start screen still goes away.
  const insecure = pageRuntime({secure: false});
  runInNewContext(script, {window: insecure.window, navigator: insecure.navigator});
  insecure.fire('load'); insecure.fire('flutter-first-frame');
  assert.equal(insecure.timers.length + insecure.registrations.length, 0);
  assert(!insecure.splash());
});

test('the page removes the per-account picture caches itself on logout', async () => {
  const script = await readFile(source('pwa.js'), 'utf8');
  const page = pageRuntime();
  const names = new Set(['theater-skins-v1-aaa', 'theater-skins-v1-bbb', 'theater-app-shell-new', 'unrelated-private-cache']);
  page.window.caches = {keys: async () => [...names], delete: async name => names.delete(name)};
  runInNewContext(script, {window: page.window, navigator: page.navigator});
  await page.window.theaterPwa.clearPrivateCaches();
  assert.deepEqual([...names], ['theater-app-shell-new', 'unrelated-private-cache']);
  // Without the Cache API (old browsers, insecure origins) there is nothing to do.
  delete page.window.caches;
  await page.window.theaterPwa.clearPrivateCaches();
});

const run = promisify(execFile);
async function webBuild(t, index) {
  const directory = await temporary(t);
  for (const dir of ['icons', 'assets/fonts', 'assets/assets/games/stage_runner', 'canvaskit', 'vendor']) await mkdir(join(directory, dir), {recursive: true});
  const fixtures = {
    'index.html': index ?? await readFile(source('index.html'), 'utf8'),
    'vendor/passkeys-2.4.0.js': await readFile(source('vendor/passkeys-2.4.0.js'), 'utf8'),
    'pwa.js': await readFile(source('pwa.js'), 'utf8'),
    'main.dart.js': 'main __image_picker_web-file-input {deferredPartUris:["main.dart.js_1.part.js","main.dart.js_12.part.js"]} \u00e4',
    'main.dart.js_1.part.js': 'first part', 'main.dart.js_12.part.js': 'other part', 'main.dart.js_7.part.js': 'left over from an older build',
    'flutter_bootstrap.js': "new Worker('shader-warmup.js').postMessage({seed: ios ? 'shader-seed-webgl1.json' : 'shader-seed.json'}); _flutter.loader.load({config: {assetBase: './', canvasKitBaseUrl: 'canvaskit/'}, mainJsPath: 'main.dart.js'});",
    'shader-warmup.js': 'warm-up worker', 'shader-seed.json': '{"engine":"","programs":[]}', 'shader-seed-webgl1.json': '{"webgl":1,"engine":"","programs":[]}',
    'privacy.html': 'privacy', 'favicon.png': 'favicon', 'icons/apple-touch-icon.png': 'touch', 'icons/Icon-192.png': 'icon',
    'manifest.json': JSON.stringify({icons: [{src: 'icons/Icon-192.png', sizes: '192x192'}]}),
    'assets/FontManifest.json': '[]', 'assets/fonts/Roboto-Regular.ttf': 'font',
    'assets/assets/games/stage_runner/atlas.webp': 'game',
    'canvaskit/canvaskit.js': 'engine', 'canvaskit/canvaskit.wasm': 'renderer',
    'firebase-messaging-sw.js': "importScripts('https://www.gstatic.com/firebasejs/12.18.0/firebase-app-compat.js')",
  };
  for (const [path, bytes] of Object.entries(fixtures)) await writeFile(join(directory, path), bytes);
  await run(process.execPath, [new URL('../../tool/version-web.mjs', import.meta.url).pathname, directory]);
  return directory;
}

test('the built page keeps its scripts away from Rocket Loader and shows a start screen without external files', async t => {
  const directory = await webBuild(t);
  const index = await readFile(join(directory, 'index.html'), 'utf8');
  const scripts = [...index.matchAll(/<script\b[^>]*>/g)].map(([tag]) => tag);
  assert.equal(scripts.length, 3);
  assert(scripts.every(tag => tag.includes('data-cfasync="false"')), scripts.join('\n'));
  assert.match(scripts[0], /src="pwa\.[a-f0-9]{16}\.js"/);
  assert.match(scripts[1], /src="vendor\/passkeys-2\.4\.0\.js"/);
  assert.match(scripts[2], /src="flutter_bootstrap\.[a-f0-9]{16}\.js" async/);
  const splash = index.slice(index.indexOf('<div id="theater-splash"'), index.indexOf('</div>\n  </div>'));
  assert(splash.includes('<svg'));
  assert(!/\b(?:src|href)=/.test(splash));
  assert.match(index, /prefers-color-scheme: dark/);
  // A forgotten attribute fails the build instead of slowing every start.
  await assert.rejects(webBuild(t, '<meta name="theater-pwa-version" content="development"><script src="pwa.js"></script><script data-cfasync="false" src="flutter_bootstrap.js" async></script>'), /data-cfasync/);
});

test('the worker reloads exactly the files the server does not serve as immutable', async t => {
  const directory = await webBuild(t);
  const worker = await readFile(join(directory, 'theater-service-worker.js'), 'utf8');
  const build = JSON.parse(worker.match(/^const BUILD = (\{.*\});$/m)[1]);
  assert.deepEqual(build.fresh.map(path => path.replace(/[a-f0-9]{16}/, '<hash>')).sort(), ['/index.html', '/manifest.<hash>.json', '/manifest.json', '/privacy.html', '/vendor/passkeys-2.4.0.js']);
  const server = createHttpServer({theater: {}, verifyToken: async () => ({}), webDir: directory});
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  t.after(() => new Promise(resolve => server.close(resolve)));
  const local = [...build.assets, ...Object.values(build.renderers).flat()].filter(path => path.startsWith('/'));
  assert(local.length >= 10);
  for (const path of local) {
    const response = await fetch(`http://127.0.0.1:${server.address().port}${path}`);
    assert.equal(response.status, 200, path);
    await response.arrayBuffer();
    assert.equal(/immutable/.test(response.headers.get('cache-control')), !build.fresh.includes(path), path);
  }
});

test('what loads on first use is versioned, named by the main file and kept offline', async t => {
  const directory = await webBuild(t), read = name => readFile(join(directory, name), 'utf8');
  const again = () => run(process.execPath, [new URL('../../tool/version-web.mjs', import.meta.url).pathname, directory]);
  const release = JSON.parse(await read('release-assets.json'));
  assert.equal(release.parts.length, 2);
  for (const name of release.parts) assert.match(name, /^main\.[a-f0-9]{16}\.part\.js$/);
  assert.deepEqual(await Promise.all(release.parts.map(read)), ['first part', 'other part']);
  assert.equal(await read(release.main), `main __image_picker_web-file-input {deferredPartUris:${JSON.stringify(release.parts)}} \u00e4`);
  const build = JSON.parse((await read('theater-service-worker.js')).match(/^const BUILD = (\{.*\});$/m)[1]);
  for (const name of release.parts) assert(build.renderers.canvaskit.includes('/' + name) && !build.fresh.includes('/' + name));
  assert(!JSON.stringify(build).includes('_7.part') && !JSON.stringify(build).includes('main.dart.js'));
  // Twice is the same, and another part gives the main file another name.
  await again(); assert.deepEqual(JSON.parse(await read('release-assets.json')), release);
  await writeFile(join(directory, 'main.dart.js_12.part.js'), 'changed'); await again();
  const next = JSON.parse(await read('release-assets.json'));
  assert.equal(next.parts[0], release.parts[0]); assert.notEqual(next.parts[1], release.parts[1]); assert.notEqual(next.main, release.main);
  // An incomplete build is not delivered.
  await rm(join(directory, 'main.dart.js_1.part.js'));
  await assert.rejects(again(), /main\.dart\.js_1\.part\.js/);
});
test('the shader warm-up is versioned and kept offline for the browsers that use it', async t => {
  const directory = await webBuild(t), read = name => readFile(join(directory, name), 'utf8');
  const release = JSON.parse(await read('release-assets.json')), bootstrap = await read(release.bootstrap);
  assert.match(release.shaderWarmup, /^shader-warmup\.[a-f0-9]{16}\.js$/); assert.match(release.shaderSeed, /^shader-seed\.[a-f0-9]{16}\.json$/); assert.match(release.shaderSeedWebgl1, /^shader-seed-webgl1\.[a-f0-9]{16}\.json$/);
  for (const name of [release.shaderWarmup, release.shaderSeed, release.shaderSeedWebgl1]) assert(bootstrap.includes(`'${name}'`), name);
  assert.equal(JSON.parse(await read(release.shaderSeedWebgl1)).webgl, 1);
  assert.equal(await read(release.shaderWarmup), 'warm-up worker');
  const build = JSON.parse((await read('theater-service-worker.js')).match(/^const BUILD = (\{.*\});$/m)[1]);
  // Safari starts with the full CanvasKit build; Chrome on Android must not load the list for nothing.
  for (const name of [release.shaderWarmup, release.shaderSeed, release.shaderSeedWebgl1]) {
    assert(build.renderers.canvaskit.includes('/' + name)); assert(!build.assets.includes('/' + name)); assert(!build.fresh.includes('/' + name));
  }
  // Another list reaches the browser under another name, also through a new page.
  await writeFile(join(directory, 'shader-seed.json'), '{"engine":"","programs":[],"changed":true}');
  await run(process.execPath, [new URL('../../tool/version-web.mjs', import.meta.url).pathname, directory]);
  const next = JSON.parse(await read('release-assets.json'));
  assert.notEqual(next.shaderSeed, release.shaderSeed); assert.notEqual(next.bootstrap, release.bootstrap); assert.equal(next.shaderWarmup, release.shaderWarmup); assert.equal(next.shaderSeedWebgl1, release.shaderSeedWebgl1);
  // Without its list a kind of device would silently go without the warm-up.
  await rm(join(directory, 'shader-seed-webgl1.json'));
  await assert.rejects(run(process.execPath, [new URL('../../tool/version-web.mjs', import.meta.url).pathname, directory]), /shader-seed-webgl1\.json/);
});

test('the app bundles every listed font face and no unused ones', async () => {
  const pubspec = await readFile(new URL('../../pubspec.yaml', import.meta.url), 'utf8');
  const listed = [...pubspec.matchAll(/- asset: (assets\/fonts\/roboto\/[\w-]+\.ttf)/g)].map(match => match[1].split('/').pop()).sort();
  const files = (await readdir(new URL('../../assets/fonts/roboto/', import.meta.url))).filter(name => name.endsWith('.ttf')).sort();
  assert.deepEqual(files, listed);
  // Light (w300), Thin and the italics of the heavier faces are not used.
  assert.deepEqual(listed, ['Roboto-Black.ttf', 'Roboto-Bold.ttf', 'Roboto-Italic.ttf', 'Roboto-Medium.ttf', 'Roboto-Regular.ttf']);
});

test('web index styles do not conflict with Flutter full-page body pinning on iOS', async () => {
  const index = await readFile(source('index.html'), 'utf8');
  const htmlBodyRule = index.match(/html,\s*body\s*\{([^}]*)\}/)?.[1] ?? '';
  assert(htmlBodyRule.length > 0, 'expected html, body base rule');
  assert(!/\bheight\s*:\s*100%/.test(htmlBodyRule), 'body height: 100% overrides Flutter fixed top/bottom pinning on iOS');
  assert(!/\btouch-action\s*:\s*manipulation/.test(htmlBodyRule), 'touch-action: manipulation should not override Flutter touch handling');
});

test('the start asks nothing of Google before someone signs in there', async () => {
  const added = [];
  class Head { appendChild(node) { added.push(node.src); return node; } }
  const document = {head: new Head()};
  runInNewContext((await readFile(source('flutter_bootstrap.js'), 'utf8')).replace(/\{\{\w+\}\}/g, ''), {
    window: {innerWidth: 390, innerHeight: 844, devicePixelRatio: 2}, document, navigator: {}, _flutter: {loader: {load() {}}},
  });
  const gsi = {src: 'https://accounts.google.com/gsi/client'}, firebase = {src: 'https://apis.google.com/js/api.js'};
  document.head.appendChild({src: 'main.dart.js'});
  assert.equal(document.head.appendChild(gsi), gsi);
  document.head.appendChild(firebase);
  assert.deepEqual(added, ['main.dart.js', firebase.src]);
  assert(!Object.hasOwn(document.head, 'appendChild'), 'afterwards the page is as before');
  // That script serves google_sign_in only. On the web every way to Google goes through Firebase's own window.
  const identity = await readFile(new URL('../../lib/core/identity.dart', import.meta.url), 'utf8');
  const uses = identity.split(/\bGoogleSignIn\.instance/).length - 1, calls = [...identity.matchAll(/await _googleCredential\(\)/g)];
  assert.equal(calls.length, 2);
  for (const {index} of calls) assert.match(identity.slice(0, index).split('if (').at(-1), /^provider == 'google\.com' && !kIsWeb\)/);
  const helper = identity.slice(identity.indexOf('Future<AuthCredential> _googleCredential()'), identity.lastIndexOf('Future<void> social('));
  const signOut = identity.match(/if \(_googleInitialized\) await GoogleSignIn\.instance\.signOut\(\);/g) ?? [];
  assert.equal(helper.split(/\bGoogleSignIn\.instance/).length - 1 + signOut.length, uses);
  const library = new URL('../../lib/', import.meta.url);
  for (const file of await readdir(library, {recursive: true})) {
    if (file.endsWith('.dart') && file !== 'core/identity.dart') assert(!(await readFile(new URL(file, library), 'utf8')).includes('google_sign_in'), file);
  }
});

test('flutter_bootstrap resets stray iOS scroll offsets and resyncs visualViewport after rotation', async () => {
  const raw = await readFile(source('flutter_bootstrap.js'), 'utf8');
  const script = raw
    .replace('{{flutter_js}}', '')
    .replace('{{flutter_build_config}}', '');
  const listeners = {window: new Map(), vv: new Map(), orientation: new Map()};
  const add = (map, type, fn) => {
    const list = map.get(type) ?? [];
    list.push(fn);
    map.set(type, list);
  };
  let scrollCalls = 0;
  let vvResizes = 0;
  let loadedConfig = null;
  const timers = [];
  const docEl = {clientWidth: 393, clientHeight: 793};
  const doc = {documentElement: docEl, activeElement: null};
  const vv = {
    scale: 1,
    offsetLeft: 0,
    offsetTop: 0,
    addEventListener: (type, fn) => add(listeners.vv, type, fn),
    dispatchEvent: event => { if (event.type === 'resize') vvResizes++; },
  };
  const win = {
    innerWidth: 393,
    innerHeight: 793,
    scrollX: 0,
    scrollY: 0,
    visualViewport: vv,
    scrollTo: (x, y) => { scrollCalls++; win.scrollX = x; win.scrollY = y; vv.offsetLeft = 0; vv.offsetTop = 0; },
    addEventListener: (type, fn) => add(listeners.window, type, fn),
    matchMedia: () => ({matches: true, addEventListener: () => {}}),
  };
  let rawDpr = 3;
  Object.defineProperty(win, 'devicePixelRatio', {
    configurable: true,
    enumerable: true,
    get: () => rawDpr,
  });
  const ctx = {
    window: win,
    document: doc,
    navigator: {userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15', platform: 'iPhone', maxTouchPoints: 5},
    screen: {orientation: {addEventListener: (type, fn) => add(listeners.orientation, type, fn)}},
    Event: class { constructor(type) { this.type = type; } },
    requestAnimationFrame: fn => timers.push(fn),
    setTimeout: fn => { timers.push(fn); return timers.length; },
    clearTimeout: () => {},
    _flutter: {loader: {load: opts => { loadedConfig = opts.config; }}},
  };
  runInNewContext(script, ctx);

  assert.equal(win.devicePixelRatio, 2);
  assert.equal(loadedConfig.canvasKitMaximumSurfaces, 2);

  // Simulate iOS portrait -> landscape rotation leaving a 59px residual scroll offset.
  docEl.clientWidth = 852;
  docEl.clientHeight = 393;
  win.scrollY = 59;
  vv.offsetTop = 59;
  for (const fn of listeners.window.get('orientationchange') ?? []) fn();
  assert(timers.length >= 2);
  // First scheduled callback resets scroll and notifies visualViewport.resize.
  timers[0]();
  assert.equal(scrollCalls, 1);
  assert.equal(win.scrollY, 0);
  assert.equal(vvResizes, 1);
  // Subsequent settled timer with unchanged size is a no-op.
  timers[1]();
  assert.equal(vvResizes, 1);
  // Delayed status-bar settle changing height triggers one more resize sync.
  docEl.clientHeight = 400;
  timers[2]();
  assert.equal(vvResizes, 2);

  // While editing a text input, scroll events must NOT be forced back to (0, 0).
  doc.activeElement = {tagName: 'INPUT', isContentEditable: false};
  win.scrollY = 120;
  for (const fn of listeners.vv.get('scroll') ?? []) fn();
  assert.equal(win.scrollY, 120);
  assert.equal(scrollCalls, 1);
});

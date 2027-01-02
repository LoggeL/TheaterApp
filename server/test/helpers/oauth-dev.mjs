// The real HTTP server with a database in memory, for trying a site that signs people in through the
// TheaterApp (src/oauth.mjs) without Firebase, the app or the live server:
//
//   node server/test/helpers/oauth-dev.mjs --redirect http://127.0.0.1:4173/ [--port 8798] [--web build/web]
//
// These fixed Firebase bearers stand for invented people:
//   test-token           approved, has figures of the Bühnenlauf and a profile picture
//   test-token-neu       approved, never played, no picture
//   test-token-wartet    registered, not approved yet
//   test-token-pruefung  the review account of the app stores
//
// Without --web, /oauth/authorize is a bare stand-in for the app's page: it asks the same routes and
// lets you pick one of these people. Listens on 127.0.0.1 only and is no part of the server's image
// (the Dockerfile copies src and scripts).
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:net';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { parseArgs } from 'node:util';
import sharp from 'sharp';
import { Store } from '../../src/store.mjs';
import { Theater } from '../../src/theater.mjs';
import { MediaService } from '../../src/media.mjs';
import { Immich } from '../../src/immich.mjs';
import { createReviewServices } from '../../src/review.mjs';
import { createHttpServer } from '../../src/http.mjs';
import { OAuth, oauthClients } from '../../src/oauth.mjs';

const standIn = `<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Anmelden (Testserver)</title>
<body style="font:18px system-ui;max-width:32rem;margin:3rem auto;padding:0 1rem"><h1 id="title">Testserver</h1><p id="text"></p>
<p><label>Testkonto <select id="who"><option value="test-token">Toni Test, mit Figuren und Bild</option><option value="test-token-neu">Nele Neu, nie gespielt</option><option value="test-token-wartet">Willi Wartet, nicht freigegeben</option><option value="test-token-pruefung">Prüfkonto</option></select></label></p>
<p><button id="yes">Weiter</button> <button id="no">Abbrechen</button></p><pre id="error" style="white-space:pre-wrap"></pre>
<script>
const at = '/api/mobile/v1/oauth/authorize', query = new URLSearchParams(location.search), $ = id => document.getElementById(id);
const ask = async init => { const r = await fetch(at + (init ? '' : location.search), { ...init, headers: { Authorization: 'Bearer ' + $('who').value, 'Content-Type': 'application/json' } }), body = await r.json(); if (!r.ok) throw new Error(r.status + ' ' + JSON.stringify(body)); return body; };
const show = e => { $('error').textContent = e.message; };
ask().then(({ client, scopes }) => { $('title').textContent = 'Weiter zu ' + client.name; $('text').textContent = client.host + ' bekommt: ' + scopes.join(', '); }, e => { show(e); $('yes').disabled = $('no').disabled = true; });
$('yes').onclick = () => ask({ method: 'POST', body: JSON.stringify(Object.fromEntries(query)) }).then(({ redirectUri }) => { if (redirectUri.startsWith(query.get('redirect_uri') + '?')) location.replace(redirectUri); }).catch(show);
$('no').onclick = () => location.replace(query.get('redirect_uri') + '?error=access_denied&state=' + encodeURIComponent(query.get('state')));
</script>`;

const freePort = () => new Promise((done, failed) => { const probe = createServer(); probe.once('error', failed); probe.listen(0, '127.0.0.1', () => { const { port } = probe.address(); probe.close(() => done(port)); }); });

/** Starts it. `redirectUris` are additional return addresses of Curtainfall; `close` ends it and removes its files. */
export async function startOAuthDev({ port = 0, redirectUris = [], webDir = null, figures = 12, clock, log = () => {} } = {}) {
  if (process.env.NODE_ENV === 'production') throw new Error('This server accepts fixed tokens and is for tests only.');
  const home = mkdtempSync(join(tmpdir(), 'theater-oauth-'));
  const store = new Store(), theater = new Theater(store, { bootstrapEmail: 'leitung@theater.test' });
  const identity = (uid, name) => ({ uid, name, email: `${uid}@theater.test`, email_verified: true });
  theater.session(identity('leitung', 'Lena Leitung'));
  let n = 0;
  const act = body => theater.action('leitung', body, `oauth-dev-${++n}`);
  const approved = (uid, name) => {
    const personId = act({ action: 'member.save', name }).id;
    theater.session(identity(uid, name));
    act({ action: 'account.approve', uid, personId, version: 1, role: 'member' });
    return personId;
  };
  const toni = approved('toni', 'Toni Test');
  approved('nele', 'Nele Neu');
  theater.session(identity('willi', 'Willi Wartet'));

  // Toni's wardrobe opens the way the app opens it; then come the first figures of the catalog.
  theater.runnerWardrobe('toni', { roles: true, unique: true });
  const drawn = theater.runnerCatalog.items.filter(x => x.kind === 'character' && !x.default && !x.reward && !x.unique).slice(0, figures).map(x => x.id);
  store.put('runnerProgress', toni, { ...store.get('runnerProgress', toni), owned: drawn });
  const media = new MediaService(theater, { directory: join(home, 'media'), immich: new Immich({ hosts: [] }) });
  const face = await sharp({ create: { width: 512, height: 512, channels: 3, background: '#7a2e3a' } }).png().toBuffer();
  const { id: avatarId } = await media.upload('toni', { kind: 'profile', content: face.toString('base64') });
  store.put('members', toni, { ...store.get('members', toni), avatarId });

  const review = createReviewServices({ uid: 'pruefung', email: 'pruefung@theater.test', databasePath: join(home, 'review.sqlite'), mediaDirectory: join(home, 'review-media') });
  const people = { 'test-token': identity('toni', 'Toni Test'), 'test-token-neu': identity('nele', 'Nele Neu'), 'test-token-wartet': identity('willi', 'Willi Wartet'), 'test-token-pruefung': identity('pruefung', 'Prüfung') };
  const verifyToken = async token => { if (!Object.hasOwn(people, token)) throw new Error('Unknown test token'); return people[token]; };
  if (!webDir) writeFileSync(join(home, 'index.html'), standIn);
  // The server wants its own address beforehand: browsers name it with every POST.
  const origin = `http://127.0.0.1:${port || await freePort()}`;
  const oauth = new OAuth({ theater, ...(clock ? { clock } : {}), clients: oauthClients.map(client => ({ ...client, redirectUris: [...client.redirectUris, ...redirectUris] })) });
  const server = createHttpServer({ theater, oauth, review, media, verifyToken, allowedOrigins: [origin], webDir: webDir ?? home });
  server.on('request', (req, res) => res.on('finish', () => log(`${req.method} ${req.url.split('?')[0]} ${res.statusCode}`)));
  await new Promise((done, failed) => { server.once('error', failed); server.listen(Number(new URL(origin).port), '127.0.0.1', done); });
  return {
    origin, base: `${origin}/api/mobile/v1`, store, theater, oauth, media, server,
    close: async () => { server.closeAllConnections(); await new Promise(done => server.close(done)); review.close(); store.close(); rmSync(home, { recursive: true, force: true }); },
  };
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  const { values } = parseArgs({ options: { port: { type: 'string', default: '8798' }, redirect: { type: 'string', multiple: true, default: [] }, web: { type: 'string' }, figures: { type: 'string', default: '12' } } });
  const dev = await startOAuthDev({ port: Number(values.port), redirectUris: values.redirect, webDir: values.web ? resolve(values.web) : null, figures: Number(values.figures), log: console.log });
  console.log(`TheaterApp-Testserver: ${dev.origin}\nAnmeldeseite: ${dev.origin}/oauth/authorize\nFirebase-Bearer: test-token, test-token-neu, test-token-wartet, test-token-pruefung\nRückadressen: ${dev.oauth.clients.get('theaterblatt').redirectUris.join(', ')}`);
  for (const signal of ['SIGINT', 'SIGTERM']) process.once(signal, () => dev.close().then(() => process.exit(0)));
}

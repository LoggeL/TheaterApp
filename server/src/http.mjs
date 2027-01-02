import { createServer } from 'node:http';
import { createHash, randomUUID } from 'node:crypto';
import { existsSync } from 'node:fs';
import { readFile, stat } from 'node:fs/promises';
import { resolve, extname, sep } from 'node:path';
import { AppError } from './theater.mjs';
import { clientAddress } from './bot-check.mjs';
import { linkWebsiteProfile, websiteProfilesView } from './website-team.mjs';
import { adminTicketView, closeOwnFeedback, markFeedbackRead, ownFeedback, ownTicketView, replyAsAdmin, replyAsMember } from './feedback-tickets.mjs';
import { CalendarFeedLimiter, calendarFeed, calendarFeedLink, resetCalendarFeed } from './calendar-feed.mjs';
import { PerfTelemetry, perfTelemetry } from './perf-telemetry.mjs';
import { formTemplates, messageForm, formSubmissions } from './forms.mjs';
import { isTransientAuthError } from './auth-cache.mjs';
import { createPasswordResetLink } from './password-reset.mjs';
import { isScriptOps, scriptOpsMaxBytes, scriptRoute } from './script-routes.mjs';
import { oauthAuthorizePath, oauthFields, oauthServerRoute } from './oauth.mjs';

// Content-addressed web files from tool/version-web.mjs never change under their name.
// Entry points (index.html, workers, manifests) and unhashed files must stay revalidated.
const hashedWebFile = /^\/(?:main\.[a-f0-9]{16}\.(?:dart\.(?:js|mjs|wasm)|part\.js)|(?:flutter_bootstrap|pwa|shader-warmup)\.[a-f0-9]{16}\.js|shader-seed(?:-webgl1)?\.[a-f0-9]{16}\.json|(?:icons\/)?[\w-]+\.[a-f0-9]{16}\.png|web-(?:renderer|assets)\/[a-f0-9]{16}\/.+)$/;
// Files the installed app loads on demand and does not keep offline. It starts from its own cache and may be one
// version behind (web/theater-service-worker.js), so an address this build no longer has gets today's file.
const onDemandFile = /^\/web-assets\/[a-f0-9]{16}\/(assets\/assets\/games\/[\w-]+\/[\w-]+\.\w+)$/;

// `botCheck` (see bot-check.mjs) answers the public knowledge question before sign-in and
// evaluates its proof and the form's bot trap (`botTrap`) when an account is created;
// `clientIpHeader` names the proxy header with the client address for its attempt limit
// (e.g. `cf-connecting-ip`). `appOrigin` is the public address of the app, used for the
// personal calendar feed links (see calendar-feed.mjs). `backup` (backup-schedule.mjs) adds one word
// about the backups to /api/healthz.
// `verifyToken(token, { fresh })` (auth-cache.mjs) may answer from a short revocation cache;
// `fresh` asks for a current check where a stale one would matter: registration (POST
// /auth/session), sign-out, changing `/admin/*` calls and the account administration actions
// (`account.*` via POST /actions). Errors marked `transient` (Google unreachable) become 503,
// every other one 401.
// `oauth` (oauth.mjs) signs people in to other sites; without it the app and those sites see no such way.
export function createHttpServer({ theater: defaultTheater, verifyToken, deleteIdentity = null, passwordResetAuth = null, passkeys = null, oauth = null, scriptService: defaultScriptService, focusBridge: defaultFocusBridge = null, media: defaultMedia = null, structure, storyAi, review = null, backup = null, botCheck = null, clientIpHeader = '', allowedOrigins = [], authProviders = ['password', 'google.com'], webDir = null, appOrigin = null, calendarLimiter = new CalendarFeedLimiter(), perf = null }) {
  const origins = new Set(allowedOrigins);
  const telemetry = perf ?? new PerfTelemetry(defaultTheater.store);
  // Serialised before the head, so Server-Timing's `app` includes it.
  const json = (res, status, value) => { const body = JSON.stringify(value); res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' }); res.end(body); };
  // Proxies that compress an answer mark its ETag as weak (`W/`).
  const knows = (req, etag) => String(req.headers['if-none-match'] ?? '').split(',').map(x => x.trim().replace(/^W\//, '')).includes(etag);
  const readBody = async (req, route) => {
    let body = {}, length = 0; const chunks = [];
    for await (const chunk of req) { length += chunk.length; if (length > (route.startsWith('/auth/passkeys') || route.startsWith('/passkeys') ? 64 * 1024 : route === '/media' ? 12 * 1024 * 1024 : route === '/telemetry/perf' ? perfTelemetry.maxBytes : isScriptOps(route) ? scriptOpsMaxBytes : 2 * 1024 * 1024)) throw new AppError(413, 'Die Anfrage ist zu groß.'); chunks.push(chunk); }
    if (length) { try { body = JSON.parse(Buffer.concat(chunks).toString('utf8')); } catch { throw new AppError(400, 'Ungültiges JSON.'); } }
    if (!body || typeof body !== 'object' || Array.isArray(body)) throw new AppError(400, 'Ungültige Anfrage.');
    return body;
  };
  return createServer(async (req, res) => {
    let theater = defaultTheater, scriptService = defaultScriptService, focusBridge = defaultFocusBridge, media = defaultMedia;
    res.setHeader('X-Content-Type-Options', 'nosniff');
    res.setHeader('Referrer-Policy', 'same-origin');
    const origin = req.headers.origin;
    if (origin && origins.has(origin)) { res.setHeader('Access-Control-Allow-Origin', origin); res.setHeader('Vary', 'Origin'); res.setHeader('Access-Control-Allow-Headers', 'Authorization, Content-Type, Idempotency-Key, If-None-Match'); res.setHeader('Access-Control-Allow-Methods', 'GET, POST, PUT, DELETE, OPTIONS'); res.setHeader('Access-Control-Expose-Headers', 'ETag, Server-Timing'); }
    // Server-Timing on every API answer: `auth` is the token check, `app` everything else up to
    // the response head (including reading the request body and serialising JSON answers). Read
    // by the app's telemetry.
    const timing = { start: performance.now(), auth: null };
    const writeHead = res.writeHead;
    res.writeHead = function (...args) {
      if (timing.api) {
        const end = performance.now(), app = end - timing.start - (timing.auth ?? 0);
        this.setHeader('Server-Timing', `${timing.auth === null ? '' : `auth;dur=${timing.auth.toFixed(1)}, `}app;dur=${Math.max(0, app).toFixed(1)}`);
      }
      return writeHead.apply(this, args);
    };
    try {
      const requestUrl = new URL(req.url, 'http://localhost');
      const path = decodeURIComponent(requestUrl.pathname).replace(/\/+$/, '') || '/';
      timing.api = path.startsWith('/api/mobile/v1');
      if (path === '/api/healthz') return json(res, 200, { ok: true, service: 'theater-app', firebase: true, release: process.env.RELEASE_SHA ?? 'development', ...(backup ? { backup: backup.health() } : {}) });
      // Public: calendar apps send no sign-in; the secret token in the path is the only proof.
      // Unknown tokens and accounts without access look the same (404).
      const calendar = path.match(/^\/api\/calendar\/([^/]+)\.ics$/);
      if (calendar && ['GET', 'HEAD'].includes(req.method)) {
        const feed = calendarFeed(defaultTheater, calendar[1], { appOrigin }) ?? (review ? calendarFeed(review.theater, calendar[1], { appOrigin }) : null);
        const wait = feed ? calendarLimiter.token(calendar[1]) : calendarLimiter.miss(clientAddress(req, clientIpHeader));
        if (wait) throw Object.assign(new AppError(429, 'Zu viele Abrufe. Bitte später erneut versuchen.', 'rate_limited'), { retryAfter: wait });
        if (!feed) throw new AppError(404, 'Nicht gefunden.');
        const disposition = requestUrl.searchParams.get('download') === '1' ? 'attachment' : 'inline';
        const headers = { ETag: feed.etag, 'Cache-Control': 'private, max-age=300', 'X-Robots-Tag': 'noindex, nofollow', 'Content-Disposition': `${disposition}; filename="kolpingtheater.ics"` };
        if (knows(req, feed.etag)) { res.writeHead(304, headers); res.end(); return; }
        const body = Buffer.from(feed.body, 'utf8');
        res.writeHead(200, { ...headers, 'Content-Type': 'text/calendar; charset=utf-8', 'Content-Length': body.length });
        res.end(req.method === 'HEAD' ? undefined : body); return;
      }
      if (req.method === 'OPTIONS') { if (origin && !origins.has(origin)) throw new AppError(403, 'Diese App-Adresse ist nicht freigegeben.'); res.writeHead(204); res.end(); return; }
      if (passkeys && ['GET', 'HEAD'].includes(req.method)) {
        if (path === '/.well-known/assetlinks.json') return json(res, 200, passkeys.assetLinks);
        if (path === '/.well-known/apple-app-site-association') return json(res, 200, passkeys.appleAssociation);
      }
      if (!path.startsWith('/api/mobile/v1')) {
        if (webDir && ['GET', 'HEAD'].includes(req.method)) {
          const root = resolve(webDir), requested = resolve(root, `.${path}`);
          if (!requested.startsWith(root + sep) && requested !== root) throw new AppError(404, 'Nicht gefunden.');
          let file = requested;
          const fallback = () => {
            const current = path.match(onDemandFile)?.[1];
            if (current && existsSync(resolve(root, current))) return resolve(root, current);
            if (extname(path) || /^\/(?:api|assets|icons|canvaskit|web-assets|web-renderer)(?:\/|$)/.test(path)) throw new AppError(404, 'Nicht gefunden.');
            return resolve(root, 'index.html');
          };
          try { if (!(await stat(file)).isFile()) file = fallback(); } catch (error) { if (error instanceof AppError) throw error; file = fallback(); }
          const types = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.mjs': 'text/javascript', '.json': 'application/json', '.wasm': 'application/wasm', '.png': 'image/png', '.webp': 'image/webp', '.mp3': 'audio/mpeg', '.svg': 'image/svg+xml', '.ttf': 'font/ttf', '.woff2': 'font/woff2' };
          const content = await readFile(file);
          const manifest = /\/manifest(?:\.[a-f0-9]{16})?\.json$/.test(file);
          if (path === '/theater-service-worker.js') res.setHeader('Service-Worker-Allowed', '/');
          // Whoever confirms a sign-in for another site must see that they do, not a page laid over it.
          if (path === oauthAuthorizePath) { res.setHeader('X-Frame-Options', 'DENY'); res.setHeader('Content-Security-Policy', "frame-ancestors 'none'"); }
          const cache = file === requested && hashedWebFile.test(path) ? 'public, max-age=31536000, immutable' : (file !== requested && extname(path)) || ['.html', '.js', '.mjs', '.json'].includes(extname(file)) ? 'private, no-store, max-age=0, must-revalidate' : 'public, max-age=3600';
          res.writeHead(200, { 'Content-Type': manifest ? 'application/manifest+json; charset=utf-8' : types[extname(file)] ?? 'application/octet-stream', 'Content-Length': content.length, 'Cache-Control': cache }); res.end(req.method === 'HEAD' ? undefined : content); return;
        }
        throw new AppError(404, 'Nicht gefunden.');
      }
      if (origin && !origins.has(origin)) throw new AppError(403, 'Diese App-Adresse ist nicht freigegeben.');
      const route = path.slice('/api/mobile/v1'.length);
      if (route === '/config' && req.method === 'GET') return json(res, 200, { authProviders, passkeys: passkeys?.configuration ?? { enabled: false }, ...(oauth ? { oauth: { authorizePath: oauthAuthorizePath, runnerSync: true } } : {}), pushConfigured: theater.pushEnabled, emailConfigured: theater.emailEnabled, scriptSourceConfigured: scriptService?.configured === true });
      // Public: asked before anyone signs in. The answers never leave the server.
      if (route === '/bot-check' && botCheck && req.method === 'GET') return json(res, 200, botCheck.question());
      if (route === '/bot-check' && botCheck && req.method === 'POST') { const { answer, botTrap } = await readBody(req, route); return json(res, 200, botCheck.attempt(clientAddress(req, clientIpHeader), answer, botTrap)); }
      if (route.startsWith('/auth/passkeys/') && req.method === 'POST') {
        if (!passkeys) throw new AppError(404, 'Passkeys sind auf diesem Server nicht eingerichtet.', 'passkey_unavailable');
        const data = await readBody(req, route), ip = clientAddress(req, clientIpHeader);
        if (route === '/auth/passkeys/options') return json(res, 200, await passkeys.authenticationOptions(ip));
        if (route === '/auth/passkeys/verify') return json(res, 200, await passkeys.authenticate(data, ip));
      }
      // Before the Firebase token is read: these take their own token, and it opens nothing below.
      if (oauth && await oauthServerRoute(oauth, { req, res, route, address: clientAddress(req, clientIpHeader), media: defaultMedia })) return;
      const token = req.headers.authorization?.match(/^Bearer (.+)$/)?.[1];
      if (!token || token.length > 12000) throw new AppError(401, 'Bitte zuerst anmelden.');
      // Where a revoked or deleted login must not slip through a cached check. Account
      // administration via /actions is only known after reading the body and checked again there.
      const fresh = req.method !== 'GET' && (route === '/auth/session' || route === '/auth/logout' || route === '/oauth/authorize' || route.startsWith('/admin/') || route.startsWith('/passkeys'));
      const authenticate = async options => {
        const authStart = performance.now();
        try {
          const verified = await verifyToken(token, options);
          if (verified?.firebase?.sign_in_provider === 'custom') {
            if (!passkeys || (review && verified.uid === review.uid)) throw new AppError(401, 'Passkey-Anmeldung nicht verfügbar.');
            passkeys.assertIdentity(verified);
          }
          return verified;
        } catch (e) {
          if (isTransientAuthError(e)) {
            console.warn('Auth unavailable:', e.code ?? e.name);
            throw Object.assign(new AppError(503, 'Die Anmeldung kann gerade nicht geprüft werden. Bitte gleich erneut versuchen.', 'auth_unavailable'), { retryAfter: 5 });
          }
          console.warn('Auth rejected:', e?.code ?? e?.name);
          throw new AppError(401, 'Die Anmeldung ist abgelaufen oder wurde gesperrt.');
        } finally { timing.auth = (timing.auth ?? 0) + performance.now() - authStart; }
      };
      let identity = await authenticate({ fresh });
      if (!identity?.uid) throw new AppError(401, 'Ungültige Anmeldung.');
      if (review && identity.uid === review.uid) {
        ({ theater, scriptService, focusBridge, media } = review);
      }
      // Performance telemetry (perf-telemetry.mjs) never shows the app an error: invalid, too large,
      // rate-limited reports and those of the review account or unapproved accounts are dropped.
      if (route === '/telemetry/perf' && req.method === 'POST') {
        try {
          if (theater === defaultTheater) { theater.account(identity.uid); telemetry.record(identity.uid, await readBody(req, route)); }
        } catch (e) { if (!(e instanceof AppError)) console.error('Telemetry:', e.code ?? e.name, e.message); }
        res.writeHead(204, { 'Cache-Control': 'no-store' }); res.end(); return;
      }
      // Asked also by accounts that still wait: the app tells them so and offers the way back.
      if (oauth && route === '/oauth/authorize' && req.method === 'GET') return json(res, 200, oauth.check(oauthFields(requestUrl.searchParams)));
      if (!['/auth/session', '/auth/logout', '/devices'].includes(route)) theater.account(identity.uid);
      const body = ['POST', 'PUT', 'DELETE'].includes(req.method) ? await readBody(req, route) : {};
      // Approving accounts and changing roles or rights: rare, so worth Google's current answer.
      if (route === '/actions' && !fresh && typeof body.action === 'string' && (body.action.startsWith('account.') || ['member.save', 'personRole.save', 'personRole.delete'].includes(body.action))) {
        identity = await authenticate({ fresh: true });
        if (!identity?.uid) throw new AppError(401, 'Ungültige Anmeldung.');
      }
      if (route === '/auth/session' && ['GET', 'POST'].includes(req.method)) return json(res, 200, { user: theater.session(identity, req.method === 'POST' ? body.registrationName : undefined, botCheck?.evaluate(body.botCheckProof, body.botTrap)) });
      if (route === '/auth/logout' && req.method === 'POST') {
        for (const d of theater.store.all('devices').filter(d => d.uid === identity.uid && d.token === body.deviceToken)) theater.store.delete('devices', d.id);
        return json(res, 200, { ok: true });
      }
      // Waiting accounts may already register a device; pushes start with the approval.
      if (route === '/devices' && ['POST', 'DELETE'].includes(req.method)) return json(res, 200, theater.device(identity.uid, body.token, body.platform, req.method === 'DELETE', body.notificationActions));
      theater.account(identity.uid);
      if (oauth && route === '/oauth/authorize' && req.method === 'POST') {
        // The review account is nobody of the ensemble and exists only in its own database.
        if (theater !== defaultTheater) throw new AppError(403, 'Mit diesem Konto ist keine Anmeldung bei anderen Seiten möglich.', 'access');
        return json(res, 200, oauth.authorize(identity.uid, body));
      }
      if (route === '/passkeys' || route.startsWith('/passkeys/')) {
        if (!passkeys || theater !== defaultTheater) throw new AppError(404, 'Passkeys sind für dieses Konto nicht eingerichtet.', 'passkey_unavailable');
        // The body and Firebase lookups may yield; membership is checked again
        // inside the service before any credential is added or removed.
        if (route === '/passkeys' && req.method === 'GET') return json(res, 200, passkeys.list(identity.uid));
        if (route === '/passkeys/options' && req.method === 'POST') return json(res, 200, await passkeys.registrationOptions(identity, body.name));
        if (route === '/passkeys/verify' && req.method === 'POST') return json(res, 200, await passkeys.register(identity, body));
        const key = route.match(/^\/passkeys\/([a-f0-9-]{36})$/);
        if (key && req.method === 'DELETE') return json(res, 200, await passkeys.remove(identity, key[1]));
      }
      if (route === '/profile' && req.method === 'PUT') {
        theater.action(identity.uid, { ...body, action: 'profile.save' }, req.headers['idempotency-key'] || randomUUID());
        return json(res, 200, { user: theater.profile(theater.account(identity.uid)) });
      }
      if (media) {
        if (route === '/galleries' && req.method === 'GET') return json(res, 200, await media.list(identity.uid));
        if (route === '/galleries' && req.method === 'POST') return json(res, 200, { gallery: await media.saveGallery(identity.uid, body) });
        if (route === '/media' && req.method === 'POST') return json(res, 201, await media.upload(identity.uid, body));
        const galleryPage = route.match(/^\/galleries\/([^/]+)$/);
        if (galleryPage && req.method === 'GET') return json(res, 200, await media.page(identity.uid, galleryPage[1], { offset: requestUrl.searchParams.get('offset'), limit: requestUrl.searchParams.get('limit'), includeHidden: requestUrl.searchParams.get('includeHidden') === 'true' }));
        const publication = route.match(/^\/galleries\/([^/]+)\/visibility$/);
        if (publication && req.method === 'PUT') return json(res, 200, media.publication(identity.uid, publication[1], body.published, body.version));
        const visible = route.match(/^\/media\/([^/]+)\/visibility$/);
        if (visible && req.method === 'PUT') return json(res, 200, media.visibility(identity.uid, visible[1], body.hidden));
        const asset = route.match(/^\/galleries\/([^/]+)\/assets\/([^/]+)(\/original)?$/);
        const direct = route.match(/^\/media\/([^/]+)$/);
        if ((asset || direct) && req.method === 'GET') {
          const result = asset ? await media.galleryImage(identity.uid, asset[1], asset[2], requestUrl.searchParams.get('size') === 'preview', !!asset[3]) : await media.image(identity.uid, direct[1]);
          theater.account(identity.uid);
          const headers = { 'Content-Type': result.mime, 'Content-Length': result.bytes.length, 'Cache-Control': 'private, no-store, max-age=0', Vary: 'Authorization, Origin' };
          if (asset?.[3]) headers['Content-Disposition'] = `attachment; filename="theater-${asset[2].replace(/[^a-zA-Z0-9-]/g, '')}.${({ 'image/jpeg':'jpg', 'image/png':'png', 'image/webp':'webp', 'image/avif':'avif' })[result.mime] || 'img'}"`;
          res.writeHead(200, headers); res.end(result.bytes); return;
        }
      }
      if (route === '/snapshot' && req.method === 'GET') {
        // The app asks every 45 s. The tag covers everything but the time of the answer: an app that
        // still has exactly this state gets 304, without a body to load, decode and compare. The access
        // was checked above and again in `snapshot`.
        const { serverTime, ...data } = theater.snapshot(identity.uid), body = JSON.stringify(data);
        const headers = { ETag: `"${createHash('sha256').update(body).digest('base64url')}"`, 'Cache-Control': 'no-store' };
        if (knows(req, headers.ETag)) { res.writeHead(304, headers); res.end(); return; }
        res.writeHead(200, { ...headers, 'Content-Type': 'application/json; charset=utf-8' });
        res.end(`${body.slice(0, -1)},"serverTime":${JSON.stringify(serverTime)}}`); return;
      }
      if (route === '/actions' && req.method === 'POST') return json(res, 200, theater.action(identity.uid, body, req.headers['idempotency-key']));
      if (route === '/forms/templates' && req.method === 'GET') return json(res, 200, formTemplates(theater, identity.uid));
      const formMessage = route.match(/^\/forms\/messages\/([^/]+)(\/submissions)?$/);
      if (formMessage && req.method === 'GET') return json(res, 200, formMessage[2] ? formSubmissions(theater, identity.uid, formMessage[1]) : messageForm(theater, identity.uid, formMessage[1]));
      if (route === '/calendar-feed' && req.method === 'GET') return json(res, 200, calendarFeedLink(theater, identity.uid, appOrigin));
      if (route === '/calendar-feed/reset' && req.method === 'POST') return json(res, 200, resetCalendarFeed(theater, identity.uid, appOrigin));
      if (route === '/participation' && req.method === 'GET') return json(res, 200, theater.participation(identity.uid));
      if (route === '/ensemble/website-profiles' && req.method === 'GET') return json(res, 200, websiteProfilesView(theater, identity.uid));
      const websiteProfile = route.match(/^\/ensemble\/website-profiles\/([^/]+)$/);
      if (websiteProfile && req.method === 'PUT') return json(res, 200, linkWebsiteProfile(theater, identity.uid, websiteProfile[1], body));
      if (route === '/feedback' && req.method === 'POST') return json(res, 200, theater.submitFeedback(identity.uid, body));
      if (route === '/admin/feedback' && req.method === 'GET') return json(res, 200, theater.feedbackList(identity.uid));
      const feedback = route.match(/^\/admin\/feedback\/([^/]+)$/);
      if (feedback && req.method === 'PUT') return json(res, 200, theater.feedbackStatus(identity.uid, feedback[1], body));
      if (feedback && req.method === 'GET') return json(res, 200, adminTicketView(theater, identity.uid, feedback[1]));
      const answer = route.match(/^\/admin\/feedback\/([^/]+)\/messages$/);
      if (answer && req.method === 'POST') return json(res, 200, replyAsAdmin(theater, identity.uid, answer[1], body));
      // A member's own feedback tickets.
      if (route === '/feedback' && req.method === 'GET') return json(res, 200, ownFeedback(theater, identity.uid));
      const ownTicket = route.match(/^\/feedback\/([^/]+)(\/messages|\/read)?$/);
      if (ownTicket && !ownTicket[2] && req.method === 'GET') return json(res, 200, ownTicketView(theater, identity.uid, ownTicket[1]));
      if (ownTicket && !ownTicket[2] && req.method === 'PUT') return json(res, 200, closeOwnFeedback(theater, identity.uid, ownTicket[1], body));
      if (ownTicket?.[2] === '/messages' && req.method === 'POST') return json(res, 200, replyAsMember(theater, identity.uid, ownTicket[1], body));
      if (ownTicket?.[2] === '/read' && req.method === 'PUT') return json(res, 200, markFeedbackRead(theater, identity.uid, ownTicket[1]));
      if (route === '/games/runner/leaderboard' && req.method === 'GET') return json(res, 200, theater.runnerLeaderboard(identity.uid, { period: requestUrl.searchParams.get('period'), month: requestUrl.searchParams.get('month') }));
      if (route === '/games/runner/collection' && req.method === 'GET') return json(res, 200, theater.runnerCollection(identity.uid));
      if (route === '/games/runner/rounds' && req.method === 'POST') return json(res, 200, theater.runnerStart(identity.uid, body));
      if (route === '/games/runner/scores' && req.method === 'POST') return json(res, 200, theater.runnerScore(identity.uid, body));
      if (route === '/games/runner/wardrobe' && req.method === 'GET') return json(res, 200, theater.runnerWardrobe(identity.uid, { roles: requestUrl.searchParams.get('roles') === '1', unique: requestUrl.searchParams.get('unique') === '1' }));
      if (route === '/games/runner/calendar' && req.method === 'GET') return json(res, 200, theater.runnerCalendar(identity.uid));
      if (route === '/games/runner/crates' && req.method === 'POST') return json(res, 200, theater.runnerOpenCrate(identity.uid, req.headers['idempotency-key'], body));
      if (route === '/games/runner/trade' && req.method === 'POST') return json(res, 200, theater.runnerTrade(identity.uid, req.headers['idempotency-key'], body));
      if (route === '/games/runner/buy' && req.method === 'POST') return json(res, 200, theater.runnerBuy(identity.uid, req.headers['idempotency-key'], body));
      if (route === '/games/runner/missions' && req.method === 'GET') return json(res, 200, theater.runnerMissions(identity.uid));
      if (route === '/games/runner/missions/reroll' && req.method === 'POST') return json(res, 200, theater.runnerMissionReroll(identity.uid, req.headers['idempotency-key'], body));
      if (route === '/games/runner/ensemble/seen' && req.method === 'PUT') return json(res, 200, theater.runnerEnsembleSeen(identity.uid, body));
      if (route === '/games/runner/unique/seen' && req.method === 'PUT') return json(res, 200, theater.runnerUniqueSeen(identity.uid, body));
      if (route === '/games/runner/gala' && req.method === 'GET') return json(res, 200, theater.runnerGala(identity.uid));
      if (route === '/games/runner/gala/seen' && req.method === 'PUT') return json(res, 200, theater.runnerGalaSeen(identity.uid, body));
      // The Wochenprobe (runner-weekly.mjs).
      if (route === '/games/runner/weekly/results' && req.method === 'GET') return json(res, 200, theater.runnerWeeklyResults(identity.uid));
      if (route === '/games/runner/weekly' && req.method === 'GET') return json(res, 200, theater.runnerWeekly(identity.uid));
      if (route === '/games/runner/weekly/seen' && req.method === 'PUT') return json(res, 200, theater.runnerWeeklySeen(identity.uid, body));
      // Server notices: app-wide popups, once per person (notices.mjs).
      if (route === '/notices' && req.method === 'GET') return json(res, 200, theater.notices(identity.uid));
      if (route === '/notices/seen' && req.method === 'PUT') return json(res, 200, theater.noticeSeen(identity.uid, body));
      if (route === '/games/runner/outfit' && req.method === 'PUT') return json(res, 200, theater.runnerOutfit(identity.uid, body));
      const skin = route.match(/^\/games\/runner\/skins\/([^/]+)$/);
      if (skin && req.method === 'GET') {
        const file = theater.runnerSkin(identity.uid, skin[1]);
        // The catalog links each picture with its content hash (`?v=`), so a matching link never changes.
        const cache = requestUrl.searchParams.get('v') === file.hash ? 'private, max-age=31536000, immutable' : 'private, no-cache';
        res.writeHead(200, { 'Content-Type': file.mime, 'Content-Length': file.bytes.length, 'Cache-Control': cache, Vary: 'Authorization, Origin' }); res.end(file.bytes); return;
      }
      // The admins' Skin-Viewer (runner-admin-catalog.mjs). Unlike the members' pictures above, these
      // are never kept: no browser cache, and the service worker only stores the members' route.
      if (route === '/admin/runner/catalog' && req.method === 'GET') return json(res, 200, theater.runnerAdminCatalog(identity.uid));
      // The admins' Release-Zeitplan (runner-release-schedule.mjs): the dates of releases.json, changeable.
      if (route === '/admin/runner/releases' && req.method === 'GET') return json(res, 200, theater.runnerReleaseSchedule(identity.uid));
      const adminRelease = route.match(/^\/admin\/runner\/releases\/([a-z0-9][a-z0-9-]*)$/);
      if (adminRelease && req.method === 'PUT') return json(res, 200, theater.runnerReleaseReschedule(identity.uid, adminRelease[1], body));
      const adminSkin = route.match(/^\/admin\/runner\/skins\/([^/]+)$/);
      if (adminSkin && req.method === 'GET') {
        const file = theater.runnerAdminSkin(identity.uid, adminSkin[1]);
        res.writeHead(200, { 'Content-Type': file.mime, 'Content-Length': file.bytes.length, 'Cache-Control': 'private, no-store, max-age=0', Vary: 'Authorization, Origin' }); res.end(file.bytes); return;
      }
      if (route === '/admin/accounts' && req.method === 'GET') return json(res, 200, theater.adminData(identity.uid));
      if (route === '/admin/email' && req.method === 'GET') { theater.account(identity.uid, true); return json(res, 200, { configured: theater.emailEnabled, jobs: theater.store.all('emailJobs').slice(-50).map(({ acceptedRecipientIds, failedRecipientIds, ...job }) => job) }); }
      if (route === '/admin/push' && req.method === 'GET') { theater.account(identity.uid, true); return json(res, 200, { configured: theater.pushEnabled, devices: theater.store.all('devices').map(({ token, ...d }) => d), jobs: theater.store.all('pushJobs').slice(-50).map(({ acceptedDeviceIds, ...j }) => j) }); }
      if (route === '/admin/script-source' && req.method === 'GET') { theater.account(identity.uid, true); if (!scriptService?.configured) throw new AppError(409, 'Keine Drehbuchquelle eingerichtet.'); return json(res, 200, { productions: await scriptService.getProductions() }); }
      if (route === '/admin/import-script' && req.method === 'POST') {
        theater.account(identity.uid, true); if (!scriptService?.configured) throw new AppError(409, 'Keine Drehbuchquelle eingerichtet.');
        theater.importable(body.productionId);
        const result = await scriptService.getProductions(); const productions = Array.isArray(result) ? result : result.productions;
        const production = productions?.find(p => p.id === body.productionId); if (!production) throw new AppError(404, 'Produktion in der Quelle nicht gefunden.');
        const document = await scriptService.getScript(production.id);
        return json(res, 200, theater.importScript(identity.uid, production, document));
      }
      const passwordReset = route.match(/^\/admin\/accounts\/([^/]+)\/password-reset-link$/);
      if (passwordReset && req.method === 'POST') return json(res, 200, await createPasswordResetLink(theater, identity.uid, passwordReset[1], body.version, theater === defaultTheater ? passwordResetAuth : null));
      const account = route.match(/^\/admin\/accounts\/([^/]+)$/);
      if (account && req.method === 'DELETE') return json(res, 200, await theater.deleteAccount(identity.uid, account[1], body.version, theater === defaultTheater ? deleteIdentity : null));
      const detail = route.match(/^\/admin\/events\/([^/]+)$/);
      if (detail && req.method === 'GET') return json(res, 200, theater.eventDetails(identity.uid, detail[1]));
      const written = await scriptRoute({ theater, scriptService, structure: theater === defaultTheater ? structure : undefined, storyAi: theater === defaultTheater ? storyAi : undefined, uid: identity.uid, method: req.method, route, query: requestUrl.searchParams, body });
      if (written) return json(res, 200, written);
      const script = route.match(/^\/productions\/([^/]+)\/script$/);
      if (script && req.method === 'GET') return json(res, 200, theater.script(identity.uid, script[1]));
      const comments = route.match(/^\/productions\/([^/]+)\/comments$/);
      if (comments && req.method === 'GET') { theater.script(identity.uid, comments[1]); return json(res, 200, { comments: theater.store.all('comments').filter(c => c.productionId === comments[1]) }); }
      const focus = route.match(/^\/productions\/([^/]+)\/focus$/);
      if (focus && ['GET', 'POST', 'PUT', 'DELETE'].includes(req.method)) {
        const data = req.method === 'GET' ? null : req.method === 'DELETE' ? { cueId: null, revision: theater.store.get('scripts', focus[1])?.revision } : body;
        return json(res, 200, focusBridge ? await focusBridge.focus(identity.uid, focus[1], data) : theater.focus(identity.uid, focus[1], data));
      }
      throw new AppError(404, 'Diese Funktion ist nicht verfügbar.');
    } catch (e) {
      const status = e.status && e.status >= 400 && e.status < 600 ? e.status : 500;
      if (status === 500) console.error('Request failed:', e.code ?? e.name, e.message);
      // Only our own errors carry a machine-readable code; Node's `e.code` (e.g. SQLITE_BUSY) never leaks.
      if (!res.headersSent && e instanceof AppError && Number.isInteger(e.retryAfter)) res.setHeader('Retry-After', String(e.retryAfter));
      if (!res.headersSent) json(res, status, status === 500 ? { error: 'Die Änderung konnte nicht verarbeitet werden. Bitte erneut versuchen.' } : { error: e.message, ...(e instanceof AppError && e.code ? { code: e.code, ...e.details } : {}) });
      else res.end();
    }
  });
}

import { createHash, randomBytes, timingSafeEqual } from 'node:crypto';
import { AppError } from './theater.mjs';
import { wardrobeInventory } from './runner-wardrobe.mjs';
import { CalendarFeedLimiter } from './calendar-feed.mjs';

// Sign-in for other sites: OAuth 2.0 authorization code with PKCE (docs/auth-and-approval.md,
// "Anmeldung für andere Seiten"). The app shows the request and the person confirms it with their
// Firebase session; the other site's server then redeems the code. What it gets is an opaque token
// that opens `userinfo` and `picture` for five minutes. With separate consent a second token
// allows syncing character ids only; it cannot read the profile or act as a member.

/**
 * The sites that may ask, each with its exact return addresses. They are public clients: PKCE binds
 * a code to the browser that asked, there is no secret to keep.
 */
export const oauthClients = Object.freeze([
  Object.freeze({
    id: 'theaterblatt', name: 'Curtainfall',
    redirectUris: Object.freeze(['https://curtainfall.logge.top/', 'https://blatt.logge.top/']),
  }),
]);
export const oauthAuthorizePath = '/oauth/authorize';
export const oauthLimits = Object.freeze({
  codeMs: 60_000, tokenMs: 300_000, runnerMs: 90 * 86_400_000, bodyBytes: 16 * 1024,
  // Per calendarFeedLimits.windowMs: codes for one account, and failed redemptions from one address.
  codes: 30, misses: 60,
});
const scopes = Object.freeze(['profile', 'runner', 'runner_sync']);

const hash = secret => createHash('sha256').update(secret).digest('base64url');
const secret = () => randomBytes(32).toString('base64url');
const isSecret = value => /^[\w-]{43}$/.test(value);
const same = (a, b) => { const x = Buffer.from(a), y = Buffer.from(b); return x.length === y.length && timingSafeEqual(x, y); };

/** An answer for the other site's server, in the words of RFC 6749 and 6750 instead of the app's. */
export class OAuthError extends Error {
  constructor(status, error, description) { super(description); this.status = status; this.error = error; }
}
const refuse = (error, description) => { throw new OAuthError(400, error, description); };
const unknownClient = () => { throw new AppError(400, 'Diese Anmeldung kommt von einer Seite, die die Theater-App nicht kennt. Es wurde nichts weitergegeben.', 'oauth_client'); };
const badRequest = () => { throw new AppError(400, 'Diese Anmeldung ist unvollständig. Bitte starte sie auf der anderen Seite noch einmal.', 'oauth_request'); };

/** The fields of a query or form; a repeated one makes the request ambiguous (RFC 6749, 3.1). */
export function oauthFields(params) {
  const names = [...params.keys()];
  return new Set(names).size === names.length ? Object.fromEntries(params) : null;
}

export class OAuth {
  constructor({ theater, clients = oauthClients, clock = Date.now, limiter = new CalendarFeedLimiter({ clock }) }) {
    this.theater = theater; this.store = theater.store; this.clock = clock; this.limiter = limiter;
    this.clients = new Map(clients.map(client => {
      if (!/^[a-z0-9-]{1,60}$/.test(client.id) || !client.name || !client.redirectUris?.length) throw new Error('Invalid OAuth client');
      for (const uri of client.redirectUris) {
        const url = new URL(uri), local = ['127.0.0.1', '[::1]', 'localhost'].includes(url.hostname);
        if (url.href !== uri || url.search || url.hash || url.username || url.password || !(url.protocol === 'https:' || (url.protocol === 'http:' && local))) throw new Error('Invalid OAuth redirect URI');
      }
      return [client.id, client];
    }));
  }

  /**
   * What the app shows before the person decides, for the query of the authorize address. An unknown
   * client or return address is `oauth_client`: the app must never send anybody there.
   */
  check(fields) {
    const client = this.clients.get(fields?.client_id), uri = fields?.redirect_uri;
    if (!client || !client.redirectUris.includes(uri)) unknownClient();
    const { response_type: type, scope, state, code_challenge: challenge, code_challenge_method: method } = fields;
    const asked = typeof scope === 'string' ? scope.split(' ') : [];
    if (type !== 'code' || method !== 'S256' || typeof challenge !== 'string' || !isSecret(challenge)) badRequest();
    if (typeof state !== 'string' || !/^[\x20-\x7e]{1,200}$/.test(state)) badRequest();
    if (!asked.includes('profile') || asked.some(x => !scopes.includes(x))) badRequest();
    if (asked.includes('runner_sync') && (asked.includes('runner') || client.id !== 'theaterblatt')) badRequest();
    return { client: { id: client.id, name: client.name, host: new URL(uri).host }, scopes: scopes.filter(x => asked.includes(x)) };
  }

  /** The person said yes: a code for this request, and the address that takes it back to the site. */
  authorize(uid, fields) {
    const { client, scopes: granted } = this.check(fields);
    this.theater.account(uid);
    const wait = this.limiter.take(`oauth-codes:${uid}`, oauthLimits.codes);
    if (wait) throw Object.assign(new AppError(429, 'Zu viele Anmeldungen kurz nacheinander. Bitte später erneut versuchen.', 'rate_limited'), { retryAfter: wait });
    const code = secret();
    this.store.transaction(() => {
      this.theater.account(uid);
      this.purge();
      this.store.db.prepare('INSERT INTO oauth_codes(hash,uid,client_id,redirect_uri,challenge,scope,expires_at) VALUES(?,?,?,?,?,?,?)').run(hash(code), uid, client.id, fields.redirect_uri, fields.code_challenge, granted.join(' '), this.clock() + oauthLimits.codeMs);
      this.store.audit(uid, 'oauth.authorize', client.id);
    });
    return { redirectUri: `${fields.redirect_uri}?code=${code}&state=${encodeURIComponent(fields.state)}` };
  }

  /**
   * Redeems a code. Only failures count against the address: all players come from the one of their
   * site's server, and what somebody sends it must not lock the others out.
   */
  token(fields, address) {
    try { return this._redeem(fields ?? {}); } catch (e) {
      const wait = e instanceof OAuthError ? this.limiter.take(`oauth-misses:${hash(String(address))}`, oauthLimits.misses) : 0;
      if (wait) throw Object.assign(new OAuthError(429, 'temporarily_unavailable', 'Too many failed requests.'), { retryAfter: wait });
      throw e;
    }
  }
  _redeem({ grant_type: grant, code, redirect_uri: uri, client_id: clientId, code_verifier: verifier }) {
    if (typeof grant !== 'string' || !grant) refuse('invalid_request', 'grant_type is missing.');
    if (grant !== 'authorization_code') refuse('unsupported_grant_type', 'Only authorization_code is supported.');
    if (typeof clientId !== 'string' || !clientId) refuse('invalid_request', 'client_id is missing.');
    if (!this.clients.has(clientId)) refuse('invalid_client', 'Unknown client.');
    if (typeof code !== 'string' || !code || typeof uri !== 'string' || !uri) refuse('invalid_request', 'code or redirect_uri is missing.');
    if (typeof verifier !== 'string' || !/^[A-Za-z0-9._~-]{43,128}$/.test(verifier)) refuse('invalid_request', 'code_verifier is missing or malformed.');
    const token = secret(), codeHash = hash(code);
    const result = this.store.transaction(() => {
      this.purge();
      const row = this.store.db.prepare('SELECT * FROM oauth_codes WHERE hash=?').get(codeHash);
      if (!row) return null;
      // Somebody has this code who should not: whoever came first loses what they got (RFC 6749, 4.1.2).
      if (row.used) { this.store.db.prepare('DELETE FROM oauth_tokens WHERE code_hash=?').run(codeHash); return null; }
      // One attempt per code, also a wrong one. It is remembered for as long as its token lives.
      const now = this.clock(), sync = row.scope.split(' ').includes('runner_sync');
      const valid = row.client_id === clientId && row.redirect_uri === uri && same(row.challenge, hash(verifier)) && this._approved(row.uid);
      const until = now + (valid && sync ? oauthLimits.runnerMs : oauthLimits.tokenMs);
      this.store.db.prepare('UPDATE oauth_codes SET used=1, expires_at=? WHERE hash=?').run(until, codeHash);
      if (!valid) return null;
      const add = this.store.db.prepare('INSERT INTO oauth_tokens(hash,uid,client_id,scope,code_hash,expires_at) VALUES(?,?,?,?,?,?)');
      add.run(hash(token), row.uid, clientId, row.scope, codeHash, now + oauthLimits.tokenMs);
      const answer = { access_token: token, token_type: 'Bearer', expires_in: oauthLimits.tokenMs / 1000, scope: row.scope };
      if (sync) {
        answer.runner_token = secret();
        answer.runner_expires_in = oauthLimits.runnerMs / 1000;
        add.run(hash(answer.runner_token), row.uid, clientId, 'runner_sync', codeHash, until);
      }
      return answer;
    });
    // Thrown after the commit: a failed attempt must stay used.
    if (result === null) refuse('invalid_grant', 'The code is unknown, expired, already used or belongs to another request.');
    return result;
  }
  _approved(uid) { try { this.theater.account(uid); return true; } catch (e) { if (e instanceof AppError) return false; throw e; } }

  /** Whose token this is. Approval is asked anew each time, like for every request of the app. */
  _access(authorization, runnerOnly = false) {
    const token = authorization?.match(/^Bearer +([\w-]+)$/i)?.[1];
    const row = token && isSecret(token) ? this.store.db.prepare('SELECT uid, scope FROM oauth_tokens WHERE hash=? AND expires_at>?').get(hash(token), this.clock()) : null;
    // A login token always includes profile. The long-lived token has exactly one scope.
    if (!row || (row.scope === 'runner_sync') !== runnerOnly) throw new OAuthError(401, 'invalid_token', 'The access token is missing, unknown or expired.');
    return { account: this.theater.account(row.uid), granted: row.scope.split(' ') };
  }
  userinfo(authorization) {
    const { account, granted } = this._access(authorization);
    return {
      sub: account.uid, name: this.theater.profile(account).displayName, picture: this._pictureId(account) !== null,
      ...(granted.includes('runner_sync') ? this._characters(account) : granted.includes('runner') ? { runner: { owned: this._owned(account) } } : {}),
    };
  }
  _characters(account) {
    return { runner: { owned: this._owned(account).filter(id => id.startsWith('character.')) } };
  }
  runner(authorization) {
    const { account } = this._access(authorization, true);
    return { sub: account.uid, ...this._characters(account) };
  }
  /** The person's own profile picture, as `GET /media/:id` gives it to the app. */
  async picture(authorization, media) {
    const { account } = this._access(authorization), id = this._pictureId(account);
    const missing = () => new AppError(404, 'Kein Profilbild vorhanden.');
    if (!id || !media) throw missing();
    let image;
    try { image = await media.image(account.uid, id); } catch (e) { throw e.code === 'ENOENT' ? missing() : e; }
    this._access(authorization);
    return image;
  }
  _pictureId(account) {
    const id = this.store.get('members', account.personId)?.avatarId, image = id ? this.store.get('media', id) : null;
    return image && !image.hidden && image.kind !== 'website' ? id : null;
  }
  /**
   * `owned` of the wardrobe, for an app that knows roles and unique figures. The wardrobe starts a
   * record for whoever opens it, and with it a place in the Sammel-Rangliste; asking from outside
   * must not do that to somebody who never played.
   */
  _owned({ personId }) {
    const played = this.store.get('runnerProgress', personId) || this.store.get('runnerScores', personId)?.rounds > 0;
    return played ? wardrobeInventory(this.theater, personId) : [];
  }

  purge() { purgeOAuth(this.store, this.clock()); }
}

/** Codes and tokens past their time; also part of the daily clean-up (retention.mjs). */
export function purgeOAuth(store, at) {
  for (const table of ['oauth_codes', 'oauth_tokens']) store.db.prepare(`DELETE FROM ${table} WHERE expires_at <= ?`).run(at);
}

/**
 * The routes for the other site's server: `POST /oauth/token`, `GET /oauth/userinfo` and
 * `/oauth/picture` and `/oauth/runner`. They take no Firebase token, and no browser has a reason to call them.
 * Returns false for every other route.
 */
export async function oauthServerRoute(oauth, { req, res, route, address, media }) {
  if (!['POST /oauth/token', 'GET /oauth/userinfo', 'GET /oauth/picture', 'GET /oauth/runner'].includes(`${req.method} ${route}`)) return false;
  const send = (status, value, headers = {}) => { res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store', Pragma: 'no-cache', ...headers }); res.end(JSON.stringify(value)); };
  try {
    if (req.headers.origin) throw new AppError(403, 'Diese Adresse ist nur für Server gedacht.');
    if (route === '/oauth/token') send(200, oauth.token(await tokenRequest(req), address));
    else if (route === '/oauth/userinfo') send(200, oauth.userinfo(req.headers.authorization));
    else if (route === '/oauth/runner') send(200, oauth.runner(req.headers.authorization));
    else {
      const { bytes, mime } = await oauth.picture(req.headers.authorization, media);
      res.writeHead(200, { 'Content-Type': mime, 'Content-Length': bytes.length, 'Cache-Control': 'private, no-store, max-age=0', Vary: 'Authorization' }); res.end(bytes);
    }
  } catch (e) {
    if (!(e instanceof OAuthError)) throw e;
    send(e.status, { error: e.error, error_description: e.message }, {
      ...(e.status === 401 ? { 'WWW-Authenticate': req.headers.authorization ? 'Bearer error="invalid_token"' : 'Bearer' } : {}),
      ...(e.retryAfter ? { 'Retry-After': String(e.retryAfter) } : {}),
    });
  }
  return true;
}

/** The fields of a token request, sent as a form (RFC 6749) or as JSON. */
async function tokenRequest(req) {
  const chunks = []; let length = 0;
  for await (const chunk of req) {
    if ((length += chunk.length) > oauthLimits.bodyBytes) throw new OAuthError(413, 'invalid_request', 'The request is too large.');
    chunks.push(chunk);
  }
  const body = Buffer.concat(chunks).toString('utf8');
  if (/^application\/x-www-form-urlencoded\b/i.test(req.headers['content-type'] ?? '')) return oauthFields(new URLSearchParams(body)) ?? refuse('invalid_request', 'A field is repeated.');
  try { return JSON.parse(body); } catch { return refuse('invalid_request', 'The body is neither a form nor JSON.'); }
}

/**
 * `OAUTH_EXTRA_REDIRECT_URIS` adds return addresses to known clients, for trying a client on one's
 * own computer: `theaterblatt=http://127.0.0.1:4173/`, several separated by commas. In production
 * there is no plain http: whatever listens on that port of somebody's computer would get the code.
 */
export function oauthFromEnvironment(theater, env = process.env) {
  const extra = (env.OAUTH_EXTRA_REDIRECT_URIS ?? '').split(',').map(x => x.trim()).filter(Boolean).map(entry => {
    const [, id, uri] = entry.match(/^([a-z0-9-]+)=(.+)$/) ?? [];
    if (!oauthClients.some(client => client.id === id)) throw new Error('OAUTH_EXTRA_REDIRECT_URIS names an unknown client');
    if (env.NODE_ENV === 'production' && !uri.startsWith('https:')) throw new Error('OAUTH_EXTRA_REDIRECT_URIS needs https in production');
    return { id, uri };
  });
  return new OAuth({ theater, clients: oauthClients.map(client => ({ ...client, redirectUris: [...client.redirectUris, ...extra.filter(x => x.id === client.id).map(x => x.uri)] })) });
}

// Performance telemetry: anonymous frame, start and API timings from the app (see
// docs/operations.md "Performance-Telemetrie"). Reports carry a random installation id instead
// of the account; the server keeps the account only in memory for the rate limit. Nothing is
// shown in the app: an agent reads the table with scripts/perf-report.mjs.

// Upper bounds (ms) of the frame-time buckets; the last bucket is open. The app uses the same
// edges (lib/core/telemetry/perf_stats.dart), so reports can be merged exactly.
export const frameEdges = Object.freeze([4, 8, 10, 12, 14, 16, 18, 20, 25, 33, 50, 67, 100, 150, 250, 500, 1000]);
// Upper bounds (ms) of the API latency buckets.
export const latencyEdges = Object.freeze([50, 100, 200, 300, 500, 750, 1000, 1500, 2000, 3000, 5000, 10000]);
// Upper bounds (ms) of the server time buckets (`Server-Timing: app;dur`): finer, because the
// server itself mostly needs a few milliseconds. Same length as the latency histogram.
export const serverEdges = Object.freeze([1, 2, 5, 10, 20, 50, 100, 200, 500, 1000, 2000, 5000]);
export const perfTelemetry = Object.freeze({
  maxBytes: 16 * 1024,
  perInstallPerHour: 30,
  perAccountPerHour: 60,
  windowMs: 3600000,
  maxTracked: 5000,
  retentionDays: 30,
  maxRoutes: 16,
  maxApi: 20,
  maxWorst: 5,
  // A report sent twice (e.g. the app closed while sending) is stored once within this window.
  dedupeDays: 3,
});

const kinds = ['app', 'stageRunner'];
const platforms = ['android', 'ios', 'web', 'macos', 'windows', 'linux', 'fuchsia', 'other'];
// The picture levels of a run (RunnerQuality in the app).
const qualities = ['full', 'calm', 'sparse'];
const methods = ['GET', 'POST', 'PUT', 'DELETE'];
const isObject = v => v !== null && typeof v === 'object' && !Array.isArray(v);
const obj = v => isObject(v) ? v : {};
/** A finite number clamped to [min, max] with `digits` decimals, or undefined. */
const num = (v, max, min = 0, digits = 1) => {
  if (typeof v !== 'number' || !Number.isFinite(v)) return undefined;
  const f = 10 ** digits;
  return Math.round(Math.min(max, Math.max(min, v)) * f) / f;
};
const int = (v, max, min = 0) => num(v, max, min, 0);
const bool = v => typeof v === 'boolean' ? v : undefined;
/** A trimmed string of at most `max` characters, limited to `allowed` characters. */
const str = (v, max, allowed = /[^\w .:/()+,;-]/g) => {
  if (typeof v !== 'string') return undefined;
  const s = v.replace(allowed, '').trim().slice(0, max);
  return s || undefined;
};
const oneOf = (v, values) => values.includes(v) ? v : undefined;
const id = v => typeof v === 'string' && /^[A-Za-z0-9-]{16,64}$/.test(v) ? v : undefined;
const reportId = v => typeof v === 'string' && /^[a-f0-9]{16}$/.test(v) ? v : undefined;
const hist = (v, length) => Array.isArray(v) && v.length === length && v.every(x => Number.isInteger(x) && x >= 0 && x <= 1e7) ? v : undefined;
/** Drops undefined fields; returns undefined for an empty object. */
const compact = o => {
  const out = Object.fromEntries(Object.entries(o).filter(([, v]) => v !== undefined));
  return Object.keys(out).length ? out : undefined;
};
const list = (v, max, fn) => {
  const out = Array.isArray(v) ? v.slice(0, max).map(fn).filter(Boolean) : [];
  return out.length ? out : undefined;
};

const ms = v => num(v, 60000);
/** Frame statistics of a session window, a route or a stage runner run. */
const frames = v => {
  if (!isObject(v)) return undefined;
  const n = int(v.n, 1e7);
  const out = compact({
    n, ms: int(v.ms, 864e5), p50: ms(v.p50), p95: ms(v.p95), p99: ms(v.p99), max: ms(v.max),
    j25: int(v.j25, n ?? 0), j50: int(v.j50, n ?? 0), j100: int(v.j100, n ?? 0), h: hist(v.h, frameEdges.length + 1),
    // FrameTiming (build/raster/total span) where the platform reports it.
    ft: int(v.ft, 1e7), b50: ms(v.b50), b95: ms(v.b95), r50: ms(v.r50), r95: ms(v.r95), t95: ms(v.t95),
  });
  return out?.n ? out : undefined;
};
const route = v => str(v, 48, /[^\w.:-]/g);
const events = v => str(v, 64, /[^\w,.:-]/g);
// `b`/`ra`: the longest build and raster time (FrameTiming) of the frames around the jank (`r` is
// the screen). `sy`/`bs`/`wt`/`pn` (web): what the main thread did between the frame before and this
// one: busy right after that frame, busy in all, free and waiting for the browser to begin the
// frame, and how often the app asked (every 10 ms). `sn`/`sw` (Safari): shader programs new in this
// frame and how long the page waited for them.
const worst = v => isObject(v) && ms(v.ms) !== undefined ? compact({ ms: ms(v.ms), r: route(v.r), t: num(v.t, 1e7), in: str(v.in, 12, /[^\w-]/g), ev: events(v.ev), m: int(v.m, 1e7), b: ms(v.b), ra: ms(v.ra), sy: ms(v.sy), bs: ms(v.bs), wt: ms(v.wt), pn: int(v.pn, 1000), sn: int(v.sn, 1000), sw: ms(v.sw) }) : undefined;
const drag = v => {
  const n = isObject(v) ? int(v.n, 1e7) : undefined;
  return n ? compact({ n, g: int(v.g, n), d: int(v.d, n), gd: int(v.gd, n) }) : undefined;
};
// Distances between frames as Safari stamped them; `p10` tells a display throttled to 30 Hz from an
// app too slow for 60 Hz (perf-report.mjs).
const raw = v => {
  const n = isObject(v) ? int(v.n, 1e7) : undefined;
  return n ? compact({ n, p10: ms(v.p10), p50: ms(v.p50) }) : undefined;
};
// Shader programs new since the report before (`n`) and the wait for them (`ms`), split by where they
// were known from: the shipped list (`s`), learned on this device (`l`) or nowhere (`u`). As of now:
// the longest wait (`mx`), the state of the warming (`st`), the programs it compiled (`w`) and how
// long that took before and after the first frame (`a`/`r`). `lost`: lost WebGL contexts.
const shader = v => isObject(v) ? compact({
  st: str(v.st, 16, /[^\w-]/g), n: int(v.n, 1e4), ms: num(v.ms, 6e5), mx: ms(v.mx), s: int(v.s, 1e4), sm: num(v.sm, 6e5), l: int(v.l, 1e4), lm: num(v.lm, 6e5),
  u: int(v.u, 1e4), um: num(v.um, 6e5), w: int(v.w, 1e4), a: int(v.a, 6e5), r: int(v.r, 6e5), lost: int(v.lost, 1000),
}) : undefined;
const api = v => {
  if (!isObject(v)) return undefined;
  const m = oneOf(v.m, methods), p = str(v.p, 80, /[^\w/:.-]/g), n = int(v.n, 1e6);
  if (!m || !p?.startsWith('/') || !n) return undefined;
  // `srv`: histogram of the server's own time (serverEdges); `susp`: calls the app spent (partly)
  // in the background or frozen, left out of the latency histogram.
  return compact({ m, p, n, err: int(v.err, n), off: int(v.off, n), susp: int(v.susp, n), p50: num(v.p50, 120000), p95: num(v.p95, 120000), max: num(v.max, 120000), h: hist(v.h, latencyEdges.length + 1), srv: hist(v.srv, serverEdges.length + 1) });
};

/**
 * The validated, trimmed report, or null when it is not one. Unknown fields are dropped, numbers
 * clamped to plausible ranges and strings shortened to a safe character set.
 */
export function sanitizePerfReport(body) {
  if (!isObject(body) || body.v !== 1) return null;
  const kind = oneOf(body.kind, kinds), install = id(body.install);
  if (!kind || !install) return null;
  const d = obj(body.device), a = obj(body.app), s = obj(body.startup), r = obj(body.run);
  const report = compact({
    v: 1, kind, install, session: id(body.session), seq: int(body.seq, 1e5), rid: reportId(body.rid),
    // Window length and its end in seconds since the app started.
    span: int(body.span, 864e5), up: num(body.up, 1e7),
    device: compact({
      platform: oneOf(d.platform, platforms) ?? 'other', renderer: str(d.renderer, 24, /[^\w-]/g), compiler: str(d.compiler, 16, /[^\w-]/g),
      browser: str(d.browser, 40), os: str(d.os, 40), model: str(d.model, 60), sdk: int(d.sdk, 100), mobile: bool(d.mobile), pwa: bool(d.pwa),
      dpr: num(d.dpr, 8, 0.25, 2), w: int(d.w, 20000), h: int(d.h, 20000), hz: num(d.hz, 500), cores: int(d.cores, 512), mem: num(d.mem, 1024, 0, 2),
      net: str(d.net, 16, /[^\w-]/g), mode: oneOf(d.mode, ['release', 'profile', 'debug']),
    }),
    app: compact({ version: str(a.version, 20, /[^\w.+-]/g), build: str(a.build, 12, /[^\w.-]/g) }),
    // `vis`: page visibility at the start; `hidden`: hidden before the first frame; `fcp`: first
    // contentful paint (web, ms since the navigation).
    startup: compact({ kind: str(s.kind, 16, /[^\w-]/g), nav: str(s.nav, 16, /[^\w-]/g), vis: oneOf(s.vis, ['visible', 'hidden', 'prerender']), hidden: bool(s.hidden), preMs: int(s.preMs, 6e5), fcp: int(s.fcp, 6e5), firstFrameMs: int(s.firstFrameMs, 6e5), readyMs: int(s.readyMs, 6e5), dataMs: int(s.dataMs, 6e5) }),
    frames: frames(body.frames),
    routes: list(body.routes, perfTelemetry.maxRoutes, x => { const f = frames(x), name = route(x?.r); return f && name ? { r: name, ...f } : undefined; }),
    worst: list(body.worst, perfTelemetry.maxWorst, worst),
    // Frames drawn while dragging, each right after another: all, those more than 25 ms after the
    // one before, those with two or more moves at once, and those with both.
    drag: drag(body.drag),
    raw: raw(body.raw),
    shader: shader(body.shader),
    api: list(body.api, perfTelemetry.maxApi, api),
    // `snd`: sound on; `q`: how much of the picture the run drew; `f0`: its first step in ms.
    run: kind === 'stageRunner' ? compact({ ms: int(r.ms, 864e5), m: int(r.m, 1e7), score: int(r.score, 1e8), character: route(r.character), backdrop: route(r.backdrop), fx: route(r.fx), end: str(r.end, 16, /[^\w-]/g), snd: bool(r.snd), q: oneOf(r.q, qualities), f0: ms(r.f0) }) : undefined,
  });
  if (!report.frames && !report.startup && !report.api?.length) return null;
  return report;
}

/** In-memory sliding-window counter; keys are never stored. */
class Limiter {
  constructor(clock) { this.clock = clock; this.hits = new Map(); }
  take(key, max) {
    const at = this.clock(), since = at - perfTelemetry.windowMs;
    if (this.hits.size >= perfTelemetry.maxTracked) {
      for (const [k, times] of this.hits) if (!times.some(t => t > since)) this.hits.delete(k);
      while (this.hits.size >= perfTelemetry.maxTracked) this.hits.delete(this.hits.keys().next().value);
    }
    const recent = (this.hits.get(key) ?? []).filter(t => t > since);
    if (recent.length >= max) return false;
    this.hits.delete(key); this.hits.set(key, [...recent, at]);
    return true;
  }
}

/** Stores accepted reports in the `perf_reports` table (see store.mjs). */
export class PerfTelemetry {
  constructor(store, { clock = () => Date.now() } = {}) { this.store = store; this.clock = clock; this.limiter = new Limiter(clock); }
  /** Records `body` for the signed-in `uid`; returns whether it was stored. Never throws for bad input. */
  record(uid, body) {
    const report = sanitizePerfReport(body);
    if (!report) return false;
    // The account limit is checked first so one account cannot flood with fresh installation ids.
    if (!this.limiter.take(`a:${uid}`, perfTelemetry.perAccountPerHour) || !this.limiter.take(`i:${report.install}`, perfTelemetry.perInstallPerHour)) return false;
    if (this.stored(report)) return false;
    const d = report.device ?? {};
    this.store.db.prepare(`INSERT INTO perf_reports(created_at, install_id, session_id, kind, platform, renderer, browser, os, pwa, app_version, app_build, data)
      VALUES (?,?,?,?,?,?,?,?,?,?,?,?)`).run(new Date(this.clock()).toISOString(), report.install, report.session ?? null, report.kind, d.platform ?? 'other', d.renderer ?? null,
      d.browser ?? null, d.os ?? null, d.pwa === undefined ? null : d.pwa ? 1 : 0, report.app?.version ?? null, report.app?.build ?? null, JSON.stringify(report));
    return true;
  }

  /**
   * Whether `report` arrived before: the same report id or, for apps without one, the same
   * session and sequence number of the installation in the last `dedupeDays`. Reports without a
   * session (older apps) are never matched.
   */
  stored({ install, session, seq, rid }) {
    const since = new Date(this.clock() - perfTelemetry.dedupeDays * 864e5).toISOString();
    const where = (field, value) => this.store.db.prepare(`SELECT 1 FROM perf_reports WHERE ${session ? 'session_id=? AND ' : ''}install_id=? AND created_at>=? AND json_extract(data,'$.${field}')=? LIMIT 1`)
      .get(...(session ? [session] : []), install, since, value);
    if (rid) return !!where('rid', rid);
    return !!session && seq !== undefined && !!where('seq', seq);
  }
}

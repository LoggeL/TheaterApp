import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { runInNewContext } from 'node:vm';
import { buildSeed, emptySeed, formatSeed, seedProblems } from '../../tool/shader-seed.mjs';

const source = name => readFile(new URL('../../web/' + name, import.meta.url), 'utf8');
const ENGINE = 'e'.repeat(40);
const settle = async (rounds = 12) => { for (let i = 0; i < rounds; i++) await new Promise(resolve => setImmediate(resolve)); };

// --- The page: flutter_bootstrap.js ---

/** Safari with a recorded worker, manual timers and a WebGL prototype the script can wrap. */
async function page({ vendor = 'Apple Computer, Inc.', offscreen = true, webgl = true, storage = {}, wait = 0, visibility = 'visible' } = {}) {
  const listeners = {}, timers = [], workers = [], saved = new Map(Object.entries(storage));
  let clock = 1000;
  class WebGL2RenderingContext {
    constructor() { this.canvas = { events: {}, addEventListener: (type, handler) => { this.canvas.events[type] = handler; } }; }
    getAttachedShaders(program) { return program.shaders; }
    getShaderSource(shader) { return shader; }
    linkProgram(program) { program.linked = true; }
    getProgramParameter(program, name) { clock += wait; return [program, name]; }
  }
  const original = { linkProgram: WebGL2RenderingContext.prototype.linkProgram, getProgramParameter: WebGL2RenderingContext.prototype.getProgramParameter };
  class Worker {
    constructor(url) { Object.assign(this, { url, messages: [], terminated: false }); workers.push(this); }
    postMessage(message) { this.messages.push(message); }
    terminate() { this.terminated = true; }
  }
  const add = (type, handler) => { (listeners[type] ??= []).push(handler); };
  const localStorage = { getItem: key => saved.get(key) ?? null, setItem: (key, value) => { saved.set(key, String(value)); }, removeItem: key => { saved.delete(key); } };
  const window = { innerWidth: 390, innerHeight: 844, devicePixelRatio: 2, addEventListener: add, matchMedia: () => ({ matches: false }), Worker, ...(webgl ? { WebGL2RenderingContext } : {}), ...(offscreen ? { OffscreenCanvas: class {} } : {}) };
  const document = { get visibilityState() { return visibility; }, addEventListener: add, documentElement: { clientWidth: 390, clientHeight: 844 } };
  let loaded = 0;
  runInNewContext((await source('flutter_bootstrap.js')).replace(/\{\{\w+\}\}/g, ''), {
    window, document, localStorage, Worker, navigator: { vendor, userAgent: 'Safari' }, performance: { now: () => clock },
    setTimeout: (callback, ms) => { timers.push({ callback, ms }); return timers.length; }, clearTimeout: id => { timers[id - 1].callback = () => {}; },
    _flutter: { buildConfig: { engineRevision: ENGINE }, loader: { load: () => { loaded++; } } },
  });
  const context = new WebGL2RenderingContext();
  return {
    window, workers, saved, context, original, prototype: WebGL2RenderingContext.prototype, loaded: () => loaded,
    fire: type => { for (const handler of listeners[type] ?? []) handler({}); },
    show: state => { visibility = state; for (const handler of listeners.visibilitychange ?? []) handler({}); },
    /** Runs the pending timers of [ms]. */
    time: ms => { for (const timer of timers.splice(0)) (timer.ms === ms ? timer.callback() : timers.push(timer)); },
    /** What Skia does for a new program. */
    draw: (v, f) => { const program = { shaders: ['gl_Position ' + v, f] }; context.linkProgram(program); context.getProgramParameter(program, 1); context.getProgramParameter(program, 2); return program; },
    stats: () => JSON.parse(JSON.stringify(window.theaterShaders)),
  };
}
const fnv = ({ v, f }) => { let h = 0x811c9dc5; for (const text of [v, f]) for (const c of text) h = Math.imul(h ^ c.charCodeAt(0), 0x01000193); return h >>> 0; };

test('the shader warm-up stays away where it cannot help, and the app starts as before', async () => {
  for (const options of [{ vendor: 'Google Inc.' }, { offscreen: false }, { webgl: false }]) {
    const app = await page(options);
    assert.equal(app.loaded(), 1); assert.equal(app.workers.length, 0); assert.equal(app.window.theaterShaders, undefined);
    assert.equal(app.prototype.linkProgram, app.original.linkProgram); assert.equal(app.prototype.getProgramParameter, app.original.getProgramParameter);
  }
});

test('the start programs go out at once, the rest after the first picture, and the worker ends', async () => {
  const app = await page();
  assert.equal(app.loaded(), 1);
  const [worker] = app.workers;
  assert.equal(worker.url, 'shader-warmup.js');
  assert.deepEqual(JSON.parse(JSON.stringify(worker.messages)), [{ type: 'start', seed: 'shader-seed.json', engine: ENGINE, warm: true }]);
  worker.onmessage({ data: { type: 'known', seed: [], learned: [] } });
  worker.onmessage({ data: { type: 'start', programs: 9, ms: 200 } });
  app.fire('flutter-first-frame');
  assert.equal(worker.messages.length, 1, 'the first picture has the compiler to itself');
  app.time(1500);
  assert.equal(worker.messages[1].type, 'rest');
  worker.onmessage({ data: { type: 'done', programs: 60, ms: 1800 } });
  assert(worker.terminated);
  const { state, warmed, startMs, restMs } = app.stats();
  assert.deepEqual({ state, warmed, startMs, restMs }, { state: 'done', warmed: 69, startMs: 200, restMs: 1800 });
  assert.equal(app.saved.has('theaterShaderWarmup'), false);
});

test('new programs are counted by origin, unknown ones are kept once for the next start', async () => {
  const app = await page({ wait: 40 }), [worker] = app.workers;
  // The renderer may be faster than the list.
  const program = app.draw('a', 'one');
  assert(program.linked);
  worker.onmessage({ data: { type: 'known', seed: [fnv({ v: 'gl_Position a', f: 'one' })], learned: [fnv({ v: 'gl_Position a', f: 'two' })] } });
  app.fire('flutter-first-frame'); app.time(1500);
  app.draw('a', 'two'); app.draw('b', 'three'); app.draw('b', 'three');
  assert.equal(app.workers.length, 1, 'nothing is worked out during the frame');
  app.time(4000);
  // Only the first question per program waits for the compiler, and only that one is measured.
  const { programs, waitMs, maxWaitMs, seed, seedMs, learned, learnedMs, unknown, unknownMs } = app.stats();
  assert.deepEqual({ programs, waitMs, maxWaitMs, seed, seedMs, learned, learnedMs, unknown, unknownMs }, { programs: 4, waitMs: 160, maxWaitMs: 40, seed: 1, seedMs: 40, learned: 1, learnedMs: 40, unknown: 2, unknownMs: 80 });
  const saver = app.workers[1], message = JSON.parse(JSON.stringify(saver.messages[0]));
  assert.deepEqual(message, { type: 'save', engine: ENGINE, used: [fnv({ v: 'gl_Position a', f: 'two' })], foreign: null, programs: [{ v: 'gl_Position b', f: 'three', early: true }] });
  saver.onmessage({ data: { type: 'saved' } });
  assert(saver.terminated); assert(!worker.terminated);
  assert.equal(JSON.parse(app.saved.get('theaterShaderStats')).unknown, 2);
});

test('a device that draws with none of the listed programs says so', async () => {
  for (const [seed, foreign] of [[[1, 2, 3], 'shader-seed.json'], [[], null]]) {
    const app = await page();
    app.workers[0].onmessage({ data: { type: 'known', seed, learned: [] } });
    for (let i = 0; i < 8; i++) app.draw('a', 'own ' + i);
    app.time(4000);
    assert.equal(app.workers[1].messages[0].foreign, foreign);
  }
});

test('an error, a missing browser feature or an empty list ends the worker', async () => {
  const failed = await page();
  failed.workers[0].onerror();
  assert(failed.workers[0].terminated); assert.equal(failed.stats().state, 'error');
  failed.draw('a', 'one'); failed.time(4000);
  assert.equal(failed.stats().programs, 1, 'the totals go on');
  assert.equal(failed.workers.length, 1);
  for (const type of ['off', 'unsupported']) {
    const app = await page();
    app.workers[0].onmessage({ data: { type } });
    assert(app.workers[0].terminated); assert.equal(app.stats().state, type);
    assert.equal(app.prototype.linkProgram, app.original.linkProgram); assert.equal(app.prototype.getProgramParameter, app.original.getProgramParameter);
    assert.equal(app.saved.has('theaterShaderWarmup'), false);
  }
});

test('a lost graphics context ends the warm-up for this session and the next start', async () => {
  for (const where of ['page', 'worker']) {
    const app = await page();
    app.draw('a', 'one');
    if (where === 'page') app.context.canvas.events.webglcontextlost(); else app.workers[0].onmessage({ data: { type: 'lost' } });
    assert(app.workers[0].terminated); assert.equal(app.stats().state, 'lost'); assert.equal(app.stats().contextsLost, 1);
    app.fire('flutter-first-frame'); app.time(1500); app.show('hidden'); app.show('visible');
    assert.equal(app.workers.length, 1);
    const flag = app.saved.get('theaterShaderWarmup');
    assert.equal(flag, 'skip');
    const next = await page({ storage: { theaterShaderWarmup: flag } });
    assert.equal(next.stats().state, 'skipped'); assert.equal(next.workers.length, 0);
    // The lists are still read once, so the numbers show what this start cost.
    next.fire('flutter-first-frame'); next.time(1500);
    assert.equal(next.workers[0].messages[0].warm, false);
    next.workers[0].onmessage({ data: { type: 'known', seed: [], learned: [] } });
    assert(next.workers[0].terminated); assert.equal(next.stats().state, 'skipped');
    assert.equal(next.saved.has('theaterShaderWarmup'), false, 'only one start');
  }
});

test('the warm-up pauses in the background; only an end in the foreground counts as a crash', async () => {
  const app = await page(), [worker] = app.workers;
  assert.equal(app.saved.get('theaterShaderWarmup'), 'running');
  app.show('hidden');
  assert.equal(worker.messages.at(-1).type, 'pause'); assert.equal(app.saved.has('theaterShaderWarmup'), false);
  app.show('visible');
  assert.equal(worker.messages.at(-1).type, 'resume'); assert.equal(app.saved.get('theaterShaderWarmup'), 'running');
  const behind = await page({ visibility: 'hidden' });
  assert.deepEqual(behind.workers[0].messages.map(m => m.type), ['start', 'pause']); assert.equal(behind.saved.has('theaterShaderWarmup'), false);
  const crashed = await page({ storage: { theaterShaderWarmup: 'running' } });
  assert.equal(crashed.stats().state, 'skipped');
  app.fire('pagehide');
  assert.equal(app.saved.has('theaterShaderWarmup'), false);
});

test('after two crashes or lost contexts without a complete run the device stays without the warm-up', async () => {
  const FLAG = 'theaterShaderWarmup', FAILS = 'theaterShaderFails';
  // One start after the other in the same browser; `end` is how the session went.
  const start = async (saved, end = () => {}) => { const app = await page({ storage: Object.fromEntries(saved) }); end(app); return app; };
  const crash = () => {}, lose = app => { app.draw('a', 'one'); app.context.canvas.events.webglcontextlost(); app.context.canvas.events.webglcontextlost(); };
  const complete = app => { app.workers[0].onmessage({ data: { type: 'done', programs: 60, ms: 1 } }); };
  const fails = app => JSON.parse(app.saved.get(FAILS) ?? '{"n":0}').n;
  for (const [first, second] of [[crash, crash], [lose, lose], [crash, lose]]) {
    let app = await start(new Map(), first);
    app = await start(app.saved); assert.equal(app.stats().state, 'skipped'); assert.equal(fails(app), 1);
    app = await start(app.saved, second); assert.equal(app.workers.length, 1, 'one more try');
    app = await start(app.saved); assert.equal(app.stats().state, 'off'); assert.equal(fails(app), 2); assert.equal(app.workers.length, 0);
    app = await start(app.saved, lose); assert.equal(app.stats().state, 'off'); assert.equal(app.stats().contextsLost, 2);
    assert.equal(app.saved.has(FLAG), false); assert.equal(fails(app), 2);
    // Another list, worker or engine gets its own chance.
    app = await start([[FAILS, JSON.stringify({ v: 'older ' + JSON.parse(app.saved.get(FAILS)).v, n: 2 })]]);
    assert.equal(app.stats().state, 'start'); assert.equal(app.workers.length, 1);
  }
  // A complete run in between starts the count again.
  let app = await start(new Map(), crash);
  app = await start((await start(app.saved)).saved, complete); assert.equal(app.saved.has(FAILS), false);
  app = await start(app.saved, crash); app = await start(app.saved);
  assert.equal(app.stats().state, 'skipped'); assert.equal(fails(app), 1);
  // A context lost after the run is none of its doing.
  app = await start(new Map(), after => { complete(after); lose(after); });
  assert.equal(fails(app), 0); assert.equal(app.saved.get(FLAG), 'skip');
  // Unreadable leftovers do not stop the start.
  app = await start([[FAILS, 'null']]); assert.equal(app.stats().state, 'start');
  app = await start([[FAILS, '{']]); assert.equal(app.loaded(), 1); assert.equal(app.stats().state, 'start');
});

test('one device can be switched off for good', async () => {
  const app = await page({ storage: { theaterShaderWarmup: 'off' } });
  assert.equal(app.stats().state, 'off'); assert.equal(app.workers.length, 0);
  app.draw('a', 'one'); app.context.canvas.events.webglcontextlost();
  assert.equal(app.saved.get('theaterShaderWarmup'), 'off');
});

// --- The worker: shader-warmup.js ---

const vertex = name => `#version 300 es\nin highp vec2 position;\nin mediump vec4 color;\nvoid main() { gl_Position = vec4(position, 0., 1.); } // ${name}`;
const fragment = name => `#version 300 es\nout mediump vec4 sk_FragColor;\nvoid main() {} // ${name}`;
const layouts = { 'vec2 position,vec4 color': [[2, 5126, 0, 12, 0, 0, 0], [4, 5121, 1, 12, 8, 0, 0]] };
const list = (count, first) => ({ engine: ENGINE, first, layouts, sources: [vertex('v'), ...Array.from({ length: count }, (_, i) => fragment(i))], programs: Array.from({ length: count }, (_, i) => ({ v: 0, f: i + 1 })) });

/** Runs the worker with a WebGL context that finishes each program after `slow` questions. */
async function worker({ seed, extension = true, webgl = true, slow = 2, learned, loseAfter = Infinity } = {}) {
  const messages = [], calls = [], open = new Map(), records = new Map(learned ? [['current', learned]] : []);
  let peak = 0, lost = false;
  const gl = new Proxy({ COMPLETION_STATUS_KHR: 0x91B1 }, { get: (own, name) => {
    if (name in own) return own[name];
    if (typeof name !== 'string') return undefined;
    if (/^[A-Z]/.test(name)) return name;
    return (...args) => {
      calls.push([name, ...args]);
      if (name === 'getExtension') return extension ? { COMPLETION_STATUS_KHR: 'done?' } : null;
      if (name === 'createProgram') { const program = { shaders: [] }; return program; }
      if (name === 'createShader') return {};
      if (name === 'shaderSource') args[0].source = args[1];
      if (name === 'attachShader') args[0].shaders.push(args[1].source);
      if (name === 'linkProgram') { open.set(args[0], slow); peak = Math.max(peak, open.size); }
      if (name === 'getProgramParameter') {
        // Any other question would wait for the compiler.
        assert.equal(args[1], 'done?');
        const left = open.get(args[0]) - 1; open.set(args[0], left);
        if (left > 0) return false;
        open.delete(args[0]); return true;
      }
      if (name === 'drawArraysInstanced' && drawn().length >= loseAfter) lost = true;
      if (name === 'isContextLost') return lost;
      return {};
    };
  } });
  const drawn = () => { const result = []; let current; for (const [name, first] of calls) { if (name === 'useProgram') current = first; if (name === 'drawArraysInstanced') result.push(current.shaders[1].split('// ')[1]); } return result; };
  const later = action => { setImmediate(action); };
  const indexedDB = { open: () => {
    const request = {};
    later(() => {
      const transaction = {}, store = {
        get: key => { const get = {}; later(() => { get.onsuccess({ target: { result: records.get(key) } }); later(() => transaction.oncomplete()); }); return get; },
        put: (value, key) => { records.set(key, JSON.parse(JSON.stringify(value))); },
      };
      request.result = { transaction: () => Object.assign(transaction, { objectStore: () => store }), close() {} };
      request.onsuccess();
    });
    return request;
  } };
  const self = {}, context = { self, indexedDB, console, performance: { now: () => 0 }, setTimeout: (callback, ms) => ms < 1000 && setImmediate(callback), postMessage: message => { messages.push(JSON.parse(JSON.stringify(message))); }, OffscreenCanvas: class { getContext() { return webgl ? gl : null; } }, fetch: async () => ({ ok: true, json: async () => seed }) };
  runInNewContext(await source('shader-warmup.js'), context);
  return { messages, calls, drawn, records, peak: () => peak, post: async (data, rounds) => { self.onmessage({ data }); await settle(rounds); }, start: { type: 'start', seed: 'shader-seed.json', engine: ENGINE, warm: true } };
}

test('the worker warms in two steps and never waits for the compiler', async () => {
  const w = await worker({ seed: list(20, 5) });
  await w.post(w.start, 60);
  assert.deepEqual(w.messages.map(m => m.type), ['known', 'start']);
  assert.equal(w.messages[0].seed.length, 20); assert.equal(w.messages[1].programs, 5);
  assert.deepEqual(w.drawn(), ['0', '1', '2', '3', '4'], 'only the start programs before the first picture');
  assert.equal(w.peak(), 5, 'the start programs together');
  await w.post({ type: 'rest' }, 200);
  assert.deepEqual(w.messages.at(-1), { type: 'done', programs: 15, ms: 0 });
  assert.deepEqual(w.drawn().map(Number), Array.from({ length: 20 }, (_, i) => i));
  assert.equal(w.calls.some(([name]) => name === 'getShaderParameter' || name === 'readPixels' || name === 'finish'), false);
});

test('the rest leaves room for the app: few programs at a time and none in the background', async () => {
  const w = await worker({ seed: list(30, 1), slow: 3 });
  await w.post(w.start, 60);
  await w.post({ type: 'pause' }); await w.post({ type: 'rest' }, 100);
  assert.equal(w.drawn().length, 1);
  await w.post({ type: 'resume' }, 400);
  assert.equal(w.drawn().length, 30); assert(w.peak() <= 4, `${w.peak()} at once`);
});

test('missing browser features and the empty list end the worker without any work', async () => {
  for (const options of [{ extension: false }, { webgl: false }]) {
    const w = await worker({ seed: list(3, 1), ...options });
    await w.post(w.start); assert.deepEqual(w.messages, [{ type: 'unsupported' }]);
  }
  const off = await worker({ seed: emptySeed });
  await off.post(off.start); assert.deepEqual(off.messages, [{ type: 'off' }]); assert.equal(off.calls.length, 0);
});

test('a list of another engine version is not used; what the device learned with this one is', async () => {
  const program = { v: vertex('v'), f: fragment('own'), early: true };
  const w = await worker({ seed: { ...list(5, 2), engine: 'f'.repeat(40) }, learned: { engine: ENGINE, programs: [program] } });
  await w.post(w.start, 60); await w.post({ type: 'rest' }, 60);
  assert.deepEqual(w.drawn(), ['own']); assert.deepEqual(w.messages[0], { type: 'known', seed: [], learned: [fnv(program)] });
  const old = await worker({ seed: list(2, 2), learned: { engine: 'f'.repeat(40), programs: [program] } });
  await old.post(old.start, 60); await old.post({ type: 'rest' }, 60);
  assert.deepEqual(old.drawn(), ['0', '1']);
});

test('learned programs come first, and a list this device never draws with is left out', async () => {
  const programs = [{ v: vertex('v'), f: fragment('early'), early: true }, { v: vertex('v'), f: fragment('late'), early: false }, { v: vertex('v'), f: fragment('1'), early: false }];
  const w = await worker({ seed: list(4, 2), learned: { engine: ENGINE, programs } });
  await w.post(w.start, 100); await w.post({ type: 'rest' }, 100);
  // A learned program the list meanwhile contains is not warmed twice.
  assert.deepEqual(w.drawn(), ['0', '1', 'early', 'late', '2', '3']);
  const foreign = await worker({ seed: list(4, 2), learned: { engine: ENGINE, foreign: 'shader-seed.json', programs } });
  await foreign.post(foreign.start, 100); await foreign.post({ type: 'rest' }, 100);
  assert.deepEqual(foreign.drawn(), ['0', '1', 'early', 'late']);
  const renewed = await worker({ seed: list(4, 2), learned: { engine: ENGINE, foreign: 'shader-seed.old.json', programs } });
  await renewed.post(renewed.start, 100); await renewed.post({ type: 'rest' }, 100);
  assert.deepEqual(renewed.drawn(), ['0', '1', 'early', 'late', '2', '3']);
});

test('a lost context is reported and stops the work', async () => {
  const w = await worker({ seed: list(12, 2), loseAfter: 6 });
  await w.post(w.start, 60); await w.post({ type: 'rest' }, 200);
  assert.equal(w.messages.at(-1).type, 'lost'); assert(w.drawn().length < 12);
});

test('the device keeps a bounded number of programs, the used ones longest', async () => {
  const make = (name, size = 10) => ({ v: vertex('v'), f: fragment(name) + '.'.repeat(size), early: false });
  const old = Array.from({ length: 80 }, (_, i) => make('old' + i));
  const w = await worker({ learned: { engine: ENGINE, programs: old } });
  await w.post({ type: 'save', engine: ENGINE, used: [fnv(old[79])], foreign: null, programs: [make('new'), make('new')] }, 30);
  assert.deepEqual(w.messages, [{ type: 'saved' }]);
  const kept = w.records.get('current').programs.map(p => p.f.match(/\/\/ (\w+)/)[1]);
  assert.equal(kept.length, 80); assert.deepEqual(kept.slice(0, 3), ['new', 'old79', 'old0']); assert(!kept.includes('old78'));
  const big = await worker();
  await big.post({ type: 'save', engine: ENGINE, used: [], foreign: 'shader-seed.json', programs: Array.from({ length: 9 }, (_, i) => make('big' + i, 100000)) }, 30);
  assert(big.records.get('current').programs.length <= 6); assert.equal(big.records.get('current').foreign, 'shader-seed.json');
});

// --- The list and its tool ---

test('the shipped list is complete', async () => {
  assert.deepEqual(seedProblems(JSON.parse(await source('shader-seed.json'))), []);
  assert.deepEqual(seedProblems(emptySeed, ENGINE), [], 'an empty list is the off switch');
});

test('a list of another engine version, missing sources and odd counts are found', () => {
  assert.deepEqual(seedProblems(list(3, 1), ENGINE), []);
  assert.match(seedProblems(list(3, 1), 'f'.repeat(40))[0], /Engine/);
  assert.equal(seedProblems({ ...list(3, 0) }).length, 1);
  assert(seedProblems({ ...list(3, 1), sources: [vertex('v')] }).length > 0);
  assert(seedProblems({ ...list(3, 1), layouts: {} }).length > 0);
});

test('recorded programs become a list without duplicates', () => {
  const inputs = [[0, 'position', 2, 5126, 0, 12, 480, 0, 1, 0], [1, 'color', 4, 5121, 1, 12, 488, 0, 1, 0]], over = [32774, 1, 771, 1, 771];
  const recorded = [{ v: vertex('v'), f: fragment('a'), a: inputs, b: over, fb: 0 }, { v: vertex('v'), f: fragment('a'), a: inputs, b: over, fb: 0 }, { v: vertex('v'), f: fragment('b'), a: inputs, b: 0, fb: 1 }, { v: vertex('v'), f: fragment('c'), a: inputs, b: [32774, 1, 1, 1, 1], fb: 0 }];
  const { seed, warnings } = buildSeed(recorded, { engine: ENGINE, first: 2 });
  assert.deepEqual(warnings, []);
  assert.deepEqual(seed, { engine: ENGINE, first: 1, layouts, sources: [vertex('v'), fragment('a'), fragment('b'), fragment('c')], programs: [{ v: 0, f: 1 }, { v: 0, f: 2, b: null, o: 1 }, { v: 0, f: 3, b: [32774, 1, 1, 1, 1] }] });
  assert.deepEqual(JSON.parse(formatSeed(seed)), seed); assert.deepEqual(JSON.parse(formatSeed(emptySeed)), emptySeed);
});

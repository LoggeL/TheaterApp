// Translates the app's shader programs on a second thread before the app draws with them. In Safari
// the first use of a program otherwise blocks the page until Metal has compiled it (docs/shader-warmup.md).
// Every WebGL call below only sends work; the status of a program is asked for only once
// KHR_parallel_shader_compile reports it as finished, so nothing waits for the compiler.
'use strict';

// The context attributes CanvasKit asks for; other ones lead to other pipeline states.
const ATTRIBUTES = {alpha: true, depth: true, stencil: true, antialias: false, premultipliedAlpha: true, preserveDrawingBuffer: true, powerPreference: 'default', failIfMajorPerformanceCaveat: false};
// Programs in work at the same time after the first picture. The compiler works first come, first
// served: a program the app needs meanwhile waits behind these.
const WIDTH = 4;
// A device that needs longer keeps what it has.
const MAX_WARM_MS = 45000;
// Programs this device drew with that the shipped list does not know.
const MAX_LEARNED = 80;
const MAX_LEARNED_CHARS = 600000;
const SRC_OVER = [32774, 1, 771, 1, 771];

const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
const now = () => performance.now();
// FNV-1a; flutter_bootstrap.js uses the same one to recognize a program.
function hash(program) {
  let h = 0x811c9dc5;
  for (const text of [program.v, program.f]) for (let i = 0; i < text.length; i++) h = Math.imul(h ^ text.charCodeAt(i), 0x01000193);
  return h >>> 0;
}

// --- What this device has learned: one record, valid for one engine version ---

function database(mode, use) {
  return new Promise((resolve, reject) => {
    const open = indexedDB.open('theater-shaders', 1);
    open.onupgradeneeded = () => open.result.createObjectStore('learned');
    open.onerror = open.onblocked = () => reject(open.error);
    open.onsuccess = () => {
      const db = open.result, transaction = db.transaction('learned', mode);
      let result;
      use(transaction.objectStore('learned'), value => { result = value; });
      transaction.oncomplete = () => { db.close(); resolve(result); };
      transaction.onerror = transaction.onabort = () => { db.close(); reject(transaction.error); };
    };
  });
}
const valid = (record, engine) => record?.engine === engine && Array.isArray(record.programs) ? record : {engine, programs: []};
const readLearned = engine => database('readonly', (store, done) => {
  store.get('current').onsuccess = event => done(valid(event.target.result, engine));
});
// `used`: hashes of learned programs the app drew with again; they stay longest. `foreign`: the name
// of a shipped list this device never drew with, or null.
const saveLearned = ({engine, programs, used, foreign}) => database('readwrite', store => {
  store.get('current').onsuccess = event => {
    const old = valid(event.target.result, engine).programs, keep = new Set(used), seen = new Set(), list = [];
    let chars = 0;
    for (const program of [...programs, ...old.filter(p => keep.has(hash(p))), ...old]) {
      const key = hash(program), size = program.v.length + program.f.length;
      if (seen.has(key) || list.length >= MAX_LEARNED || chars + size > MAX_LEARNED_CHARS) continue;
      seen.add(key); chars += size;
      list.push({v: program.v, f: program.f, early: program.early === true});
    }
    store.put({engine, foreign, programs: list}, 'current');
  };
});

// --- Warming ---

const COMPONENTS = {float: 1, vec2: 2, vec3: 3, vec4: 4, uvec2: 2};
// Skia numbers the vertex inputs in the order of their declaration.
const inputs = source => [...source.matchAll(/^(?:flat )?(?:in|attribute) (?:highp |mediump |lowp )?(\w+) (\w+);/gm)].map(([, type, name]) => type + ' ' + name);
// [size, type, normalized, stride, offset, divisor, integer] of every input. The recorded layouts
// cover Skia's geometry processors; an unknown one is laid out the way Skia packs its vertices.
function layoutOf(names, layouts) {
  const known = layouts[names.join()];
  if (known) return known;
  let offset = 0;
  const layout = names.map(input => {
    const [type, name] = input.split(' '), size = COMPONENTS[type] || 4, color = type === 'vec4' && /color/i.test(name), short = type === 'uvec2';
    const at = offset; offset += color || short ? 4 : size * 4;
    return [size, color ? 5121 : short ? 5123 : 5126, color ? 1 : 0, 0, at, 0, short ? 1 : 0];
  });
  for (const input of layout) input[3] = offset;
  return layout;
}

let gl, parallel, vertices, offscreen, bound = null;
/** A context like the one CanvasKit draws with; [version] 1 on iPhone and iPad. */
function connect(version) {
  gl = new OffscreenCanvas(4, 4).getContext(version === 1 ? 'webgl' : 'webgl2', ATTRIBUTES);
  parallel = gl?.getExtension('KHR_parallel_shader_compile');
  if (!parallel || version !== 1) return;
  // What WebGL 2 has built in are extensions here. A shader may only name those that are switched on.
  for (const name of gl.getSupportedExtensions() || []) if (!/lose_context|debug/.test(name)) gl.getExtension(name);
  const instances = gl.getExtension('ANGLE_instanced_arrays');
  gl.vertexAttribDivisor = (i, divisor) => instances?.vertexAttribDivisorANGLE(i, divisor);
  gl.drawArraysInstanced = (mode, first, count, times) => instances ? instances.drawArraysInstancedANGLE(mode, first, count, times) : gl.drawArrays(mode, first, count);
  gl.texStorage2D = (target, levels, format, width, height) => gl.texImage2D(target, 0, gl.RGBA, width, height, 0, gl.RGBA, gl.UNSIGNED_BYTE, null);
}
let paused = false, resume = null;
const awake = async () => { while (paused) await new Promise(resolve => { resume = resolve; }); };

function translate(program, layouts) {
  const handle = gl.createProgram(), names = inputs(program.v);
  for (const [type, source] of [[gl.VERTEX_SHADER, program.v], [gl.FRAGMENT_SHADER, program.f]]) {
    const shader = gl.createShader(type);
    gl.shaderSource(shader, source); gl.compileShader(shader); gl.attachShader(handle, shader);
  }
  names.forEach((input, i) => gl.bindAttribLocation(handle, i, input.split(' ')[1]));
  gl.linkProgram(handle);
  return {handle, layout: layoutOf(names, layouts), blend: program.b === undefined ? SRC_OVER : program.b, offscreen: program.o === 1, colors: /\b(?:sk|gl)_FragColor\b/.test(program.f)};
}
// A triangle without area in the recorded state: Metal builds the pipeline state on the first draw.
function draw({handle, layout, blend, offscreen: target, colors}) {
  if (!vertices) {
    vertices = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, vertices);
    gl.bufferData(gl.ARRAY_BUFFER, 1024, gl.STATIC_DRAW);
  }
  if (target && !offscreen) {
    const texture = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, texture);
    gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA8, 4, 4);
    gl.bindTexture(gl.TEXTURE_2D, null);
    offscreen = gl.createFramebuffer();
    gl.bindFramebuffer(gl.FRAMEBUFFER, offscreen);
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, texture, 0);
    bound = offscreen;
  }
  const frame = target ? offscreen : null;
  if (bound !== frame) gl.bindFramebuffer(gl.FRAMEBUFFER, bound = frame);
  gl.useProgram(handle);
  for (let i = 0; i < 12; i++) if (i >= layout.length) gl.disableVertexAttribArray(i);
  layout.forEach(([size, type, normalized, stride, offset, divisor, integer], i) => {
    gl.enableVertexAttribArray(i);
    if (integer) gl.vertexAttribIPointer(i, size, type, stride, offset);
    else gl.vertexAttribPointer(i, size, type, normalized === 1, stride, offset);
    gl.vertexAttribDivisor(i, divisor);
  });
  if (blend) {
    gl.enable(gl.BLEND);
    gl.blendEquation(blend[0]);
    gl.blendFuncSeparate(blend[1], blend[2], blend[3], blend[4]);
  } else gl.disable(gl.BLEND);
  gl.colorMask(colors, colors, colors, colors);
  gl.drawArraysInstanced(gl.TRIANGLES, 0, 3, 1);
}
/** Returns how many of [list] are ready; the rest took too long. */
async function warm(list, layouts, width) {
  const open = new Set();
  let next = 0, ready = 0, spent = 0, last = now();
  while (next < list.length || open.size) {
    await awake();
    while (next < list.length && open.size < width) open.add(translate(list[next++], layouts));
    for (const program of open) {
      if (!gl.getProgramParameter(program.handle, parallel.COMPLETION_STATUS_KHR)) continue;
      open.delete(program); draw(program); ready++;
    }
    if (gl.isContextLost()) { const error = new Error('The WebGL context was lost.'); error.lost = true; throw error; }
    gl.flush();
    if (open.size) await sleep(8);
    // Time in the background does not count.
    const t = now(); spent += Math.min(t - last, 1000); last = t;
    if (spent > MAX_WARM_MS) break;
  }
  return ready;
}

let rest;
const released = new Promise(resolve => { rest = resolve; });
async function run({seed, engine, warm: allowed}) {
  const list = typeof seed === 'string' ? await fetch(seed).then(response => { if (!response.ok) throw new Error('List: ' + response.status); return response.json(); }) : seed;
  // An empty list is the switch that turns everything off.
  if (!list.programs.length) return postMessage({type: 'off'});
  const learnedRecord = engine ? readLearned(engine).catch(() => valid(null, engine)) : Promise.resolve(valid(null, engine));
  // The list belongs to one engine; another one writes other programs.
  const fits = !engine || list.engine === engine;
  const programs = fits ? list.programs.map(({v, f, b, o}) => ({v: list.sources[v], f: list.sources[f], b, o})) : [];
  const hashes = new Set(programs.map(hash));
  const announce = learned => postMessage({type: 'known', seed: [...hashes], learned: learned.map(hash)});
  const fresh = record => record.programs.filter(program => !hashes.has(hash(program)));
  if (!allowed) return announce(fresh(await learnedRecord));

  connect(list.webgl);
  if (!parallel) return postMessage({type: 'unsupported'});
  let from = now();
  const early = list.first, first = warm(programs.slice(0, early), list.layouts, early || 1);
  // A slow or blocked database must not hold up anything.
  const record = await Promise.race([learnedRecord, sleep(3000).then(() => valid(null, engine))]), learned = fresh(record);
  announce(learned);
  const start = await first + await warm(learned.filter(program => program.early), list.layouts, 16);
  postMessage({type: 'start', programs: start, ms: Math.round(now() - from)});

  await released;
  await awake();
  from = now();
  // A list this device never drew with is not worth the work; a new one gets its chance.
  const ready = await warm([...learned.filter(program => !program.early), ...(record.foreign === seed ? [] : programs.slice(early))], list.layouts, WIDTH);
  // Everything is compiled, so this only waits until the drawing above has been carried out.
  gl.getError();
  postMessage({type: 'done', programs: ready, ms: Math.round(now() - from)});
}

self.onmessage = async ({data}) => {
  try {
    if (data.type === 'pause') paused = true;
    else if (data.type === 'resume') { paused = false; resume?.(); }
    else if (data.type === 'rest') rest();
    else if (data.type === 'start') await run(data);
    else if (data.type === 'save') { await saveLearned(data); postMessage({type: 'saved'}); }
  } catch (error) {
    postMessage({type: error?.lost || gl?.isContextLost() ? 'lost' : 'error', message: String(error?.message ?? error).slice(0, 120)});
  }
};

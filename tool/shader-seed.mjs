// Records the lists of shader programs the web app draws with and checks them. There is one per WebGL version:
// web/shader-seed.json for Safari on a Mac, web/shader-seed-webgl1.json for iPhone and iPad.
// Usage and background: docs/shader-warmup.md
//   node tool/shader-seed.mjs record [--webgl 1] [--url http://127.0.0.1:8787] [--accounts member=mail,admin=mail] [--out list.json]
//   node tool/shader-seed.mjs add programs.json      programs of another recording (a list or what tool/shader-recorder.js notes)
//   node tool/shader-seed.mjs check                  shape, size and engine version of the lists
//   node tool/shader-seed.mjs off                    empty lists switch the warm-up off everywhere
import { readFile, writeFile } from 'node:fs/promises';
import { pathToFileURL } from 'node:url';

/** The shipped lists by WebGL version. A list names version 1 (`webgl`); one without a version is for WebGL 2. */
export const seedFiles = { 2: new URL('../web/shader-seed.json', import.meta.url), 1: new URL('../web/shader-seed-webgl1.json', import.meta.url) };
export const emptySeed = { engine: '', first: 0, layouts: {}, sources: [], programs: [] };
const HEADERS = { 2: '#version 300 es', 1: '#version 100' }, versionOf = source => source?.startsWith(HEADERS[1]) ? 1 : 2;
const SRC_OVER = JSON.stringify([32774, 1, 771, 1, 771]);
const inputs = source => [...source.matchAll(/^(?:flat )?(?:in|attribute) (?:highp |mediump |lowp )?(\w+) (\w+);/gm)].map(([, type, name]) => `${type} ${name}`);

/**
 * The shipped list from recorded programs in the order of their first use: `sources` holds every
 * shader text once, `layouts` the vertex layout per set of inputs, `programs` the pairs with the
 * blend mode (`b`; absent: source over, null: none) and `o: 1` for one drawn into a texture.
 * The first `first` programs belong to the start screen.
 */
export function buildSeed(recorded, { engine, first, webgl = 2 }) {
  const seed = { ...(webgl === 1 ? { webgl } : {}), engine, first: 0, layouts: {}, sources: [], programs: [] }, index = new Map(), seen = new Set(), warnings = [];
  const source = text => { if (!index.has(text)) { index.set(text, seed.sources.length); seed.sources.push(text); } return index.get(text); };
  recorded.forEach((p, position) => {
    const key = `${p.v}\n${p.f}`;
    if (seen.has(key)) return;
    seen.add(key);
    const names = inputs(p.v), byLocation = [...p.a].sort((a, b) => a[0] - b[0]);
    // The worker relies on this order instead of recording the location of every input.
    if (byLocation.some(([location, name], i) => location !== i || name !== names[i]?.split(' ')[1]) || byLocation.length !== names.length) { warnings.push(`Unexpected vertex inputs: ${names.join()}`); return; }
    const start = divisor => Math.min(...byLocation.filter(a => (a[7] > 0) === (divisor > 0)).map(a => a[6]));
    const layout = byLocation.map(([, , size, type, normalized, stride, offset, divisor, , integer]) => [size, type, normalized, stride, offset - start(divisor), divisor, integer]);
    const signature = names.join(), known = seed.layouts[signature];
    if (known && JSON.stringify(known) !== JSON.stringify(layout)) warnings.push(`Two layouts for ${signature}`);
    seed.layouts[signature] ??= layout;
    seed.programs.push({ v: source(p.v), f: source(p.f), ...(p.b ? JSON.stringify(p.b) === SRC_OVER ? {} : { b: p.b } : { b: null }), ...(p.fb ? { o: 1 } : {}) });
    if (position < first) seed.first = seed.programs.length;
  });
  return { seed, warnings };
}
/** One program and one source per line, so a new recording leaves a readable difference. */
export const formatSeed = seed => `{${seed.webgl ? `"webgl":${seed.webgl},` : ''}"engine":${JSON.stringify(seed.engine)},"first":${seed.first},\n"layouts":{${Object.entries(seed.layouts).map(([k, v]) => `\n${JSON.stringify(k)}:${JSON.stringify(v)}`).join()}},\n"sources":[${seed.sources.map(s => `\n${JSON.stringify(s)}`).join()}],\n"programs":[${seed.programs.map(p => `\n${JSON.stringify(p)}`).join()}]}\n`;

/** What is wrong with the list, for the engine this build uses ('' leaves the version out). */
export function seedProblems(seed, engine = '') {
  const problems = [];
  if (!seed.programs.length) return problems; // switched off
  if (engine && seed.engine !== engine) problems.push(`Die Shader-Liste gehört zur Engine ${seed.engine}, gebaut wird mit ${engine}. Neu aufnehmen: docs/shader-warmup.md`);
  if (!(seed.first > 0 && seed.first <= Math.min(24, seed.programs.length))) problems.push(`Startprogramme: ${seed.first}`);
  if (seed.programs.length > 250) problems.push(`${seed.programs.length} Programme sind zu viele.`);
  const used = new Set();
  for (const [i, { v, f }] of seed.programs.entries()) {
    used.add(v).add(f);
    if (!seed.sources[v]?.includes('gl_Position') || ![v, f].every(i => seed.sources[i]?.startsWith(HEADERS[seed.webgl ?? 2]))) { problems.push(`Programm ${i} ist unvollständig.`); continue; }
    if (!seed.layouts[inputs(seed.sources[v]).join()]) problems.push(`Programm ${i} hat kein Eingabeformat.`);
  }
  if (used.size !== seed.sources.length) problems.push('Es gibt unbenutzte Quelltexte.');
  return problems;
}

// Programs in recorder format out of a list, so that `add` can put further ones behind them.
const recordedFrom = seed => seed.programs.map(({ v, f, b, o }) => ({ v: seed.sources[v], f: seed.sources[f], b: b === undefined ? JSON.parse(SRC_OVER) : b ?? 0, fb: o ?? 0, a: inputs(seed.sources[v]).map((input, i) => { const [size, type, normalized, stride, offset, divisor, integer] = seed.layouts[inputs(seed.sources[v]).join()][i]; return [i, input.split(' ')[1], size, type, normalized, stride, offset, divisor, 1, integer]; }) }));

async function main([command, ...rest]) {
  const option = name => { const i = rest.indexOf('--' + name); return i < 0 ? undefined : rest[i + 1]; };
  const name = webgl => 'web/' + seedFiles[webgl].pathname.split('/').at(-1), current = async webgl => JSON.parse(await readFile(seedFiles[webgl], 'utf8'));
  const write = async (recorded, options) => {
    const { seed, warnings } = buildSeed(recorded, options);
    for (const warning of warnings) console.warn(warning);
    const out = option('out');
    await writeFile(out ?? seedFiles[options.webgl], formatSeed(seed));
    console.log(`${out ?? name(options.webgl)}: ${seed.programs.length} Programme, davon ${seed.first} für den Start, Engine ${seed.engine}`);
  };
  if (command === 'off') { for (const webgl of [2, 1]) await writeFile(seedFiles[webgl], formatSeed(webgl === 1 ? { webgl, ...emptySeed } : emptySeed)); console.log('Leere Listen geschrieben: Vorwärmen ist ab der nächsten Auslieferung aus.'); return; }
  if (command === 'check') {
    for (const webgl of [2, 1]) { const problems = seedProblems(await current(webgl), option('engine')); console.log(`${name(webgl)}: ${problems.join('\n') || 'in Ordnung.'}`); if (problems.length) process.exitCode = 1; }
    return;
  }
  if (command === 'add') {
    const file = JSON.parse(await readFile(rest[0], 'utf8')), more = Array.isArray(file) ? file : recordedFrom(file), webgl = versionOf(more[0]?.v), seed = await current(webgl);
    if (more.some(program => versionOf(program.v) !== webgl)) throw new Error('Die Datei mischt Programme für WebGL 1 und 2.');
    await write([...recordedFrom(seed), ...more], { ...seed, webgl }); return;
  }
  if (command !== 'record') throw new Error('Aufruf: node tool/shader-seed.mjs record|add|check|off (docs/shader-warmup.md)');
  const webgl = Number(option('webgl') ?? 2);
  if (!seedFiles[webgl]) throw new Error('--webgl 1 (iPhone, iPad) oder 2 (Mac).');
  const { walk } = await import('./shader-walk.mjs');
  const password = process.env.DEV_ADMIN_PASSWORD ?? (await readFile(new URL('../server/scripts/dev-seed.mjs', import.meta.url), 'utf8')).match(/DEV_ADMIN_PASSWORD \?\? '([^']+)'/)[1];
  const accounts = Object.fromEntries((option('accounts') ?? 'admin=admin@theater.test').split(',').map(pair => pair.split('=')));
  accounts.writer ??= 'sam@theater.test';
  // Without a member account the admin sees the member screens as well.
  for (const name of ['member', 'player', 'admin']) accounts[name] ??= accounts.admin ?? accounts.member;
  const jobs = await walk({ url: option('url') ?? 'http://127.0.0.1:8787', auth: option('auth') ?? '127.0.0.1:9099', accounts, password, webgl, only: option('only')?.split(','), variants: Number(option('variants') ?? Infinity), parallel: Number(option('parallel') ?? 3), shots: option('shots') });
  const done = jobs.filter(job => job.result.programs), engine = done[0]?.result.engine, known = new Set(), start = [], later = [], fresh = {}, zeros = () => Array(Math.max(...done.map(job => job.k)) + 1).fill(0);
  if (!engine) throw new Error('Nichts aufgenommen.');
  // The start screen in both themes first, then every screen in the order of the walk.
  for (const { screen: [name], variant, k, result } of done) for (const program of result.programs) {
    const key = program.v + program.f;
    if (known.has(key)) continue;
    known.add(key); (fresh[name] ??= zeros())[k]++;
    (name === 'heute' && k < 2 && program.t < result.firstFrame + 1500 ? start : later).push(program);
  }
  console.log('Neue Programme je Bildschirm (Spalten: Größe und Farbschema):'); for (const [name, counts] of Object.entries(fresh)) console.log(`  ${name.padEnd(22)}${counts.join('  ')}`);
  const missing = done.filter(job => job.result.missing); if (missing.length) console.log('Nicht gefundene Ziele (Beschriftung in tool/shader-walk.mjs ergänzen):\n' + missing.filter((job, i) => missing.findIndex(other => other.screen === job.screen) === i).map(job => `  ${job.screen[0]}: ${job.result.missing}\n    sichtbar: ${job.result.visible.join(' | ').slice(0, 900)}`).join('\n'));
  await write([...start, ...later], { engine, first: start.length, webgl });
}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) await main(process.argv.slice(2));

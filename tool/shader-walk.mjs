// Walks through all screens of a local web build with WebKit and returns the shader programs each
// one drew with first. Used by tool/shader-seed.mjs; see docs/shader-warmup.md.
// PLAYWRIGHT names a playwright-core package (it is not a dependency of this project).
import { createRequire } from 'node:module';
import { readFile } from 'node:fs/promises';

const IPHONE = { isMobile: true, hasTouch: true, deviceScaleFactor: 3, locale: 'de-DE', timezoneId: 'Europe/Berlin',
  userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1' };
// Rounded corners get different programs depending on where and how large they are, so sizes matter.
const VARIANTS = [[390, 844, 'light'], [390, 844, 'dark'], [375, 667, 'light'], [430, 932, 'dark'], [844, 390, 'light']];

const TABS = { today: [0, /(^|\n)Heute/], schedule: [1, /(^|\n)Termine/], scripts: [2, /(^|\n)(Drehb|Skript|Stück)/], messages: [3, /(^|\n)(Mitteil|Post)/], me: [4, /(^|\n)(Mein Bereich|Ich)/] };
const tab = name => ({ tab: TABS[name] }), link = path => ({ link: path }), down = n => ({ down: n }), optional = pattern => ({ optional: pattern }), play = seconds => ({ play: seconds });
const ADMIN = /^(Admin|Verwaltung)($|\n)/, HINT = /^(Los geht’s|Verstanden|Später|Schließen|Weiter|OK)$/, GAME = [tab('me'), { game: /^Bühnenlauf/ }, 3500, optional(HINT)], WARDROBE = [...GAME, /(^|\n)Garderobe/, 2500];
// [name, account, steps] in the order members usually reach the screens; the list keeps this order.
// A step is a label to tap, a pause in ms or one of the helpers above. Every screen is scrolled and
// touched at the end. Renamed a label? Add the new wording as an alternative (`|`).
export const SCREENS = [
  ['heute', 'member', []],
  ['termine', 'member', [tab('schedule')]],
  ['drehbuecher', 'member', [tab('scripts')]],
  ['mitteilungen', 'member', [tab('messages')]],
  ['ich', 'member', [tab('me')]],
  ['menue', 'member', GAME],
  ['garderobe', 'member', [...WARDROBE, /^Sammlung/, 2500]],
  ['kostuem', 'member', [...WARDROBE, /^Sammlung/, 2500, { at: [.2, .62] }, 1500]],
  // Cards further down open sheets that look different, and with them come other programs.
  ...[1, 2, 3, 4, 5, 6].map(n => [`kostuem-${n + 1}`, 'member', [...WARDROBE, /^Sammlung/, 2500, down(2 * n - 1), { at: [[.5, .8, .2][n % 3], .7] }, 3500]]),
  ['kisten', 'member', [...WARDROBE, /(^|\n)Kisten/, 1500]],
  ['kiste-oeffnen', 'member', [...WARDROBE, /(^|\n)Kisten/, 1500, /kiste öffnen/i, 7000, { at: [.5, .5] }, 2500]],
  ['statistik', 'member', [...WARDROBE, /^Statistik/, 1000]],
  ['kalender', 'member', [...WARDROBE, { at: [.95, .033] }, 2500]],
  ['wochenprobe', 'member', [...GAME, /^Wochenprobe/, 2000]],
  ['ton', 'member', [...GAME, { at: [.82, .033] }, 1500]],
  ['lauf', 'player', [...GAME, /^Vorhang auf/, play(20)]],
  ['termin-detail', 'member', [tab('schedule'), /Ensembleprobe|Szenenprobe|Leseprobe/, 1000]],
  ['termine-kalender', 'member', [tab('schedule'), /^Kalender/]],
  ['terminfinder', 'member', [tab('schedule'), /^Terminfinder/]],
  ['leser', 'member', [link('productions/rig-herbst'), 2500]],
  ['stueck', 'member', [tab('scripts'), /Das Haus|Wenn das Licht|Die |Der /, 2500]],
  ['text-lernen', 'member', [link('productions/rig-herbst'), 1500, /^Weitere Aktionen|^Text lernen/, optional(/^Text lernen/), 1500]],
  ['mitteilung', 'member', [tab('messages'), /Probenplan Januar|Kostüme bitte|Plakate verteilen/]],
  ['abstimmungen', 'member', [tab('messages'), /^Abstimmungen/]],
  ['ensemble', 'member', [tab('me'), /^Unser Ensemble/, 1500]],
  ['profil', 'member', [tab('me'), /^Unser Ensemble/, 1500, { at: [.5, .5] }, 1200]],
  ['teilnahme', 'member', [tab('me'), /^Meine Teilnahme/, 1000]],
  ['galerien', 'member', [tab('me'), /^Galerien/, 2000]],
  ['galerie', 'member', [tab('me'), /^Galerien/, 2000, /Sommerstück/, 2500]],
  ['einstellungen', 'member', [tab('me'), down(1), /^(Benachrichtigungen|Einstellungen)/, 1000]],
  ['neuigkeiten', 'member', [tab('me'), down(2), /^(Changelog|Neuigkeiten|Was ist neu)/, 1000]],
  ['anmelden', null, []],
  ['admin', 'admin', [ADMIN, 800]],
  ['personen', 'admin', [ADMIN, 800, /^Personen & Zugänge/, 1500]],
  ['termin-anlegen', 'admin', [tab('schedule'), /^Termin anlegen/, 1000]],
  ['mitteilung-schreiben', 'admin', [tab('messages'), /^(Neu erstellen|Mitteilung schreiben|Schreiben)/, optional(/^Mitteilung($|\n)/), 1000]],
  ['anwesenheit', 'admin', [ADMIN, 800, /^(Anwesenheit|Rückmeldungen)/, 1500]],
];

const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
// Touches from inside the page: evenly spaced and independent of the test driver.
function touches() {
  let pointer = 100;
  const fire = (type, x, y, id, target) => target.dispatchEvent(new PointerEvent(type, { pointerId: id, pointerType: 'touch', isPrimary: true, bubbles: true, composed: true, cancelable: true, clientX: x, clientY: y, screenX: x, screenY: y, button: type === 'pointermove' ? -1 : 0, buttons: type === 'pointerup' ? 0 : 1, pressure: type === 'pointerup' ? 0 : .5, width: 40, height: 40 }));
  const target = (x, y) => document.elementFromPoint(x, y) ?? document.body, wait = ms => new Promise(resolve => setTimeout(resolve, ms));
  window.recorderTouch = {
    async tap(x, y, hold = 60) { const element = target(x, y), id = ++pointer; fire('pointerdown', x, y, id, element); await wait(hold); fire('pointerup', x, y, id, element); },
    drag: (x, y0, y1, ms) => new Promise(resolve => {
      const element = target(x, y0), id = ++pointer, from = performance.now(); fire('pointerdown', x, y0, id, element);
      const step = () => { const p = Math.min(1, (performance.now() - from) / ms); fire('pointermove', x, y0 + (y1 - y0) * p, id, element); if (p < 1) requestAnimationFrame(step); else { fire('pointerup', x, y1, id, element); resolve(); } };
      requestAnimationFrame(step);
    }),
  };
}

export async function walk({ url, auth, accounts, password, only, variants = VARIANTS.length, parallel = 3, log = console.log }) {
  const origin = new URL(url).origin;
  // The walk opens editors and crates: only ever against a local stack with test accounts.
  if (!['127.0.0.1', 'localhost'].includes(new URL(url).hostname)) throw new Error('Nur gegen einen lokalen Stand aufnehmen.');
  if (!process.env.PLAYWRIGHT) throw new Error('PLAYWRIGHT fehlt: Pfad zu einem playwright-core-Paket.');
  const { webkit } = createRequire(import.meta.url)(process.env.PLAYWRIGHT), recorder = await readFile(new URL('shader-recorder.js', import.meta.url), 'utf8');
  const browser = await webkit.launch(), states = {}, cache = new Map();

  async function open({ state, width = 390, height = 844, theme = 'light', target = '' }) {
    const context = await browser.newContext({ ...IPHONE, viewport: { width, height }, screen: { width, height }, colorScheme: theme, serviceWorkers: 'block', storageState: state });
    // Nothing leaves this computer; the Firebase SDK and fallback fonts are loaded once.
    await context.route(u => /^https?:$/.test(u.protocol) && !['127.0.0.1', 'localhost'].includes(u.hostname), async route => {
      const request = route.request(), { hostname, href } = new URL(request.url()), cors = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*' };
      try {
        if (['www.gstatic.com', 'fonts.gstatic.com'].includes(hostname)) {
          if (!cache.has(href)) cache.set(href, route.fetch().then(async r => ({ status: r.status(), headers: { ...cors, 'content-type': r.headers()['content-type'] }, body: await r.body() })));
          return await route.fulfill(await cache.get(href));
        }
        if (!['identitytoolkit.googleapis.com', 'securetoken.googleapis.com'].includes(hostname)) return await route.abort();
        // Before the app names the emulator the SDK asks the real service about a kept sign-in.
        if (request.method() === 'OPTIONS') return await route.fulfill({ status: 204, headers: cors });
        const answer = await fetch(href.replace('https://', `http://${auth}/`), { method: request.method(), headers: { 'content-type': request.headers()['content-type'] ?? 'application/json' }, body: request.postData() ?? undefined });
        await route.fulfill({ status: answer.status, headers: { ...cors, 'content-type': 'application/json' }, body: await answer.text() });
      } catch { await route.abort().catch(() => {}); }
    });
    await context.addInitScript(() => {
      try { localStorage.setItem('theaterShaderWarmup', 'off'); } catch {}
      Object.defineProperty(navigator, 'standalone', { get: () => true });
      window.addEventListener('flutter-first-frame', () => { window.recorderFirstFrame = performance.now(); }, { once: true });
    });
    await context.addInitScript(recorder); await context.addInitScript(touches);
    const page = await context.newPage(); page.lines = []; page.on('console', message => page.lines.push(message.text()));
    await page.goto(origin + (target ? `/?target=${encodeURIComponent('theaterapp://app/' + target)}` : '/'), { waitUntil: 'commit' });
    await page.waitForFunction(() => window.recorderFirstFrame > 0, null, { timeout: 90000 });
    return page;
  }
  async function login(mail) {
    const page = await open({});
    for (let i = 0; i < 300 && !page.lines.some(line => line.includes('Auth Emulator')); i++) await sleep(100);
    await page.evaluate(async ([mail, password]) => { const sdk = window.firebase_auth, current = sdk.getAuth(); if (!current.emulatorConfig) throw new Error('Der Build ist nicht mit dem Auth-Emulator verbunden.'); await sdk.signInWithEmailAndPassword(current, mail, password); }, [mail, password]);
    await sleep(9000);
    const state = await page.context().storageState({ indexedDB: true }); await page.context().close(); return state;
  }
  for (const [name, mail] of Object.entries(accounts)) { states[name] = await login(mail); log(`Angemeldet: ${name}`); }

  const nodes = page => page.evaluate(() => [...document.querySelectorAll('flt-semantics-host flt-semantics')].map(e => { const b = e.getBoundingClientRect(), own = [...e.childNodes].filter(n => n.nodeType === 3 || n.localName === 'span').map(n => n.textContent).join(' '); return { label: (e.getAttribute('aria-label') || own || '').trim(), role: e.getAttribute('role') || '', x: b.x + b.width / 2, y: b.y + b.height / 2, size: b.width * b.height }; }).filter(n => n.label && n.size > 0 && n.y > 0 && n.y < innerHeight && n.x > 0 && n.x < innerWidth));
  const find = async (page, pattern, timeout = 8000) => { for (const until = Date.now() + timeout; ;) { const hit = (await nodes(page)).filter(n => pattern.test(n.label)).sort((a, b) => a.size - b.size)[0]; if (hit || Date.now() > until) return hit; await sleep(200); } };
  const tap = (page, x, y, hold) => page.evaluate(a => window.recorderTouch.tap(...a), [x, y, hold]), drag = (page, from, to) => { const { width, height } = page.viewportSize(); return page.evaluate(a => window.recorderTouch.drag(...a), [width / 2, height * from, height * to, 220]).then(() => sleep(600)); };

  async function record([name, account, steps], [width, height, theme]) {
    const target = steps.find(step => step.link)?.link, state = account && states[account];
    if (account && !state) return { skipped: `Konto ${account} fehlt` };
    const page = await open({ state: state || undefined, width, height, theme, target });
    try {
      await page.evaluate(() => { const find = root => { for (const e of root.querySelectorAll('*')) { if (e.localName === 'flt-semantics-placeholder') return e; const inner = e.shadowRoot && find(e.shadowRoot); if (inner) return inner; } }; find(document)?.click(); });
      await sleep(3000);
      // One-time hints cover the screens of an account that has not seen them yet.
      for (let i = 0, hint; account && i < 3 && (hint = await find(page, HINT, 700)); i++) { await tap(page, hint.x, hint.y); await sleep(900); }
      let missing, visible;
      for (const step of steps) {
        if (typeof step === 'number') { await sleep(step); continue; }
        if (step.link) continue;
        if (step.down) { for (let i = 0; i < step.down; i++) await drag(page, .75, .3); continue; }
        if (step.at) { await tap(page, width * step.at[0], Math.max(height * step.at[1], step.at[1] < .1 ? 28 : 0)); await sleep(800); continue; }
        if (step.play) { for (const until = Date.now() + step.play * 1000; Date.now() < until;) { await tap(page, width / 2, height * .7, 250 + Math.random() * 300); await sleep(200 + Math.random() * 300); } continue; }
        let hit;
        if (step.game) {
          // The entry only shows for those who play often; everybody gets there through the logo.
          hit = await find(page, step.game, 2000);
          for (let round = 0, logo; !hit && round < 3 && (logo = await find(page, /^Kolpingtheater/, 1500)); round++) { for (let i = 0; i < 7; i++) { await tap(page, logo.x, logo.y, 40); await sleep(80); } await sleep(2000); }
          if (!hit) continue;
        } else if (step.tab) { const bar = (await nodes(page)).filter(n => n.role === 'tab' && n.y > height - 100).sort((a, b) => a.x - b.x); hit = bar.find(n => step.tab[1].test(n.label)) ?? bar[step.tab[0]] ?? await find(page, step.tab[1], 3000); }
        else {
          hit = await find(page, step.optional ?? step, step.optional ? 1500 : 5000);
          // Small screens: the target may be below the fold.
          for (let i = 0; !hit && !step.optional && i < 5; i++) { await drag(page, .75, .35); hit = await find(page, step, 600); }
        }
        if (!hit) { if (step.optional) continue; missing = String(step.tab?.[1] ?? step); visible = (await nodes(page)).map(n => n.label.replace(/\s+/g, ' ').slice(0, 40)); break; }
        await tap(page, hit.x, hit.y); await sleep(1200);
      }
      // Below the fold and under the finger there are more shapes.
      for (const [from, to] of [[.75, .3], [.75, .3], [.75, .3], [.75, .3], [.3, .75], [.3, .75]]) await drag(page, from, to);
      for (const n of (await nodes(page)).filter(n => n.role === 'button').slice(0, 3)) { await page.evaluate(([x, y]) => window.recorderTouch.drag(x, y, y + 60, 500), [n.x, n.y]); await sleep(300); }
      return { missing, visible, ...await page.evaluate(() => ({ programs: window.shaderPrograms, firstFrame: window.recorderFirstFrame, engine: window._flutter?.buildConfig?.engineRevision })) };
    } finally { await page.context().close(); }
  }

  const jobs = SCREENS.filter(([name]) => !only || only.includes(name)).flatMap((screen, i) => VARIANTS.slice(0, variants).map((variant, k) => ({ screen, variant, i, k })));
  const queue = [...jobs];
  await Promise.all(Array.from({ length: parallel }, async () => {
    for (let job; (job = queue.shift());) {
      const label = `${job.screen[0]} ${job.variant.join('x')}`;
      job.result = await record(job.screen, job.variant).catch(error => ({ skipped: error.message.split('\n')[0] }));
      log(`${label}: ${job.result.skipped ? 'ausgelassen, ' + job.result.skipped : job.result.programs.length + ' Programme' + (job.result.missing ? ', FEHLT ' + job.result.missing : '')}`);
    }
  }));
  await browser.close();
  return jobs;
}

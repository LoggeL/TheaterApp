// Walks through all screens of a local web build with WebKit and returns the shader programs each
// one drew with first. Used by tool/shader-seed.mjs; see docs/shader-warmup.md.
// PLAYWRIGHT names a playwright-core package (it is not a dependency of this project).
import { createRequire } from 'node:module';
import { readFile } from 'node:fs/promises';

const IPHONE = { isMobile: true, hasTouch: true, deviceScaleFactor: 3, locale: 'de-DE', timezoneId: 'Europe/Berlin',
  userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1' };
// Playwright's own user agent is that of Safari on a Mac, and an iPad says it is one, too.
const MAC = { deviceScaleFactor: 2, locale: 'de-DE', timezoneId: 'Europe/Berlin' }, IPAD = { ...MAC, isMobile: true, hasTouch: true };
// Rounded corners get different programs depending on where and how large they are, so sizes matter.
const VARIANTS = [[390, 844, 'light'], [390, 844, 'dark'], [375, 667, 'light'], [430, 932, 'dark'], [844, 390, 'light']];
// Whoever writes a play mostly sits at a desk: there its screens are recorded in more sizes than narrow.
const WIDE = [[1440, 900, 'light', MAC], [1440, 900, 'dark', MAC], [1100, 700, 'light', MAC]], NARROW = VARIANTS.slice(0, 2);
// Flutter draws with WebGL 1 on every iPhone and iPad, and tells them by these two values
// (`detectOperatingSystem` in browser_detection.dart). Without them the devices above draw with WebGL 2, like a Mac.
const IOS = new Map([[IPHONE, { platform: 'iPhone', touchPoints: 5 }], [IPAD, { platform: 'MacIntel', touchPoints: 5 }]]);
// The variants for WebGL 1: a tablet besides the phones, and at the desk one instead of the Mac.
const VARIANTS_IOS = [...VARIANTS, [820, 1180, 'light', IPAD]], WIDE_IOS = [[1180, 820, 'light', IPAD], [1180, 820, 'dark', IPAD], [820, 1180, 'light', IPAD]];

const TABS = { today: [0, /(^|\n)Heute/], schedule: [1, /(^|\n)Termine/], scripts: [2, /(^|\n)Drehbuch/], messages: [3, /(^|\n)Post/], me: [4, /(^|\n)Ich/] };
const tab = name => ({ tab: TABS[name] }), down = n => ({ down: n }), optional = pattern => ({ optional: pattern }), play = seconds => ({ play: seconds }), at = (x, y, nearest) => ({ at: [x, y], nearest }), hints = { hints: true };
const type = text => ({ type: text }), key = (name, times = 1) => ({ key: name, times }), hold = pattern => ({ hold: pattern });
// `Julian als Diener · Creepshow 2026, Hellblau`
const COSTUME = / als .+ · .+, /, BACK = /^Zurück/, HINT = /^(Los geht’s|Verstanden|Später|Schließen|Weiter|OK)$/, NEWS = /^Neu im /;
// The reader's view button names the role and the way it shows the text.
const MODE = /· (Lesen|Lernen|Meine Texte|Technik|Nur Cues|Bühne)$/, READER = [tab('scripts'), /^Lesen/, 2500, hints], ADMIN = [/^Admin($|\n)/, 800], GALLERY = [tab('me'), /^Galerien/, 2000], FIGURES = [tab('me'), /^Einstellungen/, 1000, /^Bühnenlauf-Skins/, 3500];
const GAME = [tab('me'), { game: /^Bühnenlauf/ }, 3500, hints], WARDROBE = [...GAME, /(^|\n)Garderobe/, 2500, hints], COLLECTION = [...WARDROBE, /^Sammlung/, 2500], CRATES = [...WARDROBE, /^Kisten/, 1500];
// The screens for writing scripts, at a desk (`wide`) or on a phone. They use the example play of the
// local data (server/fixtures/example-script.mjs).
const EDITOR = [tab('scripts'), /^„Das zwölfte Stück“ bearbeiten/, 4000, hints];
const LINE = /Neun, zehn, elf/, MORE = [/^Mehr$/, 900], PLAN = [...EDITOR, /^Szenenplan/, 1800], FIGURES_OF_PLAY = [...EDITOR, /^Figuren/, 1800];
// Beside the manuscript, or in a sheet where there is no room.
const column = label => [...EDITOR, optional(/^Rollen, Prüfung, Notizen, Verlauf/), 900, label, 1800], more = label => [...EDITOR, ...MORE, label, 1500];
// Lines are changed in the reader, too.
const LINE_SHEET = [tab('scripts'), /^Das zwölfte Stück/, 3000, hints, hold(LINE), 1000];
const WRITING = wide => [
  ['stueck-neu', [tab('scripts'), /^Neues Stück/, 1000, type('Der letzte Bus')]],
  ['editor', EDITOR],
  ['editor-schreiben', [...EDITOR, LINE, 600, key('End'), key('Enter'), key('Alt+Enter'), 600, type('Ol'), key('Enter'), type('Kommt gleich.'), key('Enter'), type('/li'), key('Enter'), type('Blackout'), key('Enter'), type('/'), 900]],
  ['editor-name', [...EDITOR, LINE, 600, key('End'), key('Enter'), optional(/^Zeilenart:/), 900, optional(/^Zeilenart schließen/), 500, key('Alt+Enter'), type('Bri'), 900]],
  ['editor-auswahl', [...EDITOR, ...(wide ? [LINE, 600, key('Shift+ArrowDown', 4)] : [hold(LINE), 800, /Guten Morgen, Oma/, 600]), 1000]],
  ['editor-konflikt', [...EDITOR, { clash: 'Vielleicht' }]],
  ['editor-suche', [...EDITOR, /^Suchen und ersetzen/, 900, type('Stück'), /^Ersetzen$/, 900]],
  ['editor-menue', [...EDITOR, ...MORE]],
  ['editor-szenen', [...EDITOR, wide ? /^Szenen ausblenden/ : /^Szenen$/, 1200]],
  ['editor-szenenplan', PLAN],
  ['editor-stand', [...PLAN, /^Stand setzen/, 1000]],
  ['editor-figuren', FIGURES_OF_PLAY],
  ['editor-figur', [...FIGURES_OF_PLAY, /^HEDWIG/, 1500, optional(/Stichworte/), 1000]],
  ['editor-rollen', column(/^Rollen$/)],
  ['editor-pruefung', column(/^Prüfung/)],
  ['editor-notizen', column(/^Notizen/)],
  ['editor-besetzung', column(/^Besetzung/)],
  ['editor-verlauf', column(/^Verlauf/)],
  ['editor-vergleich', [...column(/^Verlauf/), /Ausgabe 1/, 2500, optional(/Seitdem/), 1500]],
  ['editor-matrix', more(/^Rollenmatrix/)],
  ['editor-einfuegen', [...more(/^Text einfügen/), type('SZENE 9: Der Morgen danach'), key('Enter'), type('HEDWIG: Noch einmal zählen.'), key('Enter'), type('BRITTA: Wozu?'), key('Enter'), type('LICHT: Warm'), 1500]],
  ['editor-springen', [...more(/^Springen/), type('Stück')]],
  ['editor-veroeffentlichen', [...(wide ? [...EDITOR, /^Veröffentlichen/, 2500] : more(/^Veröffentlichen/)), 1000, optional(/^Änderungen ansehen/), 1200]],
  ['editor-leseprobe', [...more(/^Leseprobe/), /^Weiter$/, /^Weiter$/, /^Weiter$/, 1000]],
  ['editor-stimmen', [...more(/^Leseprobe/), /^Stimmen und Einstellungen/, 1200]],
  ['editor-drucken', [...more(/^Drucken/), 2000]],
  ['editor-nur-schreiben', more(/^Nur schreiben/)],
  ...(wide ? [['editor-tasten', more(/^Tasten/)]] : []),
  ['zeile-aktionen', LINE_SHEET],
  ['zeile-bearbeiten', [...LINE_SHEET, /^Zeile bearbeiten/, 1500]],
  ['cue-eintragen', [...LINE_SHEET, /^Cue eintragen/, 1500, type('Licht aus')]],
];
// [name, account, steps, variants] in the order members usually reach the screens; the list keeps this order.
// A step is a label to tap, a pause in ms or one of the helpers above. Every screen is scrolled and
// touched at the end. Renamed a label? Add the new wording as an alternative (`|`).
export const SCREENS = [
  ['heute', 'member', []],
  ['termine', 'member', [tab('schedule')]],
  ['drehbuch', 'member', [tab('scripts')]],
  ['post', 'member', [tab('messages')]],
  ['ich', 'member', [tab('me')]],
  // The logo lights up while it is tapped; no entry has this name, so the way always leads there.
  ['logo', 'member', [{ game: /^$^/ }]],
  // The pause leaves the menu time to prepare the stage behind it.
  ['menue', 'member', [...GAME, 12000]],
  ['garderobe', 'member', COLLECTION],
  ['kostuem', 'member', [...COLLECTION, at(.2, .62, COSTUME), 1500, optional(/^Animation abspielen/), 2500]],
  // Cards further down open pages that look different, and with them come other programs.
  ...[1, 2, 3, 4, 5, 6].map(n => [`kostuem-${n + 1}`, 'member', [...COLLECTION, down(2 * n - 1), at([.5, .8, .2][n % 3], .7, COSTUME), 3500]]),
  ['lauf', 'player', [...GAME, /^Vorhang auf/, play(25)]],
  // Another stage, painted differently; `Gitter` is what lies behind an open sheet.
  ['lauf-buehne', 'admin', [...COLLECTION, /^Bühnenbild:/, 1500, optional(/^Creepshow/), 1200, optional(/^Anlegen/), 1500, optional(/^Gitter/), 800, /^Zurück/, 1800, /^Vorhang auf/, play(15)]],
  ['pause', 'player', [...GAME, /^Vorhang auf/, 1500, /^Pause/, 1000]],
  ['lauf-sparsam', 'player', [...GAME, /^Spieleinstellungen/, 800, /^Sparsam/, 500, /^Fertig/, 800, /^Vorhang auf/, play(15)]],
  ['wochenprobe', 'member', [...GAME, /^Wochenprobe/, 2000]],
  ['wochenprobe-lauf', 'member', [...GAME, /^Wochenprobe/, 2000, /^Training/, play(15)]],
  ['rangliste', 'member', [...GAME, /^Rangliste/, 2000, optional(/^Sammlung/)]],
  ['spieleinstellungen', 'member', [...GAME, /^Spieleinstellungen/, 1000]],
  ['filter', 'member', [...COLLECTION, /^Filter und Reihenfolge/, 1000]],
  ['buehnenbilder', 'member', [...COLLECTION, /^Bühnenbild:/, 2000]],
  ['effekte', 'member', [...COLLECTION, /^Effekt:/, 2000]],
  ['fortschritt', 'member', [...WARDROBE, /^Fortschritt/, 1200]],
  ['stueckgruppe', 'member', [...WARDROBE, /^Fortschritt/, 1200, / Rollen, noch offen/, 2000]],
  ['kisten', 'member', CRATES],
  ['angebote', 'member', [...CRATES, /^Alle \d+ Angebote/, 1200]],
  ['kiste-waehlen', 'member', [...CRATES, /^Kostümkiste öffnen/, 1500]],
  ['kiste-kostuem', 'member', [...CRATES, /^Kostümkiste öffnen/, 1500, /^Hellblau: \d/, 9000]],
  ['kiste-mission', 'player', [...CRATES, /^Missionskiste öffnen/, 9000]],
  ['kiste-ensemble', 'member', [...CRATES, /^Ensemble-Kiste öffnen/, 9000]],
  ['kiste-woche', 'member', [...CRATES, /^Wochenkiste öffnen/, 9000]],
  ['kiste-set', 'player', [...CRATES, /^Set-Kiste öffnen/, 1500, optional(/^Hellblau: \d/), 9000]],
  ['kalender', 'member', [...WARDROBE, at(.95, .033), 2500]],
  ['kalender-tag', 'member', [...WARDROBE, at(.95, .033), 2500, at(.18, .42), 1500]],
  ['termin-detail', 'member', [tab('schedule'), /Ensembleprobe|Szenenprobe|Leseprobe/, 1000]],
  ['termin-antworten', 'member', [tab('schedule'), /^Antworten/, 1000]],
  ['termine-kalender', 'member', [tab('schedule'), /^Kalender/, 800, / 1 Termin$/, 800]],
  ['terminfinder', 'member', [tab('messages'), /^Terminfinder/, 800]],
  ['zeitfenster', 'member', [tab('messages'), /Terminfinder ·/, 1500]],
  ['leser', 'member', READER],
  ['leser-szenen', 'member', [...READER, /^Szenen/, 800, at(.5, .6), 1500]],
  ['leser-rolle', 'member', [...READER, MODE, 1000]],
  ['leser-einstellungen', 'member', [...READER, /^Leseeinstellungen/, 1000]],
  ['leser-suche', 'member', [...READER, /^Im Drehbuch suchen/, 1000]],
  ['leser-merkzettel', 'member', [...READER, /^Merkzettel/, 1000]],
  ['leser-lernen', 'member', [...READER, MODE, 1000, /^Lernen/, 1500]],
  ['leser-buehne', 'member', [...READER, MODE, 1000, /^Bühne/, 1500]],
  ['rolle-waehlen', 'member', [tab('scripts'), /^Rolle wählen/, 1500]],
  ['besetzung', 'member', [tab('scripts'), /^Besetzung/, 1500]],
  ['text-lernen', 'member', [...READER, /^Weitere Aktionen/, 600, /^Text lernen/, 1500]],
  ['text-abfrage', 'member', [...READER, /^Weitere Aktionen/, 600, /^Text lernen/, 1500, at(.5, .955), 1500, optional(/^Aufdecken/), 800]],
  ['mitteilung', 'member', [tab('messages'), /Probenplan Januar|Kostüme bitte|Plakate verteilen/]],
  ['abstimmungen', 'member', [tab('messages'), /^Abstimmungen/]],
  ['abstimmung', 'member', [tab('messages'), /Abstimmung ·/, 1500]],
  ['ensemble', 'member', [tab('me'), /^Unser Ensemble/, 1500]],
  ['profil', 'member', [tab('me'), /^Unser Ensemble/, 1500, at(.5, .5), 1200]],
  ['eigenes-profil', 'member', [tab('me'), /Profil bearbeiten/, 1200]],
  ['teilnahme', 'member', [tab('me'), /^Meine Teilnahme/, 1000]],
  ['abwesenheiten', 'member', [tab('me'), /^Abwesenheiten/, 1000]],
  ['abwesenheit-melden', 'member', [tab('me'), /^Abwesenheiten/, 1000, /^Zeitraum melden/, 1000]],
  ['galerien', 'member', GALLERY],
  ['galerie', 'member', [...GALLERY, /Aufnahmen$/, 2500]],
  ['foto', 'member', [...GALLERY, /Aufnahmen$/, 2500, /^Aufnahme 3/, 2000]],
  ['einstellungen', 'member', [tab('me'), /^Einstellungen/, 1000]],
  ['konto', 'member', [tab('me'), ...[/^Einstellungen/, /^Benachrichtigungen/, BACK, /^Kalender abonnieren/, BACK, /^Passwort ändern/, BACK, /^Anmeldearten/, BACK, /^Synchronisierung/].flatMap(step => [step, 1000])]],
  ['feedback', 'member', [tab('me'), /^Feedback geben/, 1000]],
  ['feedback-verlauf', 'member', [tab('me'), /^Feedback geben/, 1000, /^Mein Feedback/, 1500]],
  ['ueber', 'member', [tab('me'), /^Über die App/, 1000]],
  ['neuigkeiten', 'member', [tab('me'), /^Über die App/, 1000, /^Was ist neu/, 1200]],
  ['anmelden', null, []],
  ['datenschutz', null, [/^Datenschutz/, 1000]],
  ['admin', 'admin', ADMIN],
  ['rueckmeldungen', 'admin', [...ADMIN, /^Rückmeldungen/, 1500]],
  ['anwesenheit', 'admin', [...ADMIN, /^Rückmeldungen/, 1500, /^Anwesenheit/, 1200]],
  ['szenen-planen', 'admin', [...ADMIN, /^Szenen planen/, 1500]],
  ['termin-bearbeiten', 'admin', [...ADMIN, /^Rückmeldungen/, 1500, /^Termin bearbeiten/, 1500]],
  ['termin-anlegen', 'admin', [...ADMIN, /^Termin anlegen/, 1000]],
  ['mitteilung-anlegen', 'admin', [...ADMIN, /^Mitteilung anlegen/, 1000]],
  ['abstimmung-anlegen', 'admin', [...ADMIN, /^Abstimmung anlegen/, 1000]],
  ['push', 'admin', [...ADMIN, /^Push anlegen/, 1000]],
  ['teilnahme-ensemble', 'admin', [...ADMIN, /^Teilnahme im Ensemble/, 1500]],
  ['formular-anlegen', 'admin', [...ADMIN, /^Formulare/, 1000, /^Formular erstellen/, 1200]],
  ['produktionen', 'admin', [...ADMIN, /^Produktionen & Besetzung/, 1500]],
  ['besetzung-bearbeiten', 'admin', [...ADMIN, /^Produktionen & Besetzung/, 1500, /^Besetzung & Team/, 1500]],
  ['ensembles', 'admin', [...ADMIN, /^Ensembles & Verteiler/, 1500]],
  ['personen', 'admin', [...ADMIN, /^Personen & Zugänge/, 1500]],
  ['zugang', 'admin', [...ADMIN, /^Personen & Zugänge/, 1500, /^Zugang verwalten/, 1500]],
  ['rollen', 'admin', [...ADMIN, /^Rollen verwalten/, 1200]],
  ['galerien-verwalten', 'admin', [...ADMIN, /^Galerien/, 1500]],
  ['feedback-verwalten', 'admin', [...ADMIN, /^Feedback/, 1500]],
  ['figuren', 'admin', FIGURES],
  ['figuren-plan', 'admin', [...FIGURES, at(.5, .13), 2500]],
  ['figuren-detail', 'admin', [...FIGURES, /, als .*Live$/, 2500, optional(/^Animation abspielen/), 2500]],
  ...['Kulissen', 'Hindernisse', 'Effekte', 'Unique'].map(kind => [`figuren-${kind.toLowerCase()}`, 'admin', [...FIGURES, new RegExp(`^${kind}$`), 1500, down(1), /, (Live|Gated · .*)$/, 2500, optional(/^Animation abspielen/), 2500]]),
  ['zeitplan', 'admin', [tab('me'), /^Einstellungen/, 1000, /^Release-Zeitplan/, 2500]],
  // Last, because only a few people write: everybody else's programs are prepared first.
  ...WRITING(false).map(([name, steps]) => [name, 'writer', steps, NARROW]),
  ...WRITING(true).map(([name, steps]) => [`${name}-breit`, 'writer', steps, WIDE]),
];

const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
// Touches from inside the page: evenly spaced and independent of the test driver.
function touches() {
  let pointer = 100;
  const fire = (type, x, y, id, target, pointerType = 'touch') => target.dispatchEvent(new PointerEvent(type, { pointerId: id, pointerType, isPrimary: true, bubbles: true, composed: true, cancelable: true, clientX: x, clientY: y, screenX: x, screenY: y, button: type === 'pointermove' ? -1 : 0, buttons: type === 'pointerup' ? 0 : 1, pressure: type === 'pointerup' ? 0 : .5, width: 40, height: 40 }));
  // Scrolling replaces elements; events on one that is gone reach nobody, and the finger would stay down.
  const target = (x, y, last) => last?.isConnected ? last : document.elementFromPoint(x, y) ?? document.body, wait = ms => new Promise(resolve => setTimeout(resolve, ms));
  window.recorderTouch = {
    async tap(x, y, hold = 60) { const element = target(x, y), id = ++pointer; fire('pointerdown', x, y, id, element); await wait(hold); fire('pointerup', x, y, id, element); },
    // With a mouse there is a pointer before and after it is pressed, and what it is over looks different.
    async click(x, y) { const element = target(x, y); fire('pointermove', x, y, 1, element, 'mouse'); await wait(150); fire('pointerdown', x, y, 1, element, 'mouse'); await wait(60); fire('pointerup', x, y, 1, element, 'mouse'); },
    // `stop`: the finger rests before it lets go, so the list does not glide on.
    drag: (x, y0, y1, ms, stop = 0) => new Promise(resolve => {
      const element = target(x, y0), id = ++pointer, from = performance.now(); fire('pointerdown', x, y0, id, element);
      const step = () => { const passed = performance.now() - from, p = Math.min(1, passed / ms); fire('pointermove', x, y0 + (y1 - y0) * p, id, target(x, y0 + (y1 - y0) * p, element)); if (passed < ms + stop) requestAnimationFrame(step); else { fire('pointerup', x, y1, id, target(x, y1, element)); resolve(); } };
      requestAnimationFrame(step);
    }),
  };
}

/** Runs in the page before the app: it plays the game and opens crates, and none of it may be heard. WebKit has no switch for that. */
export function silence() {
  for (const name of ['AudioContext', 'webkitAudioContext']) {
    const Real = window[name]; if (!Real) continue;
    // Sounds end in a node that leads nowhere, and the context never starts.
    const nowhere = new WeakMap();
    Object.defineProperty(Real.prototype, 'destination', { configurable: true, get() { if (!nowhere.has(this)) nowhere.set(this, this.createGain()); return nowhere.get(this); } });
    Real.prototype.resume = () => Promise.resolve();
    window[name] = class extends Real { constructor(...options) { super(...options); super.suspend().catch(() => {}); } };
  }
  Object.defineProperty(HTMLMediaElement.prototype, 'play', { configurable: true, value() { this.muted = true; return Promise.resolve(); } });
  if (window.SpeechSynthesis) SpeechSynthesis.prototype.speak = () => {};
}

// The walk finds its way with the tree for screen readers, and turning that on tells the app that one
// is running. Then it leaves things out, such as the bar above the keyboard of a phone.
const READER_ON = 'copyWith$1$accessibleNavigation(true)', READER_OFF = 'copyWith$1$accessibleNavigation(false)';

/** `webgl`: the version to draw with, 1 for iPhone and iPad, 2 for Safari on a Mac. */
export async function walk({ url, auth, accounts, password, webgl = 2, only, variants = Infinity, parallel = 3, shots, log = console.log }) {
  const origin = new URL(url).origin;
  // The walk opens editors and crates: only ever against a local stack with test accounts.
  if (!['127.0.0.1', 'localhost'].includes(new URL(url).hostname)) throw new Error('Nur gegen einen lokalen Stand aufnehmen.');
  if (!process.env.PLAYWRIGHT) throw new Error('PLAYWRIGHT fehlt: Pfad zu einem playwright-core-Paket.');
  const { webkit } = createRequire(import.meta.url)(process.env.PLAYWRIGHT), recorder = await readFile(new URL('shader-recorder.js', import.meta.url), 'utf8');
  const browser = await webkit.launch(), states = {}, cache = new Map();

  const main = await (await fetch(origin + '/main.dart.js')).text(), app = main.replace(READER_ON, READER_OFF);
  if (app === main) throw new Error('Kein Debug-Build, oder die Engine schaltet die Bedienungshilfe anders ein (READER_ON in tool/shader-walk.mjs).');

  async function open({ state, width = 390, height = 844, theme = 'light', device = IPHONE }) {
    const context = await browser.newContext({ ...device, viewport: { width, height }, screen: { width, height }, colorScheme: theme, serviceWorkers: 'block', storageState: state });
    await context.route(u => u.pathname === '/main.dart.js', route => route.fulfill({ contentType: 'text/javascript', body: app }));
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
    await context.addInitScript(silence);
    await context.addInitScript(() => {
      try { localStorage.setItem('theaterShaderWarmup', 'off'); } catch {}
      Object.defineProperty(navigator, 'standalone', { get: () => true });
      window.addEventListener('flutter-first-frame', () => { window.recorderFirstFrame = performance.now(); }, { once: true });
    });
    if (webgl === 1) await context.addInitScript(({ platform, touchPoints }) => {
      Object.defineProperty(Navigator.prototype, 'platform', { configurable: true, get: () => platform });
      Object.defineProperty(Navigator.prototype, 'maxTouchPoints', { configurable: true, get: () => touchPoints });
    }, IOS.get(device));
    await context.addInitScript(recorder); await context.addInitScript(touches);
    const page = await context.newPage(); page.lines = []; page.on('console', message => page.lines.push(message.text()));
    page.on('request', request => { page.play = request.url().match(/\/productions\/([^/]+)\/script\//)?.[1] ?? page.play; });
    await page.goto(origin + '/', { waitUntil: 'commit' });
    await page.waitForFunction(() => window.recorderFirstFrame > 0, null, { timeout: 90000 });
    // The game's menu prepares its stage only once the worker is done; here there is none.
    await page.evaluate(() => { if (window.theaterShaders) window.theaterShaders.state = 'done'; });
    return page;
  }
  async function login(mail) {
    const page = await open({});
    for (let i = 0; i < 300 && !page.lines.some(line => line.includes('Auth Emulator')); i++) await sleep(100);
    await page.evaluate(async ([mail, password]) => { const sdk = window.firebase_auth, current = sdk.getAuth(); if (!current.emulatorConfig) throw new Error('Der Build ist nicht mit dem Auth-Emulator verbunden.'); await sdk.signInWithEmailAndPassword(current, mail, password); }, [mail, password]);
    await sleep(9000);
    const state = await page.context().storageState({ indexedDB: true }); await page.context().close(); return state;
  }
  const sizes = own => webgl === 2 ? own ?? VARIANTS : own === WIDE ? WIDE_IOS : own ?? VARIANTS_IOS;
  const jobs = SCREENS.filter(([name]) => !only || only.some(wanted => wanted.endsWith('*') ? name.startsWith(wanted.slice(0, -1)) : name === wanted)).flatMap((screen, i) => sizes(screen[3]).slice(0, variants).map((variant, k) => ({ screen, variant, i, k })));
  for (const [name, mail] of Object.entries(accounts)) if (jobs.some(job => job.screen[1] === name)) { states[name] = await login(mail); log(`Angemeldet: ${name}`); }

  const nodes = page => page.evaluate(() => [...document.querySelectorAll('flt-semantics-host [id^="flt-semantic-node"]')].map(e => { const b = e.getBoundingClientRect(), own = [...e.childNodes].filter(n => n.nodeType === 3 || n.localName === 'span').map(n => n.textContent).join(' '); return { id: e.id, label: (e.getAttribute('aria-label') || own || '').trim(), role: e.getAttribute('role') || '', x: b.x + b.width / 2, y: b.y + b.height / 2, size: b.width * b.height }; }).filter(n => n.label && n.size > 0 && n.y > 0 && n.y < innerHeight && n.x > 0 && n.x < innerWidth));
  // Rows behind the tab bar count as not there: a tap would hit the bar.
  const reachable = (list, height) => { const bar = list.find(n => n.role === 'tab' && n.y > height - 100); return bar ? list.filter(n => n.role === 'tab' || n.y < bar.y - 36) : list; };
  const find = async (page, pattern, timeout = 8000) => { for (const until = Date.now() + timeout; ;) { const hit = reachable(await nodes(page), page.viewportSize().height).filter(n => pattern.test(n.label)).sort((a, b) => a.size - b.size)[0]; if (hit || Date.now() > until) return hit; await sleep(200); } };
  const tap = (page, x, y, hold) => page.evaluate(([mouse, ...a]) => mouse && !a[2] ? window.recorderTouch.click(...a) : window.recorderTouch.tap(...a), [page.mouseOnly, x, y, hold]), drag = (page, from, to, ms = 220, stop = 0) => { const { width, height } = page.viewportSize(); return page.evaluate(a => window.recorderTouch.drag(...a), [width / 2, height * from, height * to, ms, stop]).then(() => sleep(600)); };

  // On iPhone and iPad lists glide on for longer, and a tap meanwhile only stops them.
  const rest = async page => { for (let i = 0, last; i < 16; i++) { const places = (await nodes(page)).map(n => `${n.id} ${Math.round(n.y)}`).join(); if (places === last) return; last = places; await sleep(300); } };
  // While a page still loads, its rows move down, and a tap would meet the neighbour. Nothing if it went away meanwhile.
  const steady = async (page, hit) => {
    for (let i = 0; i < 12; i++) {
      await sleep(250);
      const list = await nodes(page), now = list.find(n => n.id === hit.id && n.label === hit.label) ?? list.find(n => n.label === hit.label);
      if (!now || Math.hypot(now.x - hit.x, now.y - hit.y) < 1) return now;
      hit = now;
    }
    return hit;
  };
  // Small screens and landscape: the target may be below the fold. It is where it says once the page has come to rest.
  const seek = async (page, pattern) => {
    let hit = await find(page, pattern, 5000);
    for (let i = 0; !hit && i < 20; i++) { await drag(page, .75, .3, 260, 120); if (await find(page, pattern, 600)) { await sleep(900); await rest(page); hit = await find(page, pattern, 0); } }
    return hit;
  };

  // Holds and lets go at random, starts again after a fall and at the end waits for the result.
  async function playFor(page, ms) {
    const { width, height } = page.viewportSize(), again = () => find(page, /^Nochmal/, 0), from = Date.now();
    for (let round = 1; Date.now() - from < ms; round++) {
      await tap(page, width / 2, height * .7, 150 + Math.random() * 350); await sleep(150 + Math.random() * 350);
      const button = round % 4 === 0 && await again(); if (button) { await tap(page, button.x, button.y); await sleep(1500); }
    }
    for (const until = Date.now() + 15000; Date.now() < until && !await again();) await sleep(500);
    await sleep(2500);
  }

  // Somebody else rewrites a line that is rewritten here as well; `text` is what it begins with.
  async function clash(page, text) {
    const saves = u => /\/script\/ops\/?$/.test(u.pathname) && u.search !== '?by=other', line = await seek(page, new RegExp(text));
    if (!line) return false;
    await page.context().route(saves, route => route.abort());
    await tap(page, line.x, line.y); await sleep(800); await page.keyboard.press('End'); await page.keyboard.press('Shift+Home'); await page.keyboard.type(`${text} weiß es die Fremde seit ${Date.now() % 1000} Tagen.`, { delay: 40 }); await sleep(1500);
    await page.evaluate(async ([text, play]) => {
      const user = window.firebase_auth.getAuth().currentUser;
      const api = async (path, body) => { const answer = await fetch('/api/mobile/v1' + path, { method: body ? 'POST' : 'GET', headers: { authorization: `Bearer ${await user.getIdToken()}`, 'content-type': 'application/json' }, body: body && JSON.stringify(body) }); if (!answer.ok) throw new Error(`${path}: ${answer.status} ${await answer.text()}`); return answer.json(); };
      const { source } = await api(`/productions/${play}/script/source`), block = source.blocks.find(b => b.text.startsWith(text));
      await api(`/productions/${play}/script/ops?by=other`, { batchId: crypto.randomUUID(), base: source.seq, ops: [{ op: 'block.update', id: block.id, rev: block.rev, set: { text: `${text} war es Ole, vor ${Date.now() % 1000} Tagen.` } }] });
    }, [text, page.play]);
    await page.context().unroute(saves); await sleep(9000);
    return true;
  }

  async function record([name, account, steps], [width, height, theme, device = IPHONE]) {
    const state = account && states[account];
    if (account && !state) return { skipped: `Konto ${account} fehlt` };
    const page = await open({ state: state || undefined, width, height, theme, device }); page.mouseOnly = device === MAC;
    try {
      // On a phone only a click right in the middle turns the tree on, and the next one takes the button away.
      const readerButton = () => page.evaluate(() => {
        const find = root => { for (const e of root.querySelectorAll('*')) { if (e.localName === 'flt-semantics-placeholder') return e; const inner = e.shadowRoot && find(e.shadowRoot); if (inner) return inner; } }, button = find(document);
        if (!button) return;
        const { x, y, width, height } = button.getBoundingClientRect();
        button.dispatchEvent(new MouseEvent('click', { bubbles: true, composed: true, clientX: x + width / 2, clientY: y + height / 2 }));
      });
      await readerButton(); await sleep(600); await readerButton();
      await sleep(2400);
      // One-time hints and celebrations cover the screens of an account that has not seen them yet.
      // One that still slides away must not be tapped again: that would hit what is below.
      const closeHints = async (wait = 700) => {
        for (let i = 0, hint; i < 5 && (hint = await find(page, HINT, wait)); i++) {
          if (!(hint = await steady(page, hint))) continue;
          await tap(page, hint.x, hint.y);
          for (let k = 0; k < 20 && (await nodes(page)).some(n => n.id === hint.id); k++) await sleep(250);
          await sleep(400);
        }
      };
      if (account) await closeHints();
      let missing, visible;
      for (const step of steps) {
        if (typeof step === 'number') { await sleep(step); continue; }
        if (step.hints) { await closeHints(2000); continue; }
        if (step.down) { for (let i = 0; i < step.down; i++) await drag(page, .75, .3); await rest(page); continue; }
        if (step.at) {
          const x = width * step.at[0], y = Math.max(height * step.at[1], step.at[1] < .1 ? 28 : 0), far = n => Math.hypot(n.x - x, n.y - y);
          const hit = step.nearest && (await nodes(page)).filter(n => step.nearest.test(n.label)).sort((a, b) => far(a) - far(b))[0];
          await tap(page, hit?.x ?? x, hit?.y ?? y); await sleep(800); continue;
        }
        if (step.play) { await playFor(page, step.play * 1000); continue; }
        if (step.type) { await page.keyboard.type(step.type, { delay: 40 }); await sleep(900); continue; }
        if (step.key) { for (let i = 0; i < step.times; i++) { await page.keyboard.press(step.key); await sleep(250); } await sleep(400); continue; }
        let hit;
        if (step.clash) { if (await clash(page, step.clash)) continue; }
        else if (step.game) {
          // The entry only shows for those who play often; everybody gets there through the logo.
          hit = await find(page, step.game, 2000);
          for (let round = 0, logo; !hit && round < 3 && (logo = await find(page, /^Kolpingtheater/, 1500)); round++) { for (let i = 0; i < 7; i++) { await tap(page, logo.x, logo.y, 40); await sleep(80); } await sleep(2000); }
          if (!hit) continue;
        } else if (step.tab) { const bar = (await nodes(page)).filter(n => n.role === 'tab' && n.y > height - 100).sort((a, b) => a.x - b.x); hit = bar.find(n => step.tab[1].test(n.label)) ?? bar[step.tab[0]] ?? await find(page, step.tab[1], 3000); }
        else hit = step.optional ? await find(page, step.optional, 1500) : await seek(page, step.hold ?? step);
        if (!hit) { if (step.optional) continue; missing = String(step.tab?.[1] ?? step.hold ?? step.clash ?? step); visible = (await nodes(page)).map(n => n.label.replace(/\s+/g, ' ').slice(0, 40)); break; }
        hit = await steady(page, hit) ?? hit;
        // On a busy computer the news about the game may come up only now, above what was found.
        if (step instanceof RegExp && await find(page, NEWS, 0)) { await closeHints(); const again = await seek(page, step); hit = again && await steady(page, again) || hit; }
        await tap(page, hit.x, hit.y, step.hold && 800); await sleep(1200);
        // After a page has slid in, its tabs may still report where they were on the way: then choose by element.
        if (hit.role === 'tab') { await page.evaluate(id => { const tab = document.getElementById(id); if (tab?.getAttribute('aria-selected') === 'false') tab.click(); }, hit.id); await sleep(300); }
      }
      if (shots) await page.screenshot({ path: `${shots}/${name}-${width}x${height}-${theme}.png` });
      // Below the fold and under the finger there are more shapes.
      // Slow and uneven ones leave lists between two pixels, where cut-off text and edges get programs of their own.
      for (const way of [[.75, .3], [.731, .402, 410], [.66, .613, 330], [.75, .3], [.812, .287, 150], [.3, .75], [.383, .452, 370], [.27, .78]]) await drag(page, ...way);
      for (const n of (await nodes(page)).filter(n => n.role === 'button').slice(0, 3)) { await page.evaluate(([x, y]) => window.recorderTouch.drag(x, y, y + 60, 500), [n.x, n.y]); await sleep(300); }
      return { missing, visible, ...await page.evaluate(webgl => ({ programs: window.shaderPrograms.filter(p => p.gl === webgl), others: window.shaderPrograms.filter(p => p.gl !== webgl).length, firstFrame: window.recorderFirstFrame, engine: window._flutter?.buildConfig?.engineRevision }), webgl) };
    } finally { await page.context().close(); }
  }

  const queue = [...jobs];
  await Promise.all(Array.from({ length: parallel }, async () => {
    for (let job; (job = queue.shift());) {
      const label = `${job.screen[0]} ${job.variant.slice(0, 3).join('x')}`;
      job.result = await record(job.screen, job.variant).catch(error => ({ skipped: error.message.split('\n')[0] }));
      // Should Flutter choose otherwise one day, the recording must not go on as if nothing had happened.
      if (job.result.others) throw new Error(`Die App zeichnet nicht mit WebGL ${webgl}: ${job.result.others} Programme einer anderen Version (IOS in tool/shader-walk.mjs).`);
      log(`${label}: ${job.result.skipped ? 'ausgelassen, ' + job.result.skipped : job.result.programs.length + ' Programme' + (job.result.missing ? ', FEHLT ' + job.result.missing : '')}`);
    }
  }));
  await browser.close();
  return jobs;
}

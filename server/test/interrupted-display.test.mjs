import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { runInNewContext } from 'node:vm';

const source = name => readFile(new URL('../../web/' + name, import.meta.url), 'utf8');

/** A page with the start script, WebGL surfaces and manual timers. */
async function page() {
  let visibility = 'visible', reloads = 0, timers = [];
  const listeners = {}, shown = [];
  const surface = extra => class {
    constructor() { Object.assign(this, { events: {}, ...extra }); }
    addEventListener(type, handler) { this.events[type] = handler; }
    getContext(kind) { return kind === 'none' ? null : (this.context ??= { lost: false, isContextLost: () => this.context.lost }); }
    lose() { this.context.lost = true; this.events.webglcontextlost?.(); }
    restore() { this.context.lost = false; this.events.webglcontextrestored?.(); }
  };
  const window = { innerWidth: 390, innerHeight: 844, devicePixelRatio: 2, HTMLCanvasElement: surface({ isConnected: true }), OffscreenCanvas: surface({}), location: { reload: () => { reloads++; } } };
  const document = {
    get visibilityState() { return visibility; },
    addEventListener: (type, handler) => { (listeners[type] ??= []).push(handler); },
    createElement: () => {
      const button = { focused: false, focus() { this.focused = true; }, addEventListener(_, handler) { this.click = handler; } };
      const element = { button, querySelector: () => button, remove: () => { shown.splice(shown.indexOf(element), 1); } };
      return element;
    },
    body: { append: element => { shown.push(element); } },
  };
  runInNewContext((await source('flutter_bootstrap.js')).replace(/\{\{\w+\}\}/g, ''), {
    window, document, navigator: {}, _flutter: { loader: { load() {} } },
    setTimeout: (callback, ms) => { const timer = { callback, ms }; timers.push(timer); return timer; }, clearTimeout: timer => { timers = timers.filter(other => other !== timer); },
  });
  return {
    shown, reloads: () => reloads, timers: () => timers.map(timer => timer.ms),
    canvas: (type = 'HTMLCanvasElement') => { const canvas = new window[type](); canvas.getContext('webgl2'); return canvas; },
    show: state => { visibility = state; for (const handler of listeners.visibilitychange ?? []) handler(); },
    wait: () => { for (const timer of timers.splice(0)) timer.callback(); },
  };
}

test('a lost picture that does not come back is named, and only the person loads the page again', async () => {
  for (const type of ['HTMLCanvasElement', 'OffscreenCanvas']) {
    const app = await page(), canvas = app.canvas(type), other = app.canvas(type);
    assert.equal(canvas.getContext('webgl2'), canvas.context);
    canvas.lose(); other.lose();
    assert.equal(app.shown.length, 0, 'not at once');
    assert.deepEqual(app.timers(), [3000]);
    app.wait();
    assert.equal(app.shown.length, 1);
    const [notice] = app.shown;
    assert.match(notice.innerHTML, /role="alertdialog"/);
    assert.deepEqual(notice.innerHTML.replace(/<[^>]*>/g, '|').split('|').filter(Boolean), ['Die Anzeige wurde unterbrochen.', 'Neu laden']);
    assert(notice.button.focused);
    app.show('hidden'); app.show('visible'); app.wait();
    assert.equal(app.shown.length, 1); assert.equal(app.reloads(), 0);
    notice.button.click();
    assert.equal(app.reloads(), 1);
  }
});

test('a context that returns, a replaced surface and other contexts show nothing', async () => {
  const back = await page(), canvas = back.canvas();
  canvas.lose(); canvas.restore(); back.wait();
  assert.equal(back.shown.length, 0);
  // Late is better than never.
  canvas.lose(); back.wait(); assert.equal(back.shown.length, 1);
  canvas.restore(); assert.equal(back.shown.length, 0);
  // Flutter's own recovery and the surface its loader tries WebGL with: neither is in the page.
  const replaced = await page(), old = replaced.canvas();
  old.lose(); old.isConnected = false; replaced.wait();
  assert.equal(replaced.shown.length, 0);
  const offscreen = await page(), first = offscreen.canvas('OffscreenCanvas');
  first.lose(); offscreen.canvas('OffscreenCanvas'); offscreen.wait();
  assert.equal(offscreen.shown.length, 0);
  const plain = await page(), flat = plain.canvas();
  flat.events = {}; flat.getContext('2d'); assert.equal(flat.getContext('none'), null);
  assert.deepEqual(flat.events, {});
});

test('in the background the time does not run, it starts when the app is back', async () => {
  const app = await page(), canvas = app.canvas();
  app.show('hidden'); canvas.lose();
  assert.deepEqual(app.timers(), []);
  app.show('visible'); assert.deepEqual(app.timers(), [3000]);
  app.show('hidden'); assert.deepEqual(app.timers(), []);
  app.show('visible'); canvas.restore(); app.wait();
  assert.equal(app.shown.length, 0);
});

test('the notice has its colors for light and dark without external files', async () => {
  const index = await source('index.html'), dark = index.slice(index.indexOf('prefers-color-scheme: dark'));
  assert(index.indexOf('#theater-interrupted {') < index.indexOf('prefers-color-scheme: dark'));
  for (const part of ['#theater-interrupted {', '#theater-interrupted > div {', '#theater-interrupted button {']) assert(dark.includes(part), part);
});

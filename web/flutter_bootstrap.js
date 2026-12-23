{{flutter_js}}
{{flutter_build_config}}

// On high-DPR mobile screens (e.g. 3x iPhone = 9x pixel fill rate), cap Flutter's
// backing-store DPR at 2x to cut WebGL fill-rate, VRAM and Metal compositing bandwidth
// by ~56% while keeping 300+ ppi Retina sharpness. Desktop displays are unaffected.
(() => {
  'use strict';
  const nav = navigator || {};
  const minDim = Math.min(window.innerWidth || 0, window.innerHeight || 0);
  const smallViewport = minDim > 0 && minDim <= 520;
  const mobile = /iPad|iPhone|iPod|Android|Mobile/i.test(nav.userAgent || '') ||
    (nav.platform === 'MacIntel' && (nav.maxTouchPoints || 0) > 1) ||
    (typeof window.matchMedia === 'function' && window.matchMedia('(pointer: coarse)').matches) ||
    smallViewport;
  if (mobile && (window.devicePixelRatio || 1) > 2) {
    try {
      const desc = Object.getOwnPropertyDescriptor(window, 'devicePixelRatio') ||
        (typeof Window !== 'undefined' && Object.getOwnPropertyDescriptor(Window.prototype, 'devicePixelRatio'));
      if (!desc || desc.configurable) {
        const nativeGet = desc && typeof desc.get === 'function' ? desc.get : null;
        const clamp = v => (v > 2 ? 2 : v);
        let lastRaw = nativeGet ? nativeGet.call(window) : 2;
        // Expose the capped DPR as a plain data property (not a JS getter) so
        // Flutter's frequent per-frame devicePixelRatio reads stay on the fast
        // property-load path without invoking a getter closure every read.
        Object.defineProperty(window, 'devicePixelRatio', {
          configurable: true,
          enumerable: true,
          writable: true,
          value: clamp(lastRaw),
        });
        if (nativeGet) {
          function watchMedia() {
            if (typeof window.matchMedia !== 'function') return;
            const mq = window.matchMedia(`(resolution: ${lastRaw}dppx)`);
            if (mq && typeof mq.addEventListener === 'function') {
              mq.addEventListener('change', syncDpr, {once: true, passive: true});
            }
          }
          function syncDpr() {
            const raw = nativeGet.call(window);
            if (raw !== lastRaw) {
              lastRaw = raw;
              window.devicePixelRatio = clamp(raw);
              watchMedia();
            }
          }
          if (typeof window.addEventListener === 'function') {
            window.addEventListener('resize', syncDpr, {passive: true});
          }
          if (window.visualViewport && typeof window.visualViewport.addEventListener === 'function') {
            window.visualViewport.addEventListener('resize', syncDpr, {passive: true});
          }
          watchMedia();
        }
      }
    } catch (_) {}
  }

  const ios = /iPad|iPhone|iPod/.test(nav.userAgent || '') ||
    (nav.platform === 'MacIntel' && (nav.maxTouchPoints || 0) > 1);
  if (ios && typeof window.addEventListener === 'function') {
    // On iOS Safari and Home-Screen Web-Apps, rotating portrait <-> landscape
    // can leave a residual page/visualViewport scroll offset (e.g. the former
    // portrait status bar height) or fire visualViewport.resize before
    // documentElement.clientWidth/clientHeight settle, shifting touch targets
    // relative to the Flutter canvas. Keep scroll anchored at (0, 0) when no
    // text input is focused and re-sync Flutter's FullPageDimensionsProvider
    // once the rotation finishes settling.
    const isTextInputFocused = () => {
      const el = typeof document !== 'undefined' ? document.activeElement : null;
      if (!el) return false;
      const tag = el.tagName;
      return tag === 'INPUT' || tag === 'TEXTAREA' || el.isContentEditable === true;
    };
    const readDocSize = () => {
      const doc = typeof document !== 'undefined' ? document.documentElement : null;
      return [
        doc ? doc.clientWidth : (window.innerWidth || 0),
        doc ? doc.clientHeight : (window.innerHeight || 0),
      ];
    };
    let [lastW, lastH] = readDocSize();
    let syncTimers = [];
    let resettingScroll = false;
    const resetScroll = () => {
      if (resettingScroll || isTextInputFocused()) return false;
      const vv = window.visualViewport;
      if (vv && (vv.scale || 1) > 1.01) return false;
      const shifted = (window.scrollX || 0) !== 0 || (window.scrollY || 0) !== 0 ||
        (vv && ((vv.offsetLeft || 0) !== 0 || (vv.offsetTop || 0) !== 0));
      if (shifted && typeof window.scrollTo === 'function') {
        resettingScroll = true;
        try {
          window.scrollTo(0, 0);
        } finally {
          resettingScroll = false;
        }
        return true;
      }
      return false;
    };
    const syncViewport = () => {
      const scrolled = resetScroll();
      const [w, h] = readDocSize();
      if (scrolled || w !== lastW || h !== lastH) {
        lastW = w;
        lastH = h;
        const vv = window.visualViewport;
        if (vv && typeof vv.dispatchEvent === 'function') {
          try { vv.dispatchEvent(new Event('resize')); } catch (_) {}
        }
      }
    };
    const scheduleViewportSync = () => {
      for (const id of syncTimers) clearTimeout(id);
      syncTimers = [];
      if (typeof requestAnimationFrame === 'function') {
        requestAnimationFrame(syncViewport);
      }
      for (const delay of [150, 350]) {
        syncTimers.push(setTimeout(syncViewport, delay));
      }
    };
    window.addEventListener('orientationchange', scheduleViewportSync, {passive: true});
    if (typeof screen !== 'undefined' && screen && screen.orientation &&
        typeof screen.orientation.addEventListener === 'function') {
      screen.orientation.addEventListener('change', scheduleViewportSync, {passive: true});
    }
    window.addEventListener('scroll', resetScroll, {passive: true});
    if (window.visualViewport && typeof window.visualViewport.addEventListener === 'function') {
      window.visualViewport.addEventListener('scroll', resetScroll, {passive: true});
    }
  }

  // The web plugin of google_sign_in asks for Google's script as soon as it is registered, before Dart's main().
  // On the web the app signs in with Firebase's window instead (lib/core/identity.dart) and never uses that
  // script, so the plugin's one request is left out. A test holds that nothing on the web needs it.
  const head = typeof document !== 'undefined' && document.head;
  if (head && typeof head.appendChild === 'function') {
    const {appendChild} = head;
    head.appendChild = function (node) {
      if (!node || node.src !== 'https://accounts.google.com/gsi/client') return appendChild.call(this, node);
      delete head.appendChild;
      return node;
    };
  }

  // Safari blocks the page while Metal compiles a shader program the app draws with for the first time.
  // A worker compiles the known ones ahead of that, and programs it did not know are kept for the next
  // start (web/shader-warmup.js, docs/shader-warmup.md). Only for WebKit, which runs the CanvasKit build.
  // `window.theaterShaders` holds this session's numbers for the performance telemetry.
  if (nav.vendor === 'Apple Computer, Inc.' && window.WebGL2RenderingContext && window.OffscreenCanvas && window.Worker) {
    // Skia writes other programs for WebGL 1, so each version has its own list. Flutter draws with version 1 on every
    // iPhone and iPad and recognizes them like this (browser_detection.dart). It is only a first guess, because the
    // worker starts before Flutter does: the first program the page links decides (`drawsWith`).
    const apple = nav.platform || '';
    let webgl = /iphone|ipad|ipod/i.test(apple) || (apple.startsWith('Mac') && nav.maxTouchPoints > 2) ? 1 : 2;
    const LISTS = {1: 'shader-seed-webgl1.json', 2: 'shader-seed.json'};
    const FLAG = 'theaterShaderWarmup', FAILS = 'theaterShaderFails', WORKER = 'shader-warmup.js';
    const now = () => performance.now();
    const store = (key, value) => { try { value === null ? localStorage.removeItem(key) : localStorage.setItem(key, value); } catch (_) {} };
    // 'off': switched off on this device; 'skip': the last session lost its graphics context;
    // 'running': the last session ended in the foreground while warming, so it may have crashed.
    let flag = null;
    try { flag = localStorage.getItem(FLAG); } catch (_) {}
    const engine = (_flutter.buildConfig || {}).engineRevision || '';
    // Crashes and lost contexts while warming. After the second one without a complete run in between, the device
    // stays without the warm-up until the engine, the list or the worker changes (their names carry a hash).
    const edition = [engine, LISTS[webgl], WORKER].join(' ');
    let fails = 0;
    try {
      const saved = JSON.parse(localStorage.getItem(FAILS));
      if (saved && saved.v === edition) fails = saved.n;
    } catch (_) {}
    const failed = () => store(FAILS, JSON.stringify({v: edition, n: ++fails}));
    if (flag === 'running') failed();
    const off = flag === 'off' || fails >= 2, allowed = !off && flag === null;
    if (flag !== null && flag !== 'off') store(FLAG, flag = null);
    const stats = window.theaterShaders = {
      state: allowed ? 'start' : off ? 'off' : 'skipped', webgl,
      programs: 0, waitMs: 0, maxWaitMs: 0, lastAt: 0,
      seed: 0, seedMs: 0, learned: 0, learnedMs: 0, unknown: 0, unknownMs: 0,
      warmed: 0, startMs: 0, restMs: 0, contextsLost: 0,
    };
    let worker = null, known = null, active = null, fresh = null, timer = 0, firstFrameAt = 0, collect = true, listed = false, sure = false;
    const contexts = new WeakSet(), waiting = [], unsaved = [], used = [], unhooks = [];
    const hidden = () => document.visibilityState === 'hidden';
    const stop = state => {
      if (worker) worker.terminate();
      worker = null;
      stats.state = state;
      // Without the lists nothing can be told apart; the totals go on.
      if (!known) { collect = false; waiting.length = 0; }
      if (flag === 'running') store(FLAG, flag = null);
    };
    const lost = () => {
      stats.contextsLost++;
      if (off) return;
      if (allowed && worker) failed();
      stop('lost');
      store(FLAG, flag = 'skip');
    };
    const spawn = message => {
      const next = new Worker(WORKER);
      next.onerror = () => { if (worker === next) stop('error'); else next.terminate(); };
      next.postMessage(message);
      return next;
    };
    const mark = running => {
      if (flag === 'running' && !running) store(FLAG, flag = null);
      if (flag === null && running) store(FLAG, flag = 'running');
    };
    // The same hash as in the worker.
    const hash = ({v, f}) => {
      let h = 0x811c9dc5;
      for (const text of [v, f]) for (let i = 0; i < text.length; i++) h = Math.imul(h ^ text.charCodeAt(i), 0x01000193);
      return h >>> 0;
    };
    // Runs well after the frame that needed the programs.
    const classify = () => {
      timer = 0;
      if (!known) return;
      for (const program of waiting.splice(0)) {
        const key = hash(program), kind = known.get(key) || 'unknown';
        stats[kind]++;
        stats[kind + 'Ms'] += program.ms;
        if (kind === 'learned') used.push(key);
        if (!known.has(key)) { known.set(key, kind); unsaved.push(program); }
      }
      if (unsaved.length && engine) {
        // Not one of the first programs is in the list: it was recorded for other devices.
        const foreign = listed && stats.programs >= 8 && stats.seed === 0 ? LISTS[webgl] : null;
        const saver = spawn({type: 'save', engine, used, foreign,
          programs: unsaved.splice(0).map(({v, f, early}) => ({v, f, early}))});
        saver.onmessage = () => saver.terminate();
      }
      store('theaterShaderStats', JSON.stringify({...stats, at: Date.now(), engine}));
    };
    const later = () => { if (!timer) timer = setTimeout(classify, 4000); };
    // Asking for the link status is where the page waits for the compiler; Skia does it right after linking.
    const hook = (version, gl) => {
      const {linkProgram, getProgramParameter} = gl;
      gl.linkProgram = function (program) {
        if (!sure) drawsWith(version);
        if (!contexts.has(this)) {
          contexts.add(this);
          this.canvas.addEventListener('webglcontextlost', lost);
        }
        fresh = program;
        active = {v: '', f: '', ms: 0, early: !firstFrameAt || now() - firstFrameAt < 1500};
        for (const shader of this.getAttachedShaders(program) || []) {
          const source = this.getShaderSource(shader) || '';
          active[source.includes('gl_Position') ? 'v' : 'f'] = source;
        }
        return linkProgram.call(this, program);
      };
      gl.getProgramParameter = function (program, name) {
        if (program !== fresh) return getProgramParameter.call(this, program, name);
        fresh = null;
        const from = now(), result = getProgramParameter.call(this, program, name), ms = now() - from;
        active.ms = ms;
        stats.programs++; stats.waitMs += ms; stats.lastAt = from + ms;
        if (ms > stats.maxWaitMs) stats.maxWaitMs = ms;
        if (collect) waiting.push(active);
        active = null;
        later();
        return result;
      };
      unhooks.push(() => { gl.linkProgram = linkProgram; gl.getProgramParameter = getProgramParameter; });
    };
    hook(2, window.WebGL2RenderingContext.prototype);
    if (window.WebGLRenderingContext) hook(1, window.WebGLRenderingContext.prototype);
    const unhook = state => {
      for (const undo of unhooks) undo();
      stop(state);
    };
    const begin = warm => {
      worker = spawn({type: 'start', seed: LISTS[webgl], engine, warm});
      worker.onmessage = ({data}) => {
        switch (data.type) {
          case 'known':
            known = new Map([...data.learned.map(key => [key, 'learned']), ...data.seed.map(key => [key, 'seed'])]);
            listed = data.seed.length > 0;
            if (waiting.length) later();
            if (!warm) stop(stats.state);
            break;
          case 'start': stats.warmed = data.programs; stats.startMs = data.ms; stats.state = 'rest'; break;
          case 'done': stats.warmed += data.programs; stats.restMs = data.ms; stop('done'); store(FAILS, null); break;
          case 'lost': lost(); break;
          // With an empty list or without the browser features nothing of this stays active.
          case 'off': case 'unsupported': unhook(data.type); break;
          default: stop('error');
        }
      };
      if (!warm) return;
      mark(!hidden());
      if (hidden()) worker.postMessage({type: 'pause'});
    };
    // The page's first program: should Flutter draw with the other version after all, start again with that list.
    const drawsWith = version => {
      sure = true;
      if (version === webgl) return;
      stats.webgl = webgl = version;
      if (!worker) return;
      worker.onmessage = null;
      worker.terminate();
      known = null;
      begin(allowed);
    };
    try {
      if (allowed) begin(true);
      window.addEventListener('flutter-first-frame', () => {
        firstFrameAt = now();
        // The rest would compete with the first picture for the compiler.
        setTimeout(() => {
          if (!allowed) begin(false);
          else if (worker) worker.postMessage({type: 'rest'});
        }, 1500);
      }, {once: true});
      document.addEventListener('visibilitychange', () => {
        if (timer && hidden()) { clearTimeout(timer); classify(); }
        if (!worker || !allowed) return;
        mark(!hidden());
        worker.postMessage({type: hidden() ? 'pause' : 'resume'});
      });
      // Leaving the page is not a crash.
      window.addEventListener('pagehide', () => mark(false));
    } catch (_) { stop('error'); }
  }

  // Flutter does not recover from a lost WebGL context (docs/shader-warmup.md): the picture stays empty or frozen.
  // Then a notice next to Flutter's own view offers to load the page again. It never does that by itself, there may
  // be something half typed in. A context that comes back, a surface Flutter replaced and a page in the background
  // do not count.
  const GRACE_MS = 3000, interrupted = new Map();
  let newest = null, graceTimer = 0, notice = null;
  const contextHidden = () => document.visibilityState === 'hidden';
  // Only a surface in the page has a place there; of the others Flutter draws with the newest.
  const inUse = canvas => 'isConnected' in canvas ? canvas.isConnected : canvas === newest;
  const showNotice = () => {
    notice = document.createElement('div');
    notice.id = 'theater-interrupted';
    notice.innerHTML = '<div role="alertdialog" aria-modal="true" aria-labelledby="theater-interrupted-text">' +
      '<p id="theater-interrupted-text">Die Anzeige wurde unterbrochen.</p><button type="button">Neu laden</button></div>';
    const button = notice.querySelector('button');
    button.addEventListener('click', () => { button.disabled = true; window.location.reload(); });
    document.body.append(notice);
    button.focus();
  };
  const checkLost = () => {
    graceTimer = 0;
    if (notice || contextHidden()) return;
    for (const [canvas, gl] of interrupted) if (gl.isContextLost() && inUse(canvas)) return showNotice();
    interrupted.clear();
  };
  const awaitContext = () => {
    if (graceTimer) clearTimeout(graceTimer);
    graceTimer = interrupted.size && !notice && !contextHidden() ? setTimeout(checkLost, GRACE_MS) : 0;
  };
  for (const type of [window.HTMLCanvasElement, window.OffscreenCanvas]) {
    const surface = type && type.prototype;
    if (!surface || typeof surface.getContext !== 'function') continue;
    const {getContext} = surface, seen = new WeakSet();
    surface.getContext = function (kind, ...options) {
      const gl = getContext.call(this, kind, ...options);
      if (gl && /^webgl/.test(kind) && !seen.has(this)) {
        seen.add(this);
        if (!('isConnected' in this)) newest = this;
        this.addEventListener('webglcontextlost', () => { interrupted.set(this, gl); awaitContext(); });
        this.addEventListener('webglcontextrestored', () => {
          interrupted.delete(this);
          if (notice && !interrupted.size) { notice.remove(); notice = null; }
        });
      }
      return gl;
    };
  }
  if (typeof document !== 'undefined' && document.addEventListener) document.addEventListener('visibilitychange', awaitContext);

  // Serve the renderer with the app so the offline cache includes it.
  // Cap overlay WebGL surfaces on mobile/WebKit to stay well within Safari's WebGL context limit.
  _flutter.loader.load({
    config: {
      assetBase: './',
      canvasKitBaseUrl: 'canvaskit/',
      canvasKitMaximumSurfaces: mobile ? 2 : 4,
    },
  });
})();

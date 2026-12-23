import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import 'perf_stats.dart';

// Optional browser APIs, read as nullable: Safari and Firefox lack some.
extension type _Navigator(JSObject _) implements JSObject {
  external JSString? get userAgent;
  external JSNumber? get hardwareConcurrency;
  external JSNumber? get deviceMemory;
  external JSNumber? get maxTouchPoints;
  external JSBoolean? get standalone;
  external _Connection? get connection;
  external _ServiceWorkers? get serviceWorker;
}

extension type _ServiceWorkers(JSObject _) implements JSObject {
  external JSObject? get controller;
}

extension type _Connection(JSObject _) implements JSObject {
  external JSString? get effectiveType;
}

extension type _Entry(JSObject _) implements JSObject {
  external JSString? get name;
  external JSString? get type;
  external JSNumber? get transferSize;
  external JSNumber? get decodedBodySize;
  external JSNumber? get startTime;
}

extension type _MemoryBuffer(JSObject _) implements JSObject {
  external JSNumber? get byteLength;
}

extension type _MemoryView(JSObject _) implements JSObject {
  external _MemoryBuffer? get buffer;
}

extension type _CanvasKit(JSObject _) implements JSObject {
  // ignore: non_constant_identifier_names
  external _MemoryView? get HEAPU8;
}

extension type _Skwasm(JSObject _) implements JSObject {
  external _MemoryView? get wasmMemory;
}

extension type _Shaders(JSObject _) implements JSObject {
  external JSAny? operator [](String name);
}

_Navigator get _navigator => _Navigator(web.window.navigator);

/// Milliseconds since the page started loading (`performance.now()`).
double? pageClockMs() => web.window.performance.now();

@JS('window.flutterCanvasKit')
external _CanvasKit? get _canvasKit;

@JS('window._flutter_skwasmInstance')
external _Skwasm? get _skwasm;

/// The size of the renderer's WebAssembly memory in bytes (CanvasKit's heap
/// or Skwasm's), null where it cannot be read. It only ever grows, and in
/// Safari on iOS growing may copy all of it.
int? rendererHeapBytes() {
  try {
    final memory = _canvasKit?.HEAPU8 ?? _skwasm?.wasmMemory;
    return memory?.buffer?.byteLength?.toDartInt;
  } catch (_) {
    return null;
  }
}

@JS('window.theaterShaders')
external _Shaders? get _shaders;

/// The numbers of web/flutter_bootstrap.js on the shader programs of this
/// page; null where it counts none (every browser but Safari).
ShaderStats? shaderStats() {
  try {
    final shaders = _shaders;
    if (shaders == null) return null;
    double number(String name) {
      final value = shaders[name];
      if (value == null || !value.isA<JSNumber>()) return 0;
      final number = (value as JSNumber).toDartDouble;
      return number.isFinite && number > 0 ? number : 0;
    }

    final state = shaders['state'];
    return ShaderStats(
      state: state != null && state.isA<JSString>()
          ? (state as JSString).toDart
          : '',
      programs: number('programs').round(),
      waitMs: number('waitMs'),
      maxWaitMs: number('maxWaitMs'),
      seed: number('seed').round(),
      seedMs: number('seedMs'),
      learned: number('learned').round(),
      learnedMs: number('learnedMs'),
      unknown: number('unknown').round(),
      unknownMs: number('unknownMs'),
      warmed: number('warmed').round(),
      startMs: number('startMs'),
      restMs: number('restMs'),
      contextsLost: number('contextsLost').round(),
    );
  } catch (_) {
    return null;
  }
}

bool _standalone() =>
    web.window.matchMedia('(display-mode: standalone)').matches ||
    _navigator.standalone?.toDart == true;

/// Device facts that do not change while the app runs.
Future<Map<String, Object>> probeDevice() async {
  final nav = _navigator;
  final parsed = parseUserAgent(nav.userAgent?.toDart ?? '');
  var os = parsed.os, mobile = parsed.mobile;
  // iPadOS Safari presents itself as a Mac; only the touch points tell.
  if (os == 'macOS' && (nav.maxTouchPoints?.toDartInt ?? 0) > 1) {
    os = 'iPadOS';
    mobile = true;
  }
  final cores = nav.hardwareConcurrency?.toDartInt;
  final memory = nav.deviceMemory?.toDartDouble;
  return {
    'platform': 'web',
    // Flutter's loader starts the dart2wasm build with skwasm where WasmGC
    // exists (Chromium) and the dart2js build with CanvasKit elsewhere.
    'renderer': kIsWasm ? 'skwasm' : 'canvaskit',
    'compiler': kIsWasm ? 'dart2wasm' : 'dart2js',
    'browser': parsed.browser,
    'os': os,
    'mobile': mobile,
    'pwa': _standalone(),
    'cores': ?cores,
    'mem': ?memory,
  };
}

/// Context that can change while the app runs.
Map<String, Object> currentContext() {
  final net = _navigator.connection?.effectiveType?.toDart;
  return {'pwa': _standalone(), 'net': ?net};
}

final _mainBundlePattern = RegExp(r'/main(\.[a-f0-9]+)?\.dart\.(wasm|js)$');

/// How the page was loaded: the navigation type, whether the page was
/// visible and whether the app code came from a cache (HTTP cache or
/// service worker) instead of the network.
Map<String, Object> startInfo() {
  final out = <String, Object>{};
  try {
    out['vis'] = web.document.visibilityState;
    final performance = web.window.performance;
    final navigation = performance.getEntriesByType('navigation').toDart;
    final type = navigation.isEmpty ? null : _Entry(navigation.first).type;
    if (type != null) out['nav'] = type.toDart;
    for (final entry in performance.getEntriesByType('resource').toDart) {
      final e = _Entry(entry), name = e.name?.toDart ?? '';
      if (!_mainBundlePattern.hasMatch(name)) {
        continue;
      }
      final transferred = e.transferSize?.toDartDouble;
      final size = e.decodedBodySize?.toDartDouble ?? 0;
      // Cross-origin or unsupported entries report 0 for both.
      if (transferred != null && size > 0) {
        out['kind'] = transferred == 0 ? 'cached' : 'network';
      }
      break;
    }
    // Safari reports no sizes; a page under a service worker got the code
    // from its cache (theater-service-worker.js caches the app shell).
    if (!out.containsKey('kind') &&
        _navigator.serviceWorker?.controller != null) {
      out['kind'] = 'sw';
    }
  } catch (_) {
    // Timing APIs are optional; the start is reported without them.
  }
  return out;
}

/// Milliseconds from the navigation to the first contentful paint, once
/// the browser has painted (Safari since 14.1, not Firefox before 84).
double? firstPaintMs() {
  try {
    final paints = web.window.performance
        .getEntriesByName('first-contentful-paint')
        .toDart;
    return paints.isEmpty ? null : _Entry(paints.first).startTime?.toDartDouble;
  } catch (_) {
    return null;
  }
}

/// Calls [hidden] when the page is hidden or closed.
void onPageHidden(void Function() hidden) {
  web.document.addEventListener(
    'visibilitychange',
    ((web.Event _) {
      if (web.document.visibilityState == 'hidden') hidden();
    }).toJS,
  );
  web.window.addEventListener('pagehide', ((web.Event _) => hidden()).toJS);
}

import 'dart:js_interop';

/// What `flutter_bootstrap.js` tells of the worker that translates the app's
/// shader programs ahead in Safari (`web/shader-warmup.js`).
@JS('theaterShaders')
external _Shaders? get _shaders;

extension type _Shaders._(JSObject _) implements JSObject {
  external String? get state;
}

/// Whether the page has the app's shader programs translated: true or false,
/// null as long as it is still at it.
bool? shadersReady() => switch (_shaders?.state) {
  'done' => true,
  'start' || 'rest' => null,
  // No such worker, switched off, failed, or the graphics context was lost.
  _ => false,
};

import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../../../core/app_controller.dart';
import '../../../core/frame_pacing.dart';
import '../../../core/telemetry/perf_telemetry.dart';
import 'stage_runner_art.dart';

/// Width and height of a WebP file ([bytes]) from its header, without
/// decoding it; null for anything else.
(int, int)? webpSize(Uint8List bytes) {
  bool tag(int at, String name) =>
      String.fromCharCodes(bytes, at, at + 4) == name;
  int number(int at, int length) {
    var value = 0;
    for (var i = length - 1; i >= 0; i--) {
      value = value * 256 + bytes[at + i];
    }
    return value;
  }

  // The first chunk's body starts at 20; all three kinds have the size
  // within its first ten bytes.
  if (bytes.length < 30 || !tag(0, 'RIFF') || !tag(8, 'WEBP')) return null;
  if (tag(12, 'VP8 ')) {
    // Lossy: a frame tag of 3 bytes, the start code, 14 bits for each side.
    if (number(23, 3) != 0x2a019d) return null;
    return (number(26, 2) & 0x3fff, number(28, 2) & 0x3fff);
  }
  if (tag(12, 'VP8L')) {
    // Lossless: a signature byte, then 14 bits for each side minus one.
    if (bytes[20] != 0x2f) return null;
    final sides = number(21, 4);
    return (sides % 0x4000 + 1, (sides ~/ 0x4000) % 0x4000 + 1);
  }
  if (tag(12, 'VP8X')) {
    // Extended: flags, three reserved bytes, 24 bits for each side minus one.
    return (number(24, 3) + 1, number(27, 3) + 1);
  }
  return null;
}

/// A picture waiting for its turn, see [WardrobePictures.load].
class _Turn {
  _Turn(this.shown);
  final bool Function()? shown;
  final done = Completer<void>();
}

/// The next of [waiting]: the first one still on screen, else the first.
_Turn? _nextTurn(List<_Turn> waiting) {
  if (waiting.isEmpty) return null;
  final i = waiting.indexWhere((turn) => turn.shown?.call() ?? true);
  return waiting.removeAt(max(i, 0));
}

/// Pictures of the wardrobe from the server, decoded once and kept while
/// they fit into [maxBytes]. Only what is worn or shown gets loaded; a
/// failure (offline) is tried again next time.
///
/// The cache only decides what stays without a holder: whoever shows a
/// picture keeps the image it got (the dressed [RunnerArt], a card's state,
/// the crate's reel), so a picture dropped from here never vanishes from the
/// screen; it is fetched again when it is needed anew.
///
/// Below the decoded pictures it keeps the files as they came from the
/// server ([maxFileBytes]): a portrait file is a few dozen KB, a decoded one
/// 1 MB, so a picture dropped from the decoded ones (scrolled away in a long
/// wardrobe) is decoded again without asking the server. The links carry the
/// file's hash (`?v=`), so a kept file never goes stale. A picture that
/// failed is not asked for again before [failurePause] has passed: cards
/// rebuild often, and each rebuild of one without its picture asked anew.
///
/// In the browser the pictures come one by one ([paced]): [maxDecoding]
/// decode at the same time and one reaches the screen per frame, only after
/// a frame that was on time ([frameBudgetMs]). Scrolling through a wardrobe
/// with an empty cache would otherwise decode and upload dozens in a frame.
/// Android is left alone: it decodes on its own threads.
abstract final class WardrobePictures {
  // In the order of last use: the first one is dropped first.
  static final _images = <String, ui.Image>{};
  static final _loading = <String, Future<ui.Image?>>{};
  static int _bytes = 0;
  static final _files = <String, Uint8List>{};
  static int _fileBytes = 0;
  static final _failedAt = <String, DateTime>{};

  /// File bytes kept at most (see above).
  @visibleForTesting
  static int maxFileBytes = (kIsWeb ? 12 : 24) << 20;

  /// How long a failed picture is not asked for again (except by the second
  /// try of [loadOrRetry]).
  @visibleForTesting
  static Duration failurePause = const Duration(seconds: 30);

  /// The kept file bytes, for tests.
  @visibleForTesting
  static int get fileBytes => _fileBytes;

  /// Decoded bytes kept at most. A portrait takes 1 MB (512²), a thumbnail
  /// 0.6 MB (384²), an atlas or backdrop about 2.5 MB: more than a screen of
  /// cards with the worn costume and the reel of a crate. Less in the browser
  /// (the PWA), whose memory a tab shares with everything else.
  @visibleForTesting
  static int maxBytes = (kIsWeb ? 32 : 48) << 20;

  /// The decoded size of the kept pictures, for tests.
  @visibleForTesting
  static int get bytes => _bytes;

  /// Already decoded, without waiting; null if never loaded or dropped.
  static ui.Image? cached(String? path) {
    if (path == null) return null;
    final image = _images.remove(path);
    if (image != null) _images[path] = image;
    return image;
  }

  static int _sizeOf(ui.Image image) => image.width * image.height * 4;

  static void _keep(String path, ui.Image image) {
    final old = _images.remove(path);
    if (old != null) _bytes -= _sizeOf(old);
    _images[path] = image;
    _bytes += _sizeOf(image);
    // Not disposed: a holder may still draw it; it goes with its last one.
    while (_bytes > maxBytes) {
      final drop = _images.keys
          .where((key) => key != path && !_worn.contains(key))
          .firstOrNull;
      if (drop == null) break;
      _bytes -= _sizeOf(_images.remove(drop)!);
    }
  }

  /// The pictures of the worn costume: they stay when the wardrobe's cards
  /// push others out, as the game needs them again for the next dressing.
  static Set<String> _worn = const {};

  /// Makes [paths] the worn pictures, instead of those before.
  static void wear(Iterable<String> paths) => _worn = paths.toSet();

  /// Whether the picture at [path] stays (see [wear]), for tests.
  @visibleForTesting
  static bool isWorn(String path) => _worn.contains(path);

  /// The longest side, in device pixels, a portrait is decoded with on a
  /// screen of [devicePixelRatio]: enough for the largest card showing one
  /// (the crate's won card, 200 wide). Portraits are 512² on the server, so
  /// only screens below a ratio of 2.56 save (the PWA on a desktop most).
  static int portraitPixels(double devicePixelRatio) =>
      (200 * devicePixelRatio).ceil();

  /// [load] for a portrait, decoded only as large as [portraitPixels] on
  /// this screen (without a view: as for a ratio of 3, i.e. full size).
  static Future<ui.Image?> loadPortrait(
    AppController controller,
    String? path, {
    bool Function()? shown,
  }) => load(
    controller,
    path,
    maxPixels: portraitPixels(
      ui.PlatformDispatcher.instance.implicitView?.devicePixelRatio ?? 3,
    ),
    shown: shown,
  );

  /// The picture at [path]; [maxPixels] decodes it smaller if its longer
  /// side exceeds that (never larger). The first load of a path decides its
  /// size, so a path is always loaded with the same [maxPixels]. Where
  /// pictures wait for their turn ([paced]), those [shown] says are still on
  /// screen go first, and without it a picture counts as shown.
  static Future<ui.Image?> load(
    AppController controller,
    String? path, {
    int? maxPixels,
    bool Function()? shown,
  }) => _load(controller, path, maxPixels: maxPixels, shown: shown);

  static Future<ui.Image?> _load(
    AppController controller,
    String? path, {
    int? maxPixels,
    bool Function()? shown,
    bool again = false,
  }) {
    if (path == null) return Future.value();
    final done = cached(path);
    if (done != null) return Future.value(done);
    final failed = _failedAt[path];
    if (!again &&
        failed != null &&
        DateTime.now().difference(failed) < failurePause &&
        !_loading.containsKey(path)) {
      return Future.value();
    }
    // A block body: an arrow would hand whenComplete the removed future,
    // which is this very one, and it would wait for itself.
    return _loading[path] ??= _fetch(controller, path, maxPixels, shown)
        .whenComplete(() {
          _loading.remove(path);
        });
  }

  /// [path] as if its file had been fetched before.
  @visibleForTesting
  static void keepFileForTest(String path, Uint8List bytes) {
    _files[path] = bytes;
    _fileBytes += bytes.length;
  }

  /// The file of [path]: kept from before, else from the server.
  static Future<Uint8List> _file(AppController controller, String path) async {
    final kept = _files.remove(path);
    if (kept != null) {
      _files[path] = kept;
      return kept;
    }
    final bytes = (await controller.mediaBytes(path, cache: false)).bytes;
    _files[path] = bytes;
    _fileBytes += bytes.length;
    while (_fileBytes > maxFileBytes && _files.length > 1) {
      _fileBytes -= _files.remove(_files.keys.first)!.length;
    }
    return bytes;
  }

  static Future<ui.Image?> _fetch(
    AppController controller,
    String path,
    int? maxPixels,
    bool Function()? shown,
  ) async {
    try {
      final bytes = await _file(controller, path);
      final image = paced
          ? await _decodeInTurn(bytes, maxPixels, shown)
          : await _decode(bytes, maxPixels);
      _failedAt.remove(path);
      _keep(path, image);
      return image;
    } catch (e) {
      if (kDebugMode) debugPrint('Bühnenlauf: Bild $path fehlt: $e');
      _failedAt[path] = DateTime.now();
      // A file that does not decode is not kept either.
      final file = _files.remove(path);
      if (file != null) _fileBytes -= file.length;
      return null;
    }
  }

  /// Asks for the size first, which the engine answers from the file's
  /// header on Android, but in the browser only by decoding it a first time.
  static Future<ui.Image> _decode(Uint8List bytes, int? maxPixels) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (w, h) {
        final scale = maxPixels == null ? 1.0 : maxPixels / max(w, h);
        return scale >= 1
            ? const ui.TargetImageSize()
            : ui.TargetImageSize(
                width: max(1, (w * scale).round()),
                height: max(1, (h * scale).round()),
              );
      },
    );
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  }

  /// Whether pictures take turns (see the class).
  @visibleForTesting
  static bool paced = kIsWeb;

  /// Pictures decoding at the same time, in the browser.
  static const maxDecoding = 2;

  /// A frame longer than this (ms) after the one before makes the next
  /// picture wait a frame.
  static const frameBudgetMs = 20.0;

  /// Frames a picture gives way at most: the pictures come even while every
  /// frame is slow.
  static const maxHeldFrames = 3;

  /// Below this share of the file's size a picture is decoded smaller. Just
  /// below full size scaling saves little memory, but in the browser it costs
  /// a draw on a canvas on the main thread.
  static const minScale = .75;

  /// Opens a codec for [bytes], in the browser; replaced in tests.
  @visibleForTesting
  static Future<ui.Codec> Function(Uint8List, {int? width, int? height})
  openCodec = (bytes, {width, height}) => ui.instantiateImageCodec(
    bytes,
    targetWidth: width,
    targetHeight: height,
    allowUpscaling: false,
  );

  /// The size to decode a [width] by [height] picture with for [maxPixels],
  /// null for the size of the file.
  @visibleForTesting
  static (int, int)? decodeSize(int width, int height, int? maxPixels) {
    if (maxPixels == null) return null;
    final scale = maxPixels / max(width, height);
    if (scale >= minScale) return null;
    return (max(1, (width * scale).round()), max(1, (height * scale).round()));
  }

  /// One decode in the browser. The size comes from the file's header: the
  /// engine would decode the whole picture for it and then once more.
  static Future<ui.Image> _decodeOnce(Uint8List bytes, int? maxPixels) async {
    final size = webpSize(bytes);
    if (size == null) return _decode(bytes, maxPixels);
    final target = decodeSize(size.$1, size.$2, maxPixels);
    final codec = await openCodec(bytes, width: target?.$1, height: target?.$2);
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  }

  static int _decoding = 0;
  static final _decodeTurns = <_Turn>[];
  static final _showTurns = <_Turn>[];
  static bool _frameAsked = false;
  static Duration? _lastFrame;
  static double _lastFrameMs = 0;
  static int _heldFrames = 0;

  static Future<ui.Image> _decodeInTurn(
    Uint8List bytes,
    int? maxPixels,
    bool Function()? shown,
  ) async {
    if (_decoding < maxDecoding) {
      _decoding++;
    } else {
      // The one finishing hands its place on.
      final turn = _Turn(shown);
      _decodeTurns.add(turn);
      await turn.done.future;
    }
    final ui.Image image;
    try {
      image = await _decodeOnce(bytes, maxPixels);
    } finally {
      final next = _nextTurn(_decodeTurns);
      if (next == null) {
        _decoding--;
      } else {
        next.done.complete();
      }
    }
    final turn = _Turn(shown);
    _showTurns.add(turn);
    _askFrame();
    await turn.done.future;
    return image;
  }

  /// Hands out the next picture in a frame of its own. Asks for that frame
  /// itself, as nothing may be going on on screen.
  static void _askFrame() {
    if (_frameAsked || _showTurns.isEmpty) return;
    _frameAsked = true;
    SchedulerBinding.instance
      ..scheduleFrameCallback(_frame)
      ..ensureVisualUpdate();
  }

  /// How long a frame took is its distance to the one before: known at once,
  /// unlike the engine's FrameTimings, which come in batches of 100 ms on the
  /// web, and the whole of it. The first frame of a burst has none (nothing
  /// may have been going on), the following ones were asked for right here.
  static void _frame(Duration now) {
    _frameAsked = false;
    final last = _lastFrame;
    // Where the frames begin with paced stamps (Safari), the distance of
    // the engine's own ones: a frame the main thread was late for counts.
    final ms = last == null
        ? 0.0
        : (FramePacing.rawInterval ?? now - last).inMicroseconds / 1000;
    // Held back and hardly quicker: the pictures are not why. A display at
    // 30 Hz (a phone saving power) has every frame above the budget.
    final slow =
        ms > frameBudgetMs && (_heldFrames == 0 || ms < _lastFrameMs * .75);
    _lastFrameMs = ms;
    if (slow && _heldFrames < maxHeldFrames) {
      _heldFrames++;
    } else {
      _heldFrames = 0;
      final turn = _nextTurn(_showTurns);
      if (turn != null) {
        PerfTelemetry.markImage(1);
        turn.done.complete();
      }
    }
    _lastFrame = _showTurns.isEmpty ? null : now;
    _askFrame();
  }

  /// Like [load], but a picture that fails (a dropped connection, a server
  /// just restarting) is asked for once more after [retryDelay]; only then
  /// does the caller fall back to the default art.
  static Future<ui.Image?> loadOrRetry(
    AppController controller,
    String? path,
  ) async {
    final image = await load(controller, path);
    if (image != null || path == null) return image;
    await Future<void>.delayed(retryDelay);
    final again = await _load(controller, path, again: true);
    if (kDebugMode && again == null) {
      debugPrint('Bühnenlauf: Bild $path fehlt auch beim zweiten Versuch');
    }
    return again;
  }

  /// The pause before the second try of [loadOrRetry].
  @visibleForTesting
  static Duration retryDelay = const Duration(seconds: 1);

  @visibleForTesting
  static void clear() {
    _images.clear();
    _loading.clear();
    _bytes = 0;
    _files.clear();
    _fileBytes = 0;
    _failedAt.clear();
    _worn = const {};
    _decoding = 0;
    _decodeTurns.clear();
    _showTurns.clear();
    _frameAsked = false;
    _lastFrame = null;
    _lastFrameMs = 0;
    _heldFrames = 0;
    RunnerArt.forgetCells();
  }
}

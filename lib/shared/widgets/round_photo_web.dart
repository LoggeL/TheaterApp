import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math';
import 'dart:ui_web' as ui_web;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:web/web.dart' as web;

/// Only for CanvasKit, the renderer of every iPhone. Safari has
/// OffscreenCanvas from 16.4 on.
final bool _supported = !kIsWasm && globalContext.has('OffscreenCanvas');

/// The photo [bytes] as a circle of [size] pixels that fills a square image,
/// or null where the caller has to clip it itself.
///
/// Clipping a picture to a circle needs a shader program of its own, which
/// iPhones compile on the main thread the first time one appears. A picture
/// that is round already is drawn like any other.
ImageProvider? roundPhoto(
  Uint8List bytes, {
  required int size,
  Alignment alignment = Alignment.center,
}) => _supported ? _RoundPhoto(bytes, size, alignment) : null;

@immutable
class _RoundPhoto extends ImageProvider<_RoundPhoto> {
  const _RoundPhoto(this.bytes, this.size, this.alignment);
  final Uint8List bytes;
  final int size;
  final Alignment alignment;

  @override
  Future<_RoundPhoto> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _RoundPhoto key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(_load());

  Future<ImageInfo> _load() async {
    final photo = web.HTMLImageElement();
    final url = web.URL.createObjectURL(web.Blob([bytes.toJS].toJS));
    try {
      photo.src = url;
      await photo.decode().toDart;
      final canvas = web.OffscreenCanvas(size, size);
      // In main memory, so that nothing has to be read back from the GPU.
      final context =
          canvas.getContext('2d', {'willReadFrequently': true}.jsify())!
              as web.OffscreenCanvasRenderingContext2D;
      final width = photo.naturalWidth, height = photo.naturalHeight;
      final side = min(width, height);
      final middle = size / 2;
      context
        ..imageSmoothingQuality = 'high'
        ..beginPath()
        ..arc(middle, middle, middle, 0, 2 * pi)
        ..clip()
        ..drawImage(
          photo,
          (width - side) * (alignment.x + 1) / 2,
          (height - side) * (alignment.y + 1) / 2,
          side,
          side,
          0,
          0,
          size,
          size,
        );
      // Not transferToImageBitmap: WebKit uploads its half-covered pixels
      // unmultiplied, which leaves a bright rim around the circle.
      final bitmap = await web.window
          .createImageBitmap(
            canvas,
            web.ImageBitmapOptions(premultiplyAlpha: 'premultiply'),
          )
          .toDart;
      return ImageInfo(
        image: await ui_web.createImageFromImageBitmap(bitmap),
        debugLabel: 'roundPhoto',
      );
    } finally {
      web.URL.revokeObjectURL(url);
    }
  }

  // Like MemoryImage: the same bytes object is the same picture.
  @override
  bool operator ==(Object other) =>
      other is _RoundPhoto &&
      other.bytes == bytes &&
      other.size == size &&
      other.alignment == alignment;

  @override
  int get hashCode => Object.hash(bytes.hashCode, size, alignment);
}

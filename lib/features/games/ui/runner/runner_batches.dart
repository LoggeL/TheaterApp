import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Views of the first values of [buffer]: one for each length asked for, not
/// one per frame.
class RunnerFloatViews {
  RunnerFloatViews(this.buffer);
  final Float32List buffer;
  final _views = <int, Float32List>{};
  Float32List first(int length) =>
      _views[length] ??= Float32List.sublistView(buffer, 0, length);
}

/// Zero-allocation batcher that collapses same-atlas uniform-scale sprites
/// (obstacles, pickups, rotated drums, runner poses) into a single
/// `Canvas.drawRawAtlas` call on Web/CanvasKit, eliminating per-sprite
/// `CkCanvas.drawImageRect` embind + `CkPaint.toSkPaint()` overhead.
class RunnerSpriteBatch {
  static const _capacity = 64;

  final _transforms = Float32List(_capacity * 4);
  final _rects = Float32List(_capacity * 4);
  late final _transformViews = RunnerFloatViews(_transforms);
  late final _rectViews = RunnerFloatViews(_rects);
  ui.Image? _image;
  Paint? _paint;
  int _count = 0;

  static bool _samePaint(Paint a, Paint b) =>
      identical(a, b) ||
      (a.colorFilter == b.colorFilter &&
          a.color == b.color &&
          a.filterQuality == b.filterQuality &&
          a.blendMode == b.blendMode);

  void addRect(Canvas canvas, ui.Image image, Rect src, Rect dst, Paint paint) {
    final sw = src.width, sh = src.height, dw = dst.width, dh = dst.height;
    if (sw <= 0 || sh <= 0 || dw <= 0 || dh <= 0) return;
    final sx = dw / sw, sy = dh / sh;
    // RSTransform encodes uniform scale + rotation; stretched slices fall back
    // to drawImageRect (which shares Skia's GrTextureOp GL shader).
    if ((sx - sy).abs() > 1e-3 * max(sx, sy)) {
      flush(canvas);
      canvas.drawImageRect(image, src, dst, paint);
      return;
    }
    if (_count > 0 &&
        (!identical(_image, image) ||
            !_samePaint(_paint!, paint) ||
            _count == _capacity)) {
      flush(canvas);
    }
    _image = image;
    _paint = paint;
    final o = _count * 4;
    _transforms[o] = (sx + sy) * .5;
    _transforms[o + 1] = 0;
    _transforms[o + 2] = dst.left;
    _transforms[o + 3] = dst.top;
    _rects[o] = src.left;
    _rects[o + 1] = src.top;
    _rects[o + 2] = src.right;
    _rects[o + 3] = src.bottom;
    _count++;
  }

  void addRotated(
    Canvas canvas,
    ui.Image image,
    Rect src,
    Offset center,
    double scale,
    double radians,
    Paint paint,
  ) {
    if (src.width <= 0 || src.height <= 0 || scale <= 0) return;
    if (_count > 0 &&
        (!identical(_image, image) ||
            !_samePaint(_paint!, paint) ||
            _count == _capacity)) {
      flush(canvas);
    }
    _image = image;
    _paint = paint;
    final scos = cos(radians) * scale;
    final ssin = sin(radians) * scale;
    final ax = src.width * .5;
    final ay = src.height * .5;
    final o = _count * 4;
    _transforms[o] = scos;
    _transforms[o + 1] = ssin;
    _transforms[o + 2] = center.dx - scos * ax + ssin * ay;
    _transforms[o + 3] = center.dy - ssin * ax - scos * ay;
    _rects[o] = src.left;
    _rects[o + 1] = src.top;
    _rects[o + 2] = src.right;
    _rects[o + 3] = src.bottom;
    _count++;
  }

  void flush(Canvas canvas) {
    final count = _count;
    if (count == 0) return;
    final n = count * 4;
    canvas.drawRawAtlas(
      _image!,
      _transformViews.first(n),
      _rectViews.first(n),
      null,
      null,
      null,
      _paint!,
    );
    _count = 0;
    _image = null;
    _paint = null;
  }
}

/// Zero-allocation vertex batcher for circles, ovals, quads, rects and
/// triangles on Web/CanvasKit. Collapses pickup/crash particles, lamp beams,
/// sandbag shadows, warning markers, drum dust, ropes and velvet borders into
/// `Canvas.drawVertices` so mid-run bursts compile zero Circle/Oval shaders.
class RunnerDiscBatch {
  static const _sides = 12;
  static const _maxVerts = 1024;
  static const _maxIndices = 3072;
  static final _unitX = Float32List.fromList([
    for (var i = 0; i < _sides; i++) cos(i * 2 * pi / _sides),
  ]);
  static final _unitY = Float32List.fromList([
    for (var i = 0; i < _sides; i++) sin(i * 2 * pi / _sides),
  ]);
  static final _paint = Paint();

  final _positions = Float32List(_maxVerts * 2);
  final _colors = Int32List(_maxVerts);
  final _indices = Uint16List(_maxIndices);
  int _vertCount = 0;
  int _indexCount = 0;

  void _ensure(Canvas canvas, int verts, int indices) {
    if (_vertCount + verts > _maxVerts || _indexCount + indices > _maxIndices) {
      flush(canvas);
    }
  }

  void addTriangle(
    Canvas canvas,
    double x0,
    double y0,
    double x1,
    double y1,
    double x2,
    double y2,
    int argb,
  ) {
    _ensure(canvas, 3, 3);
    final v = _vertCount, p = v * 2, o = _indexCount;
    _positions[p] = x0;
    _positions[p + 1] = y0;
    _positions[p + 2] = x1;
    _positions[p + 3] = y1;
    _positions[p + 4] = x2;
    _positions[p + 5] = y2;
    _colors[v] = argb;
    _colors[v + 1] = argb;
    _colors[v + 2] = argb;
    _indices[o] = v;
    _indices[o + 1] = v + 1;
    _indices[o + 2] = v + 2;
    _vertCount = v + 3;
    _indexCount = o + 3;
  }

  void addQuad(
    Canvas canvas,
    double x0,
    double y0,
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
    int argb,
  ) {
    _ensure(canvas, 4, 6);
    final v = _vertCount, p = v * 2, o = _indexCount;
    _positions[p] = x0;
    _positions[p + 1] = y0;
    _positions[p + 2] = x1;
    _positions[p + 3] = y1;
    _positions[p + 4] = x2;
    _positions[p + 5] = y2;
    _positions[p + 6] = x3;
    _positions[p + 7] = y3;
    _colors[v] = argb;
    _colors[v + 1] = argb;
    _colors[v + 2] = argb;
    _colors[v + 3] = argb;
    _indices[o] = v;
    _indices[o + 1] = v + 1;
    _indices[o + 2] = v + 2;
    _indices[o + 3] = v;
    _indices[o + 4] = v + 2;
    _indices[o + 5] = v + 3;
    _vertCount = v + 4;
    _indexCount = o + 6;
  }

  void addRect(
    Canvas canvas,
    double left,
    double top,
    double right,
    double bottom,
    int argb,
  ) {
    if (right <= left || bottom <= top) return;
    addQuad(canvas, left, top, right, top, right, bottom, left, bottom, argb);
  }

  void addOval(
    Canvas canvas,
    double cx,
    double cy,
    double rx,
    double ry,
    int argb,
  ) {
    if (rx <= 0 || ry <= 0) return;
    _ensure(canvas, _sides + 1, _sides * 3);
    final base = _vertCount;
    var p = base * 2;
    _positions[p++] = cx;
    _positions[p++] = cy;
    _colors[base] = argb;
    for (var i = 0; i < _sides; i++) {
      _positions[p++] = cx + _unitX[i] * rx;
      _positions[p++] = cy + _unitY[i] * ry;
      _colors[base + 1 + i] = argb;
    }
    var o = _indexCount;
    for (var i = 0; i < _sides; i++) {
      _indices[o++] = base;
      _indices[o++] = base + 1 + i;
      _indices[o++] = base + 1 + (i + 1 == _sides ? 0 : i + 1);
    }
    _vertCount = base + _sides + 1;
    _indexCount = o;
  }

  void addCircle(Canvas canvas, double cx, double cy, double r, int argb) =>
      addOval(canvas, cx, cy, r, r, argb);

  void flush(Canvas canvas) {
    if (_indexCount == 0) return;
    final verts = ui.Vertices.raw(
      ui.VertexMode.triangles,
      Float32List.sublistView(_positions, 0, _vertCount * 2),
      colors: Int32List.sublistView(_colors, 0, _vertCount),
      indices: Uint16List.sublistView(_indices, 0, _indexCount),
    );
    canvas.drawVertices(verts, BlendMode.dst, _paint);
    verts.dispose();
    _vertCount = 0;
    _indexCount = 0;
  }
}

import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../domain/stage_runner.dart';
import 'runner_batches.dart';
import 'runner_paints.dart';

/// Flutter's CanvasKit [ui.ImageShader] keeps the passed [ui.Image] handle
/// without cloning it and disposes that handle in [ui.ImageShader.dispose]
/// (`CkImageShader.dispose`), unlike Skwasm and native engines. Passing a
/// cloned handle on CanvasKit keeps ownership uniform across all backends:
/// callers always retain their own [ui.Image] (e.g. a shared backdrop in
/// [RunnerArt] or [WardrobePictures]) and still dispose images they own (e.g.
/// [_BakedStrip]) without double-disposing.
const _imageShaderDisposesInput = kIsWeb && !kIsWasm;

ui.ImageShader runnerImageShader(
  ui.Image image,
  TileMode tmx,
  TileMode tmy,
  Float64List matrix4, {
  FilterQuality? filterQuality,
}) => ui.ImageShader(
  _imageShaderDisposesInput ? image.clone() : image,
  tmx,
  tmy,
  matrix4,
  filterQuality: filterQuality,
);

final _plankPaint = strokePaint(RunnerColors.plank, 2);
final _conePaint = fillPaint(RunnerColors.beam.withValues(alpha: .045));
final _poolPaint = fillPaint(RunnerColors.beam.withValues(alpha: .07));
final _crowdPaint = fillPaint(RunnerColors.crowd);
final _housePaint = fillPaint(RunnerColors.house),
    _seatPaint = fillPaint(RunnerColors.velvetDark);
final _seatEdgePaint = fillPaint(RunnerColors.velvet);
final _sheenPaint = fillPaint(const Color(0x1FFFFFFF));

/// Pre-baked repeating texture entry for a single periodic decoration strip.
class _BakedStrip {
  _BakedStrip(this.image, this.shader, this.paint, this.stripTop, this.stripH);
  final ui.Image image;
  final ui.ImageShader shader;
  final Paint paint;
  final double stripTop, stripH;

  void dispose() {
    paint.shader = null;
    shader.dispose();
    image.dispose();
  }
}

/// Layout metadata for one stall row packed inside [RunnerDecorationCache._stallsAtlas].
class _StallRowInfo {
  const _StallRowInfo({
    required this.spacing,
    required this.period,
    required this.rowOffset,
    required this.stripTop,
    required this.srcLeft,
    required this.srcTop,
    required this.srcRight,
    required this.srcBottom,
  });
  final double spacing, period, rowOffset, stripTop;
  final double srcLeft, srcTop, srcRight, srcBottom;
}

/// Caches repeating decorative layers with zero per-frame allocations.
///
/// On native/VM (`rasterize == false`), small recorded vector [ui.Picture]
/// strips preserve exact vector edges at every pixel ratio without hash-map
/// churn or record allocations.
///
/// On the web (`rasterize == true`), curve-heavy periodic strips (stalls with
/// baked house bg/seat backs, front-row audience, valance scallops, drape folds
/// with baked fly-loft shade & gold trim, and floor planks) are pre-rasterized
/// once per viewport size into opaque GPU textures, while spotlight cones+pools
/// and wings are packed into static [ui.Vertices] meshes so WebGL/CanvasKit
/// renders the whole surround with zero overdraw and minimal GL program switches.
class RunnerDecorationCache {
  RunnerDecorationCache({required this.rasterize});
  final bool rasterize;

  static const _maxTexWidth = 2048;
  static const _spotOvalSides = 24;
  static final _spotCos = Float32List.fromList([
    for (var i = 0; i < _spotOvalSides; i++) cos(i * 2 * pi / _spotOvalSides),
  ]);
  static final _spotSin = Float32List.fromList([
    for (var i = 0; i < _spotOvalSides; i++) sin(i * 2 * pi / _spotOvalSides),
  ]);
  static final _tilePaint = Paint()..filterQuality = FilterQuality.low;
  static final _vertexPaint = Paint();
  static final _coneArgb = RunnerColors.beam.withValues(alpha: .045).toARGB32();
  static final _poolArgb = RunnerColors.beam.withValues(alpha: .07).toARGB32();

  Size? _size;
  double _pixelRatio = 1;
  double get _bakeScale => max(1.0, min(_pixelRatio, 2.0));

  // Vector strip caches (zero-allocation fixed slots).
  ui.Picture? _drapesPic;
  ui.Picture? _valancePic;
  ui.Picture? _spotlightsPic;
  ui.Picture? _wingsPic;
  ui.Picture? _floorPlanksPic;
  final _audiencePics = List<ui.Picture?>.filled(13, null);
  final _stallsPics = <List<ui.Picture?>>[];

  // Rasterized texture and vertex caches (used when [rasterize] is true).
  _BakedStrip? _drapesStrip;
  _BakedStrip? _valanceStrip;
  _BakedStrip? _audienceStrip;
  _BakedStrip? _floorStrip;
  ui.Image? _stallsAtlas;
  double _stallsAtlasInvScale = 1;
  List<_StallRowInfo> _stallRows = const [];
  RunnerFloatViews? _stallsTransforms;
  RunnerFloatViews? _stallsRects;
  ui.Vertices? _spotConesVertices;
  ui.Vertices? _wingsVertices;

  static Float64List scaleMatrix(double sx, double sy) {
    final m = Float64List(16);
    m[0] = sx;
    m[5] = sy;
    m[10] = 1;
    m[15] = 1;
    return m;
  }

  /// Rasterizes [pic] into a GPU texture and always disposes [pic]. Returns
  /// null (falling back to the vector strip path) if WebGL readback fails
  /// transiently (e.g. Safari context loss).
  static ui.Image? _tryToImageSync(ui.Picture pic, int width, int height) {
    try {
      return pic.toImageSync(width, height);
    } catch (_) {
      return null;
    } finally {
      pic.dispose();
    }
  }

  bool _rasterFailed = false;
  bool get _useRaster => rasterize && !_rasterFailed;

  void resize(Size size, double pixelRatio) {
    if (_size == size && _pixelRatio == pixelRatio) return;
    dispose();
    _size = size;
    _pixelRatio = pixelRatio;
  }

  /// Pre-bakes one slice of GPU textures / static vertex meshes for the active
  /// viewport size while the intro menu is idle.
  void prewarmStep(
    double s,
    double w,
    double top,
    double below,
    double floorY,
    int step,
  ) {
    if (!_useRaster) return;
    switch (step) {
      case 0:
        if (top > 0) _ensureDrapesStrip(s, top, -top - s * .05);
        _ensureValanceStrip(s);
      case 1:
        _ensureFloorStrip(s, floorY);
        _ensureWingsPic(s, w);
        _ensureSpotlightsPic(s, w, floorY);
      case 2:
        _ensureAudienceStrip(s);
      case 3:
        if (below > 0 && _stallsAtlas == null) {
          _bakeStallsAtlas(s, w, s + below + s * .05, s * .24);
        }
    }
  }

  _BakedStrip? _ensureDrapesStrip(double s, double top, double from) {
    final existing = _drapesStrip;
    if (existing != null) return existing;
    final period = s * .09;
    final drapeH = -from;
    if (period <= 0 || drapeH <= 0) return null;
    final scale = _bakeScale;
    final pw = max(1, (period * scale).round());
    final ph = min(_maxTexWidth, max(1, (drapeH * scale).ceil()));
    final recorder = ui.PictureRecorder();
    final c = Canvas(recorder)..scale(pw / period, ph / drapeH);
    c
      ..drawRect(Rect.fromLTRB(0, 0, period, drapeH), RunnerPaints.velvet)
      ..drawRect(
        Rect.fromLTRB(period * .12, 0, period * .3, drapeH),
        _sheenPaint,
      )
      ..drawRect(
        Rect.fromLTRB(period * .55, 0, period * .85, drapeH),
        RunnerPaints.velvetFold,
      );
    if (top > s * .2) {
      // Matches original shade gradient from y = -top to y = -top * .4 in
      // strip-local coordinates (localY = y - from = y + top + s * .05).
      final shadeTop = s * .05;
      final shadeBottom = shadeTop + top * .6;
      final shade = Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xCC000000), Color(0x00000000)],
        ).createShader(Rect.fromLTRB(0, shadeTop, 1, shadeBottom));
      c.drawRect(Rect.fromLTRB(0, 0, period, shadeBottom), shade);
    }
    c.drawRect(
      Rect.fromLTRB(0, drapeH - s * .012, period, drapeH - s * .004),
      RunnerPaints.gold,
    );
    final img = _tryToImageSync(recorder.endRecording(), pw, ph);
    if (img == null) {
      _rasterFailed = true;
      return null;
    }
    final shader = runnerImageShader(
      img,
      TileMode.repeated,
      TileMode.clamp,
      scaleMatrix(period / pw, drapeH / ph),
      filterQuality: FilterQuality.low,
    );
    return _drapesStrip = _BakedStrip(
      img,
      shader,
      Paint()..shader = shader,
      from,
      drapeH,
    );
  }

  /// Paints the upper house drapes; returns true when the rasterized strip
  /// already includes the fly-loft shade gradient and gold hem trim.
  bool paintDrapes(
    Canvas canvas,
    double s,
    double w,
    double top,
    double from,
    double scroll,
    bool shaking,
  ) {
    final period = s * .09;
    final shift = -(scroll % period);
    if (_useRaster) {
      final strip = _ensureDrapesStrip(s, top, from);
      if (strip != null) {
        final pad = shaking ? s * .02 : 0.0;
        canvas
          ..save()
          ..translate(shift, strip.stripTop)
          ..drawRect(
            Rect.fromLTRB(-shift - pad, 0, w - shift + pad, strip.stripH),
            strip.paint,
          )
          ..restore();
        return true;
      }
    }
    canvas.drawRect(Rect.fromLTRB(0, from, w, 0), RunnerPaints.velvet);
    var pic = _drapesPic;
    if (pic == null) {
      final count = (w / period).ceil() + 1;
      final recorder = ui.PictureRecorder();
      final c = Canvas(recorder);
      for (var i = 0; i < count; i++) {
        final x = i * period;
        c
          ..drawRect(
            Rect.fromLTRB(x + period * .12, from, x + period * .3, 0),
            _sheenPaint,
          )
          ..drawRect(
            Rect.fromLTRB(x + period * .55, from, x + period * .85, 0),
            RunnerPaints.velvetFold,
          );
      }
      pic = _drapesPic = recorder.endRecording();
    }
    canvas
      ..save()
      ..translate(shift, 0)
      ..drawPicture(pic)
      ..restore();
    return false;
  }

  _BakedStrip? _ensureValanceStrip(double s) {
    final existing = _valanceStrip;
    if (existing != null) return existing;
    final bottom = s * StageRunner.ceiling * .7, r = s * .03;
    final period = r * 2;
    final scale = _bakeScale;
    final pw = max(1, (period * scale).round());
    final ph = max(1, ((bottom + r) * scale).ceil() + 1);
    final actualH = ph / scale;
    final recorder = ui.PictureRecorder();
    final c = Canvas(recorder)..scale(pw / period, scale);
    c
      ..drawRect(Rect.fromLTRB(0, 0, period, bottom), RunnerPaints.velvet)
      ..drawCircle(Offset(0, bottom), r, RunnerPaints.velvet)
      ..drawCircle(Offset(period, bottom), r, RunnerPaints.velvet)
      ..drawRect(
        Rect.fromLTRB(0, bottom - s * .01, period, bottom - s * .004),
        RunnerPaints.gold,
      );
    final img = _tryToImageSync(recorder.endRecording(), pw, ph);
    if (img == null) {
      _rasterFailed = true;
      return null;
    }
    final shader = runnerImageShader(
      img,
      TileMode.repeated,
      TileMode.clamp,
      scaleMatrix(period / pw, actualH / ph),
      filterQuality: FilterQuality.low,
    );
    return _valanceStrip = _BakedStrip(
      img,
      shader,
      Paint()..shader = shader,
      0,
      actualH,
    );
  }

  void paintValance(
    Canvas canvas,
    double s,
    double w,
    double scroll,
    bool shaking,
  ) {
    final bottom = s * StageRunner.ceiling * .7, r = s * .03;
    final period = r * 2;
    final shift = r - scroll % period;
    if (_useRaster) {
      final strip = _ensureValanceStrip(s);
      if (strip != null) {
        final pad = shaking ? s * .02 : 0.0;
        canvas
          ..save()
          ..translate(shift, 0)
          ..drawRect(
            Rect.fromLTRB(-shift - pad, 0, w - shift + pad, strip.stripH),
            strip.paint,
          )
          ..restore();
        return;
      }
    }
    canvas.drawRect(Rect.fromLTRB(0, 0, w, bottom), RunnerPaints.velvet);
    var pic = _valancePic;
    if (pic == null) {
      final count = (w / period).ceil() + 2;
      final recorder = ui.PictureRecorder();
      final c = Canvas(recorder);
      for (var i = 0; i < count; i++) {
        c.drawCircle(Offset(i * period, bottom), r, RunnerPaints.velvet);
      }
      pic = _valancePic = recorder.endRecording();
    }
    canvas
      ..save()
      ..translate(shift, 0)
      ..drawPicture(pic)
      ..restore();
    canvas.drawRect(
      Rect.fromLTRB(0, bottom - s * .01, w, bottom - s * .004),
      RunnerPaints.gold,
    );
  }

  _BakedStrip? _ensureAudienceStrip(double s) {
    final existing = _audienceStrip;
    if (existing != null) return existing;
    final spacing = s * .11;
    final period = 13 * spacing;
    final stripTop = s * .89;
    final stripH = s - stripTop;
    final scale = _bakeScale;
    final pw = min(_maxTexWidth, max(1, (period * scale).round()));
    final ph = max(1, (stripH * scale).ceil());
    final recorder = ui.PictureRecorder();
    final c = Canvas(recorder)..scale(pw / period, ph / stripH);
    // k = -1..13 wraps shoulders seamlessly across the 0 / period seam.
    for (var k = -1; k <= 13; k++) {
      final h = ((k % 13) * 7919) % 13;
      final r = s * (.034 + (h % 3) * .004);
      final x = k * spacing + (h % 5) * s * .004;
      final y = s * (.985 - (h % 4) * .006) - stripTop;
      c
        ..drawCircle(Offset(x, y - r * .6), r, _crowdPaint)
        ..drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(x, y + r * 1.2),
              width: r * 3.2,
              height: r * 2.2,
            ),
            Radius.circular(r),
          ),
          _crowdPaint,
        );
    }
    final img = _tryToImageSync(recorder.endRecording(), pw, ph);
    if (img == null) {
      _rasterFailed = true;
      return null;
    }
    final shader = runnerImageShader(
      img,
      TileMode.repeated,
      TileMode.clamp,
      scaleMatrix(period / pw, stripH / ph),
      filterQuality: FilterQuality.low,
    );
    return _audienceStrip = _BakedStrip(
      img,
      shader,
      Paint()..shader = shader,
      stripTop,
      stripH,
    );
  }

  void paintAudience(
    Canvas canvas,
    double s,
    double w,
    double scroll,
    bool shaking,
  ) {
    final spacing = s * .11;
    if (_useRaster) {
      final strip = _ensureAudienceStrip(s);
      if (strip != null) {
        final period = 13 * spacing;
        final shift = -(scroll % period);
        final pad = shaking ? s * .02 : 0.0;
        canvas
          ..save()
          ..translate(shift, strip.stripTop)
          ..drawRect(
            Rect.fromLTRB(-shift - pad, 0, w - shift + pad, strip.stripH),
            strip.paint,
          )
          ..restore();
        return;
      }
    }
    final first = (scroll / spacing).floor() - 1;
    final phase = first % 13;
    var pic = _audiencePics[phase];
    if (pic == null) {
      final count = (w / spacing).ceil() + 3;
      final recorder = ui.PictureRecorder();
      final c = Canvas(recorder);
      for (var i = 0; i < count; i++) {
        final h = ((phase + i) * 7919) % 13;
        final r = s * (.034 + (h % 3) * .004);
        final x = i * spacing + (h % 5) * s * .004;
        final y = s * (.985 - (h % 4) * .006);
        c
          ..drawCircle(Offset(x, y - r * .6), r, _crowdPaint)
          ..drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(
                center: Offset(x, y + r * 1.2),
                width: r * 3.2,
                height: r * 2.2,
              ),
              Radius.circular(r),
            ),
            _crowdPaint,
          );
      }
      pic = _audiencePics[phase] = recorder.endRecording();
    }
    canvas
      ..save()
      ..translate(first * spacing - scroll, 0)
      ..drawPicture(pic)
      ..restore();
  }

  void paintStalls(
    Canvas canvas,
    double s,
    double w,
    double below,
    double scroll,
    bool shaking,
  ) {
    final bottom = s + below + s * .05, gap = s * .24;
    if (_useRaster) {
      if (_stallsAtlas == null) _bakeStallsAtlas(s, w, bottom, gap);
      final atlas = _stallsAtlas;
      final rows = _stallRows;
      if (atlas != null && rows.isNotEmpty) {
        final pad = shaking ? s * .02 : 0.0;
        final invScale = _stallsAtlasInvScale;
        final transforms = _stallsTransforms!.buffer;
        final rects = _stallsRects!.buffer;
        final maxSprites = transforms.length ~/ 4;
        var count = 0;
        for (var i = 0; i < rows.length; i++) {
          final info = rows[i];
          final period = info.period;
          final start = -((scroll + info.rowOffset) % period);
          for (var tx = start; tx < w + pad; tx += period) {
            if (tx + period <= -pad) continue;
            if (count >= maxSprites) break;
            final o = count * 4;
            transforms[o] = invScale;
            transforms[o + 1] = 0;
            transforms[o + 2] = tx;
            transforms[o + 3] = info.stripTop;
            rects[o] = info.srcLeft;
            rects[o + 1] = info.srcTop;
            rects[o + 2] = info.srcRight;
            rects[o + 3] = info.srcBottom;
            count++;
          }
        }
        if (count > 0) {
          canvas.drawRawAtlas(
            atlas,
            _stallsTransforms!.first(count * 4),
            _stallsRects!.first(count * 4),
            null,
            null,
            null,
            _tilePaint,
          );
        }
        return;
      }
    }
    canvas.drawRect(Rect.fromLTRB(0, s, w, bottom), _housePaint);
    // The first row right below the stage's edge, so even a thin strip of
    // stalls shows heads.
    for (var row = 1; s + (row - 1) * gap < bottom; row++) {
      final grow = 1 + row * .05, y = s + (row - .65) * gap;
      final spacing = s * .16 * grow, shift = scroll + row * spacing * .5;
      final rowIdx = row - 1;
      final first = (shift / spacing).floor() - 1;
      final phase = first % 13;
      while (_stallsPics.length <= rowIdx) {
        _stallsPics.add(List<ui.Picture?>.filled(13, null));
      }
      final rowPics = _stallsPics[rowIdx];
      var pic = rowPics[phase];
      if (pic == null) {
        final count = (w / spacing).ceil() + 3;
        final recorder = ui.PictureRecorder();
        final c = Canvas(recorder);
        for (var i = 0; i < count; i++) {
          final h = ((phase + i) * 7919 + row * 104729) % 13;
          if (h == 4) continue;
          final r = s * (.03 + (h % 3) * .004) * grow;
          final x = i * spacing + (h % 5) * s * .006;
          final head = y - r * (1.9 + (h % 4) * .1);
          c
            ..drawCircle(Offset(x, head), r, _crowdPaint)
            ..drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromCenter(
                  center: Offset(x, head + r * 1.8),
                  width: r * 3.1,
                  height: r * 2.2,
                ),
                Radius.circular(r),
              ),
              _crowdPaint,
            );
        }
        pic = rowPics[phase] = recorder.endRecording();
      }
      canvas
        ..save()
        ..translate(first * spacing - shift, 0)
        ..drawPicture(pic)
        ..restore();
      // The backs of the seats in front hide the shoulders.
      canvas
        ..drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(-s, y, w + s, y + gap * .32),
            Radius.circular(s * .02),
          ),
          _seatPaint,
        )
        ..drawRect(Rect.fromLTRB(0, y, w, y + s * .006), _seatEdgePaint);
    }
  }

  /// Packs all stall rows — including opaque house background, silhouettes,
  /// seat backs and velvet trim — into contiguous non-overlapping bands in one
  /// GPU atlas with 1 px wrapped gutters on every side so [paintStalls] draws
  /// the entire lower house in one `drawRawAtlas` call with zero overdraw.
  void _bakeStallsAtlas(double s, double w, double bottom, double gap) {
    var rowCount = 0;
    var maxPeriod = 0.0;
    for (var row = 1; s + (row - 1) * gap < bottom; row++) {
      rowCount++;
      final period = 13 * s * .16 * (1 + row * .05);
      if (period > maxPeriod) maxPeriod = period;
    }
    if (rowCount == 0 || maxPeriod <= 0) {
      _stallRows = const [];
      return;
    }
    final lastSeatBottom = s + (rowCount - .33) * gap;
    final totalH = max(1.0, max(bottom, lastSeatBottom) - s);
    final atlasScale = min(
      _bakeScale,
      min(
        (_maxTexWidth - 4) / maxPeriod,
        (_maxTexWidth - rowCount * 4) / totalH,
      ),
    );
    if (atlasScale <= 0) {
      _stallRows = const [];
      return;
    }
    _stallsAtlasInvScale = 1 / atlasScale;
    final atlasW = min(
      _maxTexWidth,
      max(3, (maxPeriod * atlasScale).ceil() + 3),
    );

    final rows = <_StallRowInfo>[];
    final rowSpecs =
        <(int, double, double, double, double, double, int, int)>[];
    var cursorY = 0;
    var minPeriod = double.infinity;
    var prevRowBottom = s;
    for (var row = 1; row <= rowCount; row++) {
      final grow = 1 + row * .05, y = s + (row - .65) * gap;
      final spacing = s * .16 * grow;
      final period = 13 * spacing;
      if (period < minPeriod) minPeriod = period;
      final seatBottom = y + gap * .32;
      final rowTop = row == 1 ? s : prevRowBottom;
      final rowBottom = row == rowCount ? max(bottom, seatBottom) : seatBottom;
      final rowH = max(1 / atlasScale, rowBottom - rowTop);
      final rowPxH = max(1, (rowH * atlasScale).ceil());
      rowSpecs.add((row, grow, y, spacing, rowTop, rowH, cursorY, rowPxH));
      rows.add(
        _StallRowInfo(
          spacing: spacing,
          period: period,
          rowOffset: row * spacing * .5,
          stripTop: rowTop,
          srcLeft: 1.0,
          srcTop: (cursorY + 1).toDouble(),
          srcRight: 1.0 + period * atlasScale,
          srcBottom: (cursorY + 1) + rowH * atlasScale,
        ),
      );
      cursorY += rowPxH + 3;
      prevRowBottom = rowBottom;
    }
    final atlasH = max(3, cursorY);

    final recorder = ui.PictureRecorder();
    final c = Canvas(recorder);
    final padWorld = 2 / atlasScale;
    for (final (row, grow, y, spacing, rowTop, rowH, yPx, hPx) in rowSpecs) {
      final period = 13 * spacing;
      final seatY = y - rowTop;
      final seatBottomY = seatY + gap * .32;
      final bandClipW = min(
        atlasW.toDouble(),
        (period * atlasScale).ceilToDouble() + 2,
      );
      // Clip to [0 .. bandClipW] × [yPx .. yPx + hPx + 2] so top/bottom/left/
      // right 1 px bilinear gutters are filled with opaque band colors.
      c
        ..save()
        ..clipRect(
          Rect.fromLTWH(0, yPx.toDouble(), bandClipW, (hPx + 2).toDouble()),
          doAntiAlias: false,
        )
        ..translate(1.0, (yPx + 1).toDouble())
        ..scale(atlasScale, atlasScale)
        ..drawRect(
          Rect.fromLTRB(
            -padWorld,
            -padWorld,
            period + padWorld,
            rowH + padWorld,
          ),
          _housePaint,
        );
      for (var k = -1; k <= 13; k++) {
        final h = ((k % 13) * 7919 + row * 104729) % 13;
        if (h == 4) continue;
        final r = s * (.03 + (h % 3) * .004) * grow;
        final x = k * spacing + (h % 5) * s * .006;
        final head = seatY - r * (1.9 + (h % 4) * .1);
        c
          ..drawCircle(Offset(x, head), r, _crowdPaint)
          ..drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(
                center: Offset(x, head + r * 1.8),
                width: r * 3.1,
                height: r * 2.2,
              ),
              Radius.circular(r),
            ),
            _crowdPaint,
          );
      }
      // Extend the seat back into the bottom gutter when it sits at the row's
      // bottom edge so bilinear sampling never pulls house bg across the seam.
      final extSeatBottom = seatBottomY >= rowH - 1e-3
          ? rowH + padWorld
          : seatBottomY;
      c
        ..drawRect(
          Rect.fromLTRB(-padWorld, seatY, period + padWorld, extSeatBottom),
          _seatPaint,
        )
        ..drawRect(
          Rect.fromLTRB(-padWorld, seatY, period + padWorld, seatY + s * .006),
          _seatEdgePaint,
        )
        ..restore();
    }
    final img = _tryToImageSync(recorder.endRecording(), atlasW, atlasH);
    if (img == null) {
      _rasterFailed = true;
      return;
    }
    _stallsAtlas = img;
    _stallRows = rows;

    final maxPerRow = (w / minPeriod).ceil() + 3;
    final maxSprites = rowCount * maxPerRow;
    _stallsTransforms = RunnerFloatViews(Float32List(maxSprites * 4));
    _stallsRects = RunnerFloatViews(Float32List(maxSprites * 4));
  }

  ui.Picture _ensureSpotlightsPic(double s, double w, double floorY) {
    final existing = _spotlightsPic;
    if (existing != null) return existing;
    final period = s * .72;
    final startX = s * .48 - period;
    final endX = w + s * .25 + period;
    var count = 0;
    for (var x = startX; x < endX; x += period) {
      count++;
    }
    final recorder = ui.PictureRecorder();
    final c = Canvas(recorder);
    if (_useRaster && count > 0) {
      // Pack both spotlight cones and 24-gon floor pools into a single
      // vertex-colored mesh so spotlights emit 1 drawVertices call, zero
      // textures, and share Skia's GrFillVerticesOp GL program with _wings.
      const vertsPerSpot = 4 + _spotOvalSides + 1;
      const idxPerSpot = 6 + _spotOvalSides * 3;
      final pos = Float32List(count * vertsPerSpot * 2);
      final colors = Int32List(count * vertsPerSpot);
      final idx = Uint16List(count * idxPerSpot);
      final rx = s * .23, ry = s * .03, cy = floorY + s * .02;
      final coneColor = _coneArgb, poolColor = _poolArgb;
      var v = 0, p = 0, o = 0;
      for (var i = 0; i < count; i++) {
        final x = startX + i * period;
        // Cone trapezoid.
        final cv = v;
        pos[p++] = x - s * .02;
        pos[p++] = 0;
        pos[p++] = x + s * .02;
        pos[p++] = 0;
        pos[p++] = x + s * .22;
        pos[p++] = floorY;
        pos[p++] = x - s * .22;
        pos[p++] = floorY;
        colors[v++] = coneColor;
        colors[v++] = coneColor;
        colors[v++] = coneColor;
        colors[v++] = coneColor;
        idx[o++] = cv;
        idx[o++] = cv + 1;
        idx[o++] = cv + 2;
        idx[o++] = cv;
        idx[o++] = cv + 2;
        idx[o++] = cv + 3;
        // Floor oval fan.
        final ov = v;
        pos[p++] = x;
        pos[p++] = cy;
        colors[v++] = poolColor;
        for (var k = 0; k < _spotOvalSides; k++) {
          pos[p++] = x + _spotCos[k] * rx;
          pos[p++] = cy + _spotSin[k] * ry;
          colors[v++] = poolColor;
        }
        for (var k = 0; k < _spotOvalSides; k++) {
          idx[o++] = ov;
          idx[o++] = ov + 1 + k;
          idx[o++] = ov + 1 + (k + 1 == _spotOvalSides ? 0 : k + 1);
        }
      }
      _spotConesVertices?.dispose();
      final verts = _spotConesVertices = ui.Vertices.raw(
        ui.VertexMode.triangles,
        pos,
        colors: colors,
        indices: idx,
      );
      c.drawVertices(verts, BlendMode.dst, _vertexPaint);
    } else {
      final path = Path();
      for (var i = 0; i < count; i++) {
        final x = startX + i * period;
        path
          ..reset()
          ..moveTo(x - s * .02, 0)
          ..lineTo(x + s * .02, 0)
          ..lineTo(x + s * .22, floorY)
          ..lineTo(x - s * .22, floorY)
          ..close();
        c
          ..drawPath(path, _conePaint)
          ..drawOval(
            Rect.fromCenter(
              center: Offset(x, floorY + s * .02),
              width: s * .46,
              height: s * .06,
            ),
            _poolPaint,
          );
      }
    }
    return _spotlightsPic = recorder.endRecording();
  }

  void paintSpotlights(
    Canvas canvas,
    double s,
    double w,
    double floorY,
    double scroll,
  ) {
    final period = s * .72;
    final shift = -(scroll % period);
    final pic = _ensureSpotlightsPic(s, w, floorY);
    canvas
      ..save()
      ..translate(shift, 0)
      ..drawPicture(pic)
      ..restore();
  }

  ui.Picture _ensureWingsPic(double s, double w) {
    final existing = _wingsPic;
    if (existing != null) return existing;
    const width = .07;
    final period = s * .51;
    final top = s * .05, bottom = s * StageRunner.floor;
    final recorder = ui.PictureRecorder();
    final c = Canvas(recorder);
    if (_useRaster) {
      // Split each wing into 5 disjoint vertical bands in one static vertex
      // mesh: zero overdraw, zero textures, same GL program as _spotlights.
      var count = 0;
      for (var left = 0.0; left < w + period; left += period) {
        count++;
      }
      if (count > 0) {
        const bands = 5;
        const stops = [0.0, .012, .024, .042, .054, width];
        const bandColors = [
          RunnerColors.velvetArgb,
          RunnerColors.velvetDarkArgb,
          RunnerColors.velvetArgb,
          RunnerColors.velvetDarkArgb,
          RunnerColors.velvetArgb,
        ];
        final pos = Float32List(count * bands * 8);
        final colors = Int32List(count * bands * 4);
        final idx = Uint16List(count * bands * 6);
        var v = 0, p = 0, o = 0;
        for (var i = 0; i < count; i++) {
          final left = i * period;
          for (var b = 0; b < bands; b++) {
            final l = left + s * stops[b];
            final r = left + s * stops[b + 1];
            final col = bandColors[b];
            final base = v;
            pos[p++] = l;
            pos[p++] = top;
            pos[p++] = r;
            pos[p++] = top;
            pos[p++] = r;
            pos[p++] = bottom;
            pos[p++] = l;
            pos[p++] = bottom;
            colors[v++] = col;
            colors[v++] = col;
            colors[v++] = col;
            colors[v++] = col;
            idx[o++] = base;
            idx[o++] = base + 1;
            idx[o++] = base + 2;
            idx[o++] = base;
            idx[o++] = base + 2;
            idx[o++] = base + 3;
          }
        }
        _wingsVertices?.dispose();
        final verts = _wingsVertices = ui.Vertices.raw(
          ui.VertexMode.triangles,
          pos,
          colors: colors,
          indices: idx,
        );
        c.drawVertices(verts, BlendMode.dst, _vertexPaint);
      }
    } else {
      for (var left = 0.0; left < w + period; left += period) {
        c
          ..drawRect(
            Rect.fromLTRB(left, top, left + s * width, bottom),
            RunnerPaints.velvet,
          )
          ..drawRect(
            Rect.fromLTRB(left + s * .012, top, left + s * .024, bottom),
            RunnerPaints.velvetFold,
          )
          ..drawRect(
            Rect.fromLTRB(left + s * .042, top, left + s * .054, bottom),
            RunnerPaints.velvetFold,
          );
      }
    }
    return _wingsPic = recorder.endRecording();
  }

  void paintWings(Canvas canvas, double s, double w, double scroll) {
    final period = s * .51;
    final shift = -(scroll % period);
    final pic = _ensureWingsPic(s, w);
    canvas
      ..save()
      ..translate(shift, 0)
      ..drawPicture(pic)
      ..restore();
  }

  _BakedStrip? _ensureFloorStrip(double s, double floorY) {
    final existing = _floorStrip;
    if (existing != null) return existing;
    final period = s * .25;
    final stripTop = floorY - 1.0;
    final stripH = (s - floorY) + 2.0;
    if (period <= 0 || stripH <= 0) return null;
    final scale = _bakeScale;
    final pw = max(1, (period * scale).round());
    final ph = max(1, (stripH * scale).ceil());
    final recorder = ui.PictureRecorder();
    final c = Canvas(recorder)..scale(pw / period, ph / stripH);
    final plankBottom = 1.0 + (s - floorY);
    c
      ..drawRect(Rect.fromLTRB(0, 1.0, period, stripH), RunnerPaints.floor)
      ..save()
      ..clipRect(Rect.fromLTRB(0, 1.0, period, stripH), doAntiAlias: false)
      ..drawLine(
        const Offset(0, 1.0),
        Offset(-s * .04, plankBottom),
        _plankPaint,
      )
      ..drawLine(
        Offset(period, 1.0),
        Offset(period - s * .04, plankBottom),
        _plankPaint,
      )
      ..restore()
      ..drawLine(
        const Offset(0, 1.0),
        Offset(period, 1.0),
        RunnerPaints.floorEdge,
      );
    final img = _tryToImageSync(recorder.endRecording(), pw, ph);
    if (img == null) {
      _rasterFailed = true;
      return null;
    }
    final shader = runnerImageShader(
      img,
      TileMode.repeated,
      TileMode.clamp,
      scaleMatrix(period / pw, stripH / ph),
      filterQuality: FilterQuality.low,
    );
    return _floorStrip = _BakedStrip(
      img,
      shader,
      Paint()..shader = shader,
      stripTop,
      stripH,
    );
  }

  /// Paints the stage floor (fill + diagonal planks + top edge trim) in one
  /// repeating textured quad on Web; returns false to fall back to vectors.
  bool paintFloor(
    Canvas canvas,
    double s,
    double w,
    double floorY,
    double scroll,
    bool shaking,
  ) {
    if (!_useRaster) return false;
    final strip = _ensureFloorStrip(s, floorY);
    if (strip == null) return false;
    final period = s * .25;
    final shift = -(scroll % period);
    final pad = shaking ? s * .02 : 0.0;
    canvas
      ..save()
      ..translate(shift, strip.stripTop)
      ..drawRect(
        Rect.fromLTRB(-shift - pad, 0, w - shift + pad, strip.stripH),
        strip.paint,
      )
      ..restore();
    return true;
  }

  void paintFloorPlanks(
    Canvas canvas,
    double s,
    double w,
    double floorY,
    double scroll,
  ) {
    final period = s * .25;
    final shift = -(scroll % period);
    var pic = _floorPlanksPic;
    if (pic == null) {
      final recorder = ui.PictureRecorder();
      final c = Canvas(recorder);
      for (var x = 0.0; x < w + s * .04 + period; x += period) {
        c.drawLine(Offset(x, floorY), Offset(x - s * .04, s), _plankPaint);
      }
      pic = _floorPlanksPic = recorder.endRecording();
    }
    canvas
      ..save()
      ..translate(shift, 0)
      ..drawPicture(pic)
      ..restore();
  }

  void dispose() {
    _drapesPic?.dispose();
    _drapesPic = null;
    _valancePic?.dispose();
    _valancePic = null;
    _spotlightsPic?.dispose();
    _spotlightsPic = null;
    _wingsPic?.dispose();
    _wingsPic = null;
    _floorPlanksPic?.dispose();
    _floorPlanksPic = null;
    for (var i = 0; i < _audiencePics.length; i++) {
      _audiencePics[i]?.dispose();
      _audiencePics[i] = null;
    }
    for (final row in _stallsPics) {
      for (final pic in row) {
        pic?.dispose();
      }
    }
    _stallsPics.clear();
    _drapesStrip?.dispose();
    _drapesStrip = null;
    _valanceStrip?.dispose();
    _valanceStrip = null;
    _audienceStrip?.dispose();
    _audienceStrip = null;
    _floorStrip?.dispose();
    _floorStrip = null;
    _stallsAtlas?.dispose();
    _stallsAtlas = null;
    _stallRows = const [];
    _stallsTransforms = null;
    _stallsRects = null;
    _spotConesVertices?.dispose();
    _spotConesVertices = null;
    _wingsVertices?.dispose();
    _wingsVertices = null;
    _rasterFailed = false;
    _size = null;
  }
}

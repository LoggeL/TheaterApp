import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

final _glintPath = Path();

/// Gold, white and a touch of colour: the glints of a shiny character.
const shineColors = [
  Color(0xFFFFF4C2),
  Color(0xFFFFFFFF),
  Color(0xFFFFD86B),
  Color(0xFFB8F1FF),
  Color(0xFFFFC2F0),
];

/// [shineColors] at sixteen steps of opacity, made once: the glints change
/// their opacity every frame without new colours.
final _shineSteps = [
  for (final c in shineColors)
    for (var a = 0; a < 16; a++) c.withValues(alpha: a / 15),
];

/// The [tint]th of [shineColors] at about [opacity].
Color shineColor(int tint, double opacity) =>
    _shineSteps[(tint % shineColors.length) * 16 +
        (opacity.clamp(0, 1) * 15).round()];

/// A four-pointed glint of [radius] at [c].
void paintGlint(Canvas canvas, Offset c, double radius, Paint paint) =>
    paintGlintAt(canvas, c.dx, c.dy, radius, paint);

/// A four-pointed glint of [radius] at ([x], [y]).
void paintGlintAt(
  Canvas canvas,
  double x,
  double y,
  double radius,
  Paint paint,
) {
  final r = radius, w = radius * .22;
  _glintPath
    ..reset()
    ..moveTo(x, y - r)
    ..lineTo(x + w, y - w)
    ..lineTo(x + r, y)
    ..lineTo(x + w, y + w)
    ..lineTo(x, y + r)
    ..lineTo(x - w, y + w)
    ..lineTo(x - r, y)
    ..lineTo(x - w, y - w)
    ..close();
  canvas.drawPath(_glintPath, paint);
}

/// The figure's own pixels in gold: the colour filter keeps only the shape
/// of the picture. The paints are made once; per frame only their opacity
/// changes, to one of a fixed set of colours.
const _shineFilterQuality = kIsWeb ? FilterQuality.low : FilterQuality.medium;
final _rimPaint = Paint()
  ..filterQuality = _shineFilterQuality
  ..colorFilter = const ColorFilter.mode(Color(0xFFFFD86B), BlendMode.srcIn);
final _sheenFill = Paint()
  ..filterQuality = _shineFilterQuality
  ..colorFilter = const ColorFilter.mode(Color(0xFFFFF4C2), BlendMode.srcIn);
final _sheenLayer = Paint()..blendMode = BlendMode.plus;

/// A soft band one unit wide, scaled and slanted onto the figure; clear on
/// both sides of it ([_beyond] covers the rest of the figure, which the
/// mask must clear as well).
final _sheenBand = Paint()
  ..blendMode = BlendMode.dstIn
  ..shader = ui.Gradient.linear(
    Offset.zero,
    const Offset(1, 0),
    const [Color(0x00FFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)],
    const [0, .5, 1],
  );
final _beyond = Rect.fromLTRB(-40, -.05, 40, 1.05);
final _opacities = [
  for (var a = 0; a <= 32; a++) Color.fromRGBO(0, 0, 0, a / 32),
];
Color _opacity(double o) => _opacities[(o.clamp(0, 1) * 32).round()];

/// How often (seconds) the sheen sweeps over a shiny character, and how
/// long one sweep takes.
const sheenPeriod = 2.8, sheenSweep = .9;

/// A thin golden rim around the figure [src] of [image] drawn in [dst],
/// pulsing gently by [time] (seconds). Drawn just before the figure, which
/// covers all of it but the edge; it follows the figure in every pose.
void paintRim(Canvas canvas, ui.Image image, Rect src, Rect dst, double time) {
  final d = max(1.0, dst.height * .014);
  _rimPaint.color = _opacity(.45 + .2 * sin(time * 2.4));
  canvas
    ..save()
    ..translate(d, 0)
    ..drawImageRect(image, src, dst, _rimPaint)
    ..translate(-2 * d, 0)
    ..drawImageRect(image, src, dst, _rimPaint)
    ..translate(d, d)
    ..drawImageRect(image, src, dst, _rimPaint)
    ..translate(0, -2 * d)
    ..drawImageRect(image, src, dst, _rimPaint)
    ..restore();
}

/// Records the rim once per pose, size and pulse opacity. Replaying a picture
/// keeps the four overlapping, separately translucent sprite copies intact:
/// flattening them and then applying opacity would change their overlap.
///
/// These are drawing commands, not raster snapshots, so scaling, rotation and
/// the atlas's mipmapped sampling stay with the renderer. The animated sheen
/// remains separate. A stage owns this cache and disposes it with its painter.
class RunnerRimCache {
  /// Eight poses and fourteen pulse opacities fit, with a little spare room.
  /// Resizing cannot retain an unbounded collection of old sizes.
  static const maxEntries = 128;
  final _pictures = <(Rect, Size, int), ui.Picture>{};
  ui.Image? _image;

  @visibleForTesting
  int get entries => _pictures.length;

  @visibleForTesting
  int get recordings => _recordings;
  int _recordings = 0;

  void paint(Canvas canvas, ui.Image image, Rect src, Rect dst, double time) {
    if (!identical(image, _image)) {
      dispose();
      _image = image;
    }
    final opacity = ((.45 + .2 * sin(time * 2.4)) * 32).round();
    final key = (src, dst.size, opacity);
    var picture = _pictures.remove(key);
    if (picture == null) {
      final recorder = ui.PictureRecorder();
      paintRim(Canvas(recorder), image, src, Offset.zero & dst.size, time);
      picture = recorder.endRecording();
      _recordings++;
      if (_pictures.length >= maxEntries) {
        _pictures.remove(_pictures.keys.first)!.dispose();
      }
    }
    _pictures[key] = picture;
    canvas
      ..save()
      ..translate(dst.left, dst.top)
      ..drawPicture(picture)
      ..restore();
  }

  void dispose() {
    for (final picture in _pictures.values) {
      picture.dispose();
    }
    _pictures.clear();
    _image = null;
  }
}

/// A slanted band of light sweeping over the figure every [sheenPeriod]
/// seconds, only on its own pixels; drawn just after the figure. Between
/// sweeps it costs nothing.
void paintSheen(
  Canvas canvas,
  ui.Image image,
  Rect src,
  Rect dst,
  double time,
) {
  final u = (time % sheenPeriod) / sheenSweep;
  if (u >= 1) return;
  const slant = .5;
  final band = dst.width * .3;
  final x = dst.left - band + u * (dst.width + band + slant * dst.height);
  _sheenLayer.color = _opacity(.6 * sin(pi * u));
  canvas
    ..saveLayer(dst, _sheenLayer)
    ..drawImageRect(image, src, dst, _sheenFill)
    ..save()
    ..translate(x, dst.top)
    ..skew(-slant, 0)
    ..scale(band, dst.height)
    ..drawRect(_beyond, _sheenBand)
    ..restore()
    ..restore();
}

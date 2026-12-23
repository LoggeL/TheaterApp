import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../shine.dart';

/// The light on the wardrobe's cards as small pictures: the glow behind a
/// figure, the foil of a unique one, the shine of a shiny one and the
/// rainbow of a rarity bar.
///
/// Drawn live, each of them is a gradient or a blend of its own, and on an
/// iPhone each new kind of drawing compiles its own shader while the first
/// scroll waits for it. As a picture they are drawn exactly like the
/// thumbnail next to them. The pixels are computed here, once per session:
/// nothing is read back from the graphics card.
abstract final class CardLight {
  static final _images = <Object, ui.Image?>{};
  static final _ready = _Ready();

  /// Tells painters that a picture they asked for has arrived.
  static Listenable get ready => _ready;

  /// Every picture is drawn like this: no smoothed edges (they fade out or
  /// lie on the edge of the card), the same filter as the thumbnails.
  static final Paint _paint = Paint()
    ..isAntiAlias = false
    ..filterQuality = FilterQuality.low;

  static void _draw(
    Canvas canvas,
    Rect rect,
    Object key,
    int width,
    int height,
    void Function(Float32List pixels, int width, int height) compute,
  ) {
    final image = _images[key];
    if (image != null) {
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        rect,
        _paint,
      );
      return;
    }
    if (_images.containsKey(key)) return;
    _images[key] = null;
    // Not while painting: the first frame shows the cards, the light comes
    // with the next one.
    scheduleMicrotask(() {
      final pixels = Float32List(width * height * 4);
      compute(pixels, width, height);
      final bytes = Uint8List(pixels.length);
      for (var i = 0; i < pixels.length; i++) {
        bytes[i] = (pixels[i].clamp(0.0, 1.0) * 255).round();
      }
      ui.decodeImageFromPixels(bytes, width, height, ui.PixelFormat.rgba8888, (
        image,
      ) {
        _images[key] = image;
        _ready.arrived();
      });
    });
  }

  /// The glow of a rarity [color] behind the picture; weaker on a card not
  /// [owned].
  static void glow(
    Canvas canvas,
    Rect rect,
    Color color, {
    required bool owned,
  }) => _draw(canvas, rect, (color.toARGB32(), owned), 48, 48, (px, w, h) {
    final strength = owned ? .36 : .17;
    for (var y = 0, i = 0; y < h; y++) {
      final v = (y + .5) / h * 2 - 1;
      for (var x = 0; x < w; x++, i += 4) {
        final u = (x + .5) / w * 2 - 1;
        // Gone before the corners, so that nothing has to be clipped.
        final a = strength * max(0.0, 1 - sqrt(u * u + v * v) / 1.18);
        px[i] = color.r * a;
        px[i + 1] = color.g * a;
        px[i + 2] = color.b * a;
        px[i + 3] = a;
      }
    }
  });

  /// The rainbow foil of a unique figure at rest; [strength] dims it. With
  /// [rounded] the two upper corners fade out like those of a card.
  static void foil(
    Canvas canvas,
    Rect rect,
    double strength, {
    bool rounded = false,
  }) => _draw(canvas, rect, ('foil', strength, rounded), 160, 160, (px, w, h) {
    const u = .3, at = 1.3 - u * 1.6;
    const colors = holoColors;
    final foil = .22 * strength, band = .28 * strength;
    final line = .05 * strength;
    for (var y = 0, i = 0; y < h; y++) {
      final fy = (y + .5) / h;
      for (var x = 0; x < w; x++, i += 4) {
        final fx = (x + .5) / w;
        // Along the diagonal, moved by the drift, mirrored at its end.
        var t = (fx + fy) / 2 - u;
        t = t < 0 ? -t : (t > 1 ? 2 - t : t);
        final place = t * (colors.length - 1);
        final n = place.floor().clamp(0, colors.length - 2);
        final f = place - n;
        final a = colors[n], b = colors[n + 1];
        final d = (((fx + fy) / 2 - at) / .15).abs();
        final light = band * max(0.0, 1 - d);
        // Fine diffraction lines, 28 across the diagonal.
        final s = ((fx + fy) * 14) % 1;
        final fine = s < .16 ? line : 0.0;
        final white = light + fine;
        px[i] = (a.r + (b.r - a.r) * f) * foil + white;
        px[i + 1] = (a.g + (b.g - a.g) * f) * foil + white;
        px[i + 2] = (a.b + (b.b - a.b) * f) * foil + white;
        px[i + 3] = _cover(px, i);
      }
    }
    if (rounded) _roundTop(px, w, h);
  });

  /// The bright band and the glints of a shiny card at rest.
  static void shine(Canvas canvas, Rect rect, {bool rounded = false}) =>
      _draw(canvas, rect, ('shine', rounded), 160, 160, (px, w, h) {
        const u = .35, at = -.4 + u * 1.8;
        const warm = Color(0x40FFF4C2), cool = Color(0x30B8F1FF);
        for (var y = 0, i = 0; y < h; y++) {
          final fy = (y + .5) / h;
          for (var x = 0; x < w; x++, i += 4) {
            final t = ((x + .5) / w + 1 - fy) / 2 - at;
            // Rises to the warm light, turns cool and falls off.
            final (rise, turn) = t < 0
                ? (max(0.0, 1 + t / .18), 0.0)
                : t < .08
                ? (1.0, t / .08)
                : (max(0.0, 1 - (t - .08) / .14), 1.0);
            double mix(double a, double b) =>
                (a * warm.a * (1 - turn) + b * cool.a * turn) * rise;
            px[i] = mix(warm.r, cool.r);
            px[i + 1] = mix(warm.g, cool.g);
            px[i + 2] = mix(warm.b, cool.b);
            px[i + 3] = _cover(px, i);
          }
        }
        for (var g = 0; g < shineGlints.length; g++) {
          final (nx, ny) = shineGlints[g];
          final twinkle = (sin(u * 4 * pi + g * 1.3) + 1) / 2;
          _glint(
            px,
            w,
            h,
            w * nx,
            h * ny,
            w * (.025 + .04 * twinkle),
            shineColor(g, .35 + .65 * twinkle),
          );
        }
        if (rounded) _roundTop(px, w, h);
      });

  /// The rainbow of a unique figure's rarity bar.
  static void rainbow(Canvas canvas, Rect rect) =>
      _draw(canvas, rect, 'rainbow', 96, 2, (px, w, h) {
        for (var y = 0, i = 0; y < h; y++) {
          for (var x = 0; x < w; x++, i += 4) {
            final place = x / (w - 1) * (holoColors.length - 1);
            final n = place.floor().clamp(0, holoColors.length - 2);
            final c = Color.lerp(holoColors[n], holoColors[n + 1], place - n)!;
            px[i] = c.r;
            px[i + 1] = c.g;
            px[i + 2] = c.b;
            px[i + 3] = 1;
          }
        }
      });

  /// Light is added to what lies below, so it covers only half of it.
  static double _cover(Float32List px, int i) =>
      max(px[i], max(px[i + 1], px[i + 2])) * .5;

  /// Fades out the two upper corners, which are the round ones of the card.
  static void _roundTop(Float32List px, int w, int h) {
    final r = w * .1;
    for (var y = 0; y < r; y++) {
      for (var x = 0; x < r; x++) {
        final dx = r - x - .5, dy = r - y - .5;
        final inside = (r - sqrt(dx * dx + dy * dy) + .5).clamp(0.0, 1.0);
        if (inside >= 1) continue;
        for (final at in [y * w + x, y * w + w - 1 - x]) {
          for (var c = 0; c < 4; c++) {
            px[at * 4 + c] *= inside;
          }
        }
      }
    }
  }

  /// A four-pointed glint, the same shape as [paintGlintAt].
  static void _glint(
    Float32List px,
    int w,
    int h,
    double cx,
    double cy,
    double r,
    Color color,
  ) {
    const waist = .22;
    for (var y = max(0, (cy - r).floor()); y <= min(h - 1, cy + r); y++) {
      for (var x = max(0, (cx - r).floor()); x <= min(w - 1, cx + r); x++) {
        // Four samples per pixel smooth the points.
        var hits = 0;
        for (var s = 0; s < 4; s++) {
          final dx = (x + (s.isOdd ? .75 : .25) - cx).abs() / r;
          final dy = (y + (s > 1 ? .75 : .25) - cy).abs() / r;
          final long = max(dx, dy), short = min(dx, dy);
          if (long * waist + short * (1 - waist) <= waist) hits++;
        }
        if (hits == 0) continue;
        final a = color.a * hits / 4, i = (y * w + x) * 4;
        px[i] = px[i] * (1 - a) + color.r * a;
        px[i + 1] = px[i + 1] * (1 - a) + color.g * a;
        px[i + 2] = px[i + 2] * (1 - a) + color.b * a;
        px[i + 3] = px[i + 3] * (1 - a) + a;
      }
    }
  }
}

class _Ready extends ChangeNotifier {
  void arrived() => notifyListeners();
}

/// The holographic colours: a rainbow foil, deliberately unlike gold.
const holoColors = [
  Color(0xFFFF7AD9),
  Color(0xFFFFD36E),
  Color(0xFF8CFFC1),
  Color(0xFF7AD7FF),
  Color(0xFFB388FF),
  Color(0xFFFF7AD9),
];

/// Where the glints of a shiny card sit, as shares of its picture.
final shineGlints = () {
  final random = Random(11);
  return [
    for (var i = 0; i < 9; i++)
      (.08 + random.nextDouble() * .84, .06 + random.nextDouble() * .7),
  ];
}();

/// The ground of a card: its border, the rarity bar as a lip at the bottom
/// and the dark sheet on top, three filled round shapes of one kind. The
/// glow lies on the sheet. Nothing is clipped.
class CardGround extends CustomPainter {
  CardGround({
    required this.sheet,
    required this.bar,
    required this.border,
    required this.borderWidth,
    required this.framed,
    this.radius = 12,
  }) : super(repaint: CardLight.ready);

  final Color sheet, border;

  /// The rarity colours, rarest first; [holoColors] for a unique figure.
  final List<Color> bar;
  final double borderWidth, radius;

  /// The border runs around the bar as well (worn, shiny, unique).
  final bool framed;

  /// Height of the rarity bar.
  static const barHeight = 5.0;
  static final _fill = Paint();

  bool get rainbow => identical(bar, holoColors);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, b = borderWidth;
    void shape(double left, double top, double right, double bottom, Color c) =>
        canvas.drawRRect(
          RRect.fromLTRBR(
            left,
            top,
            right,
            bottom,
            Radius.circular(left > 0 ? radius - b : radius),
          ),
          _fill..color = c,
        );
    void lip(double left, double right, double bottom) {
      // Hybrids: from right to left, each colour over the one behind it.
      for (var i = rainbow ? 0 : bar.length - 1; i >= 0; i--) {
        final end = rainbow || bar.length == 1
            ? right
            : left + (right - left) * (i + 1) / bar.length;
        shape(left, left > 0 ? b : 0, end, bottom, bar[i]);
      }
      if (rainbow) {
        CardLight.rainbow(
          canvas,
          Rect.fromLTRB(
            left + radius,
            h - barHeight - radius * .5,
            right - radius,
            bottom,
          ),
        );
      }
    }

    if (framed) {
      shape(0, 0, w, h, border);
      lip(b, w - b, h - b);
    } else {
      lip(0, w, h);
      shape(0, 0, w, h - barHeight, border);
    }
    shape(b, b, w - b, h - barHeight, sheet);
  }

  @override
  bool shouldRepaint(CardGround old) =>
      old.sheet != sheet ||
      old.border != border ||
      !listEquals(old.bar, bar) ||
      old.borderWidth != borderWidth ||
      old.framed != framed ||
      old.radius != radius;
}

/// The glow of a rarity behind a card's picture.
class CardGlow extends CustomPainter {
  CardGlow(this.color, {required this.owned}) : super(repaint: CardLight.ready);
  final Color color;
  final bool owned;

  @override
  void paint(Canvas canvas, Size size) =>
      CardLight.glow(canvas, Offset.zero & size, color, owned: owned);

  @override
  bool shouldRepaint(CardGlow old) => old.color != color || old.owned != owned;
}

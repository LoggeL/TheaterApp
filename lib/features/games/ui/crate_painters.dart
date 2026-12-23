import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../data/wardrobe_api.dart';
import 'stage_mesh.dart';
import 'stage_runner_art.dart';
import 'wardrobe_cards.dart';

/// The dark stage a crate opens on.
const crateStage = Color(0xFF101412);

class _ReelCardStyle {
  _ReelCardStyle(this.antique, this.colors, this.name);
  final bool antique;

  /// The rarity colours of the bar, rarest first.
  final List<Color> colors;
  final TextPainter name;
}

/// The reel: cards side by side, the marker in the middle. Everything is
/// laid out once; a frame only moves the cards.
///
/// The cards are drawn layer by layer instead of one after the other: all
/// bars, all grounds, the light on them, then pictures and names. Shapes of
/// one kind that follow each other reach the graphics card in one call.
class CrateReelPainter extends CustomPainter {
  CrateReelPainter(
    this.items,
    this.catalog,
    this.art,
    this.position,
    this.cardWidth, {
    this.pictures = const {},
  }) : super(repaint: position);

  /// Pictures by path, held by the opening (see [paintItemArt]).
  final Map<String, ui.Image> pictures;
  final List<WardrobeItem> items;
  final WardrobeCatalog catalog;
  final RunnerArt? art;
  final ValueListenable<double> position;
  final double cardWidth;

  static const _gap = 8.0, _barHeight = 6.0;
  static const _cardRadius = Radius.circular(10);
  final _styles = <String, _ReelCardStyle>{};
  final _mesh = StageMesh();
  static final _fill = Paint();
  static const _antiqueInk = Color(0xFF2A2117);
  static const _marker = Color(0xFFFFE7A3);

  _ReelCardStyle _styleFor(WardrobeItem item) => _styles[item.id] ??= () {
    final name = TextPainter(
      text: TextSpan(
        text: item.name,
        style: TextStyle(
          // On the web the bundled font avoids loading fallback fonts.
          fontFamily: kIsWeb ? 'Roboto' : null,
          color: Colors.white,
          fontSize: cardWidth * .11,
          fontWeight: FontWeight.w700,
        ),
      ),
      maxLines: 1,
      ellipsis: '…',
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: cardWidth - 12);
    return _ReelCardStyle(
      catalog.rarityOf(item).antique,
      rarityColors(catalog, item),
      name,
    );
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final pitch = cardWidth + _gap, h = cardWidth * 1.25;
    final top = (size.height - h) / 2, center = size.width / 2;
    final p = position.value;
    final first = max(0, (p - center / pitch - 1).floor());
    final last = min(items.length - 1, (p + center / pitch + 1).ceil());
    double leftOf(int i) => center + (i - p) * pitch - cardWidth / 2;

    // The bar shows below the ground, like the lip of a card.
    for (var i = first; i <= last; i++) {
      final colors = _styleFor(items[i]).colors, left = leftOf(i);
      for (var k = colors.length - 1; k >= 0; k--) {
        canvas.drawRRect(
          RRect.fromLTRBR(
            left,
            top,
            left + cardWidth * (k + 1) / colors.length,
            top + h,
            _cardRadius,
          ),
          _fill..color = colors[k],
        );
      }
    }
    for (var i = first; i <= last; i++) {
      final left = leftOf(i), style = _styleFor(items[i]);
      canvas.drawRRect(
        RRect.fromLTRBR(
          left,
          top,
          left + cardWidth,
          top + h - _barHeight,
          _cardRadius,
        ),
        _fill..color = style.antique ? _antiqueInk : wardrobeInk,
      );
      final color = style.colors.first;
      _mesh.rect(
        Rect.fromLTRB(
          left + 1,
          top + h * .2,
          left + cardWidth - 1,
          top + h - _barHeight,
        ),
        color.withValues(alpha: 0),
        to: color.withValues(alpha: .4),
      );
    }
    _mesh.draw(canvas);
    for (var i = first; i <= last; i++) {
      final item = items[i];
      paintItemArt(
        canvas,
        Rect.fromLTWH(leftOf(i) + 8, top + 8, cardWidth - 16, h * .66),
        item,
        art,
        antique: _styleFor(item).antique,
        portrait: pictures[item.thumb ?? item.portrait],
        lowQuality: kIsWeb,
      );
    }
    for (var i = first; i <= last; i++) {
      _styleFor(
        items[i],
      ).name.paint(canvas, Offset(leftOf(i) + 6, top + h * .72));
    }

    // Edges fade into the dark, so the eye stays on the marker.
    final fade = size.width * .18, clear = crateStage.withValues(alpha: 0);
    final topY = top - 14, bottomY = top + h + 14;
    _mesh
      ..rect(
        Rect.fromLTWH(0, 0, fade, size.height),
        crateStage,
        to: clear,
        across: true,
      )
      ..rect(
        Rect.fromLTWH(size.width - fade, 0, fade, size.height),
        clear,
        to: crateStage,
        across: true,
      )
      ..rect(Rect.fromLTRB(center - 1.5, topY, center + 1.5, bottomY), _marker)
      ..star(Offset(center, topY + 4), [
        Offset(center - 9, topY),
        Offset(center + 9, topY),
        Offset(center, topY + 11),
      ], _marker)
      ..star(Offset(center, bottomY - 4), [
        Offset(center - 9, bottomY),
        Offset(center + 9, bottomY),
        Offset(center, bottomY - 11),
      ], _marker)
      ..draw(canvas);
  }

  @override
  bool shouldRepaint(CrateReelPainter old) =>
      old.items != items || old.art != art || old.cardWidth != cardWidth;
}

/// The light behind the won card: turning rays in the rarity colours; the
/// rarest rarity gets more of them and a burst of sparks. Halo and rays are
/// one mesh, built once and only turned and scaled; the sparks another one.
class CrateGlowPainter extends CustomPainter {
  CrateGlowPainter(
    this.colors,
    this.turn,
    this.pop, {
    this.jackpot = false,
    this.center = const Alignment(0, -.3),
  }) : super(repaint: Listenable.merge([turn, pop]));
  final List<Color> colors;

  /// Goes round once and comes to rest (see [turnCurve]).
  final Animation<double> turn;
  final Animation<double> pop;
  final bool jackpot;

  /// Where the card stands.
  final Alignment center;

  /// One round at an even pace that runs out in its last third.
  static const Curve turnCurve = _RunOut();

  static final _paint = Paint();
  static final _sparks = () {
    final random = Random(7);
    return [
      for (var i = 0; i < 60; i++)
        () {
          final a = random.nextDouble() * 2 * pi;
          return (
            cos(a),
            sin(a),
            .25 + random.nextDouble() * .55,
            2.0 + random.nextDouble() * 3.0,
          );
        }(),
    ];
  }();

  final _mesh = StageMesh();

  /// The light of radius one per look; there are only as many as rarities.
  static final _lights = <int, ui.Vertices>{};

  ui.Vertices _light() =>
      _lights[Object.hash(jackpot, Object.hashAll(colors))] ??= () {
        final mesh = StageMesh()
          ..oval(Offset.zero, 1, 1, [
            (0, colors.first.withValues(alpha: jackpot ? .36 : .42)),
            (.5, colors.first.withValues(alpha: jackpot ? .16 : .18)),
            (1, colors.first.withValues(alpha: 0)),
          ], sides: 48);
        // More rays, but each of them dimmer: white text stands on them.
        final rays = jackpot ? 18 : 10;
        final bright = jackpot ? .2 : .3, middle = jackpot ? .16 : .24;
        for (var i = 0; i < rays; i++) {
          final a = i * 2 * pi / rays;
          final color = colors[i % colors.length];
          final clear = color.withValues(alpha: 0);
          Offset at(double turn, double r) => Offset.fromDirection(a + turn, r);
          // Brightest along its middle, gone at its sides and its end.
          for (final side in const [-.1, .1]) {
            mesh.quad(
              Offset.zero,
              color.withValues(alpha: bright),
              at(0, .55),
              color.withValues(alpha: middle),
              at(side * .5, 1),
              clear,
              at(side, .55),
              clear,
            );
            mesh.quad(
              at(0, .55),
              color.withValues(alpha: middle),
              at(0, 1),
              clear,
              at(side * .5, 1),
              clear,
              at(side * .5, 1),
              clear,
            );
          }
        }
        return mesh.build();
      }();

  @override
  void paint(Canvas canvas, Size size) {
    final p = pop.value;
    final c = center.alongSize(size);
    final r =
        size.longestSide * (jackpot ? .75 : .55) * Curves.easeOut.transform(p);
    if (r <= 0) return;
    canvas
      ..save()
      ..translate(c.dx, c.dy)
      ..rotate(turnCurve.transform(turn.value) * 2 * pi)
      ..scale(r)
      ..drawVertices(_light(), BlendMode.dst, _paint)
      ..restore();
    if (!jackpot || p >= 1) return;
    // Sparks fly out once, fall and go out.
    final shortest = size.shortestSide;
    final dropY = 120 * p * p;
    final alpha = 1 - p * p;
    final color = colors.first.withValues(alpha: alpha);
    final white = Colors.white.withValues(alpha: alpha);
    for (var i = 0; i < _sparks.length; i++) {
      final (ca, sa, speed, radius) = _sparks[i];
      final d = shortest * speed * p;
      _mesh.disc(
        c + Offset(ca * d, sa * d + dropY),
        radius * (1 - p * .6),
        i.isEven ? color : white,
        sides: 8,
      );
    }
    _mesh.draw(canvas);
  }

  @override
  bool shouldRepaint(CrateGlowPainter old) =>
      !listEquals(old.colors, colors) ||
      old.jackpot != jackpot ||
      old.center != center;
}

class _RunOut extends Curve {
  const _RunOut();

  @override
  double transformInternal(double t) {
    if (t <= .6) return t * 1.25;
    final left = (1 - t) / .4;
    return 1 - .25 * left * left;
  }
}

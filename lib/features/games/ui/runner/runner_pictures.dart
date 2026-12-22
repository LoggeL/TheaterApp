import 'dart:math';

import 'package:flutter/material.dart';

import '../../domain/stage_runner.dart';
import '../stage_runner_art.dart';
import 'runner_glyphs.dart';
import 'runner_paints.dart';

/// Each sprite comes from the atlas of its layer in the worn costume (see
/// [RunnerArt.imageOf]), with that layer's paint.
void drawRunnerSprite(
  Canvas canvas,
  RunnerArt art,
  RunnerSprite sprite,
  Rect dst,
) => canvas.drawImageRect(
  art.imageOf(sprite),
  sprite.rect,
  dst,
  art.paintOf(sprite),
);

/// [sprite] centred in [size], as large as it fits.
Rect _fit(RunnerSprite sprite, Size size) {
  final scale = min(size.width / sprite.width, size.height / sprite.height);
  return Rect.fromCenter(
    center: size.center(Offset.zero),
    width: sprite.width * scale,
    height: sprite.height * scale,
  );
}

/// One picture of the worn costume, as large as it fits.
class RunnerSpritePainter extends CustomPainter {
  RunnerSpritePainter(this.art, this.sprite);
  final RunnerArt art;
  final RunnerSprite sprite;
  @override
  void paint(Canvas canvas, Size size) =>
      drawRunnerSprite(canvas, art, sprite, _fit(sprite, size));

  @override
  bool shouldRepaint(RunnerSpritePainter old) =>
      old.art != art || old.sprite != sprite;
}

/// A pickup (or the planks for metres) on its dark tile, for the rules.
class RunnerLegendPainter extends CustomPainter {
  RunnerLegendPainter(this.kind, this.art);
  final PickupKind? kind;
  final RunnerArt? art;
  final _glyphs = RunnerGlyphs();
  @override
  void paint(Canvas canvas, Size size) {
    _glyphs.stage(size.width);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Offset.zero & size,
        Radius.circular(size.width * .3),
      ),
      fillPaint(RunnerColors.stageDark),
    );
    final c = size.center(Offset.zero);
    final kind = this.kind, art = this.art;
    if (kind != null && art != null) {
      final sprite = RunnerSprite.of(kind);
      drawRunnerSprite(
        canvas,
        art,
        sprite,
        _fit(sprite, size * .8).shift(c * .2),
      );
    } else if (kind != null) {
      paintCentered(canvas, _glyphs.icon(kind, size.width * .7), c);
    } else {
      // Two floor planks for "metres".
      final y = size.height * .62;
      canvas.drawLine(
        Offset(size.width * .2, y),
        Offset(size.width * .8, y),
        strokePaint(RunnerColors.wood, 3),
      );
      canvas.drawLine(
        Offset(size.width * .35, y - 7),
        Offset(size.width * .65, y - 7),
        strokePaint(RunnerColors.wood, 3),
      );
    }
  }

  @override
  bool shouldRepaint(RunnerLegendPainter old) =>
      old.kind != kind || old.art != art;
}

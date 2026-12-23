part of 'runner_painter.dart';

final _beamArgb = RunnerColors.beam.withValues(alpha: .07).toARGB32();
const _sandbagShadowArgb = 0x8007090A;
const _sandbagWarnShadowArgb = 0x66E96131;
const _drumDustArgb = 0x55D9CBB0;
const _goldArgb = 0xFFD9A441;
const _ropeArgb = 0xFFBDB29C;
const _flyLineEdgeArgb = 0xFF4A3F33;

/// The folds of the velvet in a costume's colour, mixed once.
int _foldOf(Color color) {
  if (color != _foldedColor) {
    _foldedColor = color;
    _foldedArgb = Color.lerp(color, const Color(0xFF000000), .34)!.toARGB32();
  }
  return _foldedArgb;
}

Color? _foldedColor;
int _foldedArgb = 0;

/// The web's pass: obstacles, pickups and the figure in as few draw calls as
/// possible.
extension _BatchedStage on StageRunnerPainter {
  /// Web-batched obstacle, pickup and runner pass:
  /// 1. Background vectors (shadows, lamp beams, drum dust, velvet borders,
  ///    ropes/fly lines) batched into [_discBatch] so no mid-run Circle/Oval
  ///    shaders compile.
  /// 2. Same-atlas obstacle sprites, pickup sprites and (when no trail/shine
  ///    separates them) the runner sprite batched into `drawRawAtlas`.
  void _paintBatchedStage(
    Canvas canvas,
    StageRunner g,
    RunnerFx f,
    RunnerArt a,
    double s,
    double w,
    double floorY,
    double course,
    bool reduced,
  ) {
    final obstacles = g.obstacles;
    final obsLen = obstacles.length;
    final margin = s * .1;

    // Pass 1: obstacle background vectors (shadows, beams, dust, ropes, borders).
    for (var i = 0; i < obsLen; i++) {
      final o = obstacles[i];
      final left = o.left * s - course;
      final right = o.right * s - course;
      if (right < -margin || left > w + margin) continue;
      final top = o.top * s, bottom = o.bottom * s;
      final width = right - left;
      final centerX = (left + right) * .5;
      switch (o.kind) {
        case ObstacleKind.sandbag:
          final waiting = _sandbagTelegraphing(g, o);
          final falling = o.falling && o.bottom < StageRunner.floor - .01;
          if (waiting || falling) {
            final progress = falling
                ? ((o.bottom - StageRunner.ceiling) /
                          (StageRunner.floor - StageRunner.ceiling))
                      .clamp(0.0, 1.0)
                : 0.35;
            _discBatch.addOval(
              canvas,
              centerX,
              floorY + s * .006,
              width * (.7 + .65 * progress) * .5,
              s * (.014 + .014 * progress) * .5,
              waiting ? _sandbagWarnShadowArgb : _sandbagShadowArgb,
            );
          }
          final bagW = width * 1.25;
          final bagH =
              bagW * RunnerSprite.sandbag.height / RunnerSprite.sandbag.width;
          final bagTop = bottom - bagH;
          _discBatch.addRect(
            canvas,
            centerX - .75,
            0,
            centerX + .75,
            bagTop + bagH * .1,
            _ropeArgb,
          );
        case ObstacleKind.lamp:
          final lampW = width * 1.05;
          final lampH =
              lampW * RunnerSprite.lamp.height / RunnerSprite.lamp.width;
          final bodyTop = bottom - lampH;
          final lensY = bottom - lampH * .06;
          _discBatch
            ..addQuad(
              canvas,
              centerX - lampW * .3,
              lensY,
              centerX + lampW * .3,
              lensY,
              centerX + lampW * .9,
              floorY,
              centerX - lampW * .9,
              floorY,
              _beamArgb,
            )
            ..addRect(
              canvas,
              centerX - .75,
              0,
              centerX + .75,
              bodyTop,
              _ropeArgb,
            );
        case ObstacleKind.truss:
          final bar = a.ownTruss
              ? RunnerSprite.trussAssembly
              : RunnerSprite.truss;
          final barH = width * bar.height / bar.width;
          var suspensionY = bottom;
          if (!a.ownTruss) {
            final lampW = width * .19;
            final lampH =
                lampW * RunnerSprite.lamp.height / RunnerSprite.lamp.width;
            suspensionY = bottom - lampH - barH * .5;
            final lensY = bottom - lampH * .06;
            for (var k = 0; k < 4; k++) {
              final lx = left + lampW * .5 + k * (width - lampW) / 3;
              _discBatch.addQuad(
                canvas,
                lx - lampW * .3,
                lensY,
                lx + lampW * .3,
                lensY,
                lx + lampW * .9,
                floorY,
                lx - lampW * .9,
                floorY,
                _beamArgb,
              );
            }
          }
          final leftRope = left + s * .012, rightRope = right - s * .012;
          _discBatch
            ..addRect(
              canvas,
              leftRope - .75,
              0,
              leftRope + .75,
              suspensionY,
              _ropeArgb,
            )
            ..addRect(
              canvas,
              rightRope - .75,
              0,
              rightRope + .75,
              suspensionY,
              _ropeArgb,
            );
        case ObstacleKind.drum:
          if (o.falling) {
            final baseY = bottom - s * .012;
            _discBatch
              ..addCircle(
                canvas,
                right + s * .022,
                baseY - s * .004,
                s * .012,
                _drumDustArgb,
              )
              ..addCircle(
                canvas,
                right + s * .048,
                baseY - s * .009,
                s * .009,
                _drumDustArgb,
              )
              ..addCircle(
                canvas,
                right + s * .072,
                baseY - s * .005,
                s * .006,
                _drumDustArgb,
              );
          }
        case ObstacleKind.drop:
          final frameH =
              width * RunnerSprite.drop.height / RunnerSprite.drop.width;
          final frameTop = bottom - frameH;
          final inset = width * .18;
          final lineBottom = frameTop + frameH * .04;
          final lx = left + inset, rx = right - inset;
          _discBatch
            ..addRect(canvas, lx - 4, 0, lx + 4, lineBottom, _flyLineEdgeArgb)
            ..addRect(canvas, lx - 2.5, 0, lx + 2.5, lineBottom, _ropeArgb)
            ..addRect(canvas, rx - 4, 0, rx + 4, lineBottom, _flyLineEdgeArgb)
            ..addRect(canvas, rx - 2.5, 0, rx + 2.5, lineBottom, _ropeArgb);
        case ObstacleKind.border when !a.ownScenery:
          _velvetPieceBatched(
            canvas,
            Rect.fromLTRB(left, top, right, bottom),
            s,
            a.border,
          );
        default:
      }
    }
    _discBatch.flush(canvas);

    // Pass 2: all obstacle sprites + all pickup sprites batched via drawRawAtlas.
    for (var i = 0; i < obsLen; i++) {
      final o = obstacles[i];
      final left = o.left * s - course;
      final right = o.right * s - course;
      if (right < -margin || left > w + margin) continue;
      final rect = Rect.fromLTRB(left, o.top * s, right, o.bottom * s);
      _obstacleSpritesBatched(canvas, a, o, rect, s);
    }

    final pickups = g.pickups;
    final glyph = s * .075, pickupH = s * .085;
    final pickupImg = a.pickupAtlas;
    final pickupPaint = RunnerArt.pickupPaint;
    for (var i = 0, len = pickups.length; i < len; i++) {
      final p = pickups[i];
      if (p.taken) continue;
      final x = p.x * s - course;
      if (x < -glyph || x > w + glyph) continue;
      final y = reduced
          ? p.y * s
          : p.y * s + sin(g.time * 4 + p.x * 7) * s * .008;
      final sprite = RunnerSprite.of(p.kind);
      final scale = pickupH / max(sprite.width, sprite.height);
      final pw = sprite.width * scale, ph = sprite.height * scale;
      _spriteBatch.addRect(
        canvas,
        pickupImg,
        sprite.rect,
        Rect.fromLTWH(x - pw * .5, y - ph * .5, pw, ph),
        pickupPaint,
      );
    }
    _spriteBatch.flush(canvas);

    if (!reduced) trail().paint(canvas, s, a.effect);
    _runner(canvas, g, f, a, s, reduced, batched: true);
  }

  /// Like [_velvetPiece], but pushes the velvet panels, gold trim and 4 gold
  /// tassels into [_discBatch] so borders compile zero Circle shaders and add
  /// zero extra draw calls.
  void _velvetPieceBatched(Canvas canvas, Rect rect, double s, [Color? color]) {
    final baseArgb = color == null ? RunnerColors.velvetArgb : color.toARGB32();
    final foldArgb = color == null
        ? RunnerColors.velvetDarkArgb
        : _foldOf(color);
    final fold = rect.width / 5;
    _discBatch
      ..addRect(canvas, rect.left, rect.top, rect.right, rect.bottom, baseArgb)
      ..addRect(
        canvas,
        rect.left + fold,
        rect.top,
        rect.left + fold * 1.7,
        rect.bottom,
        foldArgb,
      )
      ..addRect(
        canvas,
        rect.left + fold * 3,
        rect.top,
        rect.left + fold * 3.7,
        rect.bottom,
        foldArgb,
      )
      ..addRect(
        canvas,
        rect.left,
        rect.bottom - s * .014,
        rect.right,
        rect.bottom,
        _goldArgb,
      );
    final ty = rect.bottom + s * .006, tr = s * .006;
    for (var i = 0; i < 4; i++) {
      _discBatch.addCircle(
        canvas,
        rect.left + rect.width * (i + .5) / 4,
        ty,
        tr,
        _goldArgb,
      );
    }
  }

  void _addSprite(Canvas canvas, RunnerArt a, RunnerSprite sprite, Rect dst) =>
      _spriteBatch.addRect(
        canvas,
        a.imageOf(sprite),
        sprite.rect,
        dst,
        a.paintOf(sprite),
      );

  void _obstacleSpritesBatched(
    Canvas canvas,
    RunnerArt a,
    Obstacle o,
    Rect rect,
    double s,
  ) {
    switch (o.kind) {
      case ObstacleKind.crate when a.ownScenery && o.tall:
        _addSprite(canvas, a, RunnerSprite.twoCrates, rect);
      case ObstacleKind.crate when a.ownScenery:
        final width = rect.width * 1.12;
        _addSprite(
          canvas,
          a,
          RunnerSprite.crate,
          Rect.fromLTRB(
            rect.center.dx - width / 2,
            rect.top,
            rect.center.dx + width / 2,
            rect.bottom,
          ),
        );
      case ObstacleKind.crate when a.ownTallCrate && o.tall:
        _addSprite(canvas, a, RunnerSprite.tallCrate, rect);
      case ObstacleKind.crate when a.ownTallCrate:
        _spriteBatch.addRect(
          canvas,
          a.atlas,
          RunnerSprite.crate.rect,
          rect,
          a.obstaclePaint,
        );
      case ObstacleKind.crate when a.ownPile && o.tall:
        _addSprite(canvas, a, RunnerSprite.pile, rect);
      case ObstacleKind.crate:
        if (o.tall) {
          final half = rect.height / 2;
          _addSprite(
            canvas,
            a,
            RunnerSprite.crate,
            rect.topLeft & Size(rect.width, half),
          );
          _addSprite(
            canvas,
            a,
            RunnerSprite.crate,
            Rect.fromLTWH(rect.left, rect.top + half, rect.width, half),
          );
        } else {
          _addSprite(canvas, a, RunnerSprite.crate, rect);
        }
      case ObstacleKind.flat when a.ownScenery && o.gap:
        final width = rect.width * _guillotineWidth;
        final left = rect.center.dx - width / 2;
        _addSprite(
          canvas,
          a,
          RunnerSprite.guillotine,
          Rect.fromLTRB(left, rect.top, left + width, rect.bottom),
        );
        final block = RunnerSprite.guillotineBlock;
        final height = width * block.height / block.width;
        final shown = min(1.0, rect.height / height);
        _spriteBatch.addRect(
          canvas,
          a.imageOf(block),
          Rect.fromLTWH(block.x, block.y, block.width, block.height * shown),
          Rect.fromLTWH(left, rect.top, width, height * shown),
          a.paintOf(block),
        );
      case ObstacleKind.flat when a.ownScenery:
        _shelvesBatched(canvas, a, rect);
      case ObstacleKind.flat:
        _flatBatched(canvas, a, rect);
      case ObstacleKind.border when a.ownScenery:
        final gap = (o.anchor - o.bottom) * s;
        final width = rect.width * _guillotineWidth;
        final left = rect.center.dx - width / 2;
        final cell = RunnerSprite.guillotine;
        final blade = RunnerSprite.guillotineBlade;
        final height = width * blade.height / blade.width;
        final back = rect.bottom - height * .75;
        const upright = RunnerSprite.guillotineUpright;
        if (back > rect.top) {
          _addSprite(
            canvas,
            a,
            cell,
            Rect.fromLTRB(left, rect.top, left + width, back),
          );
          if (a.border != null) {
            _spriteBatch.flush(canvas);
            _velvetPieceBatched(
              canvas,
              Rect.fromLTRB(
                left + width * upright,
                rect.top,
                left + width * (1 - upright),
                back,
              ),
              s,
              a.border,
            );
            _discBatch.flush(canvas);
          }
        }
        const sides = [0.0, 1 - upright];
        final cellImg = a.imageOf(cell), cellPaint = a.paintOf(cell);
        final dstTop = max(rect.top, back),
            dstBottom = rect.bottom + max(0.0, gap);
        for (final side in sides) {
          _spriteBatch.addRect(
            canvas,
            cellImg,
            Rect.fromLTWH(
              cell.x + cell.width * side,
              cell.y,
              cell.width * upright,
              cell.height,
            ),
            Rect.fromLTRB(
              left + width * side,
              dstTop,
              left + width * (side + upright),
              dstBottom,
            ),
            cellPaint,
          );
        }
        _addSprite(
          canvas,
          a,
          blade,
          Rect.fromLTWH(left, rect.bottom - height, width, height),
        );
      case ObstacleKind.border:
        break;
      case ObstacleKind.lamp:
        final width = rect.width * 1.05;
        final height =
            width * RunnerSprite.lamp.height / RunnerSprite.lamp.width;
        _addSprite(
          canvas,
          a,
          RunnerSprite.lamp,
          Rect.fromLTWH(
            rect.center.dx - width / 2,
            rect.bottom - height,
            width,
            height,
          ),
        );
      case ObstacleKind.sandbag:
        final sprite = RunnerSprite.sandbag;
        final width = rect.width * 1.25;
        final height = width * sprite.height / sprite.width;
        _addSprite(
          canvas,
          a,
          sprite,
          Rect.fromLTWH(
            rect.center.dx - width / 2,
            rect.bottom - height,
            width,
            height,
          ),
        );
      case ObstacleKind.drum:
        final r = rect.width * .56;
        final center = Offset(rect.center.dx, rect.bottom - r);
        _spriteBatch.addRotated(
          canvas,
          a.imageOf(RunnerSprite.drum),
          RunnerSprite.drum.rect,
          center,
          (2 * r) / RunnerSprite.drum.width,
          o.left * s / r,
          a.paintOf(RunnerSprite.drum),
        );
      case ObstacleKind.pile when a.ownPile || a.ownScenery:
        if (o.bottom >= StageRunner.floor) {
          _addSprite(
            canvas,
            a,
            a.ownScenery ? RunnerSprite.threeCrates : RunnerSprite.pile,
            Rect.fromLTRB(
              rect.left,
              rect.top - rect.height,
              rect.right,
              rect.bottom,
            ),
          );
        }
      case ObstacleKind.pile:
        final count = max(1, (rect.width / rect.height).round());
        final width = rect.width / count;
        for (var i = 0; i < count; i++) {
          _addSprite(
            canvas,
            a,
            RunnerSprite.crate,
            Rect.fromLTWH(rect.left + i * width, rect.top, width, rect.height),
          );
        }
      case ObstacleKind.truss:
        final bar = a.ownTruss
            ? RunnerSprite.trussAssembly
            : RunnerSprite.truss;
        final barHeight = rect.width * bar.height / bar.width;
        var barTop = rect.bottom - barHeight;
        if (!a.ownTruss) {
          final lampWidth = rect.width * .19;
          final lampHeight =
              lampWidth * RunnerSprite.lamp.height / RunnerSprite.lamp.width;
          barTop = rect.bottom - lampHeight - barHeight * .5;
          for (var i = 0; i < 4; i++) {
            final x =
                rect.left + lampWidth / 2 + i * (rect.width - lampWidth) / 3;
            _addSprite(
              canvas,
              a,
              RunnerSprite.lamp,
              Rect.fromLTWH(
                x - lampWidth / 2,
                rect.bottom - lampHeight,
                lampWidth,
                lampHeight,
              ),
            );
          }
        }
        _addSprite(
          canvas,
          a,
          bar,
          Rect.fromLTWH(rect.left, barTop, rect.width, barHeight),
        );
      case ObstacleKind.drop:
        final sprite = RunnerSprite.drop;
        final height = rect.width * sprite.height / sprite.width;
        _addSprite(
          canvas,
          a,
          sprite,
          Rect.fromLTWH(rect.left, rect.bottom - height, rect.width, height),
        );
    }
  }

  void _flatBatched(Canvas canvas, RunnerArt a, Rect rect) {
    final sprite = RunnerSprite.flat, src = sprite.rect;
    final width = rect.width * 1.35, scale = width / sprite.width;
    final left = rect.center.dx - width / 2;
    const topCap = 36.0, footCap = 64.0;
    final top = topCap * scale, foot = footCap * scale;
    final image = a.imageOf(sprite), paint = a.paintOf(sprite);
    if (rect.height <= top + foot) {
      _spriteBatch.addRect(
        canvas,
        image,
        src,
        Rect.fromLTWH(left, rect.top, width, rect.height),
        paint,
      );
      return;
    }
    _spriteBatch
      ..addRect(
        canvas,
        image,
        Rect.fromLTRB(src.left, src.top, src.right, src.top + topCap),
        Rect.fromLTRB(left, rect.top, left + width, rect.top + top),
        paint,
      )
      ..addRect(
        canvas,
        image,
        Rect.fromLTRB(
          src.left,
          src.top + topCap,
          src.right,
          src.top + sprite.height - footCap,
        ),
        Rect.fromLTRB(left, rect.top + top, left + width, rect.bottom - foot),
        paint,
      )
      ..addRect(
        canvas,
        image,
        Rect.fromLTRB(
          src.left,
          src.top + sprite.height - footCap,
          src.right,
          src.bottom,
        ),
        Rect.fromLTRB(left, rect.bottom - foot, left + width, rect.bottom),
        paint,
      );
  }

  void _shelvesBatched(Canvas canvas, RunnerArt a, Rect rect) {
    final sprite = RunnerSprite.flat, src = sprite.rect;
    final width = rect.width * 1.35;
    final scale = width / sprite.width * RunnerSprite.shelfStretch;
    final left = rect.center.dx - width / 2;
    const rows = RunnerSprite.shelves, rowHeight = RunnerSprite.shelfHeight;
    const topCap = RunnerSprite.shelfTop, footCap = RunnerSprite.shelfFoot;
    final top = topCap * scale, foot = footCap * scale;
    final image = a.imageOf(sprite), paint = a.paintOf(sprite);
    final middle = rect.height - top - foot;
    if (middle <= 0) {
      _spriteBatch.addRect(
        canvas,
        image,
        src,
        Rect.fromLTRB(left, rect.top, left + width, rect.bottom),
        paint,
      );
      return;
    }
    final count = max(1, (middle / (rowHeight * scale)).round());
    final row = middle / count;
    _spriteBatch.addRect(
      canvas,
      image,
      Rect.fromLTRB(src.left, src.top, src.right, src.top + topCap),
      Rect.fromLTRB(left, rect.top, left + width, rect.top + top),
      paint,
    );
    for (var i = 0; i < count; i++) {
      final from = topCap + (i % rows) * rowHeight;
      final y = rect.top + top + i * row;
      _spriteBatch.addRect(
        canvas,
        image,
        Rect.fromLTRB(
          src.left,
          src.top + from,
          src.right,
          src.top + from + rowHeight,
        ),
        Rect.fromLTRB(left, y, left + width, y + row),
        paint,
      );
    }
    _spriteBatch.addRect(
      canvas,
      image,
      Rect.fromLTRB(
        src.left,
        src.top + sprite.height - footCap,
        src.right,
        src.bottom,
      ),
      Rect.fromLTRB(left, rect.bottom - foot, left + width, rect.bottom),
      paint,
    );
  }
}

part of 'runner_painter.dart';

// The border in the colour of the worn backdrop, set when it changes.
final _borderPaint = fillPaint(RunnerColors.velvet),
    _borderFoldPaint = fillPaint(RunnerColors.velvetDark);
const _sandbagWarnFillArgb = 0xFFE96131;
final _sandbagShadowPaint = fillPaint(const Color(0x8007090A));
final _sandbagWarnShadowPaint = fillPaint(const Color(0x66E96131));
final _sandbagWarnRopePaint = strokePaint(const Color(0xFFE96131), 2.2)
  ..strokeCap = StrokeCap.round;
final _sandbagWarnFill = fillPaint(const Color(0xFFE96131));
final _drumDustPaint = fillPaint(const Color(0x55D9CBB0));

/// Whether a waiting sandbag is close enough to telegraph its drop.
bool _sandbagTelegraphing(StageRunner g, Obstacle o) =>
    !o.falling &&
    o.bottom <= StageRunner.ceiling + .01 &&
    o.left - g.runnerWorldX < g.speed * 1.4 &&
    o.left > g.runnerWorldX - StageRunner.hitHalfWidth;

void _drawSlice(
  Canvas canvas,
  ui.Image image,
  Paint paint,
  Rect src,
  double left,
  double width,
  double srcTop,
  double srcBottom,
  double dstTop,
  double dstBottom,
) => canvas.drawImageRect(
  image,
  Rect.fromLTRB(src.left, src.top + srcTop, src.right, src.top + srcBottom),
  Rect.fromLTRB(left, dstTop, left + width, dstBottom),
  paint,
);

/// How much wider than its hitbox the timber of a guillotine is, like a flat.
const _guillotineWidth = 1.35;

/// The obstacles from the pictures, one draw call each (Android and tests).
extension _Obstacles on StageRunnerPainter {
  void _obstacle(
    Canvas canvas,
    RunnerArt a,
    Obstacle o,
    Rect rect,
    double s,
    double floorY,
  ) {
    switch (o.kind) {
      case ObstacleKind.crate when a.ownScenery && o.tall:
        // Two crates' height: one tall picture over the whole hitbox.
        drawRunnerSprite(canvas, a, RunnerSprite.twoCrates, rect);
      case ObstacleKind.crate when a.ownScenery:
        // One crate: the set's picture, as wide as it needs to stay upright.
        final width = rect.width * 1.12;
        drawRunnerSprite(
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
        // One tall picture over the whole hitbox: the cell is as high as
        // the tall crates are on average, so it is never stretched much.
        drawRunnerSprite(canvas, a, RunnerSprite.tallCrate, rect);
      case ObstacleKind.crate when a.ownTallCrate:
        // The set shows its picture at one height: a low crate is the
        // game's own, not the crate cell of the set.
        canvas.drawImageRect(
          a.atlas,
          RunnerSprite.crate.rect,
          rect,
          a.obstaclePaint,
        );
      case ObstacleKind.crate when a.ownPile && o.tall:
        drawRunnerSprite(canvas, a, RunnerSprite.pile, rect);
      case ObstacleKind.crate:
        // A tall pile is two crates, so none gets stretched much.
        if (o.tall) {
          final half = rect.height / 2;
          drawRunnerSprite(
            canvas,
            a,
            RunnerSprite.crate,
            rect.topLeft & Size(rect.width, half),
          );
          drawRunnerSprite(
            canvas,
            a,
            RunnerSprite.crate,
            Rect.fromLTWH(rect.left, rect.top + half, rect.width, half),
          );
        } else {
          drawRunnerSprite(canvas, a, RunnerSprite.crate, rect);
        }
      case ObstacleKind.flat when a.ownScenery && o.gap:
        _guillotineBase(canvas, a, rect);
      case ObstacleKind.flat when a.ownScenery:
        _shelves(canvas, a, rect);
      case ObstacleKind.flat:
        _flat(canvas, a, rect);
      case ObstacleKind.border when a.ownScenery:
        _guillotineTop(canvas, a, rect, (o.anchor - o.bottom) * s, s);
      case ObstacleKind.border:
        _velvetPiece(canvas, rect, s, a.border);
      case ObstacleKind.lamp:
        final width = rect.width * 1.05;
        final body = _lamp(
          canvas,
          a,
          rect.center.dx,
          rect.bottom,
          width,
          floorY,
        );
        canvas.drawLine(
          Offset(rect.center.dx, 0),
          Offset(rect.center.dx, body.top),
          _ropePaint,
        );
      case ObstacleKind.sandbag:
        final sprite = RunnerSprite.sandbag;
        final width = rect.width * 1.25;
        final height = width * sprite.height / sprite.width;
        final bag = Rect.fromLTWH(
          rect.center.dx - width / 2,
          rect.bottom - height,
          width,
          height,
        );
        canvas.drawLine(
          Offset(rect.center.dx, 0),
          Offset(rect.center.dx, bag.top + height * .1),
          _ropePaint,
        );
        drawRunnerSprite(canvas, a, sprite, bag);
      case ObstacleKind.drum:
        if (o.falling) _drumTrail(canvas, rect, s);
        // The spokes turn with the way it rolled.
        final r = rect.width * .56;
        final center = Offset(rect.center.dx, rect.bottom - r);
        canvas
          ..save()
          ..translate(center.dx, center.dy)
          ..rotate(o.left * s / r);
        drawRunnerSprite(
          canvas,
          a,
          RunnerSprite.drum,
          Rect.fromCircle(center: Offset.zero, radius: r),
        );
        canvas.restore();
      case ObstacleKind.pile when a.ownPile || a.ownScenery:
        // One picture over both parts, drawn with the lower one (the upper
        // one is as high and stands on it); the hitboxes stay the same.
        if (o.bottom >= StageRunner.floor) {
          drawRunnerSprite(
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
        // The lower part holds two crates side by side, the top one.
        final count = max(1, (rect.width / rect.height).round());
        final width = rect.width / count;
        for (var i = 0; i < count; i++) {
          drawRunnerSprite(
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
        var suspensionY = rect.bottom;
        if (!a.ownTruss) {
          // Four lamps under a plain truss, the outer ones flush with its ends.
          final lampWidth = rect.width * .19;
          final lampHeight =
              lampWidth * RunnerSprite.lamp.height / RunnerSprite.lamp.width;
          barTop = rect.bottom - lampHeight - barHeight * .5;
          suspensionY = barTop;
          for (var i = 0; i < 4; i++) {
            final x =
                rect.left + lampWidth / 2 + i * (rect.width - lampWidth) / 3;
            _lamp(canvas, a, x, rect.bottom, lampWidth, floorY);
          }
        }
        final leftRope = rect.left + s * .012,
            rightRope = rect.right - s * .012;
        canvas
          ..drawLine(
            Offset(leftRope, 0),
            Offset(leftRope, suspensionY),
            _ropePaint,
          )
          ..drawLine(
            Offset(rightRope, 0),
            Offset(rightRope, suspensionY),
            _ropePaint,
          );
        drawRunnerSprite(
          canvas,
          a,
          bar,
          Rect.fromLTWH(rect.left, barTop, rect.width, barHeight),
        );
      case ObstacleKind.drop:
        final sprite = RunnerSprite.drop;
        final height = rect.width * sprite.height / sprite.width;
        final frame = Rect.fromLTWH(
          rect.left,
          rect.bottom - height,
          rect.width,
          height,
        );
        // Heavy fly lines all the way up to the loft, like [_plainObstacle],
        // so the solid hitbox column above the painted frame is unmistakable.
        final inset = rect.width * .18;
        final lineBottom = frame.top + height * .04;
        final leftX = frame.left + inset, rightX = frame.right - inset;
        canvas
          ..drawLine(Offset(leftX, 0), Offset(leftX, lineBottom), _flyLineEdge)
          ..drawLine(Offset(leftX, 0), Offset(leftX, lineBottom), _flyLinePaint)
          ..drawLine(
            Offset(rightX, 0),
            Offset(rightX, lineBottom),
            _flyLineEdge,
          )
          ..drawLine(
            Offset(rightX, 0),
            Offset(rightX, lineBottom),
            _flyLinePaint,
          );
        drawRunnerSprite(canvas, a, sprite, frame);
    }
  }

  /// Floor target shadow under an impending or falling sandbag.
  void _sandbagShadow(
    Canvas canvas,
    StageRunner g,
    Obstacle o,
    Rect rect,
    double s,
    double floorY,
  ) {
    final waiting = _sandbagTelegraphing(g, o);
    final falling = o.falling && o.bottom < StageRunner.floor - .01;
    if (!waiting && !falling) return;
    final progress = falling
        ? ((o.bottom - StageRunner.ceiling) /
                  (StageRunner.floor - StageRunner.ceiling))
              .clamp(0.0, 1.0)
        : 0.35;
    final width = rect.width * (.7 + .65 * progress);
    final height = s * (.014 + .014 * progress);
    final oval = Rect.fromCenter(
      center: Offset(rect.center.dx, floorY + s * .006),
      width: width,
      height: height,
    );
    canvas.drawOval(
      oval,
      waiting ? _sandbagWarnShadowPaint : _sandbagShadowPaint,
    );
  }

  /// Wobbling warning rope and marker below the opaque valance just before a
  /// sandbag drops (drawn after [_bannerAndValance] so the valance never hides
  /// it).
  void _sandbagWarnings(
    Canvas canvas,
    StageRunner g,
    double s,
    double w,
    double course,
    bool reduced,
  ) {
    final obstacles = g.obstacles;
    for (var i = 0, len = obstacles.length; i < len; i++) {
      final o = obstacles[i];
      if (o.kind != ObstacleKind.sandbag || !_sandbagTelegraphing(g, o)) {
        continue;
      }
      final cx = (o.left + o.width / 2) * s - course;
      if (cx < -s * .1 || cx > w + s * .1) continue;
      final wobble = reduced ? 0.0 : sin(g.time * 42 + o.left * 17) * s * .006;
      final startY = s * StageRunner.ceiling * .9;
      final endY = s * (StageRunner.ceiling + .055);
      canvas.drawLine(
        Offset(cx, startY),
        Offset(cx + wobble, endY),
        _sandbagWarnRopePaint,
      );
      // Small downward pointer at the rope end below the valance.
      final tipX = cx + wobble;
      final r = s * .014;
      if (_decoration.rasterize) {
        _discBatch.addTriangle(
          canvas,
          tipX - r,
          endY - r * .3,
          tipX + r,
          endY - r * .3,
          tipX,
          endY + r * 1.1,
          _sandbagWarnFillArgb,
        );
      } else {
        _path
          ..reset()
          ..moveTo(tipX - r, endY - r * .3)
          ..lineTo(tipX + r, endY - r * .3)
          ..lineTo(tipX, endY + r * 1.1)
          ..close();
        canvas.drawPath(_path, _sandbagWarnFill);
      }
    }
    if (_decoration.rasterize) _discBatch.flush(canvas);
  }

  /// Subtle dust puffs trailing right of a rolling drum.
  void _drumTrail(Canvas canvas, Rect rect, double s) {
    final baseY = rect.bottom - s * .012;
    final baseX = rect.right;
    canvas.drawCircle(
      Offset(baseX + s * .022, baseY - s * .004),
      s * .012,
      _drumDustPaint,
    );
    canvas.drawCircle(
      Offset(baseX + s * .048, baseY - s * .009),
      s * .009,
      _drumDustPaint,
    );
    canvas.drawCircle(
      Offset(baseX + s * .072, baseY - s * .005),
      s * .006,
      _drumDustPaint,
    );
  }

  /// A stage light hanging with its lens at [bottom], with its beam down to
  /// the floor; returns where the lamp is.
  Rect _lamp(
    Canvas canvas,
    RunnerArt a,
    double centerX,
    double bottom,
    double width,
    double floorY,
  ) {
    final sprite = RunnerSprite.lamp;
    final height = width * sprite.height / sprite.width;
    final body = Rect.fromLTWH(
      centerX - width / 2,
      bottom - height,
      width,
      height,
    );
    // The beam from the lens down to the floor.
    final lens = Offset(body.center.dx, body.bottom - height * .06);
    _path
      ..reset()
      ..moveTo(lens.dx - width * .3, lens.dy)
      ..lineTo(lens.dx + width * .3, lens.dy)
      ..lineTo(lens.dx + width * .9, floorY)
      ..lineTo(lens.dx - width * .9, floorY)
      ..close();
    canvas.drawPath(_path, _beamPaint);
    drawRunnerSprite(canvas, a, sprite, body);
    return body;
  }

  /// A painted flat in three slices: frame top and feet keep their shape,
  /// only the canvas in between stretches.
  void _flat(Canvas canvas, RunnerArt a, Rect rect) {
    final sprite = RunnerSprite.flat, src = sprite.rect;
    final width = rect.width * 1.35, scale = width / sprite.width;
    final left = rect.center.dx - width / 2;
    const topCap = 36.0, footCap = 64.0;
    final top = topCap * scale, foot = footCap * scale;
    if (rect.height <= top + foot) {
      drawRunnerSprite(
        canvas,
        a,
        sprite,
        Rect.fromLTWH(left, rect.top, width, rect.height),
      );
      return;
    }
    final image = a.imageOf(sprite), paint = a.paintOf(sprite);
    _drawSlice(
      canvas,
      image,
      paint,
      src,
      left,
      width,
      0,
      topCap,
      rect.top,
      rect.top + top,
    );
    _drawSlice(
      canvas,
      image,
      paint,
      src,
      left,
      width,
      topCap,
      sprite.height - footCap,
      rect.top + top,
      rect.bottom - foot,
    );
    _drawSlice(
      canvas,
      image,
      paint,
      src,
      left,
      width,
      sprite.height - footCap,
      sprite.height,
      rect.bottom - foot,
      rect.bottom,
    );
  }

  /// A set's flat as a bookcase: its top and foot keep their shape, and
  /// between them are as many whole shelves as fit, so that no book gets
  /// stretched much at any height.
  void _shelves(Canvas canvas, RunnerArt a, Rect rect) {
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
      _drawSlice(
        canvas,
        image,
        paint,
        src,
        left,
        width,
        0,
        sprite.height,
        rect.top,
        rect.bottom,
      );
      return;
    }
    final count = max(1, (middle / (rowHeight * scale)).round());
    final row = middle / count;
    _drawSlice(
      canvas,
      image,
      paint,
      src,
      left,
      width,
      0,
      topCap,
      rect.top,
      rect.top + top,
    );
    for (var i = 0; i < count; i++) {
      final from = topCap + (i % rows) * rowHeight;
      final y = rect.top + top + i * row;
      _drawSlice(
        canvas,
        image,
        paint,
        src,
        left,
        width,
        from,
        from + rowHeight,
        y,
        y + row,
      );
    }
    _drawSlice(
      canvas,
      image,
      paint,
      src,
      left,
      width,
      sprite.height - footCap,
      sprite.height,
      rect.bottom - foot,
      rect.bottom,
    );
  }

  /// The upper part of a guillotine, where a border is: its timber up to the
  /// fly loft and only as far as the back of the blade, so that the blade's
  /// slant shows; the uprights on past it over the [gap] below; and at the
  /// lower edge the blade, the same size at any height of the gap.
  void _guillotineTop(
    Canvas canvas,
    RunnerArt a,
    Rect rect,
    double gap,
    double s,
  ) {
    final width = rect.width * _guillotineWidth;
    final left = rect.center.dx - width / 2;
    final cell = RunnerSprite.guillotine;
    final blade = RunnerSprite.guillotineBlade;
    final height = width * blade.height / blade.width;
    final back = rect.bottom - height * .75;
    const upright = RunnerSprite.guillotineUpright;
    if (back > rect.top) {
      drawRunnerSprite(
        canvas,
        a,
        cell,
        Rect.fromLTRB(left, rect.top, left + width, back),
      );
      // The backdrop's border hangs above the blade, between the timber
      // uprights. The blade is drawn last, over the fringe.
      if (a.border != null) {
        _velvetPiece(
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
      }
    }
    const sides = [0.0, 1 - upright];
    final cellImg = a.imageOf(cell), cellPaint = a.paintOf(cell);
    final dstTop = max(rect.top, back), dstBottom = rect.bottom + max(0.0, gap);
    for (final side in sides) {
      canvas.drawImageRect(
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
    drawRunnerSprite(
      canvas,
      a,
      blade,
      Rect.fromLTWH(left, rect.bottom - height, width, height),
    );
  }

  /// The lower part of a guillotine, where the flat below a border is: its
  /// timber down to the floor, and at its upper edge the block, which stays
  /// the same size; on a flat lower than the block, its lower part is cut.
  void _guillotineBase(Canvas canvas, RunnerArt a, Rect rect) {
    final width = rect.width * _guillotineWidth;
    final left = rect.center.dx - width / 2;
    drawRunnerSprite(
      canvas,
      a,
      RunnerSprite.guillotine,
      Rect.fromLTRB(left, rect.top, left + width, rect.bottom),
    );
    final block = RunnerSprite.guillotineBlock;
    final height = width * block.height / block.width;
    final shown = min(1.0, rect.height / height);
    canvas.drawImageRect(
      a.imageOf(block),
      Rect.fromLTWH(block.x, block.y, block.width, block.height * shown),
      Rect.fromLTWH(left, rect.top, width, height * shown),
      a.paintOf(block),
    );
  }

  /// A border (short curtain) hanging from the fly loft, with gold fringe.
  /// In [color] if the backdrop gives one (the folds a third darker),
  /// else in the theatre's red.
  void _velvetPiece(Canvas canvas, Rect rect, double s, [Color? color]) {
    if (color != null && color != _borderPaint.color) {
      _borderPaint.color = color;
      _borderFoldPaint.color = Color.lerp(color, const Color(0xFF000000), .34)!;
    }
    canvas.drawRect(rect, color == null ? RunnerPaints.velvet : _borderPaint);
    final fold = rect.width / 5;
    for (var i = 1; i < 5; i += 2) {
      canvas.drawRect(
        Rect.fromLTWH(rect.left + fold * i, rect.top, fold * .7, rect.height),
        color == null ? RunnerPaints.velvetFold : _borderFoldPaint,
      );
    }
    canvas.drawRect(
      Rect.fromLTWH(rect.left, rect.bottom - s * .014, rect.width, s * .014),
      RunnerPaints.gold,
    );
    for (var i = 0; i < 4; i++) {
      canvas.drawCircle(
        Offset(rect.left + rect.width * (i + .5) / 4, rect.bottom + s * .006),
        s * .006,
        RunnerPaints.gold,
      );
    }
  }
}

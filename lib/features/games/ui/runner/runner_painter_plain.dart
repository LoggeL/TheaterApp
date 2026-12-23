part of 'runner_painter.dart';

final _woodPaint = fillPaint(RunnerColors.wood),
    _woodLine = strokePaint(RunnerColors.woodDark, 2);
final _canvasPaint = fillPaint(RunnerColors.canvas);
final _canvasLine = strokePaint(RunnerColors.canvasEdge, 2);
final _metalPaint = fillPaint(RunnerColors.metal),
    _sackPaint = fillPaint(RunnerColors.sack);
final _lensPaint = fillPaint(RunnerColors.beam);
final _bodyPaint = fillPaint(StageTheme.onInkAccent);
final _headPaint = fillPaint(const Color(0xFFF2D3B8));
final _limbPaint = strokePaint(const Color(0xFFF2F3ED), 3)
  ..strokeCap = StrokeCap.round;

/// A plain figure around its centre, in stage heights: head, body and
/// legs, as [_plainRunner] draws them.
Path _plainFigure() {
  const h = StageRunner.runnerHeight, w = StageRunner.runnerWidth;
  return Path()
    ..addOval(
      Rect.fromCircle(center: const Offset(0, -h * .34), radius: h * .14),
    )
    ..addRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: const Offset(0, -h * .02),
          width: w * .8,
          height: h * .42,
        ),
        const Radius.circular(w * .3),
      ),
    )
    ..addRect(const Rect.fromLTRB(-w * .32, h * .15, -w * .08, h * .5))
    ..addRect(const Rect.fromLTRB(w * .08, h * .15, w * .32, h * .5));
}

/// Obstacles and figure as simple shapes, while there are no pictures.
extension _PlainStage on StageRunnerPainter {
  void _plainObstacle(
    Canvas canvas,
    Obstacle o,
    Rect rect,
    double s,
    double floorY,
  ) {
    switch (o.kind) {
      case ObstacleKind.crate:
        canvas.drawRect(rect, _woodPaint);
        canvas.drawRect(rect.deflate(1), _woodLine);
        canvas.drawLine(rect.topLeft, rect.bottomRight, _woodLine);
        canvas.drawLine(rect.topRight, rect.bottomLeft, _woodLine);
      case ObstacleKind.flat:
        canvas.drawRect(rect, _canvasPaint);
        canvas.drawRect(rect.deflate(1), _canvasLine);
      case ObstacleKind.border:
        _velvetPiece(canvas, rect, s);
      case ObstacleKind.lamp:
        final cx = rect.center.dx;
        final body = Rect.fromLTRB(
          rect.left,
          rect.bottom - s * .1,
          rect.right,
          rect.bottom,
        );
        canvas.drawLine(Offset(cx, 0), Offset(cx, body.top), _ropePaint);
        canvas.drawRect(body, _metalPaint);
        canvas.drawRect(
          Rect.fromLTRB(
            body.left + 3,
            body.bottom - 5,
            body.right - 3,
            body.bottom,
          ),
          _lensPaint,
        );
        canvas.drawRect(
          Rect.fromLTRB(body.left, body.bottom, body.right, floorY),
          _beamPaint,
        );
      case ObstacleKind.sandbag:
        final cx = rect.center.dx;
        canvas.drawLine(Offset(cx, 0), Offset(cx, rect.top), _ropePaint);
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, Radius.circular(rect.width * .3)),
          _sackPaint,
        );
        paintCentered(canvas, _glyphs.kg(rect.width), rect.center);
      case ObstacleKind.drum:
        if (o.falling) _drumTrail(canvas, rect, s);
        canvas
          ..drawCircle(rect.center, rect.width / 2, _woodPaint)
          ..drawCircle(rect.center, rect.width / 2 - 1, _woodLine)
          ..drawCircle(rect.center, rect.width * .15, _metalPaint);
      case ObstacleKind.pile:
        canvas.drawRect(rect, _woodPaint);
        canvas.drawRect(rect.deflate(1), _woodLine);
      case ObstacleKind.truss:
        final bar = Rect.fromLTRB(
          rect.left,
          rect.bottom - s * .1,
          rect.right,
          rect.bottom - s * .06,
        );
        canvas
          ..drawLine(
            Offset(bar.left + 2, 0),
            Offset(bar.left + 2, bar.top),
            _ropePaint,
          )
          ..drawLine(
            Offset(bar.right - 2, 0),
            Offset(bar.right - 2, bar.top),
            _ropePaint,
          )
          ..drawRect(bar, _metalPaint)
          ..drawRect(
            Rect.fromLTRB(rect.left, bar.bottom, rect.right, rect.bottom),
            _metalPaint,
          )
          ..drawRect(
            Rect.fromLTRB(rect.left, rect.bottom, rect.right, floorY),
            _beamPaint,
          );
      case ObstacleKind.drop:
        final frame = Rect.fromLTRB(
          rect.left,
          rect.bottom - rect.width * 1.4,
          rect.right,
          rect.bottom,
        );
        // Two heavy fly lines at the frame's edges: the whole column up to
        // the loft is solid, so it reads as one that cannot be jumped over.
        final inset = rect.width * .16;
        final leftX = frame.left + inset, rightX = frame.right - inset;
        canvas
          ..drawLine(Offset(leftX, 0), Offset(leftX, frame.top), _flyLineEdge)
          ..drawLine(Offset(leftX, 0), Offset(leftX, frame.top), _flyLinePaint)
          ..drawLine(Offset(rightX, 0), Offset(rightX, frame.top), _flyLineEdge)
          ..drawLine(
            Offset(rightX, 0),
            Offset(rightX, frame.top),
            _flyLinePaint,
          )
          ..drawRect(frame, _canvasPaint)
          ..drawRect(frame.deflate(1), _canvasLine);
    }
  }

  void _plainRunner(Canvas canvas, StageRunner g, double s) {
    final cx = StageRunner.runnerX * s, cy = g.y * s;
    final h = StageRunner.runnerHeight * s, bw = StageRunner.runnerWidth * s;
    canvas.drawLine(Offset(cx, 0), Offset(cx, cy - h * .5), _ropePaint);
    final onFloor =
        g.y >= StageRunner.floor - StageRunner.runnerHeight / 2 - .001;
    final swing = onFloor && !g.over
        ? sin(g.distance * 40) * bw * .5
        : bw * .15;
    final hip = Offset(cx, cy + h * .15);
    canvas.drawLine(hip, Offset(cx + swing, cy + h * .5), _limbPaint);
    canvas.drawLine(hip, Offset(cx - swing, cy + h * .5), _limbPaint);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(cx, cy - h * .02),
          width: bw * .8,
          height: h * .42,
        ),
        Radius.circular(bw * .3),
      ),
      _bodyPaint,
    );
    canvas.drawCircle(Offset(cx, cy - h * .34), h * .14, _headPaint);
  }
}

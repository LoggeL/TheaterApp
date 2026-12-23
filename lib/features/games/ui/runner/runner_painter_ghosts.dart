part of 'runner_painter.dart';

// Ghosts: all alike and faint ([ghostAlpha]), in their figures or, until
// those are loaded, as a plain silhouette. Their opacity changes every
// frame, so its steps are made once: a frame only picks a colour.
const _ghostSteps = 24;
final _ghostFigure = _plainFigure();
final _ghostSilhouettes = [
  for (var i = 0; i <= _ghostSteps; i++)
    Color.fromRGBO(220, 230, 240, ghostOpacity * i / _ghostSteps),
];
final _ghostOpacities = [
  for (var i = 0; i <= _ghostSteps; i++)
    Color.fromRGBO(0, 0, 0, ghostOpacity * i / _ghostSteps),
];
final _ghostPaint = Paint();
final _ghostSkinPaint = Paint()
  ..filterQuality = kIsWeb ? FilterQuality.low : FilterQuality.medium;
final _ghostMark = strokePaint(const Color(0x40DCE6F0), 1.5)
  ..strokeCap = StrokeCap.round;
final _ghostMedalMarks = [
  strokePaint(const Color(0xCCF2C45A), 2.2)..strokeCap = StrokeCap.round,
  strokePaint(const Color(0xCCD5DCE2), 2.2)..strokeCap = StrokeCap.round,
  strokePaint(const Color(0xCCD9A06A), 2.2)..strokeCap = StrokeCap.round,
];
final _ghostOwnMark = strokePaint(const Color(0xDDE96131), 2.4)
  ..strokeCap = StrokeCap.round;
final _ghostTagLayer = Paint();
final _tagOpacities = [
  for (var i = 0; i <= _ghostSteps; i++)
    Color.fromRGBO(0, 0, 0, i / _ghostSteps),
];

/// The other runs of a Wochenprobe.
extension _GhostRuns on StageRunnerPainter {
  /// The week's other runs: each ghost [RunnerGhosts.shown] at its height at
  /// this moment (all runs are at the same place at the same time), faint
  /// and fading further near the own figure ([ghostAlpha]); gone after its
  /// crash but for a small cross where it happened. The names of
  /// [RunnerGhosts.named] show for the first seconds ([ghostTagAlpha]).
  void _ghostRuns(
    Canvas canvas,
    StageRunner g,
    RunnerGhosts ghosts,
    GhostSkins? skins,
    RunnerArt? a,
    double s,
    double w,
    double course,
  ) {
    final shown = ghosts.shown, t = g.time, mark = s * .012;
    // Off ([GhostMode.off]): no ghost, no cross and no name.
    if (shown.isEmpty) return;
    final shownLen = shown.length;
    for (var i = 0; i < shownLen; i++) {
      final ghost = shown[i];
      if (!ghost.crashed || t < ghost.end) continue;
      final x = ghost.endX * s - course;
      if (x < -mark || x > w + mark) continue;
      final y = ghost.endY * s;
      final highlight = ghost.highlightCrash;
      final m = highlight ? mark * 1.25 : mark;
      final paint = ghost.top
          ? _ghostMedalMarks[ghost.rank - 1]
          : ghost.me
          ? _ghostOwnMark
          : _ghostMark;
      canvas
        ..drawLine(Offset(x - m, y - m), Offset(x + m, y + m), paint)
        ..drawLine(Offset(x - m, y + m), Offset(x + m, y - m), paint);
      if (highlight) {
        final label = _glyphs.crashTag(
          ghost.crashTag,
          s * .026,
          ghost.rank,
          ghost.me,
        );
        final top = max(
          s * StageRunner.ceiling,
          y - m - label.height - s * .006,
        );
        label.paint(canvas, Offset(x - label.width / 2, top));
      }
    }
    final cx = StageRunner.runnerX * s;
    final stride = RunnerSprite.stride(g.distance);
    final scale = RunnerSprite.stagePerPixel * s;
    // The best last, on top.
    for (var i = shownLen - 1; i >= 0; i--) {
      final ghost = shown[i];
      if (t > ghost.end) continue;
      final y = ghost.yAt(t);
      final step = (ghostAlpha(y, g.y) / ghostOpacity * _ghostSteps)
          .round()
          .clamp(0, _ghostSteps);
      if (step == 0) continue;
      final skin = a == null ? null : skins?.of(ghost, a);
      if (skin == null) {
        _ghostPaint.color = _ghostSilhouettes[step];
        canvas
          ..save()
          ..translate(cx, y * s)
          ..scale(s)
          ..drawPath(_ghostFigure, _ghostPaint)
          ..restore();
      } else {
        _ghostSkinPaint.color = _ghostOpacities[step];
        _ghostSprite(canvas, t, ghost, skin, y, s, cx, stride, scale);
      }
    }
    final tags = ghostTagAlpha(t);
    if (tags > 0) _ghostTags(canvas, ghosts, t, s, tags);
  }

  /// A ghost in its figure: the runner's poses, without the wire and
  /// without tilting, so it stays calm.
  void _ghostSprite(
    Canvas canvas,
    double t,
    RunnerGhost ghost,
    ui.Image skin,
    double y,
    double s,
    double cx,
    RunnerSprite stride,
    double scale,
  ) {
    final sprite = RunnerGhost.isOnFloor(y)
        ? stride
        : ghost.vyAtWithY(t, y) < -.05
        ? RunnerSprite.fly
        : RunnerSprite.dangle;
    final width = sprite.width * scale, height = sprite.height * scale;
    final feet = sprite == RunnerSprite.fly
        ? y + height / s / 2
        : y + StageRunner.runnerHeight / 2 + .006;
    final bottom = feet * s;
    canvas.drawImageRect(
      skin,
      sprite.rect,
      Rect.fromLTWH(cx - width / 2, bottom - height, width, height),
      _ghostSkinPaint,
    );
  }

  /// The names left of their ghosts, lowest first and each above the one
  /// below where they would overlap (at the start everyone stands on the
  /// floor); fading as a whole ([alpha]).
  void _ghostTags(
    Canvas canvas,
    RunnerGhosts ghosts,
    double t,
    double s,
    double alpha,
  ) {
    final size = s * .03, gap = StageRunner.runnerWidth * s * .7;
    final cx = StageRunner.runnerX * s;
    var n = 0;
    final shown = ghosts.shown;
    for (var k = 0, len = shown.length; k < len; k++) {
      if (n == _tagGhosts.length) break;
      final ghost = shown[k];
      if (t > ghost.end || !ghosts.named.contains(ghost)) continue;
      // Sorted by height as they come, the lowest first.
      final top =
          (ghost.yAt(t) - StageRunner.runnerHeight * .34) * s - size * .7;
      var i = n++;
      for (; i > 0 && _tagTops[i - 1] < top; i--) {
        _tagTops[i] = _tagTops[i - 1];
        _tagGhosts[i] = _tagGhosts[i - 1];
      }
      _tagTops[i] = top;
      _tagGhosts[i] = ghost;
    }
    if (n == 0) return;
    // Place all visible tags first so a fading saveLayer only allocates the
    // tight bounding box around the 1–3 labels instead of the whole stage column.
    var below = double.infinity;
    var minLeft = double.infinity, minTop = double.infinity;
    var maxRight = 0.0, maxBottom = 0.0;
    for (var i = 0; i < n; i++) {
      final ghost = _tagGhosts[i]!;
      final tag = _glyphs.tag(ghost.tag, size, ghost.rank);
      final top = min(_tagTops[i], below - tag.height);
      final left = cx - gap - tag.width;
      _tagPainters[i] = tag;
      _tagPlacedTops[i] = top;
      below = top;
      if (left < minLeft) minLeft = left;
      if (top < minTop) minTop = top;
      if (left + tag.width > maxRight) maxRight = left + tag.width;
      if (top + tag.height > maxBottom) maxBottom = top + tag.height;
      _tagGhosts[i] = null;
    }
    final fading = alpha < 1;
    if (fading) {
      _ghostTagLayer.color = _tagOpacities[(alpha * _ghostSteps).round()];
      canvas.saveLayer(
        Rect.fromLTRB(minLeft - 2, minTop - 2, maxRight + 2, maxBottom + 2),
        _ghostTagLayer,
      );
    }
    for (var i = 0; i < n; i++) {
      final tag = _tagPainters[i]!;
      tag.paint(canvas, Offset(cx - gap - tag.width, _tagPlacedTops[i]));
      _tagPainters[i] = null;
    }
    if (fading) canvas.restore();
  }
}

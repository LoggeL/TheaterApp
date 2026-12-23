import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../domain/runner_ghost.dart';
import '../../domain/stage_runner.dart';
import '../stage_runner_art.dart';
import '../stage_runner_fx.dart';
import '../stage_runner_ghosts.dart';
import '../stage_runner_look.dart';
import 'runner_batches.dart';
import 'runner_decoration.dart';
import 'runner_glyphs.dart';
import 'runner_paints.dart';
import 'runner_pictures.dart';

part 'runner_painter_batched.dart';
part 'runner_painter_ghosts.dart';
part 'runner_painter_obstacles.dart';
part 'runner_painter_plain.dart';

/// Seconds from the crash until the result shows: a comic fall, then the
/// curtain closes.
const runnerCurtainEnd = 1.0, runnerCurtainStart = .2;

/// The painter for a fixed game state, also used for wardrobe previews.
StageRunnerPainter stagePainterFor(
  StageRunner game,
  RunnerArt? art, {
  RunnerFx? fx,
  RunnerTrail? trail,
  double pixelRatio = 1,
  bool sceneryMotion = true,
  bool reducedMotion = false,
  RunnerGhosts? ghosts,
  GhostSkins? ghostSkins,
  @visibleForTesting bool rasterizeDecorations = kIsWeb,
}) {
  final f = fx ?? RunnerFx(), t = trail ?? RunnerTrail();
  return StageRunnerPainter(
    () => game,
    () => f,
    () => art,
    _never,
    () => t,
    pixelRatio: pixelRatio,
    sceneryMotion: () => sceneryMotion,
    reducedMotion: () => reducedMotion,
    ghosts: ghosts == null ? null : () => ghosts,
    ghostSkins: ghostSkins == null ? null : () => ghostSkins,
    rasterizeDecorations: rasterizeDecorations,
  );
}

/// A moment on the stage to draw in place of the run.
typedef StageScene = ({
  StageRunner game,
  RunnerFx fx,
  RunnerTrail trail,
  RunnerGhosts? ghosts,
  GhostSkins? ghostSkins,
});

/// Where the stage sits in a picture of [size]: one stage height [s] in
/// pixels, the top of the playing field and the visible width in stage
/// heights. Wide pictures scale the stage to their height and fill the
/// width with the passing set; tall ones keep [StageRunner.viewWidth] in
/// view and fill the rest with the house: the drapes above, the stalls
/// below. [top] lies on whole device pixels.
({double s, double top, double view}) stageLayout(
  Size size, [
  double pixelRatio = 1,
]) {
  final s = min(size.height, size.width / StageRunner.viewWidth);
  if (!(s > 0)) return (s: 0, top: 0, view: StageRunner.viewWidth);
  final top = ((size.height - s) * .4 * pixelRatio).floor() / pixelRatio;
  return (s: s, top: top, view: size.width / s);
}

final _never = ValueNotifier(0);

final _bg = fillPaint(RunnerColors.stageDark),
    _wallPaint = fillPaint(RunnerColors.wall);
final _platePaint = fillPaint(const Color(0xDD151A17));
final _plateEdge = strokePaint(RunnerColors.gold, 2);
final _particlePaints = [
  fillPaint(RunnerColors.rose),
  fillPaint(RunnerColors.star),
  fillPaint(const Color(0xFFFFF4C2)),
  fillPaint(const Color(0xFFBFA88A)),
];
const _particleArgb = [0xFFE5486B, 0xFFFFC94A, 0xFFFFF4C2, 0xFFBFA88A];

// Drawn by several parts of the painter.
final _beamPaint = fillPaint(RunnerColors.beam.withValues(alpha: .07));
final _ropePaint = strokePaint(RunnerColors.rope, 1.5);
final _flyLinePaint = strokePaint(RunnerColors.rope, 5);
final _flyLineEdge = strokePaint(const Color(0xFF4A3F33), 8);

/// Paints the run. Paints, paths and text are created once; per frame it
/// issues a few dozen rectangles, circles and sprite copies from one atlas.
/// Without the pictures (offline on the web) it draws simple shapes.
class StageRunnerPainter extends CustomPainter {
  StageRunnerPainter(
    this.game,
    this.fx,
    this.art,
    Listenable repaint,
    this.trail, {
    this.pixelRatio = 1,
    required this.sceneryMotion,
    required this.reducedMotion,
    this.ghosts,
    this.ghostSkins,
    bool rasterizeDecorations = kIsWeb,
  }) : _decoration = RunnerDecorationCache(rasterize: rasterizeDecorations),
       super(repaint: repaint);
  final StageRunner Function() game;

  /// The ghosts of a Wochenprobe run and their figures; null otherwise.
  final RunnerGhosts? Function()? ghosts;
  final GhostSkins? Function()? ghostSkins;
  final RunnerFx Function() fx;
  final RunnerArt? Function() art;

  /// Only decorative movement; the course and the player's hitboxes keep
  /// moving at the same speed in either setting.
  final bool Function() sceneryMotion;

  /// System "Bewegung reduzieren": additionally quiets pickup bobbing,
  /// trail/shine flashes, particle bursts and crash bounce/rotation.
  final bool Function() reducedMotion;

  /// The trail of the worn effect.
  final RunnerTrail Function() trail;

  /// What [rehearse] draws just now instead of the run.
  StageScene? _scene;
  RunnerTrail get _trail => _scene?.trail ?? trail();

  /// Device pixels per logical pixel; the stage moves in whole device
  /// pixels.
  final double pixelRatio;

  final _shadePaint = Paint();
  double? _shadeTop;

  // The name tags of a frame (at most the three of [RunnerGhosts.named]).
  final _tagGhosts = List<RunnerGhost?>.filled(3, null);
  final _tagTops = Float64List(3);
  final _tagPainters = List<TextPainter?>.filled(3, null);
  final _tagPlacedTops = Float64List(3);
  final _glyphs = RunnerGlyphs();
  final _path = Path();
  final RunnerDecorationCache _decoration;
  final _rim = RunnerRimCache();
  final _spriteBatch = RunnerSpriteBatch();
  final _discBatch = RunnerDiscBatch();
  ui.Image? _backdropImage;
  double _backdropTile = 0, _backdropH = 0;
  FilterQuality? _backdropQuality;
  ui.ImageShader? _backdropShader;
  final _backdropShaderPaint = Paint();

  /// Pre-bakes one slice of the decoration textures for [size], so "Vorhang
  /// auf" starts without a first-frame `toImageSync` spike.
  /// Returns true while more steps remain.
  bool prewarmStep(Size size, int step) {
    if (!_decoration.rasterize) return false;
    final (:s, :top, view: _) = stageLayout(size, pixelRatio);
    if (s <= 0) return false;
    _decoration.resize(size, pixelRatio);
    final w = size.width, below = size.height - top - s;
    final floorY = s * StageRunner.floor;
    if (step < 4) {
      _decoration.prewarmStep(s, w, top, below, floorY, step);
      return true;
    }
    final a = art();
    if (a != null) _ensureBackdropShader(a, s, floorY);
    return false;
  }

  /// Draws [scene] exactly as [paint] would draw it in a run, with this
  /// painter's own textures, shaders and texts: whatever the renderer has to
  /// prepare for them, it then has.
  void rehearse(Canvas canvas, Size size, StageScene scene) {
    _scene = scene;
    try {
      paint(canvas, size);
    } finally {
      _scene = null;
    }
  }

  void dispose() {
    _decoration.dispose();
    _rim.dispose();
    _backdropShader?.dispose();
    _backdropShader = null;
    _backdropShaderPaint.shader = null;
    _backdropImage = null;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final scene = _scene, a = art();
    final g = scene?.game ?? game(), f = scene?.fx ?? fx();
    final movingScenery = sceneryMotion();
    final reduced = reducedMotion();
    // One stage height in pixels; the playing field is [view] heights wide
    // and starts [top] pixels down (see [stageLayout]).
    final (:s, :top, view: _) = stageLayout(size, pixelRatio);
    if (s <= 0) return;
    _decoration.resize(size, pixelRatio);
    final w = size.width, below = size.height - top - s;
    final floorY = s * StageRunner.floor;
    _glyphs.stage(s);

    final (dx, dy) = movingScenery ? f.shake(g) : (0.0, 0.0);
    final shaking = dx != 0 || dy != 0;

    // The set is drawn beyond the picture on purpose (tiles and wings from
    // off-screen, the crash nudge), and neither CustomPaint nor its
    // RepaintBoundary clip: without this cut the stage would paint over
    // whatever lies next to it, e.g. the section rail on wide screens.
    canvas
      ..save()
      ..clipRect(Offset.zero & size, doAntiAlias: false);
    // Avoid full-screen overdraw when drapes and stalls cover the house area;
    // keep 1 logical px of margin around the stage edges so fractional stage
    // heights (e.g. s = 243.75) never leave a semi-transparent seam.
    if (shaking) {
      canvas.drawRect(Offset.zero & size, _bg);
    } else {
      canvas.drawRect(Rect.fromLTRB(0, top - 1, w, top + s + 1), _bg);
    }
    canvas.save();
    canvas.translate(dx * s, dy * s + top);

    // Moving scenery passes at the running pace, without a separate
    // parallax speed. With it off only obstacles and pickups travel; the
    // backdrop and house stay still. Round the course to device pixels so
    // consecutive frames do not shimmer.
    final course = (g.distance * s * pixelRatio).round() / pixelRatio;
    final sceneryScroll = movingScenery ? course : 0.0;
    // The house around a tall picture's playing field; the field itself
    // ends at its edges, as on a picture of its own shape.
    if (top > 0) _drapes(canvas, s, w, top, sceneryScroll, shaking);
    if (below > 0) _stalls(canvas, s, w, below, sceneryScroll, shaking);
    // In browsers the cut is on a whole device pixel: a soft edge, for a part
    // of a pixel, needs a shader program of its own for most of the stage. The
    // stage itself keeps its height.
    final cut = (s * pixelRatio).roundToDouble() / pixelRatio;
    final sharp = _decoration.rasterize || cut == s;
    canvas
      ..save()
      ..clipRect(
        Rect.fromLTRB(-s, 0, w + s, sharp ? cut : s),
        doAntiAlias: !sharp,
      );
    _backdrop(canvas, a, s, w, floorY, sceneryScroll, shaking);
    _spotlights(canvas, s, w, floorY, sceneryScroll);
    _wings(canvas, s, w, sceneryScroll);
    _floor(canvas, s, w, floorY, sceneryScroll, shaking);
    // Behind everything that matters for the run.
    final gh = scene == null ? ghosts?.call() : scene.ghosts;
    if (gh != null) {
      final skins = scene == null ? ghostSkins?.call() : scene.ghostSkins;
      _ghostRuns(canvas, g, gh, skins, a, s, w, course);
    }

    if (_decoration.rasterize && a != null) {
      _paintBatchedStage(canvas, g, f, a, s, w, floorY, course, reduced);
    } else {
      final obstacles = g.obstacles;
      final margin = s * .1;
      for (var i = 0, len = obstacles.length; i < len; i++) {
        final o = obstacles[i];
        final rect = Rect.fromLTRB(
          o.left * s - course,
          o.top * s,
          o.right * s - course,
          o.bottom * s,
        );
        if (rect.right < -margin || rect.left > w + margin) continue;
        if (o.kind == ObstacleKind.sandbag) {
          _sandbagShadow(canvas, g, o, rect, s, floorY);
        }
        if (a == null) {
          _plainObstacle(canvas, o, rect, s, floorY);
        } else {
          _obstacle(canvas, a, o, rect, s, floorY);
        }
      }

      _pickups(canvas, g, a, s, w, course, reduced);
      if (!reduced) _trail.paint(canvas, s, a?.effect);
      if (a == null) {
        _plainRunner(canvas, g, s);
      } else {
        _runner(canvas, g, f, a, s, reduced);
      }
    }
    _particles(canvas, f, s, reduced);
    _audience(canvas, s, w, sceneryScroll, shaking);
    _bannerAndValance(canvas, f, s, w, sceneryScroll, movingScenery, shaking);
    _sandbagWarnings(canvas, g, s, w, course, reduced);
    canvas
      ..restore()
      ..restore();

    if (g.over) _curtain(canvas, g, s, w, size.height, movingScenery);
    canvas.restore();
  }

  /// Ensures [_backdropShader] matches [a.backdrop] and [s]/[floorY], returning
  /// the tile width or 0 if invalid.
  double _ensureBackdropShader(RunnerArt a, double s, double floorY) {
    final image = a.backdrop, top = s * .04, h = floorY - top;
    if (h <= 0 || image.width <= 0 || image.height <= 0) return 0;
    final tile = max(
      1 / pixelRatio,
      (h * image.width / image.height * pixelRatio).round() / pixelRatio,
    );
    final quality = a.backdropPaint.filterQuality;
    if (!identical(image, _backdropImage) ||
        tile != _backdropTile ||
        h != _backdropH ||
        quality != _backdropQuality ||
        _backdropShader == null) {
      _backdropShader?.dispose();
      _backdropImage = image;
      _backdropTile = tile;
      _backdropH = h;
      _backdropQuality = quality;
      _backdropShader = runnerImageShader(
        image,
        TileMode.mirror,
        TileMode.clamp,
        RunnerDecorationCache.scaleMatrix(tile / image.width, h / image.height),
        filterQuality: quality,
      );
      _backdropShaderPaint.shader = _backdropShader;
    }
    _backdropShaderPaint.colorFilter = a.backdropPaint.colorFilter;
    return tile;
  }

  /// The painted backdrop passes [scroll] pixels to the left, tiled in turn
  /// as painted and mirrored via a cached [ui.ImageShader] with
  /// [TileMode.mirror], so the seams match in a single textured quad without
  /// off-screen tile draws or mirrored canvas transforms.
  void _backdrop(
    Canvas canvas,
    RunnerArt? a,
    double s,
    double w,
    double floorY,
    double scroll,
    bool shaking,
  ) {
    if (a == null) {
      canvas.drawRect(Rect.fromLTRB(0, s * .1, w, floorY), _wallPaint);
      return;
    }
    final tile = _ensureBackdropShader(a, s, floorY);
    if (tile <= 0) return;
    final top = s * .04, h = floorY - top;
    final shift = scroll % (2 * tile);
    final pad = shaking ? s * .02 : 0.0;
    canvas
      ..save()
      ..translate(-shift, top)
      ..drawRect(
        Rect.fromLTRB(shift - pad, 0, shift + w + pad, h),
        _backdropShaderPaint,
      )
      ..restore();
  }

  /// Light cones hung every .72 stage heights, passing with the stage:
  /// flat translucent shapes, no blur.
  void _spotlights(
    Canvas canvas,
    double s,
    double w,
    double floorY,
    double scroll,
  ) => _decoration.paintSpotlights(canvas, s, w, floorY, scroll);

  /// Velvet wings every .51 stage heights, passing with the stage.
  void _wings(Canvas canvas, double s, double w, double scroll) =>
      _decoration.paintWings(canvas, s, w, scroll);

  /// The floor; its planks pass exactly with the course.
  void _floor(
    Canvas canvas,
    double s,
    double w,
    double floorY,
    double scroll,
    bool shaking,
  ) {
    if (_decoration.paintFloor(canvas, s, w, floorY, scroll, shaking)) return;
    canvas.drawRect(Rect.fromLTRB(0, floorY, w, s), RunnerPaints.floor);
    _decoration.paintFloorPlanks(canvas, s, w, floorY, scroll);
    canvas.drawLine(
      Offset(0, floorY),
      Offset(w, floorY),
      RunnerPaints.floorEdge,
    );
  }

  void _pickups(
    Canvas canvas,
    StageRunner g,
    RunnerArt? a,
    double s,
    double w,
    double course,
    bool reduced,
  ) {
    final glyph = s * .075, height = s * .085;
    final pickups = g.pickups;
    for (var i = 0, len = pickups.length; i < len; i++) {
      final p = pickups[i];
      if (p.taken) continue;
      final x = p.x * s - course;
      if (x < -glyph || x > w + glyph) continue;
      // A gentle bob unless system reduced motion is on; hitbox stays fixed.
      final y = reduced
          ? p.y * s
          : p.y * s + sin(g.time * 4 + p.x * 7) * s * .008;
      if (a == null) {
        paintCentered(canvas, _glyphs.icon(p.kind, glyph), Offset(x, y));
        continue;
      }
      final sprite = RunnerSprite.of(p.kind);
      final scale = height / max(sprite.width, sprite.height);
      drawRunnerSprite(
        canvas,
        a,
        sprite,
        Rect.fromCenter(
          center: Offset(x, y),
          width: sprite.width * scale,
          height: sprite.height * scale,
        ),
      );
    }
  }

  /// Engel Logge: runs on the floor, flies with arms forward, dangles when
  /// sinking, cheers at a pickup and crashes comically.
  void _runner(
    Canvas canvas,
    StageRunner g,
    RunnerFx f,
    RunnerArt a,
    double s,
    bool reduced, {
    bool batched = false,
  }) {
    final onFloor =
        g.y >= StageRunner.floor - StageRunner.runnerHeight / 2 - .001;
    final RunnerSprite sprite;
    var feet = g.y + StageRunner.runnerHeight / 2 + .006;
    var angle = 0.0, wireTop = 0.0;
    if (g.over) {
      sprite = RunnerSprite.crash;
      // Drops to the floor with a little bounce (calm without bounce/rotation
      // under system reduced motion); the wire snaps upwards.
      final t = (g.sinceOver / .35).clamp(0, 1).toDouble();
      final bounce = reduced ? 0.0 : (1 - t) * sin(t * pi) * .06;
      feet =
          feet +
          (StageRunner.floor + .01 - feet) * Curves.easeIn.transform(t) -
          bounce;
      angle = reduced ? 0.0 : (1 - t) * .5;
      wireTop =
          (g.y - StageRunner.runnerHeight / 2) * Curves.easeOut.transform(t);
    } else if (f.cheer > 0) {
      sprite = RunnerSprite.cheer;
    } else if (onFloor) {
      sprite = RunnerSprite.stride(g.distance);
    } else {
      sprite = g.vy < -.05 ? RunnerSprite.fly : RunnerSprite.dangle;
      angle = reduced ? 0.0 : (g.vy * .12).clamp(-.2, .2).toDouble();
    }
    final scale = RunnerSprite.stagePerPixel * s;
    final width = sprite.width * scale, height = sprite.height * scale;
    // Flying flat, the body lies around the middle of the hitbox; every
    // other pose stands on its feet.
    if (sprite == RunnerSprite.fly) feet = g.y + height / s / 2;
    final cx = StageRunner.runnerX * s, bottom = feet * s;
    final dst = Rect.fromLTWH(cx - width / 2, bottom - height, width, height);
    final harness = dst.topLeft + a.harnessOf(sprite) * scale;
    if (!g.over) {
      canvas.drawLine(Offset(harness.dx, 0), harness, _ropePaint);
    } else if (wireTop > 0) {
      canvas.drawLine(
        Offset(cx, 0),
        Offset(
          cx,
          (g.y - StageRunner.runnerHeight / 2) * s - wireTop * s + s * .02,
        ),
        _ropePaint,
      );
    }
    final shine = !reduced && (a.effect?.shine ?? false);
    if (batched && !shine) {
      if (angle == 0) {
        _spriteBatch
          ..addRect(
            canvas,
            a.imageOf(sprite),
            sprite.rect,
            dst,
            a.paintOf(sprite),
          )
          ..flush(canvas);
      } else {
        _spriteBatch
          ..addRotated(
            canvas,
            a.imageOf(sprite),
            sprite.rect,
            dst.center,
            scale,
            angle,
            a.paintOf(sprite),
          )
          ..flush(canvas);
      }
      return;
    }
    if (angle == 0) {
      _figure(canvas, a, sprite, dst, shine);
    } else {
      final pivot = dst.center;
      canvas
        ..save()
        ..translate(pivot.dx, pivot.dy)
        ..rotate(angle)
        ..translate(-pivot.dx, -pivot.dy);
      _figure(canvas, a, sprite, dst, shine);
      canvas.restore();
    }
    if (shine) _trail.paintGlints(canvas, dst, s);
  }

  /// The figure; a shiny one with a golden rim and a sheen sweeping over
  /// it, on its own pixels, so it fits every pose. Hitbox and physics stay
  /// the same.
  void _figure(
    Canvas canvas,
    RunnerArt a,
    RunnerSprite sprite,
    Rect dst,
    bool shine,
  ) {
    if (!shine) return drawRunnerSprite(canvas, a, sprite, dst);
    final image = a.imageOf(sprite), time = _trail.time;
    _rim.paint(canvas, image, sprite.rect, dst, time);
    drawRunnerSprite(canvas, a, sprite, dst);
    paintSheen(canvas, image, sprite.rect, dst, time);
  }

  void _particles(Canvas canvas, RunnerFx f, double s, bool reduced) {
    if (!reduced && f.hasParticles) {
      if (_decoration.rasterize) {
        for (var i = 0; i < RunnerFx.maxParticles; i++) {
          final life = f.life[i];
          if (life <= 0) continue;
          _discBatch.addCircle(
            canvas,
            f.px[i] * s,
            f.py[i] * s,
            f.size[i] * s * min(1, life * 3),
            _particleArgb[f.tint[i]],
          );
        }
        _discBatch.flush(canvas);
      } else {
        for (var i = 0; i < RunnerFx.maxParticles; i++) {
          final life = f.life[i];
          if (life <= 0) continue;
          canvas.drawCircle(
            Offset(f.px[i] * s, f.py[i] * s),
            f.size[i] * s * min(1, life * 3),
            _particlePaints[f.tint[i]],
          );
        }
      }
    }
    if (!f.hasPopups) return;
    final size = s * .045;
    final popups = f.popups;
    final shadowDelta = Offset(s * .003, s * .003);
    for (var i = 0, len = popups.length; i < len; i++) {
      final p = popups[i];
      if (!p.alive) continue;
      final at = Offset(p.x * s, (p.y - (reduced ? 0 : p.age * .12)) * s);
      paintCentered(
        canvas,
        _glyphs.label(p.text, size, shadow: true),
        at + shadowDelta,
      );
      paintCentered(canvas, _glyphs.label(p.text, size), at);
    }
  }

  /// Heads in the front row, passing with the stage. They sit calmly, also
  /// while a banner celebrates.
  void _audience(
    Canvas canvas,
    double s,
    double w,
    double scroll,
    bool shaking,
  ) => _decoration.paintAudience(canvas, s, w, scroll, shaking);

  /// Tall pictures: above the playing field the house's velvet drape,
  /// [top] pixels high, its folds passing with the stage, darker towards
  /// the top and hemmed in gold above the valance.
  void _drapes(
    Canvas canvas,
    double s,
    double w,
    double top,
    double scroll,
    bool shaking,
  ) {
    final from = -top - s * .05;
    if (_decoration.paintDrapes(canvas, s, w, top, from, scroll, shaking)) {
      return;
    }
    // The drape fades into the dark of the fly loft; the shader is made
    // again only when the picture changes its size.
    if (_shadeTop != top) {
      _shadeTop = top;
      _shadePaint.shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xCC000000), Color(0x00000000)],
      ).createShader(Rect.fromLTRB(0, -top, 1, -top * .4));
    }
    if (top > s * .2) {
      canvas.drawRect(Rect.fromLTRB(0, from, w, -top * .4), _shadePaint);
    }
    canvas.drawRect(
      Rect.fromLTRB(0, -s * .012, w, -s * .004),
      RunnerPaints.gold,
    );
  }

  /// Tall pictures: below the stage the stalls, [below] pixels high, rows
  /// of silhouettes behind red seat backs, a little larger the nearer they
  /// sit. They pass with the stage, exactly like the front row.
  void _stalls(
    Canvas canvas,
    double s,
    double w,
    double below,
    double scroll,
    bool shaking,
  ) => _decoration.paintStalls(canvas, s, w, below, scroll, shaking);

  /// The banner pops in below the valance and slides up behind it. The
  /// valance's scallops pass with the stage.
  void _bannerAndValance(
    Canvas canvas,
    RunnerFx f,
    double s,
    double w,
    double scroll,
    bool movingScenery,
    bool shaking,
  ) {
    final text = f.banner;
    if (text != null && f.showsBanner) {
      final t = f.bannerAge;
      final pop = movingScenery && t < .18
          ? Curves.easeOutBack.transform(t / .18)
          : 1.0;
      final leave = movingScenery
          ? max(0.0, t - (RunnerFx.bannerLife - .3)) / .3
          : 0.0;
      final label = _glyphs.label(text, s * .055);
      final center = Offset(w / 2, s * (.2 - leave * .2));
      final plate = Rect.fromCenter(
        center: center,
        width: label.width + s * .08,
        height: label.height + s * .03,
      );
      canvas
        ..save()
        ..translate(center.dx, center.dy)
        ..scale(pop)
        ..translate(-center.dx, -center.dy);
      final rrect = RRect.fromRectAndRadius(plate, Radius.circular(s * .03));
      canvas
        ..drawRRect(rrect, _platePaint)
        ..drawRRect(rrect, _plateEdge);
      paintCentered(canvas, label, center);
      canvas.restore();
    }
    // Valance of the stage portal with a scalloped edge.
    _decoration.paintValance(canvas, s, w, scroll, shaking);
  }

  /// The curtain closes from both sides after the crash, over the whole
  /// picture, [height] pixels tall.
  void _curtain(
    Canvas canvas,
    StageRunner g,
    double s,
    double w,
    double height,
    bool movingScenery,
  ) {
    final t = movingScenery
        ? Curves.easeIn.transform(
            ((g.sinceOver - runnerCurtainStart) /
                    (runnerCurtainEnd - runnerCurtainStart - .05))
                .clamp(0, 1)
                .toDouble(),
          )
        : g.sinceOver < runnerCurtainStart
        ? 0.0
        : 1.0;
    if (t == 0) return;
    final half = w * .5 * t, fold = s * .06;
    for (final left in const [true, false]) {
      final rect = left
          ? Rect.fromLTRB(0, 0, half, height)
          : Rect.fromLTRB(w - half, 0, w, height);
      canvas.drawRect(rect, RunnerPaints.velvet);
      for (var x = rect.left + fold * .5; x < rect.right; x += fold) {
        canvas.drawRect(
          Rect.fromLTWH(x, 0, fold * .35, height),
          RunnerPaints.velvetFold,
        );
      }
      final edge = left ? rect.right - s * .012 : rect.left;
      canvas.drawRect(
        Rect.fromLTWH(edge, 0, s * .012, height),
        RunnerPaints.gold,
      );
    }
  }

  @override
  bool shouldRepaint(StageRunnerPainter old) =>
      old.pixelRatio != pixelRatio ||
      old.sceneryMotion() != sceneryMotion() ||
      old.reducedMotion() != reducedMotion();
}

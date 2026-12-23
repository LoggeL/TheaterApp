import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../domain/runner_ghost.dart';
import '../../domain/stage_runner.dart';
import '../runner_trail.dart';
import '../stage_runner_art.dart';
import '../stage_runner_fx.dart';
import '../stage_runner_ghosts.dart';
import 'runner_painter.dart';
import 'runner_paints.dart';
import 'runner_shaders.dart'
    if (dart.library.js_interop) 'runner_shaders_web.dart';

/// What a rehearsal is for: anything else in it needs another one.
typedef _Stage = ({
  Size size,
  double pixelRatio,
  RunnerArt? art,
  bool reducedMotion,
  bool ghosts,
});

/// The "Generalprobe": prepares the stage behind the menu, on the web, so that
/// "Vorhang auf" does not wait for it. First it bakes the painter's strips,
/// then it draws a few made-up pictures of a run ([rehearsalScenes]) under the
/// menu's own background: with that the browser has their textures and sets
/// up their shader programs.
///
/// It draws only once a worker has translated these programs
/// ([shadersReady]). Without that, drawing would only move the wait of up to
/// seconds from the start of the run into the menu, and add to it. The baking,
/// too, gives the worker a few seconds ([_patience]): it needs programs of its
/// own, and would wait behind all others.
///
/// It knows neither the run nor its sound, missions, telemetry, score or dice,
/// takes one step per frame with a pause after each, and none while a finger
/// is down, the menu scrolls or another page or dialog is in front
/// ([RunnerRehearsalStage]). A run may start at any time ([stop]).
class RunnerRehearsal extends ChangeNotifier {
  RunnerRehearsal({
    required this._painter,
    required this._allowed,
    this._ghostSkins,
  });

  /// Browsers only: elsewhere the shaders come with the app. Set by tests, as
  /// is [ready].
  static bool enabled = kIsWeb;
  static bool? Function() ready = shadersReady;

  /// The painter of the runs for a pixel ratio.
  final StageRunnerPainter Function(double pixelRatio) _painter;

  /// Whether to draw at all; the strips are baked in any case.
  final bool Function() _allowed;
  final GhostSkins? _ghostSkins;

  /// Before the first step (a menu just opened has enough to do), after one
  /// that bakes, after one that draws, and until it looks again whether the
  /// shaders are ready or the menu is in front.
  static const _settle = Duration(milliseconds: 200),
      _brief = Duration(milliseconds: 24),
      _pause = Duration(milliseconds: 80),
      _later = Duration(milliseconds: 500);

  static const _bakes = 5;

  /// How often the first strip waits [_later] for the shaders.
  static const _patience = 10;

  _Stage? _stage, _done;
  List<StageScene>? _scenes;
  Timer? _timer;
  int _step = 0, _waited = 0;
  bool _showing = false, _painted = false;

  /// Whether the menu is in front and at rest; fingers on the glass; whether
  /// it was touched or scrolled since the last look.
  bool Function() _free = () => true;
  final _touches = <int>{};
  bool _disturbed = false;

  /// Whether nothing is left to do for the current stage.
  bool get done => _done != null && _done == _stage;

  /// The steps taken for the current stage.
  @visibleForTesting
  int get step => _step;

  /// Rehearses for runs on [stage], unless that is done or under way.
  void _want(_Stage stage) {
    if (stage.size.isEmpty || stage.pixelRatio <= 0 || stage == _stage) return;
    stop();
    _stage = stage;
    if (_done != stage) _wait(_settle);
  }

  /// The curtain opens, rehearsed or not.
  void stop() {
    _timer?.cancel();
    _timer = null;
    _stage = null;
    _scenes = null;
    _step = _waited = 0;
    _hide();
  }

  void _hide() {
    _painted = false;
    if (!_showing) return;
    _showing = false;
    notifyListeners();
  }

  void _wait(Duration time) {
    _timer?.cancel();
    _timer = Timer(time, _next);
  }

  void _next() {
    _timer = null;
    final stage = _stage;
    if (stage == null) return;
    if (!_free()) return _wait(_later);
    // Until the menu has been left alone for a pause.
    if (_touches.isNotEmpty || _disturbed) {
      _disturbed = false;
      return _wait(_pause);
    }
    if (_step == 0 && _waited < _patience && ready() == null) {
      _waited++;
      return _wait(_later);
    }
    if (_step < _bakes) {
      _painter(stage.pixelRatio).prewarmStep(stage.size, _step++);
      return _wait(_brief);
    }
    final scenes = _scenes ??= rehearsalScenes(
      stage.art,
      ghosts: stage.ghosts,
      ghostSkins: _ghostSkins,
    );
    // Not in the plain shapes that stand in until the pictures are there.
    final left =
        stage.art != null && _step - _bakes < scenes.length && _allowed();
    switch (left ? ready() : false) {
      case null:
        _wait(_later);
      case true:
        _showing = true;
        notifyListeners();
      case false:
        _scenes = null;
        _done = stage;
    }
  }

  /// Draws the current picture and [cover] over it, or nothing between two.
  void _paint(Canvas canvas, Size size, Paint cover) {
    final stage = _stage, scenes = _scenes;
    if (!_showing || stage == null || scenes == null || stage.size != size) {
      return;
    }
    _painter(stage.pixelRatio).rehearse(canvas, size, scenes[_step - _bakes]);
    canvas.drawRect(Offset.zero & size, cover);
    if (_painted) return;
    _painted = true;
    // Drawn once is enough: the next frame is the bare menu again.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!_painted) return;
      _hide();
      _step++;
      _wait(_pause);
    });
  }

  void _touched(PointerEvent event) {
    if (event is PointerDownEvent) {
      _touches.add(event.pointer);
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _touches.remove(event.pointer);
      _disturbed = true;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

/// Shows a [RunnerRehearsal] behind the menu ([child]), over its whole size,
/// which is the stage's in a run. The menu itself is not built again for it.
class RunnerRehearsalStage extends StatefulWidget {
  const RunnerRehearsalStage({
    super.key,
    required this.rehearsal,
    required this.art,
    required this.reducedMotion,
    required this.ghosts,
    required this.child,
  });
  final RunnerRehearsal rehearsal;
  final RunnerArt? art;
  final bool reducedMotion, ghosts;
  final Widget child;

  @override
  State<RunnerRehearsalStage> createState() => _RunnerRehearsalStageState();
}

class _RunnerRehearsalStageState extends State<RunnerRehearsalStage> {
  ModalRoute<Object?>? _route;

  bool _free() {
    final route = _route;
    return route == null ||
        route.isCurrent && !(route.animation?.isAnimating ?? false);
  }

  @override
  void initState() {
    super.initState();
    widget.rehearsal
      .._free = _free
      .._touches.clear();
    GestureBinding.instance.pointerRouter.addGlobalRoute(
      widget.rehearsal._touched,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(
      widget.rehearsal._touched,
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    final cover = fillPaint(Theme.of(context).scaffoldBackgroundColor);
    return NotificationListener<ScrollNotification>(
      onNotification: (_) {
        widget.rehearsal._disturbed = true;
        return false;
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              widget.rehearsal._want((
                size: constraints.biggest,
                pixelRatio: pixelRatio,
                art: widget.art,
                reducedMotion: widget.reducedMotion,
                ghosts: widget.ghosts,
              ));
              return RepaintBoundary(
                child: CustomPaint(
                  painter: _RehearsalPainter(widget.rehearsal, cover),
                ),
              );
            },
          ),
          widget.child,
        ],
      ),
    );
  }
}

class _RehearsalPainter extends CustomPainter {
  _RehearsalPainter(this.rehearsal, this.cover) : super(repaint: rehearsal);
  final RunnerRehearsal rehearsal;
  final Paint cover;

  @override
  void paint(Canvas canvas, Size size) => rehearsal._paint(canvas, size, cover);

  @override
  bool shouldRepaint(_RehearsalPainter old) =>
      old.rehearsal != rehearsal || old.cover.color != cover.color;
}

/// Three moments of a run, and with [ghosts] one among them, made up so that together they
/// show everything a run can: every obstacle and pickup, a sandbag about to
/// fall and one falling, the figure upright and tilted, with its trail, glints
/// and the sheen in mid-sweep, sparkles, points, the banner at rest and popping
/// in, the crash with its shake and the closing curtain.
@visibleForTesting
List<StageScene> rehearsalScenes(
  RunnerArt? art, {
  bool ghosts = false,
  GhostSkins? ghostSkins,
}) {
  final crashed = _scene(art, y: _onFloor);
  crashed.game
    ..over = true
    ..sinceOver = .3;
  crashed.fx.update(0, crashed.game);
  return [
    _scene(art, y: _onFloor, bannerAge: .5),
    _scene(art, y: .42, vy: -.6, bannerAge: .1),
    crashed,
    // While the names of the ghosts fade.
    if (ghosts)
      _scene(
        art,
        y: _onFloor,
        time: ghostNamesFor + .2,
        ghosts: _ghosts(),
        ghostSkins: ghostSkins,
      ),
  ];
}

const _onFloor = StageRunner.floor - StageRunner.runnerHeight / 2;

StageScene _scene(
  RunnerArt? art, {
  required double y,
  double vy = 0,
  double time = 15,
  double? bannerAge,
  RunnerGhosts? ghosts,
  GhostSkins? ghostSkins,
}) {
  // Its own course, laid out by hand below.
  final from = StageRunner.unitsAt(time);
  final game = StageRunner(seed: 7)
    ..distance = from
    ..time = time
    ..y = y
    ..vy = vy;
  void add(
    ObstacleKind kind,
    double left,
    double width,
    double top,
    double bottom, {
    bool falling = false,
    bool gap = false,
    double anchor = 0,
  }) => game.obstacles.add(
    Obstacle()
      ..kind = kind
      ..left = from + left
      ..width = width
      ..top = top
      ..bottom = bottom
      ..falling = falling
      ..gap = gap
      ..anchor = anchor,
  );
  const floor = StageRunner.floor, ceiling = StageRunner.ceiling;
  add(ObstacleKind.crate, .02, .12, floor - .14, floor);
  add(ObstacleKind.crate, .16, .12, floor - .21, floor);
  add(ObstacleKind.flat, .3, .07, floor - .42, floor);
  add(ObstacleKind.lamp, .42, .1, 0, .34);
  add(ObstacleKind.sandbag, .56, .09, ceiling - .1, ceiling);
  add(ObstacleKind.sandbag, .68, .09, .3, .4, falling: true);
  add(ObstacleKind.border, .8, .09, 0, .24, gap: true, anchor: .62);
  add(ObstacleKind.flat, .8, .09, .62, floor, gap: true);
  add(ObstacleKind.drum, .92, .12, floor - .12, floor, falling: true);
  add(ObstacleKind.pile, 1.06, .22, floor - .12, floor);
  add(ObstacleKind.pile, 1.115, .11, floor - .24, floor - .12);
  add(ObstacleKind.truss, 1.1, .3, 0, .32);
  add(ObstacleKind.drop, 1.44, .13, 0, .45);
  final fx = RunnerFx(random: Random(1));
  for (final kind in PickupKind.values) {
    game.pickups.add(
      Pickup()
        ..kind = kind
        ..x = from + .5 + kind.index * .15
        ..y = .55,
    );
    fx.pickup(kind, .6 + kind.index * .3, .5);
  }
  // Until the figure no longer cheers, but the sparkles still fly; long
  // enough, too, for a trail and glints, and into the sweep of the sheen.
  final trail = RunnerTrail(random: Random(1));
  for (var i = 0; i < 24; i++) {
    fx.update(1 / 60, game);
    trail.update(1 / 60, game, art?.effect);
  }
  if (bannerAge != null) {
    fx
      ..banner = RunnerFx.milestoneText(100)
      ..bannerAge = bannerAge;
  }
  return (
    game: game,
    fx: fx,
    trail: trail,
    ghosts: ghosts,
    ghostSkins: ghostSkins,
  );
}

/// One of each: a figure and a silhouette in flight, with their names, and two
/// that crashed, the marks of one of the best and of anyone else.
RunnerGhosts _ghosts() {
  RunnerGhost ghost(int rank, double y, double end, {bool figure = false}) =>
      RunnerGhost(
        personId: rank,
        name: 'Probe',
        rank: rank,
        score: 0,
        meters: 0,
        figure: figure ? const GhostFigure(id: 'probe', isDefault: true) : null,
        samples: Uint8List((end * ghostHz).round() + 1)
          ..fillRange(0, (end * ghostHz).round() + 1, ghostByte(y)),
      );
  return RunnerGhosts([
    ghost(1, .3, 60, figure: true),
    ghost(2, .5, 60),
    ghost(3, .6, 1.8),
    ghost(4, .7, 2),
  ], mode: GhostMode.all);
}

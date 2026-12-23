import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/games/domain/course_random.dart';
import 'package:theater_app/features/games/domain/stage_runner.dart';
import 'package:theater_app/features/games/ui/runner/runner_rehearsal.dart';
import 'package:theater_app/features/games/ui/stage_runner_art.dart';
import 'package:theater_app/features/games/ui/stage_runner_screen.dart';
import 'package:theater_app/features/games/ui/stage_runner_sound.dart';

final _start = find.text('Vorhang auf');

class _Sound implements RunnerSound, RunnerMusic {
  final calls = <String>[];
  final _enabled = ValueNotifier(true);
  @override
  ValueListenable<bool> get enabled => _enabled;
  @override
  void setEnabled(bool on) => calls.add('setEnabled');
  @override
  void prepare() => calls.add('prepare');
  @override
  void play(RunnerSfx sfx) => calls.add('play');
  @override
  void startMusic() => calls.add('startMusic');
  @override
  void stopMusic() => calls.add('stopMusic');
  @override
  void pauseMusic() => calls.add('pauseMusic');
  @override
  void resumeMusic() => calls.add('resumeMusic');
  @override
  void warmUp() {}
  @override
  void useTune(Uint8List? tune) {}
  @override
  void dispose() => _enabled.dispose();
}

/// Counts how often the game's dice are rolled.
class _Dice implements Random {
  _Dice(int seed) : _random = Random(seed);
  final Random _random;
  int rolls = 0;
  @override
  bool nextBool() => ++rolls > 0 && _random.nextBool();
  @override
  double nextDouble() => ++rolls > 0 ? _random.nextDouble() : 0;
  @override
  int nextInt(int max) => ++rolls > 0 ? _random.nextInt(max) : 0;
}

class _Game {
  final sound = _Sound();
  final dice = _Dice(5);
  final runs = <StageRunner>[];
}

/// The game's menu in the demo, its rehearsal about to begin.
Future<_Game> _pumpGame(
  WidgetTester tester, {
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = AppController(
    localStore: MemoryLocalStore(),
    credentialStore: MemoryCredentialStore(),
  );
  await controller.startDemo();
  addTearDown(controller.dispose);
  final it = _Game();
  addTearDown(it.sound.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.build(Brightness.light),
      home: StageRunnerScreen(
        controller: controller,
        sound: it.sound,
        random: it.dice,
        onRun: it.runs.add,
      ),
    ),
  );
  await tester.pump();
  return it;
}

RunnerRehearsal _rehearsal(WidgetTester tester) => tester
    .widget<RunnerRehearsalStage>(find.byType(RunnerRehearsalStage))
    .rehearsal;

/// Lets [time] pass, frame by frame.
Future<void> _pass(WidgetTester tester, int milliseconds) async {
  for (var ms = 0; ms < milliseconds; ms += 16) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Future<void> _untilDone(WidgetTester tester) async {
  final rehearsal = _rehearsal(tester);
  for (var i = 0; !rehearsal.done; i++) {
    expect(i, lessThan(400), reason: 'step ${rehearsal.step}');
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Future<RunnerArt> _art(WidgetTester tester, {bool shine = false}) async =>
    (await tester.runAsync(() async {
      Future<ui.Image> decode(String name) async {
        final data = await rootBundle.load('assets/games/stage_runner/$name');
        final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
        return (await codec.getNextFrame()).image;
      }

      final art = RunnerArt.test(
        await decode('atlas.webp'),
        await decode('backdrop.webp'),
      );
      return !shine
          ? art
          : art.dressed(
              effect: const RunnerEffectStyle('confetti', [
                Color(0xFFE5486B),
              ], shine: true),
            );
    }))!;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    RunnerRehearsal.enabled = true;
    RunnerRehearsal.ready = () => true;
  });
  tearDown(() {
    RunnerRehearsal.enabled = false;
    RunnerArt.useForTest(null);
  });

  testWidgets('it touches neither the run, its sound nor its dice', (
    tester,
  ) async {
    RunnerArt.useForTest(await _art(tester, shine: true));
    final it = await _pumpGame(tester);
    await _untilDone(tester);
    expect(it.runs, isEmpty);
    expect(it.sound.calls, isEmpty);
    expect(it.dice.rolls, 0);

    await tester.tap(_start);
    await tester.pump();
    // The run is the one these dice give, from its very beginning.
    final game = it.runs.single;
    expect(game.seed, Random(5).nextInt(CourseRandom.seeds));
    expect((game.distance, game.score, game.collected), (0, 0, 0));
    expect(it.dice.rolls, 1);
    expect(it.sound.calls, ['prepare', 'startMusic']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('nobody sees it, and nothing of it stays', (tester) async {
    RunnerArt.useForTest(await _art(tester, shine: true));
    Future<Uint8List> look() async => (await tester.runAsync(() async {
      final image = await captureImage(
        tester.element(find.byType(StageRunnerScreen)),
      );
      final bytes = await image.toByteData();
      image.dispose();
      return bytes!.buffer.asUint8List();
    }))!;

    // The menu without a rehearsal behind it.
    RunnerRehearsal.enabled = false;
    await _pumpGame(tester);
    await tester.pumpAndSettle();
    final bare = await look();
    await tester.pumpWidget(const SizedBox());

    RunnerRehearsal.enabled = true;
    await _pumpGame(tester);
    final rehearsal = _rehearsal(tester);
    final shown = <int>{};
    rehearsal.addListener(() => shown.add(rehearsal.step));
    while (!rehearsal.done) {
      final painted = shown.length;
      await tester.pump(const Duration(milliseconds: 16));
      if (shown.length > painted) {
        final now = await look();
        expect(listEquals(now, bare), isTrue, reason: 'step ${rehearsal.step}');
      }
    }
    expect(shown, {5, 6, 7});
    // No layer of it is left in the menu, no timer and no frame to come.
    await tester.pump();
    expect(
      tester.renderObject(
        find
            .descendant(
              of: find.byType(RunnerRehearsalStage),
              matching: find.byWidgetPredicate(
                (w) => w is CustomPaint && w.painter != null && w.child == null,
              ),
            )
            .first,
      ),
      paintsNothing,
    );
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    '"Vorhang auf" does not wait for it; the result goes on with it',
    (tester) async {
      RunnerArt.useForTest(await _art(tester));
      final it = await _pumpGame(tester);
      final rehearsal = _rehearsal(tester);
      await _pass(tester, 350);
      expect(rehearsal.done, isFalse);
      final steps = rehearsal.step;
      expect(steps, greaterThan(0));

      await tester.tap(_start);
      await tester.pump();
      final game = it.runs.single;
      await tester.pump(const Duration(milliseconds: 50));
      expect(game.distance, greaterThan(0));
      expect(find.byType(RunnerRehearsalStage), findsNothing);
      // Doing nothing ends the run soon; nothing was rehearsed meanwhile.
      while (find.byKey(const ValueKey('runner-stage')).evaluate().isNotEmpty) {
        expect(rehearsal.step, 0);
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(identical(_rehearsal(tester), rehearsal), isTrue);
      await _untilDone(tester);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('it waits while the menu is touched, scrolled or covered', (
    tester,
  ) async {
    RunnerArt.useForTest(await _art(tester));
    await _pumpGame(tester, size: const Size(390, 280));
    final rehearsal = _rehearsal(tester);
    await _pass(tester, 350);
    final step = rehearsal.step;
    expect(rehearsal.done, isFalse);

    // Inside the menu that scrolls, clear of the start button below it.
    final onMenu = tester.getCenter(find.byType(Scrollable).first);
    final finger = await tester.startGesture(onMenu);
    await _pass(tester, 1000);
    expect(rehearsal.step, step);
    await finger.up();
    await tester.flingFrom(onMenu, const Offset(0, -60), 900);
    // The menu coasts on for a while.
    await tester.pump(const Duration(milliseconds: 16));
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    expect(position.isScrollingNotifier.value, isTrue);
    while (position.isScrollingNotifier.value) {
      expect(rehearsal.step, step);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await _pass(tester, 180);
    expect(rehearsal.step, greaterThan(step));
    expect(rehearsal.done, isFalse);

    // A dialog in front.
    await tester.tap(find.byKey(const ValueKey('runner-settings')));
    await tester.pump();
    final covered = rehearsal.step;
    await _pass(tester, 2000);
    expect((rehearsal.done, rehearsal.step), (false, covered));
    await tester.tapAt(const Offset(200, 20));
    await tester.pump();
    await _untilDone(tester);
    await tester.pumpWidget(const SizedBox());
  });

  group('a stage', () {
    late RunnerArt art;
    late RunnerRehearsal rehearsal;
    var allowed = true, drawn = 0;

    /// Shows [rehearsal] for runs in [art] on a picture of [size].
    Future<void> show(
      WidgetTester tester,
      RunnerArt? art, {
      Size size = const Size(390, 700),
      bool ghosts = false,
    }) => tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox.fromSize(
            size: size,
            child: RunnerRehearsalStage(
              rehearsal: rehearsal,
              art: art,
              reducedMotion: false,
              ghosts: ghosts,
              child: const SizedBox(),
            ),
          ),
        ),
      ),
    );

    Future<void> prepare(WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      art = await _art(tester);
      final painter = stagePainterFor(
        StageRunner(seed: 1),
        art,
        rasterizeDecorations: true,
      );
      addTearDown(painter.dispose);
      allowed = true;
      drawn = 0;
      rehearsal = RunnerRehearsal(
        painter: (_) => painter,
        allowed: () => allowed,
      )..addListener(() => drawn++);
      addTearDown(rehearsal.dispose);
    }

    testWidgets('starts over for a new size, costume or ghosts', (
      tester,
    ) async {
      await prepare(tester);
      await show(tester, art);
      await _untilDone(tester);
      // Each picture shows and goes again.
      expect((rehearsal.step, drawn), (8, 6));
      // Built again with the same: nothing to do.
      await show(tester, art);
      await _pass(tester, 1000);
      expect((rehearsal.done, rehearsal.step, drawn), (true, 8, 6));

      await show(tester, art, size: const Size(700, 390));
      expect((rehearsal.done, rehearsal.step), (false, 0));
      await _untilDone(tester);
      final dressed = art.dressed();
      await show(tester, dressed, size: const Size(700, 390));
      expect((rehearsal.done, rehearsal.step), (false, 0));
      await _untilDone(tester);
      await show(tester, dressed, size: const Size(700, 390), ghosts: true);
      expect((rehearsal.done, rehearsal.step), (false, 0));
      await _untilDone(tester);
      expect(rehearsal.step, 9);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('only bakes its strips, as before, while its shaders are not '
        'translated, never are, or it is switched off', (tester) async {
      await prepare(tester);
      RunnerRehearsal.ready = () => null;
      await show(tester, art);
      // The strips wait for them, but not for ever.
      await _pass(tester, 4500);
      expect((rehearsal.done, rehearsal.step, drawn), (false, 0, 0));
      await _pass(tester, 4500);
      expect((rehearsal.done, rehearsal.step, drawn), (false, 5, 0));
      // Now they are.
      RunnerRehearsal.ready = () => true;
      await _untilDone(tester);
      expect((rehearsal.step, drawn), (8, 6));

      drawn = 0;
      RunnerRehearsal.ready = () => false;
      await show(tester, art.dressed());
      await _untilDone(tester);
      expect((rehearsal.step, drawn), (5, 0));

      // Nor before there are pictures.
      RunnerRehearsal.ready = () => true;
      await show(tester, null);
      await _untilDone(tester);
      expect((rehearsal.step, drawn), (5, 0));

      allowed = false;
      await show(tester, art.dressed());
      await _untilDone(tester);
      expect((rehearsal.step, drawn), (5, 0));
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('it shows every obstacle, pickup and the sheen', (tester) async {
    final art = await _art(tester, shine: true);
    final scenes = rehearsalScenes(art, ghosts: true);
    for (final scene in scenes) {
      expect({
        for (final o in scene.game.obstacles) o.kind,
      }, ObstacleKind.values.toSet());
      expect({
        for (final p in scene.game.pickups) p.kind,
      }, PickupKind.values.toSet());
      // All of them in the narrowest picture.
      for (final o in scene.game.obstacles) {
        expect(o.left - scene.game.distance, inInclusiveRange(0, 1.6));
      }
      expect(scene.fx.hasParticles && scene.fx.hasPopups, isTrue);
      expect(scene.fx.cheer, 0);
      // In mid-sweep, see [paintSheen].
      expect(scene.trail.time, inInclusiveRange(.2, .7));
      expect(scene.game.pickupPoints, 0);
    }
    expect(scenes.where((s) => s.game.over), hasLength(1));
    expect(scenes.where((s) => s.ghosts != null), hasLength(1));
    expect(rehearsalScenes(art), hasLength(3));
  });
}

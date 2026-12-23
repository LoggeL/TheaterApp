import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/games/data/runner_quality_preferences.dart';
import 'package:theater_app/features/games/domain/stage_runner.dart';
import 'package:theater_app/features/games/ui/runner_calm_trail.dart';
import 'package:theater_app/features/games/ui/runner_trail.dart';
import 'package:theater_app/features/games/ui/shine.dart';
import 'package:theater_app/features/games/ui/stage_runner_art.dart';
import 'package:theater_app/features/games/ui/stage_runner_screen.dart';
import 'package:theater_app/features/games/ui/stage_runner_sound.dart';

// The picture levels of the Bühnenlauf: they change the picture only, never
// the run, and only between runs.

class _Sound implements RunnerSound {
  final _enabled = ValueNotifier(false);
  @override
  ValueListenable<bool> get enabled => _enabled;
  @override
  void setEnabled(bool on) => _enabled.value = on;
  @override
  void prepare() {}
  @override
  void play(RunnerSfx sfx) {}
  @override
  void startMusic() {}
  @override
  void stopMusic() {}
  @override
  void dispose() => _enabled.dispose();
}

/// Counts layers; everything else is swallowed.
class _Layers implements Canvas {
  int count = 0;
  @override
  void saveLayer(Rect? bounds, Paint paint) => count++;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// A run's pictures: [count] of them, each [ms] apart, every [late]th one
/// [lateMs] instead.
RunnerPace _pace(
  double ms, {
  int count = 1200,
  int late = 0,
  double lateMs = 0,
}) {
  final pace = RunnerPace();
  for (var i = 1; i <= count; i++) {
    pace.frame(late > 0 && i % late == 0 ? lateMs : ms);
  }
  return pace;
}

final _even = _pace(16.7), _uneven = _pace(16.7, late: 10, lateMs: 34);

Future<void> _open(WidgetTester tester, ValueChanged<StageRunner> onRun) async {
  tester.view
    ..physicalSize = const Size(390, 844)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = AppController(
    localStore: MemoryLocalStore(),
    credentialStore: MemoryCredentialStore(),
  );
  await controller.startDemo();
  addTearDown(controller.dispose);
  final sound = _Sound();
  addTearDown(sound.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.build(Brightness.light),
      home: StageRunnerScreen(
        // Another one for every pass, or its settings would stay.
        key: UniqueKey(),
        controller: controller,
        random: Random(11),
        sound: sound,
        onRun: onRun,
        news: const [],
      ),
    ),
  );
  await tester.pumpAndSettle();
}

StageRunnerPainter _painter(WidgetTester tester) =>
    tester
            .widget<CustomPaint>(find.byKey(const ValueKey('runner-stage')))
            .painter!
        as StageRunnerPainter;

/// Everything of the game that counts, right now.
String _state(StageRunner g) => [
  g.time,
  g.distance,
  g.y,
  g.speed,
  g.score,
  g.meters,
  g.collected,
  g.over,
  g.hitBy,
  for (final o in g.obstacles) ...[o.kind, o.left, o.top, o.right, o.bottom],
  for (final p in g.pickups) ...[p.kind, p.x, p.y],
].join(' ');

void main() {
  setUpAll(() => initializeDateFormatting('de'));
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the same course and hands make the same run at every level', (
    tester,
  ) async {
    final runs = <RunnerQualityChoice, List<String>>{};
    for (final choice in RunnerQualityChoice.values) {
      SharedPreferences.setMockInitialValues({
        RunnerQualityPreferences.choiceKey: choice.name,
      });
      late StageRunner game;
      await _open(tester, (g) => game = g);
      await tester.tap(find.byKey(const ValueKey('runner-start')));
      await tester.pump();
      // The level is really the one drawn.
      final painter = _painter(tester), trail = painter.trail();
      expect(trail is RunnerCalmTrail, switch (choice) {
        RunnerQualityChoice.auto || RunnerQualityChoice.full => isFalse,
        _ => isTrue,
      });
      expect(
        painter.sceneryMotion(),
        choice != RunnerQualityChoice.sparse,
        reason: choice.name,
      );

      final hands = Random(5), states = runs[choice] = [];
      TestGesture? finger;
      const stage = Offset(195, 400);
      for (var frame = 0; frame < 1500 && !game.over; frame++) {
        if (hands.nextInt(14) == 0) {
          if (finger == null) {
            finger = await tester.startGesture(stage);
          } else {
            await finger.up();
            finger = null;
          }
        }
        await tester.pump(Duration(milliseconds: 12 + hands.nextInt(12)));
        states.add(_state(game));
      }
      await finger?.up();
      await tester.pumpWidget(const SizedBox());
    }
    final full = runs[RunnerQualityChoice.full]!;
    expect(full.length, greaterThan(100));
    for (final states in runs.values) {
      expect(states, full);
    }
  });

  testWidgets('a choice in the pause waits for the next run and is kept', (
    tester,
  ) async {
    await _open(tester, (g) => g.invincible = true);
    await tester.tap(find.byKey(const ValueKey('runner-start')));
    await tester.pump();
    final trail = _painter(tester).trail();
    await tester.tap(find.byKey(const ValueKey('runner-settings')));
    await tester.pumpAndSettle();
    String note() => tester
        .widget<Text>(find.byKey(const ValueKey('runner-quality-note')))
        .data!;
    expect(note(), contains('Ändert nur das Bild, nicht den Lauf.'));
    await tester.ensureVisible(find.text('Sparsam'));
    await tester.tap(find.text('Sparsam'));
    await tester.pumpAndSettle();
    expect(note(), contains('Geister nur als Umriss'));
    expect(note(), contains('Gilt ab dem nächsten Lauf.'));
    await tester.tap(find.text('Fertig'));
    await tester.pumpAndSettle();
    expect(_painter(tester).trail(), same(trail));
    expect(_painter(tester).sceneryMotion(), isTrue);

    await tester.tap(find.byKey(const ValueKey('runner-pause-restart')));
    await tester.pump();
    expect(_painter(tester).trail(), isA<RunnerCalmTrail>());
    expect(_painter(tester).sceneryMotion(), isFalse);
    expect(
      (await SharedPreferences.getInstance()).getString(
        RunnerQualityPreferences.choiceKey,
      ),
      'sparse',
    );
    await tester.pumpWidget(const SizedBox());
  });

  group('the calm trail', () {
    const style = RunnerEffectStyle('stars', [Color(0xFFFFFFFF)], shine: true);

    int left(RunnerTrail trail) {
      final game = StageRunner(random: Random(2))..holding = true;
      var alive = 0;
      for (var i = 0; i < 120; i++) {
        game.update(1 / 60);
        trail.update(1 / 60, game, style);
        alive += trail.life.where((l) => l > 0).length;
      }
      return alive;
    }

    test('leaves half as much, or nothing', () {
      final full = left(RunnerTrail(random: Random(1)));
      expect(full, greaterThan(300));
      expect(left(RunnerCalmTrail()) / full, closeTo(.5, .1));
      expect(left(RunnerCalmTrail(trail: false)), 0);
    });

    test('never draws the sheen’s layer', () {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawPaint(Paint());
      final image = recorder.endRecording().toImageSync(8, 8);
      addTearDown(image.dispose);
      const box = Rect.fromLTWH(0, 0, 8, 8);
      int layers(RunnerTrail trail) {
        final game = StageRunner(random: Random(2)), canvas = _Layers();
        for (var i = 0; i < 240; i++) {
          trail.update(1 / 60, game, style);
          paintSheen(canvas, image, box, box, trail.time);
        }
        return canvas.count;
      }

      expect(layers(RunnerTrail()), greaterThan(50));
      expect(layers(RunnerCalmTrail()), 0);
    });
  });

  group('the pace of a run', () {
    test('leaves out its start and its pauses', () {
      final pace = RunnerPace();
      for (var i = 0; i < RunnerPace.skipped; i++) {
        pace.frame(90);
      }
      for (var i = 0; i < 200; i++) {
        pace.frame(i % 5 == 0 ? 3000 : 16.7);
      }
      expect((pace.known, pace.median, pace.late), (true, 17, 0));
    });

    test('a short run says nothing', () {
      expect(_pace(33, count: RunnerPace.skipped + 100).known, isFalse);
    });

    test('knows 30 pictures a second from 60 and 120', () {
      expect(_pace(33.3).halved, isTrue);
      expect(_pace(16.7).halved, isFalse);
      expect(_pace(8.3).halved, isFalse);
      // A fast display that now and then takes a frame more is not uneven.
      expect(_pace(8.3, late: 5, lateMs: 16.7).late, 0);
      expect(_uneven.late, closeTo(.1, .01));
    });
  });

  group('"Automatisch"', () {
    Future<RunnerQualityPreferences> preferences() async {
      final it = RunnerQualityPreferences();
      addTearDown(it.dispose);
      await it.loaded;
      return it;
    }

    test('draws everything on a phone that keeps up', () async {
      final it = await preferences();
      expect(it.choice, RunnerQualityChoice.auto);
      for (var i = 0; i < 20; i++) {
        it.ran(_even);
        // One bad run in between changes nothing.
        if (i % 3 == 0) it.ran(_uneven);
        expect(it.quality, RunnerQuality.full);
      }
    });

    test('is calm after two uneven runs in a row and full again after three '
        'even ones, never sparse', () async {
      final it = await preferences()
        ..ran(_uneven);
      expect(it.quality, RunnerQuality.full);
      it.ran(_uneven);
      expect(it.quality, RunnerQuality.calm);
      for (var i = 0; i < 10; i++) {
        it.ran(_uneven);
      }
      expect(it.quality, RunnerQuality.calm);
      it
        ..ran(_even)
        ..ran(_even)
        ..ran(_uneven)
        ..ran(_even)
        ..ran(_even);
      expect(it.quality, RunnerQuality.calm);
      it.ran(_even);
      expect(it.quality, RunnerQuality.full);
    });

    test(
      'is calm at once at half the rate, and still after a restart',
      () async {
        (await preferences()).ran(_pace(33.3));
        await pumpEventQueue();
        final next = await preferences();
        expect(next.quality, RunnerQuality.calm);
        next
          ..setChoice(RunnerQualityChoice.full)
          ..ran(_pace(33.3));
        expect(next.quality, RunnerQuality.full, reason: 'chosen is chosen');
        await pumpEventQueue();
        expect((await preferences()).choice, RunnerQualityChoice.full);
      },
    );

    test('works without storage', () async {
      final it = RunnerQualityPreferences(
        loadPreferences: () => Future.error(StateError('none')),
      );
      addTearDown(it.dispose);
      await it.loaded;
      it
        ..ran(_pace(33.3))
        ..setChoice(RunnerQualityChoice.sparse);
      await pumpEventQueue();
      expect(it.quality, RunnerQuality.sparse);
    });
  });
}

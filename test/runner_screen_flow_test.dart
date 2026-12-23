import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/games/data/score_outbox.dart';
import 'package:theater_app/features/games/domain/stage_runner.dart';
import 'package:theater_app/features/games/ui/stage_runner_screen.dart';
import 'package:theater_app/features/games/ui/stage_runner_sound.dart';

import 'app_controller_test.dart' show TestServer, jsonResponse, signIn;

// The way through the game's page: the menu, a run and its pause, the result
// and back, and what is asked of the server on that way.

class _Sound implements RunnerSound, RunnerMusic {
  final _enabled = ValueNotifier(true);
  bool playing = false;
  @override
  ValueListenable<bool> get enabled => _enabled;
  @override
  void setEnabled(bool on) => _enabled.value = on;
  @override
  void prepare() {}
  @override
  void play(RunnerSfx sfx) {}
  @override
  void warmUp() {}
  @override
  void useTune(Uint8List? tune) {}
  @override
  void startMusic() => playing = true;
  @override
  void stopMusic() => playing = false;
  @override
  void pauseMusic() => playing = false;
  @override
  void resumeMusic() => playing = true;
  @override
  void dispose() => _enabled.dispose();
}

JsonMap _board([int best = 420]) => {
  'players': 1,
  'top': <JsonMap>[],
  'own': {
    'rank': 1,
    'personId': 3,
    'name': 'Ich',
    'score': best,
    'meters': 400,
    'at': '2026-09-10T18:00:00.000Z',
    'me': true,
  },
};

JsonMap _weekly({int used = 0}) => {
  'week': '2026-W37',
  'seed': 3141592653,
  'startsAt': '2026-09-06T22:00:00.000Z',
  'endsAt': '2026-09-13T22:00:00.000Z',
  'attempts': {'used': used, 'max': 3},
  'best': null,
  'leaderboard': <JsonMap>[],
  'ghosts': <JsonMap>[],
  'lastWeek': null,
};

JsonMap _wardrobe() => {
  'progress': {
    'meters': 1200,
    'earned': 1,
    'opened': 1,
    'crates': 0,
    'missionCrates': 0,
    'previousAt': 1000,
    'nextAt': 2500,
    'poolSize': 4,
    'complete': false,
    'dupes': true,
  },
  'catalog': {
    'kinds': ['character', 'backdrop', 'obstacles', 'fx'],
    'rarities': [
      {'id': 'hellblau', 'name': 'Hellblau', 'color': '#5E98D9', 'weight': 45},
    ],
    'departments': <JsonMap>[],
    'items': [
      for (final (id, kind, name) in [
        ('c0', 'character', 'Engel Logge'),
        ('b0', 'backdrop', 'Bühnenwand'),
        ('o0', 'obstacles', 'Requisitenlager'),
        ('f0', 'fx', 'Ohne Effekt'),
      ])
        {
          'id': id,
          'kind': kind,
          'name': name,
          'rarity': 'hellblau',
          'rarities': ['hellblau'],
          'default': true,
        },
    ],
  },
  'owned': ['c0', 'b0', 'o0', 'f0'],
  'selected': {
    'character': 'c0',
    'backdrop': 'b0',
    'obstacles': 'o0',
    'fx': 'f0',
  },
  'stats': {'rounds': 4, 'best': 420, 'meters': 1200},
};

/// Something the whole day adds up to, open and begun.
JsonMap _missions() => {
  'day': '2026-09-10',
  'missions': [
    {
      'slot': 'hard',
      'type': 'dailyPoints',
      'text': 'Hol heute insgesamt 1.100 Punkte',
      'target': 1100,
      'progress': 1050,
      'unit': 'Punkte',
      'scope': 'day',
      'reward': 1000,
    },
  ],
};

/// A server that answers everything the page asks and writes it down.
class _Server {
  _Server({List<String> features = const ['stageRunner']}) {
    server.data['capabilities'] = {'features': features};
    server.override = (request) {
      final path = request.url.path.replaceFirst(RegExp(r'/$'), '');
      final name = path.split('/').last;
      final monthly =
          name == 'leaderboard' && request.url.query.contains('month');
      final reply = switch (name) {
        'leaderboard' => _board(),
        'rounds' => {'roundId': 'r-${++rounds}', 'attempt': 1},
        'scores' => {'improved': false, 'leaderboard': _board()},
        'weekly' => _weekly(),
        'wardrobe' => _wardrobe(),
        'missions' => _missions(),
        _ => null,
      };
      if (reply == null) return null;
      final call = monthly ? 'monthly' : name;
      calls.add(call);
      return answer(call) ?? Future.value(jsonResponse(reply));
    };
  }

  final server = TestServer();
  final calls = <String>[];
  int rounds = 0;

  /// In place of the usual reply; null for that one.
  Future<http.Response>? Function(String call) answer = (_) => null;
}

void _lifecycle(WidgetTester tester, List<AppLifecycleState> states) =>
    states.forEach(tester.binding.handleAppLifecycleStateChanged);

class _Page {
  _Page(this.controller, this.sound, this.runs);
  final AppController controller;
  final _Sound sound;
  final List<StageRunner> runs;
}

Future<_Page> _open(
  WidgetTester tester,
  _Server server, {
  Size size = const Size(390, 844),
  double textScale = 1,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = server.server.controller();
  addTearDown(controller.dispose);
  await signIn(controller);
  final sound = _Sound();
  addTearDown(sound.dispose);
  final runs = <StageRunner>[];
  await tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.build(Brightness.light),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: StageRunnerScreen(
        controller: controller,
        random: Random(3),
        sound: sound,
        onRun: runs.add,
        news: const [],
      ),
    ),
  );
  await tester.pumpAndSettle();
  return _Page(controller, sound, runs);
}

Finder _key(String key) => find.byKey(ValueKey(key));

/// Whether the bar names the page [title].
void _expectTitle(String title) => expect(
  find.descendant(of: find.byType(AppBar), matching: find.text(title)),
  findsOneWidget,
);

Future<void> _start(WidgetTester tester) async {
  await tester.tap(_key('runner-start'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _untilResult(WidgetTester tester) async {
  for (
    var i = 0;
    i < 400 && find.text('Der Vorhang fällt!').evaluate().isEmpty;
    i++
  ) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pump();
  expect(find.text('Der Vorhang fällt!'), findsOneWidget);
}

void main() {
  setUpAll(() => initializeDateFormatting('de'));
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('the pause', () {
    testWidgets('and the stage count a mission of the day as the menu does', (
      tester,
    ) async {
      final page = await _open(
        tester,
        _Server(features: ['stageRunner', 'runnerUnlocks', 'runnerMissions']),
      );
      await _start(tester);
      page.runs.single.invincible = true;
      await tester.pump(const Duration(milliseconds: 100));
      final now = 1050 + page.runs.single.score;
      expect(
        find.descendant(
          of: _key('runner-mission-live'),
          matching: find.text(
            'Mission: ${now ~/ 1000}.0${now % 1000}/1.100 Pkt.',
          ),
        ),
        findsOneWidget,
      );
      await tester.tap(_key('runner-pause-button'));
      await tester.pump();
      expect(find.textContaining('/1.100 Punkte'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('leaves the missions their room at large text', (tester) async {
      final page = await _open(
        tester,
        _Server(features: ['stageRunner', 'runnerUnlocks', 'runnerMissions']),
        size: const Size(320, 640),
        textScale: 2,
      );
      await _start(tester);
      page.runs.single.invincible = true;
      await tester.pump(const Duration(milliseconds: 100));
      // The count on the stage gets smaller there, it is not cut.
      final live = find.textContaining('/1.100 Pkt.');
      expect(
        tester.renderObject<RenderParagraph>(live).didExceedMaxLines,
        isFalse,
      );
      expect(tester.getRect(live).right, lessThanOrEqualTo(320));
      await tester.tap(_key('runner-pause-button'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      final text = tester.getRect(
        find.text('Hol heute insgesamt 1.100 Punkte'),
      );
      final count = tester.getRect(find.textContaining('/1.100 Punkte'));
      expect(text.width, greaterThan(160));
      expect(count.top, greaterThanOrEqualTo(text.bottom));
      expect(count.right, lessThanOrEqualTo(320));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('leads into the menu after asking, without a result', (
      tester,
    ) async {
      final server = _Server();
      final page = await _open(tester, server);
      await _start(tester);
      page.runs.single.invincible = true;
      await tester.tap(_key('runner-pause-button'));
      await tester.pump();

      // Asked first; "Weiterspielen" leaves the run waiting.
      await tester.tap(_key('runner-pause-menu'));
      await tester.pumpAndSettle();
      expect(find.text('Lauf abbrechen?'), findsOneWidget);
      await tester.tap(find.text('Weiterspielen'));
      await tester.pumpAndSettle();
      expect(_key('runner-paused'), findsOneWidget);

      await tester.tap(_key('runner-pause-menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(_key('runner-paused'), findsNothing);
      expect(_key('runner-start'), findsOneWidget);
      _expectTitle('Bühnenlauf');
      expect(page.sound.playing, isFalse);
      expect(server.calls, isNot(contains('scores')));

      // And from there into the next run.
      await _start(tester);
      expect(page.runs, hasLength(2));
      expect(_key('runner-paused'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('offers no way out of a ranked attempt', (tester) async {
      final server = _Server(features: ['stageRunner', 'runnerWeekly']);
      final page = await _open(tester, server);
      await tester.tap(_key('runner-weekly'));
      await tester.pumpAndSettle();
      await tester.tap(_key('weekly-ranked'));
      await tester.pumpAndSettle();
      await tester.tap(_key('weekly-confirm-start'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      page.runs.single.invincible = true;
      await tester.tap(_key('runner-pause-button'));
      await tester.pump();
      expect(_key('runner-resume'), findsOneWidget);
      expect(_key('runner-pause-restart'), findsNothing);
      expect(_key('runner-pause-menu'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('names the keys only to whoever has some', (tester) async {
      final page = await _open(tester, _Server());
      await _start(tester);
      page.runs.single.invincible = true;
      await tester.tap(_key('runner-pause-button'));
      await tester.pump();
      expect(_key('runner-pause-keys'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(_key('runner-pause-keys'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets(
      'a computer always has keys',
      (tester) async {
        final page = await _open(tester, _Server());
        await _start(tester);
        page.runs.single.invincible = true;
        await tester.tap(_key('runner-pause-button'));
        await tester.pump();
        expect(_key('runner-pause-keys'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );
  });

  group('the result', () {
    testWidgets('has its own title and a visible way into the menu', (
      tester,
    ) async {
      await _open(tester, _Server());
      _expectTitle('Bühnenlauf');
      expect(_key('runner-to-menu'), findsNothing);
      await _start(tester);
      _expectTitle('Bühnenlauf');
      await _untilResult(tester);
      _expectTitle('Ergebnis');
      expect(find.text('Zum Menü'), findsOneWidget);
      await tester.tap(_key('runner-to-menu'));
      await tester.pumpAndSettle();
      expect(_key('runner-start'), findsOneWidget);
      _expectTitle('Bühnenlauf');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('fits its bar on a small phone with large text', (
      tester,
    ) async {
      await _open(tester, _Server(), size: const Size(320, 568), textScale: 2);
      await _start(tester);
      await _untilResult(tester);
      _expectTitle('Ergebnis');
      expect(find.byTooltip('Zum Menü'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(_key('runner-to-menu'));
      await tester.pumpAndSettle();
      expect(_key('runner-start'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('the settings lead to the rules', (tester) async {
    await _open(tester, _Server());
    await tester.tap(_key('runner-settings'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(_key('runner-settings-rules'));
    await tester.tap(_key('runner-settings-rules'));
    await tester.pumpAndSettle();
    expect(_key('runner-rules-sheet'), findsOneWidget);
    await tester.tapAt(const Offset(200, 10));
    await tester.pumpAndSettle();
    expect(_key('runner-rules-sheet'), findsNothing);
    await tester.tap(find.text('Fertig'));
    await tester.pumpAndSettle();
    expect(_key('runner-settings-sheet'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a wardrobe that did not come says so and loads again', (
    tester,
  ) async {
    final server = _Server(features: ['stageRunner', 'runnerUnlocks']);
    var offline = true;
    server.answer = (call) => call == 'wardrobe' && offline
        ? Future.error(http.ClientException('offline'))
        : null;
    await _open(tester, server);
    expect(_key('runner-wardrobe-retry'), findsOneWidget);
    expect(find.bySemanticsLabel('Wird geladen'), findsNothing);

    // Still away: it says so again.
    await tester.tap(_key('runner-wardrobe-retry'));
    await tester.pumpAndSettle();
    expect(_key('runner-wardrobe-retry'), findsOneWidget);
    expect(server.calls.where((c) => c == 'wardrobe'), hasLength(2));

    // Back in the app with a connection it comes by itself.
    offline = false;
    _lifecycle(tester, const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);
    await tester.pumpAndSettle();
    expect(_key('runner-wardrobe-retry'), findsNothing);
    expect(server.calls.where((c) => c == 'wardrobe'), hasLength(3));
    await tester.pumpWidget(const SizedBox());
  });

  group('after a run', () {
    const features = [
      'stageRunner',
      'runnerMonthlyLeaderboard',
      'runnerWeekly',
      'runnerUnlocks',
    ];
    const quiet = StageRunnerScreen.quietBeforeLoads;
    const later = ['monthly', 'wardrobe'];

    testWidgets('the points go first, the menu’s cards follow one after the '
        'other once nobody touches the page', (tester) async {
      final server = _Server(features: features);
      await _open(tester, server);
      server.calls.clear();
      await _start(tester);
      final replies = <Completer<http.Response>>[];
      server.answer = (call) {
        if (!later.contains(call)) return null;
        replies.add(Completer());
        return replies.last.future;
      };
      await _untilResult(tester);
      await tester.pump(const Duration(milliseconds: 100));
      expect(server.calls, ['rounds', 'scores']);

      // A finger on the page: nothing, however long it stays, nor right
      // after it.
      final finger = await tester.startGesture(const Offset(200, 300));
      await tester.pump(quiet * 3);
      await finger.up();
      await tester.pump(quiet ~/ 2);
      expect(server.calls, ['rounds', 'scores']);

      await tester.pump(quiet);
      expect(server.calls, ['rounds', 'scores', 'monthly']);
      await tester.pump(quiet * 2);
      expect(server.calls, hasLength(3), reason: 'one at a time');
      replies.single.complete(jsonResponse(_board()));
      await tester.pump();
      await tester.pump();
      expect(server.calls, ['rounds', 'scores', ...later]);
      replies.last.complete(jsonResponse(_wardrobe()));
      await tester.pumpAndSettle();
      await tester.pump(quiet * 3);
      expect(server.calls, hasLength(4));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a quick "Nochmal" is not disturbed; its result brings what '
        'was left', (tester) async {
      final server = _Server(features: features);
      final page = await _open(tester, server);
      server.calls.clear();
      await _start(tester);
      await _untilResult(tester);
      await tester.pump(quiet ~/ 2);
      await tester.tap(find.text('Nochmal'));
      await tester.pump();
      page.runs.last.invincible = true;
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(server.calls, ['rounds', 'scores', 'rounds']);
      page.runs.last.invincible = false;
      // Without a connection for this one, the first run still counts.
      server.answer = (call) => call == 'scores'
          ? Future.error(http.ClientException('offline'))
          : null;
      await _untilResult(tester);
      await tester.pump(quiet);
      await tester.pumpAndSettle();
      expect(server.calls, ['rounds', 'scores', 'rounds', 'scores', ...later]);
      expect(runnerScoreOutbox(page.controller).waiting, 1);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the opened wardrobe loads itself, not twice', (tester) async {
      final server = _Server(features: features);
      await _open(tester, server);
      await _start(tester);
      await _untilResult(tester);
      server.calls.clear();
      await tester.tap(_key('runner-wardrobe'));
      await tester.pumpAndSettle();
      expect(server.calls.where((c) => c == 'wardrobe'), hasLength(1));
      await tester.pump(quiet * 3);
      expect(server.calls, isNot(contains('monthly')), reason: 'covered');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pump(quiet * 2);
      await tester.pumpAndSettle();
      expect(server.calls.where((c) => c == 'wardrobe'), hasLength(1));
      expect(server.calls, contains('monthly'));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('points cut off by leaving the app are sent again on return, '
        'also once the next run plays', (tester) async {
      final server = _Server();
      final page = await _open(tester, server);
      final outbox = runnerScoreOutbox(page.controller);
      final sending = <Completer<http.Response>>[];
      server.answer = (call) {
        if (call != 'scores' || sending.isNotEmpty) return null;
        sending.add(Completer());
        return sending.last.future;
      };
      await _start(tester);
      await _untilResult(tester);
      expect(server.calls.where((c) => c == 'scores'), hasLength(1));

      await tester.tap(find.text('Nochmal'));
      await tester.pump();
      page.runs.last.invincible = true;
      _lifecycle(tester, const [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]);
      await tester.pump();
      expect(outbox.waiting, 0, reason: 'still under way');
      // Only now the request turns out to be dead.
      sending.single.completeError(http.ClientException('connection lost'));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(server.calls.where((c) => c == 'scores'), hasLength(2));
      expect(outbox.waiting, 0);
      expect(outbox.lastResult, isNotNull);
      await tester.pumpWidget(const SizedBox());
    });
  });
}

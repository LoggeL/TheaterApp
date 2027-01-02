import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/data/demo_data.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/scripts/scripts.dart';

import 'app_controller_test.dart' show signIn;
import 'script_server_fixture.dart' show ScriptServer, playId;

ScriptCue _cue(
  String id,
  String scene,
  int ordinal,
  String kind,
  String text, [
  List<String> roles = const [],
]) => ScriptCue.fromJson({
  'id': id,
  'sceneId': scene,
  'ordinal': ordinal,
  'category': kind,
  'role': roles.join(' & '),
  'roles': roles,
  'text': text,
});

final script = ScriptDocument(
  productionId: 'romeo',
  revision: 'r1',
  roles: const [
    ScriptRole(id: 'ROMEO', name: 'Romeo', personId: 7),
    ScriptRole(id: 'JULIA', name: 'Julia'),
    ScriptRole(id: 'AMME', name: 'Amme'),
    ScriptRole(id: 'ALLE', name: 'Alle'),
  ],
  scenes: const [
    ScriptScene(id: '1', title: 'Balkon', ordinal: 0),
    ScriptScene(id: '2', title: 'Gruft', ordinal: 1),
  ],
  cues: [
    _cue('s1', '1', 0, 'scene', 'Balkon'),
    _cue('d1', '1', 1, 'direction', 'Nacht. Romeo unter dem Balkon.'),
    _cue('r1', '1', 2, 'dialogue', 'Doch still, was schimmert dort?', [
      'ROMEO',
    ]),
    _cue('j1', '1', 3, 'dialogue', 'Ach, Romeo!', ['JULIA']),
    _cue('l1', '1', 4, 'lighting', 'Mondlicht.'),
    _cue('d2', '1', 5, 'direction', 'Er tritt näher.'),
    _cue('r2', '1', 6, 'dialogue', 'Sie spricht!', ['ROMEO']),
    _cue('r3', '1', 7, 'dialogue', 'O sprich noch einmal.', ['ROMEO']),
    _cue('b1', '1', 8, 'dialogue', 'Gute Nacht!', ['ROMEO', 'JULIA']),
    _cue('s2', '2', 9, 'scene', 'Gruft'),
    _cue('a1', '2', 10, 'dialogue', 'Es ist vorbei.', ['AMME']),
    _cue('all', '2', 11, 'dialogue', 'Weh uns!', ['ALLE']),
  ],
);

void main() {
  group('cue cards', () {
    test('show the line before, directions between and no technique', () {
      final cards = learnCards(script, {'ROMEO'});
      expect(cards.map((c) => c.line.id), ['r1', 'r2', 'r3', 'b1', 'all']);
      // Scene start: no prompt, the opening direction as context.
      expect(cards[0].prompt, isNull);
      expect(cards[0].directions.map((c) => c.id), ['d1']);
      // The light cue is skipped, the direction stays.
      expect(cards[1].prompt?.id, 'j1');
      expect(cards[1].directions.map((c) => c.id), ['d2']);
      expect(cards[1].promptIsOwn, isFalse);
      // Two own lines in a row: the first is the cue for the second.
      expect(cards[2].prompt?.id, 'r2');
      expect(cards[2].promptIsOwn, isTrue);
    });

    test('a shared line counts for each speaker, case-insensitively', () {
      expect(learnCards(script, {'julia'}).map((c) => c.line.id), [
        'j1',
        'b1',
        'all',
      ]);
    });

    test('group lines are optional and scenes filter the cards', () {
      final cards = learnCards(script, {'AMME'});
      expect(cards.map((c) => c.line.id), ['a1', 'all']);
      expect(cards.last.group, isTrue);
      expect(cards.last.prompt?.id, 'a1');
      expect(
        learnCards(script, {
          'AMME',
        }, includeGroups: false).map((c) => c.line.id),
        ['a1'],
      );
      expect(
        learnCards(script, {'ROMEO'}, sceneIds: {'2'}).map((c) => c.line.id),
        ['all'],
      );
      expect(learnCards(script, {}), isEmpty);
      expect(hasGroupLines(script), isTrue);
      expect(isGroupSpeaker('alle  anderen'), isTrue);
      expect(isGroupSpeaker('ENSEMBLE 3'), isFalse);
    });
  });

  test('the first-letter hint keeps punctuation and umlauts', () {
    expect(initialsHint('Das würde mich glücklich machen.'), 'D w m g m.');
    expect(
      initialsHint('Ein Knopf.  Zwei Bonbons – und gibt’s Ärger?'),
      'E K. Z B – u g Ä?',
    );
  });

  group('progress', () {
    final line = script.cues.firstWhere((c) => c.id == 'r1');

    test('known lines climb, missed lines fall back, edits start over', () {
      var progress = const LearnProgress();
      expect(progress.of(line).isNew, isTrue);
      for (var i = 0; i < 4; i++) {
        progress = progress.rate(line, known: true);
      }
      expect(progress.of(line).box, LearnProgress.masteredBox);
      expect(progress.of(line).mastered, isTrue);
      progress = progress.rate(line, known: false);
      expect(progress.of(line).box, 0);
      expect(progress.of(line).seen, 5);
      expect(progress.of(line).known, 4);
      // Survives a round trip through the stored preferences.
      final restored = LearnProgress.fromJson(progress.toJson());
      expect(restored.of(line).seen, 5);
      // A changed text in a new script version counts as new.
      final edited = _cue('r1', '1', 2, 'dialogue', 'Doch still!', ['ROMEO']);
      expect(restored.of(edited).isNew, isTrue);
    });

    test('weak lines come first and known ones can be skipped', () {
      final cards = learnCards(script, {'ROMEO'});
      final progress = const LearnProgress()
          .rate(cards[0].line, known: true)
          .rate(cards[0].line, known: true)
          .rate(cards[0].line, known: true)
          .rate(cards[1].line, known: true)
          .rate(cards[2].line, known: false);
      expect(learnQueue(cards, progress).map((c) => c.line.id), [
        'r1',
        'r2',
        'r3',
        'b1',
        'all',
      ]);
      expect(
        learnQueue(
          cards,
          progress,
          order: LearnOrder.weakFirst,
        ).map((c) => c.line.id),
        ['r3', 'b1', 'all', 'r2', 'r1'],
      );
      expect(
        learnQueue(cards, progress, skipMastered: true).map((c) => c.line.id),
        ['r2', 'r3', 'b1', 'all'],
      );
      expect(progress.summary(cards), (fresh: 2, weak: 2, mastered: 1));
    });

    test('a missed card comes back a few cards later', () {
      final cards = learnCards(script, {'ROMEO'});
      final session = LearnSession(cards);
      session.answer(known: false);
      expect(session.length, cards.length + 1);
      final order = <String>[];
      while (!session.finished) {
        order.add(session.current!.line.id);
        session.answer(known: true);
      }
      expect(order, ['r2', 'r3', 'b1', 'r1', 'all']);
      expect(session.missed.single.line.id, 'r1');
      expect((session.known, session.again), (5, 1));
    });
  });

  test('default roles come from the cast list, then from the reader', () {
    expect(
      LearnPreferences.read(
        {},
        'romeo',
        roles: script.roles,
        personId: 7,
      ).roles,
      {'ROMEO'},
    );
    expect(
      LearnPreferences.read(
        {
          'reader.romeo.roles': ['JULIA'],
        },
        'romeo',
        roles: script.roles,
      ).roles,
      {'JULIA'},
    );
    expect(
      LearnPreferences.read(
        {
          'learn.romeo.roles': ['AMME'],
        },
        'romeo',
        roles: script.roles,
        personId: 7,
      ).roles,
      {'AMME'},
    );
  });

  group('screen', () {
    const productionId = DemoData.mainProductionId;

    Future<AppController> demo(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = AppController(
        localStore: MemoryLocalStore(),
        credentialStore: MemoryCredentialStore(),
      );
      await controller.init();
      await controller.startDemo();
      return controller;
    }

    Future<void> open(WidgetTester tester, AppController controller) async {
      await tester.pumpWidget(
        MaterialApp(
          home: LineLearningScreen(
            controller: controller,
            productionId: productionId,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> close(WidgetTester tester, AppController controller) async {
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    }

    testWidgets('asks for a role when none is known', (tester) async {
      final controller = await demo(tester);
      await open(tester, controller);
      expect(find.text('Keine Rolle gewählt'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('learn-start')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('learn-role-LENA')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Übernehmen'));
      await tester.pumpAndSettle();
      expect(controller.preferences['learn.$productionId.roles'], ['LENA']);
      expect(find.text('Lernen'), findsOneWidget);
      expect(find.textContaining(RegExp(r'^\d+ Repliken$')), findsWidgets);
      await close(tester, controller);
    });

    testWidgets('hides the line, gives hints and saves the rating', (
      tester,
    ) async {
      final controller = await demo(tester);
      await controller.setPreference('reader.$productionId.roles', ['LENA']);
      await open(tester, controller);
      expect(find.text('Lena'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('learn-start')));
      await tester.pumpAndSettle();

      // The first Lena line opens the scene: no prompt, own text hidden.
      expect(find.text('SZENENBEGINN'), findsOneWidget);
      expect(find.text('Sag bitte, dass du den Schlüssel hast.'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('learn-own-line')));
      await tester.pumpAndSettle();
      expect(find.text('S b, d d d S h.'), findsOneWidget);
      expect(find.byKey(const ValueKey('learn-known')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('learn-reveal')));
      await tester.pumpAndSettle();
      expect(
        find.text('Sag bitte, dass du den Schlüssel hast.'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('learn-known')));
      await tester.pumpAndSettle();

      // The next card shows Oskar's line as the cue.
      expect(find.text('STICHWORT · Oskar'), findsOneWidget);
      expect(
        find.text('Ich habe Kaffee. Das ist fast dasselbe.'),
        findsOneWidget,
      );
      expect(
        find.text('Nur wenn Kaffee neuerdings Schlösser öffnet.'),
        findsNothing,
      );
      final progress = LearnProgress.fromJson(
        controller.preferences['learn.$productionId.progress'],
      );
      expect(progress.lines.values.single.box, 1);

      // Closing the drill returns to the overview with the new count.
      await tester.tap(find.byTooltip('Durchgang beenden'));
      await tester.pumpAndSettle();
      expect(find.text('sitzen'), findsOneWidget);
      await close(tester, controller);
    });

    testWidgets('scenes can be left out for a rehearsal', (tester) async {
      final controller = await demo(tester);
      await controller.setPreference('learn.$productionId.roles', ['LENA']);
      await open(tester, controller);
      await tester.tap(find.text('Keine'));
      await tester.pumpAndSettle();
      expect(find.text('Keine Repliken in dieser Auswahl'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('learn-scene-2')));
      await tester.pumpAndSettle();
      expect(controller.preferences['learn.$productionId.scenes'], ['2']);
      await tester.tap(find.byKey(const ValueKey('learn-start')));
      await tester.pumpAndSettle();
      expect(find.text('Hinter dem Vorhang'), findsOneWidget);
      expect(find.text('STICHWORT · Mira'), findsOneWidget);
      await close(tester, controller);
    });

    testWidgets(
      'a round ends with its weak lines, saved for this screen only',
      (tester) async {
        final controller = await demo(tester);
        await controller.setPreference('learn.$productionId.roles', ['LENA']);
        await controller.setPreference('learn.$productionId.scenes', ['2']);
        await open(tester, controller);
        var notified = 0;
        controller.addListener(() => notified++);
        Future<void> tap(String key) async {
          await tester.tap(find.byKey(ValueKey(key)));
          await tester.pumpAndSettle();
        }

        await tap('learn-start');
        await tap('learn-reveal');
        await tap('learn-again');
        while (find
            .byKey(const ValueKey('learn-reveal'))
            .evaluate()
            .isNotEmpty) {
          await tap('learn-reveal');
          await tap('learn-known');
        }
        expect(find.text('Durchgang geschafft.'), findsOneWidget);
        expect(find.text('1 schwache Replik'), findsOneWidget);
        await tap('learn-repeat-missed');
        expect(find.text('1 / 1'), findsOneWidget);
        await tap('learn-reveal');
        await tap('learn-known');
        expect(find.byKey(const ValueKey('learn-repeat-missed')), findsNothing);
        await tap('learn-overview');
        expect(find.byKey(const ValueKey('learn-start')), findsOneWidget);
        final progress = LearnProgress.fromJson(
          controller.preferences['learn.$productionId.progress'],
        );
        expect(progress.lines, isNotEmpty);
        expect(notified, 0);
        await close(tester, controller);
      },
    );

    for (final size in const [Size(320, 640), Size(640, 320)]) {
      testWidgets('fits $size with text twice as large', (tester) async {
        final controller = await demo(tester);
        await controller.setPreference('learn.$productionId.roles', ['LENA']);
        tester.view.physicalSize = size;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await open(tester, controller);
        final page = find.byType(CustomScrollView);
        for (var i = 0; i < 6; i++) {
          await tester.drag(page, const Offset(0, -200));
          await tester.pumpAndSettle();
        }
        await tester.drag(page, const Offset(0, 5000));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('learn-roles')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Übernehmen'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('learn-start')));
        await tester.pumpAndSettle();
        // The buttons leave room for the text.
        expect(
          tester.getSize(page).height,
          greaterThan(size.height * (size.width > size.height ? .4 : .5)),
        );
        await tester.drag(page, const Offset(0, -300));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('learn-reveal')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('learn-known')));
        await tester.pumpAndSettle();
        // The next card starts at its top.
        expect(find.textContaining('STICHWORT').hitTestable(), findsOneWidget);
        await close(tester, controller);
      });
    }

    testWidgets('the production card and the reader menu open it', (
      tester,
    ) async {
      final controller = await demo(tester);
      await controller.setPreference('reader.$productionId.roles', ['LENA']);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ProductionsScreen(controller: controller)),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.byKey(
        const ValueKey('production-learn.$productionId'),
      );
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.byType(LineLearningScreen), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        MaterialApp(
          home: ScriptReaderScreen(
            controller: controller,
            productionId: productionId,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Weitere Aktionen'));
      await tester.pumpAndSettle();
      expect(find.byType(LineLearningScreen), findsNothing);
      await tester.tap(find.text('Text lernen'));
      await tester.pumpAndSettle();
      expect(find.byType(LineLearningScreen), findsOneWidget);
      await close(tester, controller);
    });
  });

  group('partial and evolving editions', () {
    ScriptServer serverWithScenes(int count) {
      final server = ScriptServer()..edition = count;
      server.published = count;
      server.scenes = [
        {'id': '1', 'number': '1', 'title': 'Am Steg', 'ordinal': 0},
        if (count >= 2)
          {'id': 's-2', 'number': '2', 'title': 'In der Küche', 'ordinal': 1},
        if (count >= 3)
          {'id': 's-3', 'number': '3', 'title': 'Am Bahnhof', 'ordinal': 2},
      ];
      server.lines = [
        {
          'id': 'lena-1',
          'sceneId': '1',
          'category': 'dialogue',
          'roles': ['LENA'],
          'text': 'Wo ist der Schlüssel?',
        },
        {
          'id': 'oskar-1',
          'sceneId': '1',
          'category': 'dialogue',
          'roles': ['r-2'],
          'text': 'Unter der Matte.',
        },
        if (count >= 2)
          {
            'id': 'lena-2',
            'sceneId': 's-2',
            'category': 'dialogue',
            'roles': ['LENA'],
            'text': 'Da liegt kein Schlüssel.',
          },
        if (count >= 3)
          {
            'id': 'lena-3',
            'sceneId': 's-3',
            'category': 'dialogue',
            'roles': ['LENA'],
            'text': 'Der Zug fährt ab.',
          },
      ];
      server.describe(playId, {
        'scriptEdition': count,
        'revision': 'script-v2-$count',
      });
      return server;
    }

    Future<AppController> signedInController(
      WidgetTester tester,
      ScriptServer server,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = server.controller();
      await signIn(controller);
      await controller.setPreference('learn.$playId.roles', ['LENA']);
      return controller;
    }

    testWidgets(
      'cached Edition 1 auto-fetches Edition 2 on open and reacts to scriptStamp updates',
      (tester) async {
        final server = serverWithScenes(1);
        final controller = await signedInController(tester, server);
        // Cache Edition 1 locally.
        await controller.loadScript(playId);
        expect(controller.scripts[playId]!.scenes.length, 1);

        // Server advances to Edition 2 and snapshot refreshes before opening Lernmodus.
        server
          ..edition = 2
          ..published = 2
          ..scenes = serverWithScenes(2).scenes
          ..lines = serverWithScenes(2).lines
          ..describe(playId, {'scriptEdition': 2, 'revision': 'script-v2-2'});
        await controller.refresh(silent: true);

        // Cached script still has only scene 1 until LineLearningScreen checks for updates.
        expect(controller.scripts[playId]!.scenes.length, 1);
        await tester.pumpWidget(
          MaterialApp(
            home: LineLearningScreen(
              controller: controller,
              productionId: playId,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('learn-scene-1')), findsOneWidget);
        expect(find.byKey(const ValueKey('learn-scene-s-2')), findsOneWidget);

        // While open on setup, Edition 3 arrives via snapshot refresh.
        server
          ..edition = 3
          ..published = 3
          ..scenes = serverWithScenes(3).scenes
          ..lines = serverWithScenes(3).lines
          ..describe(playId, {'scriptEdition': 3, 'revision': 'script-v2-3'});
        await controller.refresh(silent: true);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('learn-scene-s-3')), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        controller.dispose();
      },
    );

    testWidgets(
      'mid-drill script update is deferred until the drill finishes and keeps existing progress',
      (tester) async {
        final server = serverWithScenes(1);
        final controller = await signedInController(tester, server);
        await controller.loadScript(playId);

        await tester.pumpWidget(
          MaterialApp(
            home: LineLearningScreen(
              controller: controller,
              productionId: playId,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Start drill on Edition 1 (1 card for Lena).
        await tester.tap(find.byKey(const ValueKey('learn-start')));
        await tester.pumpAndSettle();
        expect(find.text('1 / 1'), findsOneWidget);

        // While drilling, Edition 2 arrives on the server and snapshot refreshes.
        server
          ..edition = 2
          ..published = 2
          ..scenes = serverWithScenes(2).scenes
          ..lines = serverWithScenes(2).lines
          ..describe(playId, {'scriptEdition': 2, 'revision': 'script-v2-2'});
        await controller.refresh(silent: true);
        await tester.pumpAndSettle();

        // Active drill stays intact (still 1 / 1 on scene 1).
        expect(find.text('1 / 1'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('learn-reveal')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('learn-known')));
        await tester.pumpAndSettle();
        expect(find.text('Durchgang geschafft.'), findsOneWidget);

        // Returning to overview applies Edition 2 and keeps scene 1 progress.
        await tester.tap(find.byKey(const ValueKey('learn-overview')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('learn-scene-1')), findsOneWidget);
        expect(find.byKey(const ValueKey('learn-scene-s-2')), findsOneWidget);
        final progress = LearnProgress.fromJson(
          controller.preferences['learn.$playId.progress'],
        );
        final doc = controller.scripts[playId]!;
        final lena1 = doc.cues.firstWhere((c) => c.id == 'lena-1');
        final lena2 = doc.cues.firstWhere((c) => c.id == 'lena-2');
        expect(progress.of(lena1).box, 1);
        expect(progress.of(lena2).isNew, isTrue);

        await tester.pumpWidget(const SizedBox.shrink());
        controller.dispose();
      },
    );

    testWidgets(
      'stale scene filter falls back to all scenes in memory without overwriting preference, while empty stays empty',
      (tester) async {
        final server = serverWithScenes(2);
        final controller = await signedInController(tester, server);
        await controller.loadScript(playId);

        // Stale selection: points only to a dropped scene.
        await controller.setPreference('learn.$playId.scenes', ['dropped']);
        await tester.pumpWidget(
          MaterialApp(
            home: LineLearningScreen(
              controller: controller,
              productionId: playId,
            ),
          ),
        );
        await tester.pumpAndSettle();
        // Falls back to all scenes in memory (2 Lena lines) without touching stored pref.
        expect(find.text('2 Repliken'), findsOneWidget);
        expect(controller.preferences['learn.$playId.scenes'], ['dropped']);

        // Explicit empty selection ("Keine") must remain empty.
        await tester.pumpWidget(const SizedBox.shrink());
        await controller.setPreference('learn.$playId.scenes', <String>[]);
        await tester.pumpWidget(
          MaterialApp(
            home: LineLearningScreen(
              controller: controller,
              productionId: playId,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Keine Repliken in dieser Auswahl'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        controller.dispose();
      },
    );
  });
}

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/rehearsal/rehearsal.dart';
import 'package:theater_app/features/scripts/data/script_pdf_exporter.dart';
import 'package:theater_app/features/scripts/scripts.dart';
import 'package:theater_app/features/scripts/ui/widgets/cue_card.dart';

import 'app_controller_test.dart' show fixedNow, jsonResponse, signIn;
import 'script_server_fixture.dart';

const _lena = 'Wo ist der Schlüssel?';

Future<AppController> _open(
  WidgetTester tester,
  ScriptServer server, {
  Map<String, Object?> prefs = const {},
}) async {
  tester.view.physicalSize = const Size(500, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = server.controller();
  await signIn(controller);
  await controller.loadScript(playId);
  await controller.setPreference(ReaderPreferences.hintCueActionsKey, true);
  for (final MapEntry(:key, :value) in prefs.entries) {
    await controller.setPreference('reader.$playId.$key', value);
  }
  await tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.build(Brightness.light),
      home: ScriptReaderScreen(controller: controller, productionId: playId),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

Future<void> _close(WidgetTester tester, AppController controller) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox.shrink());
  controller.dispose();
}

/// Serves the script as the old service had it: no edition, no numbers.
void _asLegacy(ScriptServer server) => server.override = (request) {
  if (!request.url.path.replaceFirst(RegExp(r'/$'), '').endsWith('/script')) {
    return null;
  }
  final document = {...server.document}..remove('edition');
  document['scenes'] = [
    for (final scene in jsonList(document['scenes']).map(jsonMap))
      {...scene}..remove('number'),
  ];
  return Future.value(jsonResponse(document));
};

const _notes = {
  'notes': {
    'lena-1': {'text': 'Leiser', 'revision': 'aelter', 'sceneId': '1'},
    'weg': {'text': 'Alte Notiz', 'revision': 'aelter', 'sceneId': '1'},
  },
  'bookmarks': ['lena-1'],
};

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  group('after a new version of the script', () {
    testWidgets('notes and bookmarks of the app\'s own plays still count', (
      tester,
    ) async {
      final controller = await _open(tester, ScriptServer(), prefs: _notes);
      expect(find.byTooltip('Notiz zur Textstelle'), findsOneWidget);
      await tester.tap(find.byTooltip('Merkzettel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Private Notizen'));
      await tester.pumpAndSettle();
      expect(find.text('Leiser'), findsOneWidget);
      expect(find.textContaining('älterer Fassung'), findsNothing);
      expect(find.text('Gestrichene Zeilen'), findsOneWidget);
      expect(find.text('Die Zeile wurde gestrichen'), findsOneWidget);
      expect(find.text('Alte Notiz'), findsOneWidget);
      await _close(tester, controller);
    });

    testWidgets('those of the old service are called older', (tester) async {
      final server = ScriptServer(scriptSource: 'legacy');
      _asLegacy(server);
      final controller = await _open(tester, server, prefs: _notes);
      await tester.tap(find.byTooltip('Merkzettel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Private Notizen'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Aus älterer Fassung'), findsOneWidget);
      expect(find.text('Andere Fassung'), findsOneWidget);
      await _close(tester, controller);
    });

    testWidgets('comments are not called older and go to the newest one', (
      tester,
    ) async {
      final server = ScriptServer();
      server.override = (request) => request.url.path.contains('/comments')
          ? Future.value(
              jsonResponse({
                'comments': [
                  {
                    'id': '1',
                    'cueId': 'lena-1',
                    'revision': 'aelter',
                    'text': 'Hier lauter',
                  },
                ],
              }),
            )
          : null;
      final controller = await _open(tester, server);
      await tester.longPress(find.text(_lena));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kommentare'));
      await tester.pumpAndSettle();
      expect(find.text('Hier lauter'), findsOneWidget);
      expect(find.textContaining('älteren Fassung'), findsNothing);
      // A new version comes while one is writing.
      server.published = 9;
      await controller.loadScript(playId);
      await tester.enterText(find.byType(TextField), 'Finde ich auch');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Kommentieren'));
      await tester.pumpAndSettle();
      expect(server.actionBodies.single['action'], 'comment.save');
      expect(server.actionBodies.single['revision'], 'script-v2-9');
      expect(server.actionBodies.single['cueId'], 'lena-1');
      await _close(tester, controller);
    });
  });

  group('the shared focus on another version', () {
    /// Follows a focus on [cueId] of the version [revision].
    Future<(LiveFocusController, List<String?>)> follow(
      ScriptServer server,
      String cueId, {
      bool fixedIds = true,
      Future<void> Function()? onUnknown,
      Set<String> known = const {'lena-1'},
    }) async {
      server.override = (request) => request.url.path.contains('/focus')
          ? Future.value(
              jsonResponse({
                'productionId': playId,
                'revision': 'script-v2-2',
                'cueId': cueId,
                'sequence': 3,
              }),
            )
          : null;
      final controller = server.controller();
      addTearDown(controller.dispose);
      await signIn(controller);
      final jumps = <String?>[];
      final live = LiveFocusController(
        controller: controller,
        productionId: playId,
        revision: () => 'script-v2-1',
        knowsCue: fixedIds ? known.contains : null,
        onUnknownCue: onUnknown,
        onFollow: (cue) async => jumps.add(cue),
        pollInterval: const Duration(hours: 1),
      );
      addTearDown(live.dispose);
      live.setFollowing(true);
      await pumpEventQueue();
      return (live, jumps);
    }

    test('is followed as long as the line is known', () async {
      var asked = 0;
      final (live, jumps) = await follow(
        ScriptServer(),
        'lena-1',
        onUnknown: () async => asked++,
      );
      expect(jumps, ['lena-1']);
      expect(live.error, isNull);
      expect(asked, 0);
    });

    test('fetches the script once for a line that is new', () async {
      final known = {'lena-1'};
      var asked = 0;
      final (live, jumps) = await follow(
        ScriptServer(),
        'neu',
        known: known,
        onUnknown: () async {
          asked++;
          known.add('neu');
        },
      );
      expect(jumps, ['neu']);
      expect(live.error, isNull);
      await live.refresh();
      expect(asked, 1);
    });

    test('says so when the line stays unknown, asking once', () async {
      var asked = 0;
      final (live, jumps) = await follow(
        ScriptServer(),
        'neu',
        onUnknown: () async => asked++,
      );
      await live.refresh();
      expect(jumps, isEmpty);
      expect(live.error, contains('Andere Drehbuchfassung'));
      expect(asked, 1);
    });

    test('stops the scripts of the old service as before', () async {
      final (live, jumps) = await follow(
        ScriptServer(),
        'lena-1',
        fixedIds: false,
      );
      expect(jumps, isEmpty);
      expect(live.error, contains('Andere Drehbuchfassung'));
    });
  });

  testWidgets('a renamed role keeps its lines and shows its new name', (
    tester,
  ) async {
    final server = ScriptServer();
    server.roles[1] = {'id': 'r-2', 'name': 'Onkel Oskar'};
    final controller = await _open(
      tester,
      server,
      prefs: {
        'roles': ['r-2'],
      },
    );
    final own = tester
        .widgetList<CueCard>(find.byType(CueCard))
        .where((card) => card.own)
        .single;
    expect(own.cue.id, 'oskar-1');
    expect(own.cue.role, 'ONKEL OSKAR');
    expect(find.textContaining('r-2'), findsNothing);
    await _close(tester, controller);
  });

  test('a role is meant by its id before another one of that name', () {
    const roles = [
      ScriptRole(id: 'a', name: 'B'),
      ScriptRole(id: 'B', name: 'Berta'),
    ];
    expect(rolesMeant({'B'}, roles).map((r) => r.id), ['B']);
    expect(roleNames({'a', 'B'}, roles), ['B', 'Berta']);
  });

  group('scene numbers', () {
    ScriptDocument script(ScriptServer server) => ScriptDocument.fromJson(
      jsonMap(jsonDecode(jsonEncode(server.document))),
    );

    test('come from the script, not from ids or places', () {
      final document = script(ScriptServer());
      expect(document.scenes.map((s) => s.shownNumber), ['1', '10.5']);
      expect(sceneName(document, 's-b'), 'Szene 10.5');
      expect(scenesLabel(document, ['s-b', '1']), 'Szenen 1, 10.5');
      expect(
        scriptPdfSceneTitle(document.scenes.last),
        'Szene 10.5 · Der Keller',
      );
      // Kept with the copy on the device.
      final again = ScriptDocument.fromJson(
        jsonMap(jsonDecode(jsonEncode(document.toJson()))),
      );
      expect(again.scenes.last.number, '10.5');
      expect(again.edition, document.edition);
    });

    test('of older documents stay as they were', () {
      const scene = ScriptScene(id: '3', title: 'Der Keller', ordinal: 2);
      expect(scene.shownNumber, '3');
      expect(scriptPdfSceneTitle(scene), 'Der Keller');
      expect(scene.toJson().containsKey('number'), isFalse);
      const document = ScriptDocument(
        productionId: 'p',
        revision: '1',
        scenes: [scene],
        roles: [],
        cues: [],
      );
      expect(document.toJson().containsKey('edition'), isFalse);
      expect(document.hasFixedIds, isFalse);
    });

    testWidgets('stand in the reader and its list of scenes', (tester) async {
      final server = ScriptServer();
      server.lines.insert(5, {
        'id': 'scene-b',
        'sceneId': 's-b',
        'category': 'scene',
        'roles': <String>[],
        'text': 'Der Keller',
      });
      final controller = await _open(tester, server);
      expect(find.text('SZENE 10.5'), findsOneWidget);
      await tester.tap(find.byTooltip('Szenen'));
      await tester.pumpAndSettle();
      expect(find.text('10.5'), findsOneWidget);
      expect(find.text('2'), findsNothing);
      await _close(tester, controller);
    });

    testWidgets('and the names of the roles stand in the planner', (
      tester,
    ) async {
      final server = ScriptServer(permissions: const ['events', 'script']);
      server.data['events'] = [
        {
          'id': 'probe',
          'title': 'Szenenprobe',
          'startsAt': fixedNow
              .add(const Duration(days: 1))
              .toUtc()
              .toIso8601String(),
          'productionId': playId,
          'sceneIds': ['s-b'],
          'version': 1,
        },
      ];
      server.lines.add({
        'id': 'oskar-2',
        'sceneId': 's-b',
        'category': 'dialogue',
        'roles': ['r-2'],
        'text': 'Doch.',
      });
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final controller = server.controller();
      await signIn(controller);
      await controller.loadScript(playId);
      await tester.pumpWidget(
        MaterialApp(
          theme: StageTheme.build(Brightness.light),
          home: ScenePlannerScreen(
            controller: controller,
            event: controller.events.single,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Szene 10.5 · Der Keller'), findsOneWidget);
      expect(find.textContaining('s-b'), findsNothing);
      expect(find.textContaining('OSKAR'), findsWidgets);
      expect(find.textContaining('r-2'), findsNothing);
      expect(find.text('Drehbuch ab Szene 10.5 öffnen'), findsOneWidget);
      await _close(tester, controller);
    });
  });
}

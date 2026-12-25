import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/script_editor/ui/story/sharing/shared_story_screen.dart';
import 'package:theater_app/features/scripts/scripts.dart';
import 'package:theater_app/features/scripts/ui/widgets/cue_card.dart';
import 'package:theater_app/features/scripts/ui/widgets/scene_heading.dart';
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show jsonResponse, signIn;
import 'page_quality.dart';
import 'probentag_fixture.dart';
import 'script_server_fixture.dart' show playId;
import 'story_sharing_fixture.dart';

Future<AppController> _pump(
  WidgetTester tester,
  SharingServer server, {
  Widget Function(AppController controller)? page,
  Size size = const Size(420, 2400),
  Brightness brightness = Brightness.light,
  MemoryLocalStore? store,
}) async {
  setDevice(tester, size, textScale: tester.platformDispatcher.textScaleFactor);
  final controller = server.controller(store: store);
  await signIn(controller);
  await tester.pumpWidget(
    stageApp((page ?? _story)(controller), brightness: brightness),
  );
  await tester.pumpAndSettle();
  return controller;
}

Future<void> _close(WidgetTester tester, AppController controller) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox());
  controller.dispose();
}

Widget _story(AppController c) => SharedStoryScreen(
  controller: c,
  story: SharedStory.fromJson(sharedScenesJson()),
);
Widget _plays(AppController c) =>
    Scaffold(body: ProductionsScreen(controller: c));

SharingServer _reader(JsonMap story) =>
    SharingServer(permissions: const [])..stories = [story];

Finder _key(String key) => find.byKey(ValueKey(key));
Finder _line(String id) => _key('line-$id');
final _row = _key('shared-story.sommer-idee');
final _section = find.text('Für dich freigegeben');

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

const _remarks = <JsonMap>[
  {
    'id': 'a',
    'sceneId': 's-3',
    'blockId': 'c-2',
    'quote': 'Hier hing er doch gestern noch.',
    'text': 'Gefällt mir sehr.',
    'at': '2026-12-24T17:40:00.000Z',
    'done': true,
  },
  {
    'id': 'b',
    'sceneId': 's-3',
    'blockId': null,
    'quote': '',
    'text': 'Die Szene beginnt spät.',
    'at': '2026-12-24T17:41:00.000Z',
    'done': false,
  },
  {
    'id': 'c',
    'sceneId': 's-3',
    'blockId': 'c-weg',
    'quote': 'Diese Zeile gibt es nicht mehr.',
    'text': 'Wozu ist sie da?',
    'at': '2026-12-24T17:42:00.000Z',
    'done': false,
  },
];

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  testWidgets('the ensemble reads the released scenes, and only reads', (
    tester,
  ) async {
    final server = _reader(sharedScenesJson(reviewer: false));
    final controller = await _pump(tester, server);
    expect(
      find.text('Von Hannes Vogel für das Ensemble freigegeben'),
      findsOneWidget,
    );
    expect(find.text('2 Szenen'), findsOneWidget);
    expect(find.text('An der Haltestelle'), findsOneWidget);
    expect(find.text('Kurz vor Mitternacht'), findsOneWidget);
    expect(find.textContaining('Stand vom 24. Dezember'), findsOneWidget);
    expect(find.textContaining('Stand vom 20. Dezember'), findsOneWidget);
    // The heading of a scene is no line, and nobody reads the automatic cue.
    expect(find.byType(CueCard), findsNWidgets(4));
    // Their own part is marked like in every script.
    expect(tester.widget<CueCard>(_line('c-2')).own, isTrue);
    expect(tester.widget<CueCard>(_line('c-3')).own, isFalse);
    expect(find.text('Anmerkung zur Szene'), findsNothing);
    expect(find.textContaining('Tippe auf eine Zeile'), findsNothing);
    await tester.tap(_line('c-2'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    await _close(tester, controller);
  });

  testWidgets('a scene without a title is called by its number, once', (
    tester,
  ) async {
    for (final (title, above) in [('Szene 3', false), ('Im Garten', true)]) {
      final scene = ScriptScene(
        id: 'k7',
        title: title,
        ordinal: 3,
        number: '3',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Material(child: SceneHeading(scene: scene)),
        ),
      );
      expect(find.text(title), findsOneWidget);
      expect(find.text('SZENE 3'), above ? findsOneWidget : findsNothing);
    }
  });

  testWidgets('leads to a scene, with the lines one has there', (tester) async {
    final server = _reader(sharedScenesJson(reviewer: false));
    final controller = await _pump(tester, server, size: const Size(420, 420));
    expect(find.text('Jetzt kommt keiner mehr.'), findsNothing);
    await _tap(tester, find.byTooltip('Zu einer Szene'));
    expect(find.text('1 Zeile von dir'), findsOneWidget);
    await _tap(tester, _key('to-scene-s-5'));
    expect(find.text('Jetzt kommt keiner mehr.'), findsOneWidget);
    await _close(tester, controller);
  });

  group('without a connection', () {
    testWidgets('scenes read before are still there', (tester) async {
      final store = MemoryLocalStore();
      final server = _reader(sharedScenesJson());
      var controller = await _pump(tester, server, page: _plays, store: store);
      await _tap(tester, _row);
      expect(_line('c-2'), findsOneWidget);
      await _close(tester, controller);

      controller = await _pump(tester, server, page: _plays, store: store);
      server.offline = true;
      await _tap(tester, _row);
      expect(_line('c-2'), findsOneWidget);
      expect(_key('shared-kept'), findsOneWidget);
      // As soon as there is an answer again.
      server.offline = false;
      await _tap(tester, find.byTooltip('Aktualisieren'));
      expect(_key('shared-kept'), findsNothing);
      expect(_line('c-2'), findsOneWidget);
      await _close(tester, controller);
    });

    testWidgets('those never read can be asked for again', (tester) async {
      final server = _reader(sharedScenesJson());
      final controller = await _pump(
        tester,
        server,
        page: (c) {
          server.offline = true;
          return _story(c);
        },
      );
      expect(find.byType(LoadError), findsOneWidget);
      expect(find.textContaining('Keine Verbindung'), findsOneWidget);
      server.offline = false;
      await _tap(tester, find.text('Erneut versuchen'));
      expect(_line('c-2'), findsOneWidget);
      await _close(tester, controller);
    });

    testWidgets('asking again says so and leaves what is there', (
      tester,
    ) async {
      final server = _reader(sharedScenesJson());
      final controller = await _pump(tester, server);
      server.offline = true;
      await tester.tap(find.byTooltip('Aktualisieren'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('Keine Verbindung'), findsWidgets);
      expect(_line('c-2'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 5));
      await _close(tester, controller);
    });

    testWidgets('what was taken back is gone with the next answer', (
      tester,
    ) async {
      final store = MemoryLocalStore();
      final server = _reader(sharedScenesJson());
      var controller = await _pump(tester, server, store: store);
      expect(_line('c-2'), findsOneWidget);
      await _close(tester, controller);
      server.stories = [];
      controller = await _pump(tester, server, store: store);
      expect(find.text('Nicht mehr für dich freigegeben.'), findsOneWidget);
      expect(_line('c-2'), findsNothing);
      expect(await controller.keptStory('sommer-idee'), isNull);
      await _close(tester, controller);
    });
  });

  testWidgets('a published play is no longer shared, but there for all', (
    tester,
  ) async {
    final server = _reader(sharedScenesJson());
    final controller = await _pump(
      tester,
      server,
      page: (c) => SharedStoryScreen(
        controller: c,
        story: SharedStory.fromJson({
          ...sharedScenesJson(),
          'productionId': playId,
        }),
      ),
    );
    expect(find.text('Nicht mehr für dich freigegeben.'), findsOneWidget);
    expect(find.textContaining('inzwischen veröffentlicht'), findsOneWidget);
    await _close(tester, controller);
  });

  group('a reviewer', () {
    testWidgets('remarks on a line, changes and deletes it', (tester) async {
      final server = _reader(sharedScenesJson());
      final controller = await _pump(tester, server);
      await _tap(tester, _line('c-3'));
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Szene 3 · DER FAHRGAST'), findsOneWidget);
      await tester.enterText(_key('remark-text'), ' Zu trocken? ');
      await tester.pump();
      await _tap(tester, _key('remark-save'));
      expect(find.byType(AlertDialog), findsNothing);
      final sent = server.sentRemarks.single;
      expect(
        (sent['sceneId'], sent['blockId'], sent['text']),
        ('s-3', 'c-3', 'Zu trocken?'),
      );
      final card = _key('remark-${sent['id']}');
      expect(card, findsOneWidget);
      expect(find.textContaining('Deine Anmerkung ·'), findsOneWidget);

      await _tap(tester, card);
      await tester.enterText(_key('remark-text'), 'Doch gut so.');
      await tester.pump();
      await _tap(tester, _key('remark-save'));
      expect(server.sentRemarks.last['id'], sent['id']);
      expect(find.text('Doch gut so.'), findsOneWidget);
      expect(find.text('Zu trocken?'), findsNothing);

      await _tap(tester, card);
      await _tap(tester, _key('remark-delete'));
      await _tap(tester, find.text('Löschen').last);
      expect(card, findsNothing);
      expect(jsonList(server.stories.single['remarks']), isEmpty);
      await _close(tester, controller);
    });

    testWidgets('remarks on a whole scene', (tester) async {
      final server = _reader(sharedScenesJson());
      final controller = await _pump(tester, server);
      await _tap(tester, _key('remark-scene-s-5'));
      await tester.enterText(_key('remark-text'), 'Schöner Schluss.');
      await tester.pump();
      await _tap(tester, _key('remark-save'));
      expect(server.sentRemarks.single['blockId'], isNull);
      expect(server.sentRemarks.single['sceneId'], 's-5');
      expect(find.text('Schöner Schluss.'), findsOneWidget);
      await _close(tester, controller);
    });

    testWidgets('keeps the words when sending fails, and sends the same '
        'remark again', (tester) async {
      final server = _reader(sharedScenesJson());
      final controller = await _pump(tester, server);
      await _tap(tester, _line('c-3'));
      await tester.enterText(_key('remark-text'), 'Bleibt stehen.');
      await tester.pump();
      server.offline = true;
      await _tap(tester, _key('remark-save'));
      expect(_key('remark-error'), findsOneWidget);
      expect(find.text('Bleibt stehen.'), findsOneWidget);
      server
        ..offline = false
        ..loseChange = true;
      await _tap(tester, _key('remark-save'));
      expect(_key('remark-error'), findsOneWidget);
      await _tap(tester, _key('remark-save'));
      expect(find.byType(AlertDialog), findsNothing);
      expect({for (final r in server.sentRemarks) r['id']}, hasLength(1));
      expect(jsonList(server.stories.single['remarks']), hasLength(1));
      expect(find.text('Bleibt stehen.'), findsOneWidget);
      await _close(tester, controller);
    });

    testWidgets('hears why the server refuses, with the text still there', (
      tester,
    ) async {
      final server = _reader(sharedScenesJson());
      final controller = await _pump(tester, server);
      await _tap(tester, _line('c-3'));
      await tester.enterText(_key('remark-text'), 'Noch da.');
      await tester.pump();
      server.refuseStories = jsonResponse({
        'error': 'Diese Zeile gibt es im freigegebenen Stand nicht mehr.',
        'code': 'line_gone',
      }, 409);
      await _tap(tester, _key('remark-save'));
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.textContaining('gibt es im freigegebenen Stand nicht'),
        ),
        findsOneWidget,
      );
      expect(find.text('Noch da.'), findsOneWidget);
      // Leaving asks first.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNWidgets(2));
      await _tap(tester, find.text('Verwerfen'));
      expect(find.byType(AlertDialog), findsNothing);
      await _close(tester, controller);
    });

    testWidgets('sees what is done, and finds what lost its line', (
      tester,
    ) async {
      final server = _reader(sharedScenesJson(remarks: _remarks));
      final controller = await _pump(tester, server);
      expect(find.textContaining('Erledigt'), findsOneWidget);
      double top(String key) => tester.getTopLeft(_key(key)).dy;
      expect(top('remark-a'), greaterThan(top('line-c-2')));
      expect(top('remark-a'), lessThan(top('line-c-3')));
      // Those on the scene stand below its heading.
      for (final id in ['b', 'c']) {
        expect(top('remark-$id'), lessThan(top('line-c-1')));
      }
      expect(find.text('„Diese Zeile gibt es nicht mehr.“'), findsOneWidget);
      await _close(tester, controller);
    });
  });

  group('the list of plays', () {
    testWidgets('leads a member without any right to read', (tester) async {
      final server = _reader(sharedScenesJson());
      final controller = await _pump(tester, server, page: _plays);
      expect(_section, findsOneWidget);
      expect(find.text('Von Hannes Vogel · 2 Szenen'), findsOneWidget);
      await tester.tap(_row);
      await tester.pumpAndSettle();
      expect(find.byType(SharedStoryScreen), findsOneWidget);
      // Taken back while it was open.
      server.stories = [];
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(_section, findsNothing);
      await _close(tester, controller);
    });

    testWidgets('shows it without any play, too', (tester) async {
      final server = _reader(sharedScenesJson())
        ..data['productions'] = <Object>[];
      final controller = await _pump(tester, server, page: _plays);
      expect(_section, findsOneWidget);
      await _close(tester, controller);
    });

    testWidgets('has no such section with nothing shared', (tester) async {
      final server = _reader(sharedScenesJson())..stories = [];
      final controller = await _pump(tester, server, page: _plays);
      expect(server.listed, 1);
      expect(_section, findsNothing);
      await _close(tester, controller);
    });

    testWidgets('does not ask a server that knows no sharing', (tester) async {
      final server = SharingServer(permissions: const [], sharing: false)
        ..stories = [sharedScenesJson()];
      final controller = await _pump(tester, server, page: _plays);
      expect(server.listed, 0);
      expect(_section, findsNothing);
      await _close(tester, controller);
    });

    testWidgets('is not disturbed when that cannot be loaded', (tester) async {
      final server = _reader(sharedScenesJson())
        ..refuseStories = jsonResponse({'error': 'Gerade nicht.'}, 500);
      final controller = await _pump(
        tester,
        server,
        page: _plays,
        size: const Size(420, 800),
      );
      expect(server.listed, 1);
      expect(find.byType(ProductionCard), findsOneWidget);
      expect(find.byType(LoadError), findsNothing);
      expect(find.textContaining('Gerade nicht'), findsNothing);
      // Asked again by pulling, not by every change of the app.
      await controller.refresh(silent: true);
      await tester.pumpAndSettle();
      expect(server.listed, 1);
      server.refuseStories = null;
      await tester.fling(
        find.byType(ProductionCard),
        const Offset(0, 500),
        1000,
      );
      await tester.pumpAndSettle();
      expect(_section, findsOneWidget);
      await _close(tester, controller);
    });

    testWidgets('forgets it with the account', (tester) async {
      final server = _reader(sharedScenesJson());
      final controller = await _pump(tester, server, page: _plays);
      expect(_section, findsOneWidget);
      await controller.logout();
      await tester.pumpAndSettle();
      expect(_section, findsNothing);
      await _close(tester, controller);
    });
  });

  group('pages', () {
    setUpAll(loadRoboto);
    for (final (name, server, taps) in [
      (
        'scenes to remark on',
        () => _reader(sharedScenesJson(remarks: _remarks)),
        <Finder>[],
      ),
      (
        'scenes to read',
        () => _reader(sharedScenesJson(reviewer: false)),
        <Finder>[],
      ),
      (
        'the scenes to jump to',
        () => _reader(sharedScenesJson(reviewer: false)),
        [find.byTooltip('Zu einer Szene')],
      ),
      (
        'a remark being written',
        () => _reader(sharedScenesJson(remarks: _remarks)),
        [_key('remark-a')],
      ),
    ]) {
      testPage(name, (tester, brightness) async {
        final controller = await _pump(
          tester,
          server(),
          size: tester.view.physicalSize,
          brightness: brightness,
        );
        for (final finder in taps) {
          await _tap(tester, finder);
        }
        return controller.dispose;
      });
    }
    testPage('the plays with scenes of others', (tester, brightness) async {
      final controller = await _pump(
        tester,
        _reader(sharedScenesJson()),
        page: _plays,
        size: tester.view.physicalSize,
        brightness: brightness,
      );
      return controller.dispose;
    });
  });
}

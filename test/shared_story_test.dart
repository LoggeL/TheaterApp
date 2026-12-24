import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/script_editor/domain/story/story_access.dart';
import 'package:theater_app/features/script_editor/domain/story/story_card.dart';
import 'package:theater_app/features/script_editor/domain/story/story_dossier.dart';
import 'package:theater_app/features/script_editor/ui/story/sharing/shared_dossier.dart';
import 'package:theater_app/features/script_editor/ui/story/sharing/shared_story_screen.dart';
import 'package:theater_app/features/scripts/scripts.dart';
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show jsonResponse, signIn;
import 'page_quality.dart';
import 'probentag_fixture.dart';
import 'script_server_fixture.dart' show playId;
import 'story_sharing_fixture.dart';

/// Remembers everything that was ever written to the device.
class _RecordingStore extends MemoryLocalStore {
  final List<Object?> written = [];

  @override
  Future<void> write(String account, String key, JsonMap value) {
    written.addAll([key, value]);
    return super.write(account, key, value);
  }
}

Future<AppController> _pump(
  WidgetTester tester,
  SharingServer server,
  Widget Function(AppController controller) page, {
  Size size = const Size(420, 2400),
  Brightness brightness = Brightness.light,
  MemoryLocalStore? store,
}) async {
  setDevice(tester, size, textScale: tester.platformDispatcher.textScaleFactor);
  final controller = server.controller(store: store);
  await signIn(controller);
  await tester.pumpWidget(stageApp(page(controller), brightness: brightness));
  await tester.pumpAndSettle();
  return controller;
}

Future<void> _close(WidgetTester tester, AppController controller) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox());
  controller.dispose();
}

Widget _story(AppController c, [JsonMap? story]) => SharedStoryScreen(
  controller: c,
  story: SharedStory.fromJson(story ?? sharedStoryJson()),
);

Widget _plays(AppController c) =>
    Scaffold(body: ProductionsScreen(controller: c));

/// Somebody without any right.
SharingServer _member({bool sharing = true}) =>
    SharingServer(permissions: const [], sharing: sharing)
      ..stories = [sharedStoryJson()];

final _section = find.text('Für dich freigegeben');
final _row = find.byKey(const ValueKey('shared-story.sommer-idee'));

StoryDossier _dossier(List<String> areas, List<JsonMap> cards) => sharedDossier(
  SharedStoryText.fromJson(sharedStoryJson(areas: areas, cards: cards)),
);

const _act = <String, Object?>{
  'id': 'a-1',
  'kind': 'act',
  'rev': 1,
  'title': 'Stillstand',
  'scene': 's-3',
};

void main() {
  group('what is shared, in order', () {
    test('has only the areas it is shared with', () {
      final dossier = sharedDossier(
        SharedStoryText.fromJson(sharedStoryJson()),
      );
      expect(
        [for (final section in dossier.sections) section.title],
        ['Stoff', 'Figuren', 'Beziehungen', 'Stränge'],
      );
      expect(dossier.texts, contains('MARTA und Der Fahrgast'));
      expect(dossier.texts, contains('Szene 3'));
    });

    test('of the acts says where they begin, not where they end', () {
      final dossier = _dossier(['structure'], [_act]);
      final section = dossier.sections.single;
      expect(section.title, StoryArea.structure.label);
      final heading = section.items.single as DossierHeading;
      expect(heading.text, 'Stillstand');
      expect(heading.note, 'Ab Szene 3');
    });

    test('puts the scenes below the acts if both are shared', () {
      final items = _dossier(
        ['structure', 'scenes'],
        [
          _act,
          {
            'id': sceneSheetId('s-3'),
            'kind': 'scene',
            'rev': 1,
            'scene': 's-3',
            'goal': 'Weg von hier.',
          },
        ],
      ).sections.single.items;
      expect(
        [
          for (final item in items)
            if (item is DossierHeading) item.level,
        ],
        [1, 2],
      );
      expect(items.whereType<DossierField>().single.text, 'Weg von hier.');
    });
  });

  testWidgets('is read with its areas, by whom it is from', (tester) async {
    final server = _member();
    final controller = await _pump(tester, server, _story);
    expect(find.text('Von Hannes Vogel für dich freigegeben'), findsOneWidget);
    expect(
      find.text('Eine Gruppe strandet an einer Haltestelle.'),
      findsOneWidget,
    );
    expect(find.text('MARTA'), findsOneWidget);
    expect(find.text('Der Fahrplan fehlt'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await _close(tester, controller);
  });

  testWidgets('says who the author imagines if that is shared', (tester) async {
    final server = _member()
      ..stories = [
        {
          ...sharedStoryJson(
            areas: ['figures', 'wishes'],
            cards: [
              {
                'id': 'k-2',
                'kind': 'figure',
                'rev': 1,
                'role': 'r-1',
                'people': [5],
              },
            ],
          ),
          'people': [
            {'id': 5, 'name': 'Clara Obermaier'},
          ],
        },
      ];
    final controller = await _pump(tester, server, _story);
    expect(find.text('Clara Obermaier'), findsOneWidget);
    await _close(tester, controller);
  });

  testWidgets('pulling it down shows what is new', (tester) async {
    final server = _member();
    final controller = await _pump(
      tester,
      server,
      _story,
      size: const Size(420, 800),
    );
    server.stories = [
      sharedStoryJson(
        cards: [
          {'id': conceptId, 'kind': 'concept', 'rev': 2, 'theme': 'Neuanfang'},
        ],
      ),
    ];
    await tester.fling(
      find.text('Von Hannes Vogel für dich freigegeben'),
      const Offset(0, 400),
      1000,
    );
    await tester.pumpAndSettle();
    expect(find.text('Neuanfang'), findsOneWidget);
    expect(find.text('Loslassen'), findsNothing);
    await _close(tester, controller);
  });

  testWidgets('disappears once it is no longer shared', (tester) async {
    final server = _member();
    final controller = await _pump(tester, server, _story);
    server.stories = [];
    await tester.tap(find.byTooltip('Aktualisieren'));
    await tester.pumpAndSettle();
    expect(find.text('Nicht mehr für dich freigegeben.'), findsOneWidget);
    expect(find.text('Loslassen'), findsNothing);
    expect(find.text('MARTA'), findsNothing);
    await _close(tester, controller);
  });

  testWidgets('stays readable when asking again fails', (tester) async {
    final server = _member();
    final controller = await _pump(tester, server, _story);
    server.offline = true;
    await tester.tap(find.byTooltip('Aktualisieren'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Keine Verbindung'), findsOneWidget);
    expect(find.text('Loslassen'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
    await _close(tester, controller);
  });

  testWidgets('without a connection it can be asked again', (tester) async {
    final server = _member();
    final controller = await _pump(tester, server, (c) {
      server.offline = true;
      return _story(c);
    });
    expect(find.byType(LoadError), findsOneWidget);
    expect(find.textContaining('nur online lesen'), findsOneWidget);
    server.offline = false;
    await tester.tap(find.text('Erneut versuchen'));
    await tester.pumpAndSettle();
    expect(find.text('Loslassen'), findsOneWidget);
    await _close(tester, controller);
  });

  testWidgets('without anything written says so', (tester) async {
    final server = _member()..stories = [sharedStoryJson(cards: [])];
    final controller = await _pump(tester, server, _story);
    expect(find.text('Hier steht noch nichts.'), findsOneWidget);
    await _close(tester, controller);
  });

  testWidgets('is not kept on the device', (tester) async {
    final store = _RecordingStore();
    final server = _member();
    final controller = await _pump(tester, server, _plays, store: store);
    await tester.tap(_row);
    await tester.pumpAndSettle();
    expect(find.text('Loslassen'), findsOneWidget);
    await controller.refresh(silent: true);
    await tester.pumpAndSettle();
    final kept = '${store.written}';
    expect(kept, contains(playId));
    for (final secret in ['Loslassen', 'Der letzte Bus', 'Hannes Vogel']) {
      expect(kept, isNot(contains(secret)));
    }
    await _close(tester, controller);
  });

  group('the list of plays', () {
    testWidgets('leads a member without any right to read', (tester) async {
      final server = _member();
      final controller = await _pump(tester, server, _plays);
      expect(_section, findsOneWidget);
      expect(
        find.text('Von Hannes Vogel · Figuren, Beziehungen, Stränge, Stoff'),
        findsOneWidget,
      );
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

    testWidgets('lets a former editor still read', (tester) async {
      final server = _member()..stories = [sharedStoryJson(writes: true)];
      final controller = await _pump(tester, server, _plays);
      await tester.tap(_row);
      await tester.pumpAndSettle();
      expect(find.byType(SharedStoryScreen), findsOneWidget);
      await _close(tester, controller);
    });

    testWidgets('shows it without any play, too', (tester) async {
      final server = _member()..data['productions'] = <Object>[];
      final controller = await _pump(tester, server, _plays);
      expect(_section, findsOneWidget);
      await _close(tester, controller);
    });

    testWidgets('has no such section with nothing shared', (tester) async {
      final server = _member()..stories = [];
      final controller = await _pump(tester, server, _plays);
      expect(server.listed, 1);
      expect(_section, findsNothing);
      await _close(tester, controller);
    });

    testWidgets('does not ask a server that knows no sharing', (tester) async {
      final server = _member(sharing: false);
      final controller = await _pump(tester, server, _plays);
      expect(server.listed, 0);
      expect(_section, findsNothing);
      await _close(tester, controller);
    });

    testWidgets('is not disturbed when that cannot be loaded', (tester) async {
      final server = _member()
        ..refuseStories = jsonResponse({'error': 'Gerade nicht.'}, 500);
      final controller = await _pump(
        tester,
        server,
        _plays,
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
      final server = _member();
      final controller = await _pump(tester, server, _plays);
      expect(_section, findsOneWidget);
      await controller.logout();
      await tester.pumpAndSettle();
      expect(_section, findsNothing);
      await _close(tester, controller);
    });
  });

  group('pages', () {
    setUpAll(loadRoboto);
    for (final (name, page) in [
      ('a shared story', _story),
      ('the plays with a shared story', _plays),
    ]) {
      testPage(name, (tester, brightness) async {
        final controller = await _pump(
          tester,
          _member(),
          page,
          size: tester.view.physicalSize,
          brightness: brightness,
        );
        return controller.dispose;
      });
    }
  });
}

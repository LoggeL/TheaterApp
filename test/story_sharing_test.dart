import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/features/script_editor/domain/story/story_access.dart';
import 'package:theater_app/features/script_editor/ui/story/sharing/shared_areas.dart';
import 'package:theater_app/features/script_editor/ui/story/sharing/story_sharing.dart';
import 'package:theater_app/features/scripts/domain/scene_sharing.dart';
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show jsonResponse, signIn, tapTwice;
import 'page_quality.dart';
import 'probentag_fixture.dart';
import 'script_server_fixture.dart' show playId;
import 'story_sharing_fixture.dart';

Future<AppController> _open(
  WidgetTester tester,
  SharingServer server, {
  Size size = const Size(420, 1900),
  double textScale = 1,
  Brightness brightness = Brightness.light,
}) async {
  setDevice(tester, size, textScale: textScale);
  final controller = server.controller();
  await signIn(controller);
  await tester.pumpWidget(
    stageApp(
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showStorySharing(
              context,
              controller,
              productionId: playId,
              title: 'Der letzte Bus',
            ),
            child: const Text('Freigeben'),
          ),
        ),
      ),
      brightness: brightness,
    ),
  );
  await tester.tap(find.text('Freigeben'));
  await tester.pumpAndSettle();
  return controller;
}

Future<void> _close(WidgetTester tester, AppController controller) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox());
  controller.dispose();
}

Finder _key(String key) => find.byKey(ValueKey(key));
Finder _area(StoryArea area) => _key('share-area-${area.name}');

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// The areas switched on in the open share.
Set<StoryArea> _on(WidgetTester tester) => {
  for (final area in StoryArea.values)
    if (tester
        .widget<SwitchRow>(
          find.ancestor(of: _area(area), matching: find.byType(SwitchRow)),
        )
        .value)
      area,
};

bool _canSave(WidgetTester tester) =>
    tester.widget<FilledButton>(_key('share-save')).onPressed != null;

void main() {
  group('areas that need each other', () {
    test('come along', () {
      expect(withNeeds({StoryArea.relations}, writes: false), {
        StoryArea.relations,
        StoryArea.figures,
      });
      expect(withNeeds({StoryArea.structure}, writes: false), {
        StoryArea.structure,
      });
      expect(withNeeds({StoryArea.structure}, writes: true), {
        StoryArea.structure,
        ...StoryArea.structure.needs(writes: true),
      });
    });

    test('go along', () {
      expect(
        withoutArea({...StoryArea.values}, StoryArea.figures, writes: false),
        {...StoryArea.values}..removeAll([
          StoryArea.figures,
          StoryArea.relations,
          StoryArea.wishes,
        ]),
      );
      expect(
        withoutArea({...StoryArea.values}, StoryArea.scenes, writes: true),
        isNot(contains(StoryArea.structure)),
      );
      expect(
        withoutArea({...StoryArea.values}, StoryArea.scenes, writes: false),
        contains(StoryArea.structure),
      );
    });
  });

  testWidgets('says that nobody else sees the story, and shares it with a '
      'person that was looked for', (tester) async {
    final server = SharingServer();
    final controller = await _open(tester, server);
    expect(
      find.textContaining('sieht sie sonst niemand, auch kein Admin'),
      findsOneWidget,
    );
    expect(find.text('Noch für niemanden freigegeben.'), findsOneWidget);
    await _tap(tester, _key('share-add'));
    expect(_key('share-person-5'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'jörg');
    await tester.pumpAndSettle();
    expect(_key('share-person-5'), findsNothing);
    await _tap(tester, _key('share-person-3'));
    // Nothing is chosen for the author, and nothing of it is sent yet.
    expect(_on(tester), isEmpty);
    expect(_canSave(tester), isFalse);
    await _tap(tester, _area(StoryArea.concept));
    await _tap(tester, _area(StoryArea.timeline));
    expect(server.changes, isEmpty);
    await tapTwice(tester, _key('share-save'));
    await tester.pumpAndSettle();
    final change = server.changes.single;
    expect(change['personId'], 3);
    expect(change['areas'], unorderedEquals(['concept', 'timeline']));
    expect(change['writes'], isFalse);
    expect(find.text('Freigabe für Jörg Köhler gespeichert.'), findsOneWidget);
    expect(find.text('Liest · Zeitleiste, Stoff'), findsOneWidget);
    // It has gone straight to the server.
    expect(controller.outbox, isEmpty);
    await _close(tester, controller);
  });

  testWidgets('nobody found says so', (tester) async {
    final controller = await _open(tester, SharingServer());
    await _tap(tester, _key('share-add'));
    await tester.enterText(find.byType(TextField), 'xyz');
    await tester.pumpAndSettle();
    expect(find.text('Niemand gefunden.'), findsOneWidget);
    await _tap(tester, find.byTooltip('Zurück'));
    expect(find.text('Story freigeben'), findsOneWidget);
    await _close(tester, controller);
  });

  testWidgets('relations bring the characters along, which take them back', (
    tester,
  ) async {
    final server = SharingServer();
    final controller = await _open(tester, server);
    await _tap(tester, _key('share-add'));
    await _tap(tester, _key('share-person-5'));
    await _tap(tester, _area(StoryArea.wishes));
    expect(_on(tester), {StoryArea.wishes, StoryArea.figures});
    expect(find.text('Jetzt auch an: Figuren.'), findsOneWidget);
    await _tap(tester, _area(StoryArea.relations));
    expect(find.textContaining('Jetzt auch'), findsNothing);
    await _tap(tester, _area(StoryArea.figures));
    expect(_on(tester), isEmpty);
    expect(
      find.text('Jetzt auch aus: Beziehungen und Wunschbesetzung.'),
      findsOneWidget,
    );
    await _tap(tester, _key('share-all'));
    expect(_on(tester), {...StoryArea.values});
    await _tap(tester, _key('share-save'));
    expect(find.text('Liest · Ganze Story'), findsOneWidget);
    await _close(tester, controller);
  });

  testWidgets('who begins to write along gets what the acts need', (
    tester,
  ) async {
    final server = SharingServer()
      ..shares[3] = {
        'areas': ['structure'],
        'writes': false,
      };
    final controller = await _open(tester, server);
    expect(find.text('Liest · Aufbau'), findsOneWidget);
    await _tap(tester, _key('share-3'));
    expect(_canSave(tester), isFalse);
    await _tap(tester, _key('share-writes'));
    expect(_on(tester), withNeeds({StoryArea.structure}, writes: true));
    expect(
      find.text('Jetzt auch an: Szenenbögen, Stränge und Stoff.'),
      findsOneWidget,
    );
    expect(
      find.text('Nur zusammen mit Szenenbögen, Strängen und Stoff'),
      findsOneWidget,
    );
    await _tap(tester, _key('share-save'));
    expect(server.changes.single['writes'], isTrue);
    expect(find.textContaining('Co-Autor · '), findsOneWidget);
    await _close(tester, controller);
  });

  testWidgets('only those who may edit scripts can write along', (
    tester,
  ) async {
    final controller = await _open(tester, SharingServer());
    await _tap(tester, _key('share-add'));
    await _tap(tester, _key('share-person-5'));
    expect(
      find.textContaining('Clara Obermaier darf keine Drehbücher bearbeiten'),
      findsOneWidget,
    );
    await _tap(tester, _key('share-writes'));
    expect(
      tester
          .widget<RadioGroup<ShareMode>>(find.byType(RadioGroup<ShareMode>))
          .groupValue,
      ShareMode.review,
    );
    await _close(tester, controller);
  });

  for (final draft in [true, false]) {
    testWidgets(
      draft
          ? 'warns that a co-author reads the text of a draft'
          : 'has nothing to say about the text of a published play',
      (tester) async {
        final controller = await _open(tester, SharingServer(draft: draft));
        final warning = find.textContaining('auch seinen Text');
        await _tap(tester, _key('share-add'));
        await _tap(tester, _key('share-person-3'));
        expect(warning, findsNothing);
        await _tap(tester, _key('share-writes'));
        expect(warning, draft ? findsOneWidget : findsNothing);
        await _close(tester, controller);
      },
    );
  }

  testWidgets('a secret script goes with the share, the play does not', (
    tester,
  ) async {
    final server = SharingServer()
      ..describe(playId, {'scriptEdition': null, 'scriptSecret': true})
      ..shares[3] = {
        'areas': ['concept'],
        'writes': true,
      };
    final controller = await _open(tester, server);
    await _tap(tester, _key('share-3'));
    expect(find.textContaining('auch seinen Text'), findsOneWidget);
    await _tap(tester, _key('share-take-back'));
    expect(find.textContaining('auch das Drehbuch nicht mehr'), findsOneWidget);
    await _tap(tester, find.text('Abbrechen'));
    await _close(tester, controller);
  });

  testWidgets('whoever wrote along in a private play no longer does', (
    tester,
  ) async {
    final server = SharingServer()
      ..copyOpen = false
      ..shares[3] = {
        'areas': ['concept'],
        'writes': true,
      };
    final controller = await _open(tester, server);
    await _tap(tester, _key('share-3'));
    await _tap(tester, _key('share-take-back'));
    expect(
      find.textContaining('schreibt nicht mehr am Drehbuch mit.'),
      findsOneWidget,
    );
    await _tap(tester, find.text('Abbrechen'));
    await _close(tester, controller);
  });

  testWidgets('takes a share back once that is confirmed', (tester) async {
    final server = SharingServer()
      ..shares[3] = {
        'areas': ['concept'],
        'writes': true,
      };
    final controller = await _open(tester, server);
    await _tap(tester, _key('share-3'));
    await _tap(tester, _key('share-take-back'));
    await _tap(tester, find.text('Abbrechen'));
    expect(server.changes, isEmpty);
    await _tap(tester, _key('share-take-back'));
    await _tap(tester, find.text('Zurücknehmen'));
    expect(server.changes, [
      {'personId': 3, 'areas': <String>[], 'writes': false},
    ]);
    expect(
      find.text('Jörg Köhler sieht nichts mehr von der Story.'),
      findsOneWidget,
    );
    expect(find.text('Noch für niemanden freigegeben.'), findsOneWidget);
    await _close(tester, controller);
  });

  testWidgets('no area at all is not saved but taken back', (tester) async {
    final server = SharingServer()
      ..shares[5] = {
        'areas': ['concept'],
        'writes': false,
      };
    final controller = await _open(tester, server);
    await _tap(tester, _key('share-5'));
    expect(_canSave(tester), isFalse);
    await _tap(tester, _area(StoryArea.concept));
    expect(_key('share-save'), findsNothing);
    expect(
      find.text('Clara Obermaier sieht dann nichts mehr von der Story.'),
      findsOneWidget,
    );
    await _tap(tester, _key('share-take-back-all'));
    await _tap(
      tester,
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Zurücknehmen'),
      ),
    );
    expect(server.changes, [
      {'personId': 5, 'areas': <String>[], 'writes': false},
    ]);
    expect(find.text('Noch für niemanden freigegeben.'), findsOneWidget);
    await _close(tester, controller);
  });

  testWidgets('who is to write along needs an area', (tester) async {
    final server = SharingServer()
      ..shares[3] = {
        'areas': ['concept'],
        'writes': false,
      };
    final controller = await _open(tester, server);
    await _tap(tester, _key('share-3'));
    await _tap(tester, _key('share-writes'));
    await _tap(tester, _area(StoryArea.concept));
    expect(_canSave(tester), isFalse);
    expect(find.text('Wähle mindestens einen Bereich.'), findsOneWidget);
    await _tap(tester, _key('share-reads'));
    expect(_key('share-take-back-all'), findsOneWidget);
    await _close(tester, controller);
  });

  testWidgets('asks before it loses what is chosen', (tester) async {
    final server = SharingServer();
    final controller = await _open(tester, server);
    await _tap(tester, _key('share-add'));
    await _tap(tester, _key('share-person-5'));
    await _tap(tester, find.byTooltip('Zurück'));
    expect(find.text('Story freigeben'), findsOneWidget);
    await _tap(tester, _key('share-add'));
    await _tap(tester, _key('share-person-5'));
    await _tap(tester, _area(StoryArea.concept));
    // The way back of the phone, too.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await _tap(tester, find.text('Verwerfen'));
    expect(find.text('Story freigeben'), findsOneWidget);
    expect(server.changes, isEmpty);
    await _close(tester, controller);
  });

  testWidgets('a refused change says why and stays on the page', (
    tester,
  ) async {
    final server = SharingServer();
    final controller = await _open(tester, server);
    await _tap(tester, _key('share-add'));
    await _tap(tester, _key('share-person-3'));
    await _tap(tester, _key('share-writes'));
    await _tap(tester, _area(StoryArea.concept));
    server.refuseStories = jsonResponse({
      'error': 'Mitschreiben kann nur, wer Drehbücher bearbeiten darf.',
      'code': 'not_an_editor',
    }, 409);
    await _tap(tester, _key('share-save'));
    expect(_key('share-error'), findsOneWidget);
    expect(
      find.text('Mitschreiben kann nur, wer Drehbücher bearbeiten darf.'),
      findsOneWidget,
    );
    expect(_on(tester), {StoryArea.concept});
    server.refuseStories = null;
    await _tap(tester, _key('share-save'));
    expect(server.shares.keys, [3]);
    expect(_key('share-error'), findsNothing);
    await _close(tester, controller);
  });

  testWidgets('offline it says so and keeps nothing to be sent later', (
    tester,
  ) async {
    final server = SharingServer();
    final controller = await _open(tester, server);
    await _tap(tester, _key('share-add'));
    await _tap(tester, _key('share-person-5'));
    await _tap(tester, _area(StoryArea.concept));
    server.offline = true;
    await _tap(tester, _key('share-save'));
    expect(find.textContaining('Keine Antwort vom Server'), findsOneWidget);
    expect(controller.outbox, isEmpty);
    expect(_on(tester), {StoryArea.concept});
    await _close(tester, controller);
  });

  testWidgets('what could not be loaded can be asked for again', (
    tester,
  ) async {
    final server = SharingServer()
      ..refuseStories = jsonResponse({'error': 'Gerade nicht.'}, 503);
    final controller = await _open(tester, server);
    expect(find.byType(LoadError), findsOneWidget);
    server.refuseStories = null;
    await _tap(tester, find.text('Erneut versuchen'));
    expect(_key('share-add'), findsOneWidget);
    await _close(tester, controller);
  });

  testWidgets('is a dialog on a wide window', (tester) async {
    final controller = await _open(
      tester,
      SharingServer(),
      size: const Size(1200, 800),
    );
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    await _tap(tester, find.byTooltip('Schließen'));
    expect(find.byType(Dialog), findsNothing);
    await _close(tester, controller);
  });

  testWidgets('fits a real small phone with the largest text and an error', (
    tester,
  ) async {
    await loadRoboto();
    final server = SharingServer();
    final controller = await _open(
      tester,
      server,
      size: const Size(320, 568),
      textScale: 2,
    );
    await _tap(tester, _key('share-add'));
    await _tap(tester, _key('share-person-9'));
    await tester.scrollUntilVisible(
      _area(StoryArea.concept),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await _tap(tester, _area(StoryArea.concept));
    server.offline = true;
    await _tap(tester, _key('share-save'));
    expect(tester.takeException(), isNull);
    // There is still something of the page to see and to scroll.
    expect(tester.getSize(find.byType(ListView)).height, greaterThan(100));
    await _close(tester, controller);
  });

  group('pages', () {
    setUpAll(loadRoboto);
    SharingServer server() => SharingServer(draft: true)
      ..shares[3] = {
        'areas': [for (final area in StoryArea.values) area.name],
        'writes': true,
      }
      ..shares[5] = {
        'areas': ['relations', 'figures', 'wishes'],
        'writes': false,
      };
    for (final (name, steps) in [
      ('the shares', <String>[]),
      ('looking for a person', ['share-add']),
      ('a co-author', ['share-3']),
      ('somebody who only reads', ['share-5']),
    ]) {
      testPage(name, (tester, brightness) async {
        final controller = await _open(
          tester,
          server(),
          size: tester.view.physicalSize,
          textScale: tester.platformDispatcher.textScaleFactor,
          brightness: brightness,
        );
        for (final step in steps) {
          await _tap(tester, _key(step));
        }
        return controller.dispose;
      });
    }
  });
}

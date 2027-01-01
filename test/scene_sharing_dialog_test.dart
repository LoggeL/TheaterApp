import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/state/scene_sharing.dart';
import 'package:theater_app/features/script_editor/ui/story/sharing/share_scenes_page.dart';
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show jsonResponse, signIn, tapTwice;
import 'page_quality.dart';
import 'probentag_fixture.dart';
import 'story_sharing_fixture.dart';

/// The dialog in front of the script by the lake, with the scenes s1 to s3.
class _Desk {
  _Desk(this.controller, this.editor, this.sharing);
  final AppController controller;
  final ReviewedEditor editor;
  final SceneSharing sharing;

  void dispose() {
    sharing.dispose();
    editor.dispose();
    controller.dispose();
  }
}

Future<_Desk> _open(
  WidgetTester tester,
  SharingServer server, {
  String? scene,
  Size size = const Size(420, 1600),
  double textScale = 1,
  Brightness brightness = Brightness.light,
  void Function(ReviewedEditor editor)? prepare,
}) async {
  setDevice(tester, size, textScale: textScale);
  final controller = server.controller();
  await signIn(controller);
  final editor = ReviewedEditor();
  prepare?.call(editor);
  final sharing = SceneSharing(controller, editor);
  await tester.pumpWidget(
    stageApp(
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showSharing(
              context,
              controller,
              sharing: sharing,
              title: 'Am See',
              sceneId: scene,
            ),
            child: const Text('Los'),
          ),
        ),
      ),
      brightness: brightness,
    ),
  );
  await tester.tap(find.text('Los'));
  await tester.pumpAndSettle();
  return _Desk(controller, editor, sharing);
}

Future<void> _close(WidgetTester tester, _Desk desk) async {
  expect(tester.takeException(), isNull);
  // Nothing about shares ever waits to be sent later.
  expect(desk.controller.outbox, isEmpty);
  await tester.pumpWidget(const SizedBox());
  desk.dispose();
}

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Who reads each scene, as the list says.
List<String> _readers(WidgetTester tester) => [
  for (final id in ['s1', 's2', 's3'])
    (tester.widget<SheetRow>(_key('share-scene-$id')).trailing! as Text).data!,
];
Set<String> _chosen(WidgetTester tester) => {
  for (final id in ['s1', 's2', 's3'])
    if (tester.widget<SheetRow>(_key('share-scene-$id')).checked!) id,
};
Set<SceneReaders> _picked(WidgetTester tester) => tester
    .widget<SegmentedButton<SceneReaders>>(
      find.byType(SegmentedButton<SceneReaders>),
    )
    .selected;
String _effect(WidgetTester tester) =>
    tester.widget<WholeText>(_key('share-effect')).text;

/// What the main button would do, or null if it cannot be pressed.
String? _button(WidgetTester tester) {
  final button = tester.widget<FilledButton>(_key('share-save'));
  return button.onPressed == null ? null : (button.child! as Text).data;
}

/// The page shows local time and omits the year only for the current year.
final _sixOClock = DateTime(
  DateTime.now().year,
  12,
  20,
  18,
).toUtc().toIso8601String();

/// s1 is with the reviewers and was rewritten since, s3 with everybody.
SharingServer _shared() => SharingServer()
  ..reviewers.addAll([3, 9])
  ..show('s1', 'review', at: _sixOClock, changed: true)
  ..show('s3', 'all', at: '2026-12-21T17:00:00.000Z');

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  testWidgets('at first everything is the author\'s alone', (tester) async {
    final desk = await _open(tester, SharingServer());
    expect(_readers(tester), ['Nur du', 'Nur du', 'Nur du']);
    expect(_chosen(tester), isEmpty);
    // Without a scene chosen there is nothing to decide.
    expect(_key('share-save'), findsNothing);
    expect(_key('reviewer-add'), findsOneWidget);
    await _close(tester, desk);
  });

  testWidgets('says who reads which scene, and in which state', (tester) async {
    final desk = await _open(tester, _shared());
    expect(_readers(tester), ['Reviewer', 'Nur du', 'Ensemble']);
    expect(
      find.textContaining('Stand vom 20. Dezember, 18:00, seitdem geändert'),
      findsOneWidget,
    );
    expect(find.text('Jörg Köhler'), findsOneWidget);
    expect(find.text('Wilhelmine Brandstetter'), findsOneWidget);
    expect(find.text('Clara Obermaier'), findsNothing);
    await _close(tester, desk);
  });

  testWidgets('gives every scene to the ensemble in three taps', (
    tester,
  ) async {
    final server = SharingServer();
    final desk = await _open(tester, server);
    await _tap(tester, _key('share-scenes-all'));
    expect(_chosen(tester), {'s1', 's2', 's3'});
    expect(_picked(tester), {SceneReaders.author});
    expect(_effect(tester), 'Bisher siehst nur du sie.');
    expect(_button(tester), isNull);
    await _tap(tester, _key('share-to-all'));
    expect(_effect(tester), 'Alle in der App lesen dann den Text von jetzt.');
    expect(_button(tester), 'Freigeben');
    await tapTwice(tester, _key('share-save'));
    await tester.pumpAndSettle();
    expect(server.changes, [
      {
        'scenes': [
          for (final id in ['s1', 's2', 's3']) {'id': id, 'readers': 'all'},
        ],
        'reviewers': <Object>[],
        'seq': 7,
      },
    ]);
    expect(_readers(tester), ['Ensemble', 'Ensemble', 'Ensemble']);
    expect(find.text('3 Szenen für das Ensemble freigegeben.'), findsOneWidget);
    expect(_chosen(tester), isEmpty);
    expect(desk.sharing.readersOf('s2'), SceneReaders.all);
    await _close(tester, desk);
  });

  testWidgets('some for the reviewers, and one of them back again', (
    tester,
  ) async {
    final server = _shared();
    final desk = await _open(tester, server);
    await _tap(tester, _key('share-scene-s2'));
    await _tap(tester, _key('share-to-review'));
    expect(
      _effect(tester),
      'Deine Reviewer lesen dann den Text von jetzt, sonst niemand.',
    );
    await _tap(tester, _key('share-save'));
    expect(_readers(tester), ['Reviewer', 'Reviewer', 'Ensemble']);
    // What was not chosen stays as it is, also what its readers see.
    expect(server.shown['s1']!['changed'], isTrue);
    await _tap(tester, _key('share-scene-s2'));
    await _tap(tester, _key('share-to-author'));
    expect(_effect(tester), 'Dann siehst nur noch du sie.');
    expect(_button(tester), 'Zurücknehmen');
    await _tap(tester, _key('share-save'));
    expect(server.changes.last, {
      'scenes': [
        {'id': 's2', 'readers': null},
      ],
      'reviewers': <Object>[],
    });
    expect(_readers(tester), ['Reviewer', 'Nur du', 'Ensemble']);
    expect(find.text('1 Szene zurückgenommen.'), findsOneWidget);
    await _close(tester, desk);
  });

  testWidgets('what is read by different people waits for a decision', (
    tester,
  ) async {
    final server = _shared();
    final desk = await _open(tester, server);
    await _tap(tester, _key('share-scenes-all'));
    expect(_picked(tester), isEmpty);
    expect(_effect(tester), contains('verschieden freigegeben'));
    expect(_button(tester), isNull);
    await _tap(tester, _key('share-to-all'));
    await _tap(tester, _key('share-save'));
    // Whoever gets a scene now reads it as it is now, nothing older, also
    // where this page does not know of a change yet.
    expect(server.changes.single['release'], ['s1', 's3']);
    expect(_readers(tester), ['Ensemble', 'Ensemble', 'Ensemble']);
    expect(find.textContaining('seitdem geändert'), findsNothing);
    await _close(tester, desk);
  });

  group('a new state', () {
    testWidgets('is released for the scenes that have changed', (tester) async {
      final server = _shared()
        ..show('s3', 'all', at: '2026-12-21T17:00:00.000Z', changed: true);
      final desk = await _open(tester, server);
      expect(
        find.text('2 freigegebene Szenen haben sich geändert.'),
        findsOneWidget,
      );
      await _tap(tester, find.text('Auswählen'));
      expect(_chosen(tester), {'s1', 's3'});
      await _tap(tester, _key('share-scene-s3'));
      expect(_button(tester), 'Neuen Stand freigeben');
      expect(_effect(tester), contains('dann den Text von jetzt'));
      await _tap(tester, _key('share-save'));
      expect(server.changes.single['release'], ['s1']);
      // Once to know what has changed, and once more to release it.
      expect(desk.editor.flushed, 2);
      expect(find.text('Neuer Stand für 1 Szene freigegeben.'), findsOneWidget);
      expect(
        find.text('Eine freigegebene Szene hat sich geändert.'),
        findsOneWidget,
      );
      await _close(tester, desk);
    });

    testWidgets('there is none where nothing has changed', (tester) async {
      final desk = await _open(tester, _shared());
      await _tap(tester, _key('share-scene-s3'));
      expect(
        _effect(tester),
        'Alle in der App lesen sie so, wie sie jetzt dastehen.',
      );
      expect(_button(tester), isNull);
      await _close(tester, desk);
    });

    testWidgets('is not released unseen when somebody else wrote', (
      tester,
    ) async {
      final server = _shared()..newestSeq = 9;
      final desk = await _open(tester, server);
      desk.editor.newer = 9;
      await _tap(tester, _key('share-scene-s1'));
      await _tap(tester, _key('share-save'));
      expect(find.textContaining('inzwischen geändert'), findsOneWidget);
      expect(server.shown['s1']!['changed'], isTrue);
      // By now the new state is here.
      await _tap(tester, _key('share-save'));
      expect(server.shown['s1']!['changed'], isFalse);
      expect(_key('share-error'), findsNothing);
      await _close(tester, desk);
    });

    testWidgets('waits until the text is saved', (tester) async {
      final server = _shared();
      final desk = await _open(tester, server);
      desk.editor.saveState = SaveState.offline;
      await _tap(tester, _key('share-scene-s1'));
      await _tap(tester, _key('share-save'));
      expect(find.textContaining('noch nicht gespeichert'), findsOneWidget);
      expect(server.changes, isEmpty);
      // Taking it back has nothing to wait for.
      await _tap(tester, _key('share-to-author'));
      await _tap(tester, _key('share-save'));
      expect(server.shown.keys, ['s3']);
      await _close(tester, desk);
    });

    testWidgets('can follow an edition', (tester) async {
      final server = SharingServer()
        ..reviewers.add(3)
        ..show('s1', 'review')
        ..show('s3', 'all');
      final desk = await _open(
        tester,
        server,
        prepare: (editor) => editor
          ..isDraft = false
          ..hasUnpublished = true,
      );
      expect(find.textContaining('gerade wie veröffentlicht'), findsOneWidget);
      expect(find.text('Wie veröffentlicht'), findsNWidgets(2));
      await _tap(tester, find.text('Auswählen'));
      await _tap(tester, _key('share-to-author'));
      expect(
        _effect(tester),
        'Alle lesen dann nur die veröffentlichte Ausgabe.',
      );
      await _tap(tester, _key('share-to-all'));
      await _tap(tester, _key('share-save'));
      expect(server.changes.single['release'], ['s1', 's3']);
      expect(_key('share-changed'), findsNothing);
      await _close(tester, desk);
    });
  });

  testWidgets('a scene opened for itself is chosen already', (tester) async {
    final server = _shared();
    final desk = await _open(
      tester,
      server,
      scene: 's2',
      size: const Size(420, 620),
    );
    expect(_chosen(tester), {'s2'});
    expect(_key('share-scene-s2').hitTestable(), findsOneWidget);
    await _tap(tester, _key('share-to-all'));
    await _tap(tester, _key('share-save'));
    expect(server.shown['s2']!['readers'], 'all');
    await _close(tester, desk);
  });

  testWidgets('a scene that lies aside is there while somebody has it', (
    tester,
  ) async {
    final server = _shared();
    final desk = await _open(
      tester,
      server,
      prepare: (editor) => editor
        ..parkScene('s1')
        ..parkScene('s2'),
    );
    expect(_key('share-scene-s2'), findsNothing);
    expect(find.textContaining('Liegt in der Ablage'), findsOneWidget);
    expect(_key('share-changed'), findsNothing);
    await _tap(tester, _key('share-scene-s1'));
    expect(_effect(tester), contains('liest gerade niemand'));
    await _tap(tester, _key('share-to-author'));
    await _tap(tester, _key('share-save'));
    expect(server.shown.keys, ['s3']);
    expect(_key('share-scene-s1'), findsNothing);
    await _close(tester, desk);
  });

  group('reviewers', () {
    testWidgets('are looked for and added, several at once', (tester) async {
      final server = SharingServer();
      final desk = await _open(tester, server);
      await _tap(tester, _key('share-scene-s1'));
      await _tap(tester, _key('share-to-review'));
      expect(_effect(tester), contains('Noch hast du keine Reviewer'));
      await _tap(tester, _key('reviewer-add'));
      await tester.enterText(find.byType(TextField), 'xyz');
      await tester.pumpAndSettle();
      expect(find.text('Niemand gefunden.'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(_key('reviewer-save')).onPressed,
        isNull,
      );
      await tester.enterText(find.byType(TextField), 'jörg');
      await tester.pumpAndSettle();
      expect(_key('person-5'), findsNothing);
      await _tap(tester, _key('person-3'));
      // Whoever was chosen stays it while one looks for the next.
      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();
      await _tap(tester, _key('person-9'));
      expect(find.text('2 Personen'), findsOneWidget);
      expect(server.changes, isEmpty);
      await _tap(tester, _key('reviewer-save'));
      expect(server.reviewers, {3, 9});
      expect(server.changes.single['scenes'], isEmpty);
      // The scene that was chosen before still is, for the next step.
      expect(_effect(tester), startsWith('Deine Reviewer lesen dann'));
      await _tap(tester, _key('share-save'));
      expect(server.shown['s1']!['readers'], 'review');
      await _close(tester, desk);
    });

    testWidgets('without a scene are told what is missing, by name', (
      tester,
    ) async {
      final server = SharingServer();
      final desk = await _open(tester, server);
      await _tap(tester, _key('reviewer-add'));
      await _tap(tester, _key('person-5'));
      await _tap(tester, _key('reviewer-save'));
      expect(
        find.text(
          'Clara Obermaier ist jetzt Reviewer. Wähle noch Szenen dafür aus.',
        ),
        findsOneWidget,
      );
      await _tap(tester, _key('reviewer-remove-5'));
      expect(server.reviewers, isEmpty);
      expect(
        find.text('Clara Obermaier ist nicht mehr Reviewer.'),
        findsOneWidget,
      );
      expect(_key('reviewer-5'), findsNothing);
      await _close(tester, desk);
    });

    testWidgets('the way back leads to the scenes', (tester) async {
      final desk = await _open(tester, SharingServer());
      await _tap(tester, _key('reviewer-add'));
      await _tap(tester, _key('person-5'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_key('share-scene-s1'), findsOneWidget);
      await _tap(tester, _key('reviewer-add'));
      await _tap(tester, find.byTooltip('Zurück'));
      expect(_key('share-scene-s1'), findsOneWidget);
      await _close(tester, desk);
    });

    testWidgets('cannot be found where nobody else is', (tester) async {
      final desk = await _open(tester, SharingServer()..people = []);
      expect(
        find.text('Außer dir hat noch niemand Zugang zur App.'),
        findsOneWidget,
      );
      expect(_key('reviewer-add'), findsNothing);
      await _close(tester, desk);
    });
  });

  group('when something goes wrong', () {
    testWidgets('the choice stays, and it can be tried again', (tester) async {
      final server = _shared();
      final desk = await _open(tester, server);
      await _tap(tester, _key('share-scene-s2'));
      await _tap(tester, _key('share-to-all'));
      server.offline = true;
      await _tap(tester, _key('share-save'));
      expect(find.textContaining('Keine Antwort vom Server'), findsOneWidget);
      expect(find.text('Nicht gespeichert'), findsOneWidget);
      expect(_chosen(tester), {'s2'});
      server
        ..offline = false
        ..refuseStories = jsonResponse({
          'error': 'Das geht gerade nicht.',
        }, 500);
      await _tap(tester, _key('share-save'));
      expect(find.text('Das geht gerade nicht.'), findsOneWidget);
      server.refuseStories = null;
      await _tap(tester, _key('share-save'));
      expect(_key('share-error'), findsNothing);
      expect(server.shown['s2']!['readers'], 'all');
      await _close(tester, desk);
    });

    testWidgets('nothing is said to be private that is not known', (
      tester,
    ) async {
      final server = _shared()
        ..refuseStories = jsonResponse({'error': 'Gerade nicht.'}, 503);
      final desk = await _open(tester, server);
      expect(find.byType(LoadError), findsOneWidget);
      expect(find.text('Nur du'), findsNothing);
      server.refuseStories = null;
      await _tap(tester, find.text('Erneut versuchen'));
      expect(_readers(tester), ['Reviewer', 'Nur du', 'Ensemble']);
      await _close(tester, desk);
    });
  });

  testWidgets('is a dialog on a wide window', (tester) async {
    final desk = await _open(tester, _shared(), size: const Size(1200, 800));
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    await _tap(tester, find.byTooltip('Schließen'));
    expect(find.byType(Dialog), findsNothing);
    await _close(tester, desk);
  });

  group('pages', () {
    setUpAll(loadRoboto);
    for (final (name, steps) in <(String, List<String>)>[
      ('the scenes and who reads them', []),
      ('some scenes for everybody', ['share-scenes-all', 'share-to-all']),
      ('a new state', ['share-scene-s1']),
      ('what was done', ['share-scene-s2', 'share-to-review', 'share-save']),
      ('people to choose', ['reviewer-add', 'person-5']),
    ]) {
      testPage(name, (tester, brightness) async {
        final desk = await _open(
          tester,
          _shared(),
          size: tester.view.physicalSize,
          textScale: tester.platformDispatcher.textScaleFactor,
          brightness: brightness,
        );
        for (final step in steps) {
          await _tap(tester, _key(step));
        }
        return desk.dispose;
      });
    }
  });
}

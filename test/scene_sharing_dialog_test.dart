import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/story/story_card.dart';
import 'package:theater_app/features/script_editor/state/scene_sharing.dart';
import 'package:theater_app/features/script_editor/ui/story/sharing/story_sharing.dart';
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show jsonResponse, signIn;
import 'page_quality.dart';
import 'probentag_fixture.dart';
import 'story_sharing_fixture.dart';

/// The dialog in front of the script by the lake.
class _Desk {
  _Desk(this.controller, this.editor, this.sharing);
  final AppController controller;
  final ReviewedEditor editor;
  final SceneSharing sharing;

  String role(String name) =>
      editor.source.roles.firstWhere((r) => r.name == name).id;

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
  Size size = const Size(420, 2600),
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
            onPressed: () => scene == null
                ? showStorySharing(
                    context,
                    controller,
                    productionId: editor.productionId,
                    title: 'Am See',
                    scenes: sharing,
                  )
                : showSceneSharing(
                    context,
                    controller,
                    scenes: sharing,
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

/// The scenes switched on.
Set<String> _on(WidgetTester tester) => {
  for (final id in ['s1', 's2', 's3'])
    if (tester
        .widget<SwitchRow>(
          find.ancestor(
            of: _key('share-scene-$id'),
            matching: find.byType(SwitchRow),
          ),
        )
        .value)
      id,
};

/// Answers the question whether to take a share back.
Future<void> _confirm(WidgetTester tester, String answer) => _tap(
  tester,
  find.descendant(of: find.byType(AlertDialog), matching: find.text(answer)),
);

bool _canPress(WidgetTester tester, String key) =>
    tester.widget<FilledButton>(_key(key)).onPressed != null;

JsonMap _share(
  String mode, {
  List<String> scenes = const [],
  List<String> areas = const [],
}) => {
  'mode': mode,
  'areas': areas,
  'writes': mode == 'write',
  'scenes': scenes,
};

/// Clara plays ANNA, the others nothing yet.
SharingServer _server() => SharingServer(sceneShares: true)
  ..people = [
    {
      'id': 5,
      'name': 'Clara Obermaier',
      'editor': false,
      'plays': ['ANNA'],
    },
    {'id': 3, 'name': 'Jörg Köhler', 'editor': true, 'plays': <String>[]},
    {
      'id': 9,
      'name': 'Wilhelmine Brandstetter',
      'editor': true,
      'plays': <String>[],
    },
  ];

SharingServer _shared() => _server()
  ..shares[3] = _share('write', areas: ['concept'])
  ..shares[5] = _share('cast', scenes: ['s1', 's3'])
  ..shares[9] = _share('review', scenes: ['s1'], areas: ['figures', 'strands'])
  ..stands['s1'] = {'at': '2026-12-20T17:00:00.000Z', 'changed': true}
  ..stands['s3'] = {'at': '2026-12-21T17:00:00.000Z', 'changed': false};

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  testWidgets('says who sees what, and as whom', (tester) async {
    final desk = await _open(tester, _shared());
    for (final group in ['Co-Autoren', 'Reviewer', 'Schauspieler']) {
      expect(find.text(group), findsOneWidget);
    }
    expect(find.text('Ganzer Text · Stoff'), findsOneWidget);
    expect(find.text('2 Szenen'), findsOneWidget);
    expect(find.text('1 Szene · Figuren, Stränge'), findsOneWidget);
    await _close(tester, desk);
  });

  testWidgets('shares scenes and areas with a reviewer', (tester) async {
    final server = _server();
    final desk = await _open(tester, server);
    expect(find.text('Noch für niemanden freigegeben.'), findsOneWidget);
    await _tap(tester, _key('share-add'));
    await _tap(tester, _key('share-person-3'));
    // The first choice is a reviewer, with nothing chosen for the author.
    expect(_on(tester), isEmpty);
    expect(_canPress(tester, 'share-save'), isFalse);
    await _tap(tester, _key('share-scene-s2'));
    await _tap(tester, _key('share-area-concept'));
    expect(find.text('1 Szene · Stoff'), findsOneWidget);
    await _tap(tester, _key('share-save'));
    expect(server.changes, [
      {
        'people': [
          {
            'personId': 3,
            'mode': 'review',
            'areas': ['concept'],
            'scenes': ['s2'],
          },
        ],
        'seq': 7,
      },
    ]);
    expect(find.text('Freigabe für Jörg Köhler gespeichert.'), findsOneWidget);
    expect(find.text('1 Szene · Stoff'), findsOneWidget);
    expect(desk.sharing.isShared('s2'), isTrue);
    await _close(tester, desk);
  });

  testWidgets('each kind has its own choices', (tester) async {
    final server = _server();
    final desk = await _open(tester, server);
    await _tap(tester, _key('share-add'));
    await _tap(tester, _key('share-person-3'));
    await _tap(tester, _key('share-cast'));
    expect(find.text('Szenen'), findsOneWidget);
    expect(find.text('Bereiche'), findsNothing);
    await _tap(tester, _key('share-scenes-all'));
    expect(_on(tester), {'s1', 's2', 's3'});
    expect(find.text('3 Szenen'), findsOneWidget);
    await _tap(tester, _key('share-writes'));
    expect(find.text('Szenen'), findsNothing);
    expect(find.text('Bereiche'), findsOneWidget);
    // Without an area nobody writes along.
    expect(_canPress(tester, 'share-save'), isFalse);
    await _tap(tester, _key('share-area-concept'));
    await _tap(tester, _key('share-save'));
    expect(jsonList(server.changes.single['people']).single, {
      'personId': 3,
      'mode': 'write',
      'areas': ['concept'],
      'scenes': <String>[],
    });
    await _close(tester, desk);
  });

  testWidgets('chooses the scenes of a role, the own one first', (
    tester,
  ) async {
    final desk = await _open(tester, _server());
    await _tap(tester, _key('share-add'));
    await _tap(tester, _key('share-person-5'));
    await _tap(tester, _key('share-cast'));
    expect(find.text('Szenen mit ANNA'), findsOneWidget);
    await _tap(tester, _key('share-role-ANNA'));
    expect(_on(tester), {'s1', 's3'});
    await _tap(tester, _key('share-roles'));
    await _tap(tester, _key('share-role-CLARA'));
    expect(_on(tester), {'s1', 's2', 's3'});
    await _tap(tester, _key('share-scene-s1'));
    expect(_on(tester), {'s2', 's3'});
    await _close(tester, desk);
  });

  testWidgets('who may not edit scripts cannot write along', (tester) async {
    final desk = await _open(tester, _server());
    await _tap(tester, _key('share-add'));
    await _tap(tester, _key('share-person-5'));
    expect(find.textContaining('nicht mitschreiben'), findsOneWidget);
    await _tap(tester, _key('share-writes'));
    expect(
      tester
          .widget<RadioGroup<ShareMode>>(find.byType(RadioGroup<ShareMode>))
          .groupValue,
      ShareMode.review,
    );
    await _close(tester, desk);
  });

  testWidgets('scenes that lie aside stay with whoever has them', (
    tester,
  ) async {
    final server = _shared();
    final desk = await _open(
      tester,
      server,
      prepare: (editor) => editor.parkScene('s3'),
    );
    await _tap(tester, _key('share-5'));
    expect(_key('share-scene-s3'), findsNothing);
    expect(
      find.textContaining('Dazu kommt 1 Szene aus der Ablage'),
      findsOneWidget,
    );
    expect(_canPress(tester, 'share-save'), isFalse);
    await _tap(tester, _key('share-scene-s2'));
    await _tap(tester, _key('share-save'));
    final sent = jsonMap(jsonList(server.changes.single['people']).single);
    expect({...jsonList(sent['scenes'])}, {'s1', 's2', 's3'});
    await _close(tester, desk);
  });

  group('with nothing chosen', () {
    testWidgets('a share is taken back where it else is saved', (tester) async {
      final server = _shared();
      final desk = await _open(tester, server);
      await _tap(tester, _key('share-5'));
      await _tap(tester, _key('share-scene-s1'));
      expect(_key('share-save'), findsOneWidget);
      await _tap(tester, _key('share-scene-s3'));
      expect(_key('share-save'), findsNothing);
      expect(
        find.text('Clara Obermaier sieht dann nichts mehr davon.'),
        findsOneWidget,
      );
      expect(find.text('Nichts gewählt'), findsOneWidget);
      await _tap(tester, _key('share-take-back-all'));
      await _confirm(tester, 'Abbrechen');
      expect(server.changes, isEmpty);
      await _tap(tester, _key('share-take-back-all'));
      await _confirm(tester, 'Zurücknehmen');
      expect(server.changes, [
        {
          'people': [
            {
              'personId': 5,
              'mode': 'cast',
              'areas': <String>[],
              'scenes': <String>[],
            },
          ],
        },
      ]);
      expect(
        find.text('Clara Obermaier sieht nichts mehr davon.'),
        findsOneWidget,
      );
      expect(_key('share-5'), findsNothing);
      await _close(tester, desk);
    });

    testWidgets('it can be tried again after an error', (tester) async {
      final server = _shared();
      final desk = await _open(tester, server);
      await _tap(tester, _key('share-3'));
      await _tap(tester, _key('share-area-concept'));
      expect(find.text('Kein Bereich gewählt'), findsOneWidget);
      expect(
        find.text('Jörg Köhler sieht dann nichts mehr von der Story.'),
        findsOneWidget,
      );
      server.offline = true;
      await _tap(tester, _key('share-take-back-all'));
      await _confirm(tester, 'Zurücknehmen');
      expect(_key('share-error'), findsOneWidget);
      expect(find.text('Nicht gespeichert'), findsOneWidget);
      expect(_canPress(tester, 'share-take-back-all'), isTrue);
      server.offline = false;
      await _tap(tester, _key('share-take-back-all'));
      await _confirm(tester, 'Zurücknehmen');
      expect(server.shares.keys, isNot(contains(3)));
      expect(_key('share-error'), findsNothing);
      await _close(tester, desk);
    });

    testWidgets('whoever changes sides is not to lose the share', (
      tester,
    ) async {
      final server = _shared()..shares[9] = _share('review', scenes: ['s1']);
      final desk = await _open(tester, server);
      void lacks(String state, String hint) {
        expect(find.text(state), findsOneWidget);
        expect(find.text(hint), findsOneWidget);
        expect(_canPress(tester, 'share-save'), isFalse);
        expect(_key('share-take-back-all'), findsNothing);
      }

      await _tap(tester, _key('share-9'));
      await _tap(tester, _key('share-writes'));
      lacks('Kein Bereich gewählt', 'Wähle mindestens einen Bereich.');
      await _tap(tester, _key('share-cast'));
      await _tap(tester, _key('share-scene-s1'));
      lacks('Nichts gewählt', 'Wähle mindestens eine Szene.');
      // As what they were, nothing is left of it.
      await _tap(tester, _key('share-reads'));
      expect(_key('share-take-back-all'), findsOneWidget);
      await _tap(tester, _key('share-writes'));
      await _tap(tester, _key('share-area-concept'));
      await _tap(tester, _key('share-save'));
      expect(server.shares[9]!['mode'], 'write');
      await _tap(tester, _key('share-9'));
      await _tap(tester, _key('share-reads'));
      await _tap(tester, _key('share-area-concept'));
      lacks(
        'Nichts gewählt',
        'Wähle mindestens eine Szene oder einen Bereich.',
      );
      await _close(tester, desk);
    });

    testWidgets('a co-author who may no longer write can lose the share', (
      tester,
    ) async {
      final server = _shared()..shares[5] = _share('write', areas: ['concept']);
      final desk = await _open(tester, server);
      await _tap(tester, _key('share-5'));
      await _tap(tester, _key('share-area-concept'));
      expect(_canPress(tester, 'share-take-back-all'), isTrue);
      await _close(tester, desk);
    });

    testWidgets('there is nothing to save for somebody new', (tester) async {
      final desk = await _open(tester, _server());
      await _tap(tester, _key('share-add'));
      await _tap(tester, _key('share-person-3'));
      expect(_canPress(tester, 'share-save'), isFalse);
      await _tap(tester, _key('share-scene-s2'));
      expect(_canPress(tester, 'share-save'), isTrue);
      await _tap(tester, _key('share-scene-s2'));
      expect(_canPress(tester, 'share-save'), isFalse);
      expect(find.text('Noch nichts gewählt'), findsOneWidget);
      expect(_key('share-take-back-all'), findsNothing);
      await _close(tester, desk);
    });
  });

  group('actors', () {
    testWidgets('come with their scenes, several at once', (tester) async {
      final server = _server();
      final desk = await _open(
        tester,
        server,
        prepare: (editor) => editor.addCard(
          CardKind.figure,
          fields: {
            'role': editor.source.roles.firstWhere((r) => r.name == 'CLARA').id,
            'people': ['3'],
          },
        ),
      );
      await _tap(tester, _key('share-add-actors'));
      expect(find.text('Mit einer Rolle'), findsOneWidget);
      expect(find.text('ANNA · 2 Szenen'), findsOneWidget);
      // Whom the author only imagines in a part is called that way.
      expect(find.text('Deine Wunschbesetzung'), findsOneWidget);
      expect(find.text('CLARA · 1 Szene'), findsOneWidget);
      expect(find.textContaining('erfährt sie aber von dem Stück'), findsOne);
      expect(find.text('Alle anderen'), findsOneWidget);
      expect(_canPress(tester, 'actors-next'), isFalse);
      for (final id in [5, 3, 9]) {
        await _tap(tester, _key('actor-$id'));
      }
      expect(find.text('3 Personen gewählt'), findsOneWidget);
      await _tap(tester, _key('actors-next'));
      expect(find.text('ANNA · Szenen 1, 3'), findsOneWidget);
      expect(find.text('CLARA · Szene 2'), findsOneWidget);
      expect(
        find.text('Noch ohne Szenen: Wilhelmine Brandstetter'),
        findsOneWidget,
      );
      expect(_canPress(tester, 'share-save'), isFalse);
      await _tap(tester, _key('actor-scenes-9'));
      await _tap(tester, _key('share-scenes-all'));
      await _tap(tester, _key('actors-done'));
      expect(find.text('Alle Szenen'), findsOneWidget);
      await _tap(tester, _key('share-save'));
      expect(
        {
          for (final p in jsonList(server.changes.single['people']))
            jsonMap(p)['personId']: (
              jsonMap(p)['mode'],
              '${jsonMap(p)['scenes']}',
            ),
        },
        {
          5: ('cast', '[s1, s3]'),
          3: ('cast', '[s2]'),
          9: ('cast', '[s1, s2, s3]'),
        },
      );
      expect(find.text('Szenen für 3 Personen freigegeben.'), findsOneWidget);
      await _close(tester, desk);
    });

    testWidgets('can all get the same scenes', (tester) async {
      final server = _server();
      final desk = await _open(tester, server);
      await _tap(tester, _key('share-add-actors'));
      await _tap(tester, _key('actor-3'));
      await _tap(tester, _key('actor-9'));
      await _tap(tester, _key('actors-next'));
      await _tap(tester, _key('actor-scenes-all'));
      await _tap(tester, _key('share-scene-s2'));
      await _tap(tester, _key('actors-done'));
      await _tap(tester, _key('share-save'));
      expect(server.shares[3]!['scenes'], ['s2']);
      expect(server.shares[9]!['scenes'], ['s2']);
      await _close(tester, desk);
    });

    testWidgets('chosen ones are not lost by going back or by an error', (
      tester,
    ) async {
      final server = _server();
      final desk = await _open(tester, server);
      await _tap(tester, _key('share-add-actors'));
      await _tap(tester, _key('actor-5'));
      await _tap(tester, _key('actors-next'));
      server.offline = true;
      await _tap(tester, _key('share-save'));
      expect(_key('share-error'), findsOneWidget);
      expect(find.text('ANNA · Szenen 1, 3'), findsOneWidget);
      await _tap(tester, find.byTooltip('Zurück'));
      expect(find.text('1 Person gewählt'), findsOneWidget);
      await _tap(tester, find.byTooltip('Zurück'));
      expect(find.byType(AlertDialog), findsOneWidget);
      await _tap(tester, find.text('Weiter bearbeiten'));
      await _tap(tester, _key('actors-next'));
      server.offline = false;
      await _tap(tester, _key('share-save'));
      expect(find.text('Szenen für 1 Person freigegeben.'), findsOneWidget);
      await _close(tester, desk);
    });
  });

  group('a new state', () {
    testWidgets('is released for the changed scenes that are chosen', (
      tester,
    ) async {
      final server = _shared()
        ..stands['s3'] = {'at': '2026-12-21T17:00:00.000Z', 'changed': true};
      final desk = await _open(tester, server);
      expect(
        find.text('2 freigegebene Szenen haben sich geändert.'),
        findsOneWidget,
      );
      await _tap(tester, _key('share-release'));
      expect(
        find.textContaining('Clara Obermaier und Wilhelmine Brandstetter'),
        findsOneWidget,
      );
      await _tap(tester, _key('release-s3'));
      await _tap(tester, _key('share-save'));
      expect(server.releases, [
        ['s1'],
      ]);
      // Once to know what has changed, and once more to release it.
      expect(desk.editor.flushed, 2);
      expect(
        find.text('Eine freigegebene Szene hat sich geändert.'),
        findsOneWidget,
      );
      expect(find.text('Neuer Stand für 1 Szene freigegeben.'), findsOneWidget);
      await _close(tester, desk);
    });

    testWidgets('is not released unseen when somebody else wrote', (
      tester,
    ) async {
      final server = _shared()..newestSeq = 9;
      final desk = await _open(tester, server);
      desk.editor.newer = 9;
      await _tap(tester, _key('share-release'));
      await _tap(tester, _key('share-save'));
      expect(find.textContaining('inzwischen geändert'), findsOneWidget);
      expect(server.releases, isEmpty);
      // By now the new state is here.
      await _tap(tester, _key('share-save'));
      expect(server.releases, [
        ['s1'],
      ]);
      await _close(tester, desk);
    });

    testWidgets('waits until the text is saved', (tester) async {
      final server = _shared();
      final desk = await _open(tester, server);
      desk.editor.saveState = SaveState.offline;
      await _tap(tester, _key('share-release'));
      await _tap(tester, _key('share-save'));
      expect(find.textContaining('noch nicht gespeichert'), findsOneWidget);
      expect(server.releases, isEmpty);
      await _close(tester, desk);
    });

    testWidgets('can follow an edition', (tester) async {
      final server = _shared()..stands.clear();
      final desk = await _open(
        tester,
        server,
        prepare: (editor) => editor.hasUnpublished = true,
      );
      expect(find.textContaining('wie veröffentlicht'), findsOneWidget);
      await _tap(tester, _key('share-release'));
      await _tap(tester, _key('share-save'));
      expect(server.releases, [
        ['s1', 's3'],
      ]);
      expect(_key('share-changed'), findsNothing);
      await _close(tester, desk);
    });
  });

  group('one scene', () {
    testWidgets('has a switch for everybody, sent together', (tester) async {
      final server = _shared()..shares.remove(5);
      final desk = await _open(tester, server, scene: 's1');
      expect(find.text('Haben schon eine Freigabe'), findsOneWidget);
      expect(find.text('Mit Rolle in dieser Szene'), findsOneWidget);
      expect(find.textContaining('ohnehin: Jörg Köhler'), findsOneWidget);
      expect(find.text('Für 1 Person'), findsOneWidget);
      expect(_canPress(tester, 'share-save'), isFalse);
      await _tap(tester, _key('share-to-9'));
      await _tap(tester, _key('share-to-5'));
      await _tap(tester, _key('share-save'));
      expect(
        [for (final p in jsonList(server.changes.single['people'])) p],
        [
          {
            'personId': 5,
            'mode': 'cast',
            'areas': <String>[],
            'scenes': ['s1'],
          },
          {
            'personId': 9,
            'mode': 'review',
            'areas': ['figures', 'strands'],
            'scenes': <String>[],
          },
        ],
      );
      // Closed, and said below.
      expect(find.text('Szene freigeben'), findsNothing);
      expect(find.text('Freigabe gespeichert.'), findsOneWidget);
      await _close(tester, desk);
    });

    testWidgets('takes the only one somebody has', (tester) async {
      final server = _shared()..shares[5] = _share('cast', scenes: ['s3']);
      final desk = await _open(tester, server, scene: 's3');
      await _tap(tester, _key('share-to-5'));
      expect(find.textContaining('sieht dann nichts mehr'), findsOneWidget);
      await _tap(tester, _key('share-save'));
      expect(server.shares.keys, isNot(contains(5)));
      await _close(tester, desk);
    });

    testWidgets('says that it has changed, and releases it', (tester) async {
      final server = _shared();
      final desk = await _open(tester, server, scene: 's1');
      expect(find.textContaining('Stand vom 20. Dezember'), findsOneWidget);
      await _tap(tester, _key('share-release'));
      expect(server.releases, [
        ['s1'],
      ]);
      expect(_key('share-release'), findsNothing);
      expect(find.textContaining('Stand vom 24. Dezember'), findsOneWidget);
      await _close(tester, desk);
    });

    testWidgets('keeps the choice when the server refuses it', (tester) async {
      final server = _shared();
      final desk = await _open(tester, server, scene: 's3');
      await _tap(tester, _key('share-to-9'));
      server.refuseStories = jsonResponse({
        'error': 'Das geht gerade nicht.',
      }, 500);
      await _tap(tester, _key('share-save'));
      expect(_key('share-error'), findsOneWidget);
      server.refuseStories = null;
      await _tap(tester, _key('share-save'));
      expect(server.shares[9]!['scenes'], ['s1', 's3']);
      await _close(tester, desk);
    });
  });

  group('the working copy', () {
    bool isOpen(WidgetTester tester) =>
        tester.widget<SwitchListTile>(_key('share-copy-open')).value;

    testWidgets('is not worth a word before the play is published', (
      tester,
    ) async {
      for (final (open, about) in [
        (null, 'Was du hier schreibst'),
        (false, 'Was du hier schreibst'),
        // An open draft somebody else began, in which only the story is theirs.
        (true, 'Am Text schreiben alle mit'),
      ]) {
        final server = _shared()
          ..copyOpen = open
          ..copyPublished = false;
        final desk = await _open(tester, server);
        expect(find.text('Mehr'), findsNothing);
        expect(find.textContaining('Arbeitsfassung'), findsNothing);
        expect(find.textContaining(about), findsOneWidget);
        await _tap(tester, _key('share-3'));
        expect(
          find.textContaining('noch nicht veröffentlicht'),
          open == false ? findsOneWidget : findsNothing,
        );
        await _close(tester, desk);
      }
    });

    testWidgets('is opened to all below everything else, and closed again', (
      tester,
    ) async {
      final server = _shared()..copyOpen = false;
      final desk = await _open(tester, server);
      expect(find.textContaining('Was du seitdem schreibst'), findsOneWidget);
      expect(find.textContaining('Arbeitsfassung'), findsNothing);
      expect(
        tester.getTopLeft(_key('share-more')).dy,
        greaterThan(tester.getTopLeft(find.text('Schauspieler')).dy),
      );
      await _tap(tester, _key('share-more'));
      expect(isOpen(tester), isFalse);
      await _tap(tester, _key('share-copy-open'));
      expect([server.copyOpen, isOpen(tester)], [true, true]);
      await _tap(tester, find.byTooltip('Zurück'));
      expect(find.textContaining('Am Text schreiben alle mit'), findsOneWidget);
      await _tap(tester, _key('share-more'));
      await _tap(tester, _key('share-copy-open'));
      expect([server.copyOpen, isOpen(tester)], [false, false]);
      await _close(tester, desk);
    });

    testWidgets('stays open to whoever has written in it, by name', (
      tester,
    ) async {
      final server = _shared()
        ..copyOpen = true
        ..writer = 'Jörg Köhler';
      final desk = await _open(tester, server);
      await _tap(tester, _key('share-more'));
      await _tap(tester, _key('share-copy-open'));
      expect(isOpen(tester), isTrue);
      expect(find.textContaining('Jörg Köhler hat auch'), findsOneWidget);
      server.offline = true;
      await _tap(tester, _key('share-copy-open'));
      expect(isOpen(tester), isTrue);
      expect(find.textContaining('Keine Antwort'), findsOneWidget);
      await _close(tester, desk);
    });
  });

  group('pages', () {
    setUpAll(loadRoboto);
    for (final (name, scene, steps) in <(String, String?, List<String>)>[
      ('the shares by kind', null, []),
      ('a reviewer with scenes', null, ['share-9']),
      ('an actor with scenes', null, ['share-5']),
      (
        'a share with nothing left',
        null,
        ['share-5', 'share-scene-s1', 'share-scene-s3'],
      ),
      ('a co-author who is to act', null, ['share-3', 'share-cast']),
      ('a new state', null, ['share-release']),
      ('actors to choose', null, ['share-add-actors']),
      ('one scene', 's1', []),
      ('the shares of a published play', null, []),
      ('what is rarely needed', null, ['share-more', 'share-copy-open']),
    ]) {
      testPage(name, (tester, brightness) async {
        final server = _shared();
        if (name.contains('published') || steps.contains('share-more')) {
          server.copyOpen = true;
          server.writer = 'Wilhelmine Brandstetter';
        }
        if (steps.contains('share-add-actors')) server.shares.clear();
        final desk = await _open(
          tester,
          server,
          scene: scene,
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
    testPage('the scenes of the chosen actors', (tester, brightness) async {
      final desk = await _open(
        tester,
        _server(),
        size: tester.view.physicalSize,
        textScale: tester.platformDispatcher.textScaleFactor,
        brightness: brightness,
      );
      for (final step in [
        'share-add-actors',
        'actor-5',
        'actor-9',
        'actors-next',
      ]) {
        await _tap(tester, _key(step));
      }
      return desk.dispose;
    });
  });
}

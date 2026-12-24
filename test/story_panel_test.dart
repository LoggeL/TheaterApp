import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/story_edits.dart';
import 'package:theater_app/features/script_editor/ui/desk/writing_desk.dart';
import 'package:theater_app/features/script_editor/ui/manuscript/manuscript_view.dart';
import 'package:theater_app/features/script_editor/ui/story/capture/thought.dart';
import 'package:theater_app/features/script_editor/ui/story/panel/story_panel.dart';
import 'package:theater_app/features/script_editor/ui/workspace/editor_workspace.dart';

import 'page_quality.dart';
import 'probentag_fixture.dart' show brokenWords;
import 'script_editor_ui_keyboard.dart';
import 'story_fixture.dart';

final _shooting = Platform.environment.containsKey('STORY_SHOTS');

/// 60 scenes, 40 characters, 300 steps in 12 strands.
MemoryEditor _large() => MemoryEditor(
  ScriptSource(
    productionId: 'lang',
    roles: [
      for (var i = 0; i < 40; i++) SourceRole(id: 'r$i', name: 'ROLLE $i'),
    ],
    scenes: [
      for (var i = 0; i < 60; i++)
        SourceScene(id: 's$i', number: '${i + 1}', title: 'Am Hang $i'),
    ],
    blocks: [
      for (var i = 0; i < 1800; i++)
        SourceBlock(
          id: 'b$i',
          sceneId: 's${i ~/ 30}',
          kind: BlockKind.dialogue,
          roles: ['r${i % 40}'],
          text: 'Satz $i, so lang wie ein Satz im Stück.',
        ),
    ],
    cards: [
      for (var i = 0; i < 12; i++)
        StoryCard.of(
          CardKind.strand,
          id: 'st$i',
          fields: {'title': 'Strang $i', 'order': 'a${i + 10}'},
        ),
      for (var i = 0; i < 300; i++)
        StoryCard.of(
          CardKind.beat,
          id: 'schritt$i',
          fields: {
            'title': 'Schritt $i',
            'strand': 'st${i % 11}',
            'scene': 's${i % 60}',
            'order': 'a${i + 100}',
          },
        ),
    ],
  ),
);

void main() {
  setUpAll(loadStoryFonts);
  tearDown(ThoughtDrafts.clear);

  final desktop = TargetPlatformVariant.only(TargetPlatform.linux);
  final panel = find.byType(StoryPanel);
  Finder here(Finder what) => find.descendant(of: panel, matching: what);
  Finder text(String text) => here(find.text(text));
  Finder field(String label) => here(
    find.byWidgetPredicate(
      (w) => w is TextField && w.focusNode?.debugLabel == label,
    ),
  );

  late MemoryEditor editor;
  late Typist typist;

  /// The whole editor with the panel beside the text.
  Future<void> openEditor(
    WidgetTester tester, {
    Size size = const Size(1440, 900),
    double scale = 1,
    Brightness brightness = Brightness.light,
    String blockId = 'b20',
    MemoryEditor? of,
  }) async {
    setDevice(tester, size, textScale: scale);
    editor = of ?? storyEditor();
    typist = Typist(tester);
    await tester.pumpWidget(
      stageApp(
        EditorWorkspace(
          editor: editor,
          title: 'Der letzte Bus',
          blockId: blockId,
        ),
        brightness: brightness,
      ),
    );
    await tester.pumpAndSettle();
    if (size.width < 900) {
      await tester.tap(
        find.byTooltip('Story, Rollen, Prüfung, Notizen, Verlauf'),
      );
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Story').first);
    await tester.pumpAndSettle();
    expect(panel, findsOneWidget);
  }

  /// The panel alone, with a field beside it to write in.
  Future<(ValueNotifier<String?>, List<String>)> openPanel(
    WidgetTester tester, {
    MemoryEditor? of,
    String? scene = 's3',
    double width = 380,
    double height = 1700,
    double scale = 1,
    bool sheet = false,
    Brightness brightness = Brightness.light,
  }) async {
    setDevice(tester, Size(width + 200, height), textScale: scale);
    editor = of ?? storyEditor();
    typist = Typist(tester);
    final reading = ValueNotifier(scene), opened = <String>[];
    addTearDown(reading.dispose);
    final story = storyDesk(editor, opened: opened);
    await tester.pumpWidget(
      stageApp(
        Scaffold(
          body: Row(
            children: [
              const SizedBox(
                width: 200,
                child: TextField(key: ValueKey('beside')),
              ),
              SizedBox(
                width: width,
                child: StoryPanel(
                  story: story,
                  scene: reading,
                  onOpened: sheet ? () => opened.add('closed') : null,
                ),
              ),
            ],
          ),
        ),
        brightness: brightness,
      ),
    );
    await tester.pumpAndSettle();
    return (reading, opened);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  WritingDesk desk(WidgetTester tester) =>
      tester.widget<ManuscriptView>(find.byType(ManuscriptView)).desk;

  group('looks', () {
    for (final (name, size, scale, brightness) in [
      if (_shooting) ('light', const Size(1440, 900), 1.0, Brightness.light),
      if (_shooting) ('dark', const Size(1440, 900), 1.0, Brightness.dark),
      if (_shooting) ('phone', const Size(390, 844), 1.0, Brightness.light),
      ('small-large', const Size(320, 640), 2.0, Brightness.light),
    ]) {
      testWidgets(name, (tester) async {
        final story = storyEditor()
          ..writeSceneSheet('s3', {
            'goal': 'Marta will, dass alle ruhig bleiben.',
            'turn': 'Das Kind kennt den Schlüssel.',
          })
          ..addPage(
            text:
                'Die Laterne flackert, wenn das Kind spricht.\n'
                'Erst am Ende geht sie aus.',
            links: ['role:KIND'],
          );
        await openEditor(
          tester,
          size: size,
          scale: scale,
          brightness: brightness,
          of: story,
        );
        final list = here(find.byType(ListView));
        Future<void> look(String part) async {
          expect(tester.takeException(), isNull, reason: part);
          expect(brokenWords(tester), isEmpty, reason: part);
          await shoot(tester, 'panel-$name-$part');
        }

        /// Rows out of sight are not there yet.
        Future<void> seek(Finder what) async {
          await tester.scrollUntilVisible(
            what,
            size.height * .2,
            scrollable: find
                .descendant(of: list, matching: find.byType(Scrollable))
                .first,
          );
          await tester.pumpAndSettle();
        }

        await look('1');
        // What a new step looks like, half written.
        await seek(text('Schritt'));
        await tester.tap(text('Schritt'));
        await tester.pumpAndSettle();
        await typist.type('Es fängt an zu regnen');
        await tester.pumpAndSettle();
        await look('step');
        await tester.ensureVisible(text('Fertig'));
        await tester.pumpAndSettle();
        await tester.tap(text('Fertig'));
        await tester.pumpAndSettle();
        await seek(text('MARTA'));
        await tester.tap(here(find.text('MARTA')));
        await tester.pumpAndSettle();
        await look('2');
        for (var i = 3; i < (_shooting ? (scale > 1 ? 8 : 5) : 6); i++) {
          await tester.drag(list, Offset(0, -size.height * .5));
          await tester.pumpAndSettle();
          await look('$i');
        }
        await close(tester);
      }, variant: desktop);
    }

    for (final width in [340.0, 400.0]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('$width wide with text of $scale', (tester) async {
          await openPanel(tester, width: width, scale: scale, height: 4200);
          await tester.tap(text('Schritt'));
          await tester.tap(text('MARTA'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(brokenWords(tester), isEmpty);
          await close(tester);
        });
      }
    }

    testPage('The story beside the text', (tester, brightness) async {
      final desk = storyDesk(
        storyEditor()..writeSceneSheet('s3', {'goal': 'Ruhe bewahren.'}),
      );
      final scene = ValueNotifier<String?>('s3');
      await tester.pumpWidget(
        stageApp(
          Scaffold(
            body: StoryPanel(story: desk, scene: scene, onOpened: () {}),
          ),
          brightness: brightness,
        ),
      );
      return scene.dispose;
    });
  });

  group('the scene', () {
    testWidgets('is the one that is written in', (tester) async {
      await openEditor(tester);
      expect(text('An der Haltestelle'), findsOneWidget);
      expect(text('Szene 3 · Stillstand'), findsOneWidget);
      await tester.tap(find.text('Der Aushang').first);
      await tester.pumpAndSettle();
      expect(text('Szene 1 · Aufbruch'), findsOneWidget);
      expect(text('An der Haltestelle'), findsNothing);
      expect(text('Marta will Paul zum Mitfahren bringen.'), findsOneWidget);
      await close(tester);
    }, variant: desktop);

    for (final variant in [
      desktop,
      // There a field keeps the caret after a tap beside it.
      TargetPlatformVariant.only(TargetPlatform.android),
    ]) {
      testWidgets('stays while one writes in the panel', (tester) async {
        await openEditor(tester);
        // The caret is in scene 4, while scene 3 is higher up on the page.
        desk(tester).write(const WritingPlace('b29'));
        await tester.pumpAndSettle();
        expect(text('Der Schlüssel'), findsOneWidget);
        await tester.tap(text('Ziel'));
        await tester.pumpAndSettle();
        final reading = tester.widget<StoryPanel>(panel).scene;
        expect(reading.value, 's3');
        await typist.type('Ruhe bewahren');
        await tester.pump(const Duration(seconds: 2));
        expect(text('Der Schlüssel'), findsOneWidget);
        await tester.tap(find.bySemanticsLabel(RegExp('^Spannung')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Gespannt').last);
        await tester.pumpAndSettle();
        final sheet = editor.story.sheetOf('s4')!;
        expect((sheet['goal'], sheet['level']), ('Ruhe bewahren', '3'));
        expect(editor.story.sheetOf('s3')!['goal'], isEmpty);
        // Back in the text it follows again.
        await tester.tap(find.text('Der Aushang').first);
        await tester.pumpAndSettle();
        expect(text('Szene 1 · Aufbruch'), findsOneWidget);
        await close(tester);
      }, variant: variant);
    }

    testWidgets('may be missing, gone or new', (tester) async {
      final (reading, _) = await openPanel(tester, scene: null);
      expect(find.textContaining('Geh im Text in eine Szene'), findsOneWidget);
      reading.value = 's4';
      await tester.pumpAndSettle();
      expect(text('Der Schlüssel'), findsOneWidget);
      editor.deleteScene('s4');
      await tester.pumpAndSettle();
      expect(find.textContaining('Geh im Text in eine Szene'), findsOneWidget);
      await tester.tap(text('Gedanke festhalten'));
      await tester.pumpAndSettle();
      expect(find.text('Festhalten'), findsOneWidget);
      await close(tester);

      await openPanel(
        tester,
        of: MemoryEditor(const ScriptSource(productionId: 'leer')),
        scene: null,
      );
      expect(find.textContaining('Sobald es eine Szene gibt'), findsOneWidget);
      await close(tester);
    }, variant: desktop);

    testWidgets('without a plan is no more than a few quiet offers', (
      tester,
    ) async {
      await openPanel(tester, scene: 's6');
      expect(text('Szene 6'), findsOneWidget);
      for (final head in ['Zu erzählen', 'Wer dabei ist', 'Notizen']) {
        expect(text(head), findsNothing);
      }
      expect(text('Schritt'), findsOneWidget);
      expect(text('Gedanke'), findsOneWidget);
      await close(tester);
    });
  });

  group('written on', () {
    testWidgets('what the scene is for, and back', (tester) async {
      await openPanel(tester);
      await tester.tap(text('Widerstand'));
      await tester.pumpAndSettle();
      expect(field('conflict'), findsOneWidget);
      await typist.type('Der Fahrer schweigt');
      expect(editor.story.sheetOf('s3')!['conflict'], 'Der Fahrer schweigt');
      expect(editor.story.sheetOf('s3')!['level'], '4');
      while (editor.story.sheetOf('s3')!['conflict'].isNotEmpty) {
        expect(editor.canUndo, isTrue);
        editor.undo();
      }
      await tester.pumpAndSettle();
      expect(editor.story.sheetOf('s3')!['level'], '4');
      await close(tester);
    });

    testWidgets('what others change does not move the caret', (tester) async {
      await openPanel(tester);
      await tester.tap(text('Ziel'));
      await tester.pumpAndSettle();
      await typist.type('Ruhe');
      TextField goal() => tester.widget(field('goal'));
      goal().controller!.selection = const TextSelection.collapsed(offset: 2);
      editor
        ..updateCard('scene:s3', {'turn': 'Das Licht geht aus.'})
        ..updateCard('panne', {'title': 'Der Schlüssel liegt im Gras'})
        ..updateBlock('b21', text: 'Er kommt nie zurück.');
      await tester.pumpAndSettle(const Duration(seconds: 2));
      expect(goal().focusNode!.hasFocus, isTrue);
      expect(goal().controller!.text, 'Ruhe');
      expect(goal().controller!.selection.baseOffset, 2);
      expect(find.text('Das Licht geht aus.'), findsOneWidget);
      expect(find.text('Der Schlüssel liegt im Gras'), findsOneWidget);
      await close(tester);
    });

    testWidgets('how somebody speaks', (tester) async {
      final (_, opened) = await openPanel(tester);
      expect(
        text('Kurze Sätze, beantwortet Fragen mit Aufträgen.'),
        findsOneWidget,
      );
      expect(here(find.textContaining('BUSFAHRER  geplant')), findsOneWidget);
      await tester.tap(text('FRAU KRÖGER'));
      await tester.pumpAndSettle();
      await tester.tap(text('So spricht die Figur'));
      await tester.pumpAndSettle();
      await typist.type('In ganzen Absätzen');
      final figure = editor.story.figure('role:FRAU KRÖGER')!;
      expect(figure['voice'], 'In ganzen Absätzen');
      await tester.tap(text('Zum Bogen'));
      expect(opened, ['figures']);
      await close(tester);
    });

    testWidgets('steps are ticked off, renamed, taken out and deleted', (
      tester,
    ) async {
      final (_, opened) = await openPanel(tester);
      final handle = tester.ensureSemantics();
      final tick = find.bySemanticsLabel('Erzählt: Der Schlüssel ist weg');
      expect(tester.getSemantics(tick), isSemantics(isChecked: false));
      await tester.tap(tick);
      await tester.pumpAndSettle();
      expect(editor.card('panne')!.done, isTrue);
      expect(tester.getSemantics(tick), isSemantics(isChecked: true));
      expect(
        here(find.textContaining(RegExp(r'^Zu erzählen\s*1$'))),
        findsOneWidget,
      );
      editor.undo();
      await tester.pumpAndSettle();
      expect(tester.getSemantics(tick), isSemantics(isChecked: false));
      handle.dispose();

      await tester.enterText(
        find.widgetWithText(TextField, 'Nur eine Bank für drei'),
        'Zwei Bänke',
      );
      expect(editor.card('bank')!.title, 'Zwei Bänke');

      Future<void> choose(String step, String item) async {
        await tester.tap(find.byTooltip('Mehr zu „$step“'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(item));
        await tester.pumpAndSettle();
      }

      await tester.pumpAndSettle();
      await choose('Zwei Bänke', 'Aus der Szene nehmen');
      expect(editor.card('bank')!.scene, isEmpty);
      expect(editor.card('bank')!.strand, 'paar');
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(editor.card('bank')!.scene, 's3');
      await choose('Zwei Bänke', 'Löschen');
      expect(editor.card('bank'), isNull);
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(editor.card('bank')!.title, 'Zwei Bänke');
      await choose('Der Schlüssel ist weg', 'Bei den Strängen zeigen');
      expect(opened, ['strands']);
      await close(tester);
    });

    testWidgets('new steps, one after the other', (tester) async {
      await openPanel(tester);
      await tester.tap(text('Schritt'));
      await tester.pumpAndSettle();
      await typist.type('Es regnet');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      var step = editor.story.beatsIn('s3').last;
      expect((step.title, step.strand), ('Es regnet', 'bus'));

      // On with the next one, elsewhere, and no key to end it.
      expect(field('new step'), findsOneWidget);
      await typist.type('Er friert');
      await tester.tap(text('Marta und Paul').last);
      await tester.pumpAndSettle();
      expect(field('new step'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('beside')));
      await tester.pumpAndSettle();
      expect(field('new step'), findsNothing);
      step = editor.story.beatsOf('paar').last;
      expect((step.title, step.scene), ('Er friert', 's3'));
      final count = editor.source.cards.length;

      // Nothing written, nothing added.
      await tester.tap(text('Schritt'));
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(field('new step'), findsNothing);
      expect(editor.source.cards, hasLength(count));
      await close(tester);
    });

    testWidgets('a step is not lost when the panel closes', (tester) async {
      await openPanel(tester);
      await tester.tap(text('Schritt'));
      await tester.pumpAndSettle();
      await typist.type('Noch schnell');
      await close(tester);
      expect(editor.story.beatsIn('s3').last.title, 'Noch schnell');
    });
  });

  group('told', () {
    testWidgets('where every strand comes from and goes to', (tester) async {
      final (reading, _) = await openPanel(tester);
      expect(
        text(
          'Zuletzt „Der Aushang“ in Szene 1, als Nächstes „Der Bus fährt '
          'ohne sie“, noch ohne Szene.',
        ),
        findsOneWidget,
      );
      expect(
        text(
          'Zuletzt „Er hält ihr den Stuhl“ in Szene 1, danach ist noch '
          'nichts geplant.',
        ),
        findsOneWidget,
      );
      // Those with nothing to tell here wait behind one row.
      reading.value = 's2';
      await tester.pumpAndSettle();
      expect(text('Marta und Paul'), findsNothing);
      await tester.tap(text('2 Stränge ruhen hier'));
      await tester.pumpAndSettle();
      expect(text('Marta und Paul'), findsOneWidget);
      expect(
        text(
          'Zuletzt „Er hält ihr den Stuhl“ in Szene 1, als Nächstes „Nur '
          'eine Bank für drei“ in Szene 3.',
        ),
        findsOneWidget,
      );
      await close(tester);
    });

    testWidgets('pages about the scene and those in it', (tester) async {
      final (_, opened) = await openPanel(
        tester,
        sheet: true,
        of: storyEditor()
          ..addPage(title: 'Martas Brille', links: ['role:MARTA'])
          ..addPage(title: 'Der Wirt', links: ['role:WIRT']),
      );
      expect(text('Warum merkt niemand den Fahrgast?'), findsOneWidget);
      expect(text('Zu MARTA'), findsOneWidget);
      expect(text('Der Wirt'), findsNothing);
      expect(text('Titel?'), findsNothing);
      await tester.tap(text('Martas Brille'));
      await tester.pumpAndSettle();
      expect(opened, ['closed', 'notebook']);
      await close(tester);
    });

    testWidgets('in a sheet the message is seen above it', (tester) async {
      await openEditor(tester, size: const Size(390, 844));
      final more = find.byTooltip('Mehr zu „Der Schlüssel ist weg“');
      await tester.ensureVisible(more);
      await tester.pumpAndSettle();
      await tester.tap(more);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Löschen'));
      await tester.pumpAndSettle();
      expect(editor.card('panne'), isNull);
      await tester.tap(find.text('Rückgängig').hitTestable());
      await tester.pumpAndSettle();
      expect(editor.card('panne'), isNotNull);
      expect(panel, findsOneWidget);
      await close(tester);
    }, variant: desktop);
  });

  group('at rest', () {
    /// What is built in the panel while [act] runs.
    Future<List<String>> built(
      WidgetTester tester,
      Future<void> Function() act,
    ) async {
      final built = <String>[], root = tester.element(panel);
      debugOnRebuildDirtyWidget = (element, _) {
        var inside = element == root;
        element.visitAncestorElements((above) {
          inside |= above == root;
          return !inside;
        });
        if (inside) built.add('${element.widget.runtimeType}');
      };
      await act();
      debugOnRebuildDirtyWidget = null;
      return built;
    }

    testWidgets('writing in the manuscript builds nothing here', (
      tester,
    ) async {
      await openEditor(tester);
      desk(tester).write(const WritingPlace('b21'));
      await tester.pumpAndSettle(const Duration(seconds: 2));
      final before = editor.block('b21').value!.text;
      final here = await built(tester, () async {
        for (final word in ['Und ', 'dann ', 'war es still.']) {
          await typist.type(word);
          await tester.pump(const Duration(milliseconds: 1100));
        }
      });
      expect(editor.block('b21').value!.text, isNot(before));
      expect(here, isEmpty);
      // Somebody new speaks: that is shown.
      editor.updateBlock('b21', roles: ['WIRT']);
      await tester.pumpAndSettle(const Duration(seconds: 2));
      expect(text('WIRT'), findsOneWidget);
      await close(tester);
    }, variant: desktop);

    testWidgets('a large play, and one letter in a step', (tester) async {
      final watch = Stopwatch()..start();
      await openPanel(tester, of: _large(), scene: 's7', height: 900);
      // Far from what it takes, but a busy machine is slow.
      expect(watch.elapsed, lessThan(const Duration(seconds: 30)));
      expect(text('Schritt 7'), findsOneWidget);
      final step = find.widgetWithText(TextField, 'Schritt 7');
      await tester.tap(step);
      await tester.pump();
      final here = await built(tester, () => typist.type('n'));
      expect(editor.card('schritt7')!.title, contains('n'));
      expect(here.where((name) => name == '_StepRow').length, lessThan(2));
      expect(here, isNot(contains('PersonRow')));
      expect(here, isNot(contains('PagesHere')));
      await close(tester);
    });
  });
}

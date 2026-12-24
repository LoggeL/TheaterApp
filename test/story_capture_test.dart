import 'dart:io' show Platform;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/story/story_edits.dart';
import 'package:theater_app/features/script_editor/domain/story/story_words.dart';
import 'package:theater_app/features/script_editor/ui/desk/writing_desk.dart';
import 'package:theater_app/features/script_editor/ui/manuscript/manuscript_view.dart';
import 'package:theater_app/features/script_editor/ui/story/capture/capture_dialog.dart';
import 'package:theater_app/features/script_editor/ui/story/capture/strand_choice.dart';
import 'package:theater_app/features/script_editor/ui/story/capture/thought.dart';
import 'package:theater_app/features/script_editor/ui/workspace/editor_workspace.dart';

import 'page_quality.dart';
import 'probentag_fixture.dart' show brokenWords;
import 'script_editor_ui_keyboard.dart';
import 'story_fixture.dart';

final _shooting = Platform.environment.containsKey('STORY_SHOTS');

void main() {
  setUpAll(loadStoryFonts);
  tearDown(ThoughtDrafts.clear);

  final desktop = TargetPlatformVariant.only(TargetPlatform.linux);
  final phone = TargetPlatformVariant.only(TargetPlatform.android);
  late MemoryEditor editor;
  late Typist typist;

  /// The whole editor, with the caret in a line of scene 3.
  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1440, 900),
    double scale = 1,
    Brightness brightness = Brightness.light,
    String? blockId = 'b20',
  }) async {
    setDevice(tester, size, textScale: scale);
    editor = storyEditor();
    typist = Typist(tester);
    await tester.pumpWidget(
      stageApp(
        EditorWorkspace(
          key: UniqueKey(),
          editor: editor,
          title: 'Der letzte Bus',
          blockId: blockId,
        ),
        brightness: brightness,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  WritingDesk desk(WidgetTester tester) =>
      tester.widget<ManuscriptView>(find.byType(ManuscriptView)).desk;

  Future<void> begin(WidgetTester tester) async {
    await typist.press(LogicalKeyboardKey.keyJ, control: true);
    await tester.pumpAndSettle();
  }

  Future<void> keep(WidgetTester tester) async {
    await typist.press(LogicalKeyboardKey.enter, control: true);
    await tester.pumpAndSettle();
  }

  Finder field() => find.byWidgetPredicate(
    (w) => w is TextField && w.focusNode?.debugLabel == 'thought',
  );
  String written(WidgetTester tester) =>
      tester.widget<TextField>(field()).controller!.text;

  group('looks', () {
    for (final (name, size, scale, brightness, keyboard) in [
      if (_shooting)
        ('wide-light', const Size(1440, 900), 1.0, Brightness.light, 0.0),
      if (_shooting)
        ('wide-dark', const Size(1440, 900), 1.0, Brightness.dark, 0.0),
      if (_shooting)
        ('phone', const Size(390, 844), 1.0, Brightness.light, 320.0),
      if (_shooting)
        ('phone-dark', const Size(390, 844), 1.0, Brightness.dark, 0.0),
      ('small-large', const Size(320, 640), 2.0, Brightness.light, 250.0),
      ('low-large', const Size(844, 390), 1.6, Brightness.light, 0.0),
    ]) {
      testWidgets(name, (tester) async {
        await open(tester, size: size, scale: scale, brightness: brightness);
        tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
        await tester.pumpAndSettle();
        final context = tester.element(find.byType(ManuscriptView));
        captureThought(context, storyDesk(editor), sceneId: 's3');
        await tester.pumpAndSettle();
        await shoot(tester, 'capture-$name-0');
        await typist.type(
          'Der Fahrgast: sitzt hinten und wird von niemandem bemerkt.\n'
          'Vielleicht ist er schon einmal hier gewesen.',
          frames: false,
        );
        await tester.pumpAndSettle();
        for (final kind in ThoughtKind.values) {
          await tester.ensureVisible(find.text(kind.label).last);
          await tester.pumpAndSettle();
          await tester.tap(find.text(kind.label).last);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: kind.label);
          expect(brokenWords(tester), isEmpty, reason: kind.label);
          await shoot(tester, 'capture-$name-${kind.name}');
        }
        await tester.tap(find.text('Festhalten'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await shoot(tester, 'capture-$name-kept');
        await close(tester);
      }, variant: desktop);
    }
  });

  group('every part', () {
    for (final kind in [ThoughtKind.note, ThoughtKind.step]) {
      testPage('Capturing a ${kind.name}', (tester, brightness) async {
        final desk = storyDesk(storyEditor());
        await tester.pumpWidget(
          stageApp(const Scaffold(body: SizedBox()), brightness: brightness),
        );
        captureThought(
          tester.element(find.byType(SizedBox).first),
          desk,
          text: 'Paula, Schaffnerin',
          sceneId: 's3',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(kind.label));
        return () {};
      });
    }
  });

  group('kept', () {
    testWidgets('a note, linked with the scene, and one writes on', (
      tester,
    ) async {
      await open(tester);
      desk(tester).write(const WritingPlace('b21'), offset: 4);
      await tester.pumpAndSettle();
      final before = editor.source;
      await begin(tester);
      expect(tester.widget<TextField>(field()).focusNode!.hasFocus, isTrue);
      await typist.type('Ein Hund');
      // Enter is a new line, nothing more.
      await typist.press(LogicalKeyboardKey.enter);
      await typist.type('\nEr bellt nie.');
      expect(field(), findsOneWidget);
      await keep(tester);

      expect(field(), findsNothing);
      final page = editor.story.pages.first;
      expect(page.title, 'Ein Hund');
      expect(page.text, 'Er bellt nie.');
      expect(page.links, ['scene:s3']);
      expect(page.state, isEmpty);
      // Back in the same line, at the same letter.
      expect(desk(tester).place, const WritingPlace('b21'));
      expect(desk(tester).text.extent, 4);
      expect(desk(tester).field.hasFocus, isTrue);

      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(editor.source.cards, before.cards);
      expect(find.text('Rückgängig'), findsNothing);
      await typist.type('X');
      expect(editor.block('b21').value!.text.indexOf('X'), 4);
      await close(tester);
    }, variant: desktop);

    testWidgets('a question and a task', (tester) async {
      await open(tester);
      for (final (kind, state) in [
        (ThoughtKind.question, 'question'),
        (ThoughtKind.task, 'task'),
      ]) {
        await begin(tester);
        await typist.type('Warum hier?');
        await tester.tap(find.text(kind.label));
        await tester.pump();
        // The caret stays in the text.
        await typist.type(' Ja.');
        await tester.tap(find.text('Festhalten'));
        await tester.pumpAndSettle();
        final page = editor.story.pages.first;
        expect(page.state, state);
        expect(page.title, 'Warum hier? Ja.');
      }
      await close(tester);
    }, variant: desktop);

    testWidgets('the scene can be left out', (tester) async {
      await open(tester);
      await begin(tester);
      await typist.type('Ohne Ort');
      await tester.tap(
        find.bySemanticsLabel(RegExp('^Verknüpfung mit Szene 3')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Gehört zu'), findsNothing);
      await keep(tester);
      expect(editor.story.pages.first.links, isEmpty);
      await close(tester);
    }, variant: desktop);

    testWidgets('a character, a step and a scene', (tester) async {
      await open(tester);
      final writing = desk(tester)..write(const WritingPlace('b21'));
      await begin(tester);
      await typist.type('Paula, Schaffnerin auf der letzten Linie');
      await tester.tap(find.text('Figur'));
      await tester.pumpAndSettle();
      expect(find.text('Name: Paula'), findsOneWidget);
      await keep(tester);
      final paula = editor.story.figures.last;
      expect(paula.name, 'Paula');
      expect(paula.text, 'Schaffnerin auf der letzten Linie');
      expect(paula.inPlay, isFalse);
      expect(paula.card!.links, ['scene:s3']);
      expect(find.text('Figur „Paula“ angelegt'), findsOneWidget);

      await begin(tester);
      await typist.type('Er hebt den Schlüssel auf');
      await tester.tap(find.text('Schritt').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Marta und Paul').last);
      await tester.pumpAndSettle();
      await keep(tester);
      final step = editor.story.beatsIn('s3').last;
      expect(step.title, 'Er hebt den Schlüssel auf');
      expect(step.strand, 'paar');

      // A new strand comes with the step and goes with it.
      final strands = editor.story.strands.length;
      await begin(tester);
      await typist.type('Es regnet');
      await tester.tap(find.text('Schritt').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Neuer Strang').last);
      await tester.pumpAndSettle();
      await typist.type('Das Wetter');
      expect(editor.story.strands, hasLength(strands));
      await keep(tester);
      expect(editor.story.strands.last.title, 'Das Wetter');
      expect(
        editor.story.beatsOf(editor.story.strands.last.id).single.title,
        'Es regnet',
      );
      editor.undo();
      expect(editor.story.strands, hasLength(strands));
      await tester.pumpAndSettle();

      await begin(tester);
      await typist.type('Der Morgen danach');
      await tester.tap(find.text('Szene').last);
      await tester.pumpAndSettle();
      expect(find.text('Kommt hinter'), findsOneWidget);
      await keep(tester);
      final scenes = editor.source.scenes;
      expect(scenes[3].title, 'Der Morgen danach');
      expect(writing.place, const WritingPlace('b21'));
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(editor.source.scenes[3].id, 's4');
      await close(tester);
    }, variant: desktop);

    testWidgets('the message leads to it, and goes with the next change', (
      tester,
    ) async {
      await open(tester);
      await begin(tester);
      await typist.type('Ein Hund');
      await keep(tester);
      expect(find.text('Im Notizbuch festgehalten'), findsOneWidget);
      editor.updateBlock('b21', text: 'Neu.');
      await tester.pumpAndSettle();
      expect(find.text('Im Notizbuch festgehalten'), findsNothing);

      await tester.pumpWidget(stageApp(const Scaffold(body: Placeholder())));
      final opened = <String>[];
      captureThought(
        tester.element(find.byType(Placeholder)),
        storyDesk(editor, opened: opened),
        onOpened: () => opened.add('closed'),
      );
      await tester.pumpAndSettle();
      await typist.type('Zwei Hunde');
      await keep(tester);
      await tester.tap(find.text('Ansehen'));
      await tester.pumpAndSettle();
      expect(opened, ['closed', 'notebook']);
      expect(find.text('Ansehen'), findsNothing);
      await close(tester);
    }, variant: desktop);
  });

  group('left', () {
    testWidgets('nothing written goes at once, the rest waits', (tester) async {
      await open(tester);
      await begin(tester);
      await typist.press(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(field(), findsNothing);
      expect(find.byType(SnackBar), findsNothing);

      await begin(tester);
      await typist.type('Halb gedacht');
      await tester.tap(find.text('Aufgabe'));
      await tester.pump();
      await typist.press(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(field(), findsNothing);
      expect(editor.story.pages, hasLength(3));
      expect(desk(tester).field.hasFocus, isTrue);

      await begin(tester);
      expect(written(tester), 'Halb gedacht');
      await typist.type(', nun ganz');
      await keep(tester);
      expect(editor.story.pages.first.title, 'Halb gedacht, nun ganz');
      expect(editor.story.pages.first.state, 'task');
      await begin(tester);
      expect(written(tester), isEmpty);
      await close(tester);
    }, variant: desktop);

    testWidgets('a click beside it and the way back of a phone, too', (
      tester,
    ) async {
      await open(tester, size: const Size(390, 844));
      captureThought(
        tester.element(find.byType(ManuscriptView)),
        storyDesk(editor),
      );
      await tester.pumpAndSettle();
      await typist.type('Eins');
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(field(), findsNothing);
      captureThought(
        tester.element(find.byType(ManuscriptView)),
        storyDesk(editor),
      );
      await tester.pumpAndSettle();
      expect(written(tester), 'Eins');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(field(), findsNothing);
      expect(ThoughtDrafts.take(editor)!.text, 'Eins');
      await close(tester);
    }, variant: phone);

    test('a draft is only for the one who wrote it', () {
      final editor = storyEditor();
      ThoughtDrafts.leave(editor, Thought(text: 'Eins'), of: 'mia');
      expect(ThoughtDrafts.take(editor, of: 'leo'), isNull);
      expect(ThoughtDrafts.take(editor, of: 'mia')!.text, 'Eins');
      expect(ThoughtDrafts.take(editor, of: 'mia'), isNull);
    });

    testWidgets('a draft can be given up and brought back', (tester) async {
      await open(tester);
      await begin(tester);
      await typist.type('Alt');
      await typist.press(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await begin(tester);
      expect(find.text('Dein Entwurf von vorhin'), findsOneWidget);
      await shoot(tester, 'draft');
      await tester.tap(find.text('Verwerfen'));
      await tester.pumpAndSettle();
      expect(written(tester), isEmpty);
      await typist.type('Neu');
      await tester.tap(find.text('Zurückholen'));
      await tester.pumpAndSettle();
      expect(written(tester), 'Alt\n\nNeu');
      await tester.tap(find.text('Verwerfen'));
      await tester.pumpAndSettle();
      await typist.press(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await begin(tester);
      expect(written(tester), isEmpty);
      await close(tester);
    }, variant: desktop);
  });

  group('lines', () {
    Future<void> menu(WidgetTester tester, String row, String item) async {
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(
        tester.getCenter(
          find.byKey(ValueKey(PageRow(RowKind.line, row))).first,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.drag_indicator_rounded));
      await tester.pumpAndSettle();
      await shoot(tester, 'menu-$row');
      await tester.tap(find.text(item));
      await tester.pumpAndSettle();
      await mouse.removePointer();
    }

    testWidgets('a line goes into the notebook and stays', (tester) async {
      await open(tester);
      final lines = editor.source.blocks.length;
      await menu(tester, 'b21', 'Ins Notizbuch …');
      final line = 'MARTA: ${editor.block('b21').value!.text}';
      expect(written(tester), line);
      // Nothing was written yet, so nothing waits.
      await typist.press(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(ThoughtDrafts.take(editor), isNull);
      await menu(tester, 'b21', 'Ins Notizbuch …');
      await keep(tester);
      final page = editor.story.pages.first;
      expect(page.title, isEmpty);
      expect(page.text, line);
      expect(page.links, ['scene:s3']);
      expect(editor.source.blocks, hasLength(lines));
      await close(tester);
    }, variant: desktop);

    testWidgets('lines move there and come back in one step', (tester) async {
      await open(tester);
      final before = editor.source;
      desk(tester)
        ..chooseOnly('b21')
        ..chooseTo('b23');
      await tester.pumpAndSettle();
      final text = desk(tester).asText(['b21', 'b22', 'b23']);
      await menu(tester, 'b22', 'Ins Notizbuch verschieben');
      final page = editor.story.pages.first;
      expect(page.text, text);
      expect(page.text, contains('FRAU KRÖGER: Doch.'));
      expect(page.title, startsWith('Gestrichen aus Szene 3'));
      expect(page.folder, pageFolders.last);
      expect(page.links, ['scene:s3']);
      expect(desk(tester).linesOf('s3'), isNot(contains('b22')));
      expect(find.text('3 Zeilen ins Notizbuch verschoben'), findsOneWidget);
      // One goes on right behind it.
      expect(desk(tester).chosen, {'b24'});
      await shoot(tester, 'moved');
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(
        [for (final b in editor.source.blocks) b.text],
        [for (final b in before.blocks) b.text],
      );
      expect(editor.source.cards, hasLength(before.cards.length));
      await close(tester);
    }, variant: desktop);

    testWidgets('the line one is writing in moves as well', (tester) async {
      await open(tester, blockId: 'b21');
      desk(tester).write(const WritingPlace('b21'));
      await tester.pump();
      await typist.type(' Bald.');
      await menu(tester, 'b21', 'Ins Notizbuch verschieben');
      expect(editor.story.pages.first.text, endsWith(' Bald.'));
      expect(desk(tester).place, isNull);
      expect(desk(tester).page.hasFocus, isTrue);
      // The keys go on working.
      await typist.press(LogicalKeyboardKey.keyZ, control: true);
      await tester.pumpAndSettle();
      expect(editor.block('b21').value, isNotNull);
      await close(tester);
    }, variant: desktop);
  });

  group('text', () {
    test('a name ends at the comma, colon, dash or bracket', () {
      expect(figureIn('Paula'), ('Paula', ''));
      expect(figureIn('Paula, müde'), ('Paula', 'müde'));
      expect(figureIn('Dr. Weiß: Arzt\nund Vater'), (
        'Dr. Weiß',
        'Arzt\nund Vater',
      ));
      expect(figureIn('Hans-Peter – fährt'), ('Hans-Peter', 'fährt'));
      expect(figureIn('Ida (die Tante)'), ('Ida', '(die Tante)'));
      expect(figureIn('Ida\nTante'), ('Ida', 'Tante'));
      final sentence = 'Jemand der ${'immer ' * 12}müde ist';
      final (name, text) = figureIn(sentence);
      expect(name.length, lessThan(60));
      expect(text, sentence);
    });

    test('nothing gets lost that is too long for its field', () {
      final editor = storyEditor();
      final long = [for (var i = 0; i < 9000; i++) 'Wort$i'].join(' ');
      for (final kind in ThoughtKind.values) {
        final before = editor.source;
        keepThought(
          editor,
          Thought(text: 'Kopf\n$long', sceneId: 's3')..kind = kind,
        );
        final old = {for (final c in before.cards) c.id};
        final found = [
          for (final card in editor.source.cards)
            if (!old.contains(card.id)) card.text,
          for (final scene in editor.source.scenes)
            if (!before.scenes.contains(scene)) scene.summary,
        ];
        expect(found.every((t) => t.length <= 20000), isTrue, reason: '$kind');
        final words = {for (final t in found) ...t.split(RegExp(r'\s+'))};
        expect(words.containsAll(long.split(' ')), isTrue, reason: '$kind');
        editor.undo();
        expect(editor.source.cards.length, before.cards.length);
        expect(editor.source.scenes.length, before.scenes.length);
      }
    });

    test('what the thought was about may be gone meanwhile', () {
      final editor = storyEditor();
      final thought = Thought(text: 'Noch da', sceneId: 's3')
        ..kind = ThoughtKind.step
        ..strand = const StrandPick('paar');
      editor
        ..deleteScene('s3')
        ..deleteStrand('paar');
      final (:ref, message: _) = keepThought(editor, thought);
      final step = editor.story.place(ref)!.card!;
      expect((step.title, step.scene, step.strand), ('Noch da', '', ''));
    });
  });
}

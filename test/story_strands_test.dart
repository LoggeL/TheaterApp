import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/story/story_card.dart';
import 'package:theater_app/features/script_editor/domain/story/story_edits.dart';
import 'package:theater_app/features/script_editor/ui/planning/planning_parts.dart'
    show InlineField;
import 'package:theater_app/features/script_editor/ui/story/story_desk.dart';
import 'package:theater_app/features/script_editor/ui/story/strands/step_sheet.dart';
import 'package:theater_app/features/script_editor/ui/story/strands/strand_sheet.dart';

import 'script_editor_ui_memory.dart' show emptySource;
import 'story_fixture.dart';
import 'story_strands_fixture.dart';

const _wide = Size(1440, 900);

Future<StoryDesk> openGrid(
  WidgetTester tester,
  MemoryEditor editor, {
  List<String>? opened,
  Size size = _wide,
}) async {
  setDevice(tester, size);
  final desk = storyDesk(editor, opened: opened);
  await tester.pumpWidget(strandsPage(desk));
  await tester.pumpAndSettle();
  addTearDown(() => leavePage(tester));
  return desk;
}

/// Drags with the mouse in small steps, as a hand does.
Future<void> dragTo(WidgetTester tester, Finder from, Offset to) async {
  final start = tester.getCenter(from);
  final hand = await tester.startGesture(start, kind: PointerDeviceKind.mouse);
  await tester.pump(const Duration(milliseconds: 20));
  for (var i = 1; i <= 10; i++) {
    await hand.moveTo(Offset.lerp(start, to, i / 10)!);
    await tester.pump(const Duration(milliseconds: 16));
  }
  await hand.up();
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadStoryFonts);

  group('writing', () {
    testWidgets('ten steps in a row without the mouse', (tester) async {
      final editor = MemoryEditor(emptySource());
      await openGrid(tester, editor);
      await tester.tap(find.text('Ersten Strang anlegen'));
      await tester.pumpAndSettle();
      await typeText(tester, 'Der verlorene Hut');
      await press(tester, LogicalKeyboardKey.enter);
      for (var i = 1; i <= 10; i++) {
        expect(textBeingWritten(tester), '', reason: 'step $i');
        await typeText(tester, 'Schritt Nummer $i');
        await press(tester, LogicalKeyboardKey.enter);
      }
      // On the empty one Enter is done with it.
      await press(tester, LogicalKeyboardKey.enter);
      expect(textBeingWritten(tester), isNull);
      final strand = editor.story.strands.single;
      expect(strand.title, 'Der verlorene Hut');
      expect(strand.color, isNotEmpty);
      expect(cellOf(editor, strand.id, ''), [
        for (var i = 1; i <= 10; i++) 'Schritt Nummer $i',
      ]);
    });

    testWidgets('a letter begins a step right below the chosen one', (
      tester,
    ) async {
      final editor = storyEditor();
      await openGrid(tester, editor);
      await tester.tap(said('Der Aushang'));
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.keyN, character: 'N');
      expect(textBeingWritten(tester), 'N');
      await typeText(tester, 'Niemand liest ihn');
      await press(tester, LogicalKeyboardKey.enter);
      await typeText(tester, 'Doch, einer');
      await press(tester, LogicalKeyboardKey.escape);
      expect(cellOf(editor, 'bus', 's1'), [
        'Der Aushang',
        'Niemand liest ihn',
        'Doch, einer',
      ]);
      // And between two of them.
      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.keyE, character: 'E');
      await typeText(tester, 'Es regnet');
      await press(tester, LogicalKeyboardKey.escape);
      expect(cellOf(editor, 'bus', 's1'), [
        'Der Aushang',
        'Niemand liest ihn',
        'Es regnet',
        'Doch, einer',
      ]);
    });

    testWidgets('who types faster than the page is drawn loses no letter', (
      tester,
    ) async {
      final editor = storyEditor();
      await openGrid(tester, editor);
      await tester.tap(said('Der Aushang'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN, character: 'N');
      await tester.sendKeyEvent(LogicalKeyboardKey.keyI, character: 'i');
      await tester.pumpAndSettle();
      expect(textBeingWritten(tester), 'Ni');
      await typeText(tester, 'Niemand liest ihn');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      // Still heard by the field that is on its way out.
      tester.testTextInput.enterText('Niemand liest ihnD');
      tester.testTextInput.enterText('Niemand liest ihnDo');
      await tester.pumpAndSettle();
      expect(textBeingWritten(tester), 'Do');
      await typeText(tester, 'Doch, einer');
      await press(tester, LogicalKeyboardKey.escape);
      expect(cellOf(editor, 'bus', 's1'), [
        'Der Aushang',
        'Niemand liest ihn',
        'Doch, einer',
      ]);
    });

    testWidgets('nor an Enter, however long the page takes', (tester) async {
      final editor = storyEditor();
      await openGrid(tester, editor);
      await tester.tap(said('Neuer Schritt: Strang Marta und Paul, Szene 2'));
      await tester.pumpAndSettle();
      // All of it is heard by the first field, no frame in between. Every
      // Enter comes twice, as with some keyboards.
      final field = tester.widget<InlineField>(
        find.ancestor(of: writingField, matching: find.byType(InlineField)),
      );
      var text = '';
      for (final word in ['eins', 'zwei', 'drei']) {
        for (final letter in word.split('')) {
          field.onChanged(text += letter);
        }
        field.onEnter!();
        field.onEnter!();
      }
      await tester.pumpAndSettle();
      expect(textBeingWritten(tester), '');
      await typeText(tester, 'vier');
      await press(tester, LogicalKeyboardKey.enter);
      await press(tester, LogicalKeyboardKey.enter);
      expect(cellOf(editor, 'paar', 's2'), ['eins', 'zwei', 'drei', 'vier']);
    });

    testWidgets('an empty cell is written in with a tap', (tester) async {
      final editor = storyEditor();
      await openGrid(tester, editor);
      await tester.tap(said('Neuer Schritt: Strang Marta und Paul, Szene 2'));
      await tester.pumpAndSettle();
      await typeText(tester, 'Sie schweigen');
      await press(tester, LogicalKeyboardKey.enter);
      await press(tester, LogicalKeyboardKey.enter);
      expect(cellOf(editor, 'paar', 's2'), ['Sie schweigen']);
    });

    testWidgets('without a word nothing is left behind', (tester) async {
      final editor = storyEditor(), before = cardsOf(editor);
      await openGrid(tester, editor);
      await tester.tap(said('Neuer Schritt: Strang Marta und Paul, Szene 2'));
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.escape);
      await tester.tap(find.text('Neuer Strang'));
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.enter);
      expect(cardsOf(editor), before);
    });

    testWidgets('a new step is taken back as a whole', (tester) async {
      final editor = storyEditor();
      await openGrid(tester, editor);
      await tester.tap(said('Neuer Schritt: Strang Marta und Paul, Szene 2'));
      await tester.pumpAndSettle();
      final steps = await stepsOfUndo(editor, () async {
        for (final text in ['S', 'Si', 'Sie', 'Sie schweigen']) {
          await typeText(tester, text);
        }
        await press(tester, LogicalKeyboardKey.escape);
      });
      expect(steps, 1);
    });

    testWidgets('undo while writing takes back the step, not one before', (
      tester,
    ) async {
      final editor = storyEditor();
      await openGrid(tester, editor);
      await tester.tap(said('Neuer Schritt: Strang Marta und Paul, Szene 2'));
      await tester.pumpAndSettle();
      await typeText(tester, 'Sie schweigen');
      await press(tester, LogicalKeyboardKey.enter);
      await typeText(tester, 'Dann lachen beide');
      Actions.invoke(
        tester.element(writingField),
        const UndoTextIntent(SelectionChangedCause.keyboard),
      );
      await tester.pumpAndSettle();
      expect(cellOf(editor, 'paar', 's2'), ['Sie schweigen']);
      expect(writingField, findsNothing);
      // The keys go on where they were.
      await press(tester, LogicalKeyboardKey.keyD, character: 'D');
      await typeText(tester, 'Dann weint sie');
      await press(tester, LogicalKeyboardKey.escape);
      expect(cellOf(editor, 'paar', 's2'), ['Sie schweigen', 'Dann weint sie']);
    });

    testWidgets('what is typed is saved after a pause and when one leaves', (
      tester,
    ) async {
      final editor = storyEditor();
      await openGrid(tester, editor);
      await tester.tap(said('Neuer Schritt: Strang Marta und Paul, Szene 2'));
      await tester.pumpAndSettle();
      await typeText(tester, 'Sie schw');
      await tester.pump(const Duration(seconds: 2));
      expect(cellOf(editor, 'paar', 's2'), ['Sie schw']);
      await typeText(tester, 'Sie schweigen');
      expect(cellOf(editor, 'paar', 's2'), ['Sie schweigen']);
      await press(tester, LogicalKeyboardKey.enter);
      await typeText(tester, 'Dann lachen beide');
      await leavePage(tester);
      expect(cellOf(editor, 'paar', 's2'), [
        'Sie schweigen',
        'Dann lachen beide',
      ]);
    });

    testWidgets('a second tap writes on the card, and so does Enter', (
      tester,
    ) async {
      final editor = storyEditor();
      await openGrid(tester, editor);
      await tester.tap(said('Der Schlüssel ist weg'));
      await tester.pumpAndSettle();
      expect(textBeingWritten(tester), isNull);
      await tester.tap(said('Der Schlüssel ist weg').first);
      await tester.pumpAndSettle();
      expect(textBeingWritten(tester), 'Der Schlüssel ist weg');
      await press(tester, LogicalKeyboardKey.escape);
      await press(tester, LogicalKeyboardKey.enter);
      await typeText(tester, 'Der Schlüssel ist fort');
      await press(tester, LogicalKeyboardKey.escape);
      expect(editor.card('panne')!.title, 'Der Schlüssel ist fort');
    });

    testWidgets('the caret stays when others change and move the step', (
      tester,
    ) async {
      final editor = storyEditor();
      await openGrid(tester, editor);
      await tester.tap(said('Nur eine Bank für drei'));
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.enter);
      final field = tester.state<EditableTextState>(writingField);
      field.userUpdateTextEditingValue(
        field.textEditingValue.copyWith(
          selection: const TextSelection.collapsed(offset: 4),
        ),
        SelectionChangedCause.keyboard,
      );
      await tester.pump();
      editor.updateCard('panne', {'title': 'Der Schlüssel liegt im Gully'});
      await tester.pumpAndSettle();
      editor.updateCard('bank', {'scene': 's2'});
      await tester.pumpAndSettle();
      expect(textBeingWritten(tester), 'Nur eine Bank für drei');
      final after = tester.widget<EditableText>(writingField).controller;
      expect(after.selection.baseOffset, 4);
      expect(find.text('Der Schlüssel liegt im Gully'), findsOneWidget);
      // Deleted by somebody else, it goes quietly.
      editor.deleteCard('bank');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(writingField, findsNothing);
    });
  });

  group('keys', () {
    testWidgets('arrows go through steps, cells, names and strands', (
      tester,
    ) async {
      final editor = storyEditor();
      final desk = await openGrid(tester, editor);
      await tester.tap(said('Der Aushang'));
      await tester.pumpAndSettle();
      expect(desk.beat.value, 'aushang');
      // What is beside the grid goes along.
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(desk.beat.value, 'stuhl');
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(desk.beat.value, 'bank');
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(desk.beat.value, 'panne');
      await press(tester, LogicalKeyboardKey.home);
      expect(desk.strand.value, 'bus');
      expect(desk.beat.value, isNull);
      await press(tester, LogicalKeyboardKey.escape);
      expect(find.byType(StrandSheet), findsNothing);
      await press(tester, LogicalKeyboardKey.space);
      expect(find.byType(StrandSheet), findsOneWidget);
    });

    testWidgets('Alt and arrows carry the step, one undo each', (tester) async {
      final editor = storyEditor()
        ..addCard(
          CardKind.beat,
          id: 'zwei',
          fields: {
            'strand': 'bus',
            'scene': 's1',
            'title': 'Zwei sagen ab',
            'order': 'j',
          },
        );
      await openGrid(tester, editor);
      await tester.tap(said('Zwei sagen ab'));
      await tester.pumpAndSettle();
      Future<void> alt(LogicalKeyboardKey key) =>
          press(tester, key, holding: LogicalKeyboardKey.altLeft);
      expect(
        await stepsOfUndo(editor, () => alt(LogicalKeyboardKey.arrowUp)),
        1,
      );
      await tester.pumpAndSettle();
      await alt(LogicalKeyboardKey.arrowUp);
      expect(cellOf(editor, 'bus', 's1'), ['Zwei sagen ab', 'Der Aushang']);
      await alt(LogicalKeyboardKey.arrowDown);
      expect(cellOf(editor, 'bus', 's1'), ['Der Aushang', 'Zwei sagen ab']);
      // At the end of the cell on to the next strand.
      expect(
        await stepsOfUndo(editor, () => alt(LogicalKeyboardKey.arrowDown)),
        1,
      );
      await alt(LogicalKeyboardKey.arrowDown);
      expect(cellOf(editor, 'paar', 's1'), [
        'Zwei sagen ab',
        'Er hält ihr den Stuhl',
      ]);
      expect(
        await stepsOfUndo(editor, () => alt(LogicalKeyboardKey.arrowRight)),
        1,
      );
      await alt(LogicalKeyboardKey.arrowRight);
      expect(cellOf(editor, 'paar', 's2'), ['Zwei sagen ab']);
      await alt(LogicalKeyboardKey.arrowLeft);
      await alt(LogicalKeyboardKey.arrowLeft);
      expect(cellOf(editor, 'paar', ''), ['Zwei sagen ab']);
    });

    testWidgets('Delete takes a step away and undo brings it back', (
      tester,
    ) async {
      final editor = storyEditor();
      await openGrid(tester, editor);
      await tester.tap(said('Der Schlüssel ist weg'));
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.delete);
      expect(editor.card('panne'), isNull);
      expect(find.byType(StepSheet), findsNothing);
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(editor.card('panne')!.scene, 's3');
      expect(said('Der Schlüssel ist weg'), findsWidgets);
    });

    testWidgets('strands change places and are deleted with their steps', (
      tester,
    ) async {
      final editor = storyEditor();
      await openGrid(tester, editor);
      await tester.tap(said('Strang, Marta und Paul'));
      await tester.pumpAndSettle();
      final steps = await stepsOfUndo(
        editor,
        () => press(
          tester,
          LogicalKeyboardKey.arrowUp,
          holding: LogicalKeyboardKey.altLeft,
        ),
      );
      expect(steps, 1);
      await tester.pumpAndSettle();
      await press(
        tester,
        LogicalKeyboardKey.arrowUp,
        holding: LogicalKeyboardKey.altLeft,
      );
      expect([for (final s in editor.story.strands) s.id], ['paar', 'bus']);
      expect(
        await stepsOfUndo(
          editor,
          () => press(tester, LogicalKeyboardKey.delete),
        ),
        1,
      );
      await tester.pumpAndSettle();
      expect(editor.card('stuhl'), isNotNull);
      await tester.tap(said('Strang, Marta und Paul'));
      await tester.pumpAndSettle();
      await takeFromMenu(
        tester,
        'Marta und Paul',
        'Strang mit 2 Schritten löschen',
      );
      expect(editor.card('paar'), isNull);
      expect(editor.card('stuhl'), isNull);
      expect(find.text('Strang mit 2 Schritten gelöscht'), findsOneWidget);
    });

    testWidgets('Ctrl and Enter ticks the step off', (tester) async {
      final editor = storyEditor();
      await openGrid(tester, editor);
      await tester.tap(said('Der Schlüssel ist weg'));
      await tester.pumpAndSettle();
      await press(
        tester,
        LogicalKeyboardKey.enter,
        holding: LogicalKeyboardKey.controlLeft,
      );
      expect(editor.card('panne')!.done, isTrue);
      await tester.tap(said('Erzählt: Der Schlüssel ist weg').first);
      await tester.pumpAndSettle();
      expect(editor.card('panne')!.done, isFalse);
    });
  });

  group('dragging', () {
    testWidgets('from the column without a scene into one', (tester) async {
      final editor = storyEditor();
      await openGrid(tester, editor);
      final to = tester.getCenter(
        said('Neuer Schritt: Strang Kommt der Bus noch?, Szene 2'),
      );
      final steps = await stepsOfUndo(
        editor,
        () => dragTo(tester, find.text('Der Bus fährt ohne sie'), to),
      );
      expect(steps, 1);
      await tester.pumpAndSettle();
      await dragTo(tester, find.text('Der Bus fährt ohne sie'), to);
      expect(cellOf(editor, 'bus', 's2'), ['Der Bus fährt ohne sie']);
    });

    testWidgets('to another strand, above and below what is there', (
      tester,
    ) async {
      final editor = storyEditor();
      await openGrid(tester, editor);
      final chair = tester.getRect(said('Er hält ihr den Stuhl'));
      await dragTo(
        tester,
        find.text('Der Aushang').last,
        Offset(chair.center.dx, chair.top + 4),
      );
      expect(cellOf(editor, 'paar', 's1'), [
        'Der Aushang',
        'Er hält ihr den Stuhl',
      ]);
      final again = tester.getRect(said('Er hält ihr den Stuhl'));
      expect(
        await stepsOfUndo(
          editor,
          () => dragTo(
            tester,
            find.text('Der Aushang').last,
            Offset(again.center.dx, again.bottom - 4),
          ),
        ),
        1,
      );
    });

    testWidgets('onto the head of a scene and the name of a strand', (
      tester,
    ) async {
      final editor = storyEditor();
      await openGrid(tester, editor);
      await dragTo(
        tester,
        find.text('Er hält ihr den Stuhl'),
        tester.getCenter(find.text('Fahrt ins Blaue')),
      );
      expect(cellOf(editor, 'paar', 's2'), ['Er hält ihr den Stuhl']);
      await dragTo(
        tester,
        find.text('Er hält ihr den Stuhl'),
        tester.getCenter(find.text('Kommt der Bus noch?')),
      );
      expect(cellOf(editor, 'bus', 's2'), ['Er hält ihr den Stuhl']);
    });

    testWidgets('a strand among the others', (tester) async {
      final editor = storyEditor();
      await openGrid(tester, editor);
      await dragTo(
        tester,
        find.text('Marta und Paul'),
        tester.getCenter(find.text('Kommt der Bus noch?')) -
            const Offset(0, 14),
      );
      expect([for (final s in editor.story.strands) s.id], ['paar', 'bus']);
    });

    testWidgets('let go where it came from nothing changes', (tester) async {
      final editor = storyEditor(), before = cardsOf(editor);
      await openGrid(tester, editor);
      await dragTo(
        tester,
        find.text('Er hält ihr den Stuhl'),
        tester.getCenter(said('Er hält ihr den Stuhl')) + const Offset(30, 3),
      );
      expect(cardsOf(editor), before);
      expect(tester.takeException(), isNull);
    });

    testWidgets('at the edge the grid scrolls along', (tester) async {
      final editor = storyEditor();
      await openGrid(tester, editor, size: const Size(900, 700));
      final from = tester.getCenter(find.text('Der Bus fährt ohne sie'));
      final hand = await tester.startGesture(
        from,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 20));
      await hand.moveTo(Offset(600, from.dy));
      await tester.pump(const Duration(milliseconds: 16));
      await hand.moveTo(Offset(890, from.dy));
      for (var i = 0; i < 90; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await hand.up();
      await tester.pumpAndSettle();
      expect(editor.card('finale')!.scene, 's6');
    });

    testWidgets('with a finger after holding it', (tester) async {
      final editor = storyEditor();
      await openGrid(tester, editor);
      final to = tester.getCenter(
        said('Neuer Schritt: Strang Kommt der Bus noch?, Szene 2'),
      );
      final hand = await tester.startGesture(
        tester.getCenter(find.text('Der Bus fährt ohne sie')),
      );
      await tester.pump(const Duration(milliseconds: 700));
      await hand.moveTo(to - const Offset(20, 0));
      await tester.pump();
      await hand.moveTo(to);
      await tester.pump();
      await hand.up();
      await tester.pumpAndSettle();
      expect(editor.card('finale')!.scene, 's2');
    });
  });

  group('menus and sheets', () {
    testWidgets('In Szene and Zu Strang put it elsewhere, one undo each', (
      tester,
    ) async {
      final editor = storyEditor();
      await openGrid(tester, editor);
      await tester.tap(said('Der Bus fährt ohne sie'));
      await tester.pumpAndSettle();
      Future<void> choose(String entry, String what) async {
        await takeFromMenu(tester, 'Der Bus fährt ohne sie', entry);
        await tester.tap(find.textContaining(what).last);
        await tester.pumpAndSettle();
      }

      expect(
        await stepsOfUndo(editor, () => choose('In Szene …', 'Mitternacht')),
        1,
      );
      await tester.pumpAndSettle();
      await choose('In Szene …', 'Mitternacht');
      expect(editor.card('finale')!.scene, 's5');
      await choose('Zu Strang …', 'Marta und Paul');
      expect(cellOf(editor, 'paar', 's5'), ['Der Bus fährt ohne sie']);
    });

    testWidgets('makes a scene of a step, one undo', (tester) async {
      final editor = storyEditor();
      await openGrid(tester, editor);
      await tester.tap(said('Der Bus fährt ohne sie'));
      await tester.pumpAndSettle();
      final count = editor.source.scenes.length;
      Future<void> make() async {
        await tester.tap(find.text('Szene daraus machen'));
        await tester.pumpAndSettle();
      }

      expect(await stepsOfUndo(editor, make), 1);
      await tester.pumpAndSettle();
      await make();
      expect(editor.source.scenes.length, count + 1);
      final scene = editor.story.scene(editor.card('finale')!.scene)!;
      expect(scene.title, 'Der Bus fährt ohne sie');
      expect(cellOf(editor, 'bus', scene.id), ['Der Bus fährt ohne sie']);
    });

    testWidgets('is opened from outside, and closes when it is gone', (
      tester,
    ) async {
      final editor = storyEditor();
      final desk = await openGrid(tester, editor);
      desk.open('card:bank');
      await tester.pumpAndSettle();
      expect(find.byType(StepSheet), findsOneWidget);
      desk.open('card:paar');
      await tester.pumpAndSettle();
      expect(find.byType(StrandSheet), findsOneWidget);
      expect(find.byType(StepSheet), findsNothing);
      expect(desk.beat.value, isNull);
      editor.deleteCard('paar');
      await tester.pumpAndSettle();
      expect(find.byType(StrandSheet), findsNothing);
      expect(desk.strand.value, isNull);
      // Its steps are still there, without a strand.
      expect(find.text('Ohne Strang'), findsWidgets);
      expect(cellOf(editor, '', 's3'), ['Nur eine Bank für drei']);
    });

    testWidgets('one opened before the page is there is shown at once', (
      tester,
    ) async {
      setDevice(tester, _wide);
      final desk = storyDesk(storyEditor())..beat.value = 'bank';
      await tester.pumpWidget(strandsPage(desk));
      await tester.pumpAndSettle();
      expect(find.byType(StepSheet), findsOneWidget);
      await leavePage(tester);
      // On another page of the plot a strand was chosen.
      desk.strand.value = 'bus';
      await tester.pumpWidget(strandsPage(desk));
      await tester.pumpAndSettle();
      expect(find.byType(StrandSheet), findsOneWidget);
      await leavePage(tester);
    });

    testWidgets('the sheet of a strand writes its question and steps', (
      tester,
    ) async {
      final editor = storyEditor();
      final desk = await openGrid(tester, editor);
      desk.open('card:paar');
      await tester.pumpAndSettle();
      await tester.tap(fieldCalled('Dramatische Frage'));
      await tester.pumpAndSettle();
      await typeText(tester, 'Sagt er es ihr?');
      expect(editor.card('paar')!['question'], 'Sagt er es ihr?');
      // Seen in the grid right away.
      expect(find.text('Sagt er es ihr?'), findsWidgets);
      await tester.ensureVisible(find.text('Schritt').last);
      await tester.tap(find.text('Schritt').last);
      await tester.pumpAndSettle();
      await typeText(tester, 'Er übt vor dem Spiegel');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      await typeText(tester, 'Sie hört es');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(cellOf(editor, 'paar', ''), [
        'Er übt vor dem Spiegel',
        'Sie hört es',
      ]);
    });

    testWidgets('scenes, acts and patterns are one tap away', (tester) async {
      final opened = <String>[];
      final editor = storyEditor();
      await openGrid(tester, editor, opened: opened);
      await tester.tap(find.text('Fahrt ins Blaue'));
      await tester.pumpAndSettle();
      expect(opened, ['scene:s2']);
      await leavePage(tester);
      await openGrid(tester, MemoryEditor(emptySource()), opened: opened);
      await tester.tap(find.textContaining('Vorlage'));
      await tester.pumpAndSettle();
      expect(opened.last, StoryArea.structure.name);
    });
  });
}

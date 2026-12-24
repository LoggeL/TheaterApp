import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/story/story_card.dart';
import 'package:theater_app/features/script_editor/domain/story/story_edits.dart';
import 'package:theater_app/features/script_editor/ui/story/kit/kit.dart'
    show MoreMenu;
import 'package:theater_app/features/script_editor/ui/story/story_desk.dart';
import 'package:theater_app/features/script_editor/ui/story/strands/grid_marks.dart';
import 'package:theater_app/features/script_editor/ui/story/strands/step_sheet.dart';
import 'package:theater_app/features/script_editor/ui/story/strands/strand_map.dart';

import 'script_editor_ui_memory.dart' show emptySource;
import 'story_fixture.dart';
import 'story_strands_fixture.dart';

Future<StoryDesk> openList(
  WidgetTester tester,
  MemoryEditor editor, {
  List<String>? opened,
  Size size = const Size(390, 844),
  double textScale = 1,
}) async {
  setDevice(tester, size, textScale: textScale);
  final desk = storyDesk(editor, opened: opened);
  await tester.pumpWidget(strandsPage(desk));
  await tester.pumpAndSettle();
  addTearDown(() => leavePage(tester));
  return desk;
}

/// Enter as the keyboard of a phone sends it.
Future<void> next(WidgetTester tester) async {
  await tester.testTextInput.receiveAction(TextInputAction.next);
  await tester.pumpAndSettle();
}

Finder handleOf(String title) => find.byWidgetPredicate(
  (widget) =>
      widget is MoreMenu && widget.tooltip.startsWith('Mehr zu $title, zum'),
);

Future<void> carry(WidgetTester tester, String title, Offset to) async {
  final start = tester.getCenter(handleOf(title));
  final hand = await tester.startGesture(start);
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

  testWidgets('sketches a strand with the keyboard of the phone', (
    tester,
  ) async {
    final editor = MemoryEditor(emptySource());
    await openList(tester, editor);
    await tester.tap(find.text('Ersten Strang anlegen'));
    await tester.pumpAndSettle();
    await typeText(tester, 'Der verlorene Hut');
    await next(tester);
    for (var i = 1; i <= 10; i++) {
      expect(textBeingWritten(tester), '', reason: 'step $i');
      await typeText(tester, 'Schritt Nummer $i');
      await next(tester);
    }
    await next(tester);
    expect(textBeingWritten(tester), isNull);
    final strand = editor.story.strands.single;
    expect(cellOf(editor, strand.id, ''), [
      for (var i = 1; i <= 10; i++) 'Schritt Nummer $i',
    ]);
  });

  testWidgets('shows strands with scene marks, or scene by scene', (
    tester,
  ) async {
    final opened = <String>[], editor = storyEditor();
    await openList(tester, editor, opened: opened);
    double top(String text) => tester.getTopLeft(find.text(text).first).dy;
    expect(top('Kommt der Bus noch?'), lessThan(top('Der Aushang')));
    expect(
      tester.getTopLeft(said('Der Aushang')).dy,
      lessThan(tester.getTopLeft(said('Der Schlüssel ist weg')).dy),
    );
    expect(find.text('Noch ohne Szene'), findsOneWidget);
    await tester.tap(find.text('Nach Szenen'));
    await tester.pumpAndSettle();
    // What has no place yet comes first.
    expect(top('Noch ohne Szene'), lessThan(top('Der Bus fährt ohne sie')));
    expect(top('SZENE 1'), lessThan(top('Er hält ihr den Stuhl')));
    expect(top('Er hält ihr den Stuhl'), lessThan(top('SZENE 2')));
    await tester.tap(find.text('SZENE 1'));
    expect(opened, ['scene:s1']);
  });

  testWidgets('a step opens on its own page and is ticked off in the list', (
    tester,
  ) async {
    final editor = storyEditor();
    final desk = await openList(tester, editor);
    await tester.tap(said('Erzählt: Der Schlüssel ist weg'));
    await tester.pumpAndSettle();
    expect(editor.card('panne')!.done, isTrue);
    await tester.tap(said('Der Schlüssel ist weg'));
    await tester.pumpAndSettle();
    expect(find.byType(StepSheet), findsOneWidget);
    await tester.tap(find.byType(BackButtonIcon));
    await tester.pumpAndSettle();
    expect(find.byType(StepSheet), findsNothing);
    expect(desk.beat.value, isNull);
  });

  testWidgets('the handle carries a step to another scene and strand', (
    tester,
  ) async {
    final editor = storyEditor();
    await openList(tester, editor);
    final chair = tester.getRect(said('Er hält ihr den Stuhl'));
    final to = Offset(chair.center.dx, chair.top + 6);
    expect(
      await stepsOfUndo(
        editor,
        () => carry(tester, 'Der Schlüssel ist weg', to),
      ),
      1,
    );
    await tester.pumpAndSettle();
    await carry(tester, 'Der Schlüssel ist weg', to);
    expect(cellOf(editor, 'paar', 's1'), [
      'Der Schlüssel ist weg',
      'Er hält ihr den Stuhl',
    ]);
  });

  testWidgets('scene by scene the handle leaves the strand alone', (
    tester,
  ) async {
    final editor = storyEditor();
    await openList(tester, editor);
    await tester.tap(find.text('Nach Szenen'));
    await tester.pumpAndSettle();
    await carry(
      tester,
      'Der Bus fährt ohne sie',
      tester.getCenter(find.text('SZENE 2')),
    );
    expect(cellOf(editor, 'bus', 's2'), ['Der Bus fährt ohne sie']);
  });

  testWidgets('the menu moves it as well, one undo each', (tester) async {
    final editor = storyEditor();
    await openList(tester, editor);
    expect(
      await stepsOfUndo(
        editor,
        () => takeFromMenu(tester, 'Der Schlüssel ist weg', 'Nach oben'),
      ),
      1,
    );
    await tester.pumpAndSettle();
    await takeFromMenu(tester, 'Der Schlüssel ist weg', 'Nach oben');
    expect(cellOf(editor, 'bus', 's1'), [
      'Der Aushang',
      'Der Schlüssel ist weg',
    ]);
    await takeFromMenu(tester, 'Der Bus fährt ohne sie', 'In Szene …');
    await tester.tap(find.textContaining('Mitternacht').last);
    await tester.pumpAndSettle();
    expect(cellOf(editor, 'bus', 's5'), ['Der Bus fährt ohne sie']);
    await takeFromMenu(tester, 'Marta und Paul', 'Nach oben');
    expect([for (final s in editor.story.strands) s.id], ['paar', 'bus']);
  });

  testWidgets('in a scene a new step asks for its strand', (tester) async {
    final editor = storyEditor();
    await openList(tester, editor);
    await tester.tap(find.text('Nach Szenen'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Neuer Schritt in Szene 2'));
    await tester.tap(find.byTooltip('Neuer Schritt in Szene 2'));
    await tester.pumpAndSettle();
    expect(find.text('Zu welchem Strang?'), findsOneWidget);
    await tester.tap(find.text('Marta und Paul').last);
    await tester.pumpAndSettle();
    await typeText(tester, 'Sie schweigen');
    await next(tester);
    await next(tester);
    expect(cellOf(editor, 'paar', 's2'), ['Sie schweigen']);
  });

  testWidgets('a foreign change leaves the caret where it is', (tester) async {
    final editor = storyEditor();
    await openList(tester, editor);
    await takeFromMenu(tester, 'Kommt der Bus noch?', 'Umbenennen');
    expect(textBeingWritten(tester), 'Kommt der Bus noch?');
    editor.updateCard('panne', {'title': 'Der Schlüssel liegt im Gully'});
    await tester.pumpAndSettle();
    expect(textBeingWritten(tester), 'Kommt der Bus noch?');
    expect(find.text('Der Schlüssel liegt im Gully'), findsOneWidget);
    editor.deleteStrand('bus');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(writingField, findsNothing);
  });

  group('places', () {
    MemoryEditor sameRanks() {
      final editor = MemoryEditor(emptySource());
      for (final id in ['a', 'b', 'c']) {
        editor
          ..addCard(
            CardKind.strand,
            id: id,
            fields: {'title': id, 'order': 'i'},
          )
          ..addCard(
            CardKind.beat,
            id: 'in-$id',
            fields: {'strand': 'a', 'title': id, 'order': 'i'},
          );
      }
      return editor;
    }

    test('are found between cards of the same rank', () {
      final editor = sameRanks();
      expect(cellOf(editor, 'a', ''), ['a', 'b', 'c']);
      editor.placeStep('in-c', strand: 'a', scene: '', index: 1);
      expect(cellOf(editor, 'a', ''), ['a', 'c', 'b']);
      editor.undo();
      expect(cellOf(editor, 'a', ''), ['a', 'b', 'c']);
      editor.placeStrand('c', 1);
      expect([for (final s in editor.story.strands) s.id], ['a', 'c', 'b']);
      editor.undo();
      expect([for (final s in editor.story.strands) s.id], ['a', 'b', 'c']);
    });

    test('stay in order over many moves back and forth', () {
      final editor = storyEditor();
      final random = Random(7);
      final ids = [for (final beat in editor.story.beats) beat.id];
      for (var i = 0; i < 400; i++) {
        final id = ids[random.nextInt(ids.length)];
        final strand = ['bus', 'paar', ''][random.nextInt(3)];
        final scene = ['', 's1', 's2', 's5'][random.nextInt(4)];
        final index = random.nextInt(4);
        final others = [
          for (final beat in mapOf(editor).cell(strand, scene))
            if (beat.id != id) beat.id,
        ];
        editor.placeStep(id, strand: strand, scene: scene, index: index);
        expect([
          for (final beat in mapOf(editor).cell(strand, scene)) beat.id,
        ], [...others]..insert(min(index, others.length), id));
      }
    });

    test('steps in a parked scene or a lost strand are still shown', () {
      final editor = storyEditor()
        ..updateCard('bank', {'scene': 's7'})
        ..updateCard('stuhl', {'strand': 'gone'});
      expect(cellOf(editor, 'paar', ''), ['Nur eine Bank für drei']);
      expect(cellOf(editor, '', 's1'), ['Er hält ihr den Stuhl']);
    });
  });

  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('cards are as high as was reckoned at $scale', (tester) async {
      const texts = [
        'Kurz',
        'Der Busfahrer steigt aus, ohne sich noch einmal umzudrehen',
        'Mitternachtsspaziergangsgesellschaft wartet unverdrossen',
        'Einer sagt etwas, alle anderen sehen weg, und keiner von ihnen '
            'steht auf, obwohl längst jeder verstanden hat, worum es geht',
        'Ende',
      ];
      final editor = MemoryEditor(emptySource())
        ..addCard(CardKind.strand, id: 'a', fields: {'title': 'Einer'});
      for (final (i, text) in texts.indexed) {
        editor.addCard(
          CardKind.beat,
          id: 'n$i',
          fields: {
            'strand': 'a',
            'title': text,
            'order': 'i${i}a',
            if (i.isOdd) 'step': 'turn',
          },
        );
      }
      await openList(
        tester,
        editor,
        size: const Size(1800, 1600),
        textScale: scale,
      );
      Rect rect(String text) => tester.getRect(said(text));
      void look() {
        for (var i = 1; i < texts.length; i++) {
          expect(
            rect(texts[i]).top - rect(texts[i - 1]).bottom,
            closeTo(6, .6),
            reason: texts[i - 1],
          );
        }
      }

      look();
      // Writing on a card does not make it jump.
      final below = rect(texts[4]).top;
      await tester.tap(said(texts[3]));
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.enter);
      expect(textBeingWritten(tester), texts[3]);
      expect(rect(texts[4]).top, below);
      final field = tester.getRect(
        find.ancestor(of: writingField, matching: find.byType(Material)).first,
      );
      expect(below - field.bottom, closeTo(6, .6));
    });
  }

  group('a long play', () {
    /// How many widgets of each kind are built during [act].
    Future<Map<String, int>> builds(Future<void> Function() act) async {
      final counts = <String, int>{};
      debugOnRebuildDirtyWidget = (element, _) => counts.update(
        '${element.widget.runtimeType}',
        (count) => count + 1,
        ifAbsent: () => 1,
      );
      try {
        await act();
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
      return counts;
    }

    testWidgets('builds what is in sight, and one cell for a letter', (
      tester,
    ) async {
      final editor = longStory();
      final watch = Stopwatch()..start();
      await openList(tester, editor, size: const Size(1440, 900));
      debugPrint('grid of 300 steps: ${watch.elapsedMilliseconds} ms');
      expect(find.byType(ToldMark).evaluate().length, lessThan(60));
      await tester.tap(said('Schritt').first);
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.enter);
      watch.reset();
      final counts = await builds(() => typeText(tester, 'Schritt mit mehr'));
      debugPrint('one letter: ${watch.elapsedMilliseconds} ms, $counts');
      expect(counts['_Cell'] ?? 0, lessThanOrEqualTo(1));
      expect(counts['_StrandName'] ?? 0, lessThanOrEqualTo(1));
      expect(
        counts['_StepCard'] ?? 0,
        lessThanOrEqualTo(cellOf(editor, 'strand0', '').length + 1),
      );
    });

    testWidgets('and only a few rows on a phone', (tester) async {
      final editor = longStory();
      final watch = Stopwatch()..start();
      await openList(tester, editor);
      debugPrint('list of 300 steps: ${watch.elapsedMilliseconds} ms');
      expect(find.byType(ToldMark).evaluate().length, lessThan(30));
      await tester.fling(find.byType(ListView), const Offset(0, -3000), 5000);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}

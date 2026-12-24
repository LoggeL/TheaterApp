import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/story_edits.dart';
import 'package:theater_app/features/script_editor/domain/story/story_words.dart';
import 'package:theater_app/features/script_editor/ui/planning/planning_parts.dart'
    show InlineField;
import 'package:theater_app/features/script_editor/ui/story/kit/kit.dart'
    show MoreMenu;
import 'package:theater_app/features/script_editor/ui/story/story_desk.dart';
import 'package:theater_app/features/script_editor/ui/story/strands/strand_map.dart';
import 'package:theater_app/features/script_editor/ui/story/strands/strands_view.dart';

import 'story_fixture.dart';

/// The story of the bus with enough in it to look at: four strands, one of
/// them torn, one resting, and steps without a scene or a strand.
MemoryEditor busyStory() {
  final editor = storyEditor()
    ..updateCard('paar', {'question': 'Sagt er ihr endlich, was er weiß?'})
    ..updateCard('finale', {'text': 'Alle sehen ihm nach.'})
    ..updateScene('s6', title: 'Der Morgen danach');
  void strand(String id, String color, String title, [String question = '']) =>
      editor.addCard(
        CardKind.strand,
        id: id,
        fields: {
          'title': title,
          'color': color,
          'question': question,
          'order': 'k$id',
        },
      );
  strand('hut', 'amber', 'Frau Krögers Hut', 'Findet sie ihn wieder?');
  strand('wirt', 'violet', 'Der Wirt wartet');
  void beat(
    String id,
    String strand,
    String scene,
    String title, [
    Map<String, Object?> more = const {},
  ]) => editor.addCard(
    CardKind.beat,
    id: id,
    fields: {
      'strand': strand,
      'scene': scene,
      'title': title,
      'order': 'p$id',
      ...more,
    },
  );
  beat('h1', 'hut', 's2', 'Der Hut fliegt aus dem Fenster', {'step': 'setup'});
  beat('h2', 'hut', 's4', 'Das Kind trägt ihn', {'step': 'turn'});
  beat('h3', 'hut', 's6', 'Sie setzt ihn dem Kind wieder auf', {'step': 'end'});
  beat('b2', 'bus', 's2', 'Zweimal am selben Feld vorbei', {'done': true});
  beat('b3', 'bus', 's3', 'Niemand traut sich zu fragen');
  beat('w1', 'wirt', 's5', 'Er stellt die Stühle nicht hoch');
  beat('w2', 'wirt', '', 'Er ruft bei der alten Nummer an');
  beat('w3', 'wirt', '', 'Jemand hebt ab');
  beat('stray', '', '', 'Wer hat den Aushang abgerissen?');
  editor.hasUnpublished = false;
  return editor;
}

/// As long as a real play gets: 60 scenes, 12 strands, 300 steps.
MemoryEditor longStory() {
  final cards = <StoryCard>[
    for (var s = 0; s < 12; s++)
      StoryCard.of(
        CardKind.strand,
        id: 'strand$s',
        fields: {
          'title': 'Strang Nummer ${s + 1}',
          'question': 'Was wird aus der Sache mit der Nummer ${s + 1}?',
          'color': storyColors[s % storyColors.length],
          'order': 'k${String.fromCharCode(97 + s)}',
        },
      ),
    for (var b = 0; b < 300; b++)
      StoryCard.of(
        CardKind.beat,
        id: 'beat$b',
        fields: {
          'strand': 'strand${b % 12}',
          'scene': b % 9 == 0 ? '' : 'x${b * 7 % 60 + 1}',
          'title': 'Schritt ${b + 1} bringt etwas ans Licht',
          'order': 'm${(b + 1).toString().padLeft(4, '0')}k',
        },
      ),
    for (var a = 0; a < 5; a++)
      StoryCard.of(
        CardKind.act,
        id: 'act$a',
        fields: {'title': '${a + 1}. Akt', 'scene': 'x${a * 12 + 1}'},
      ),
  ];
  return MemoryEditor(
    ScriptSource(
      productionId: 'lang',
      roles: const [],
      scenes: [
        for (var i = 1; i <= 60; i++)
          SourceScene(id: 'x$i', number: '$i', title: 'Die Szene Nummer $i'),
      ],
      blocks: const [],
      cards: cards,
    ),
  );
}

Widget strandsPage(
  StoryDesk desk, {
  Brightness brightness = Brightness.light,
}) => stageApp(
  Scaffold(
    body: SafeArea(child: StrandsView(story: desk)),
  ),
  brightness: brightness,
);

StrandMap mapOf(MemoryEditor editor) => StrandMap.of(editor.story);

/// The titles in a cell, from top to bottom.
List<String> cellOf(MemoryEditor editor, String strand, String scene) => [
  for (final beat in mapOf(editor).cell(strand, scene)) beat.title,
];

/// The one field that is being written in on the page.
Finder get writingField => find.byWidgetPredicate(
  (widget) => widget is EditableText && widget.focusNode.hasFocus,
);
String? textBeingWritten(WidgetTester tester) => writingField.evaluate().isEmpty
    ? null
    : tester.widget<EditableText>(writingField).controller.text;

/// Types into the field that has the caret, as a keyboard does.
Future<void> typeText(WidgetTester tester, String text) async {
  tester.testTextInput.enterText(text);
  await tester.pump();
}

Future<void> press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  LogicalKeyboardKey? holding,
  String? character,
}) async {
  if (holding != null) await tester.sendKeyDownEvent(holding);
  await tester.sendKeyEvent(key, character: character);
  if (holding != null) await tester.sendKeyUpEvent(holding);
  await tester.pumpAndSettle();
}

/// The card or row that is read out beginning with [text].
Finder said(String text) => find.byWidgetPredicate(
  (widget) =>
      widget is Semantics &&
      (widget.properties.label?.startsWith(text) ?? false) &&
      widget.properties.onTap != null,
);

/// The field with the caption [label].
Finder fieldCalled(String label) => find.byWidgetPredicate(
  (widget) => widget is InlineField && widget.label.startsWith(label),
);

/// Lets the page go, with the timer of what was being written.
Future<void> leavePage(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 2));
}

/// Counts the steps of undo that [act] takes.
Future<int> stepsOfUndo(
  MemoryEditor editor,
  Future<void> Function() act,
) async {
  final before = cardsOf(editor);
  await act();
  expect(cardsOf(editor), isNot(before), reason: 'nothing happened');
  var steps = 0;
  while (cardsOf(editor) != before) {
    if (!editor.canUndo) fail('undo does not lead back');
    editor.undo();
    steps++;
  }
  return steps;
}

/// All the story there is, to compare it.
String cardsOf(MemoryEditor editor) => [
  ...[for (final card in editor.source.cards) '${card.id} ${card.fields}']
    ..sort(),
  for (final scene in editor.source.scenes) '${scene.id} ${scene.title}',
].join('\n');

/// Opens the menu of what is chosen and takes [entry].
Future<void> takeFromMenu(
  WidgetTester tester,
  String about,
  String entry,
) async {
  await tester.tap(
    find
        .byWidgetPredicate(
          (w) => w is MoreMenu && w.tooltip.startsWith('Mehr zu $about'),
        )
        .first,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text(entry).last);
  await tester.pumpAndSettle();
}

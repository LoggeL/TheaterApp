import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/story/story_card.dart';
import 'package:theater_app/features/script_editor/domain/story/story_edits.dart';
import 'package:theater_app/features/script_editor/state/script_editor_session.dart';

import 'script_editor_session_fixture.dart';
import 'story_fixture.dart';
import 'story_strands_fixture.dart';

/// The page with the editor that saves to a server, two of them at once.
void main() {
  setUpAll(loadStoryFonts);

  StoryCard card(CardKind kind, String id, Map<String, Object?> fields) =>
      StoryCard.of(kind, id: id, fields: fields);

  late ScriptServer server;
  setUp(
    () => server = ScriptServer(
      teaPlay(
        cards: [
          card(CardKind.strand, 'tee', {
            'title': 'Der kalte Tee',
            'order': 'i',
          }),
          card(CardKind.beat, 'deckt', {
            'title': 'Ida deckt',
            'strand': 'tee',
            'scene': 's1',
            'order': 'i',
          }),
        ],
      ),
    ),
  );

  List<String> titles(ScriptEditorSession editor) => [
    for (final beat in editor.story.beats) beat.title,
  ];

  testWidgets('each action is one undo and reaches the other device', (
    tester,
  ) async {
    setDevice(tester, const Size(1440, 900));
    final mine = await tester.open(Device(server, 'Leo'));
    final theirs = await tester.open(Device(server, 'Mia'));
    await tester.pass(1);
    final desk = storyDesk(mine);
    await tester.pumpWidget(strandsPage(desk));
    await tester.pumpAndSettle();

    // A new step, letter by letter and with a pause.
    await tester.tap(said('Ida deckt'));
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.keyE, character: 'E');
    for (final text in ['Es', 'Es kl', 'Es klopft']) {
      await typeText(tester, text);
    }
    await press(tester, LogicalKeyboardKey.escape);
    expect(titles(mine), ['Ida deckt', 'Es klopft']);
    mine.undo();
    await tester.pumpAndSettle();
    expect(titles(mine), ['Ida deckt']);
    mine.redo();
    await tester.pumpAndSettle();
    expect(titles(mine), ['Ida deckt', 'Es klopft']);

    // Written on again, all of it is one step.
    await tester.tap(said('Ida deckt'));
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.enter);
    for (final text in [
      'Ida deckt d',
      'Ida deckt den',
      'Ida deckt den Tisch',
    ]) {
      await typeText(tester, text);
    }
    await press(tester, LogicalKeyboardKey.escape);
    mine.undo();
    await tester.pumpAndSettle();
    expect(titles(mine), ['Ida deckt', 'Es klopft']);

    // Moved, and the strand deleted with its steps.
    await press(
      tester,
      LogicalKeyboardKey.arrowRight,
      holding: LogicalKeyboardKey.altLeft,
    );
    expect(mine.card('deckt')!.scene, 's2');
    mine.undo();
    expect(mine.card('deckt')!.scene, 's1');
    await tester.pass(5);
    expect(titles(theirs), ['Ida deckt', 'Es klopft']);

    mine.deleteStrand('tee');
    await tester.pumpAndSettle();
    expect(mine.story.beats, isEmpty);
    mine.undo();
    await tester.pumpAndSettle();
    expect(titles(mine), ['Ida deckt', 'Es klopft']);

    // Mia writes while a step is being written here.
    await tester.tap(said('Es klopft'));
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.enter);
    await typeText(tester, 'Es klopft dreimal');
    theirs.updateCard('tee', {'question': 'Trinkt ihn noch jemand?'});
    await tester.pass(8);
    await tester.pump();
    expect(find.text('Trinkt ihn noch jemand?'), findsOneWidget);
    expect(textBeingWritten(tester), 'Es klopft dreimal');
    expect(titles(theirs), ['Ida deckt', 'Es klopft dreimal']);
    await leavePage(tester);
    await tester.close(mine);
    await tester.close(theirs);
  });
}

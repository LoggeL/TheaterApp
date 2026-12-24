import 'dart:math';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/planning/scene_plan.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/scene_order.dart';
import 'package:theater_app/features/script_editor/ui/planning/planning.dart';
import 'package:theater_app/features/script_editor/ui/planning/scene_act_head.dart';
import 'package:theater_app/features/script_editor/ui/planning/scene_sheet.dart';
import 'package:theater_app/features/script_editor/ui/planning/scene_story.dart';
import 'package:theater_app/features/script_editor/ui/story/kit/kit.dart';

import 'page_quality.dart';
import 'probentag_fixture.dart' show brokenWords;
import 'script_editor_planning_fixture.dart' show longPlay, readPlay;
import 'script_editor_session_fixture.dart' hide line;
import 'story_fixture.dart';

/// The play act by act: „|“ before the scenes of each, „-“ for one without.
String acts(ScriptEditor editor) => [
  for (final part in partsOf(editor.story))
    '${part.act == null ? '' : '${part.act!.id}:'}'
        '${part.scenes.isEmpty ? '-' : part.scenes.join(' ')}',
].join(' | ');

/// Scenes `s1`, `s2`, … with an act from each of [begins] on, called `a1`….
MemoryEditor actEditor(int scenes, List<int> begins) {
  final editor = MemoryEditor(
    readPlay([for (var i = 1; i <= scenes; i++) '# $i | Szene $i'].join('\n')),
    isDraft: true,
  );
  for (final (i, at) in begins.indexed) {
    editor.addCard(CardKind.act, id: 'a${i + 1}', fields: {'scene': 's$at'});
  }
  return editor;
}

Finder field(String key) => find.descendant(
  of: find.byKey(ValueKey(key)),
  matching: find.byType(EditableText),
);

/// The field of the sheet with this name.
Finder sheetField(String label) => find.descendant(
  of: find.bySemanticsLabel(RegExp('^$label')),
  matching: find.byType(EditableText),
);

/// Like a keyboard, with [keys] held down.
Future<void> press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  LogicalKeyboardKey? held,
}) async {
  if (held != null) await tester.sendKeyDownEvent(held);
  await tester.sendKeyEvent(key);
  if (held != null) await tester.sendKeyUpEvent(held);
  await tester.pumpAndSettle();
}

const alt = LogicalKeyboardKey.altLeft;

/// A strand on a card with one step still to be told.
Finder open(String strand) => find.text('$strand ·\u00a01\u00a0offen');

void main() {
  setUpAll(loadStoryFonts);

  Widget plan(
    ScriptEditor editor, {
    Brightness brightness = Brightness.light,
    List<String>? opened,
  }) => stageApp(
    Scaffold(
      body: ScenePlanView(
        editor: editor,
        story: storyDesk(editor, opened: opened),
        onOpenScene: (_) {},
      ),
    ),
    brightness: brightness,
  );

  Future<void> menu(WidgetTester tester, String of, String entry) async {
    await tester.ensureVisible(find.byTooltip('Mehr zu $of'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mehr zu $of'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(entry).last);
    await tester.pumpAndSettle();
  }

  group('an act keeps its place', () {
    test('when its first scene goes, in one step of undo', () {
      final moves = <String, (void Function(ScriptEditor), String)>{
        'moved to the end': (
          (e) => e.placeScene('s3', (act: 'a2', after: 's5')),
          '- | a1:s1 s2 | a2:s4 s5 s3',
        ),
        'moved into the act before': (
          (e) => e.placeScene('s3', (act: 'a1', after: 's1')),
          '- | a1:s1 s3 s2 | a2:s4 s5',
        ),
        'only taken over the beginning': (
          (e) => e.placeScene('s3', (act: 'a1', after: 's2')),
          '- | a1:s1 s2 s3 | a2:s4 s5',
        ),
        'deleted': ((e) => e.removeScene('s3'), '- | a1:s1 s2 | a2:s4 s5'),
        'put aside': ((e) => e.shelveScene('s3'), '- | a1:s1 s2 | a2:s4 s5'),
      };
      for (final MapEntry(:key, value: (move, after)) in moves.entries) {
        final editor = actEditor(5, [1, 3]);
        final before = acts(editor);
        expect(before, '- | a1:s1 s2 | a2:s3 s4 s5');
        move(editor);
        expect(acts(editor), after, reason: key);
        editor.undo();
        expect(acts(editor), before, reason: '$key, undone');
        editor.redo();
        expect(acts(editor), after, reason: '$key, redone');
      }
    });

    test('also when it was the only one', () {
      final editor = actEditor(4, [1, 2, 4]);
      editor.removeScene('s2');
      expect(acts(editor), '- | a1:s1 | a2:s3 | a3:s4');
      editor.shelveScene('s3');
      expect(acts(editor), '- | a1:s1 | a2:- | a3:s4');
      // The last one has nothing behind it.
      editor.shelveScene('s4');
      expect(acts(editor), '- | a1:s1 | a2:- | a3:-');
      editor.placeScene('s4', (act: 'a3', after: null));
      expect(acts(editor), '- | a1:s1 | a2:- | a3:s4');
      editor.placeScene('s3', (act: 'a2', after: null));
      expect(acts(editor), '- | a1:s1 | a2:s3 | a3:s4');
    });

    test('and a scene brought back does not take its act along', () {
      final editor = actEditor(4, [1, 3])..shelveScene('s3');
      editor.placeScene('s3', (act: 'a1', after: null));
      expect(acts(editor), '- | a1:s3 s1 s2 | a2:s4');
    });

    test('a new scene goes to the act it was made in', () {
      final editor = actEditor(3, [1, 3]);
      final last = editor.addScene((act: 'a1', after: 's2'));
      expect(acts(editor), '- | a1:s1 s2 $last | a2:s3');
      final first = editor.addScene((act: 'a2', after: null));
      expect(acts(editor), '- | a1:s1 s2 $last | a2:$first s3');
      editor.undo();
      expect(acts(editor), '- | a1:s1 s2 $last | a2:s3');
    });

    test('also where only the order counts', () {
      final editor = actEditor(5, [1, 3]);
      editor.orderScene('s3', after: 's5');
      expect(acts(editor), '- | a1:s1 s2 | a2:s4 s5 s3');
      editor.orderScene('s4', after: 's1');
      expect(acts(editor), '- | a1:s1 s4 s2 | a2:s5 s3');
      // The play begins with an act, and goes on doing so.
      editor.orderScene('s5');
      expect(acts(editor), '- | a1:s5 s1 s4 s2 | a2:s3');
      editor
        ..shelveScene('s1')
        ..orderScene('s1', after: 's3');
      expect(acts(editor), '- | a1:s5 s4 s2 | a2:s3 s1');
      editor.orderScene('s1', after: 'nowhere');
      expect(acts(editor), '- | a1:s5 s4 s2 | a2:s3 s1');
    });

    test('what is untouched is not written to', () {
      final editor = actEditor(5, [1, 3])
        ..addCard(CardKind.act, id: 'lost', fields: {'scene': 'gone'});
      editor.placeScene('s5', (act: 'a2', after: 's3'));
      expect(acts(editor), '- | a1:s1 s2 | a2:s3 s5 s4 | lost:-');
      expect(editor.card('a2')!.rev, 1);
      expect(editor.card('lost')!.scene, 'gone');
    });

    test('whatever happens, all other scenes stay in their act', () {
      final random = Random(7);
      for (var round = 0; round < 60; round++) {
        final begins = [
          for (var i = 1; i <= 8; i++)
            if (random.nextInt(3) == 0) i,
        ];
        final editor = actEditor(8, begins);
        for (var step = 0; step < 12; step++) {
          Map<String, String?> places() => {
            for (final part in partsOf(editor.story))
              for (final scene in part.scenes) scene: part.act?.id,
          };
          final before = places(), order = acts(editor);
          final ids = [for (final s in editor.source.scenes) s.id];
          final id = ids[random.nextInt(ids.length)];
          final parts = partsOf(editor.story);
          final to = parts[random.nextInt(parts.length)];
          final others = to.scenes.where((s) => s != id).toList();
          final slot = (
            act: to.act?.id,
            after: others.isEmpty || random.nextInt(4) == 0
                ? null
                : others[random.nextInt(others.length)],
          );
          final sorted = [for (final p in parts) p.act?.id];
          switch (random.nextInt(6)) {
            case 0:
              editor.removeScene(id);
            case 1 when before.containsKey(id):
              editor.shelveScene(id);
            default:
              editor.placeScene(id, slot);
              expect(places()[id], slot.act, reason: '$order, $id to $slot');
          }
          final after = places();
          for (final scene in before.keys) {
            if (scene == id) continue;
            expect(after[scene], before[scene], reason: '$order, $id, $scene');
          }
          expect(
            [for (final p in partsOf(editor.story)) p.act?.id],
            sorted,
            reason: order,
          );
          if (acts(editor) == order) continue;
          editor.undo();
          expect(acts(editor), order);
          editor.redo();
        }
      }
    });

    testWidgets('one undo takes it back on the server as well', (tester) async {
      final device = Device(
        ScriptServer(
          teaPlay(
            cards: [
              StoryCard.of(
                CardKind.act,
                id: 'a2',
                fields: const {'title': 'Danach', 'scene': 's2'},
              ),
            ],
          ),
        ),
        'Sebastian',
      );
      final editor = await tester.open(device);
      editor.placeScene('s2', (act: null, after: null));
      await tester.pass(3);
      expect(acts(editor), 's2 s1 | a2:s3');
      expect(device.server.model.card('a2')!.scene, 's3');
      editor.undo();
      await tester.pass(3);
      expect(acts(editor), 's1 | a2:s2 s3');
      expect(
        fingerprint(device.server.model.source),
        fingerprint(editor.source),
      );
      expect(editor.canUndo, isFalse);
      await tester.close(editor);
    });
  });

  test('a card knows its strands, its tension and who is planned', () {
    final editor = storyEditor()
      ..addBeat(scene: 's3', title: 'Lose')
      ..writeSceneSheet('s3', {
        'links': ['card:fahrgast', 'role:BUSFAHRER', 'role:MARTA', 'role:WIRT'],
      });
    final cards = ScenePlan.of(editor.source).played;
    final stories = storiesOf(editor.story, cards);
    expect(stories['s1']!.strands, [
      (id: 'bus', name: 'Kommt der Bus noch?', color: 'red', open: 0),
      (id: 'paar', name: 'Marta und Paul', color: 'teal', open: 1),
    ]);
    expect(stories['s3']!.level, '4');
    expect(stories['s3']!.strands.last, (
      id: '',
      name: 'Ohne Strang',
      color: '',
      open: 1,
    ));
    // MARTA speaks there, and the content names the BUSFAHRER.
    expect(stories['s3']!.planned, ['Der letzte Fahrgast', 'WIRT']);
    expect(stories['s2']!.isEmpty, isTrue);

    expect(scenesWith(editor.story, cards, 'card:paar'), {'s1', 's3'});
    expect(scenesWith(editor.story, cards, 'card:fahrgast'), {'s3'});
    expect(scenesWith(editor.story, cards, 'role:KIND'), {'s3', 's4'});
    expect(scenesWith(editor.story, cards, 'role:WIRT'), {'s1', 's3', 's5'});
  });

  group('every size', () {
    for (final open in [false, true]) {
      testPage('The plan with ${open ? 'an open sheet' : 'its acts'}', (
        tester,
        brightness,
      ) async {
        final editor = storyEditor()
          ..updateCard('panne', {'done': true})
          ..writeSceneSheet('s1', {
            'links': ['card:fahrgast'],
            'turn': 'Paul liest vor, was er für einen Scherz hält.',
          })
          ..link('frage', 'scene:s1')
          ..addNote(
            on: NoteTarget.scene,
            target: 's1',
            text: 'Uhrzeit angleichen',
          );
        await tester.pumpWidget(plan(editor, brightness: brightness));
        await tester.pumpAndSettle();
        if (open) await tester.tap(find.text('SZENE 1'));
        return () {};
      });
    }
  });

  testWidgets('without a story the plan is as it was', (tester) async {
    setDevice(tester, const Size(1200, 1200));
    await tester.pumpWidget(
      stageApp(Scaffold(body: ScenePlanView(editor: storyEditor()))),
    );
    expect(find.byType(ActHead), findsNothing);
    expect(find.byKey(const ValueKey('plan-filter')), findsNothing);
    expect(find.textContaining('Marta und Paul'), findsNothing);
    expect(find.byIcon(Icons.expand_more_rounded), findsNothing);
    await tester.tap(field('plan-title-s1'));
    await press(tester, LogicalKeyboardKey.enter, held: alt);
    expect(find.byType(SceneSheet), findsNothing);
    await tester.tap(find.byTooltip('Mehr zu Szene 3'));
    await tester.pumpAndSettle();
    expect(find.text('Akt hier beginnen'), findsNothing);
    expect(find.text('Szenenbogen öffnen'), findsNothing);
  });

  group('the sheet of a scene', () {
    testWidgets('opens with a key, takes the caret and gives it back', (
      tester,
    ) async {
      setDevice(tester, const Size(1440, 1200));
      final editor = storyEditor();
      await tester.pumpWidget(plan(editor));
      await tester.tap(field('plan-summary-s3'));
      await press(tester, LogicalKeyboardKey.enter, held: alt);
      expect(find.byType(SceneSheet), findsOneWidget);
      // Right into the first question.
      tester.testTextInput.enterText('Marta will wissen, wo sie sind.');
      await tester.pump();
      expect(
        editor.card('scene:s3')!['goal'],
        'Marta will wissen, wo sie sind.',
      );
      await press(tester, LogicalKeyboardKey.escape);
      expect(find.byType(SceneSheet), findsNothing);
      tester.testTextInput.enterText('Im Regen');
      await tester.pump();
      expect(editor.source.scenes[2].title, 'Im Regen');

      // The same key closes it, from inside as well.
      await press(tester, LogicalKeyboardKey.enter, held: alt);
      expect(find.byType(SceneSheet), findsOneWidget);
      await press(tester, LogicalKeyboardKey.enter, held: alt);
      expect(find.byType(SceneSheet), findsNothing);
      expect(find.text('Im Regen'), findsOneWidget);
    });

    testWidgets('one at a time, and it stays open while its scene moves', (
      tester,
    ) async {
      setDevice(tester, const Size(1440, 1400));
      final editor = storyEditor();
      await tester.pumpWidget(plan(editor));
      await tester.tap(find.text('SZENE 1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('SZENE 4'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SceneSheet>(find.byType(SceneSheet)).card.scene.id,
        's4',
      );
      await tester.tap(sheetField('Ziel'));
      tester.testTextInput.enterText('Er will heim');
      await press(tester, LogicalKeyboardKey.arrowDown, held: alt);
      expect(editor.source.scenes[4].id, 's4');
      // The caret has come along.
      tester.testTextInput.enterText('Er will heim, sofort');
      await tester.pump();
      expect(editor.card('scene:s4')!['goal'], 'Er will heim, sofort');

      editor.removeScene('s4');
      await tester.pumpAndSettle();
      expect(find.byType(SceneSheet), findsNothing);
      expect(tester.takeException(), isNull);
      editor.undo();
      await tester.pumpAndSettle();
      expect(find.byType(SceneSheet), findsOneWidget);
    });

    for (final (what, plan_) in <(String, void Function(ScriptEditor, String))>[
      ('its sheet', (e, id) => e.writeSceneSheet(id, {'goal': 'Er will heim'})),
      ('a step', (e, id) => e.addBeat(scene: id, title: 'Er geht')),
      (
        'a note',
        (e, id) => e.addNote(on: NoteTarget.scene, target: id, text: 'Offen'),
      ),
    ]) {
      testWidgets('a scene of which only $what is written stays', (
        tester,
      ) async {
        setDevice(tester, const Size(1440, 1400));
        final editor = storyEditor();
        final id = editor.addScene((act: null, after: 's1'));
        plan_(editor, id);
        await tester.pumpWidget(plan(editor));
        await tester.tap(field('plan-title-$id'));
        await press(tester, LogicalKeyboardKey.backspace);
        expect(editor.source.scenes.map((s) => s.id), contains(id));
        // Enter goes on to the next one instead of ending the list.
        await tester.testTextInput.receiveAction(TextInputAction.next);
        await tester.pumpAndSettle();
        expect(editor.source.scenes.map((s) => s.id), contains(id));
        tester.testTextInput.enterText('Danach');
        await tester.pump();
        final titles = {for (final s in editor.source.scenes) s.id: s.title};
        expect((titles[id], titles.containsValue('Danach')), ('', true));
      });
    }

    testWidgets('its fields and tension go to the card at once', (
      tester,
    ) async {
      setDevice(tester, const Size(390, 2400));
      final editor = storyEditor();
      await tester.pumpWidget(plan(editor));
      await tester.tap(find.text('SZENE 2'));
      await tester.pumpAndSettle();
      expect(editor.card('scene:s2'), isNull);
      // On a phone what is empty waits.
      expect(sheetField('Widerstand'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('add-conflict')));
      await tester.pump();
      tester.testTextInput.enterText('Der Fahrer gibt es nicht zu.');
      await tester.pump();
      expect(
        editor.card('scene:s2')!['conflict'],
        'Der Fahrer gibt es nicht zu.',
      );
      await tester.tap(find.text('Spannung'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gespannt').last);
      await tester.pumpAndSettle();
      expect(editor.card('scene:s2')!['level'], '3');
      // In the sheet and on the card.
      expect(find.text('Gespannt'), findsNWidgets(2));
      editor.undo();
      await tester.pumpAndSettle();
      expect(find.text('Gespannt'), findsNothing);
    });

    testWidgets('a change of somebody else leaves the caret where it is', (
      tester,
    ) async {
      setDevice(tester, const Size(1440, 1200));
      final editor = storyEditor();
      await tester.pumpWidget(plan(editor));
      await tester.tap(find.text('SZENE 1'));
      await tester.pumpAndSettle();
      await tester.tap(sheetField('Ziel'));
      await tester.pump();
      EditableText goal() => tester.widget(sheetField('Ziel'));
      goal().controller.selection = const TextSelection.collapsed(offset: 5);
      editor
        ..updateCard('scene:s1', {'conflict': 'Paul ist müde.', 'level': '5'})
        ..updateCard('stuhl', {'title': 'Er rückt ihr den Stuhl'})
        ..updateCard('akt1', {'title': 'Abfahrt'});
      await tester.pumpAndSettle();
      expect(find.text('Paul ist müde.'), findsOneWidget);
      expect(find.text('Abfahrt'), findsOneWidget);
      expect(goal().focusNode.hasFocus, isTrue);
      expect(goal().controller.selection.extentOffset, 5);
      // In the very same field.
      editor.updateCard('scene:s1', {'goal': 'Marta will Paul dabeihaben.'});
      await tester.pumpAndSettle();
      expect(goal().controller.text, 'Marta will Paul dabeihaben.');
      expect(goal().focusNode.hasFocus, isTrue);
      expect(goal().controller.selection.extentOffset, 5);
    });
  });

  group('the steps of a scene', () {
    testWidgets('are ticked off, written one after another and taken out', (
      tester,
    ) async {
      setDevice(tester, const Size(1440, 1400));
      final editor = storyEditor();
      final opened = <String>[];
      await tester.pumpWidget(plan(editor, opened: opened));
      await tester.tap(find.text('SZENE 3'));
      await tester.pumpAndSettle();
      // On the cards of both scenes it goes through.
      expect(open('Marta und Paul'), findsNWidgets(2));
      await tester.tap(find.bySemanticsLabel(RegExp('^Erzählt: ')).last);
      await tester.pumpAndSettle();
      expect(editor.card('bank')!.done, isTrue);
      expect(open('Marta und Paul'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('scene-add-step')));
      await tester.pumpAndSettle();
      // Enter comes before the next frame: what was typed must not be lost.
      tester.testTextInput.enterText('Paul friert');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      tester.testTextInput.enterText('Marta teilt den Mantel');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      // Enter on an empty one ends the list.
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      List<String> titles() => [
        for (final beat in editor.story.beatsIn('s3')) beat.title,
      ];
      expect(titles(), [
        'Der Schlüssel ist weg',
        'Nur eine Bank für drei',
        'Paul friert',
        'Marta teilt den Mantel',
      ]);
      // In the strand of the last one, and before what is told later.
      expect(editor.story.beatsOf('paar').map((b) => b.title), [
        'Er hält ihr den Stuhl',
        'Nur eine Bank für drei',
        'Paul friert',
        'Marta teilt den Mantel',
      ]);

      await menu(tester, 'Paul friert', 'Aus der Szene nehmen');
      expect(editor.story.looseBeats.map((b) => b.title), [
        'Paul friert',
        'Der Bus fährt ohne sie',
      ]);
      await menu(tester, 'Marta teilt den Mantel', 'Löschen');
      expect(titles(), hasLength(2));
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(titles(), hasLength(3));
      await menu(tester, 'Der Schlüssel ist weg', 'Bei den Strängen zeigen');
      expect(opened, ['strands']);
    });

    testWidgets('go into a strand, also into a new one', (tester) async {
      setDevice(tester, const Size(390, 2400));
      final editor = storyEditor();
      await tester.pumpWidget(plan(editor));
      await tester.tap(find.text('SZENE 4'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('scene-add-step')));
      await tester.pumpAndSettle();
      tester.testTextInput.enterText('Das Kind kennt den Fahrer');
      await tester.pump();
      final beat = editor.story.beatsIn('s4').single;
      expect(beat.strand, '');
      // Where it is told: after the steps of scene 3, before the end.
      final order = [for (final b in editor.story.beats) b.id];
      expect(order.indexOf(beat.id), order.indexOf('bank') + 1);

      Future<void> choose(String entry) async {
        await tester.tap(find.byTooltip('Strang'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(entry).last);
        await tester.pumpAndSettle();
      }

      await choose('Kommt der Bus noch?');
      expect(editor.card(beat.id)!.strand, 'bus');
      await choose('Neuer Strang …');
      tester.testTextInput.enterText('Das Kind');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      final strand = editor.story.strands.last;
      expect(
        (strand.title, editor.card(beat.id)!.strand),
        ('Das Kind', strand.id),
      );
      expect(open('Das Kind'), findsOneWidget);
      // Both at once.
      editor.undo();
      await tester.pumpAndSettle();
      expect(editor.story.strands, hasLength(2));
      expect(editor.card(beat.id)!.strand, 'bus');
      // Nothing written, nothing made.
      await choose('Neuer Strang …');
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pumpAndSettle();
      expect(editor.story.strands, hasLength(2));
      await choose('Ohne Strang');
      expect(editor.card(beat.id)!.strand, '');

      // Backspace takes an empty one away.
      await tester.tap(find.byKey(const ValueKey('scene-add-step')));
      await tester.pumpAndSettle();
      expect(editor.story.beatsIn('s4'), hasLength(2));
      await press(tester, LogicalKeyboardKey.backspace);
      expect(editor.story.beatsIn('s4').single.id, beat.id);
    });

    testWidgets('with somebody in them stay without a word', (tester) async {
      setDevice(tester, const Size(1440, 1400));
      final editor = storyEditor();
      final step = editor.addBeat(scene: 's2', title: '');
      editor.link(step, 'role:PAUL');
      await tester.pumpWidget(plan(editor));
      await tester.tap(find.text('SZENE 2'));
      await tester.pumpAndSettle();
      await tester.tap(sheetField('Schritt'));
      await press(tester, LogicalKeyboardKey.backspace);
      expect(editor.card(step), isNotNull);
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(editor.card(step), isNotNull);
    });

    testWidgets('without a place are fetched', (tester) async {
      setDevice(tester, const Size(1440, 1200));
      final editor = storyEditor();
      await tester.pumpWidget(plan(editor));
      await tester.tap(find.text('SZENE 5'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Schritt holen'));
      await tester.pumpAndSettle();
      // Only what is in no scene.
      expect(find.text('Der Aushang').hitTestable(), findsNothing);
      await tester.tap(find.text('Der Bus fährt ohne sie'));
      await tester.pump();
      await tester.tap(find.text('Fertig').last);
      await tester.pumpAndSettle();
      expect(editor.card('finale')!.scene, 's5');
      expect(find.text('Schritt holen'), findsNothing);
      expect(find.text('Der Bus fährt ohne sie'), findsOneWidget);
    });
  });

  testWidgets('who is to be there and what was noted', (tester) async {
    setDevice(tester, const Size(1440, 1400));
    final editor = storyEditor();
    final opened = <String>[];
    await tester.pumpWidget(plan(editor, opened: opened));
    await tester.tap(find.text('SZENE 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Figur'));
    await tester.pumpAndSettle();
    // Those who speak here need no plan.
    expect(find.widgetWithText(Dialog, 'MARTA'), findsNothing);
    await tester.tap(find.text('Der letzte Fahrgast'));
    await tester.pump();
    await tester.tap(find.text('Fertig').last);
    await tester.pumpAndSettle();
    expect(editor.card('scene:s1')!.links, ['card:fahrgast']);
    expect(find.text('geplant: Der letzte Fahrgast'), findsOneWidget);
    await tester.tap(find.widgetWithText(RefChip, 'Der letzte Fahrgast'));
    await tester.pumpAndSettle();
    expect(opened, ['figures']);
    await tester.tap(
      find.bySemanticsLabel('Verknüpfung mit Der letzte Fahrgast lösen'),
    );
    await tester.pumpAndSettle();
    expect(editor.card('scene:s1')!.links, isEmpty);
    expect(editor.card('scene:s1')!['goal'], isNotEmpty);

    await tester.tap(find.text('Notiz'));
    await tester.pumpAndSettle();
    tester.testTextInput.enterText('Der Zettel hängt schief');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    final note = editor.story.pagesFor('scene:s1').single;
    expect(note.title, 'Der Zettel hängt schief');
    await tester.tap(
      find.bySemanticsLabel('Verknüpfung mit ${note.title} lösen'),
    );
    await tester.pumpAndSettle();
    expect(editor.story.pagesFor('scene:s1'), isEmpty);
    // The note itself stays in the notebook.
    await tester.tap(find.text('Notiz verknüpfen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Der Zettel hängt schief'));
    await tester.pump();
    await tester.tap(find.text('Fertig').last);
    await tester.pumpAndSettle();
    expect(editor.story.pagesFor('scene:s1').single.id, note.id);
  });

  group('the acts', () {
    testWidgets('divide the plan with their scenes and their time', (
      tester,
    ) async {
      setDevice(tester, const Size(1440, 1200));
      final editor = storyEditor();
      await tester.pumpWidget(plan(editor));
      expect(find.text('Aufbruch'), findsOneWidget);
      expect(find.text('2 Szenen · etwa 1 Min.'), findsOneWidget);
      double top(Finder finder) => tester.getRect(finder).top;
      expect(
        top(find.text('Stillstand')),
        greaterThan(top(field('plan-title-s2'))),
      );
      expect(
        top(find.text('Stillstand')),
        lessThan(top(field('plan-title-s3'))),
      );

      await menu(tester, 'Szene 5', 'Akt hier beginnen');
      // It is named right there.
      tester.testTextInput.enterText('Heimkehr');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      final act = editor.story.actOf('s6')!;
      expect((act.title, act.scene), ('Heimkehr', 's5'));
      expect(find.text('AKT 3'), findsOneWidget);
      // Enter went on to its first scene.
      tester.testTextInput.enterText('Zwölf Uhr');
      await tester.pump();
      expect(editor.source.scenes[4].title, 'Zwölf Uhr');

      await menu(tester, 'Szene 5', 'Akt umbenennen');
      tester.testTextInput.enterText('Nach Hause');
      await tester.pump();
      expect(editor.card(act.id)!.title, 'Nach Hause');

      await menu(tester, 'Akt 3', 'Eine Szene früher beginnen');
      expect(acts(editor), '- | akt1:s1 s2 | akt2:s3 | ${act.id}:s4 s5 s6');
      await menu(tester, 'Akt 3', 'Eine Szene später beginnen');
      expect(acts(editor), '- | akt1:s1 s2 | akt2:s3 s4 | ${act.id}:s5 s6');

      await menu(tester, 'Akt 2', 'Akt entfernen');
      expect(find.text('Stillstand'), findsNothing);
      expect(acts(editor), '- | akt1:s1 s2 s3 s4 | ${act.id}:s5 s6');
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(find.text('Stillstand'), findsOneWidget);
    });

    testWidgets('are crossed by key, one step at a time', (tester) async {
      setDevice(tester, const Size(1440, 1200));
      final editor = storyEditor();
      await tester.pumpWidget(plan(editor));
      await tester.tap(field('plan-title-s3'));
      await press(tester, LogicalKeyboardKey.arrowUp, held: alt);
      expect(acts(editor), '- | akt1:s1 s2 s3 | akt2:s4 s5 s6');
      await press(tester, LogicalKeyboardKey.arrowUp, held: alt);
      expect(acts(editor), '- | akt1:s1 s3 s2 | akt2:s4 s5 s6');
      for (var i = 0; i < 2; i++) {
        await press(tester, LogicalKeyboardKey.arrowDown, held: alt);
      }
      expect(acts(editor), '- | akt1:s1 s2 | akt2:s3 s4 s5 s6');
      await press(tester, LogicalKeyboardKey.arrowDown, held: alt);
      expect(acts(editor), '- | akt1:s1 s2 | akt2:s4 s3 s5 s6');
      // The caret has come along all the way.
      tester.testTextInput.enterText('Im Regen');
      await tester.pump();
      expect(editor.source.scenes[3].title, 'Im Regen');
      // Five steps, five times undo.
      for (var i = 0; i < 6; i++) {
        editor.undo();
      }
      expect(acts(editor), '- | akt1:s1 s2 | akt2:s3 s4 s5 s6');
      expect(editor.source.scenes[2].title, 'An der Haltestelle');
    });

    testWidgets('take a scene that is dropped on them or beside another', (
      tester,
    ) async {
      setDevice(tester, const Size(1440, 1400));
      final editor = storyEditor();
      await tester.pumpWidget(plan(editor));
      Future<void> drag(String id, Offset Function() to) async {
        final card = tester.getRect(find.byKey(ValueKey('plan-title-$id')));
        final gesture = await tester.startGesture(
          card.topLeft + const Offset(16, -20),
          kind: PointerDeviceKind.mouse,
        );
        await gesture.moveBy(const Offset(20, 20));
        await tester.pump();
        await gesture.moveTo(to());
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();
      }

      await drag('s6', () => tester.getCenter(find.text('AKT 1')));
      expect(acts(editor), '- | akt1:s6 s1 s2 | akt2:s3 s4 s5');
      // Before the first of an act is in that act.
      await drag(
        's1',
        () =>
            tester
                .getRect(find.byKey(const ValueKey('plan-title-s3')))
                .topLeft +
            const Offset(8, 8),
      );
      expect(acts(editor), '- | akt1:s6 s2 | akt2:s1 s3 s4 s5');
      // Behind the last one is in the act before.
      await drag(
        's3',
        () =>
            tester
                .getRect(find.byKey(const ValueKey('plan-title-s2')))
                .topRight +
            const Offset(-8, 8),
      );
      expect(acts(editor), '- | akt1:s6 s2 s3 | akt2:s1 s4 s5');
    });

    testWidgets('stay when they are empty, and take a new scene', (
      tester,
    ) async {
      setDevice(tester, const Size(390, 2600));
      final editor = storyEditor();
      await tester.pumpWidget(plan(editor));
      await menu(tester, 'Szene 1', 'In die Ablage legen');
      await menu(tester, 'Szene 1', 'In die Ablage legen');
      expect(acts(editor), '- | akt1:- | akt2:s3 s4 s5 s6');
      expect(find.text('Noch ohne Szene'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Szene in Akt 1 anlegen'));
      await tester.pumpAndSettle();
      tester.testTextInput.enterText('Der Bus kommt');
      await tester.pump();
      final first = editor.source.scenes.first;
      expect(first.title, 'Der Bus kommt');
      expect(acts(editor), '- | akt1:${first.id} | akt2:s3 s4 s5 s6');

      // By the sheet, into the act one names.
      await menu(tester, 'Szene 5', 'Verschieben …');
      await tester.tap(find.text('An den Anfang von Akt 2, Stillstand'));
      await tester.pumpAndSettle();
      expect(acts(editor), '- | akt1:${first.id} | akt2:s6 s3 s4 s5');
    });
  });

  testWidgets('the desk leads to any card, however far', (tester) async {
    setDevice(tester, const Size(1440, 900));
    final editor = actEditor(60, [1, 20, 40])..shelveScene('s30');
    final story = storyDesk(editor);
    Widget page({required bool front}) => stageApp(
      Scaffold(
        body: Offstage(
          offstage: !front,
          child: ScenePlanView(
            editor: editor,
            story: story,
            onOpenScene: (_) {},
          ),
        ),
      ),
    );
    // Asked for before the plan was there at all.
    story.scene.value = 's57';
    await tester.pumpWidget(page(front: true));
    await tester.pumpAndSettle();
    final view = tester.getRect(find.byType(ScenePlanView));
    Future<void> check(String id) async {
      await tester.pumpAndSettle();
      final card = tester.getRect(
        find.byKey(ValueKey('plan-title-$id')).hitTestable(),
      );
      expect(view.contains(card.center), isTrue, reason: '$id at $card');
      expect(story.scene.value, isNull);
    }

    await check('s57');
    for (final id in ['s2', 's41', 's30', 's1', 's58', 's21']) {
      story.scene.value = id;
      await check(id);
    }
    // One that is hidden brings the others back.
    editor.addCard(CardKind.strand, id: 'bus', fields: {'title': 'Der Bus'});
    editor.addCard(
      CardKind.beat,
      fields: {'strand': 'bus', 'scene': 's3', 'title': 'Er fehlt'},
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 20000));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('plan-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Der Bus').last);
    await tester.pumpAndSettle();
    expect(find.text('Alle zeigen'), findsOneWidget);
    story.scene.value = 's50';
    await check('s50');
    // What is gone leads nowhere.
    story.scene.value = 'weg';
    await tester.pumpAndSettle();
    expect(story.scene.value, isNull);
    expect(tester.takeException(), isNull);
  });

  group('some scenes alone', () {
    Future<void> choose(WidgetTester tester, String name) async {
      await tester.tap(find.byKey(const ValueKey('plan-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name).last);
      await tester.pumpAndSettle();
    }

    List<String> shown(WidgetTester tester) => [
      for (final id in ['s1', 's2', 's3', 's4', 's5', 's6', 's7'])
        if (field('plan-title-$id').evaluate().isNotEmpty) id,
    ];

    testWidgets('those of a strand or a character', (tester) async {
      setDevice(tester, const Size(1440, 1600));
      final editor = storyEditor();
      await tester.pumpWidget(plan(editor));
      await choose(tester, 'Marta und Paul');
      expect(shown(tester), ['s1', 's3']);
      expect(find.text('In 2 von 6 Szenen'), findsOneWidget);
      expect(find.text('Szene anlegen'), findsNothing);
      await choose(tester, 'WIRT');
      // Planned in scene 5, and in the store.
      expect(shown(tester), ['s1', 's5', 's7']);
      await tester.tap(find.text('Alle zeigen'));
      await tester.pumpAndSettle();
      expect(shown(tester), hasLength(7));
    });

    testWidgets('nothing one works on disappears', (tester) async {
      setDevice(tester, const Size(1440, 2200));
      final editor = storyEditor();
      await tester.pumpWidget(plan(editor));
      await choose(tester, 'Marta und Paul');
      await tester.tap(find.text('SZENE 3'));
      await tester.pumpAndSettle();
      await menu(tester, 'Nur eine Bank für drei', 'Aus der Szene nehmen');
      expect(shown(tester), ['s1', 's3']);
      // A new step goes to the strand one looks at.
      await tester.tap(find.byKey(const ValueKey('scene-add-step')));
      await tester.pumpAndSettle();
      expect(editor.story.beatsIn('s3').last.strand, 'paar');

      // Moving goes past what is seen.
      await tester.tap(field('plan-title-s1'));
      await press(tester, LogicalKeyboardKey.arrowDown, held: alt);
      expect(acts(editor), '- | akt1:s2 | akt2:s1 s3 s4 s5 s6');
      await press(tester, LogicalKeyboardKey.arrowDown, held: alt);
      expect(acts(editor), '- | akt1:s2 | akt2:s3 s1 s4 s5 s6');
      // A new scene is seen.
      await press(
        tester,
        LogicalKeyboardKey.enter,
        held: LogicalKeyboardKey.controlLeft,
      );
      tester.testTextInput.enterText('Zwischenspiel');
      await tester.pump();
      expect(editor.source.scenes[3].title, 'Zwischenspiel');

      // The strand is gone, everything is there again.
      editor.deleteStrand('paar');
      await tester.pumpAndSettle();
      expect(shown(tester), hasLength(7));
      expect(find.text('Alle Szenen'), findsOneWidget);
    });
  });

  for (final (name, size, scale, brightness) in [
    ('wide-light', const Size(1440, 900), 1.0, Brightness.light),
    ('wide-dark', const Size(1440, 900), 1.0, Brightness.dark),
    ('tablet', const Size(900, 1100), 1.0, Brightness.light),
    ('phone-light', const Size(390, 844), 1.0, Brightness.light),
    ('phone-dark', const Size(390, 844), 1.0, Brightness.dark),
    ('small-large', const Size(320, 640), 2.0, Brightness.light),
  ]) {
    testWidgets('scrolls through without a flaw: $name', (tester) async {
      setDevice(tester, size, textScale: scale);
      final editor = storyEditor()
        ..writeSceneSheet('s3', {
          'goal': 'Marta will, dass endlich jemand den Fahrer fragt.',
          'conflict':
              'Niemand traut sich, und Paul macht lieber Witze darüber, als '
              'aufzustehen.',
          'links': ['card:fahrgast'],
        });
      await tester.pumpWidget(plan(editor, brightness: brightness));
      await tester.pumpAndSettle();
      await shoot(tester, '$name-1');
      await tester.scrollUntilVisible(
        find.text('SZENE 3'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('SZENE 3'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('SZENE 3'));
      await tester.pumpAndSettle();
      await shoot(tester, '$name-2');
      for (var i = 3; i < (scale > 1 ? 9 : 6); i++) {
        await tester.drag(
          find.byType(CustomScrollView),
          Offset(0, -size.height * .7),
        );
        await tester.pumpAndSettle();
        await shoot(tester, '$name-$i');
      }
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 9000));
      await tester.pumpAndSettle();
      editor
        ..shelveScene('s1')
        ..shelveScene('s2');
      await tester.pumpAndSettle();
      await shoot(tester, '$name-empty-act');
      await tester.tap(find.byKey(const ValueKey('plan-filter')));
      await tester.pumpAndSettle();
      await shoot(tester, '$name-choose');
      await tester.enterText(find.byType(TextField).last, 'Paul');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Marta und Paul').last);
      await tester.pumpAndSettle();
      await shoot(tester, '$name-chosen');
      expect(tester.takeException(), isNull);
      expect(brokenWords(tester), isEmpty);
    });
  }

  testWidgets('writing in a long play with 300 steps builds one card alone', (
    tester,
  ) async {
    setDevice(tester, const Size(1200, 900));
    final editor = MemoryEditor(longPlay(2000), isDraft: true);
    final scenes = [for (final s in editor.source.scenes) s.id];
    for (var i = 0; i < 12; i++) {
      editor.addCard(CardKind.strand, id: 'f$i', fields: {'title': 'Faden $i'});
    }
    for (var i = 0; i < 300; i++) {
      editor.addCard(
        CardKind.beat,
        id: 'b$i',
        fields: {
          'title': 'Schritt $i',
          'strand': 'f${i % 12}',
          'scene': scenes[i % scenes.length],
          'order': 'i${'$i'.padLeft(3, '0')}1',
        },
      );
    }
    for (var i = 0; i < scenes.length; i += 40) {
      editor.addAct(scene: scenes[i], title: 'Teil ${i ~/ 40 + 1}');
    }
    await tester.pumpWidget(plan(editor));
    // Cards beyond the screen are not there.
    expect(find.byType(EditableText).evaluate().length, lessThan(90));
    await tester.tap(find.text('SZENE 1'));
    await tester.pumpAndSettle();

    Future<Set<Key?>> cardsBuilt(Finder field, String text) async {
      await tester.tap(field);
      await tester.pumpAndSettle();
      final built = <Key?>{};
      debugOnRebuildDirtyWidget = (element, _) {
        element.visitAncestorElements((above) {
          if ('${above.widget.runtimeType}' != '_SceneCard') return true;
          built.add(above.widget.key);
          return false;
        });
      };
      for (var i = 0; i < 20; i++) {
        tester.testTextInput.enterText('$text $i');
        await tester.pump();
      }
      debugOnRebuildDirtyWidget = null;
      return built;
    }

    expect(await cardsBuilt(field('plan-title-x1'), 'Titel'), hasLength(1));
    // What is written on the sheet is not on any card.
    expect(await cardsBuilt(sheetField('Ziel'), 'Ziel'), isEmpty);
    expect(editor.card('scene:x1')!['goal'], 'Ziel 19');
    expect(await cardsBuilt(sheetField('Schritt').first, 'Schritt'), isEmpty);
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
  });
}

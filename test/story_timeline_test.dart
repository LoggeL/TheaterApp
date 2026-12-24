import 'dart:io' show Platform;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/story/story_rank.dart';
import 'package:theater_app/features/script_editor/ui/story/kit/kit.dart';
import 'package:theater_app/features/script_editor/ui/story/timeline/event_row.dart';
import 'package:theater_app/features/script_editor/ui/story/timeline/scene_time.dart';
import 'package:theater_app/features/script_editor/ui/story/timeline/timeline_model.dart';
import 'package:theater_app/features/script_editor/ui/story/timeline/timeline_view.dart';

import 'page_quality.dart';
import 'probentag_fixture.dart' show brokenWords;
import 'script_editor_planning_fixture.dart' show busPlay, longPlay, readPlay;
import 'script_editor_ui_memory.dart' show emptySource;
import 'story_fixture.dart';

/// Pictures of every size are only taken to look at them.
final _shooting = Platform.environment.containsKey('STORY_SHOTS');

/// The bus play with a past, a look back and one ahead: the fifth scene shows
/// what happened first, and the first one how it ends.
MemoryEditor tangledEditor() {
  final editor = storyEditor();
  void event(String id, String order, Map<String, Object?> fields) => editor
      .addCard(CardKind.event, id: id, fields: {'order': order, ...fields});
  event('schluessel', 'ii', {
    'title': 'Der Fahrer verschenkt den Schlüssel',
    'when': 'Vor 30 Jahren',
    'text':
        'Er gibt ihn einem Kind an der Haltestelle und fährt nie wieder '
        'nachts. Erzählt hat er davon niemandem.',
    'scene': 's5',
    'color': 'violet',
    'links': ['role:BUSFAHRER', 'role:KIND'],
  });
  event('zettel', 'iv', {
    'title': 'Marta hängt den Zettel auf',
    'when': 'Dienstagabend',
    'scene': 's1',
    'color': 'red',
    'links': ['role:MARTA'],
  });
  event('streit', 'iw', {
    'title': 'Paul und Marta streiten auf dem Heimweg',
    'when': 'Dienstagabend',
    'color': 'teal',
    'links': ['role:PAUL', 'role:MARTA'],
  });
  event('warten', 'k', {
    'title': 'Niemand kommt vorbei',
    'when': 'Samstag, 18 Uhr',
    'scene': 's3',
  });
  event('danach', 'l', {'title': 'Alle gehen zu Fuß heim'});
  return editor;
}

/// [count] events, every tenth on stage in one of 60 scenes.
MemoryEditor longEditor(int count) {
  final editor = MemoryEditor(longPlay(1200), isDraft: true);
  var order = '';
  for (var i = 0; i < count; i++) {
    editor.addCard(
      CardKind.event,
      id: 'e$i',
      fields: {
        'title': 'Ereignis Nummer $i',
        'when': 'Tag ${i ~/ 3 + 1}',
        'order': order = rankBetween(order, ''),
        'text': i % 4 == 0 ? 'Was dabei geschah, in zwei Sätzen.' : '',
        if (i % 10 == 0) 'scene': 'x${i ~/ 10 + 1}',
        'links': [if (i.isEven) 'role:MARTA' else 'role:PAUL'],
      },
    );
  }
  return editor;
}

List<String> order(MemoryEditor editor) => [
  for (final event in editor.story.events) event.id,
];

Finder title(String id) => find.byKey(ValueKey('event-title-$id'));
Finder time(String id) => find.byKey(ValueKey('event-when-$id'));
Finder caretIn(Finder field) =>
    find.descendant(of: field, matching: find.byType(EditableText));
bool hasCaret(WidgetTester tester, Finder field) =>
    tester.widget<EditableText>(caretIn(field)).focusNode.hasFocus;
Finder rowOf(String id) =>
    find.byWidgetPredicate((w) => w is EventRow && w.row.event.id == id);

/// The events on screen from top to bottom.
List<String> shown(WidgetTester tester) {
  final rows = find.byType(EventRow, skipOffstage: false).evaluate().toList()
    ..sort(
      (a, b) => (a.renderObject! as RenderBox)
          .localToGlobal(Offset.zero)
          .dy
          .compareTo(
            (b.renderObject! as RenderBox).localToGlobal(Offset.zero).dy,
          ),
    );
  return [for (final row in rows) (row.widget as EventRow).row.event.id];
}

/// Wide ones are at a desk; Linux writes in Roboto, too.
TargetPlatformVariant _on(Size size) => TargetPlatformVariant.only(
  size.width > 1000 ? TargetPlatform.linux : TargetPlatform.android,
);

void main() {
  setUpAll(loadStoryFonts);

  Widget page(StoryDesk desk, [Brightness brightness = Brightness.light]) =>
      stageApp(
        Scaffold(body: TimelineView(story: desk)),
        brightness: brightness,
      );

  group('looks', () {
    for (final (name, size, scale, brightness) in [
      ('wide-light', const Size(1440, 900), 1.0, Brightness.light),
      if (_shooting) ...[
        ('wide-dark', const Size(1440, 900), 1.0, Brightness.dark),
        ('tablet-light', const Size(820, 1100), 1.0, Brightness.light),
        ('phone-dark', const Size(390, 844), 1.0, Brightness.dark),
      ],
      ('phone-light', const Size(390, 844), 1.0, Brightness.light),
      ('small-large', const Size(320, 640), 2.0, Brightness.light),
    ]) {
      testWidgets(name, variant: _on(size), (tester) async {
        setDevice(tester, size, textScale: scale);
        final desk = storyDesk(tangledEditor());
        Future<void> look(String shot) async {
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (!_shooting) expect(brokenWords(tester), isEmpty);
          await shoot(tester, '$name-$shot');
        }

        await tester.pumpWidget(page(desk, brightness));
        await look('1');
        for (var i = 2; i < (scale > 1 ? 6 : 3); i++) {
          await tester.drag(
            find.byType(CustomScrollView),
            Offset(0, -size.height * .6),
          );
          await look('$i');
        }
        desk.event.value = 'zettel';
        await tester.pump();
        await look('called');
        await tester.tap(title('zettel'));
        await look('open');
        await tester.tap(time('zettel'));
        await look('time');
        final menu = find.descendant(
          of: rowOf('zettel'),
          matching: find.byType(MoreMenu),
        );
        await tester.ensureVisible(menu);
        await tester.pumpAndSettle();
        await tester.tap(menu);
        await look('menu');
        await tester.tapAt(const Offset(2, 2));
        await tester.pumpAndSettle();

        final dot = tester.getCenter(
          find.byKey(const ValueKey('event-dot-zettel')),
        );
        final drag = await tester.startGesture(dot);
        await tester.pump(const Duration(milliseconds: 300));
        await drag.moveBy(const Offset(30, 20));
        await drag.moveBy(const Offset(60, 130));
        await look('drag');
        await drag.moveTo(dot);
        await drag.up();
        await tester.pumpAndSettle();

        final add = find.byKey(const ValueKey('timeline-add'));
        await tester.scrollUntilVisible(
          add,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(add);
        await look('new');
        desk.editor.undo();
        await tester.pumpWidget(const SizedBox());

        final filtered = storyDesk(tangledEditor());
        await tester.pumpWidget(page(filtered, brightness));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Nach Figur'));
        await look('pick');
        await tester.tap(find.text('PAUL').last);
        await look('figure');
        await tester.pumpWidget(const SizedBox());

        final empty = storyDesk(MemoryEditor(readPlay(busPlay), isDraft: true));
        await tester.pumpWidget(page(empty, brightness));
        await look('empty');
        await tester.tap(find.text('6 Szenen übernehmen'));
        await look('adopted');
        await tester.pumpWidget(const SizedBox());
      });
    }
  });

  group('the time of a scene', () {
    for (final (setting, time) in [
      ('Vereinsheim, Dienstagabend', 'Dienstagabend'),
      ('Haltestelle, kurz vor Mitternacht', 'Kurz vor Mitternacht'),
      ('Am See, früher Morgen', 'Früher Morgen'),
      ('Samstag, 18 Uhr, im Bus', 'Samstag, 18 Uhr'),
      ('INNEN – KÜCHE – NACHT', 'NACHT'),
      ('Dachboden (am nächsten Morgen)', 'Am nächsten Morgen'),
      ('Paris, 24. Dezember 1912', '24. Dezember 1912'),
      ('1912', '1912'),
      ('', ''),
      ('Küche', ''),
      ('Zimmer 12', ''),
      ('Im Wintergarten', ''),
      ('Café Morgen', ''),
      ('Im Bundestag, vor dem Haus', ''),
      // Place and time in one: nobody can tell them apart for sure.
      ('Abend im Vereinsheim', ''),
    ]) {
      test('„$setting“ is „$time“', () => expect(timeIn(setting), time));
    }
  });

  group('beside the order of the scenes', () {
    /// Events that show [scenes] of the bus play, in this order.
    Map<String, List<String>> factsOf(List<String> scenes) {
      final editor = MemoryEditor(readPlay(busPlay), isDraft: true);
      var order = '';
      for (final (i, scene) in scenes.indexed) {
        editor.addCard(
          CardKind.event,
          id: '$i-$scene',
          fields: {'scene': scene, 'order': order = rankBetween(order, '')},
        );
      }
      return {
        for (final row in Timeline.of(editor.story).rows())
          if (row.facts.isNotEmpty) row.event.id: row.facts,
      };
    }

    test('nothing is said while both are the same', () {
      expect(factsOf(['s1', 's2', 's2', '', 's4', 's5']), isEmpty);
    });

    test('a scene that shows the past looks back', () {
      expect(factsOf(['s4', 's1', 's2', 's3', 's5']), {
        '0-s4': ['Rückblende: im Stück erst nach Szene 3 zu sehen'],
      });
      // Of two that are swapped, the first one played is the present.
      expect(factsOf(['s2', 's1']), {
        '0-s2': ['Rückblende: im Stück erst nach Szene 1 zu sehen'],
      });
    });

    test('a scene that shows the end first looks ahead', () {
      expect(factsOf(['s2', 's3', 's4', 's1']), {
        '3-s1': ['Vorgriff: im Stück schon vor Szene 2 zu sehen'],
      });
    });

    test('a scene that is put aside counts for nothing', () {
      expect(factsOf(['s7', 's1', 's2']), {
        '0-s7': ['Die Szene liegt in der Ablage'],
      });
    });

    test('the curtain rises at the first scene, when there was a before', () {
      List<String> curtain(MemoryEditor editor) => [
        for (final row in Timeline.of(editor.story).rows())
          if (row.curtain) row.event.id,
      ];
      final editor = tangledEditor();
      expect(curtain(editor), ['zettel']);
      editor
        ..deleteCard('linie')
        ..deleteCard('schluessel');
      expect(curtain(editor), isEmpty);
    });
  });

  group('taking over scenes', () {
    test('fills in those without an event, as one step', () {
      final editor = storyEditor();
      expect(order(editor), ['linie', 'fahrt']);
      expect(editor.adoptScenes(), 5);
      expect(
        [for (final e in editor.story.events) '${e.scene}|${e['when']}'],
        [
          '|Vor 30 Jahren',
          's1|Dienstagabend',
          's2|Samstag, 18 Uhr',
          's3|Später Abend',
          's4|Kurz vor Mitternacht',
          's5|',
          's6|',
        ],
      );
      expect(editor.story.events[1].title, 'Der Aushang');
      expect(editor.adoptScenes(), 0);
      editor.undo();
      expect(order(editor), ['linie', 'fahrt']);
    });

    test('a look back is no measure for where a scene belongs', () {
      final editor = tangledEditor();
      expect(editor.adoptScenes(), 2);
      expect(
        [for (final e in editor.story.events) e.scene],
        // The fifth is a look back; the fourth still follows the third.
        ['', 's5', 's1', '', 's2', 's3', 's4', 's6', ''],
      );
    });

    test('works for sixty scenes at once', () {
      final editor = MemoryEditor(longPlay(700), isDraft: true)
        ..addEvent(title: 'Davor')
        ..addEvent(title: 'Danach');
      final scenes = [for (final s in editor.story.scenes) s.id];
      expect(scenes.length, greaterThan(50));
      editor.adoptScenes();
      expect([for (final e in editor.story.events) e.scene].skip(2), scenes);
    });
  });

  test('two events with the same place still take one between them', () {
    MemoryEditor twins() {
      final editor = MemoryEditor(emptySource(), isDraft: true);
      for (final (id, order) in [
        ('a', 'i'),
        ('b', 'i'),
        ('c', 'i'),
        ('d', 'j'),
      ]) {
        editor.addCard(CardKind.event, id: id, fields: {'order': order});
      }
      return editor;
    }

    final moved = twins()..placeEvent('d', after: 'a');
    expect(order(moved), ['a', 'd', 'b', 'c']);
    moved.undo();
    expect(order(moved), ['a', 'b', 'c', 'd']);
    final added = twins();
    final id = added.insertEvent(after: 'b');
    expect(order(added), ['a', 'b', id, 'c', 'd']);
    // Nothing happens where it already is.
    final still = twins(), changes = still.changes;
    expect(still.placeEvent('b', after: 'a'), isFalse);
    expect(still.changes, changes);
  });

  group('writing', () {
    testWidgets('an empty line invites, and Enter goes on', (tester) async {
      final editor = MemoryEditor(emptySource(), isDraft: true);
      await tester.pumpWidget(page(storyDesk(editor)));
      expect(find.textContaining('bevor der Vorhang aufgeht'), findsOneWidget);
      expect(find.textContaining('übernehmen'), findsNothing);
      await tester.tap(find.text('Ereignis anlegen'));
      await tester.pumpAndSettle();
      final first = order(editor).single;
      expect(hasCaret(tester, title(first)), isTrue);
      await tester.enterText(caretIn(title(first)), 'Der Deich bricht');
      expect(editor.card(first)!.title, 'Der Deich bricht');

      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      final second = order(editor).last;
      expect(order(editor), [first, second]);
      expect(hasCaret(tester, title(second)), isTrue);
      // Its time is on the way back.
      await tester.enterText(caretIn(time(second)), 'Am Morgen danach');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(editor.card(second)!['when'], 'Am Morgen danach');
      expect(hasCaret(tester, title(second)), isTrue);
      await tester.enterText(caretIn(title(second)), 'Alle zählen sich durch');

      // Enter on an empty one ends the list.
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(order(editor), hasLength(3));
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(order(editor), [first, second]);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('before, behind and in between', (tester) async {
      final editor = tangledEditor();
      await tester.pumpWidget(page(storyDesk(editor)));
      Future<void> menu(String id, String entry) async {
        final button = find.descendant(
          of: rowOf(id),
          matching: find.byType(MoreMenu),
        );
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
        await tester.tap(find.text(entry));
        await tester.pumpAndSettle();
      }

      await menu('linie', 'Ereignis davor anlegen');
      final first = order(editor).first;
      expect(order(editor)[1], 'linie');
      expect(hasCaret(tester, title(first)), isTrue);
      // Backspace takes an empty one away again.
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();
      expect(order(editor).first, 'linie');

      await menu('zettel', 'Ereignis dahinter anlegen');
      final between = order(editor)[3];
      expect(order(editor).sublist(2, 5), ['zettel', between, 'streit']);
      // Between two of one evening it is that evening.
      expect(editor.card(between)!['when'], 'Dienstagabend');

      await tester.tap(title('danach'));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(hasCaret(tester, title(order(editor).last)), isTrue);
      expect(order(editor)[order(editor).length - 2], 'danach');
      expect(editor.card(order(editor).last)!['when'], '');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('text, colour, figures and scene wait until the row is open', (
      tester,
    ) async {
      setDevice(tester, const Size(1000, 1400));
      final editor = tangledEditor(), opened = <String>[];
      await tester.pumpWidget(page(storyDesk(editor, opened: opened)));
      expect(find.text('Beschreiben'), findsNothing);
      expect(find.byType(ColorMenu), findsNothing);
      await tester.tap(title('danach'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Beschreiben'));
      await tester.pumpAndSettle();
      final text = find.byKey(const ValueKey('event-text-danach'));
      expect(hasCaret(tester, text), isTrue);
      await tester.enterText(caretIn(text), 'Paul trägt den Hut.');
      expect(editor.card('danach')!.text, 'Paul trägt den Hut.');

      await tester.tap(find.text('Figur'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('PAUL').last);
      await tester.pumpAndSettle();
      // Somebody else links to it as well.
      editor.link('danach', 'role:MARTA');
      await tester.tap(find.text('Fertig'));
      await tester.pumpAndSettle();
      expect(editor.card('danach')!.links, ['role:MARTA', 'role:PAUL']);
      editor.unlink('danach', 'role:MARTA');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Szene'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Der Schlüssel').last);
      await tester.pumpAndSettle();
      expect(editor.card('danach')!.scene, 's4');
      await tester.tap(find.text('Szene 4 – Der Schlüssel'));
      expect(opened, ['scene:s4']);
      await tester.tap(
        find.descendant(
          of: find.byWidgetPredicate(
            (w) => w is RefChip && w.place.ref == 'scene:s4',
          ),
          matching: find.byIcon(Icons.close_rounded),
        ),
      );
      await tester.pumpAndSettle();
      expect(editor.card('danach')!.scene, '');

      await tester.tap(find.byType(ColorMenu));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Blau'));
      await tester.pumpAndSettle();
      expect(editor.card('danach')!.color, 'blue');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('deleting takes one tap and can be undone', (tester) async {
      final editor = tangledEditor();
      await tester.pumpWidget(page(storyDesk(editor)));
      final before = order(editor);
      await tester.tap(
        find.descendant(of: rowOf('linie'), matching: find.byType(MoreMenu)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Löschen'));
      await tester.pumpAndSettle();
      expect(order(editor), isNot(contains('linie')));
      expect(rowOf('linie'), findsNothing);
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(order(editor), before);
      expect(rowOf('linie'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('scenes are counted before they are taken over', (
      tester,
    ) async {
      final editor = MemoryEditor(readPlay(busPlay), isDraft: true);
      await tester.pumpWidget(page(storyDesk(editor)));
      await tester.tap(find.text('6 Szenen übernehmen'));
      await tester.pumpAndSettle();
      expect(order(editor), hasLength(6));
      expect(find.text('6 Ereignisse angelegt'), findsOneWidget);
      expect(find.textContaining('übernehmen'), findsNothing);
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(order(editor), isEmpty);
      expect(find.text('6 Szenen übernehmen'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('times', () {
    testWidgets('stand once for all that share them', (tester) async {
      setDevice(tester, const Size(1000, 1400));
      final editor = tangledEditor();
      await tester.pumpWidget(page(storyDesk(editor)));
      expect(find.text('Dienstagabend'), findsOneWidget);
      expect(find.text('Samstag, 18 Uhr'), findsOneWidget);
      // The last one does not belong to Saturday: it asks.
      expect(find.text('Wann?'), findsOneWidget);

      await tester.tap(time('zettel'));
      await tester.pumpAndSettle();
      expect(find.text('Gilt für 2 Ereignisse'), findsOneWidget);
      await tester.enterText(caretIn(time('zettel')), 'Mittwoch');
      await tester.pumpAndSettle();
      expect(editor.card('zettel')!['when'], 'Mittwoch');
      expect(editor.card('streit')!['when'], 'Mittwoch');
      editor.undo();
      await tester.pumpAndSettle();
      expect(editor.card('streit')!['when'], 'Dienstagabend');
      expect(hasCaret(tester, time('zettel')), isTrue);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('may read like the one before while they are written', (
      tester,
    ) async {
      setDevice(tester, const Size(1000, 1400));
      final editor = tangledEditor()
        ..updateCard('zettel', {'when': 'Dienstag'});
      await tester.pumpWidget(page(storyDesk(editor)));
      await tester.tap(time('streit'));
      await tester.pumpAndSettle();
      for (final text in ['Diens', 'Dienstag', 'Dienstagnacht']) {
        await tester.enterText(caretIn(time('streit')), text);
        await tester.pumpAndSettle();
        expect(hasCaret(tester, time('streit')), isTrue, reason: text);
        expect(editor.card('streit')!['when'], text);
        expect(editor.card('zettel')!['when'], 'Dienstag');
      }
      // Left as it is, both become one.
      await tester.enterText(caretIn(time('streit')), 'Dienstag');
      await tester.tap(title('streit'));
      await tester.pumpAndSettle();
      expect(time('streit'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('one of a group gets its own, or that of the one before', (
      tester,
    ) async {
      setDevice(tester, const Size(1000, 1400));
      final editor = tangledEditor();
      await tester.pumpWidget(page(storyDesk(editor)));
      Future<void> menu(String id, String entry) async {
        await tester.tap(
          find.descendant(of: rowOf(id), matching: find.byType(MoreMenu)),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(entry));
        await tester.pumpAndSettle();
      }

      await menu('streit', 'Eigene Zeit geben');
      expect(hasCaret(tester, time('streit')), isTrue);
      await tester.enterText(caretIn(time('streit')), 'Eine Stunde später');
      expect(editor.card('zettel')!['when'], 'Dienstagabend');
      expect(editor.card('streit')!['when'], 'Eine Stunde später');
      await menu('danach', 'Gleiche Zeit wie davor');
      expect(editor.card('danach')!['when'], 'Samstag, 18 Uhr');
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('order', () {
    Future<void> alt(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
    }

    testWidgets('the keys move an event and keep the caret in it', (
      tester,
    ) async {
      final editor = tangledEditor();
      await tester.pumpWidget(page(storyDesk(editor)));
      final before = order(editor);
      await tester.tap(title('linie'));
      await tester.pump();
      for (var i = 1; i < before.length; i++) {
        await alt(tester, LogicalKeyboardKey.arrowDown);
        expect(order(editor).indexOf('linie'), i);
        expect(hasCaret(tester, title('linie')), isTrue);
      }
      // At the end it stays.
      final changes = editor.changes;
      await alt(tester, LogicalKeyboardKey.arrowDown);
      expect(editor.changes, changes);
      await alt(tester, LogicalKeyboardKey.arrowUp);
      expect(order(editor).indexOf('linie'), before.length - 2);
      expect(shown(tester), containsAllInOrder(['danach'].reversed));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the menu does the same, one place or any', (tester) async {
      setDevice(tester, const Size(1000, 1400));
      final editor = tangledEditor();
      await tester.pumpWidget(page(storyDesk(editor)));
      Future<void> open(String id) async {
        await tester.tap(
          find.descendant(of: rowOf(id), matching: find.byType(MoreMenu)),
        );
        await tester.pumpAndSettle();
      }

      await open('linie');
      // The first one has nowhere to go.
      await tester.tap(find.text('Eine Stelle nach vorn'));
      await tester.pumpAndSettle();
      expect(order(editor).first, 'linie');
      await tester.tap(find.text('Eine Stelle nach hinten'));
      await tester.pumpAndSettle();
      expect(order(editor).take(2), ['schluessel', 'linie']);

      await open('linie');
      await tester.tap(find.text('Verschieben …'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Niemand kommt vorbei').last);
      await tester.pumpAndSettle();
      expect(order(editor).sublist(4), ['warten', 'linie', 'danach']);
      await open('danach');
      await tester.tap(find.text('Verschieben …'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ganz an den Anfang'));
      await tester.pumpAndSettle();
      expect(order(editor).first, 'danach');
      editor.undo();
      expect(order(editor).last, 'danach');
      await tester.pumpWidget(const SizedBox());
    });

    Offset dotOf(WidgetTester tester, String id) =>
        tester.getCenter(find.byKey(ValueKey('event-dot-$id')));

    testWidgets(
      'with the mouse the dot takes it along at once',
      (tester) async {
        setDevice(tester, const Size(1000, 1400));
        final editor = tangledEditor();
        await tester.pumpWidget(page(storyDesk(editor)));
        final drag = await tester.startGesture(
          dotOf(tester, 'danach'),
          kind: PointerDeviceKind.mouse,
        );
        final target = tester.getRect(rowOf('streit'));
        await drag.moveBy(const Offset(0, -30));
        await tester.pump();
        await drag.moveTo(target.topCenter + const Offset(0, 6));
        await tester.pump();
        await drag.up();
        await tester.pumpAndSettle();
        expect(order(editor).sublist(2, 5), ['zettel', 'danach', 'streit']);
        editor.undo();
        expect(order(editor).last, 'danach');
        await tester.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    testWidgets('a finger scrolls there, and drags after a moment', (
      tester,
    ) async {
      setDevice(tester, const Size(390, 700));
      final editor = tangledEditor();
      await tester.pumpWidget(page(storyDesk(editor)));
      final before = order(editor);
      final top = tester.getTopLeft(rowOf('schluessel')).dy;
      await tester.dragFrom(dotOf(tester, 'schluessel'), const Offset(0, -60));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(rowOf('schluessel')).dy, lessThan(top));
      expect(order(editor), before);

      final drag = await tester.startGesture(dotOf(tester, 'schluessel'));
      await tester.pump(const Duration(milliseconds: 300));
      final target = tester.getRect(rowOf('zettel'));
      await drag.moveTo(target.bottomCenter - const Offset(0, 6));
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      expect(order(editor).take(3), ['linie', 'zettel', 'schluessel']);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets(
      'at the edge the page goes along, however far',
      (tester) async {
        setDevice(tester, const Size(1000, 600));
        final editor = longEditor(60);
        await tester.pumpWidget(page(storyDesk(editor)));
        final drag = await tester.startGesture(
          dotOf(tester, 'e1'),
          kind: PointerDeviceKind.mouse,
        );
        await drag.moveBy(const Offset(0, 30));
        await tester.pump();
        await drag.moveTo(const Offset(600, 595));
        // Long enough that its own row is far out of sight.
        for (var i = 0; i < 400 && rowOf('e40').evaluate().isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(rowOf('e40'), findsOneWidget);
        await drag.moveTo(const Offset(600, 300));
        await tester.pump();
        await tester.pump();
        await drag.up();
        await tester.pumpAndSettle();
        expect(order(editor).indexOf('e1'), greaterThan(20));
        expect(
          tester
              .widgetList<Opacity>(
                find.descendant(
                  of: find.byType(EventRow),
                  matching: find.byType(Opacity),
                ),
              )
              .every((o) => o.opacity == 1),
          isTrue,
        );
        await tester.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    testWidgets('dropped outside of the page it stays', (tester) async {
      setDevice(tester, const Size(1000, 1400));
      final editor = tangledEditor(), before = order(editor);
      await tester.pumpWidget(
        stageApp(
          Scaffold(
            body: Padding(
              padding: const EdgeInsets.only(top: 200),
              child: TimelineView(story: storyDesk(editor)),
            ),
          ),
        ),
      );
      final drag = await tester.startGesture(dotOf(tester, 'warten'));
      await tester.pump(const Duration(milliseconds: 300));
      await drag.moveTo(const Offset(500, 100));
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      expect(order(editor), before);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('dropped at the end it is the last', (tester) async {
      setDevice(tester, const Size(1000, 1400));
      final editor = tangledEditor();
      await tester.pumpWidget(page(storyDesk(editor)));
      final drag = await tester.startGesture(dotOf(tester, 'linie'));
      await tester.pump(const Duration(milliseconds: 300));
      await drag.moveTo(
        tester.getCenter(find.byKey(const ValueKey('timeline-add'))),
      );
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      expect(order(editor).last, 'linie');
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('of one character', () {
    Future<void> filter(WidgetTester tester, String name) async {
      await tester.tap(find.text('Nach Figur'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name).last);
      await tester.pumpAndSettle();
    }

    testWidgets('only what they have part in is shown', (tester) async {
      setDevice(tester, const Size(1000, 1400));
      final editor = tangledEditor();
      await tester.pumpWidget(page(storyDesk(editor)));
      await filter(tester, 'PAUL');
      // Named in one, speaking in the scenes of the others.
      expect(shown(tester), ['zettel', 'streit', 'fahrt', 'warten']);
      expect(find.text('4 Ereignisse mit PAUL'), findsOneWidget);
      expect(find.text('PAUL kommt in der Szene zu Wort'), findsNWidgets(3));
      await tester.tap(find.byTooltip('Alle Ereignisse zeigen'));
      await tester.pumpAndSettle();
      expect(shown(tester), hasLength(7));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('moving past one goes past all that is hidden before it', (
      tester,
    ) async {
      setDevice(tester, const Size(1000, 1400));
      final editor = tangledEditor();
      await tester.pumpWidget(page(storyDesk(editor)));
      await filter(tester, 'KIND');
      expect(shown(tester), ['schluessel', 'warten']);
      await tester.tap(title('schluessel'));
      await tester.pump();
      Future<void> alt(LogicalKeyboardKey key) async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(key);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pumpAndSettle();
      }

      await alt(LogicalKeyboardKey.arrowDown);
      expect(shown(tester), ['warten', 'schluessel']);
      expect(order(editor), [
        'linie',
        'zettel',
        'streit',
        'fahrt',
        'warten',
        'schluessel',
        'danach',
      ]);
      // Back it stands right before what it was behind, not where it began:
      // what lies between is not in sight.
      await alt(LogicalKeyboardKey.arrowUp);
      expect(shown(tester), ['schluessel', 'warten']);
      expect(order(editor).sublist(3, 6), ['fahrt', 'schluessel', 'warten']);
      expect(hasCaret(tester, title('schluessel')), isTrue);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a time is changed for those that are hidden, too', (
      tester,
    ) async {
      setDevice(tester, const Size(1000, 1400));
      final editor = tangledEditor()
        ..updateCard('streit', {
          'links': ['role:FRAU KRÖGER'],
        })
        ..addCard(
          CardKind.event,
          id: 'spaet',
          fields: {
            'title': 'Marta findet keinen Schlaf',
            'when': 'Dienstagabend',
            'links': ['role:MARTA'],
            'order': 'ix',
          },
        );
      await tester.pumpWidget(page(storyDesk(editor)));
      await filter(tester, 'MARTA');
      expect(shown(tester).take(2), ['zettel', 'spaet']);
      await tester.tap(time('zettel'));
      await tester.pumpAndSettle();
      expect(find.text('Gilt für 3 Ereignisse'), findsOneWidget);
      await tester.enterText(caretIn(time('zettel')), 'Mittwoch');
      expect(
        [
          for (final id in ['zettel', 'streit', 'spaet'])
            editor.card(id)!['when'],
        ],
        ['Mittwoch', 'Mittwoch', 'Mittwoch'],
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('what is added has to do with them', (tester) async {
      setDevice(tester, const Size(1000, 1400));
      final editor = tangledEditor()
        ..addFigure('Der Lehrling', fields: {'order': 'x'});
      await tester.pumpWidget(page(storyDesk(editor)));
      await filter(tester, 'Der Lehrling');
      expect(shown(tester), isEmpty);
      expect(find.textContaining('kommt hier noch nicht vor'), findsOneWidget);
      await tester.tap(find.text('Ereignis mit Der Lehrling anlegen'));
      await tester.pumpAndSettle();
      final id = shown(tester).single;
      expect(editor.card(id)!.links.single, startsWith('card:'));
      await tester.enterText(caretIn(title(id)), 'Er findet den Fahrplan');
      await tester.pumpAndSettle();
      expect(hasCaret(tester, title(id)), isTrue);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('called from another page', () {
    Color? groundOf(WidgetTester tester, String id) =>
        (tester
                    .widget<AnimatedContainer>(
                      find.descendant(
                        of: rowOf(id),
                        matching: find.byType(AnimatedContainer),
                      ),
                    )
                    .decoration
                as BoxDecoration?)
            ?.color;

    testWidgets('scrolls to it from anywhere and lets it stand out', (
      tester,
    ) async {
      setDevice(tester, const Size(390, 844));
      final desk = storyDesk(longEditor(200));
      await tester.pumpWidget(page(desk));
      for (final id in ['e180', 'e3', 'e199', 'e90', 'e90', 'e0']) {
        expect(desk.open('card:$id'), isTrue);
        await tester.pump();
        await tester.pumpAndSettle();
        final row = tester.getRect(rowOf(id));
        expect(row.top, greaterThanOrEqualTo(-1), reason: id);
        expect(row.bottom, lessThanOrEqualTo(845), reason: id);
        expect(groundOf(tester, id)!.a, greaterThan(0));
        expect(find.byType(EventRow).evaluate().length, lessThan(30));
        // Gone after a while, and the same link works again.
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
        expect(groundOf(tester, id)!.a, 0);
      }
      // All of it can still be reached.
      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, 4000),
        8000,
      );
      await tester.pumpAndSettle();
      expect(find.text('200 Ereignisse'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a filter gives way', (tester) async {
      final desk = storyDesk(tangledEditor());
      await tester.pumpWidget(page(desk));
      await tester.tap(find.text('Nach Figur'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('BUSFAHRER').last);
      await tester.pumpAndSettle();
      expect(rowOf('streit'), findsNothing);
      desk.event.value = 'streit';
      await tester.pump();
      await tester.pumpAndSettle();
      expect(rowOf('streit'), findsOneWidget);
      expect(find.text('7 Ereignisse'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('waits until the page is in front; what is gone is no loss', (
      tester,
    ) async {
      final desk = storyDesk(longEditor(80));
      Widget at({required bool front}) => stageApp(
        Scaffold(
          body: TickerMode(
            enabled: front,
            child: Offstage(
              offstage: !front,
              child: TimelineView(story: desk),
            ),
          ),
        ),
      );
      await tester.pumpWidget(at(front: false));
      desk.event.value = 'e70';
      await tester.pumpAndSettle();
      expect(rowOf('e70'), findsNothing);
      await tester.pumpWidget(at(front: true));
      await tester.pumpAndSettle();
      expect(rowOf('e70'), findsOneWidget);
      desk.event.value = 'gibt-es-nicht';
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(rowOf('e70'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('comes back to where one was', (tester) async {
    setDevice(tester, const Size(390, 844));
    final desk = storyDesk(longEditor(120));
    await tester.pumpWidget(page(desk));
    await tester.tap(find.text('Nach Figur'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('MARTA').last);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -2300));
    await tester.pumpAndSettle();
    final before = shown(tester);
    final top = tester.getTopLeft(rowOf(before[5])).dy;
    await tester.pumpWidget(stageApp(const Scaffold()));
    await tester.pumpWidget(page(desk));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(rowOf(before[5])).dy, moreOrLessEquals(top));
    await tester.pumpWidget(const SizedBox());
  });

  group('others write as well', () {
    testWidgets('the caret stays where it is', (tester) async {
      final editor = tangledEditor();
      await tester.pumpWidget(page(storyDesk(editor)));
      await tester.tap(title('schluessel'));
      await tester.pumpAndSettle();
      EditableText field(Finder at) => tester.widget<EditableText>(caretIn(at));
      field(title('schluessel')).controller.selection =
          const TextSelection.collapsed(offset: 4);
      editor.updateCard('schluessel', {'title': 'Der Schlüssel wechselt'});
      await tester.pump();
      expect(field(title('schluessel')).controller.text, contains('wechselt'));
      expect(field(title('schluessel')).controller.selection.baseOffset, 4);
      expect(hasCaret(tester, title('schluessel')), isTrue);

      // Another event before it, a move and a new time.
      editor
        ..insertEvent()
        ..placeEvent('danach', before: 'schluessel')
        ..updateCard('schluessel', {'when': 'Im selben Jahr'});
      await tester.pumpAndSettle();
      expect(hasCaret(tester, title('schluessel')), isTrue);
      expect(field(title('schluessel')).controller.selection.baseOffset, 4);
      expect(find.text('Im selben Jahr'), findsOneWidget);

      // One of the group gets another time while that is written.
      await tester.ensureVisible(time('zettel'));
      await tester.pumpAndSettle();
      await tester.tap(time('zettel'));
      await tester.pumpAndSettle();
      editor.updateCard('streit', {'when': 'Donnerstag'});
      await tester.pumpAndSettle();
      expect(hasCaret(tester, time('zettel')), isTrue);
      await tester.enterText(caretIn(time('zettel')), 'Mittwoch');
      expect(editor.card('streit')!['when'], 'Donnerstag');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('an event that goes takes nothing else with it', (
      tester,
    ) async {
      final editor = tangledEditor();
      await tester.pumpWidget(page(storyDesk(editor)));
      await tester.tap(time('linie'));
      await tester.pumpAndSettle();
      editor.deleteCard('linie');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(shown(tester).first, 'schluessel');
      for (final id in order(editor)) {
        editor.deleteCard(id);
      }
      await tester.pumpAndSettle();
      expect(find.text('Ereignis anlegen'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('of many events only those in sight are built, and a key builds '
      'one', (tester) async {
    setDevice(tester, const Size(1440, 900));
    final editor = longEditor(200);
    await tester.pumpWidget(page(storyDesk(editor)));
    await tester.pumpAndSettle();
    expect(find.byType(EventRow).evaluate().length, lessThan(25));
    await tester.tap(title('e4'));
    await tester.pumpAndSettle();
    var built = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget is EventRow) built++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    await tester.enterText(caretIn(title('e4')), 'Ein anderer Titel');
    await tester.pump();
    debugOnRebuildDirtyWidget = null;
    expect(editor.card('e4')!.title, 'Ein anderer Titel');
    expect(built, 1);
    await tester.pumpWidget(const SizedBox());
  });

  for (final brightness in Brightness.values) {
    testWidgets('can be read and pressed in ${brightness.name} mode', (
      tester,
    ) async {
      setDevice(tester, const Size(390, 1800));
      await tester.pumpWidget(page(storyDesk(tangledEditor()), brightness));
      await tester.tap(title('zettel'));
      await tester.pumpAndSettle();
      expect(await pageProblems(tester), isEmpty);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        page(
          storyDesk(MemoryEditor(readPlay(busPlay), isDraft: true)),
          brightness,
        ),
      );
      await tester.pumpAndSettle();
      expect(await pageProblems(tester), isEmpty);
      await tester.pumpWidget(const SizedBox());
    });
  }
}

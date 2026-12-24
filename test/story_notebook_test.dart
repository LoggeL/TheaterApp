import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/script_ops.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/ui/story/kit/kit.dart';
import 'package:theater_app/features/script_editor/ui/story/notebook/notebook_view.dart';
import 'package:theater_app/features/script_editor/ui/story/notebook/page_row.dart';

import 'page_quality.dart';
import 'probentag_fixture.dart' show brokenWords;
import 'story_fixture.dart';

/// The story of the bus with a notebook that has been written in for a while.
MemoryEditor fullEditor() {
  final editor = storyEditor();
  void page(String id, String order, Map<String, Object?> fields) => editor
      .addCard(CardKind.page, id: id, fields: {'order': order, ...fields});
  page('nacht', 'a', {
    'text':
        'Was, wenn der Bus gar nicht kaputt ist, sondern der Fahrer nicht '
        'mehr will?\nDann wäre die Panne eine Entscheidung.',
    'color': 'blue',
  });
  page('regen', 'b', {
    'title': 'Regen',
    'text': 'Er hört erst auf, als niemand mehr darüber redet.',
  });
  page('packen', 'c', {
    'title': 'Vor der Leseprobe',
    'state': 'task',
    'text':
        '- [x] Fahrplan von früher suchen\n- [ ] Lied für den Schluss '
        'fragen\n- [ ] Zwei Fassungen vom Ende ausdrucken\n\nDas Lied sollte '
        'jeder mitsummen können, ohne es zu kennen.',
    'links': ['role:MARTA', 'card:paar'],
  });
  page('koffer', 'd', {
    'title': 'Wem gehört der Koffer?',
    'state': 'question',
    'done': true,
    'text': 'Dem Kind.',
    'folder': 'Ideen',
  });
  page('satz', 'e', {
    'text': '„Wir warten nicht. Wir sind nur noch nicht weg.“',
    'folder': 'Dialogschnipsel',
    'color': 'amber',
  });
  page('alt', 'f', {
    'title': 'Alles nur geträumt',
    'text': 'Nein.',
    'folder': 'Verworfen',
  });
  editor
    ..addNote(
      on: NoteTarget.scene,
      target: 's3',
      text: 'Hier fehlt noch, warum niemand telefoniert.',
    )
    ..addNote(on: NoteTarget.role, target: 'PAUL', text: 'Paul ist zu nett.');
  return editor;
}

/// 60 scenes with a note each, 40 figures, 300 steps and that many [pages].
MemoryEditor bigEditor(int pages) => MemoryEditor(
  ScriptSource(
    productionId: 'lang',
    roles: [
      for (var i = 1; i <= 40; i++) SourceRole(id: 'r$i', name: 'ROLLE $i'),
    ],
    scenes: [
      for (var i = 1; i <= 60; i++)
        SourceScene(id: 's$i', number: '$i', title: 'Szene am Hang $i'),
    ],
    blocks: [
      for (var i = 0; i < 1600; i++)
        SourceBlock(
          id: 'b$i',
          sceneId: 's${i * 60 ~/ 1600 + 1}',
          kind: BlockKind.dialogue,
          roles: ['r${i % 40 + 1}'],
          text: 'Satz $i, der ungefähr so lang ist wie ein Satz im Stück.',
        ),
    ],
    cards: [
      StoryCard.of(CardKind.strand, id: 'st', fields: {'title': 'Strang'}),
      for (var i = 0; i < 300; i++)
        StoryCard.of(
          CardKind.beat,
          id: 'schritt$i',
          fields: {
            'title': 'Schritt $i',
            'strand': 'st',
            'scene': 's${i % 60 + 1}',
            'order': 'a${i + 100}',
          },
        ),
      for (var i = 0; i < pages; i++)
        StoryCard.of(
          CardKind.page,
          id: 'p$i',
          fields: {
            'title': i.isEven ? 'Einfall Nummer $i' : '',
            'text': 'Ein Satz über den Regen und die Nacht. ' * 6,
            'folder': i % 3 == 0 ? 'Ideen' : '',
            'state': i % 10 == 0 ? 'task' : '',
            'order': 'k${i.toString().padLeft(5, '0')}k',
          },
        ),
    ],
    notes: [
      for (var i = 1; i <= 60; i++)
        SourceNote(
          id: 'n$i',
          on: NoteTarget.scene,
          target: 's$i',
          text: 'Hier fehlt noch etwas, Nummer $i.',
        ),
    ],
  ),
);

/// Without a single page.
MemoryEditor bareEditor() {
  final editor = MemoryEditor(storyEditor().source.played);
  for (final card in [...editor.source.cards]) {
    editor.deleteCard(card.id);
  }
  return editor;
}

const wide = Size(1200, 1400), phone = Size(390, 844);

Finder _field(String focus) => find.byWidgetPredicate(
  (widget) => widget is EditableText && widget.focusNode.debugLabel == focus,
);
final title = _field('page title'), text = _field('page text');
final search = _field('notebook search');

TextEditingController _of(WidgetTester tester, Finder field) =>
    tester.widget<EditableText>(field).controller;
bool hasCaret(WidgetTester tester, Finder field) =>
    tester.widget<EditableText>(field).focusNode.hasFocus;

/// Everything the story says, to compare before and after.
String cardsOf(MemoryEditor editor) => jsonEncode([
  for (final card in [
    ...editor.source.cards,
  ]..sort((a, b) => a.id.compareTo(b.id)))
    {...card.toJson()}..remove('rev'),
]);

List<StoryCard> pagesOf(MemoryEditor editor) => editor.story.pages;

/// The rows from top to bottom, by page.
List<String> rowsOf(WidgetTester tester) {
  final rows = find.byType(PageRow).evaluate().toList()
    ..sort(
      (a, b) => (a.renderObject! as RenderBox)
          .localToGlobal(Offset.zero)
          .dy
          .compareTo(
            (b.renderObject! as RenderBox).localToGlobal(Offset.zero).dy,
          ),
    );
  return [for (final row in rows) (row.widget as PageRow).page.id];
}

Finder row(String id) => find.byWidgetPredicate(
  (widget) => widget is PageRow && widget.page.id == id,
);

Future<void> press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  LogicalKeyboardKey? hold,
}) async {
  if (hold != null) await tester.sendKeyDownEvent(hold);
  await tester.sendKeyEvent(key);
  if (hold != null) await tester.sendKeyUpEvent(hold);
  await tester.pumpAndSettle();
}

/// Opens the menu of a row and takes one of its actions.
Future<void> choose(WidgetTester tester, String id, String action) async {
  await tester.tap(
    find.descendant(of: row(id), matching: find.byType(MoreMenu)),
    warnIfMissed: false,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text(action).last);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadStoryFonts);

  Widget view(StoryDesk desk, [Brightness brightness = Brightness.light]) =>
      stageApp(
        Scaffold(body: NotebookView(story: desk)),
        brightness: brightness,
      );

  group('looks', () {
    for (final (name, size, scale, brightness) in [
      ('wide-light', const Size(1440, 900), 1.0, Brightness.light),
      ('wide-dark', const Size(1440, 900), 1.0, Brightness.dark),
      ('tablet-light', const Size(820, 1180), 1.0, Brightness.light),
      ('phone-light', const Size(390, 844), 1.0, Brightness.light),
      ('phone-dark', const Size(390, 844), 1.0, Brightness.dark),
      ('small-large', const Size(320, 640), 2.0, Brightness.light),
      ('small-large-dark', const Size(320, 640), 2.0, Brightness.dark),
      ('across-light', const Size(844, 390), 1.0, Brightness.light),
      ('window-light', const Size(1024, 700), 1.3, Brightness.light),
    ]) {
      testWidgets(name, (tester) async {
        setDevice(tester, size, textScale: scale);
        if (size.width > 1000) {
          debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        }
        final desk = storyDesk(fullEditor());
        await tester.pumpWidget(view(desk, brightness));
        await tester.pumpAndSettle();
        await shoot(tester, '$name-1-list');
        expect(tester.takeException(), isNull);
        expect(brokenWords(tester), isEmpty);
        desk.page.value = 'packen';
        await tester.pumpAndSettle();
        await shoot(tester, '$name-2-page');
        expect(tester.takeException(), isNull);
        expect(brokenWords(tester), isEmpty);
        desk.page.value = null;
        await tester.pumpAndSettle();
        await tester.enterText(search, 'nicht');
        await tester.pumpAndSettle();
        await shoot(tester, '$name-4-search');
        expect(tester.takeException(), isNull);
        expect(brokenWords(tester), isEmpty);
        await tester.enterText(search, '');
        await tester.pumpAndSettle();
        if (size.width > 400) {
          await press(
            tester,
            LogicalKeyboardKey.enter,
            hold: LogicalKeyboardKey.controlLeft,
          );
        } else {
          await tester.tap(find.byTooltip(RegExp('^Neue Notiz')));
          await tester.pumpAndSettle();
        }
        await shoot(tester, '$name-5-new');
        expect(tester.takeException(), isNull);
        expect(brokenWords(tester), isEmpty);
        await tester.pumpWidget(const SizedBox());

        final empty = storyDesk(bareEditor());
        await tester.pumpWidget(view(empty, brightness));
        await tester.pumpAndSettle();
        await shoot(tester, '$name-3-empty');
        expect(tester.takeException(), isNull);
        expect(brokenWords(tester), isEmpty);
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      });
    }
  });

  Future<StoryDesk> show(
    WidgetTester tester,
    MemoryEditor editor, {
    Size size = wide,
    double scale = 1,
    List<String>? opened,
  }) async {
    // Desktop: rows show their tools only when they are of use.
    if (size == wide) {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    }
    setDevice(tester, size, textScale: scale);
    final desk = storyDesk(editor, opened: opened);
    await tester.pumpWidget(view(desk));
    await tester.pumpAndSettle();
    return desk;
  }

  /// A test that puts the platform back before the binding looks.
  void check(String name, Future<void> Function(WidgetTester tester) body) =>
      testWidgets(name, (tester) async {
        try {
          await body(tester);
          await tester.pumpWidget(const SizedBox());
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });

  group('a new page', () {
    check('is begun by its button with the caret in the text', (tester) async {
      final editor = fullEditor(), before = pagesOf(editor).length;
      final desk = await show(tester, editor);
      await tester.tap(find.byTooltip('Neue Notiz (Strg+Enter)'));
      await tester.pumpAndSettle();
      expect(hasCaret(tester, text), isTrue);
      expect(pagesOf(editor), hasLength(before), reason: 'nothing on it yet');

      await tester.enterText(text, 'Der Kaffee ist alle.');
      await tester.pumpAndSettle();
      expect(pagesOf(editor), hasLength(before + 1));
      final page = editor.card(desk.page.value!)!;
      expect(page.text, 'Der Kaffee ist alle.');
      expect(rowsOf(tester)[1], page.id, reason: 'on top of the shelf');
      expect(hasCaret(tester, text), isTrue);

      await tester.enterText(title, 'Kaffee');
      expect(editor.card(page.id)!.title, 'Kaffee');
      await tester.pumpAndSettle();

      // Undone to the end one is still on it and can go on.
      editor
        ..undo()
        ..undo();
      await tester.pumpAndSettle();
      expect(editor.card(page.id), isNull);
      expect(_of(tester, text).text, isEmpty);
      await tester.enterText(text, 'Der Tee auch.');
      await tester.pumpAndSettle();
      expect(editor.card(page.id)!.text, 'Der Tee auch.');
      expect(pagesOf(editor), hasLength(before + 1));
    });

    check('is begun by a key, on a phone as well', (tester) async {
      final desk = await show(tester, fullEditor());
      await press(
        tester,
        LogicalKeyboardKey.enter,
        hold: LogicalKeyboardKey.controlLeft,
      );
      final first = desk.page.value;
      expect(hasCaret(tester, text), isTrue);
      expect(_of(tester, text).text, isEmpty);
      // From within a text, too, but nobody needs two empty ones.
      await press(
        tester,
        LogicalKeyboardKey.enter,
        hold: LogicalKeyboardKey.controlLeft,
      );
      expect(desk.page.value, first);
      await tester.pumpWidget(const SizedBox());

      final editor = fullEditor();
      final small = await show(tester, editor, size: phone);
      await tester.tap(find.byTooltip(RegExp('^Neue Notiz')));
      await tester.pumpAndSettle();
      expect(hasCaret(tester, text), isTrue);
      await tester.enterText(text, 'Vom Handy');
      expect(editor.card(small.page.value!)!.text, 'Vom Handy');
      await tester.tap(find.byType(BackButton).hitTestable());
      await tester.pumpAndSettle();
      expect(small.page.value, isNull);
      expect(find.text('Vom Handy'), findsOneWidget);
    });

    check('leaves nothing behind when nobody wrote on it', (tester) async {
      final editor = fullEditor(), before = cardsOf(editor);
      final desk = await show(tester, editor);
      while (editor.canUndo) {
        editor.undo();
      }
      while (editor.canRedo) {
        editor.redo();
      }
      expect(cardsOf(editor), before);
      final changes = editor.changes;
      await tester.tap(find.byTooltip('Neue Notiz (Strg+Enter)'));
      await tester.pumpAndSettle();
      expect(find.text('Leere Notiz'), findsOneWidget);
      await tester.tap(row('regen'));
      await tester.pumpAndSettle();
      expect(desk.page.value, 'regen');
      expect(find.text('Leere Notiz'), findsNothing);
      expect(editor.changes, changes);
      expect(editor.canRedo, isFalse);
    });

    check('goes by itself once it was emptied and left', (tester) async {
      final editor = fullEditor();
      final desk = await show(tester, editor);
      desk.page.value = 'alt';
      await tester.pumpAndSettle();
      await tester.enterText(title, '');
      await tester.enterText(text, ' ');
      await tester.pumpAndSettle();
      expect(editor.card('alt'), isNotNull, reason: 'one is still on it');
      desk.page.value = 'regen';
      await tester.pumpAndSettle();
      expect(editor.card('alt'), isNull);
      expect(desk.page.value, 'regen');
      editor.undo();
      await tester.pumpAndSettle();
      expect(editor.card('alt'), isNotNull);
    });

    check('of the questions is a question', (tester) async {
      final editor = fullEditor();
      final desk = await show(tester, editor);
      await tester.tap(find.textContaining('Offene Fragen'));
      await tester.pumpAndSettle();
      expect(rowsOf(tester), ['frage'], reason: 'what is done is folded');
      await tester.tap(find.byTooltip('Neue Frage (Strg+Enter)'));
      await tester.pumpAndSettle();
      await tester.enterText(title, 'Wer hat den Schlüssel?');
      await tester.pumpAndSettle();
      expect(editor.card(desk.page.value!)!.state, 'question');
      expect(rowsOf(tester), hasLength(2));
    });

    check('is the one thing an empty notebook offers', (tester) async {
      for (final size in [wide, phone]) {
        final editor = bareEditor();
        await show(tester, editor, size: size);
        expect(find.byType(StoryEmpty), findsOneWidget);
        expect(search, findsNothing);
        await tester.tap(find.text('Erste Notiz schreiben'));
        await tester.pumpAndSettle();
        expect(hasCaret(tester, text), isTrue);
        await tester.enterText(text, 'Los geht es.');
        await tester.pumpAndSettle();
        expect(pagesOf(editor).single.text, 'Los geht es.');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('writing', () {
    check('is undone with the keys of the script', (tester) async {
      final editor = fullEditor();
      final desk = await show(tester, editor);
      desk.page.value = 'regen';
      await tester.pumpAndSettle();
      final before = editor.card('regen')!.text;
      await tester.enterText(text, 'Es regnet nicht mehr.');
      await tester.pumpAndSettle();
      expect(editor.card('regen')!.text, 'Es regnet nicht mehr.');
      await press(
        tester,
        LogicalKeyboardKey.keyZ,
        hold: LogicalKeyboardKey.controlLeft,
      );
      expect(editor.card('regen')!.text, before);
      expect(_of(tester, text).text, before);
      expect(hasCaret(tester, text), isTrue);
    });

    check('goes on while somebody else changes the page', (tester) async {
      final editor = fullEditor();
      final desk = await show(tester, editor);
      desk.page.value = 'regen';
      await tester.pumpAndSettle();
      const was = 'Er hört erst auf, als niemand mehr darüber redet.';
      await tester.showKeyboard(text);
      final caret = was.indexOf('niemand');
      _of(tester, text).selection = TextSelection.collapsed(offset: caret);
      await tester.pumpAndSettle();
      void theirs(Map<String, Object?> set) =>
          editor.remote(UpdateOp(EntryType.card, 'regen', set: set));

      // In front of the caret: it stays before the same word.
      theirs({'text': 'Ganz sicher: $was'});
      await tester.pumpAndSettle();
      expect(_of(tester, text).text, 'Ganz sicher: $was');
      expect(
        _of(tester, text).selection,
        TextSelection.collapsed(offset: caret + 'Ganz sicher: '.length),
      );
      expect(hasCaret(tester, text), isTrue);

      // Behind it, and other fields: nothing moves.
      theirs({'text': 'Ganz sicher: $was Oder?', 'folder': 'Ideen'});
      await tester.pumpAndSettle();
      expect(
        _of(tester, text).selection.extentOffset,
        caret + 'Ganz sicher: '.length,
      );
      expect(hasCaret(tester, text), isTrue);

      // Deleted: the page goes, quietly.
      editor.remote(const CardDelete('regen'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(text, findsOneWidget, reason: 'another page is shown');
    });

    check('goes on with a list', (tester) async {
      final editor = fullEditor();
      final desk = await show(tester, editor);
      desk.page.value = 'alt';
      await tester.pumpAndSettle();
      await tester.showKeyboard(text);
      Future<void> type(String letters) async {
        for (final letter in letters.split('')) {
          final now = _of(tester, text).value;
          tester.testTextInput.updateEditingValue(
            TextEditingValue(
              text: now.text.replaceRange(
                now.selection.start,
                now.selection.end,
                letter,
              ),
              selection: TextSelection.collapsed(
                offset: now.selection.start + 1,
              ),
            ),
          );
          await tester.pump();
        }
      }

      await tester.enterText(text, '');
      await type('- eins\nzwei\n\n');
      expect(editor.card('alt')!.text, '- eins\n- zwei\n');
      await type('[] drei\nvier');
      expect(editor.card('alt')!.text, '- eins\n- zwei\n[ ] drei\n[ ] vier');
      await tester.enterText(text, '');
      await type('1. eins\nzwei');
      expect(editor.card('alt')!.text, '1. eins\n2. zwei');
    });

    check('ticks a box without taking the caret', (tester) async {
      final editor = fullEditor();
      final desk = await show(tester, editor);
      desk.page.value = 'packen';
      await tester.pumpAndSettle();
      final top = tester.getTopLeft(text);
      // The second line; its box stands behind the dash.
      final line = tester.getSize(text).height / 5;
      await tester.tapAt(top + Offset(18, line * 1.5));
      await tester.pumpAndSettle();
      expect(
        editor.card('packen')!.text.split('\n')[1],
        '- [x] Lied für den Schluss fragen',
      );
      expect(hasCaret(tester, text), isFalse);
      editor.undo();
      await tester.pumpAndSettle();
      expect(
        editor.card('packen')!.text.split('\n')[1],
        '- [ ] Lied für den Schluss fragen',
      );
    });

    check('goes from the title into the text and back', (tester) async {
      final editor = fullEditor();
      final desk = await show(tester, editor);
      desk.page.value = 'nacht';
      await tester.pumpAndSettle();
      await tester.showKeyboard(title);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(hasCaret(tester, text), isTrue);
      expect(_of(tester, text).selection.extentOffset, 0);
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(hasCaret(tester, title), isTrue);
      // Below the last line there is still paper.
      final box = tester.getRect(text);
      await tester.tapAt(Offset(box.center.dx, box.bottom + 200));
      await tester.pumpAndSettle();
      expect(hasCaret(tester, text), isTrue);
      expect(
        _of(tester, text).selection.extentOffset,
        editor.card('nacht')!.text.length,
      );
    });

    check('takes twenty thousand letters', (tester) async {
      final editor = fullEditor();
      final desk = await show(tester, editor);
      desk.page.value = 'alt';
      await tester.pumpAndSettle();
      final long = List.filled(4000, 'Wort').join(' ');
      await tester.enterText(text, long);
      await tester.pumpAndSettle();
      expect(editor.card('alt')!.text, long);
      await tester.enterText(text, '$long $long');
      await tester.pumpAndSettle();
      expect(editor.card('alt')!.text, hasLength(lessThanOrEqualTo(20000)));
      expect(tester.takeException(), isNull);
    });
  });

  group('the head of a page', () {
    check('sets folder, kind, colour and pin', (tester) async {
      final editor = fullEditor();
      final desk = await show(tester, editor);
      desk.page.value = 'regen';
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Mappe'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Neue Mappe …'));
      await tester.pumpAndSettle();
      await tester.enterText(_field('new folder'), 'Wetter');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(editor.card('regen')!.folder, 'Wetter');

      await tester.tap(find.text('Notiz').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Aufgabe').last);
      await tester.pumpAndSettle();
      expect(editor.card('regen')!.state, 'task');
      await tester.tap(find.bySemanticsLabel('Erledigt').last);
      await tester.pumpAndSettle();
      expect(editor.card('regen')!.done, isTrue);

      await tester.tap(find.byTooltip('Anheften'));
      await tester.pumpAndSettle();
      expect(editor.card('regen')!.pinned, isTrue);
      expect(rowsOf(tester).take(2), contains('regen'));
    });

    check('deletes a page and shows the next', (tester) async {
      final editor = fullEditor();
      final desk = await show(tester, editor);
      desk.page.value = 'regen';
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Mehr zur Notiz'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Löschen').last);
      await tester.pumpAndSettle();
      expect(editor.card('regen'), isNull);
      expect(desk.page.value, 'packen');
      await tester.tap(find.text('Rückgängig').last);
      await tester.pumpAndSettle();
      expect(editor.card('regen'), isNotNull);
      await tester.pumpWidget(const SizedBox());

      final other = fullEditor();
      final small = await show(tester, other, size: phone);
      small.page.value = 'regen';
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Mehr zur Notiz').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Löschen').last);
      await tester.pumpAndSettle();
      expect(other.card('regen'), isNull);
      expect(small.page.value, isNull);
      expect(find.text('Notiz gelöscht'), findsOneWidget);
    });
  });

  group('folders', () {
    check('are folded and opened', (tester) async {
      await show(tester, fullEditor());
      expect(rowsOf(tester), [
        'titel',
        'nacht',
        'regen',
        'packen',
        'frage',
        'koffer',
        'recherche',
        'satz',
        'alt',
      ]);
      await tester.tap(find.textContaining('Ohne Mappe  4'));
      await tester.pumpAndSettle();
      expect(rowsOf(tester), isNot(contains('nacht')));
      // What is opened from elsewhere can be seen again.
      await tester.tap(find.textContaining('Ohne Mappe  4'));
      await tester.pumpAndSettle();
      expect(rowsOf(tester), contains('nacht'));
    });

    check('open for a page that is shown from elsewhere', (tester) async {
      final desk = await show(tester, fullEditor());
      await tester.tap(find.textContaining('Verworfen  1'));
      await tester.pumpAndSettle();
      expect(rowsOf(tester), isNot(contains('alt')));
      desk.page.value = 'alt';
      await tester.pumpAndSettle();
      expect(rowsOf(tester), contains('alt'));
    });

    check('are renamed in one step', (tester) async {
      final editor = fullEditor()
        ..updateCard('regen', {'folder': 'Ideen'})
        ..updateCard('titel', {'pinned': false});
      await show(tester, editor);
      final before = cardsOf(editor);
      await tester.tap(find.byTooltip('Mehr zur Mappe Ideen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Umbenennen'));
      await tester.pumpAndSettle();
      expect(hasCaret(tester, _field('folder name')), isTrue);
      await tester.enterText(_field('folder name'), 'Einfälle');
      expect(cardsOf(editor), before, reason: 'only when it is written');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      for (final id in ['regen', 'titel', 'koffer']) {
        expect(editor.card(id)!.folder, 'Einfälle');
      }
      expect(find.byTooltip('Mehr zur Mappe Ideen'), findsNothing);
      editor.undo();
      await tester.pumpAndSettle();
      expect(cardsOf(editor), before);
    });

    check('give their pages back when dissolved', (tester) async {
      final editor = fullEditor()..updateCard('regen', {'folder': 'Ideen'});
      await show(tester, editor);
      final before = cardsOf(editor);
      await tester.tap(find.byTooltip('Mehr zur Mappe Ideen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Auflösen, Notizen behalten'));
      await tester.pumpAndSettle();
      expect(editor.card('regen')!.folder, isEmpty);
      expect(editor.card('koffer')!.folder, isEmpty);
      await tester.tap(find.text('Rückgängig').last);
      await tester.pumpAndSettle();
      expect(cardsOf(editor), before);
    });

    check('take a page by menu', (tester) async {
      final editor = fullEditor();
      await show(tester, editor);
      await choose(tester, 'regen', 'In eine Mappe legen …');
      await tester.tap(find.text('Dialogschnipsel').last);
      await tester.pumpAndSettle();
      expect(editor.card('regen')!.folder, 'Dialogschnipsel');
    });
  });

  group('the order', () {
    check('changes with the keys, over the edge of a folder', (tester) async {
      final editor = fullEditor();
      final desk = await show(tester, editor);
      await tester.tap(row('regen'));
      await tester.pumpAndSettle();
      Future<void> step(LogicalKeyboardKey key) =>
          press(tester, key, hold: LogicalKeyboardKey.altLeft);
      await step(LogicalKeyboardKey.arrowUp);
      expect(rowsOf(tester).sublist(1, 4), ['regen', 'nacht', 'packen']);
      await step(LogicalKeyboardKey.arrowDown);
      await step(LogicalKeyboardKey.arrowDown);
      await step(LogicalKeyboardKey.arrowDown);
      expect(rowsOf(tester).sublist(1, 5), [
        'nacht',
        'packen',
        'frage',
        'regen',
      ]);
      final before = cardsOf(editor);
      await step(LogicalKeyboardKey.arrowDown);
      expect(editor.card('regen')!.folder, 'Ideen');
      expect(rowsOf(tester).sublist(4, 6), ['regen', 'koffer']);
      editor.undo();
      await tester.pumpAndSettle();
      expect(cardsOf(editor), before);
      expect(desk.page.value, 'regen');
    });

    check('changes by menu', (tester) async {
      final editor = fullEditor();
      await show(tester, editor);
      await choose(tester, 'packen', 'Nach oben');
      expect(rowsOf(tester).sublist(1, 4), ['nacht', 'packen', 'regen']);
    });

    check('changes by dragging, into another folder too', (tester) async {
      final editor = fullEditor();
      await show(tester, editor);
      Future<void> drag(Finder what, Offset to) async {
        final mouse = await tester.startGesture(
          tester.getCenter(what),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await mouse.moveBy(const Offset(0, 10));
        await tester.pump();
        await mouse.moveTo(to);
        await tester.pump();
        await mouse.up();
        await tester.pumpAndSettle();
      }

      final before = cardsOf(editor);
      await drag(
        row('nacht'),
        tester.getBottomLeft(row('packen')) + const Offset(80, -6),
      );
      expect(rowsOf(tester).sublist(1, 4), ['regen', 'packen', 'nacht']);
      editor.undo();
      await tester.pumpAndSettle();
      expect(cardsOf(editor), before);
      await drag(
        row('nacht'),
        tester.getCenter(find.textContaining('Recherche  1')),
      );
      expect(editor.card('nacht')!.folder, 'Recherche');
      expect(rowsOf(tester).sublist(5, 7), ['nacht', 'recherche']);
    });

    check('changes with a finger after a long press', (tester) async {
      final editor = fullEditor();
      await show(tester, editor, size: phone);
      final finger = await tester.startGesture(tester.getCenter(row('nacht')));
      await tester.pump(const Duration(milliseconds: 600));
      await finger.moveTo(
        tester.getBottomLeft(row('regen')) + const Offset(80, -6),
      );
      await tester.pump();
      await finger.up();
      await tester.pumpAndSettle();
      expect(rowsOf(tester).sublist(1, 3), ['regen', 'nacht']);
    });

    check('reaches what is out of sight by dragging', (tester) async {
      final editor = bareEditor();
      for (var i = 10; i < 90; i++) {
        editor.addCard(
          CardKind.page,
          id: 'p$i',
          fields: {'title': 'Einfall $i', 'order': 'k${i}k'},
        );
      }
      await show(tester, editor, size: phone);
      final finger = await tester.startGesture(tester.getCenter(row('p10')));
      await tester.pump(const Duration(milliseconds: 600));
      await finger.moveTo(const Offset(150, 830));
      for (var i = 0; i < 400; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(row('p89'), findsOneWidget);
      await finger.moveTo(tester.getCenter(row('p88')) + const Offset(0, 10));
      await tester.pump();
      await finger.up();
      await tester.pumpAndSettle();
      expect(pagesOf(editor).map((page) => page.id).toList().sublist(77), [
        'p88',
        'p10',
        'p89',
      ]);
      // Nothing scrolls on, and nothing stays faint.
      final where = tester.getTopLeft(row('p89'));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.getTopLeft(row('p89')), where);
      expect(
        find.byWidgetPredicate((w) => w is Opacity && w.opacity == .35),
        findsNothing,
      );
    });

    check('is walked through with the arrows', (tester) async {
      final editor = fullEditor();
      final desk = await show(tester, editor);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(desk.page.value, 'titel');
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(desk.page.value, 'regen');
      await press(tester, LogicalKeyboardKey.delete);
      expect(editor.card('regen'), isNull);
      expect(desk.page.value, 'packen');
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(desk.page.value, 'nacht', reason: 'the row kept the keys');
      await press(tester, LogicalKeyboardKey.enter);
      expect(hasCaret(tester, text), isTrue);
    });
  });

  group('the search', () {
    check('finds pages and what is pinned to the text', (tester) async {
      final opened = <String>[];
      final editor = fullEditor();
      final desk = await show(tester, editor, opened: opened);
      await press(
        tester,
        LogicalKeyboardKey.keyF,
        hold: LogicalKeyboardKey.controlLeft,
      );
      expect(hasCaret(tester, search), isTrue);
      await tester.enterText(search, 'mitsummen');
      await tester.pumpAndSettle();
      expect(rowsOf(tester), ['packen']);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(desk.page.value, 'packen');

      // Called by its beginning, which is not said twice.
      await tester.enterText(search, 'fahrer');
      await tester.pumpAndSettle();
      expect(rowsOf(tester), ['nacht']);
      expect(find.textContaining('Was, wenn der Bus').evaluate(), hasLength(1));
      expect(find.textContaining(RegExp('^nicht mehr will')), findsOneWidget);

      await tester.enterText(search, 'telefoniert');
      await tester.pumpAndSettle();
      expect(rowsOf(tester), isEmpty);
      await tester.tap(find.textContaining('warum niemand'));
      await tester.pumpAndSettle();
      expect(opened, ['scene:s3']);

      await tester.enterText(search, 'xyzxyz');
      await tester.pumpAndSettle();
      expect(find.text('Nichts gefunden.'), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);
      expect(rowsOf(tester), hasLength(9));
      expect(_of(tester, search).text, isEmpty);
    });

    check('lists the notes at the text without keeping them', (tester) async {
      final editor = fullEditor();
      final opened = <String>[];
      final desk = await show(tester, editor, opened: opened);
      expect(find.textContaining('Am Text'), findsOneWidget);
      await tester.tap(find.text('Paul ist zu nett.'));
      expect((opened.single, desk.figure.value), ('figures', 'role:PAUL'));
      // A note written while the notebook is open is there as well.
      editor.addNote(
        on: NoteTarget.scene,
        target: 's1',
        text: 'Zu lang für den Anfang.',
      );
      await tester.pumpAndSettle();
      expect(find.text('Zu lang für den Anfang.'), findsOneWidget);
    });
  });

  group('a page becomes', () {
    Future<void> make(WidgetTester tester, String what) async {
      await tester.tap(find.text('Daraus machen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(what).last);
      await tester.pumpAndSettle();
    }

    for (final (what, kind) in [
      ('Figur', CardKind.figure),
      ('Ereignis', CardKind.event),
    ]) {
      check('a $what and stays, in one step', (tester) async {
        final editor = fullEditor();
        final desk = await show(tester, editor);
        desk.page.value = 'regen';
        await tester.pumpAndSettle();
        final before = cardsOf(editor);
        await make(tester, what);
        final made = editor.source.cards.lastWhere((card) => card.kind == kind);
        expect(made.title, 'Regen');
        expect(made.text, startsWith('Er hört erst auf'));
        expect(editor.card('regen')!.links, contains(cardRef(made.id)));
        expect(desk.page.value, 'regen');
        await tester.tap(find.text('Rückgängig').last);
        await tester.pumpAndSettle();
        expect(cardsOf(editor), before);
      });
    }

    check('a scene at the end of the play', (tester) async {
      final editor = fullEditor();
      final desk = await show(tester, editor);
      desk.page.value = 'nacht';
      await tester.pumpAndSettle();
      final before = cardsOf(editor), scenes = editor.source.scenes.length;
      await make(tester, 'Szene');
      final scene = editor.story.scenes.last;
      expect(scene.title, startsWith('Was, wenn der Bus gar nicht kaputt'));
      expect(scene.summary, contains('Dann wäre die Panne'));
      expect(editor.card('nacht')!.links, [sceneRef(scene.id)]);
      editor.undo();
      await tester.pumpAndSettle();
      expect(editor.source.scenes, hasLength(scenes));
      expect(cardsOf(editor), before);
    });

    check('a step of the strand one chooses', (tester) async {
      final editor = fullEditor();
      final desk = await show(tester, editor);
      desk.page.value = 'regen';
      await tester.pumpAndSettle();
      await make(tester, 'Schritt eines Strangs');
      expect(find.text('Zu welchem Strang?'), findsOneWidget);
      await tester.tap(find.text('Kommt der Bus noch?').last);
      await tester.pumpAndSettle();
      final beat = editor.source.cards.lastWhere(
        (card) => card.kind == CardKind.beat,
      );
      expect((beat.title, beat.strand), ('Regen', 'bus'));
      expect(editor.card('regen')!.links, [cardRef(beat.id)]);
    });

    check('a figure on a phone', (tester) async {
      final editor = fullEditor();
      final desk = await show(tester, editor, size: phone);
      desk.page.value = 'regen';
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Mehr zur Notiz').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Figur daraus machen'));
      await tester.pumpAndSettle();
      expect(editor.story.figures.map((f) => f.name), contains('Regen'));
      expect(find.text('Figur „Regen“ angelegt'), findsOneWidget);
      expect(desk.page.value, 'regen');
    });

    check('something of what is chosen in the text alone', (tester) async {
      final editor = fullEditor();
      final desk = await show(tester, editor);
      desk.page.value = 'packen';
      await tester.pumpAndSettle();
      await tester.showKeyboard(text);
      final all = _of(tester, text).text;
      final from = all.indexOf('Das Lied'), to = all.indexOf(' sollte');
      _of(tester, text).selection = TextSelection(
        baseOffset: from,
        extentOffset: to,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Daraus machen'));
      await tester.pumpAndSettle();
      expect(find.text('Aus der Markierung „Das Lied“'), findsOneWidget);
      await tester.tap(find.text('Figur').last);
      await tester.pumpAndSettle();
      final figure = editor.source.cards.lastWhere(
        (card) => card.kind == CardKind.figure,
      );
      expect((figure.title, figure.text), ('Das Lied', ''));
      expect(editor.card('packen')!.text, all, reason: 'the page stays');
    });
  });

  group('a full notebook', () {
    check('of 1,500 pages opens and takes a letter at once', (tester) async {
      final editor = bigEditor(1500);
      final watch = Stopwatch()..start();
      final desk = await show(tester, editor);
      final opened = watch.elapsedMilliseconds;
      expect(find.byType(PageRow).evaluate().length, lessThan(60));

      desk.page.value = 'p1001';
      await tester.pumpAndSettle();
      expect(row('p1001').hitTestable(), findsOneWidget);
      await tester.showKeyboard(text);
      await tester.pumpAndSettle();

      final built = <String>[];
      debugOnRebuildDirtyWidget = (element, _) {
        if (element.widget case PageRow(:final page)) built.add(page.id);
      };
      watch.reset();
      await tester.enterText(text, 'Ein Buchstabe mehr');
      await tester.pump();
      final first = watch.elapsedMilliseconds;
      await tester.pumpAndSettle();
      watch.reset();
      for (var i = 0; i < 10; i++) {
        await tester.enterText(text, 'Ein Buchstabe mehr${'.' * i}');
        await tester.pump();
      }
      final typed = watch.elapsedMilliseconds ~/ 10;
      await tester.pumpAndSettle();
      debugOnRebuildDirtyWidget = null;
      expect(editor.card('p1001')!.text, startsWith('Ein Buchstabe mehr..'));
      expect(built.toSet(), {'p1001'});
      built.clear();
      watch.reset();
      await tester.enterText(search, 'nacht regen');
      await tester.pumpAndSettle();
      final found = watch.elapsedMilliseconds;
      debugPrint(
        'opened $opened ms, letters $first, then $typed ms, search $found ms',
      );
      // Far from what it takes, but a busy machine is slow.
      expect(opened, lessThan(20000));
      expect(typed, lessThan(2000));
      expect(found, lessThan(20000));
    });
  });

  group('quality', () {
    testPage('the list', (tester, brightness) async {
      final desk = storyDesk(fullEditor());
      await tester.pumpWidget(view(desk, brightness));
      return () async {};
    });
    testPage('a page', (tester, brightness) async {
      final desk = storyDesk(fullEditor())..page.value = 'packen';
      await tester.pumpWidget(view(desk, brightness));
      return () async {};
    });
    testPage('the empty notebook', (tester, brightness) async {
      await tester.pumpWidget(view(storyDesk(bareEditor()), brightness));
      return () async {};
    });
  });
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/figure_questions.dart';
import 'package:theater_app/features/script_editor/ui/story/figures/figure_question.dart';
import 'package:theater_app/features/script_editor/ui/story/figures/figures_view.dart';
import 'package:theater_app/features/script_editor/ui/story/kit/kit.dart';

import 'page_quality.dart';
import 'probentag_fixture.dart' show brokenWords;
import 'script_editor_session_fixture.dart' as session;
import 'script_editor_session_fixture.dart' show SessionTester;
import 'story_fixture.dart';

const wide = Size(1200, 1600), phone = Size(390, 844);

/// 60 scenes, 40 characters, 300 steps; the first role speaks 400 lines.
MemoryEditor bigStory() {
  final scenes = [
    for (var i = 1; i <= 60; i++)
      SourceScene(id: 's$i', number: '$i', title: 'Szene am Hang $i'),
  ];
  final roles = [
    for (var i = 1; i <= 30; i++) SourceRole(id: 'r$i', name: 'ROLLE $i'),
  ];
  final blocks = [
    for (var i = 0; i < 1600; i++)
      SourceBlock(
        id: 'b$i',
        sceneId: 's${i * 60 ~/ 1600 + 1}',
        kind: BlockKind.dialogue,
        roles: [i.isEven && i < 800 ? 'r1' : 'r${i % 29 + 2}'],
        text: 'Satz $i, der ungefähr so lang ist wie ein Satz im Stück.',
      ),
  ];
  return MemoryEditor(
    ScriptSource(
      productionId: 'lang',
      roles: roles,
      scenes: scenes,
      blocks: blocks,
      cards: [
        for (var i = 1; i <= 10; i++)
          StoryCard.of(
            CardKind.figure,
            id: 'idee$i',
            fields: {'title': 'Einfall $i', 'order': 'a${i + 10}'},
          ),
        for (var i = 1; i <= 8; i++)
          StoryCard.of(
            CardKind.strand,
            id: 'st$i',
            fields: {'title': 'Strang $i', 'order': 'a$i'},
          ),
        for (var i = 0; i < 300; i++)
          StoryCard.of(
            CardKind.beat,
            id: 'schritt$i',
            fields: {
              'title': 'Schritt $i',
              'strand': 'st${i % 8 + 1}',
              'scene': 's${i % 60 + 1}',
              'order': 'a${i + 100}',
              'links': ['role:r${i % 30 + 1}'],
            },
          ),
      ],
    ),
  );
}

void main() {
  setUpAll(loadStoryFonts);

  Widget page(StoryDesk desk, [Brightness brightness = Brightness.light]) =>
      stageApp(
        Scaffold(body: FiguresView(story: desk)),
        brightness: brightness,
      );

  Finder within(Finder of) =>
      find.descendant(of: of, matching: find.byType(EditableText));
  final name = within(find.byType(StoryPageHead));

  /// The field on the sheet, not the answer to the question.
  Finder field(String field, {String? label}) => within(
    find.byWidgetPredicate(
      (w) =>
          w is StoryField &&
          w.field == field &&
          (label == null ? w.key is! ValueKey<String> : w.label == label),
    ),
  );
  final about = within(
    find.byWidgetPredicate(
      (w) => w is StoryField && w.hint == 'Wer ist das, in einem Satz?',
    ),
  );
  Finder row(String ref) => find.byKey(ValueKey('figure-$ref'));
  final adding = within(find.byKey(const ValueKey('figure-new')));

  Future<(MemoryEditor, StoryDesk, List<String>)> open(
    WidgetTester tester, {
    String? ref,
    Size size = wide,
    MemoryEditor? editor,
  }) async {
    setDevice(tester, size);
    final opened = <String>[];
    final own = editor ?? storyEditor(), desk = storyDesk(own, opened: opened);
    desk.figure.value = ref;
    await tester.pumpWidget(page(desk));
    await tester.pumpAndSettle();
    return (own, desk, opened);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String menu, String entry) async {
    await tap(tester, find.byTooltip(menu));
    await tester.tap(find.text(entry).last);
    await tester.pumpAndSettle();
  }

  SourceRole role(MemoryEditor editor, String id) =>
      editor.source.roles.firstWhere((r) => r.id == id);
  Set<String> cards(MemoryEditor editor) => {
    for (final card in editor.source.cards) card.id,
  };

  group('describing', () {
    testWidgets('a sheet begins with the first letter and goes with it', (
      tester,
    ) async {
      final (editor, _, _) = await open(tester, ref: 'role:WIRT');
      final before = cards(editor);
      await tap(tester, find.byKey(const ValueKey('add-want')));
      expect(cards(editor), before);
      expect(editor.canUndo, storyEditor().canUndo);
      // The caret is in it already.
      tester.testTextInput.enterText('Feierabend.');
      await tester.pumpAndSettle();
      final card = editor.card('figure:WIRT')!;
      expect((card.role, card['want']), ('WIRT', 'Feierabend.'));
      editor.undo();
      await tester.pumpAndSettle();
      expect(cards(editor), before);
      // Its field was opened, so it stays.
      expect(tester.widget<EditableText>(field('want')).controller.text, '');
    });

    testWidgets('in short is the description of a role', (tester) async {
      final (editor, _, _) = await open(tester, ref: 'role:WIRT');
      await tester.enterText(about, 'Kennt alle, sagt nichts.');
      await tester.pumpAndSettle();
      expect(role(editor, 'WIRT').description, 'Kennt alle, sagt nichts.');
      expect(editor.card('figure:WIRT'), isNull);
    });

    testWidgets('weight, colour, player and microphone', (tester) async {
      final (editor, _, _) = await open(tester, ref: 'role:WIRT');
      await choose(tester, 'Gewicht', 'Kleine Rolle');
      await choose(tester, 'Farbe: Grau', 'Türkis');
      final card = editor.card('figure:WIRT')!;
      expect((card['weight'], card.color), ('small', 'teal'));
      expect(find.text('Kleine Rolle · 1 Zeile · 1 Szene'), findsOneWidget);

      await tap(tester, find.byKey(const ValueKey('add-microphone')));
      tester.testTextInput.enterText('7');
      await tap(tester, find.byKey(const ValueKey('add-actor')));
      tester.testTextInput.enterText('Jo Muster');
      await tester.pumpAndSettle();
      expect(role(editor, 'WIRT').microphone, '7');
      expect(role(editor, 'WIRT').actor, 'Jo Muster');
      // The head says so as well.
      expect(find.bySemanticsLabel(RegExp('Jo Muster')), findsWidgets);
    });

    testWidgets('a change by somebody else leaves the caret alone', (
      tester,
    ) async {
      final (editor, _, _) = await open(tester, ref: 'role:MARTA');
      await tester.tap(field('want'));
      await tester.pump();
      final state = tester.state<EditableTextState>(field('want'));
      state.updateEditingValue(
        const TextEditingValue(
          text: 'Dass alles so bleibt.',
          selection: TextSelection.collapsed(offset: 10),
        ),
      );
      await tester.pump();
      editor
        ..updateCard('figure:MARTA', {'secret': 'Sie hat gekündigt.'})
        ..updateCard('figure:MARTA', {'fear': ''})
        ..updateRole('MARTA', name: 'MARTHA')
        ..updateBlock('b4', text: 'Halt den Stuhl fest.');
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(
        tester.widget<EditableText>(field('secret')).controller.text,
        'Sie hat gekündigt.',
      );
      expect(find.text('MARTHA'), findsWidgets);
      final now = tester.widget<EditableText>(field('want'));
      expect(now.focusNode.hasFocus, isTrue);
      expect(now.controller.text, 'Dass alles so bleibt.');
      expect(now.controller.selection.extentOffset, 10);
    });

    testWidgets('one that is deleted elsewhere makes way for another', (
      tester,
    ) async {
      final (editor, _, _) = await open(tester, ref: 'card:fahrgast');
      editor.deleteCard('fahrgast');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(StoryPageHead), findsOneWidget);
      expect(find.text('Der letzte Fahrgast'), findsNothing);
    });
  });

  group('the name', () {
    testWidgets('of a role changes everywhere once one is done', (
      tester,
    ) async {
      final (editor, _, _) = await open(tester, ref: 'role:MARTA');
      String text(String id) => editor.block(id).value!.text;
      final before = text('b2');
      expect(before, startsWith('MARTA steht'));
      await tester.enterText(name, 'M');
      await tester.pumpAndSettle();
      await tester.enterText(name, 'Mia');
      await tester.pumpAndSettle();
      // Half a name is not in the script.
      expect(role(editor, 'MARTA').name, 'MARTA');
      expect(find.textContaining('Gilt dann in allen Zeilen'), findsOneWidget);
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(role(editor, 'MARTA').name, 'MIA');
      expect(text('b2'), startsWith('MIA steht'));
      expect(find.textContaining('MARTA heißt jetzt MIA'), findsOneWidget);
      expect(
        tester.widget<EditableText>(about).focusNode.hasFocus,
        isTrue,
        reason: 'Enter goes on to the first field',
      );
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(role(editor, 'MARTA').name, 'MARTA');
      expect(text('b2'), before);
    });

    testWidgets('of a role is never empty', (tester) async {
      final (editor, _, _) = await open(tester, ref: 'role:MARTA');
      await tester.enterText(name, '  ');
      await tester.pumpAndSettle();
      expect(find.text('Eine Rolle braucht einen Namen.'), findsOneWidget);
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pumpAndSettle();
      expect(role(editor, 'MARTA').name, 'MARTA');
      expect(tester.widget<EditableText>(name).controller.text, 'MARTA');
    });

    testWidgets('is taken over also when somebody else is opened', (
      tester,
    ) async {
      final (editor, desk, _) = await open(tester, ref: 'role:MARTA');
      await tester.enterText(name, 'Mia');
      await tester.pump();
      desk.figure.value = 'role:PAUL';
      await tester.pumpAndSettle();
      expect(role(editor, 'MARTA').name, 'MIA');
      expect(tester.takeException(), isNull);
    });

    testWidgets('that is taken offers to join the two', (tester) async {
      final (editor, _, _) = await open(tester, ref: 'role:MARTA');
      await tester.enterText(name, 'paul');
      await tester.pumpAndSettle();
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pumpAndSettle();
      expect(role(editor, 'MARTA').name, 'MARTA');
      expect(find.text('PAUL gibt es schon.'), findsOneWidget);
      await tester.tap(find.text('Zusammenführen'));
      await tester.pumpAndSettle();
      expect(editor.source.roles.map((r) => r.id), isNot(contains('MARTA')));
      expect(editor.block('b4').value!.roles, ['PAUL']);
      expect(editor.block('b2').value!.text, startsWith('PAUL steht'));
      expect(tester.widget<EditableText>(name).controller.text, 'PAUL');
      // Both had a sheet: the other one is not lost.
      expect(editor.card('figure:MARTA')!.role, '');
      expect(
        find.textContaining(
          RegExp(r'MARTA heißt jetzt überall PAUL, auch .+ in Regie und Cues'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('liegt bei den Einfällen'), findsOneWidget);
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(editor.block('b4').value!.roles, ['MARTA']);
      expect(editor.card('figure:MARTA')!.role, 'MARTA');
    });

    testWidgets('of an idea is written like any text', (tester) async {
      final (editor, _, _) = await open(tester, ref: 'card:fahrgast');
      await tester.enterText(name, 'Die Stimme');
      await tester.pumpAndSettle();
      expect(editor.card('fahrgast')!.title, 'Die Stimme');
      expect(find.text('Die Stimme'), findsWidgets);
    });
  });

  group('the list', () {
    testWidgets('a new name opens a sheet to write on, but adds no role', (
      tester,
    ) async {
      final (editor, desk, _) = await open(tester);
      final roles = editor.source.roles.length;
      await tester.enterText(adding, ' Oma Hilde ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(editor.source.roles, hasLength(roles));
      final figure = editor.story.figures.last;
      expect((figure.name, figure.ref), ('Oma Hilde', desk.figure.value));
      expect(tester.widget<EditableText>(name).controller.text, 'Oma Hilde');
      expect(tester.widget<EditableText>(adding).controller.text, '');
      tester.testTextInput.enterText('Weiß alles besser.');
      await tester.pumpAndSettle();
      expect(editor.story.figures.last.text, 'Weiß alles besser.');
      // The same name again is the same person.
      await tester.enterText(adding, 'oma hilde');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.enterText(adding, 'Marta');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(editor.story.figures, hasLength(roles + 2));
      expect(desk.figure.value, 'role:MARTA');
    });

    testWidgets('on a phone the new sheet is a page with the caret in it', (
      tester,
    ) async {
      final (editor, _, _) = await open(tester, size: phone);
      await tester.enterText(adding, 'Oma Hilde');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      tester.testTextInput.enterText('Weiß alles besser.');
      await tester.pumpAndSettle();
      expect(editor.story.figures.last.text, 'Weiß alles besser.');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Weiß alles besser.'), findsOneWidget);
    });

    testWidgets('is sorted by the play, by text or by name', (tester) async {
      await open(tester);
      List<String> names() => [
        for (final row in tester.widgetList<SheetRow>(find.byType(SheetRow)))
          row.title,
      ];
      expect(names().take(3), ['PAUL', 'MARTA', 'WIRT']);
      expect(names().last, 'Der letzte Fahrgast');
      final shown = tester.widget<EditableText>(name).controller.text;
      await choose(tester, 'Sortieren: Reihenfolge im Stück', 'Textmenge');
      expect(names().first, 'FRAU KRÖGER');
      await choose(tester, 'Sortieren: Textmenge', 'Alphabet');
      expect(names(), [
        'BUSFAHRER',
        'FRAU KRÖGER',
        'KIND',
        'MARTA',
        'PAUL',
        'WIRT',
        'Der letzte Fahrgast',
      ]);
      // Whoever stood there still does.
      expect(tester.widget<EditableText>(name).controller.text, shown);
    });

    testWidgets('finds names and what stands on a sheet', (tester) async {
      final (editor, desk, _) = await open(tester);
      await tester.tap(find.byTooltip('Figur suchen'));
      await tester.pumpAndSettle();
      tester.testTextInput.enterText('als er klein');
      await tester.pumpAndSettle();
      expect(find.byType(SheetRow), findsOneWidget);
      expect(row('role:KIND'), findsOneWidget);
      expect(find.textContaining('Geheimnis: '), findsOneWidget);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(desk.figure.value, 'role:KIND');

      await tester.enterText(
        within(find.byKey(const ValueKey('figure-find'))),
        'Zugbegleiter',
      );
      await tester.pumpAndSettle();
      expect(find.byType(SheetRow), findsNothing);
      await tester.tap(find.text('„Zugbegleiter“ anlegen'));
      await tester.pumpAndSettle();
      expect(editor.story.figures.last.name, 'Zugbegleiter');
      expect(find.byType(SheetRow), findsNWidgets(8));

      await tester.tap(find.byTooltip('Figur suchen'));
      await tester.pumpAndSettle();
      tester.testTextInput.enterText('kind');
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(SheetRow), findsNWidgets(8));
    });

    testWidgets('an empty play invites, wide and narrow', (tester) async {
      for (final size in [wide, phone]) {
        final editor = MemoryEditor(
          const ScriptSource(
            productionId: 'leer',
            roles: [],
            scenes: [],
            blocks: [],
          ),
          isDraft: true,
        );
        await open(tester, size: size, editor: editor);
        expect(
          find.textContaining('Wer kommt in deinem Stück vor?'),
          findsOneWidget,
        );
        await tester.enterText(adding, 'Ada');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(tester.widget<EditableText>(name).controller.text, 'Ada');
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('an idea', () {
    testWidgets('is taken into the play and back', (tester) async {
      final (editor, _, _) = await open(tester, ref: 'card:fahrgast');
      expect(
        find.textContaining(
          'Nach dem Veröffentlichen sieht das Ensemble den Namen, auch wenn '
          'die Rolle noch keinen Text hat',
        ),
        findsOneWidget,
      );
      await tap(tester, find.text('Ins Stück übernehmen'));
      final added = editor.source.roles.last;
      expect(added.name, 'DER LETZTE FAHRGAST');
      expect(added.description, startsWith('Sitzt hinten im Bus'));
      expect(editor.card('fahrgast')!.role, added.id);
      expect(find.text('Rolle im Stück'), findsOneWidget);
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(editor.source.roles, hasLength(6));
      expect(find.text('Einfall, noch keine Rolle'), findsOneWidget);
      expect(editor.card('fahrgast')!.text, startsWith('Sitzt hinten'));
    });

    testWidgets('of a name that is there joins the role instead', (
      tester,
    ) async {
      final editor = storyEditor()
        ..updateCard('fahrgast', {
          'title': 'Paul',
          'want': 'Gesehen werden.',
          'age': 'Alterslos',
          'secret': 'Er fährt seit Jahren mit.',
          'people': ['3', '9'],
        })
        ..updateRole('PAUL', description: 'Drückt sich.')
        ..addRelation('role:WIRT', 'card:fahrgast', title: 'Stammgast')
        ..addRelation('role:PAUL', 'card:fahrgast', title: 'Doppelgänger');
      await open(tester, ref: 'card:fahrgast', editor: editor);
      expect(find.text('Ins Stück übernehmen'), findsNothing);
      await tap(tester, find.text('Mit PAUL zusammenführen'));
      expect(editor.source.roles, hasLength(6));
      expect(editor.card('fahrgast'), isNull);
      expect(
        role(editor, 'PAUL').description,
        'Drückt sich.\n\nSitzt hinten im Bus und wird von niemandem bemerkt.',
      );
      final sheet = editor.card('figure:PAUL')!;
      expect(
        sheet['want'],
        'Nicht beim Umzug helfen müssen.\n\nGesehen werden.',
      );
      expect(sheet['age'], 'Alterslos');
      expect(sheet.people, ['3', '9']);
      expect(editor.card('frage')!.links, ['role:PAUL', 'scene:s3']);
      expect(find.text('Stammgast'), findsOneWidget);
      expect(find.text('Doppelgänger'), findsNothing);
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(editor.card('fahrgast')!.title, 'Paul');
      expect(role(editor, 'PAUL').description, 'Drückt sich.');
      expect(editor.card('frage')!.links, ['card:fahrgast', 'scene:s3']);
    });

    testWidgets('loses none of a text too long for a role', (tester) async {
      final long = 'Sie wartet. ' * 500;
      for (final title in ['Die Stimme', 'Wirt']) {
        final editor = storyEditor()
          ..updateRole('WIRT', description: 'Kennt alle.')
          ..updateCard('fahrgast', {'title': title, 'text': long});
        final pages = editor.story.pages.length;
        await open(tester, ref: 'card:fahrgast', editor: editor);
        await tap(
          tester,
          find.text(
            title == 'Wirt'
                ? 'Mit WIRT zusammenführen'
                : 'Ins Stück übernehmen',
          ),
        );
        for (final role in editor.source.roles) {
          expect(role.description.length, lessThanOrEqualTo(5000));
        }
        expect(editor.story.pages, hasLength(pages + 1));
        final kept = editor.story.pages.where((p) => p.text == long).single;
        final figure = editor.story.figure(kept.links.single)!;
        expect(figure.name, title.toUpperCase());
        // The sheet leads to it.
        expect(find.text(kept.title), findsWidgets);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('what a sheet says beside the description is shown', (
      tester,
    ) async {
      final editor = storyEditor()
        ..updateCard('figure:MARTA', {'text': 'Alt und noch gültig.'});
      await open(tester, ref: 'role:MARTA', editor: editor);
      final more = field('text', label: 'Außerdem auf dem Bogen');
      await tester.enterText(more, 'Neu.');
      await tester.pumpAndSettle();
      expect(editor.card('figure:MARTA')!.text, 'Neu.');
      expect(role(editor, 'MARTA').description, startsWith('Hält den Verein'));
    });

    testWidgets('asks from the menu first, and needs a name', (tester) async {
      final (editor, _, _) = await open(tester, ref: 'card:fahrgast');
      await choose(
        tester,
        'Mehr zu Der letzte Fahrgast',
        'Ins Stück übernehmen …',
      );
      expect(
        find.textContaining('steht dann in der Rollenliste'),
        findsWidgets,
      );
      await tester.tap(find.text('Übernehmen'));
      await tester.pumpAndSettle();
      expect(editor.source.roles, hasLength(7));
      editor
        ..undo()
        ..updateCard('fahrgast', {'title': ''});
      await tester.pumpAndSettle();
      expect(find.textContaining('Mit einem Namen'), findsOneWidget);
      expect(find.text('Ins Stück übernehmen'), findsNothing);
    });

    testWidgets('is deleted at once and comes back', (tester) async {
      for (final size in [wide, phone]) {
        final (editor, desk, _) = await open(
          tester,
          ref: 'card:fahrgast',
          size: size,
        );
        await choose(tester, 'Mehr zu Der letzte Fahrgast', 'Löschen');
        expect(editor.card('fahrgast'), isNull);
        // On the phone back on the list, with the message still there.
        expect(row('role:PAUL'), findsOneWidget);
        await tester.tap(find.text('Rückgängig'));
        await tester.pumpAndSettle();
        expect(editor.card('fahrgast'), isNotNull);
        expect(row('card:fahrgast'), findsOneWidget);
        expect(desk.figure.value, isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  testWidgets('a role with lines stays, one without goes with its sheet', (
    tester,
  ) async {
    final editor = storyEditor();
    editor
      ..roleNamed('Oma Hilde')
      ..writeFigure('role:${editor.source.roles.last.id}', {'age': '90'});
    final (_, desk, _) = await open(tester, ref: 'role:WIRT', editor: editor);
    await choose(tester, 'Mehr zu WIRT', 'Löschen (hat noch Text)');
    expect(role(editor, 'WIRT').name, 'WIRT');
    await tester.tapAt(const Offset(5, 1500));
    await tester.pumpAndSettle();
    desk.figure.value = 'role:${editor.source.roles.last.id}';
    await tester.pumpAndSettle();
    final before = cards(editor);
    await choose(tester, 'Mehr zu OMA HILDE', 'Löschen');
    expect(
      editor.source.roles.map((r) => r.name),
      isNot(contains('OMA HILDE')),
    );
    expect(before.difference(cards(editor)), hasLength(1));
    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    expect(cards(editor), before);
    expect(tester.widget<EditableText>(name).controller.text, 'OMA HILDE');
  });

  testWidgets('two characters are joined from the menu', (tester) async {
    final (editor, desk, _) = await open(tester, ref: 'role:BUSFAHRER');
    await choose(tester, 'Mehr zu BUSFAHRER', 'Zusammenführen mit …');
    // An idea goes into the role, never the other way round.
    await tester.tap(find.text('Der letzte Fahrgast').last);
    await tester.pumpAndSettle();
    expect(editor.card('fahrgast'), isNull);
    expect(role(editor, 'BUSFAHRER').description, startsWith('Sitzt hinten'));
    expect(desk.figure.value, 'role:BUSFAHRER');
    await choose(tester, 'Mehr zu BUSFAHRER', 'Zusammenführen mit …');
    await tester.tap(find.text('WIRT').last);
    await tester.pumpAndSettle();
    expect(editor.source.roles, hasLength(5));
    expect(tester.widget<EditableText>(name).controller.text, 'WIRT');
    expect(
      find.textContaining('BUSFAHRER heißt jetzt überall WIRT'),
      findsOneWidget,
    );
  });

  group('the question', () {
    final part = find.byType(FigureQuestionPart);
    final answer = within(part);
    String asked(WidgetTester tester) => tester
        .widgetList<Text>(
          find.descendant(of: part, matching: find.byType(Text)),
        )
        .map((t) => t.data ?? '')
        .firstWhere((t) => t.endsWith('?'));

    testWidgets('stays while it is answered, and the answer lands', (
      tester,
    ) async {
      final (editor, _, _) = await open(tester, ref: 'role:WIRT');
      final question = asked(tester);
      final wanted = figureQuestions.firstWhere((q) => q.text == question);
      await tester.tap(answer);
      for (final text in ['D', 'Dass', 'Dass endlich Ruhe ist.']) {
        tester.testTextInput.enterText(text);
        await tester.pumpAndSettle();
        expect(asked(tester), question);
      }
      expect(
        editor.card('figure:WIRT')![wanted.field],
        'Dass endlich Ruhe ist.',
      );
      // Below it stands in its place as well.
      expect(field(wanted.field), findsOneWidget);
      expect(tester.widget<EditableText>(answer).focusNode.hasFocus, isTrue);
      await tester.tap(find.text('Andere Frage'));
      await tester.pumpAndSettle();
      final next = figureQuestions.firstWhere((q) => q.text == asked(tester));
      expect(next.field, isNot(wanted.field));
      expect(tester.widget<EditableText>(answer).controller.text, '');
    });

    testWidgets('never runs out', (tester) async {
      await open(tester, ref: 'role:MARTA');
      final all = <String>{};
      for (var i = 0; i < figureQuestions.length + 3; i++) {
        final before = asked(tester);
        all.add(before);
        await tester.tap(find.text('Andere Frage'));
        await tester.pump();
        expect(asked(tester), isNot(before));
      }
      expect(all, hasLength(figureQuestions.length));
      await tester.pumpAndSettle();
    });
  });

  group('what it is tied to', () {
    testWidgets('a relation is seen from both sides', (tester) async {
      final (editor, desk, _) = await open(tester, ref: 'role:PAUL');
      // PAUL is the second of the two, so his side is `back`.
      expect(field('back', label: 'So sieht es PAUL'), findsOneWidget);
      await tester.enterText(
        field('text', label: 'So sieht es MARTA'),
        'Sie braucht ihn.',
      );
      await tester.pumpAndSettle();
      expect(editor.card('marta-paul')!.text, 'Sie braucht ihn.');
      await tap(tester, find.widgetWithText(RefChip, 'MARTA'));
      expect(desk.figure.value, 'role:MARTA');
      expect(find.text('Sie braucht ihn.'), findsOneWidget);
    });

    testWidgets('a new relation begins with its name', (tester) async {
      for (final size in [wide, phone]) {
        final (editor, _, _) = await open(tester, ref: 'role:WIRT', size: size);
        await tap(tester, find.byKey(const ValueKey('figure-relate')));
        await tester.tap(find.text('KIND').last);
        await tester.pumpAndSettle();
        tester.testTextInput.enterText('Großvater und Enkel');
        await tester.pumpAndSettle();
        final relation = editor.story.relations.last;
        expect(relation.links, ['role:WIRT', 'role:KIND']);
        expect(relation.title, 'Großvater und Enkel');
        await choose(tester, 'Mehr zur Beziehung mit KIND', 'Löschen');
        expect(editor.card(relation.id), isNull);
        await tester.tap(find.text('Rückgängig'));
        await tester.pumpAndSettle();
        expect(editor.card(relation.id), isNotNull);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('on a phone the other one takes the page over', (tester) async {
      final (_, desk, opened) = await open(
        tester,
        ref: 'role:PAUL',
        size: phone,
      );
      await tap(tester, find.widgetWithText(RefChip, 'MARTA'));
      expect(desk.figure.value, 'role:MARTA');
      expect(opened, ['figures']);
      expect(tester.widget<EditableText>(name).controller.text, 'MARTA');
    });

    testWidgets('strands and steps are linked, shown and let go', (
      tester,
    ) async {
      final (editor, desk, opened) = await open(tester, ref: 'role:KIND');
      Future<void> pick(String title) async {
        await tap(tester, find.byKey(const ValueKey('figure-link')));
        final entry = find.descendant(
          of: find.byType(Dialog),
          matching: find.text(title),
        );
        await tester.ensureVisible(entry.last);
        await tester.tap(entry.last);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Fertig'));
        await tester.pumpAndSettle();
      }

      await pick('Der Schlüssel ist weg');
      expect(editor.card('panne')!.links, ['role:KIND']);
      // The strand of the step stands above it.
      expect(find.text('Kommt der Bus noch?'), findsOneWidget);
      await tap(tester, find.text('Der Schlüssel ist weg'));
      expect((desk.beat.value, opened.last), ('panne', 'strands'));
      await pick('Der Schlüssel ist weg');
      expect(editor.card('panne')!.links, isEmpty);
      expect(find.text('Kommt der Bus noch?'), findsNothing);
    });

    testWidgets('notes lead to the notebook, a new one is linked', (
      tester,
    ) async {
      final (editor, desk, opened) = await open(
        tester,
        ref: 'card:fahrgast',
        size: phone,
      );
      await tap(tester, find.text('Warum merkt niemand den Fahrgast?'));
      expect((desk.page.value, opened.last), ('frage', 'notebook'));
      // The page over the editor has made way.
      expect(find.byType(StoryPageHead), findsNothing);
      desk.figure.value = 'card:fahrgast';
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const ValueKey('figure-note')));
      final page = editor.story.pages.first;
      expect(page.links, ['card:fahrgast']);
      expect(page.id, desk.page.value);
    });

    testWidgets('a note in the margin of the role is written and done', (
      tester,
    ) async {
      final (editor, _, _) = await open(tester, ref: 'role:KIND');
      await choose(tester, 'Mehr zu KIND', 'Randnotiz …');
      await tester.enterText(find.byType(TextField).last, 'Wirklich da?');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Anfügen'));
      await tester.pumpAndSettle();
      expect(editor.source.notes.single.target, 'KIND');
      expect(find.text('Wirklich da?'), findsOneWidget);
      await tap(tester, find.byTooltip('Erledigt'));
      expect(editor.source.notes.single.done, isTrue);
      expect(find.text('Wirklich da?'), findsNothing);
    });
  });

  group('the lines', () {
    testWidgets('show who it meets, the cues and lead to the place', (
      tester,
    ) async {
      final (_, _, opened) = await open(
        tester,
        ref: 'role:MARTA',
        size: const Size(1200, 2600),
      );
      expect(find.text('PAUL: 1–3'), findsOneWidget);
      const line = 'Der hilft beim Umzug von Frau Kröger.';
      expect(find.text(line, findRichText: true), findsOneWidget);
      expect(find.textContaining('Und wer nicht mitfährt?'), findsNothing);
      await tester.tap(find.text('Stichworte'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Und wer nicht mitfährt?'), findsOneWidget);
      // Only the scene both are in.
      await tester.tap(find.text('KIND: 3'));
      await tester.pumpAndSettle();
      expect(find.text(line, findRichText: true), findsNothing);
      await tester.tap(
        find.text('Seit wann bist du denn hier?', findRichText: true),
      );
      await tester.tap(find.text('Szene 3 · An der Haltestelle'));
      await tester.pumpAndSettle();
      expect(opened, [startsWith('block:'), 'scene:s3']);
    });

    testWidgets('on a phone the way to a line leaves the page', (tester) async {
      final (_, _, opened) = await open(tester, size: phone);
      await tester.tap(row('role:WIRT'));
      await tester.pumpAndSettle();
      expect(find.byType(StoryPageHead), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining('Letzte Runde', findRichText: true),
        300,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView).last,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Letzte Runde', findRichText: true));
      await tester.pumpAndSettle();
      expect(opened, ['block:b9']);
      expect(find.byType(StoryPageHead), findsNothing);
      expect(row('role:WIRT'), findsOneWidget);
    });

    testWidgets('text written without a connection counts at once', (
      tester,
    ) async {
      setDevice(tester, const Size(1000, 2400));
      final device = session.Device(
        session.ScriptServer(session.teaPlay()),
        'Sebastian',
      );
      final editor = await tester.open(device);
      final desk = storyDesk(editor)..figure.value = 'role:otto';
      await tester.pumpWidget(page(desk));
      await tester.pass(1);
      device.trouble = session.Trouble.offline;
      editor.updateBlock('b3', text: 'Dann eben kalt.');
      await tester.pass(3);
      expect(editor.saveState, SaveState.offline);
      expect(find.text('Dann eben kalt.', findRichText: true), findsOneWidget);
      await tester.enterText(about, 'Trinkt lieber Kaffee.');
      await tester.pass(.5);
      expect(editor.source.roles[1].description, 'Trinkt lieber Kaffee.');
      await tester.pumpWidget(const SizedBox());
      await tester.close(editor);
    });
  });

  testWidgets('in a large story a letter builds neither rows nor lines', (
    tester,
  ) async {
    final watch = Stopwatch()..start();
    final (editor, _, _) = await open(
      tester,
      ref: 'role:r1',
      size: const Size(1440, 900),
      editor: bigStory(),
    );
    // Far from what it takes, but a busy machine is slow.
    expect(watch.elapsed, lessThan(const Duration(seconds: 30)));
    expect(find.textContaining('400 Zeilen'), findsWidgets);
    // Rows and lines out of sight are not there.
    expect(find.byType(SheetRow).evaluate().length, lessThan(25));
    await tester.scrollUntilVisible(
      find.text('Alle Zeilen'),
      400,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView).last,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Satz ', findRichText: true).evaluate().length,
      inInclusiveRange(3, 40),
    );

    final built = <String>[];
    debugOnRebuildDirtyWidget = (element, _) =>
        built.add('${element.widget.runtimeType}');
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    final before = '${editor.story.figures.first.text}|';
    for (final field in ['want', 'text']) {
      for (var i = 0; i < 10; i++) {
        editor.writeFigure('role:r1', {field: 'Wort $i'});
        await tester.pump();
      }
    }
    debugOnRebuildDirtyWidget = null;
    expect(before, '|');
    expect(editor.story.figures.first.text, 'Wort 9');
    expect(built, isNotEmpty);
    expect(built, isNot(contains('SheetRow')));
    expect(built, isNot(contains('_LineRow')));
    await tester.pumpAndSettle();
  });

  group('every page', () {
    for (final (what, ref) in [
      ('The list of characters', null),
      ('The sheet of a role', 'role:MARTA'),
      ('The empty sheet of a role', 'role:WIRT'),
      ('The sheet of an idea', 'card:fahrgast'),
    ]) {
      testPage(what, (tester, brightness) async {
        final editor = storyEditor()
          ..link('panne', 'role:MARTA')
          ..link('recherche', 'role:MARTA')
          ..writeFigure('role:MARTA', {'color': 'teal', 'job': 'Floristin'});
        await tester.pumpWidget(
          page(storyDesk(editor)..figure.value = ref, brightness),
        );
        return () {};
      });
    }

    for (final (size, scale) in [
      (const Size(1440, 900), 1.0),
      (const Size(1000, 700), 1.3),
      (const Size(800, 900), 1.0),
      (const Size(768, 1024), 2.0),
      (const Size(844, 390), 1.0),
      (const Size(390, 844), 1.3),
    ]) {
      testWidgets('fits ${size.width.round()} at $scale', (tester) async {
        setDevice(tester, size, textScale: scale);
        final desk = storyDesk(storyEditor()..link('panne', 'role:MARTA'));
        await tester.pumpWidget(page(desk));
        for (final ref in ['role:MARTA', 'card:fahrgast']) {
          desk.figure.value = ref;
          await tester.pumpAndSettle();
          for (var i = 0; i < 3; i++) {
            expect(tester.takeException(), isNull);
            expect(brokenWords(tester), isEmpty);
            await tester.drag(
              find.byType(CustomScrollView).last,
              Offset(0, -size.height * .7),
            );
            await tester.pumpAndSettle();
          }
        }
      });
    }
  });

  group('pictures', () {
    for (final (name, size, scale, brightness) in [
      ('wide', const Size(1440, 900), 1.0, Brightness.light),
      ('dark', const Size(1440, 900), 1.0, Brightness.dark),
      ('phone', const Size(390, 844), 1.0, Brightness.light),
      ('small', const Size(320, 640), 2.0, Brightness.light),
    ]) {
      testWidgets(name, (tester) async {
        setDevice(tester, size, textScale: scale);
        final editor = storyEditor()
          ..link('panne', 'role:MARTA')
          ..link('bank', 'role:MARTA')
          ..link('linie', 'role:MARTA')
          ..link('recherche', 'role:MARTA')
          ..addNote(
            on: NoteTarget.role,
            target: 'MARTA',
            text: 'Lacht sie am Ende?',
          )
          ..writeFigure('role:MARTA', {
            'color': 'teal',
            'guest': 'Clara Beispiel',
          })
          ..writeFigure('role:PAUL', {'color': 'red'})
          ..writeFigure('card:fahrgast', {'color': 'violet'});
        final desk = storyDesk(editor);
        await tester.pumpWidget(page(desk, brightness));
        await tester.pumpAndSettle();
        await shoot(tester, '$name-list');
        for (final (ref, who) in [
          ('role:MARTA', 'marta'),
          ('card:fahrgast', 'idea'),
          ('role:WIRT', 'empty'),
        ]) {
          desk.figure.value = ref;
          await tester.pumpAndSettle();
          for (var i = 1; i <= 4; i++) {
            await shoot(tester, '$name-$who-$i');
            await tester.drag(
              find.byType(CustomScrollView).last,
              Offset(0, -size.height * .75),
            );
            await tester.pumpAndSettle();
          }
        }
        expect(tester.takeException(), isNull);
      });
    }
  });
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/features/script_editor/domain/script_ops.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/story_card.dart';
import 'package:theater_app/features/script_editor/domain/story/story_edits.dart';
import 'package:theater_app/features/script_editor/state/script_editor_session.dart';
import 'package:theater_app/features/script_editor/ui/actions/edit_dialogs.dart';
import 'package:theater_app/features/script_editor/ui/desk/writing_desk.dart';
import 'package:theater_app/features/script_editor/ui/dialogs/text_conflicts_dialog.dart';
import 'package:theater_app/features/script_editor/ui/manuscript/conflict_card.dart';
import 'package:theater_app/features/script_editor/ui/manuscript/manuscript_view.dart';
import 'package:theater_app/features/script_editor/ui/planning/notes_panel.dart';
import 'package:theater_app/features/script_editor/ui/workspace/editor_workspace.dart';

import 'probentag_fixture.dart' show loadRoboto, setDevice;
import 'script_editor_session_fixture.dart';
import 'script_editor_ui_keyboard.dart';

/// Texts that were not taken over, as the pages show them.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('de');
    await loadRoboto();
  });

  late ScriptServer server;
  late ScriptEditorSession editor;

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1440, 900),
    double scale = 1,
    Widget? home,
  }) async {
    setDevice(tester, size);
    server = ScriptServer(
      teaPlay(
        notes: const [
          SourceNote(
            id: 'n1',
            on: NoteTarget.block,
            target: 'b2',
            text: 'Pointe schärfen',
          ),
        ],
      ),
    );
    editor = await tester.open(Device(server, 'Leo'));
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.light),
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          minScaleFactor: scale,
          child: child!,
        ),
        home: home ?? EditorWorkspace(editor: editor, title: 'Tee'),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> quit(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.close(editor);
    await tester.pump(const Duration(seconds: 2));
  }

  /// Leo writes about a scene that changes and one that goes.
  Future<void> clash(WidgetTester tester) async {
    editor
      ..updateScene('s1', title: 'Beim Tee', summary: 'Es ist kalt.')
      ..updateScene('s2', summary: 'Der Gast bringt Kuchen.');
    server.change([
      const UpdateOp(
        EntryType.scene,
        's1',
        rev: 1,
        set: {'title': 'Am Nachmittag', 'summary': 'Es ist warm.'},
      ),
      const SceneDelete('s2'),
    ]);
    await tester.pass(5);
    await tester.pumpAndSettle();
  }

  final cards = find.byWidgetPredicate(
    (w) => w is Padding && '${w.key}'.contains('text-conflict-'),
  );
  Finder inCard(int index, String label) =>
      find.descendant(of: cards.at(index), matching: find.text(label));

  testWidgets('Alle stehen zur Wahl, der ohne Platz zum Kopieren', (
    tester,
  ) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add('${(call.arguments as Map)['text']}');
        }
        return null;
      },
    );
    await open(tester);
    expect(find.byType(TextConflictsBar), findsNothing);
    await clash(tester);
    expect(
      find.text('3 Texte von dir stehen nicht im Drehbuch.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Ansehen'));
    await tester.pumpAndSettle();
    expect(cards, findsNWidgets(3));
    expect(inCard(0, 'Szene 1 – Am Nachmittag, Titel'), findsOneWidget);
    expect(inCard(1, 'Es ist kalt.'), findsOneWidget);
    expect(inCard(1, 'Es ist warm.'), findsOneWidget);
    expect(inCard(2, 'Szene 2 – Der Gast, Inhalt'), findsOneWidget);
    expect(inCard(2, 'Diese Szene gibt es nicht mehr.'), findsOneWidget);
    expect(inCard(2, 'Meinen Text nehmen'), findsNothing);

    await tester.tap(inCard(2, 'Kopieren'));
    await tester.pumpAndSettle();
    expect(copied, ['Der Gast bringt Kuchen.']);
    expect(inCard(2, 'Kopiert'), findsOneWidget);

    await tester.tap(inCard(0, 'Meinen Text nehmen'));
    await tester.pumpAndSettle();
    expect(cards, findsNWidgets(2));
    await tester.tap(inCard(0, 'Anderen lassen'));
    await tester.pumpAndSettle();
    await tester.tap(inCard(0, 'Verwerfen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(cards, findsOneWidget);
    await tester.tap(inCard(0, 'Verwerfen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Verwerfen').last);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(TextConflictsBar), findsNothing);
    await tester.pass(3);
    final scene = server.model.scene('s1')!;
    expect((scene.title, scene.summary), ('Beim Tee', 'Es ist warm.'));
    await quit(tester);
  });

  testWidgets('Eine offene Wahl in der Story hält das Veröffentlichen nicht '
      'auf', (tester) async {
    await open(tester);
    editor
      ..updateBlock('b1', text: 'Ida deckt.')
      ..writeConcept({'logline': 'Ein Gast bleibt zu lange.'});
    server.change([
      CardInsert(
        StoryCard.of(
          CardKind.concept,
          id: conceptId,
          fields: const {'logline': 'Niemand will Tee.'},
        ),
      ),
    ]);
    await tester.pass(5);
    await tester.pumpAndSettle();
    expect(editor.textConflicts.single.type, EntryType.card);
    await tester.tap(find.text('Veröffentlichen'));
    await tester.pass(1);
    await tester.pumpAndSettle();
    final publish = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.widgetWithText(FilledButton, 'Veröffentlichen'),
    );
    expect(tester.widget<FilledButton>(publish).onPressed, isNotNull);
    await tester.tap(publish);
    await tester.pass(2);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(editor.isDraft, isFalse);
    // Still there to decide.
    expect(editor.textConflicts, hasLength(1));
    await quit(tester);
  });

  testWidgets('Vor dem Veröffentlichen muss die Wahl getroffen sein', (
    tester,
  ) async {
    await open(tester);
    editor.updateBlock('b1', text: 'Ida deckt.');
    await clash(tester);
    await tester.tap(find.text('Veröffentlichen'));
    await tester.pass(1);
    await tester.pumpAndSettle();
    final publish = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.widgetWithText(FilledButton, 'Veröffentlichen'),
    );
    expect(tester.widget<FilledButton>(publish).onPressed, isNull);
    // The one without a place is in nobody's way.
    expect(
      find.text('2 Texte von dir stehen nicht im Drehbuch.'),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Ansehen'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(inCard(0, 'Meinen Text nehmen'));
    await tester.pumpAndSettle();
    await tester.tap(inCard(0, 'Meinen Text nehmen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Schließen'));
    await tester.pumpAndSettle();
    await tester.pass(2);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(publish).onPressed, isNotNull);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    await quit(tester);
  });

  group('Die Zeile unter dem Cursor', () {
    final desktop = TargetPlatformVariant.only(TargetPlatform.linux);
    final phone = TargetPlatformVariant.only(TargetPlatform.android);
    late Typist typist;

    WritingDesk desk(WidgetTester tester) =>
        tester.widget<ManuscriptView>(find.byType(ManuscriptView)).desk;
    String shown(WidgetTester tester) => desk(tester).text.line;

    Future<void> write(WidgetTester tester, String id, {int? offset}) async {
      typist = Typist(tester);
      desk(tester).write(WritingPlace(id), offset: offset);
      await tester.pumpAndSettle();
      expect(desk(tester).field.hasFocus, isTrue);
    }

    Future<void> others(WidgetTester tester, List<ScriptOp> ops) async {
      server.change(ops, by: 'Ida');
      await tester.pass(4);
      await tester.pumpAndSettle();
    }

    UpdateOp says(String id, String text) => UpdateOp(
      EntryType.block,
      id,
      rev: server.model.block(id)!.rev,
      set: {'text': text},
    );

    testWidgets('Sie zeigt gleich, was andere schreiben', (tester) async {
      await open(tester);
      await write(tester, 'b2', offset: 7);
      await others(tester, [says('b2', 'Der Tee ist eiskalt.')]);
      expect(shown(tester), 'Der Tee ist eiskalt.');
      expect(desk(tester).text.extent, 7);
      await typist.type('!');
      await tester.pass(3);
      expect(server.model.block('b2')!.text, 'Der Tee! ist eiskalt.');
      expect(editor.conflicts, isEmpty);

      // Deleted, the caret goes to the next line.
      await others(tester, [
        const BlockDelete(['b2']),
      ]);
      expect(desk(tester).place, const WritingPlace('b3'));
      expect(shown(tester), 'Dann trink ihn schnell.');
      await quit(tester);
    }, variant: desktop);

    testWidgets('Auch wenn die Tastatur gerade ein Wort zusammensetzt', (
      tester,
    ) async {
      await open(tester, size: const Size(390, 844));
      await write(tester, 'b2');
      Future<void> compose(String word) {
        final before = typist.value.text;
        return typist.send(
          TextEditingValue(
            text: before + word,
            selection: TextSelection.collapsed(
              offset: before.length + word.length,
            ),
            composing: TextRange(
              start: before.length,
              end: before.length + word.length,
            ),
          ),
        );
      }

      await typist.type(' ');
      await compose('Leider');
      await tester.pass(3);
      expect(desk(tester).text.composing, isTrue);
      expect(server.model.block('b2')!.text, 'Der Tee ist kalt. Leider');
      await others(tester, [says('b2', 'Der Tee ist lauwarm. Leider')]);
      expect(shown(tester), 'Der Tee ist lauwarm. Leider');
      await typist.type('.');
      await tester.pass(3);
      expect(server.model.block('b2')!.text, 'Der Tee ist lauwarm. Leider.');
      await quit(tester);
    }, variant: phone);

    testWidgets('Ein angefangenes Zeichen am Rechner überschreibt nichts', (
      tester,
    ) async {
      await open(tester);
      await write(tester, 'b2');
      typist.value = desk(tester).text.value;
      final before = typist.value.text;
      Future<void> put(String end, {bool composing = false}) => typist.send(
        TextEditingValue(
          text: before + end,
          selection: TextSelection.collapsed(offset: before.length + 1),
          composing: composing
              ? TextRange(start: before.length, end: before.length + 1)
              : TextRange.empty,
        ),
      );
      await put('´', composing: true);
      await tester.pass(3);
      await others(tester, [says('b2', 'Ihr Text')]);
      expect(shown(tester), '$before´');
      await put('é');
      await tester.pass(3);
      expect(server.model.block('b2')!.text, 'Ihr Text');
      expect(editor.conflicts.single.mine.text, '$beforeé');
      await quit(tester);
    }, variant: desktop);

    testWidgets(
      '„Andere übernehmen“ gilt sofort, und es fragt nicht wieder',
      (tester) async {
        await open(tester);
        await write(tester, 'b2');
        server.change([says('b2', 'Der Tee ist lauwarm.')], by: 'Ida');
        await typist.type(' Leider');
        await tester.pass(4);
        await tester.pumpAndSettle();
        expect(find.byType(ConflictCard), findsOneWidget);
        expect(
          find.text(
            'Ida hat diese Zeile zur selben Zeit geändert. Welche Fassung '
            'bleibt?',
          ),
          findsOneWidget,
        );
        expect(find.text('Entscheidung offen'), findsOneWidget);
        expect(find.textContaining('Gespeichert'), findsNothing);

        // One's own version keeps up with what is typed.
        await typist.type(' doch');
        await tester.pumpAndSettle();
        Finder inCard(String text) => find.descendant(
          of: find.byType(ConflictCard),
          matching: find.text(text),
        );
        expect(inCard('Der Tee ist kalt. Leider doch'), findsOneWidget);
        expect(inCard('Der Tee ist lauwarm.'), findsOneWidget);
        expect(desk(tester).field.hasFocus, isTrue);

        await tester.tap(find.text('Andere übernehmen'));
        await tester.pumpAndSettle();
        expect(find.byType(ConflictCard), findsNothing);
        expect(shown(tester), 'Der Tee ist lauwarm.');
        expect(desk(tester).place, const WritingPlace('b2'));
        await typist.type('!');
        await tester.pass(4);
        await tester.pumpAndSettle();
        expect(find.byType(ConflictCard), findsNothing);
        expect(find.textContaining('Gespeichert'), findsOneWidget);
        expect(server.model.block('b2')!.text, 'Der Tee ist lauwarm.!');
        await quit(tester);
      },
      variant: desktop,
    );

    testWidgets('„Ausgabe zurückholen“ lässt nichts Altes stehen', (
      tester,
    ) async {
      await open(tester);
      editor.updateBlock('b3', text: 'Trink aus.');
      final id = editor.insertBlock(
        sceneId: 's1',
        after: 'b3',
        kind: BlockKind.direction,
        text: 'Sie trinkt.',
      );
      await tester.pass(3);
      await write(tester, 'b3');
      await tester.during(editor.restore(1));
      await tester.pumpAndSettle();
      expect(shown(tester), 'Dann trink ihn schnell.');

      await tester.during(editor.restoreBackup(1));
      await tester.pumpAndSettle();
      await write(tester, id);
      await tester.during(editor.restore(1));
      await tester.pumpAndSettle();
      expect(editor.block(id).value, isNull);
      expect(desk(tester).place, const WritingPlace('b4'));
      expect(shown(tester), 'Kalter Tee wird nicht wärmer.');
      expect(find.text('Sie trinkt.'), findsNothing);
      await quit(tester);
    }, variant: desktop);
  });

  testWidgets('Umbenennen zeigt, wo sich etwas ändert, und nennt beide Namen', (
    tester,
  ) async {
    await open(tester);
    editor.updateBlock('b5', text: 'Onkel Otto lacht. Ottos Hut fällt.');
    await tester.pumpAndSettle();
    final desk = tester
        .widget<ManuscriptView>(find.byType(ManuscriptView))
        .desk;
    final dialog = editRole(
      tester.element(find.byType(ManuscriptView)),
      desk,
      editor.source.roles.firstWhere((r) => r.id == 'otto'),
    );
    await tester.pumpAndSettle();
    final name = find.widgetWithText(TextField, 'Name im Drehbuch');
    await tester.enterText(name, 'Karl');
    await tester.pumpAndSettle();
    expect(
      find.text('Auch in Regie und Cues ersetzen, an 2 Stellen'),
      findsOneWidget,
    );
    await tester.enterText(name, 'Onkel Otto');
    await tester.pumpAndSettle();
    expect(
      find.text('Auch in Regie und Cues ersetzen, an einer Stelle'),
      findsOneWidget,
    );
    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();
    await dialog;
    expect(
      editor.block('b5').value!.text,
      'Onkel Otto lacht. Onkel Ottos Hut fällt.',
    );
    expect(
      find.text(
        'OTTO heißt jetzt ONKEL OTTO, auch an einer Stelle in Regie und Cues',
      ),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 10));
    await quit(tester);
  });

  testWidgets('Nichts läuft über, klein oder groß', (tester) async {
    for (final (size, scale) in [
      (const Size(320, 640), 1.0),
      (const Size(360, 740), 2.0),
      (const Size(844, 390), 1.3),
      (const Size(1300, 800), 1.6),
    ]) {
      await open(tester, size: size, scale: scale);
      await clash(tester);
      expect(tester.takeException(), isNull, reason: '$size x$scale');
      await tester.tap(find.text('Ansehen'));
      await tester.pumpAndSettle();
      expect(cards, findsNWidgets(3));
      expect(tester.takeException(), isNull, reason: 'Dialog $size x$scale');
      await tester.tap(find.text('Schließen'));
      await tester.pumpAndSettle();
      await quit(tester);
    }
  });

  testWidgets('Der Titel ändert sich, während sein Dialog offen ist', (
    tester,
  ) async {
    await open(tester);
    final desk = tester
        .widget<ManuscriptView>(find.byType(ManuscriptView))
        .desk;
    final dialog = editScene(
      tester.element(find.byType(ManuscriptView)),
      desk,
      editor.source.scenes.first,
    );
    await tester.pumpAndSettle();
    server.change([
      const UpdateOp(
        EntryType.scene,
        's1',
        rev: 1,
        set: {'title': 'Am Nachmittag', 'number': '1a'},
      ),
    ]);
    await tester.pass(4);
    await tester.enterText(find.widgetWithText(TextField, 'Titel'), 'Beim Tee');
    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();
    await dialog;
    await tester.pass(3);
    // The number was left alone and stays as the other one wrote it.
    expect(server.model.scene('s1')!.number, '1a');
    final conflict = editor.textConflicts.single;
    expect((conflict.mine, conflict.theirs), ('Beim Tee', 'Am Nachmittag'));
    await tester.pump(const Duration(seconds: 2));
    await quit(tester);
  });

  testWidgets('Die Notiz wird gelöscht, während ich in ihr schreibe', (
    tester,
  ) async {
    await open(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.light),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: editor,
            builder: (context, _) => NotesPanel(editor: editor),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Randnotiz bearbeiten oder löschen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bearbeiten'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Pointe schärfen'),
      'Pointe ganz anders',
    );
    server.change([const NoteDelete('n1')]);
    await tester.pass(5);
    await tester.pumpAndSettle();
    expect(editor.textConflicts.single.mine, 'Pointe ganz anders');
    expect(editor.textConflicts.single.theirs, isNull);
    await quit(tester);
  });
}

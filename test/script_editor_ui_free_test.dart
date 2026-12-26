import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/features/script_editor/domain/free/free_text.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/ui/desk/line_text.dart';
import 'package:theater_app/features/script_editor/ui/desk/writing_desk.dart';
import 'package:theater_app/features/script_editor/ui/free/free_choice.dart';
import 'package:theater_app/features/script_editor/ui/free/free_sheet.dart';
import 'package:theater_app/features/script_editor/ui/line_look.dart';
import 'package:theater_app/features/script_editor/ui/manuscript/manuscript_list.dart';
import 'package:theater_app/features/script_editor/ui/manuscript/manuscript_view.dart';
import 'package:theater_app/features/script_editor/ui/manuscript/scene_rows.dart';

import 'probentag_fixture.dart' show loadRoboto, setDevice;
import 'script_editor_ui_keyboard.dart';
import 'script_editor_ui_memory.dart';

const harbourText =
    'Ein Steg im Nebel. Eine Laterne geht an.\n'
    '\n'
    'MIRA: Hörst du das?\n'
    'JONAS: Nur die Möwen.';

/// Two scenes written freely, one of them without a title, and between them
/// one in lines.
ScriptSource harbour({String first = harbourText}) => ScriptSource(
  productionId: 'hafen',
  roles: const [
    SourceRole(id: 'mira', name: 'MIRA'),
    SourceRole(id: 'jonas', name: 'JONAS'),
  ],
  scenes: [
    SourceScene(id: 's1', number: '1', draft: first),
    const SourceScene(id: 's2', number: '2', title: 'Am Kiosk'),
    const SourceScene(
      id: 's3',
      number: '3',
      title: 'Die Fähre',
      draft: 'Alle warten.\nKeiner sagt etwas.',
    ),
  ],
  blocks: const [
    SourceBlock(
      id: 'b1',
      sceneId: 's2',
      kind: BlockKind.dialogue,
      roles: ['mira'],
      text: 'Zwei Kaffee, bitte.',
    ),
    SourceBlock(
      id: 'b2',
      sceneId: 's2',
      kind: BlockKind.direction,
      text: 'Der Rollladen fällt.',
    ),
    SourceBlock(
      id: 'b3',
      sceneId: 's2',
      kind: BlockKind.lighting,
      text: 'Es wird Nacht.',
    ),
  ],
);

const _blank = ScriptSource(
  productionId: 'neu',
  roles: [],
  scenes: [SourceScene(id: 's1', number: '1')],
  blocks: [],
);

WritingPlace sheet(String scene) => WritingPlace(scene, LinePart.sheet);

void main() {
  setUpAll(loadRoboto);

  late MemoryEditor editor;
  late WritingDesk desk;
  late ManuscriptListController list;
  late Typist typist;
  late List<String> notices;

  Future<void> open(
    WidgetTester tester, {
    ScriptSource? source,
    Size size = const Size(1100, 800),
    bool touch = false,
    bool freely = true,
    double scale = 1,
    Widget Function(BuildContext context, String scene)? status,
  }) async {
    setDevice(tester, size);
    typist = Typist(tester);
    notices = [];
    final script = MemoryEditor(source ?? harbour(), isDraft: true);
    final table = WritingDesk(script, touch: touch, freely: freely)
      ..structureStatus = status
      ..onNotice = (message, {undoable = false}) => notices.add(message);
    final view = ManuscriptListController();
    addTearDown(() {
      table.dispose();
      view.dispose();
      script.dispose();
    });
    (editor, desk, list) = (script, table, view);
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.light),
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          minScaleFactor: scale,
          child: child!,
        ),
        home: Scaffold(
          body: ManuscriptView(
            desk: desk,
            list: list,
            title: 'Am Hafen',
            summary: () => '',
            summaryChanged: editor.structure,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> press(
    LogicalKeyboardKey key, {
    bool shift = false,
    bool control = false,
  }) => typist.press(key, shift: shift, control: control);

  String draft(String id) => editor.draft(id).value;
  List<String> order() => [for (final s in editor.source.scenes) s.id];

  /// Where the caret stands in the view.
  double caretY(WidgetTester tester) {
    final field = tester
        .state<EditableTextState>(find.byType(EditableText))
        .renderEditable;
    final caret = field.getLocalRectForCaret(desk.text.selection.extent);
    return list.toView(field.localToGlobal(caret.center)).dy;
  }

  group('Writing', () {
    testWidgets('a blank page takes text as it is typed', (tester) async {
      await open(tester, source: _blank);
      expect(desk.isSheet('s1'), isTrue);
      expect(find.byType(VacantRow), findsNothing);
      expect(find.text('Hier losschreiben', findRichText: true), findsOne);
      desk.write(sheet('s1'));
      await tester.pump();
      await typist.type('ANNA: Kalt. (friert) / nichts');
      await press(LogicalKeyboardKey.enter);
      await press(LogicalKeyboardKey.enter);
      await typist.type('LICHT: aus');
      expect(draft('s1'), 'ANNA: Kalt. (friert) / nichts\n\nLICHT: aus');
      expect(editor.source.blocks, isEmpty);
      expect(editor.source.roles, isEmpty);
      expect(desk.menu.value, isNull);
      expect(tester.testTextInput.isVisible, isTrue);
    });

    testWidgets('a tab stays one, and leads nowhere', (tester) async {
      await open(tester, source: _blank);
      desk.write(sheet('s1'));
      await tester.pump();
      await typist.type('MIRA');
      final before = caretX(tester);
      await press(LogicalKeyboardKey.tab);
      await typist.type('Komm.');
      expect(draft('s1'), 'MIRA\tKomm.');
      expect(caretX(tester) - before, greaterThan(50));
      desk.rest();
      await tester.pump();
      final resting = tester.widget<RichText>(
        find.descendant(
          of: find.byType(FreeSheet),
          matching: find.byType(RichText),
        ),
      );
      expect(resting.text.toPlainText(), 'MIRA\tKomm.');
    });

    testWidgets('a click puts the caret where it lands, also below the text', (
      tester,
    ) async {
      await open(tester);
      final text = find.textContaining('Ein Steg', findRichText: true);
      await tester.tapAt(
        tester.getTopLeft(text) + const Offset(1, 12),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(desk.place, sheet('s1'));
      expect(desk.text.extent, 0);
      desk.rest();
      await tester.pump();
      await tester.tapAt(
        tester.getBottomLeft(find.byType(FreeSheet).first) +
            const Offset(400, -4),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(desk.place, sheet('s1'));
      expect(desk.text.extent, harbourText.length);
    });

    testWidgets('dragging selects from a page at rest', (tester) async {
      await open(tester);
      final at = tester.getTopLeft(
        find.textContaining('Ein Steg', findRichText: true),
      );
      final mouse = await tester.startGesture(
        at + const Offset(1, 12),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await mouse.moveTo(at + const Offset(600, 14));
      await mouse.moveTo(at + const Offset(2, 25.5 * 2 + 12));
      await mouse.up();
      await tester.pump();
      expect(desk.text.start, 0);
      expect(desk.text.end, harbourText.indexOf('MIRA'));
      expect(desk.chosen, isEmpty);
    });

    testWidgets('three clicks select the paragraph', (tester) async {
      await open(tester);
      final at =
          tester.getTopLeft(
            find.textContaining('Ein Steg', findRichText: true),
          ) +
          const Offset(20, 25.5 * 2 + 12);
      for (var i = 0; i < 3; i++) {
        await tester.tapAt(at, kind: PointerDeviceKind.mouse);
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pump(const Duration(milliseconds: 20));
      final TextSelection(:start, :end) = desk.text.selection;
      expect(harbourText.substring(start, end), 'MIRA: Hörst du das?');
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a long page can be written in the middle', (tester) async {
      final long = [
        for (var i = 1; i <= 300; i++) 'Absatz $i: Der Wind dreht noch einmal.',
      ].join('\n');
      await open(tester, source: harbour(first: long));
      desk.write(sheet('s1'), offset: long.indexOf('Absatz 200'));
      await tester.pumpAndSettle();
      expect(caretY(tester), inInclusiveRange(0, 800));
      final before = caretY(tester);
      await typist.type('Neu. ');
      expect(draft('s1'), contains('\nNeu. Absatz 200'));
      expect(caretY(tester), closeTo(before, 1));
      // Down over many lines the caret stays in view.
      for (var i = 0; i < 40; i++) {
        await press(LogicalKeyboardKey.arrowDown);
      }
      await tester.pumpAndSettle();
      expect(desk.place, sheet('s1'));
      expect(caretY(tester), inInclusiveRange(0, 800));
      expect(
        desk.text.line.substring(0, desk.text.extent),
        contains('Absatz 239'),
      );
      await press(LogicalKeyboardKey.pageUp);
      await tester.pumpAndSettle();
      expect(caretY(tester), inInclusiveRange(0, 800));
      expect(desk.text.extent, lessThan(long.indexOf('Absatz 225')));
    });

    testWidgets('more than fits on a page is not taken', (tester) async {
      await open(tester, source: harbour(first: 'x' * (freeTextLimit - 2)));
      desk.write(sheet('s1'));
      await tester.pump();
      desk.insertText('zu viel');
      await tester.pump();
      expect(draft('s1').length, freeTextLimit - 2);
      expect(notices.single, contains('passt nicht auf ein Blatt'));
      desk.insertText('ok');
      expect(draft('s1').length, freeTextLimit);
    });
  });

  group('Keys', () {
    testWidgets('arrows lead over pages, titles and lines', (tester) async {
      await open(tester);
      desk.write(sheet('s1'));
      await tester.pump();
      await press(LogicalKeyboardKey.arrowDown);
      expect(desk.place, const WritingPlace('s2', LinePart.title));
      desk.write(const WritingPlace('b3'));
      await tester.pump();
      await press(LogicalKeyboardKey.arrowDown);
      expect(desk.place, const WritingPlace('s3', LinePart.title));
      await press(LogicalKeyboardKey.arrowDown);
      expect(desk.place, sheet('s3'));
      expect(desk.text.extent, lessThan('Alle warten.'.length + 1));
      await press(LogicalKeyboardKey.arrowDown);
      expect(desk.place, sheet('s3'));
      expect(desk.text.extent, greaterThan('Alle warten.'.length));
      await press(LogicalKeyboardKey.arrowUp);
      await press(LogicalKeyboardKey.arrowUp);
      await press(LogicalKeyboardKey.arrowUp);
      expect(desk.place, const WritingPlace('b3'));
      // The first scene has no title to stop at.
      desk.write(const WritingPlace('s2', LinePart.title), offset: 0);
      await tester.pump();
      await press(LogicalKeyboardKey.arrowLeft);
      expect(desk.place, sheet('s1'));
      expect(desk.text.extent, harbourText.length);
      await press(LogicalKeyboardKey.home, control: true);
      expect(desk.place, sheet('s1'));
      expect(desk.text.extent, 0);
      await press(LogicalKeyboardKey.end, control: true);
      expect(desk.place, sheet('s3'));
    });

    testWidgets('Enter goes on after the title, Shift+Tab back to it', (
      tester,
    ) async {
      await open(tester);
      desk.write(sheet('s1'), offset: 0);
      await tester.pump();
      await press(LogicalKeyboardKey.tab, shift: true);
      expect(desk.place, const WritingPlace('s1', LinePart.title));
      await tester.pump();
      await typist.type('Nacht: Am Steg');
      expect(editor.source.scenes.first.title, 'Nacht: Am Steg');
      await press(LogicalKeyboardKey.enter);
      expect(desk.place, sheet('s1'));
      expect(desk.text.extent, 0);
      expect(draft('s1'), harbourText);
    });

    testWidgets('Ctrl+Enter puts what follows on a page of its own', (
      tester,
    ) async {
      await open(tester);
      desk.write(sheet('s1'), offset: harbourText.indexOf('JONAS'));
      await tester.pump();
      await press(LogicalKeyboardKey.enter, control: true);
      final [_, added, ...] = order();
      expect(
        draft('s1'),
        'Ein Steg im Nebel. Eine Laterne geht an.\n\nMIRA: Hörst du das?',
      );
      expect(draft(added), 'JONAS: Nur die Möwen.');
      expect(desk.place, sheet(added));
      expect(desk.text.extent, 0);
      await press(LogicalKeyboardKey.keyZ, control: true);
      expect(order(), ['s1', 's2', 's3']);
      expect(draft('s1'), harbourText);
      expect(desk.place, sheet('s1'));
      await press(LogicalKeyboardKey.keyZ, control: true, shift: true);
      // And Backspace draws it up again.
      desk.write(sheet(order()[1]), offset: 0);
      await tester.pump();
      await press(LogicalKeyboardKey.backspace);
      expect(order(), ['s1', 's2', 's3']);
      expect(draft('s1'), harbourText);
      expect(desk.place, sheet('s1'));
      expect(desk.text.extent, harbourText.indexOf('JONAS'));
    });

    testWidgets('Ctrl+Enter at the beginning makes room above', (tester) async {
      await open(tester);
      desk.write(sheet('s3'), offset: 0);
      await tester.pump();
      await press(LogicalKeyboardKey.enter, control: true);
      expect(order(), hasLength(4));
      expect(order().last, 's3');
      expect(draft(order()[2]), isEmpty);
      expect(desk.isSheet(order()[2]), isTrue);
      expect(desk.place, sheet('s3'));
    });

    testWidgets('Backspace on a page still blank takes it away', (
      tester,
    ) async {
      await open(tester, touch: true);
      desk.write(sheet('s3'));
      await tester.pump();
      desk.newScene();
      await tester.pump();
      final added = order().last;
      expect(desk.place, sheet(added));
      await typist.type('A');
      await typist.erase();
      expect(order(), hasLength(4));
      await typist.erase();
      await tester.pump();
      expect(order(), ['s1', 's2', 's3']);
      expect(desk.place, sheet('s3'));
      expect(desk.text.extent, draft('s3').length);
    });

    testWidgets('a page is never joined to lines, nor under a title', (
      tester,
    ) async {
      await open(tester);
      desk.write(sheet('s3'), offset: 0);
      await tester.pump();
      await press(LogicalKeyboardKey.backspace);
      expect(desk.place, const WritingPlace('s3', LinePart.title));
      expect(order(), ['s1', 's2', 's3']);
      editor.updateScene('s3', title: '');
      await tester.pump();
      desk.write(sheet('s3'), offset: 0);
      await press(LogicalKeyboardKey.backspace);
      expect(desk.place, const WritingPlace('b3'));
      expect(draft('s3'), 'Alle warten.\nKeiner sagt etwas.');
      desk.write(sheet('s1'));
      await tester.pump();
      await press(LogicalKeyboardKey.delete);
      expect(order(), ['s1', 's2', 's3']);
    });

    testWidgets('Escape leaves the page, Enter comes back', (tester) async {
      await open(tester);
      desk.write(sheet('s1'), offset: 12);
      await tester.pump();
      await press(LogicalKeyboardKey.escape);
      expect(desk.place, isNull);
      expect(desk.page.hasPrimaryFocus, isTrue);
      await press(LogicalKeyboardKey.enter);
      expect(desk.place, sheet('s1'));
      expect(desk.text.extent, 12);
      expect(draft('s1'), harbourText);
    });

    testWidgets('lines are moved past a page, not onto it', (tester) async {
      await open(tester);
      desk.write(const WritingPlace('b3'));
      await tester.pump();
      await typist.press(LogicalKeyboardKey.arrowDown, alt: true);
      desk.write(const WritingPlace('b1'));
      await tester.pump();
      await typist.press(LogicalKeyboardKey.arrowUp, alt: true);
      expect(desk.linesOf('s2'), ['b1', 'b2', 'b3']);
      expect(desk.linesBeneath('s1'), isEmpty);
      expect(desk.linesBeneath('s3'), isEmpty);
      desk.dropLines(['b1'], const PageRow(RowKind.scene, 's3'));
      expect(desk.linesOf('s2'), ['b1', 'b2', 'b3']);
    });
  });

  group('Others', () {
    testWidgets('the caret stays in its word while somebody else writes', (
      tester,
    ) async {
      await open(tester);
      final at = harbourText.indexOf('Möwen');
      desk.write(sheet('s1'), offset: at);
      await tester.pumpAndSettle();
      final before = caretY(tester);
      // Above and below at once.
      editor.updateScene(
        's1',
        draft: 'Früh am Morgen.\n\n$harbourText\n\nMIRA: Und der Wind.',
      );
      await tester.pump();
      expect(desk.text.line.substring(desk.text.extent), startsWith('Möwen'));
      expect(caretY(tester), closeTo(before, 1));
      await typist.type('alten ');
      expect(draft('s1'), contains('Nur die alten Möwen.'));
      expect(draft('s1'), startsWith('Früh am Morgen.'));
    });

    testWidgets('what one reads stays in its place, too', (tester) async {
      final long = [
        for (var i = 1; i <= 200; i++) 'Absatz $i: Der Wind dreht noch einmal.',
      ].join('\n');
      await open(tester, source: harbour(first: long));
      list.scrollBy(2000);
      await tester.pump();
      double y(String text) {
        final box = tester.renderObject<RenderBox>(
          find.descendant(
            of: find.byType(FreeSheet).first,
            matching: find.byType(RichText),
          ),
        );
        final said = draft('s1');
        final painter = desk.view!.lay(said, LinePart.sheet, null);
        final caret = painter.getOffsetForCaret(
          TextPosition(offset: said.indexOf(text)),
          Rect.zero,
        );
        painter.dispose();
        return box.localToGlobal(caret).dy;
      }

      final before = y('Absatz 90:');
      editor.updateScene('s1', draft: 'Eins.\nZwei.\nDrei.\n$long');
      await tester.pump();
      expect(y('Absatz 90:'), closeTo(before, 1));
    });

    testWidgets('a page put in order elsewhere becomes lines', (tester) async {
      await open(tester);
      desk.write(sheet('s1'), offset: 5);
      await tester.pump();
      editor.together(() {
        editor
          ..insertBlock(
            sceneId: 's1',
            kind: BlockKind.dialogue,
            roles: const ['mira'],
            text: 'Hörst du das?',
          )
          ..updateScene('s1', draft: '');
      });
      await tester.pump();
      await tester.pump();
      expect(desk.isSheet('s1'), isFalse);
      expect(desk.place, WritingPlace(desk.linesOf('s1').single));
      expect(find.byType(FreeSheet), findsOneWidget);
      // Taken back, the caret returns with the text.
      await press(LogicalKeyboardKey.keyZ, control: true);
      expect(draft('s1'), harbourText);
      expect(desk.place, sheet('s1'));
    });

    testWidgets('undo leads to the page and the place in it', (tester) async {
      await open(tester);
      desk.write(sheet('s1'), offset: 0);
      await tester.pump();
      await typist.type('Früh. ');
      desk.write(sheet('s3'));
      await tester.pump();
      await press(LogicalKeyboardKey.keyZ, control: true);
      expect(desk.place, sheet('s1'));
      expect(draft('s1'), harbourText);
      expect(desk.text.extent, 0);
      await press(LogicalKeyboardKey.keyZ, control: true, shift: true);
      expect(draft('s1'), 'Früh. $harbourText');
      expect(desk.text.extent, 'Früh. '.length);
    });

    testWidgets('it can be seen who writes on a page', (tester) async {
      await open(tester);
      editor.others = const [
        EditorPresence(id: '1', name: 'Leonie', blockId: 's1'),
      ];
      await tester.pump();
      expect(find.text('Leonie'), findsOneWidget);
      desk.write(sheet('s1'));
      expect(editor.editing, 's1');
    });
  });

  group('Free or in lines', () {
    testWidgets('lines are shown as text, and kept until that changes', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.text('Frei').at(1));
      await tester.pump();
      expect(desk.isSheet('s2'), isTrue);
      expect(desk.place, sheet('s2'));
      expect(desk.text.line, freeTextOf(editor.source, 's2'));
      expect(draft('s2'), isEmpty);
      expect(editor.changes, 0);
      // The light is not on the page, but it is not gone.
      expect(desk.text.line, isNot(contains('Nacht')));
      expect(notices.single, contains('Licht, Ton'));
      // And back, as if nothing had been.
      await tester.tap(find.text('Gegliedert'));
      await tester.pump();
      expect(desk.linesOf('s2'), ['b1', 'b2', 'b3']);
      expect(editor.changes, 0);

      await tester.tap(find.text('Frei').at(1));
      await tester.pump();
      desk.write(sheet('s2'));
      await tester.pump();
      await typist.type(' Ende.');
      expect(draft('s2'), '${freeTextOf(editor.source, 's2')} Ende.');
      expect(desk.linesBeneath('s2'), ['b1', 'b2', 'b3']);
      await press(LogicalKeyboardKey.keyZ, control: true);
      expect(draft('s2'), isEmpty);
      expect(desk.place, sheet('s2'));
      expect(desk.text.line, freeTextOf(editor.source, 's2'));
    });

    testWidgets('the caret goes along from the line to the page and back', (
      tester,
    ) async {
      await open(tester);
      desk.write(const WritingPlace('b1'), offset: 5);
      await tester.pump();
      desk.writeFreely('s2');
      await tester.pump();
      expect(desk.text.line.substring(desk.text.extent), startsWith('Kaffee'));
      desk.write(sheet('s2'), offset: desk.text.line.indexOf('Rollladen'));
      await tester.pump();
      await tester.tap(find.text('Gegliedert'));
      await tester.pump();
      expect(desk.place, const WritingPlace('b2'));
    });

    testWidgets('a text of its own is put in order by somebody else', (
      tester,
    ) async {
      await open(tester);
      final asked = <String>[], chosen = <bool>[];
      desk
        ..onStructure = ((_, scene) async => asked.add(scene))
        ..onPrefer = chosen.add;
      // That is something to do, and is called so where there is a text.
      expect(find.text('Gegliedert'), findsOneWidget);
      expect(find.text('Gliedern'), findsNWidgets(2));
      await tester.tap(find.text('Gliedern').first);
      await tester.pump();
      expect(asked, ['s1']);
      // The next scene begins on a blank page all the same.
      expect(chosen, [true]);
      expect(desk.isSheet('s1'), isTrue);
      expect(draft('s1'), harbourText);
    });

    testWidgets('how far that is stands in the head, over all of its width', (
      tester,
    ) async {
      final running = ValueNotifier(false);
      addTearDown(running.dispose);
      var stopped = 0;
      for (final (size, scale) in [
        (const Size(1100, 800), 1.0),
        (const Size(320, 640), 2.0),
      ]) {
        running.value = false;
        Widget status(BuildContext context, String scene) => ListenableBuilder(
          listenable: running,
          builder: (context, _) => scene != 's1' || !running.value
              ? const SizedBox.shrink()
              : Row(
                  children: [
                    const Expanded(
                      child: Text('Der Text ist inzwischen ein anderer.'),
                    ),
                    TextButton(
                      onPressed: () => stopped++,
                      child: const Text('Abbrechen'),
                    ),
                  ],
                ),
        );
        await open(tester, size: size, scale: scale, status: status);
        final page = find.byType(FreeSheet).first;
        final before = tester.getTopLeft(page).dy;
        running.value = true;
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(page).dy, greaterThan(before + 30));
        expect(find.text('Gliedern'), findsWidgets);
        await tester.tap(find.text('Abbrechen'));
        await tester.pump();
        expect(desk.place, isNull);
        running.value = false;
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(page).dy, before);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
      expect(stopped, 2);
    });

    testWidgets('a blank page becomes a first line at once', (tester) async {
      await open(tester, source: _blank);
      final chosen = <bool>[];
      desk
        ..onPrefer = chosen.add
        ..onStructure = (_, _) => fail('There is nothing to put in order.');
      expect(find.text('Gliedern'), findsNothing);
      await tester.tap(find.text('Gegliedert'));
      await tester.pump();
      expect(desk.linesOf('s1'), hasLength(1));
      expect(desk.place!.part, LinePart.role);
      expect(chosen, [false]);
      // The next one is begun the same way.
      desk.newScene();
      await tester.pump();
      expect(desk.place!.part, LinePart.title);
      expect(desk.isSheet(order().last), isFalse);
      desk.writeFreely(order().last);
      await tester.pump();
      expect(desk.place, sheet(order().last));
      expect(chosen, [false, true]);
    });

    testWidgets('a page deleted to the last word gives way to the lines', (
      tester,
    ) async {
      await open(tester);
      desk.writeFreely('s2');
      await tester.pump();
      desk.write(sheet('s2'));
      await typist.type('x');
      desk.select(0, desk.text.line.length);
      await tester.pump();
      await typist.erase();
      expect(draft('s2'), isEmpty);
      // One may just begin again.
      expect(desk.isSheet('s2'), isTrue);
      expect(desk.text.line, isEmpty);
      await typist.type('Neu.');
      expect(draft('s2'), 'Neu.');
      // A pause, and with it another step.
      editor.updateScene('s2', summary: 'Kaffee');
      desk.select(0, 4);
      await tester.pump();
      await typist.erase();
      notices.clear();
      desk.write(sheet('s3'));
      await tester.pump();
      expect(desk.linesOf('s2'), ['b1', 'b2', 'b3']);
      expect(notices.single, contains('wieder gegliedert'));
      await press(LogicalKeyboardKey.keyZ, control: true);
      expect(draft('s2'), 'Neu.');
      expect(desk.place, sheet('s2'));
    });

    testWidgets('all of it deleted at once can be had back', (tester) async {
      await open(tester);
      desk.writeFreely('s2');
      await tester.pump();
      final said = desk.text.line;
      expect(said, contains('Zwei Kaffee'));
      desk.select(0, said.length);
      await tester.pump();
      await press(LogicalKeyboardKey.backspace);
      await typist.erase();
      expect(desk.text.line, isEmpty);
      expect(desk.isSheet('s2'), isTrue);
      // Neither the lines nor their text come back by themselves.
      editor.updateScene('s3', summary: 'Warten.');
      await tester.pump();
      expect(desk.text.line, isEmpty);
      desk
        ..undo()
        ..undo();
      await tester.pump();
      expect(desk.place, sheet('s2'));
      expect(desk.text.line, said);
      expect(desk.linesBeneath('s2'), ['b1', 'b2', 'b3']);
    });

    testWidgets('a page that is blank again stays a page', (tester) async {
      await open(tester);
      // Who works in lines otherwise, and has nothing else that is free.
      desk.prefersFree = false;
      editor.updateScene('s1', draft: '');
      await tester.pump();
      desk.write(sheet('s3'));
      await tester.pump();
      desk.select(0, desk.text.line.length);
      await tester.pump();
      await typist.erase();
      await press(LogicalKeyboardKey.enter);
      expect(draft('s3').trim(), isEmpty);
      desk.rest();
      await tester.pump();
      for (final scene in ['s1', 's3']) {
        expect(desk.isSheet(scene), isTrue, reason: scene);
      }
      expect(find.byType(VacantRow), findsNothing);
      expect(notices, isEmpty);
      desk.write(sheet('s3'));
      await tester.pump();
      await typist.type('Doch.');
      expect(draft('s3').trim(), 'Doch.');
    });

    testWidgets('blanks alone hide no lines', (tester) async {
      await open(tester);
      desk.writeFreely('s2');
      await tester.pump();
      desk.select(0, desk.text.line.length);
      await tester.pump();
      await typist.type(' \n');
      expect(draft('s2').trim(), isEmpty);
      expect(desk.text.line, ' \n');
      expect(desk.isSheet('s2'), isTrue);
      desk.rest();
      await tester.pump();
      expect(desk.linesOf('s2'), ['b1', 'b2', 'b3']);
      expect(notices.last, contains('wieder gegliedert'));
      // The next look at them as text shows what they say.
      desk.writeFreely('s2');
      await tester.pump();
      expect(desk.textOf(sheet('s2')), contains('Zwei Kaffee'));
    });

    testWidgets('new scenes are begun as the others', (tester) async {
      // Lines only, and nothing chosen so far.
      await open(tester, source: lakeSource());
      desk.addScene();
      await tester.pump();
      expect(desk.place!.part, LinePart.title);
      desk.prefersFree = true;
      desk.addScene();
      await tester.pump();
      expect(desk.place, sheet(order().last));
      // One free scene is enough for that.
      await typist.type('Los.');
      desk.prefersFree = false;
      desk.addScene();
      await tester.pump();
      expect(desk.place, sheet(order().last));
    });

    testWidgets('without the server all is as it was', (tester) async {
      await open(tester, source: _blank, freely: false);
      expect(find.byType(FreeChoice), findsNothing);
      expect(find.byType(VacantRow), findsOneWidget);
      desk.addScene();
      await tester.pump();
      expect(desk.place!.part, LinePart.title);
      desk.writeFreely('s1');
      expect(desk.isSheet('s1'), isFalse);
    });

    testWidgets('a line beneath a page is found in its text', (tester) async {
      await open(tester);
      desk.writeFreely('s2');
      await tester.pump();
      desk.rest();
      desk.write(const WritingPlace('b2'), offset: 4);
      await tester.pump();
      expect(desk.place, sheet('s2'));
      expect(
        desk.text.line.substring(desk.text.extent),
        startsWith('Rollladen'),
      );
    });
  });

  group('Pasting', () {
    const play =
        'Szene 1: Am Steg\n\nMIRA: Da.\n\nSzene 2: Im Boot\n\nJONAS: Weg.';

    testWidgets('text comes as it is, however it was broken', (tester) async {
      await open(tester, source: _blank);
      desk.write(sheet('s1'));
      await tester.pump();
      desk.insertText('Eins.\r\nZwei.\u000bDrei.\u2028Vier.\u0007');
      await tester.pump();
      expect(draft('s1'), 'Eins.\nZwei.\nDrei.\nVier.');
      expect(desk.text.extent, desk.text.line.length);
    });

    testWidgets('several scenes can be spread, in one step', (tester) async {
      await open(tester, source: _blank);
      final asked = <int>[];
      desk.onScenes = (scenes) async {
        asked.add(scenes.length);
        return true;
      };
      desk.write(sheet('s1'));
      await tester.pump();
      desk.insertText(play);
      await tester.pump();
      expect(asked, [2]);
      expect(
        [for (final s in editor.source.scenes) (s.title, s.draft)],
        [('Am Steg', 'MIRA: Da.'), ('Im Boot', 'JONAS: Weg.')],
      );
      expect(desk.place, sheet(order().last));
      expect(desk.text.extent, 'JONAS: Weg.'.length);
      await press(LogicalKeyboardKey.keyZ, control: true);
      expect(order(), ['s1']);
      expect(draft('s1'), isEmpty);
      expect(editor.canUndo, isFalse);
    });

    testWidgets('what stands around it keeps its place', (tester) async {
      await open(tester);
      desk.onScenes = (_) async => true;
      desk.write(sheet('s1'), offset: harbourText.indexOf('MIRA'));
      await tester.pump();
      desk.insertText('Vorher.\n\n$play');
      await tester.pump();
      final scenes = editor.source.scenes;
      expect(scenes, hasLength(5));
      expect(
        scenes.first.draft,
        'Ein Steg im Nebel. Eine Laterne geht an.\n\nVorher.',
      );
      expect(scenes[1].draft, 'MIRA: Da.');
      expect(
        scenes[2].draft,
        'JONAS: Weg.\n\nMIRA: Hörst du das?\nJONAS: Nur die Möwen.',
      );
    });

    testWidgets('or stay on one page, or be left out', (tester) async {
      await open(tester, source: _blank);
      bool? answer;
      desk.onScenes = (_) async => answer;
      desk.write(sheet('s1'));
      await tester.pump();
      desk.insertText(play);
      await tester.pump();
      expect(draft('s1'), isEmpty);
      answer = false;
      desk.insertText(play);
      await tester.pump();
      expect(draft('s1'), play);
      expect(order(), ['s1']);
    });

    testWidgets('all of it can be copied', (tester) async {
      await open(tester);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      await desk.copyAll();
      expect(copied, startsWith('Szene 1\n\nEin Steg im Nebel.'));
      expect(copied, contains('Szene 2 – Am Kiosk\n\nMIRA: Zwei Kaffee'));
      expect(
        copied,
        endsWith('Szene 3 – Die Fähre\n\nAlle warten.\nKeiner sagt etwas.'),
      );
    });
  });

  group('On a phone', () {
    testWidgets('a tap opens the keyboard at the place', (tester) async {
      await open(tester, size: const Size(390, 844), touch: true);
      await tester.tapAt(
        tester.getTopLeft(find.textContaining('Ein Steg', findRichText: true)) +
            const Offset(1, 12),
      );
      await tester.pump();
      expect(desk.place, sheet('s1'));
      expect(desk.text.extent, 0);
      expect(tester.testTextInput.isVisible, isTrue);
      await typist.type('Früh. ');
      expect(draft('s1'), startsWith('Früh. Ein Steg'));
      await typist.type('\n');
      expect(draft('s1'), startsWith('Früh. \nEin Steg'));
    });

    testWidgets('holding selects a word, not a line', (tester) async {
      await open(tester, size: const Size(390, 844), touch: true);
      await tester.longPressAt(
        tester.getTopLeft(find.textContaining('Ein Steg', findRichText: true)) +
            const Offset(45, 12),
      );
      await tester.pump(const Duration(milliseconds: 20));
      expect(desk.chosen, isEmpty);
      final (start, end) = (desk.text.start, desk.text.end);
      expect(harbourText.substring(start, end), 'Steg');
    });
  });

  for (final touch in [false, true]) {
    testWidgets('whatever one does, the page and the script agree '
        '(${touch ? 'phone' : 'computer'})', (tester) async {
      for (var seed = 1; seed <= 6; seed++) {
        final random = math.Random(seed);
        await open(tester, touch: touch);
        final before = [
          for (final s in editor.source.scenes) (s.id, s.title, s.draft),
        ];
        desk
          ..onScenes = ((_) async => random.nextBool())
          ..onStructure = (_, _) async {}
          ..write(sheet('s1'));
        await tester.pump();
        final done = <String>[];
        T pick<T>(List<T> of) => of[random.nextInt(of.length)];
        for (var i = 0; i < 160; i++) {
          final scene = pick(order());
          final step = random.nextInt(20);
          done.add('$step');
          switch (step) {
            case < 6:
              await typist.type(pick(['a', 'Oh. ', 'MIRA: ', '(', '\n']));
            case 6:
              await press(LogicalKeyboardKey.enter);
            case 7 || 8:
              touch
                  ? await typist.erase()
                  : await press(LogicalKeyboardKey.backspace);
            case 9:
              await press(LogicalKeyboardKey.enter, control: true);
            case 10 || 11:
              await press(
                pick([
                  LogicalKeyboardKey.arrowUp,
                  LogicalKeyboardKey.arrowDown,
                  LogicalKeyboardKey.arrowLeft,
                  LogicalKeyboardKey.pageDown,
                  LogicalKeyboardKey.home,
                ]),
                shift: random.nextInt(4) == 0,
              );
            case 12:
              desk.undo();
            case 13:
              desk.redo();
            case 14:
              desk.writeFreely(scene);
            case 15:
              desk.writeInLines(
                tester.element(find.byType(ManuscriptView)),
                scene,
              );
            case 16:
              if (desk.isSheet(scene)) {
                final said = desk.textOf(sheet(scene))!;
                desk.write(
                  sheet(scene),
                  offset: random.nextInt(said.length + 1),
                );
              }
            case 17:
              if (desk.sheetId != null) {
                desk.select(0, random.nextInt(desk.text.line.length + 1));
              }
            case 18:
              if (desk.sheetId != null) {
                desk.insertText('Szene 1: A\n\nEins.\n\nSzene 2: B\n\nZwei.');
              }
            case _:
              // Somebody else.
              editor.updateScene(scene, draft: 'Neu.\n${draft(scene)}');
          }
          await tester.pump();
          await tester.pump();
          final why = 'seed $seed after ${done.join(' ')}';
          expect(tester.takeException(), isNull, reason: why);
          for (final scene in editor.source.scenes) {
            if (scene.isFree) {
              expect(desk.isSheet(scene.id), isTrue, reason: why);
            }
            final row = PageRow(RowKind.sheet, scene.id);
            expect(
              desk.indexOf(row) != null,
              desk.isSheet(scene.id),
              reason: why,
            );
          }
          if (desk.place case final place?) {
            expect(desk.indexOf(place.row), isNotNull, reason: why);
            if (place.part == LinePart.sheet) {
              expect(desk.text.line, desk.textOf(place), reason: why);
            }
          }
          if (desk.place == null) desk.write(sheet(scene));
          await tester.pump();
        }
        while (editor.canUndo) {
          desk.undo();
          await tester.pump();
        }
        expect([
          for (final s in editor.source.scenes) (s.id, s.title, s.draft),
        ], before);
        expect(desk.linesBeneath('s2'), ['b1', 'b2', 'b3']);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });
  }

  testWidgets('screen readers get one text and two choices', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    expect(find.bySemanticsLabel(RegExp('^Ein Steg im Nebel')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Szene 1\$')), findsOneWidget);
    expect(find.bySemanticsLabel('Titel schreiben'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Szene 3, Die Fähre')), findsOne);
    expect(
      tester.getSemantics(find.text('Frei').first),
      matchesSemantics(
        label: 'Frei',
        isButton: true,
        hasSelectedState: true,
        isSelected: true,
      ),
    );
    expect(
      tester.getSemantics(find.text('Gliedern').first),
      matchesSemantics(
        label: 'Gliedern',
        isButton: true,
        isFocusable: true,
        hasFocusAction: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(find.text('Gegliedert')),
      matchesSemantics(
        label: 'Gegliedert',
        isButton: true,
        hasSelectedState: true,
        isSelected: true,
        isInMutuallyExclusiveGroup: true,
      ),
    );
    desk.write(sheet('s1'));
    await tester.pump();
    final field = tester.getSemantics(find.byType(EditableText));
    expect(field.label, 'Text der Szene');
    expect(field.value, harbourText);
    handle.dispose();
  });

  testWidgets('nothing overflows, however large the type', (tester) async {
    for (final (size, scale) in [
      (const Size(320, 640), 1.0),
      (const Size(320, 640), 2.0),
      (const Size(700, 900), 1.5),
      (const Size(1300, 800), 1.6),
    ]) {
      await open(tester, size: size, scale: scale);
      editor
        ..addNote(on: NoteTarget.scene, target: 's1', text: 'Kürzer?')
        ..others = const [
          EditorPresence(id: '1', name: 'Leonie Hoffmann', blockId: 's1'),
        ];
      await tester.pump();
      expect(tester.takeException(), isNull, reason: '$size x$scale');
      desk.write(sheet('s1'));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'writing $size x$scale');
      await tester.pumpWidget(const SizedBox());
    }
  });

  test('a caret is kept through several changes at once', () {
    const old = 'Eins\nZwei\nDrei\nVier\nFünf';
    String at(String next, int offset) {
      final to = movedCaret(old, next, offset);
      return '${next.substring(0, to)}|${next.substring(to)}';
    }

    expect(at(old, 7), 'Eins\nZw|ei\nDrei\nVier\nFünf');
    expect(
      at('Null\nEins!\nZwei\nDrei\nVier\nFünf!', 12),
      endsWith('Dr|ei\nVier\nFünf!'),
    );
    // Its own paragraph was changed: near it, at least.
    expect(
      at('Eins!\nZwei\nDreizehn\nVier\nFünf!', 12),
      'Eins!\nZwei\nDr|eizehn\nVier\nFünf!',
    );
    expect(at('Ganz anders', 12), 'Ganz anders|');
    expect(at('', 12), '|');
  });
}

double caretX(WidgetTester tester) {
  final state = tester.state<EditableTextState>(find.byType(EditableText));
  return state.renderEditable
      .getLocalRectForCaret(state.textEditingValue.selection.extent)
      .left;
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/features/script_editor/domain/planning/page_format.dart';
import 'package:theater_app/features/script_editor/domain/planning/page_layout.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_search.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/ui/line_look.dart';
import 'package:theater_app/features/script_editor/ui/manuscript/line_row.dart';
import 'package:theater_app/features/script_editor/ui/manuscript/page_marks.dart';
import 'package:theater_app/features/script_editor/ui/story/story_desk.dart';
import 'package:theater_app/features/script_editor/ui/workspace/editor_workspace.dart';
import 'package:theater_app/features/script_editor/ui/workspace/page_count.dart';
import 'package:theater_app/features/script_editor/ui/workspace/workbench.dart';

import 'page_quality.dart' show pageProblems;
import 'probentag_fixture.dart' show brokenWords, setDevice;
import 'script_editor_planning_fixture.dart' show readPlay;
import 'script_editor_ui_keyboard.dart';
import 'script_editor_ui_memory.dart';
import 'story_fixture.dart' show loadStoryFonts, shoot;

/// An invented play of several pages, with speeches long enough for a page to
/// begin inside of one.
ScriptSource pagedPlay({int scenes = 9}) => readPlay(
  [
    for (var i = 1; i <= scenes; i++) ...[
      '# $i | ${['Der Steg', 'Kaffee', 'Regen'][i % 3]} | Am See',
      'LICHT: Morgendämmerung, kaltes Blau von links',
      '(ANNA sitzt am Ende des Stegs und wirft Steine ins Wasser.)',
      for (var line = 0; line < 12; line++) ...[
        'ANNA: Einer noch, dann gehen wir. Das habe ich vor zehn Steinen auch '
            'gesagt, ich weiß.',
        'BENNO: ${'Komm rein, der Kaffee wird kalt, und die Milch hat wieder '
                'der Hund getrunken, den wir gar nicht haben. ' * (line % 5 == 3 ? 5 : 1)}',
        'CLARA: Na dann.',
      ],
    ],
  ].join('\n'),
);

void main() {
  setUpAll(() async {
    await initializeDateFormatting('de');
    await loadStoryFonts();
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final desktop = TargetPlatformVariant.only(TargetPlatform.linux);
  final phone = TargetPlatformVariant.only(TargetPlatform.android);
  late MemoryEditor editor;
  late Typist typist;

  /// The editor as in the app, with somewhere to go back to.
  Future<Workbench> open(
    WidgetTester tester, {
    ScriptSource? source,
    Size size = const Size(1440, 900),
    double scale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    setDevice(tester, size, textScale: scale);
    typist = Typist(tester);
    final script = editor = MemoryEditor(source ?? pagedPlay());
    addTearDown(script.dispose);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        navigatorKey: navigator,
        debugShowCheckedModeBanner: false,
        theme: StageTheme.build(brightness),
        home: const Scaffold(),
      ),
    );
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => EditorWorkspace(editor: script, title: 'Am See'),
      ),
    );
    await tester.pumpAndSettle();
    return tester.state<State<EditorWorkspace>>(find.byType(EditorWorkspace))
        as Workbench;
  }

  /// Lets the numbers catch up.
  Future<void> pause(WidgetTester tester) async {
    await tester.pump(ScriptInsight.pause);
    await tester.pumpAndSettle();
  }

  ScriptPages measured([PageFormat format = const PageFormat()]) =>
      ScriptPages.of(editor.source, format);

  final pagesButton = find.byTooltip('Länge und Seitenformat');

  Future<void> openSheet(WidgetTester tester, {bool more = false}) async {
    await tester.tap(pagesButton);
    await tester.pumpAndSettle();
    if (!more) return;
    await tester.tap(find.byKey(const ValueKey('page-more')));
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String label) async {
    final segment = find.text(label);
    await tester.ensureVisible(segment);
    await tester.pumpAndSettle();
    await tester.tap(segment);
    await tester.pumpAndSettle();
  }

  /// The marks painted on what is built for [row].
  List<PageMark> marksOn(WidgetTester tester, PageRow row) => [
    for (final paint in tester.widgetList<CustomPaint>(
      find.descendant(
        of: find.byWidgetPredicate((w) => w is PageMarkAbove && w.row == row),
        matching: find.byType(CustomPaint),
      ),
    ))
      if (paint.foregroundPainter case final PageMark mark) mark,
  ];

  /// The first line a page begins above, or inside of.
  PageBreak firstBreak({required bool inside}) => measured().breaks.firstWhere(
    (b) => b.sceneId == null && (b.offset > 0) == inside,
  );

  // --------------------------------------------------------- Manuscript

  testWidgets('every page has its mark where it begins', (tester) async {
    final bench = await open(tester);
    final breaks = measured().breaks;
    expect(breaks.where((b) => b.offset > 0), isNotEmpty);
    expect(breaks.where((b) => b.sceneId != null), isNotEmpty);
    for (final b in breaks) {
      final row = b.sceneId == null
          ? PageRow(RowKind.line, b.blockId)
          : PageRow(RowKind.scene, b.sceneId!);
      bench.list.jumpTo(row, alignment: .4);
      await tester.pumpAndSettle();
      final mark = marksOn(tester, row).single;
      expect(mark.marks.single.page, b.page);
      expect(mark.textStart == null, b.offset == 0, reason: '$b');
      if (b.offset == 0) continue;
      // Beside the very line of the text the page begins in.
      final text = bench.desk.block(b.blockId)!.text;
      final laid = mark.look.lay(text, LinePart.text, BlockKind.dialogue);
      final line = laid.getLineBoundary(TextPosition(offset: b.offset));
      final top = laid.getOffsetForCaret(
        TextPosition(offset: line.start),
        Rect.zero,
      );
      laid.dispose();
      expect(mark.marks.single.y, closeTo(top.dy, .1));
      expect(mark.marks.single.y, greaterThan(0));
    }
  }, variant: desktop);

  testWidgets('marks take no room and nobody meets them', (tester) async {
    final handle = tester.ensureSemantics();
    for (final size in [const Size(1440, 900), const Size(390, 844)]) {
      final bench = await open(tester, size: size);
      for (final inside in [false, true]) {
        final row = PageRow(RowKind.line, firstBreak(inside: inside).blockId);
        bench.list.jumpTo(row, alignment: .4);
        await tester.pumpAndSettle();
        expect(marksOn(tester, row), hasLength(1));
        // The way to the lengths can be told from the heading.
        expect(
          find.bySemanticsLabel('${bench.pages.count} Seiten, Seitenformat'),
          findsOneWidget,
        );
        List<Object> places() => [
          for (final (:row, :top, :bottom) in bench.list.visible)
            (row, top, bottom),
        ];
        final shown = places();
        expect(find.textContaining(RegExp(r'^Seite \d+$')), findsNothing);
        expect(find.bySemanticsLabel(RegExp(r'Seite \d')), findsNothing);
        bench.pages.marks.value = false;
        await tester.pumpAndSettle();
        expect(marksOn(tester, row), isEmpty);
        expect(places(), shown);
        bench.pages.marks.value = true;
        await tester.pumpAndSettle();
      }
    }
    handle.dispose();
  }, variant: desktop);

  testWidgets('caret and selection go over a page as over any line', (
    tester,
  ) async {
    final bench = await open(tester), desk = bench.desk;
    final id = firstBreak(inside: false).blockId;
    final lines = desk.linesOf(desk.sceneOf(id)!);
    final above = lines[lines.indexOf(id) - 1];
    desk.write(WritingPlace(above));
    await tester.pumpAndSettle();
    await typist.press(LogicalKeyboardKey.arrowRight);
    expect(desk.place, WritingPlace(id));
    expect(desk.text.extent, 0);
    await typist.press(LogicalKeyboardKey.arrowLeft);
    expect(desk.place, WritingPlace(above));
    // Joined over the break, and undone.
    final before = [desk.block(above)!.text, desk.block(id)!.text];
    desk.write(WritingPlace(id), offset: 0);
    await tester.pumpAndSettle();
    await typist.press(LogicalKeyboardKey.keyZ, control: true);
    expect([desk.block(above)!.text, desk.block(id)!.text], before);
    await typist.type('Hm. ');
    await typist.press(LogicalKeyboardKey.keyZ, control: true);
    await tester.pumpAndSettle();
    expect([desk.block(above)!.text, desk.block(id)!.text], before);
    // Both sides of it chosen together.
    desk.rest();
    desk.toggleChoice(above);
    desk.toggleChoice(id);
    await tester.pumpAndSettle();
    expect(desk.chosen, {above, id});
    expect(tester.takeException(), isNull);
    await pause(tester);
  }, variant: desktop);

  testWidgets('a line is written on where a page begins inside of it', (
    tester,
  ) async {
    final bench = await open(tester), desk = bench.desk;
    final at = firstBreak(inside: true);
    final row = PageRow(RowKind.line, at.blockId);
    final text = desk.block(at.blockId)!.text;
    desk.write(WritingPlace(at.blockId), offset: at.offset - 4);
    await tester.pumpAndSettle();
    expect(marksOn(tester, row), hasLength(1));
    final field = tester.state(find.byType(EditableText));
    // Selected across the break and written over.
    for (var i = 0; i < 8; i++) {
      await typist.press(LogicalKeyboardKey.arrowRight, shift: true);
    }
    expect((desk.text.start, desk.text.end), (at.offset - 4, at.offset + 4));
    await typist.type('und');
    expect(
      desk.block(at.blockId)!.text,
      text.replaceRange(at.offset - 4, at.offset + 4, 'und'),
    );
    expect(desk.text.extent, at.offset - 1);
    // Written on before the break, so that the page begins somewhere else:
    // the field stays.
    desk.write(WritingPlace(at.blockId), offset: 0);
    await tester.pumpAndSettle();
    await typist.type('Nochmal, bitte, aber leise. ', frames: false);
    await pause(tester);
    expect(tester.state(find.byType(EditableText)), same(field));
    expect(desk.field.hasFocus, isTrue);
    expect(desk.text.extent, 28);
    expect(
      bench.pages.startsIn(row),
      isNot([(page: at.page, offset: at.offset)]),
    );
    expect(bench.pages.startsIn(row), [
      for (final b in measured().breaks)
        if (b.sceneId == null && b.blockId == at.blockId)
          (page: b.page, offset: b.offset),
    ]);
    while (editor.canUndo) {
      desk.undo();
    }
    await pause(tester);
    expect(desk.block(at.blockId)!.text, text);
    expect(bench.pages.startsIn(row), [(page: at.page, offset: at.offset)]);
  }, variant: desktop);

  testWidgets('what is searched for is found across a page', (tester) async {
    final bench = await open(tester), desk = bench.desk;
    final at = firstBreak(inside: true);
    final across = desk
        .block(at.blockId)!
        .text
        .substring(at.offset - 6, at.offset + 6);
    desk.find.look(ScriptSearch(across), from: at.blockId);
    await tester.pumpAndSettle();
    expect(desk.find.hit!.blockId, at.blockId);
    expect(tester.takeException(), isNull);
    desk.find.close();
    await tester.pumpAndSettle();
  }, variant: desktop);

  testWidgets('pages follow in the pauses of writing, not with each key', (
    tester,
  ) async {
    final bench = await open(tester), desk = bench.desk;
    final before = bench.pages.count;
    var told = 0;
    bench.pages.addListener(() => told++);
    final last = desk.linesOf('s9').last;
    desk.write(WritingPlace(last));
    await tester.pumpAndSettle();
    final other = tester.element(find.byType(LineRow).first);
    for (var i = 0; i < 30; i++) {
      await typist.type('Wort für Wort ' * 10, frames: false);
      await tester.pump(const Duration(milliseconds: 100));
      expect(other.dirty, isFalse);
    }
    expect((told, bench.pages.count), (0, before));
    await pause(tester);
    expect(told, 1);
    expect(bench.pages.count, greaterThan(before));
    expect(bench.pages.count, measured().count);
    // Being saved or somebody else coming changes no page.
    editor
      ..saveState = SaveState.saving
      ..saveState = SaveState.saved;
    await pause(tester);
    expect(told, 1);
  }, variant: desktop);

  // ------------------------------------------------------------- Lengths

  testWidgets('one number at the top, the rest where one looks for it', (
    tester,
  ) async {
    final bench = await open(tester);
    final count = measured().count;
    expect(find.text('$count Seiten'), findsOneWidget);
    expect(find.textContaining(' von $count'), findsNothing);
    final length = pageLength(measured().lengthOfScene('s2'));
    expect(find.textContaining('$length · '), findsWidgets);
    // Nothing more in the menu.
    await tester.tap(find.byTooltip('Mehr').first);
    await tester.pumpAndSettle();
    expect(find.text('Drucken & Exportieren …'), findsOneWidget);
    expect(find.textContaining('Seitenformat'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    // The plan has it on each card.
    bench.story.show(StoryArea.scenes);
    await tester.pumpAndSettle();
    expect(find.textContaining('$length · '), findsWidgets);
  }, variant: desktop);

  testWidgets('without a word there are no pages', (tester) async {
    await open(tester, source: readPlay('# 1 | Der Steg | Am See'));
    expect(find.textContaining('Seite'), findsNothing);
    expect(pagesButton, findsNothing);
    expect(find.textContaining('Gespeichert'), findsOneWidget);
  }, variant: desktop);

  testWidgets('the sheet tells the page one is on', (tester) async {
    final bench = await open(tester), desk = bench.desk;
    final at = firstBreak(inside: true), count = measured().count;
    desk.write(WritingPlace(at.blockId), offset: at.offset - 1);
    await tester.pumpAndSettle();
    await openSheet(tester);
    expect(find.text('Seite ${at.page - 1} von $count'), findsOneWidget);
    expect(find.textContaining('Wörter'), findsWidgets);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    desk.write(WritingPlace(at.blockId), offset: at.offset);
    await tester.pumpAndSettle();
    await openSheet(tester);
    expect(find.text('Seite ${at.page} von $count'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    // Elsewhere there is no such place.
    bench.story.show(StoryArea.figures);
    await tester.pumpAndSettle();
    await openSheet(tester);
    expect(find.text('$count Seiten'), findsNWidgets(2));
    expect(find.textContaining(' von $count'), findsNothing);
  }, variant: desktop);

  test('lengths in words', () {
    expect(pagesText(1), '1 Seite');
    expect(pagesText(38), '38 Seiten');
    expect(pageLength(.01), '0,1 Seiten');
    expect(pageLength(.98), '1 Seite');
    expect(pageLength(1.46), '1,5 Seiten');
    expect(pageLength(12.04), '12 Seiten');
  });

  // -------------------------------------------------------------- Format

  testWidgets('type and margins count at once and next time as well', (
    tester,
  ) async {
    var bench = await open(tester);
    final usual = bench.pages.count;
    await openSheet(tester);
    expect(find.text('Zeilenabstand'), findsNothing);
    expect(find.textContaining('A4'), findsOneWidget);
    expect(find.text('Auf Vorgabe zurücksetzen'), findsNothing);
    await choose(tester, 'Courier New');
    await choose(tester, '12');
    const larger = PageFormat(font: PageFont.mono, size: 12);
    expect(bench.pages.count, measured(larger).count);
    expect(bench.pages.count, greaterThan(usual));
    expect(find.textContaining('von ${bench.pages.count}'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('page-more')));
    await tester.pumpAndSettle();
    await choose(tester, '1,5');
    final close = bench.pages.count;
    await choose(tester, 'Leerzeile');
    expect(bench.pages.count, greaterThan(close));
    await choose(tester, '3 cm');
    const all = PageFormat(
      font: PageFont.mono,
      size: 12,
      lineHeight: 1.5,
      gap: ParagraphGap.line,
      margin: 30,
    );
    expect(bench.pages.format.value, all);
    expect(bench.pages.count, measured(all).count);
    // The page on the screen looks as before.
    await tester.pumpWidget(const SizedBox());

    bench = await open(tester, source: pagedPlay(scenes: 3));
    expect(bench.pages.format.value, all);
    expect(bench.pages.count, measured(all).count);
    await openSheet(tester, more: true);
    await choose(tester, 'Auf Vorgabe zurücksetzen');
    expect(bench.pages.format.value, const PageFormat());
    expect(find.text('Auf Vorgabe zurücksetzen'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    bench = await open(tester);
    expect(bench.pages.format.value, const PageFormat());
    expect(bench.pages.count, usual);
  }, variant: desktop);

  testWidgets('marks can be hidden, for all plays', (tester) async {
    var bench = await open(tester);
    await openSheet(tester, more: true);
    await choose(tester, 'Seitenumbrüche anzeigen');
    expect(bench.pages.marks.value, isFalse);
    final row = PageRow(RowKind.line, firstBreak(inside: false).blockId);
    expect(bench.pages.startsIn(row), isEmpty);
    expect(bench.pages.count, measured().count);
    await tester.pumpWidget(const SizedBox());

    bench = await open(tester);
    expect(bench.pages.marks.value, isFalse);
    bench.list.jumpTo(row, alignment: .4);
    await tester.pumpAndSettle();
    expect(marksOn(tester, row), isEmpty);
    expect(find.text('${bench.pages.count} Seiten'), findsOneWidget);
  }, variant: desktop);

  testWidgets('a size from elsewhere is among the choices', (tester) async {
    final bench = await open(tester);
    bench.pages.format.value = const PageFormat(size: 11.5, margin: 22);
    await openSheet(tester, more: true);
    expect(find.text('11,5'), findsOneWidget);
    expect(find.text('2,2 cm'), findsOneWidget);
    expect(
      tester.getCenter(find.text('11,5')).dx,
      lessThan(tester.getCenter(find.text('12')).dx),
    );
  }, variant: desktop);

  // --------------------------------------------------------------- Phone

  testWidgets('on a phone what went wrong comes before the length', (
    tester,
  ) async {
    await open(tester, size: const Size(390, 844));
    final pages = find.text('${measured().count} Seiten');
    expect(pages, findsOneWidget);
    expect(find.byIcon(Icons.cloud_done_outlined), findsOneWidget);
    editor.saveState = SaveState.offline;
    await tester.pumpAndSettle();
    expect(pages, findsNothing);
    expect(find.text('Offline, wird nachgereicht'), findsOneWidget);
    editor.saveState = SaveState.saving;
    await tester.pumpAndSettle();
    expect(pages, findsOneWidget);
    expect(find.byIcon(Icons.cloud_upload_outlined), findsOneWidget);
  }, variant: phone);

  for (final (name, size, scale, dark) in [
    ('wide', const Size(1440, 900), 1.0, false),
    ('wide-dark', const Size(1440, 900), 1.0, true),
    ('window', const Size(1024, 768), 1.0, false),
    ('phone', const Size(390, 844), 1.0, false),
    ('phone-dark', const Size(390, 844), 1.0, true),
    ('phone-large', const Size(390, 844), 1.8, false),
    ('tiny', const Size(320, 640), 1.6, true),
  ]) {
    testWidgets('pages on $name', (tester) async {
      final touch = size.width < 600;
      final bench = await open(
        tester,
        size: size,
        scale: scale,
        brightness: dark ? Brightness.dark : Brightness.light,
      );
      Future<void> look(String what) async {
        await shoot(tester, 'pages-$name-$what');
        expect(tester.takeException(), isNull, reason: what);
        expect(brokenWords(tester), isEmpty, reason: what);
        if (scale > 1) return;
        expect(await pageProblems(tester, targets: touch), isEmpty);
      }

      await look('top');
      for (final inside in [false, true]) {
        final row = PageRow(RowKind.line, firstBreak(inside: inside).blockId);
        bench.list.jumpTo(row, alignment: .3);
        await tester.pumpAndSettle();
        expect(marksOn(tester, row), hasLength(1));
        await look(inside ? 'inside' : 'above');
      }
      await openSheet(tester);
      await look('sheet');
      await tester.ensureVisible(find.byKey(const ValueKey('page-more')));
      await tester.tap(find.byKey(const ValueKey('page-more')));
      await tester.pumpAndSettle();
      await look('more');
      // In large type the gap lies further down.
      if (scale > 1) {
        await tester.scrollUntilVisible(
          find.text('Leerzeile'),
          120,
          scrollable: find
              .ancestor(
                of: find.byKey(const ValueKey('page-more')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        await look('gap');
      }
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      bench.story.show(StoryArea.scenes);
      await tester.pumpAndSettle();
      await look('plan');
    }, variant: size.width < 600 ? phone : desktop);
  }
}

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/features/script_editor/domain/last_place.dart';
import 'package:theater_app/features/script_editor/domain/script_search.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/ui/desk/writing_desk.dart';
import 'package:theater_app/features/script_editor/ui/free/free_choice.dart';
import 'package:theater_app/features/script_editor/ui/free/free_sheet.dart';
import 'package:theater_app/features/script_editor/ui/manuscript/manuscript_view.dart';
import 'package:theater_app/features/script_editor/ui/manuscript/page_marks.dart';
import 'package:theater_app/features/script_editor/ui/panels/scene_rail.dart';
import 'package:theater_app/features/script_editor/ui/workspace/editor_workspace.dart';
import 'package:theater_app/features/script_editor/ui/workspace/keyboard_bar.dart';
import 'package:theater_app/features/script_editor/ui/workspace/start_page.dart';
import 'package:theater_app/features/script_editor/ui/workspace/view_tabs.dart';
import 'package:theater_app/features/script_editor/ui/workspace/workbench.dart';

import 'page_quality.dart';
import 'probentag_fixture.dart' show loadRoboto, setDevice;
import 'script_editor_ui_free_test.dart' show harbour, harbourText, sheet;
import 'script_editor_ui_keyboard.dart';
import 'script_editor_ui_memory.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('de');
    await loadRoboto();
  });

  final desktop = TargetPlatformVariant.only(TargetPlatform.linux);
  final phone = TargetPlatformVariant.only(TargetPlatform.android);
  late MemoryEditor editor;
  late Typist typist;
  late List<({String sceneId, int offset})?> places;
  late List<bool> ways;

  Future<void> open(
    WidgetTester tester, {
    ScriptSource? source,
    Size size = const Size(1440, 900),
    double scale = 1,
    Brightness brightness = Brightness.light,
    bool begin = false,
    bool freely = true,
    bool? prefersFree,
    String? at,
    int offset = 0,
  }) async {
    setDevice(tester, size);
    typist = Typist(tester);
    final script = MemoryEditor(source ?? harbour(), isDraft: true);
    addTearDown(script.dispose);
    editor = script;
    places = [];
    ways = [];
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(brightness),
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          minScaleFactor: scale,
          child: child!,
        ),
        home: EditorWorkspace(
          editor: editor,
          title: 'Am Hafen',
          begin: begin,
          freely: freely,
          prefersFree: prefersFree,
          onPrefersFree: ways.add,
          blockId: at,
          offset: offset,
          onSheet: places.add,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  WritingDesk desk(WidgetTester tester) =>
      tester.widget<ManuscriptView>(find.byType(ManuscriptView)).desk;

  /// Lets the numbers catch up and notices go.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  }

  Finder inRail(String text) => find.descendant(
    of: find.byType(SceneRail),
    matching: find.textContaining(text, findRichText: true),
  );

  group('Beginning', () {
    testWidgets(
      'a play one begins opens on a blank page',
      (tester) async {
        await open(tester, source: emptySource(), begin: true);
        expect(find.byType(StartPage), findsNothing);
        final scene = editor.source.scenes.single;
        expect(desk(tester).place, sheet(scene.id));
        await typist.type('Es regnet.');
        await typist.press(LogicalKeyboardKey.enter);
        await typist.type('Niemand kommt.');
        expect(editor.draft(scene.id).value, 'Es regnet.\nNiemand kommt.');
        expect(editor.source.scenes.single.title, isEmpty);
        await settle(tester);
      },
      variant: TargetPlatformVariant({...desktop.values, ...phone.values}),
    );

    testWidgets('the first letter opens the page, and none is lost', (
      tester,
    ) async {
      await open(tester, source: emptySource());
      expect(find.byType(StartPage), findsOneWidget);
      expect(find.text('Auf einem leeren Blatt'), findsOneWidget);
      expect(find.textContaining('Titel der ersten Szene'), findsNothing);
      await typist.type('Es');
      expect(find.byType(StartPage), findsNothing);
      await typist.type(' regnet.');
      final scene = editor.source.scenes.single;
      expect(editor.draft(scene.id).value, 'Es regnet.');
      expect(desk(tester).place, sheet(scene.id));
      await settle(tester);
    }, variant: desktop);

    testWidgets('fast typing is not cut off by it', (tester) async {
      await open(tester, source: emptySource());
      await typist.type('Es regnet', frames: false);
      await tester.pump();
      await typist.type(' heute.');
      final scene = editor.source.scenes.single;
      expect(editor.draft(scene.id).value, 'Es regnet heute.');
      await settle(tester);
    }, variant: desktop);

    testWidgets('an accent waits for its letter', (tester) async {
      await open(tester, source: emptySource());
      await typist.send(
        const TextEditingValue(
          text: '´',
          selection: TextSelection.collapsed(offset: 1),
          composing: TextRange(start: 0, end: 1),
        ),
      );
      await tester.pump();
      expect(find.byType(StartPage), findsOneWidget);
      await typist.send(
        const TextEditingValue(
          text: 'É',
          selection: TextSelection.collapsed(offset: 1),
        ),
      );
      await tester.pumpAndSettle();
      expect(editor.source.scenes.single.draft, 'É');
      await settle(tester);
    }, variant: desktop);

    testWidgets('Enter alone opens a page that is blank', (tester) async {
      await open(tester, source: emptySource());
      await typist.type('\n');
      await tester.pumpAndSettle();
      expect(editor.source.scenes.single.draft, isEmpty);
      expect(find.byType(FreeSheet), findsOneWidget);
      await settle(tester);
    }, variant: desktop);

    testWidgets('on a phone one tap is enough', (tester) async {
      await open(tester, source: emptySource(), size: const Size(390, 844));
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.text('Losschreiben'));
      await tester.pumpAndSettle();
      expect(desk(tester).place, sheet(editor.source.scenes.single.id));
      expect(tester.testTextInput.isVisible, isTrue);
      await settle(tester);
    }, variant: phone);

    testWidgets('who works in lines begins with them', (tester) async {
      await open(tester, source: emptySource(), prefersFree: false);
      expect(find.text('Auf einem leeren Blatt'), findsNothing);
      await open(tester, source: emptySource(), freely: false);
      expect(find.text('Auf einem leeren Blatt'), findsNothing);
      expect(find.text('Losschreiben'), findsOneWidget);
    }, variant: desktop);
  });

  group('Lists', () {
    testWidgets('a scene without a title is known by its first words', (
      tester,
    ) async {
      await open(tester);
      expect(inRail('Ein Steg im Nebel. Eine Laterne geht'), findsOne);
      expect(inRail('Die Fähre'), findsOneWidget);
      expect(inRail('Ohne Titel'), findsNothing);
      desk(tester).write(sheet('s1'), offset: 0);
      await tester.pump();
      await typist.type('Früh. ');
      await settle(tester);
      expect(inRail('Früh. Ein Steg im Nebel. Eine'), findsOneWidget);
      await tester.tap(inRail('Die Fähre'));
      await tester.pumpAndSettle();
      expect(desk(tester).place, sheet('s3'));
      expect(desk(tester).text.extent, 0);
    }, variant: desktop);

    testWidgets('the plan leads to the page', (tester) async {
      await open(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(ViewTabs),
          matching: find.text('Szenen'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Ein Steg im Nebel.', findRichText: true),
        findsWidgets,
      );
      final ways = find.textContaining(RegExp('^(Zum Text|Schreiben)\$'));
      await tester.tap(
        find.descendant(of: find.byType(Scaffold), matching: ways).last,
      );
      await tester.pumpAndSettle();
      expect(desk(tester).place, sheet('s3'));
    }, variant: desktop);
  });

  group('Page and place', () {
    testWidgets('one goes on where one was on the page', (tester) async {
      final long = [
        for (var i = 1; i <= 200; i++) 'Absatz $i: Der Wind dreht noch einmal.',
      ].join('\n');
      final at = long.indexOf('Absatz 150');
      await open(
        tester,
        source: harbour(first: long),
        at: 's1',
        offset: at,
      );
      expect(desk(tester).place, sheet('s1'));
      expect(desk(tester).text.extent, at);
      final caret = tester
          .state<EditableTextState>(
            find.descendant(
              of: find.byType(FreeSheet),
              matching: find.byType(EditableText),
            ),
          )
          .renderEditable;
      final y = caret
          .localToGlobal(
            caret.getLocalRectForCaret(TextPosition(offset: at)).center,
          )
          .dy;
      expect(y, inInclusiveRange(60, 880));
      // Where one is now is told in a pause, and that a line is no page.
      await typist.type('So. ');
      await settle(tester);
      expect(places.last, (sceneId: 's1', offset: at + 4));
      desk(tester).write(const WritingPlace('b1'));
      await tester.pump();
      await typist.type('A');
      await settle(tester);
      expect(places.last, isNull);
      // And at the end.
      desk(tester).write(sheet('s3'), offset: 3);
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      expect(places.last, (sceneId: 's3', offset: 3));
    }, variant: desktop);

    test('the place on a page is kept as long as the page is one', () {
      const place = LastPlace.onSheet('s1', 12);
      final kept = LastPlace.fromJson(place.toJson());
      expect(kept.offset, 12);
      expect(kept.findIn(harbour()), 's1');
      final lines = harbour(first: '');
      expect(kept.findIn(lines), isNot('s1'));
    });

    testWidgets('only writing: neither names nor choices', (tester) async {
      await open(tester);
      expect(find.byType(FreeChoice), findsNWidgets(3));
      await tester.tap(find.byTooltip('Mehr'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nur schreiben'));
      await tester.pumpAndSettle();
      expect(find.byType(FreeChoice), findsNothing);
      expect(find.byType(FreeSheet), findsNWidgets(2));
      desk(tester).write(sheet('s1'));
      await tester.pump();
      await typist.type(' Da.');
      expect(editor.draft('s1').value, '$harbourText Da.');
      await settle(tester);
    }, variant: desktop);

    testWidgets('a hint about a line beneath leads to the page', (
      tester,
    ) async {
      await open(tester);
      desk(tester).writeFreely('s2');
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await open(tester, at: 'b2');
      expect(desk(tester).place, const WritingPlace('b2'));
    }, variant: desktop);
  });

  group('On a phone', () {
    testWidgets('the bar above the keyboard has no kinds of lines', (
      tester,
    ) async {
      await open(tester, size: const Size(390, 844));
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      desk(tester).write(sheet('s3'));
      await tester.pumpAndSettle();
      Finder chip(String text) => find.descendant(
        of: find.byType(KeyboardBar),
        matching: find.text(text),
      );
      expect(find.byType(KeyboardBar), findsOneWidget);
      final kinds = find.bySemanticsLabel(RegExp('^Zeilenart'));
      expect(kinds, findsNothing);
      await tester.tap(chip('Neue Szene'));
      await tester.pumpAndSettle();
      final added = editor.source.scenes.last.id;
      expect(added, isNot('s3'));
      expect(desk(tester).place, sheet(added));
      expect(tester.testTextInput.isVisible, isTrue);
      desk(tester).write(const WritingPlace('b1'));
      await tester.pumpAndSettle();
      expect(kinds, findsOneWidget);
      await settle(tester);
    }, variant: phone);

    testWidgets('the keyboard never covers where one writes', (tester) async {
      final long = [
        for (var i = 1; i <= 120; i++) 'Absatz $i: Der Wind dreht noch einmal.',
      ].join('\n');
      await open(
        tester,
        source: harbour(first: long),
        size: const Size(390, 844),
      );
      addTearDown(tester.view.resetViewInsets);
      await tester.tapAt(const Offset(120, 780));
      await tester.pump();
      expect(desk(tester).place, sheet('s1'));
      tester.view.viewInsets = const FakeViewPadding(bottom: 336);
      await tester.pumpAndSettle();
      double caret() {
        final field = tester
            .state<EditableTextState>(
              find.descendant(
                of: find.byType(FreeSheet),
                matching: find.byType(EditableText),
              ),
            )
            .renderEditable;
        return field
            .localToGlobal(
              field.getLocalRectForCaret(field.selection!.extent).bottomLeft,
            )
            .dy;
      }

      final bar = tester.getTopLeft(find.byType(KeyboardBar)).dy;
      expect(bar, lessThan(844 - 336));
      expect(caret(), inInclusiveRange(60, bar));
      // Nor what comes below it.
      for (var i = 0; i < 12; i++) {
        await typist.type('\nUnd noch etwas.', frames: false);
        await tester.pumpAndSettle();
        expect(caret(), inInclusiveRange(60, bar), reason: 'line $i');
      }
      await settle(tester);
    }, variant: phone);

    testWidgets('undo opens the page it changed', (tester) async {
      await open(tester, size: const Size(390, 844));
      desk(tester).write(sheet('s1'));
      await tester.pump();
      await typist.type(' Da.');
      desk(tester).rest();
      await tester.pumpAndSettle();
      desk(tester).undo();
      await tester.pumpAndSettle();
      expect(editor.draft('s1').value, harbourText);
      expect(tester.takeException(), isNull);
      await settle(tester);
    }, variant: phone);
  });

  group('Pasting', () {
    const play =
        'Szene 1: Am Steg\n\nMIRA: Da.\n\nSzene 2: Im Boot\n\nJONAS: Weg.';

    testWidgets('asks before it spreads several scenes', (tester) async {
      await open(tester);
      desk(tester).write(sheet('s3'));
      await tester.pump();
      desk(tester).insertText(play);
      await tester.pumpAndSettle();
      expect(find.text('2 Szenen im Text'), findsOneWidget);
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(editor.source.scenes, hasLength(3));
      expect(desk(tester).field.hasFocus, isTrue);
      desk(tester).insertText(play);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Auf Szenen verteilen'));
      await tester.pumpAndSettle();
      expect(editor.source.scenes, hasLength(5));
      expect(editor.source.scenes.last.title, 'Im Boot');
      expect(desk(tester).place, sheet(editor.source.scenes.last.id));
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(editor.source.scenes, hasLength(3));
      await settle(tester);
    }, variant: desktop);

    testWidgets('from the menu it goes onto the page as it is', (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => call.method == 'Clipboard.getData'
            ? {'text': 'MIRA: Und jetzt?'}
            : null,
      );
      await open(tester);
      desk(tester).write(sheet('s3'));
      await tester.pump();
      await tester.tap(find.byTooltip('Mehr'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Text einfügen'));
      await tester.pumpAndSettle();
      expect(
        editor.draft('s3').value,
        'Alle warten.\nKeiner sagt etwas.MIRA: Und jetzt?',
      );
      expect(editor.source.blocks, hasLength(3));
      await settle(tester);
    }, variant: desktop);
  });

  group('Searching', () {
    /// The place shown now in the text on the page, then all that are marked.
    List<String?> marks(WidgetTester tester, Finder sheet) {
      final found = <String>[];
      String? shown;
      final texts = find.descendant(
        of: sheet,
        matching: find.byWidgetPredicate(
          (w) => w is RichText || w is EditableText,
        ),
      );
      for (final text in tester.widgetList(texts)) {
        final span = text is RichText
            ? text.text
            : tester
                  .state<EditableTextState>(find.byWidget(text))
                  .renderEditable
                  .text!;
        span.visitChildren((span) {
          final ground = span.style?.backgroundColor;
          if (span is TextSpan && ground != null) {
            found.add(span.text!);
            if (ground == const Color(0xFFCB4516)) shown = span.text;
          }
          return true;
        });
      }
      return [shown, ...found];
    }

    Finder page(String scene) =>
        find.byWidgetPredicate((w) => w is FreeSheet && w.id == scene);

    testWidgets('leads to the place on the page, and closes there', (
      tester,
    ) async {
      final long = [
        for (var i = 1; i <= 200; i++) 'Absatz $i: Der Wind dreht noch einmal.',
      ].join('\n');
      await open(tester, source: harbour(first: long));
      await typist.press(LogicalKeyboardKey.keyF, control: true);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'absatz 150');
      await tester.pumpAndSettle();
      expect(find.text('1 von 1'), findsOneWidget);
      expect(marks(tester, page('s1')), ['Absatz 150', 'Absatz 150']);
      final at = long.indexOf('Absatz 150');
      await typist.press(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(desk(tester).place, sheet('s1'));
      expect(desk(tester).text.start, at);
      expect(desk(tester).text.end, at + 'Absatz 150'.length);
      final field = tester
          .state<EditableTextState>(
            find.descendant(
              of: page('s1'),
              matching: find.byType(EditableText),
            ),
          )
          .renderEditable;
      final y = field
          .localToGlobal(
            field.getLocalRectForCaret(TextPosition(offset: at)).center,
          )
          .dy;
      expect(y, inInclusiveRange(60, 880));
      expect(marks(tester, page('s1')), [null]);
      await settle(tester);
    }, variant: desktop);

    testWidgets('goes through pages and lines alike, and replaces in both', (
      tester,
    ) async {
      await open(tester);
      desk(tester).write(sheet('s1'), offset: harbourText.indexOf('MIRA'));
      await tester.pump();
      await typist.press(LogicalKeyboardKey.keyF, control: true);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'en');
      await tester.pumpAndSettle();
      final find_ = desk(tester).find;
      final all = find_.hits.length;
      // Behind the caret, not at the beginning.
      expect(find_.place, (id: 's1', offset: harbourText.indexOf('en.')));
      expect(marks(tester, page('s1')), ['en', 'en']);
      find_.step(1);
      await tester.pumpAndSettle();
      expect(find_.place!.id, isNot('s1'));
      expect(marks(tester, page('s1')), [null, 'en']);
      find_.step(-1);
      find_.replace('ä');
      await tester.pumpAndSettle();
      expect(editor.draft('s1').value, endsWith('Möwä.'));
      expect(find_.hits, hasLength(all - 1));
      find_.replaceAll('_');
      await tester.pumpAndSettle();
      expect(editor.draft('s3').value, 'Alle wart_.\nKeiner sagt etwas.');
      // Writing goes on beside the search, and shows what it finds.
      desk(tester)
        ..undo()
        ..undo()
        ..write(sheet('s1'));
      await tester.pumpAndSettle();
      expect(desk(tester).field.hasFocus, isTrue);
      expect(marks(tester, page('s1')), contains('en'));
      await typist.type(' Offen.');
      await tester.pumpAndSettle();
      expect(marks(tester, page('s1')).skip(1), ['en', 'en']);
      desk(tester).undo();
      expect(editor.draft('s1').value, harbourText);
      await settle(tester);
    }, variant: desktop);

    testWidgets('finds what is only shown from its lines', (tester) async {
      await open(tester);
      desk(tester).writeFreely('s2');
      await tester.pumpAndSettle();
      desk(tester).write(sheet('s2'), offset: 0);
      await tester.pump();
      final find_ = desk(tester).find
        ..look(const ScriptSearch('kaffee'), from: 's2');
      await tester.pumpAndSettle();
      expect(marks(tester, page('s2')), ['Kaffee', 'Kaffee']);
      find_.replace('Tee');
      await tester.pumpAndSettle();
      expect(editor.block('b1').value!.text, 'Zwei Tee, bitte.');
      // Nothing of the old text comes back with the next letter.
      expect(desk(tester).text.line, contains('Zwei Tee, bitte.'));
      expect(editor.draft('s2').value, isEmpty);
      find_.close();
      await settle(tester);
    }, variant: desktop);
  });

  testWidgets('the numbers of the pages stand beside a long text', (
    tester,
  ) async {
    final long = [
      for (var i = 1; i <= 200; i++) 'Absatz $i: Der Wind dreht noch einmal.',
    ].join('\n');
    await open(tester, source: harbour(first: long));
    final marks = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.foregroundPainter)
        .whereType<PageMark>()
        .expand((mark) => mark.marks)
        .toList();
    expect(marks.length, greaterThan(2));
    expect(marks.first.page, 2);
    expect(marks[1].y - marks[0].y, greaterThan(600));
  }, variant: desktop);

  testWidgets('a very long scene is typed in as fast as a plain field', (
    tester,
  ) async {
    final long = [
      for (var i = 1; i <= 160; i++)
        'MIRA: Das ist Absatz $i, und er ist so lang wie die meisten. '
            'Danach kommt noch ein Satz.',
    ].join('\n\n');
    expect(long.length, greaterThan(14000));
    final at = long.indexOf('Absatz 80,');

    /// In the middle, in microseconds with the frame that shows it.
    Future<int> perKey() async {
      final times = <int>[], watch = Stopwatch();
      for (var i = 0; i < 60; i++) {
        watch
          ..reset()
          ..start();
        await typist.type(i % 6 == 5 ? ' ' : 'a');
        times.add((watch..stop()).elapsedMicroseconds);
      }
      times.sort();
      return times[times.length ~/ 2];
    }

    typist = Typist(tester);
    final plain = TextEditingController(text: long);
    addTearDown(plain.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.light),
        home: Scaffold(
          body: SingleChildScrollView(
            child: TextField(
              controller: plain,
              autofocus: true,
              maxLines: null,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    plain.selection = TextSelection.collapsed(offset: at);
    await tester.pump();
    final field = await perKey();
    await tester.pumpWidget(const SizedBox());

    await open(
      tester,
      source: harbour(first: long),
      at: 's1',
      offset: at,
    );
    final page = await perKey();
    debugPrint('Je Zeichen: $field µs im Feld, $page µs auf dem Blatt');
    expect(editor.draft('s1').value.length, long.length + 60);
    expect(page, lessThan(field * 4 + 8000));
    await settle(tester);
  }, variant: desktop);

  testWidgets('the chosen way is told, to be kept', (tester) async {
    await open(tester, source: lakeSource());
    await tester.tap(find.text('Frei').first);
    await tester.pumpAndSettle();
    expect(ways, [true]);
    expect(find.byType(FreeSheet), findsOneWidget);
    expect(editor.changes, 0);
    await tester.tap(
      find
          .descendant(
            of: find.byType(FreeChoice),
            matching: find.text('Gegliedert'),
          )
          .first,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(ways, [true, false]);
    expect(find.byType(FreeSheet), findsNothing);
  }, variant: desktop);

  group('Quality', () {
    for (final (size, scale, brightness) in [
      (const Size(390, 844), 1.0, Brightness.light),
      (const Size(390, 844), 1.0, Brightness.dark),
      (const Size(320, 568), 2.0, Brightness.light),
      (const Size(1440, 900), 1.0, Brightness.light),
      (const Size(1440, 900), 1.0, Brightness.dark),
    ]) {
      testWidgets('$size x$scale ${brightness.name}', (tester) async {
        // How the lines of a scene do is looked at elsewhere, and so are the
        // names of the views.
        final play = harbour();
        await open(
          tester,
          source: ScriptSource(
            productionId: play.productionId,
            roles: play.roles,
            scenes: [
              for (final scene in play.scenes)
                if (scene.isFree) scene,
              const SourceScene(id: 's4', number: '4'),
            ],
            blocks: const [],
          ),
          size: size,
          scale: scale,
          brightness: brightness,
        );
        Future<List<String>> problems() async => [
          for (final problem in await pageProblems(tester))
            if (!problem.startsWith('„Figuren“')) problem,
        ];
        expect(tester.takeException(), isNull);
        expect(await problems(), isEmpty);
        desk(tester).write(sheet('s1'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        desk(tester).insertText('Szene 1: A\n\nEins.\n\nSzene 2: B\n\nZwei.');
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(await problems(), isEmpty);
        await tester.pumpWidget(const SizedBox());
      });
    }
  });
}

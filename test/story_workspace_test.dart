import 'dart:ui' show ViewFocusDirection, ViewFocusEvent, ViewFocusState;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/features/script_editor/domain/story/story_edits.dart';
import 'package:theater_app/features/script_editor/ui/manuscript/manuscript_view.dart';
import 'package:theater_app/features/script_editor/ui/panels/scene_rail.dart';
import 'package:theater_app/features/script_editor/ui/panels/side_column.dart';
import 'package:theater_app/features/script_editor/ui/story/figures/figures_view.dart';
import 'package:theater_app/features/script_editor/ui/story/story_desk.dart';
import 'package:theater_app/features/script_editor/ui/story/strands/strands_view.dart';
import 'package:theater_app/features/script_editor/ui/workspace/editor_workspace.dart';
import 'package:theater_app/features/script_editor/ui/workspace/find_bar.dart';
import 'package:theater_app/features/script_editor/ui/workspace/start_page.dart';
import 'package:theater_app/features/script_editor/ui/workspace/tab_line.dart';
import 'package:theater_app/features/script_editor/ui/workspace/view_tabs.dart';
import 'package:theater_app/features/script_editor/ui/workspace/workbench.dart';

import 'probentag_fixture.dart' show brokenWords;
import 'script_editor_ui_keyboard.dart';
import 'script_editor_ui_memory.dart' show emptySource;
import 'story_fixture.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('de');
    await loadStoryFonts();
  });

  final desktop = TargetPlatformVariant.only(TargetPlatform.linux);
  final phone = TargetPlatformVariant.only(TargetPlatform.android);
  const small = Size(390, 844);
  late MemoryEditor editor;
  late Typist typist;
  late List<StoryArea?> areas;

  Future<void> open(
    WidgetTester tester, {
    MemoryEditor? script,
    Size size = const Size(1440, 900),
    double scale = 1,
    Brightness brightness = Brightness.light,
    StoryArea? area,
    bool pushed = false,
  }) async {
    setDevice(tester, size, textScale: scale);
    typist = Typist(tester);
    editor = script ?? storyEditor();
    areas = [];
    addTearDown(editor.dispose);
    final page = EditorWorkspace(
      key: UniqueKey(),
      editor: editor,
      title: 'Der letzte Bus',
      area: area,
      onArea: areas.add,
    );
    await tester.pumpWidget(
      stageApp(
        pushed
            ? Builder(
                builder: (context) => TextButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(builder: (_) => page),
                  ),
                  child: const Text('Zum Drehbuch'),
                ),
              )
            : page,
        brightness: brightness,
      ),
    );
    if (pushed) await tester.tap(find.text('Zum Drehbuch'));
    await tester.pumpAndSettle();
  }

  Workbench bench(WidgetTester tester) =>
      tester.state<State<EditorWorkspace>>(find.byType(EditorWorkspace))
          as Workbench;

  EditorView view(WidgetTester tester) =>
      areas.lastOrNull == null ? EditorView.write : EditorView.of(areas.last!);

  Finder tab(EditorView view) => find.descendant(
    of: find.byType(ViewTabs),
    matching: find.text(view.label),
  );

  Finder tip(String start) => find.byWidgetPredicate(
    (w) => w is Tooltip && (w.message ?? '').startsWith(start),
  );

  /// The button of a phone, and the arrow of a browser.
  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  }

  testWidgets('all views can be reached, at any width and size', (
    tester,
  ) async {
    for (final (size, scale) in [
      (const Size(320, 640), 1.0),
      (const Size(320, 640), 2.0),
      (small, 1.0),
      (small, 2.0),
      (const Size(844, 390), 1.0),
      (const Size(768, 1024), 1.0),
      (const Size(1024, 768), 1.0),
      (const Size(1320, 860), 1.0),
      (const Size(1440, 900), 1.0),
      (const Size(1440, 900), 2.0),
      (const Size(1920, 1080), 1.0),
    ]) {
      await open(tester, size: size, scale: scale);
      final reason = '$size x$scale';
      final name = '${size.width.toInt()}-$scale';
      await shoot(tester, 'write-$name');
      final box = tester.getRect(find.byType(ViewTabs));
      expect(box.left, greaterThanOrEqualTo(0), reason: reason);
      expect(box.right, lessThanOrEqualTo(size.width), reason: reason);
      final list = tip('Alle Ansichten');
      if (list.evaluate().isEmpty) {
        // Then all six are to be read at once.
        for (final to in EditorView.values) {
          final label = tester.getRect(tab(to));
          expect(label.left, greaterThanOrEqualTo(box.left), reason: reason);
          expect(label.right, lessThanOrEqualTo(box.right), reason: reason);
        }
      } else {
        await tester.tap(list);
        await tester.pumpAndSettle();
        for (final to in EditorView.values) {
          expect(find.text(to.label), findsAtLeast(1), reason: reason);
        }
        await shoot(tester, 'views-$name');
        await tester.tap(find.text('Notizbuch').last);
        await tester.pumpAndSettle();
        expect(areas.last, StoryArea.notebook, reason: reason);
        // The chosen one comes into view.
        final chosen = tester.getRect(tab(EditorView.notebook));
        expect(chosen.right, lessThanOrEqualTo(box.right - 44));
        expect(chosen.left, greaterThanOrEqualTo(box.left));
        await shoot(tester, 'notebook-$name');
      }
      expect(tester.takeException(), isNull, reason: reason);
    }
  }, variant: phone);

  testWidgets('with the keyboard up the views are in the menu', (tester) async {
    await open(tester, size: small);
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();
    expect(find.byType(ViewTabs), findsNothing);
    await tester.tap(find.byTooltip('Mehr').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ansicht wechseln'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Notizbuch').last);
    await tester.pumpAndSettle();
    expect(areas.last, StoryArea.notebook);
    expect(tester.takeException(), isNull);
  }, variant: phone);

  testWidgets('every view has a key, and columns are only beside the text', (
    tester,
  ) async {
    await open(tester);
    expect(find.byType(SideColumn), findsOneWidget);
    for (final (key, to) in [
      (LogicalKeyboardKey.digit3, EditorView.characters),
      (LogicalKeyboardKey.digit6, EditorView.concept),
      (LogicalKeyboardKey.digit2, EditorView.plan),
      (LogicalKeyboardKey.digit5, EditorView.notebook),
      (LogicalKeyboardKey.digit4, EditorView.strands),
    ]) {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(view(tester), to);
      expect(find.byType(SideColumn), findsNothing);
      expect(find.byType(SceneRail), findsNothing);
      await shoot(tester, 'view-${to.name}');
    }
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(view(tester), EditorView.write);
    expect(find.byType(SideColumn), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: desktop);

  testWidgets('pages that share a view stay as they were left', (tester) async {
    await open(tester);
    final story = bench(tester).story;
    for (final (from, page, to) in [
      (StoryArea.strands, find.byType(StrandsView), StoryArea.timeline),
      (StoryArea.figures, find.byType(FiguresView), StoryArea.wishes),
    ]) {
      story.show(from);
      await tester.pumpAndSettle();
      final before = tester.element(page);
      story.show(to);
      await tester.pumpAndSettle();
      expect(page, findsNothing, reason: 'hidden, but there');
      story.show(StoryArea.concept);
      await tester.pumpAndSettle();
      story.show(from);
      await tester.pumpAndSettle();
      expect(tester.element(page), same(before));
    }
  }, variant: desktop);

  testWidgets('the help with the keys begins with those of the view', (
    tester,
  ) async {
    await open(tester);
    for (final (area, first) in [
      (null, 'Schreiben'),
      (StoryArea.scenes, 'Szenen'),
      (StoryArea.strands, 'Stränge'),
      (StoryArea.notebook, 'Notizbuch'),
      (StoryArea.concept, 'Überall'),
    ]) {
      if (area != null) bench(tester).story.show(area);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Mehr').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tasten'));
      await tester.pumpAndSettle();
      if (area == StoryArea.scenes) await shoot(tester, 'keys');
      final titles = tester
          .widgetList<Semantics>(
            find.descendant(
              of: find.byType(AlertDialog),
              matching: find.byWidgetPredicate(
                (w) => w is Semantics && w.properties.header == true,
              ),
            ),
          )
          .map((w) => (w.child! as Text).data)
          .toList();
      expect(titles.first, first);
      expect(titles, hasLength(10));
      await tester.tap(find.text('Schließen'));
      await tester.pumpAndSettle();
    }
  }, variant: desktop);

  testWidgets('back goes the way of the links, then out', (tester) async {
    await open(tester, size: small, pushed: true);
    final story = bench(tester).story;
    // A tab chosen by hand is one step from where one began.
    await tester.ensureVisible(tab(EditorView.plan));
    await tester.tap(tab(EditorView.plan));
    await tester.pumpAndSettle();
    await tester.tap(tab(EditorView.strands));
    await tester.pumpAndSettle();
    await back(tester);
    expect(view(tester), EditorView.write);
    // Links are gone back one by one.
    story.show(StoryArea.concept);
    await tester.pumpAndSettle();
    story.show(StoryArea.timeline);
    await tester.pumpAndSettle();
    await back(tester);
    expect(areas.last, StoryArea.concept);
    await back(tester);
    expect(view(tester), EditorView.write);
    await back(tester);
    expect(find.byType(EditorWorkspace), findsNothing);
    expect(find.text('Zum Drehbuch'), findsOneWidget);
  }, variant: phone);

  testWidgets('the arrow at the top leaves from any view', (tester) async {
    await open(tester, size: small, pushed: true);
    await tester.tap(tab(EditorView.plan));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Zurück'));
    await tester.pumpAndSettle();
    expect(find.byType(EditorWorkspace), findsNothing);
  }, variant: phone);

  testWidgets('what lies above the editor does not cover where a link leads', (
    tester,
  ) async {
    await open(tester, size: small, pushed: true);
    final story = bench(tester).story;
    final under = tester.element(find.byType(ManuscriptView));

    Future<void> cover() async {
      Navigator.of(under).push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Seite darüber')),
        ),
      );
      await tester.pumpAndSettle();
      showModalBottomSheet<void>(
        context: tester.element(find.text('Seite darüber')),
        builder: (_) => const Text('Blatt darüber'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Blatt darüber'), findsOneWidget);
    }

    void isFree(String way) {
      expect(find.text('Blatt darüber'), findsNothing, reason: way);
      expect(find.text('Seite darüber'), findsNothing, reason: way);
      expect(find.byType(EditorWorkspace), findsOneWidget, reason: way);
    }

    await cover();
    story.show(StoryArea.notebook);
    await tester.pumpAndSettle();
    isFree('show');
    expect(areas.last, StoryArea.notebook);
    await cover();
    story.openScene('s3');
    await tester.pumpAndSettle();
    isFree('openScene');
    expect(view(tester), EditorView.write);
    expect(bench(tester).reading.value, 's3');
    await cover();
    story.openBlock(editor.source.blocks.first.id);
    await tester.pumpAndSettle();
    isFree('openBlock');
    // The page one is on already shows a choice above itself.
    story.show(StoryArea.concept);
    await tester.pumpAndSettle();
    await cover();
    story.show(StoryArea.concept);
    await tester.pumpAndSettle();
    expect(find.text('Blatt darüber'), findsNothing);
    expect(find.text('Seite darüber'), findsOneWidget);
  }, variant: phone);

  testWidgets('a sheet with the scenes or the story closes once, not twice', (
    tester,
  ) async {
    await open(tester, size: small, pushed: true);
    await tester.tap(tip('Szenen'));
    await tester.pumpAndSettle();
    await tester.tap(
      find
          .descendant(
            of: find.byType(SceneRail),
            matching: find.textContaining(editor.source.scenes[2].title),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(find.byType(SceneRail), findsNothing);
    expect(find.byType(ManuscriptView), findsOneWidget);
    expect(bench(tester).reading.value, 's3');
  }, variant: phone);

  testWidgets('the key of a view works in the middle of the strands', (
    tester,
  ) async {
    await open(tester);
    bench(tester).story.show(StoryArea.strands);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Er hält ihr den Stuhl').first);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit5, character: '5');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(areas.last, StoryArea.notebook);
  }, variant: desktop);

  testWidgets('undo leads to the card it changed', (tester) async {
    await open(tester);
    final story = bench(tester).story;
    editor.updateCard('frage', {'title': 'Warum sieht ihn niemand?'});
    await tester.pumpAndSettle();
    bench(tester).desk.undo();
    await tester.pumpAndSettle();
    expect(areas.last, StoryArea.notebook);
    expect(story.page.value, 'frage');
    // An event, while the notes are in front.
    editor.updateCard('fahrt', {'when': 'Sonntag'});
    bench(tester).desk.undo();
    await tester.pumpAndSettle();
    expect(areas.last, StoryArea.timeline);
    // Where it is in sight one stays.
    story.show(StoryArea.scenes);
    await tester.pumpAndSettle();
    editor.updateCard('panne', {'done': true});
    bench(tester).desk.undo();
    await tester.pumpAndSettle();
    expect(areas.last, StoryArea.scenes);
    // Of a card that is gone at least its page.
    final page = editor.addPage(title: 'Neu');
    bench(tester).desk.undo();
    await tester.pumpAndSettle();
    expect(editor.card(page), isNull);
    expect(areas.last, StoryArea.notebook);
    // And a line leads back to the text.
    final line = editor.source.blocks[3];
    editor.updateBlock(line.id, text: 'Ganz anders.');
    bench(tester).desk.undo();
    await tester.pumpAndSettle();
    expect(view(tester), EditorView.write);
    expect(bench(tester).desk.lineId, line.id);
    expect(editor.block(line.id).value!.text, line.text);
    await settle(tester);
  }, variant: desktop);

  testWidgets('undo leads to the scene it changed', (tester) async {
    await open(tester);
    final story = bench(tester).story;
    editor.updateScene('s5', title: 'Ganz anders');
    story.show(StoryArea.notebook);
    await tester.pumpAndSettle();
    bench(tester).desk.undo();
    await tester.pumpAndSettle();
    expect(areas.last, StoryArea.scenes);
    expect(
      find.byKey(const ValueKey('plan-title-s5')).hitTestable(),
      findsOneWidget,
    );
    expect(story.scene.value, isNull);
    await settle(tester);
  }, variant: desktop);

  testWidgets('a page of its own takes down a thought and leads on', (
    tester,
  ) async {
    await open(tester, size: small);
    final story = bench(tester).story..open('role:MARTA');
    await tester.pumpAndSettle();
    expect(find.text('Figuren').hitTestable(), findsOneWidget);
    await tester.tap(tip('Gedanke festhalten').hitTestable());
    await tester.pumpAndSettle();
    await typist.type('Sie singt im Schlaf');
    await shoot(tester, 'page-capture');
    await tester.tap(find.text('Festhalten'));
    await tester.pumpAndSettle();
    expect(
      editor.story.pages.any((page) => page.title == 'Sie singt im Schlaf'),
      isTrue,
    );
    // The page is still there.
    expect(find.text('Figuren').hitTestable(), findsOneWidget);
    // The same by key, and with the other one to any place.
    await typist.press(LogicalKeyboardKey.keyJ, control: true);
    await tester.pumpAndSettle();
    expect(find.text('Festhalten'), findsOneWidget);
    await back(tester);
    await typist.press(LogicalKeyboardKey.keyK, control: true);
    await tester.pumpAndSettle();
    await typist.type('vereinsfahrt');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(areas.last, StoryArea.notebook);
    expect(story.page.value, 'recherche');
    // Another view covers nothing any more.
    await typist.press(LogicalKeyboardKey.keyK, control: true);
    await tester.pumpAndSettle();
    await typist.type('stoff');
    await shoot(tester, 'page-jump');
    await tester.tap(find.text('Stoff', findRichText: true).last);
    await tester.pumpAndSettle();
    expect(areas.last, StoryArea.concept);
    expect(tip('Zurück').hitTestable(), findsNothing);
    await settle(tester);
  }, variant: phone);

  testWidgets('undo by key works on a page of the story', (tester) async {
    await open(tester);
    bench(tester).story.show(StoryArea.concept);
    await tester.pumpAndSettle();
    editor.updateCard('bus', {'title': 'Kommt er?'});
    await typist.press(LogicalKeyboardKey.keyZ, control: true);
    await tester.pumpAndSettle();
    expect(editor.card('bus')!.title, 'Kommt der Bus noch?');
    expect(areas.last, StoryArea.strands);
  }, variant: desktop);

  group('undo by key in a field', () {
    /// Writes ` neu` into [field], takes it back by key and brings it again:
    /// one step each, wherever the field is.
    Future<void> check(
      WidgetTester tester,
      Finder field, {
      required String Function() read,
    }) async {
      final before = read();
      await tester.ensureVisible(field);
      await tester.tap(field);
      await tester.pumpAndSettle();
      // Something older, which must not go along.
      editor.updateCard('bus', {'title': 'Kommt er?'});
      final value = tester.widget<EditableText>(
        find.descendant(of: field, matching: find.byType(EditableText)),
      );
      expect(value.focusNode.hasFocus, isTrue);
      await tester.enterText(field, '${value.controller.text} neu');
      await tester.pumpAndSettle();
      expect(read(), '$before neu');
      await typist.press(LogicalKeyboardKey.keyZ, control: true);
      await tester.pumpAndSettle();
      expect(read(), before);
      expect(value.controller.text, before);
      expect(editor.card('bus')!.title, 'Kommt er?');
      await typist.press(LogicalKeyboardKey.keyZ, control: true, shift: true);
      await tester.pumpAndSettle();
      expect(read(), '$before neu');
      expect(value.controller.text, '$before neu');
      await typist.press(LogicalKeyboardKey.keyZ, control: true);
      await tester.pumpAndSettle();
      expect(read(), before);
    }

    Finder fieldWith(String text) => find.byWidgetPredicate(
      (w) => w is TextField && w.controller?.text == text,
    );

    for (final (name, size) in [
      ('beside the list', const Size(1440, 900)),
      ('on a page of its own', small),
    ]) {
      testWidgets('of a character, $name', (tester) async {
        await open(tester, size: size);
        bench(tester).story.open('role:PAUL');
        await tester.pumpAndSettle();
        String want() => editor.story.figure('role:PAUL')!.card!['want'];
        await check(tester, fieldWith(want()), read: want);
        expect(areas.last, StoryArea.figures);
        await settle(tester);
      }, variant: desktop);
    }

    testWidgets('of a note', (tester) async {
      await open(tester);
      bench(tester).story.open('card:recherche');
      await tester.pumpAndSettle();
      String text() => editor.card('recherche')!.text;
      await check(tester, fieldWith(text()), read: text);
      expect(areas.last, StoryArea.notebook);
      await settle(tester);
    }, variant: desktop);
  });

  group('an empty play', () {
    MemoryEditor empty() => MemoryEditor(emptySource(), isDraft: true);

    testWidgets('offers five ways to begin', (tester) async {
      for (final (size, scale, brightness) in [
        (const Size(1440, 900), 1.0, Brightness.light),
        (const Size(1440, 900), 1.0, Brightness.dark),
        (small, 1.0, Brightness.light),
        (const Size(320, 640), 2.0, Brightness.dark),
      ]) {
        await open(
          tester,
          script: empty(),
          size: size,
          scale: scale,
          brightness: brightness,
        );
        await shoot(
          tester,
          'start-${size.width.toInt()}-$scale-${brightness.name}',
        );
        for (final way in [
          'Losschreiben',
          'Eine Idee festhalten',
          'Eine Figur',
          'Der Stoff in einem Satz',
          'Vorhandenen Text einfügen',
        ]) {
          expect(find.text(way), findsOneWidget);
        }
        expect(tester.takeException(), isNull, reason: '$size x$scale');
        expect(brokenWords(tester), isEmpty, reason: '$size x$scale');
      }
    }, variant: desktop);

    testWidgets('with a character', (tester) async {
      await open(tester, script: empty(), size: small);
      await tester.tap(find.text('Eine Figur'));
      await tester.pumpAndSettle();
      await shoot(tester, 'start-figure');
      await tester.enterText(
        find.widgetWithText(TextField, 'Name der Figur'),
        'Marta',
      );
      await tester.tap(find.byTooltip('Figur anlegen'));
      await tester.pumpAndSettle();
      expect(editor.story.figures.single.name, 'Marta');
      expect(areas.last, StoryArea.figures);
    }, variant: phone);

    testWidgets('with a sentence', (tester) async {
      await open(tester, script: empty());
      await tester.tap(find.text('Der Stoff in einem Satz'));
      await tester.pumpAndSettle();
      await typist.type('Ein Bus kommt nicht.');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(editor.story.concept!['logline'], 'Ein Bus kommt nicht.');
      expect(areas.last, StoryArea.concept);
    }, variant: desktop);

    testWidgets('and keeps what was typed without Enter', (tester) async {
      await open(tester, script: empty());
      await tester.tap(find.text('Der Stoff in einem Satz'));
      await tester.pumpAndSettle();
      await typist.type('Ein Bus kommt nicht.');
      await tester.tap(find.text('Eine Figur'));
      await tester.pumpAndSettle();
      await typist.type('Marta');
      await tester.tap(find.text('Notizbuch'));
      await tester.pumpAndSettle();
      expect(editor.story.concept!['logline'], 'Ein Bus kommt nicht.');
      expect(editor.story.figures.single.name, 'Marta');

      // Back there the sentence is still in its field, the name is done with.
      await tester.tap(find.text('Schreiben'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Der Stoff in einem Satz'));
      await tester.pumpAndSettle();
      expect(find.text('Ein Bus kommt nicht.'), findsOneWidget);
      await tester.tap(find.text('Eine Figur'));
      await tester.pumpAndSettle();
      final name = find.widgetWithText(TextField, 'Name der Figur');
      await tester.enterText(name, 'P');
      await tester.enterText(name, 'Paul');
      expect(editor.story.figures.map((f) => f.name), ['Marta', 'Paul']);
      await tester.enterText(name, '');
      expect(editor.story.figures.map((f) => f.name), ['Marta']);
    }, variant: desktop);

    testWidgets('with a scene, and nothing asked', (tester) async {
      await open(tester, script: empty(), size: small);
      await tester.tap(find.text('Losschreiben'));
      await tester.pumpAndSettle();
      expect(editor.source.scenes, hasLength(1));
      expect(find.byType(ManuscriptView), findsOneWidget);
    }, variant: phone);

    testWidgets('with nothing but plans opens where one was', (tester) async {
      MemoryEditor planned() => empty()..addFigure('Marta');
      // Unknown on this device: with what was added last.
      await open(tester, script: planned()..addPage(title: 'Idee'));
      expect(find.byType(StartPage), findsNothing);
      expect(
        tester.widget<ViewTabs>(find.byType(ViewTabs)).view,
        EditorView.notebook,
      );
      await open(tester, script: planned(), area: StoryArea.timeline);
      expect(bench(tester).story.plotArea.value, StoryArea.timeline);
      expect(
        tester.widget<ViewTabs>(find.byType(ViewTabs)).view,
        EditorView.strands,
      );
      // With text the text comes first.
      await open(tester, area: StoryArea.timeline);
      expect(find.byType(ManuscriptView), findsOneWidget);
    }, variant: desktop);

    testWidgets('can print its plans', (tester) async {
      Future<bool> canPrint() async {
        await tester.tap(find.byTooltip('Mehr'));
        await tester.pumpAndSettle();
        final entry = tester.widget<MenuItemButton>(
          find.ancestor(
            of: find.text('Drucken & Exportieren …'),
            matching: find.byType(MenuItemButton),
          ),
        );
        return entry.onPressed != null;
      }

      await open(tester, script: empty());
      expect(await canPrint(), isFalse);
      await open(tester, script: empty()..addFigure('Marta'));
      expect(await canPrint(), isTrue);
      await tester.tap(find.text('Drucken & Exportieren …'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await shoot(tester, 'print-plans');
    }, variant: desktop);
  });

  testWidgets('a thought can be taken down from any view', (tester) async {
    for (final size in [const Size(1440, 900), small, const Size(320, 640)]) {
      await open(tester, size: size);
      for (final area in [null, ...StoryArea.values]) {
        if (area != null) bench(tester).story.show(area);
        await tester.pumpAndSettle();
        final button = find.ancestor(
          of: tip('Gedanke festhalten'),
          matching: find.byType(IconButton),
        );
        expect(button, findsOneWidget, reason: '$area $size');
        final box = tester.getRect(button);
        expect(box.shortestSide, greaterThanOrEqualTo(44));
        expect(box.right, lessThanOrEqualTo(size.width));
      }
    }
  }, variant: phone);

  testWidgets('a thought by key leaves the field as it is', (tester) async {
    await open(tester);
    final line = editor.source.blocks[3];
    bench(tester).desk.write(WritingPlace(line.id));
    await tester.pumpAndSettle();
    await typist.type(' Und');
    await typist.press(LogicalKeyboardKey.keyJ, control: true);
    await tester.pumpAndSettle();
    await shoot(tester, 'capture');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(editor.block(line.id).value!.text, '${line.text} Und');
    expect(bench(tester).desk.lineId, line.id);
    await settle(tester);
  }, variant: desktop);

  testWidgets('in a browser a sheet does not take the keys along', (
    tester,
  ) async {
    await open(tester, script: MemoryEditor(emptySource(), isDraft: true));
    for (final key in [LogicalKeyboardKey.keyJ, LogicalKeyboardKey.keyK]) {
      await typist.press(key, control: true);
      await tester.pumpAndSettle();
      await typist.type('Mond');
      key == LogicalKeyboardKey.keyJ
          ? await typist.press(LogicalKeyboardKey.enter, control: true)
          : await typist.press(LogicalKeyboardKey.escape);
      // What the browser tells when the field in it is gone.
      tester.binding.handleViewFocusChanged(
        ViewFocusEvent(
          viewId: tester.view.viewId,
          state: ViewFocusState.unfocused,
          direction: ViewFocusDirection.undefined,
        ),
      );
      await tester.idle();
      final focus = FocusManager.instance;
      expect(focus.primaryFocus, focus.rootScope, reason: 'lost for now');
      await tester.pumpAndSettle();
      await typist.press(LogicalKeyboardKey.keyK, control: true);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget, reason: key.keyLabel);
      await typist.press(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }
    await settle(tester);
  }, variant: desktop);

  group('the palette', () {
    Future<void> jump(WidgetTester tester, String text) async {
      await typist.press(LogicalKeyboardKey.keyK, control: true);
      await tester.pumpAndSettle();
      await typist.type(text);
      await tester.pumpAndSettle();
    }

    testWidgets('finds everything in the story and leads there', (
      tester,
    ) async {
      await open(tester);
      await typist.press(LogicalKeyboardKey.keyK, control: true);
      await tester.pumpAndSettle();
      await shoot(tester, 'palette-empty');
      await typist.type('samstag');
      await tester.pumpAndSettle();
      await shoot(tester, 'palette-text');
      expect(find.textContaining('Fürchtet: '), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      for (final (text, area) in [
        ('Warum merkt', StoryArea.notebook),
        ('Buslinie', StoryArea.timeline),
        ('Alte Freunde', StoryArea.relations),
        ('Der letzte Fahrgast', StoryArea.figures),
        ('Nur eine Bank', StoryArea.strands),
        ('Stillstand', StoryArea.structure),
        ('Wunschb', StoryArea.wishes),
        ('stoff', StoryArea.concept),
      ]) {
        await jump(tester, text);
        await typist.press(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(areas.last, area, reason: text);
      }
      await settle(tester);
    }, variant: desktop);

    testWidgets('shows a character once, with the way to the lines', (
      tester,
    ) async {
      await open(tester);
      await jump(tester, 'marta');
      await shoot(tester, 'palette-role');
      final rows = find.descendant(
        of: find.byType(Dialog),
        matching: find.text('Figur'),
      );
      expect(rows, findsOneWidget);
      await typist.press(LogicalKeyboardKey.enter, shift: true);
      await tester.pumpAndSettle();
      expect(view(tester), EditorView.write);
      final line = editor.block(bench(tester).desk.lineId!).value!;
      expect(line.roles, contains('MARTA'));
      await settle(tester);
    }, variant: desktop);

    testWidgets('still looks in the text', (tester) async {
      await open(tester);
      await jump(tester, 'xyzzy');
      expect(find.text('Nichts gefunden.'), findsOneWidget);
      expect(find.text('Im Text nach „xyzzy“ suchen'), findsOneWidget);
      await typist.press(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(FindBar), findsOneWidget);
      await settle(tester);
    }, variant: desktop);

    testWidgets('fits a small window with large letters', (tester) async {
      await open(
        tester,
        size: const Size(320, 640),
        scale: 2,
        brightness: Brightness.dark,
      );
      bench(tester).story.show(StoryArea.notebook);
      await tester.pumpAndSettle();
      await jump(tester, 'bus');
      await shoot(tester, 'palette-320');
      expect(tester.takeException(), isNull);
    }, variant: desktop);
  });

  testWidgets(
    'the tabs beside the text can be read, the chosen one is seen',
    (tester) async {
      await open(tester);
      final column = find.byType(SideColumn);
      for (final name in ['Szene', 'Rollen', 'Prüfung', 'Notizen', 'Verlauf']) {
        final label = find.descendant(
          of: find.descendant(
            of: column,
            matching: find.byWidgetPredicate((w) => w is TabLine),
          ),
          matching: find.text(name),
        );
        if (label.evaluate().isEmpty) continue;
        expect(
          tester.getRect(label).right,
          lessThanOrEqualTo(tester.getRect(column).right),
          reason: name,
        );
      }
      await shoot(tester, 'side');
      await open(tester, size: small, scale: 2);
      await tester.tap(tip('Story, Rollen'));
      await tester.pumpAndSettle();
      await shoot(tester, 'side-390-2.0');
      expect(tester.takeException(), isNull);
    },
    variant: desktop,
  );
}

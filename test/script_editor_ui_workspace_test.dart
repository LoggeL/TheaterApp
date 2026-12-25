import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/ui/actions/edit_dialogs.dart';
import 'package:theater_app/features/script_editor/ui/dialogs/paste_preview.dart';
import 'package:theater_app/features/script_editor/ui/line_look.dart';
import 'package:theater_app/features/script_editor/ui/manuscript/conflict_card.dart';
import 'package:theater_app/features/script_editor/ui/manuscript/line_row.dart';
import 'package:theater_app/features/script_editor/ui/manuscript/manuscript_view.dart';
import 'package:theater_app/features/script_editor/ui/panels/panel_parts.dart';
import 'package:theater_app/features/script_editor/ui/panels/scene_rail.dart';
import 'package:theater_app/features/script_editor/ui/panels/side_column.dart';
import 'package:theater_app/features/script_editor/ui/planning/planning.dart';
import 'package:theater_app/features/script_editor/ui/workspace/editor_workspace.dart';
import 'package:theater_app/features/script_editor/ui/workspace/keyboard_bar.dart';
import 'package:theater_app/features/script_editor/ui/workspace/view_tabs.dart';
import 'package:theater_app/features/script_editor/ui/workspace/workbench.dart';

import 'probentag_fixture.dart' show loadRoboto, setDevice;
import 'script_editor_planning_fixture.dart' show longPlay;
import 'script_editor_planning_views_test.dart' show castController;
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

  Future<void> open(
    WidgetTester tester, {
    ScriptSource? source,
    Size size = const Size(1440, 900),
    double scale = 1,
    Brightness brightness = Brightness.light,
    bool draft = false,
    String? blockId,
    AppController? controller,
  }) async {
    setDevice(tester, size);
    typist = Typist(tester);
    editor = MemoryEditor(source ?? lakeSource(), isDraft: draft);
    addTearDown(editor.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(brightness),
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          minScaleFactor: scale,
          child: child!,
        ),
        home: EditorWorkspace(
          editor: editor,
          title: 'Am See',
          controller: controller,
          blockId: blockId,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  WritingDesk desk(WidgetTester tester) =>
      tester.widget<ManuscriptView>(find.byType(ManuscriptView)).desk;

  String text(String id) => editor.block(id).value!.text;

  Finder tip(String start) => find.byWidgetPredicate(
    (w) => w is Tooltip && (w.message ?? '').startsWith(start),
  );

  /// The rail of the scenes has the name of a view as its heading.
  Finder viewTab(String view) =>
      find.descendant(of: find.byType(ViewTabs), matching: find.text(view));

  /// Lets the numbers catch up and notices go.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  }

  testWidgets('wide: scenes, page and column; narrow: only the page', (
    tester,
  ) async {
    await open(tester);
    expect(find.byType(SceneRail), findsOneWidget);
    expect(find.byType(SideColumn), findsOneWidget);
    setDevice(tester, const Size(1024, 768));
    await tester.pumpAndSettle();
    expect(find.byType(SceneRail), findsOneWidget);
    expect(find.byType(SideColumn), findsNothing);
    // No room for both: the one gives way to the other.
    await tester.tap(tip('Story, Rollen'));
    await tester.pumpAndSettle();
    expect(find.byType(SceneRail), findsNothing);
    expect(find.byType(SideColumn), findsOneWidget);
    setDevice(tester, const Size(390, 844));
    await tester.pumpAndSettle();
    expect(find.byType(SceneRail), findsNothing);
    expect(find.byType(SideColumn), findsNothing);
    await tester.tap(tip('Szenen'));
    await tester.pumpAndSettle();
    expect(find.byType(SceneRail), findsOneWidget);
  }, variant: desktop);

  testWidgets('nothing overflows, small or large', (tester) async {
    for (final (size, scale) in [
      (const Size(320, 640), 1.0),
      (const Size(360, 740), 2.0),
      (const Size(700, 900), 1.5),
      (const Size(900, 700), 2.0),
      (const Size(1300, 800), 1.6),
      (const Size(844, 390), 1.3),
    ]) {
      await open(tester, size: size, scale: scale, brightness: Brightness.dark);
      editor
        ..clash('b3', 'Einer noch, bitte.')
        ..addNote(on: NoteTarget.block, target: 'b4', text: 'Kürzer?')
        ..others = const [
          EditorPresence(id: '1', name: 'Leonie Hoffmann', blockId: 'b4'),
        ];
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$size x$scale');
      desk(tester).write(const WritingPlace('b4'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'writing $size x$scale');
      for (final view in ['Szenen', 'Figuren', 'Schreiben']) {
        final tab = viewTab(view);
        if (tab.evaluate().isEmpty) continue;
        expect(tab, findsOneWidget, reason: '$size');
        await tester.ensureVisible(tab);
        await tester.tap(tab);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$view $size x$scale');
      }
    }
  }, variant: phone);

  testWidgets('an empty play begins with a title and is written on', (
    tester,
  ) async {
    await open(tester, source: emptySource(), draft: true);
    expect(find.text('Losschreiben'), findsOneWidget);
    await typist.type('Am Ufer');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(editor.source.scenes.single.title, 'Am Ufer');
    expect(find.byType(ManuscriptView), findsOneWidget);
    // Straight into the first line: who, then what.
    await typist.type('Anna');
    await typist.press(LogicalKeyboardKey.enter);
    await typist.type('Kalt.');
    await typist.press(LogicalKeyboardKey.enter);
    await typist.type('BENNO: Und wie.');
    await tester.pumpAndSettle();
    expect(
      [
        for (final b in editor.source.blocks)
          '${b.roles.map((r) => editor.source.roles.firstWhere((x) => x.id == r).name).join()}'
              ': ${b.text}',
      ],
      ['ANNA: Kalt.', 'BENNO: Und wie.'],
    );
    await settle(tester);
  }, variant: desktop);

  testWidgets('the first line may come before any title', (tester) async {
    await open(tester, source: emptySource(), draft: true);
    // As the page suggests it, without a pause.
    await typist.type('ANNA: Kalt.', frames: false);
    await tester.pumpAndSettle();
    expect(find.byType(ManuscriptView), findsOneWidget);
    expect(editor.source.scenes.single.title, '');
    expect(editor.source.roles.single.name, 'ANNA');
    expect(editor.source.blocks.single.text, 'Kalt.');
    await typist.type(' Sehr.');
    expect(editor.source.blocks.single.text, 'Kalt. Sehr.');
    await settle(tester);

    // What heads a play is a title, colon or not.
    await tester.pumpWidget(const SizedBox());
    await open(tester, source: emptySource(), draft: true);
    await typist.type('AKT 1: Am See');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(editor.source.scenes.single.title, 'AKT 1: Am See');
    await settle(tester);
  }, variant: desktop);

  testWidgets('nothing is found missing before the first word', (tester) async {
    await open(tester, source: emptySource(), draft: true);
    await typist.type('Am Ufer');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    final tab = find.descendant(
      of: find.byType(SideColumn),
      matching: find.text('1'),
    );
    expect(tab, findsNothing);
    // An empty play begins without the column.
    await tester.tap(
      find.byTooltip('Story, Rollen, Prüfung, Notizen, Verlauf'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Prüfung'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Sobald etwas geschrieben ist'), findsOneWidget);
    await typist.type('ANNA: Kalt.');
    editor.insertScene(title: 'Später', after: editor.source.scenes.single.id);
    await settle(tester);
    expect(tab, findsOneWidget);
    expect(find.textContaining('ist noch leer'), findsOneWidget);
  }, variant: desktop);

  testWidgets('the scenes follow a jump far down', (tester) async {
    await open(tester, source: longPlay(600));
    final scenes = editor.source.scenes;
    bool here(int at) => tester
        .widgetList<Semantics>(
          find.ancestor(
            of: find.descendant(
              of: find.byType(SceneRail),
              matching: find.text(scenes[at].number),
            ),
            matching: find.byType(Semantics),
          ),
        )
        .any((s) => s.properties.selected ?? false);
    await typist.press(LogicalKeyboardKey.keyK, control: true);
    await tester.pumpAndSettle();
    final to = scenes.length - 3;
    await typist.type(scenes[to].number);
    await tester.pumpAndSettle();
    await typist.press(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(desk(tester).sceneOf(desk(tester).lineId!), scenes[to].id);
    expect(here(to), isTrue);
    await settle(tester);
  }, variant: desktop);

  testWidgets('a new line costs the same in a long play', (tester) async {
    Future<Map<String, int>> built(int lines) async {
      await tester.pumpWidget(const SizedBox());
      await open(tester, source: longPlay(lines));
      // The same scenes come round and round: with the same line of one of
      // them the same rows are in view, however long the play is.
      final blocks = editor.source.blocks;
      final round = blocks.where((b) => b.id.endsWith('-0')).length;
      final middle = lines ~/ 2 ~/ round * round;
      desk(tester).write(WritingPlace(blocks[middle].id));
      await tester.pump();
      await typist.press(LogicalKeyboardKey.enter);
      await typist.type('Ja.');
      await settle(tester);
      final parts = {'SceneRail': 0, 'SideColumn': 0, 'TopBar': 0, 'page': 0};
      debugOnRebuildDirtyWidget = (element, _) {
        var part = 'page';
        element.visitAncestorElements((above) {
          final name = '${above.widget.runtimeType}';
          if (!parts.containsKey(name)) return true;
          part = name;
          return false;
        });
        parts[part] = parts[part]! + 1;
      };
      await typist.press(LogicalKeyboardKey.enter);
      await typist.type('J');
      debugOnRebuildDirtyWidget = null;
      await settle(tester);
      return parts;
    }

    final short = await built(100), long = await built(2000);
    expect(long, short);
    // What stands around the page looks as before.
    expect(long['SceneRail'], 0);
    expect(long['SideColumn'], 0);
  }, variant: desktop);

  testWidgets('all tabs of the column can be read', (tester) async {
    final controller = await castController();
    addTearDown(controller.dispose);
    await open(tester, controller: controller);
    // Findings make the longest label longer.
    for (var i = 0; i < 12; i++) {
      editor.insertBlock(
        sceneId: 's1',
        kind: BlockKind.dialogue,
        text: 'Wer spricht?',
      );
    }
    await settle(tester);
    final column = tester.getRect(find.byType(SideColumn));
    final close = tester.getRect(tip('Schließen'));
    expect(find.text('12'), findsOneWidget);
    for (final tab in [
      'Rollen',
      'Prüfung',
      'Notizen',
      'Besetzung',
      'Verlauf',
    ]) {
      final label = tester.getRect(
        find.descendant(of: find.byType(SideColumn), matching: find.text(tab)),
      );
      expect(label.left, greaterThan(column.left), reason: tab);
      expect(label.right, lessThan(close.left), reason: tab);
    }
  }, variant: desktop);

  testWidgets('a note begun is not lost by accident', (tester) async {
    await open(tester);
    desk(tester).write(const WritingPlace('b4'));
    await tester.pump();
    Future<void> begin() async {
      await typist.press(LogicalKeyboardKey.keyM, control: true, shift: true);
      await tester.pumpAndSettle();
    }

    // Nothing written, nothing asked.
    await begin();
    await typist.press(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);

    await begin();
    await typist.type('Kürzer?');
    await typist.press(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Weiter bearbeiten'));
    await tester.pumpAndSettle();
    expect(find.text('Kürzer?'), findsOneWidget);
    // A click beside it is no different.
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('Änderungen verwerfen?'), findsOneWidget);
    await tester.tap(find.text('Weiter bearbeiten'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Anheften'));
    await tester.pumpAndSettle();
    expect(editor.source.notes.single.text, 'Kürzer?');
    await settle(tester);
  }, variant: desktop);

  testWidgets('no dialog drops what was written into it', (tester) async {
    await open(tester);
    Future<void> write(String typed) async {
      await tester.pumpAndSettle();
      await typist.type(typed);
      await typist.press(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Änderungen verwerfen?'), findsOneWidget);
      await tester.tap(find.text('Verwerfen'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    }

    final context = tester.element(find.byType(ManuscriptView));
    addRole(context, desk(tester));
    await write('Dora');
    editRole(context, desk(tester), desk(tester).roles.first);
    await write('x');
    showPastePreview(context, editor);
    await write('ANNA: Ja.');
    editor.insertBlock(sceneId: 's1', kind: BlockKind.direction, text: 'Neu.');
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Veröffentlichen'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
    );
    await write('Neue Fassung');
    expect(editor.source.roles.map((r) => r.name), isNot(contains('DORA')));
    await settle(tester);
  }, variant: desktop);

  testWidgets('a note in the column waits while another tab is open', (
    tester,
  ) async {
    await open(tester);
    editor.addNote(on: NoteTarget.block, target: 'b4', text: 'Kürzer?');
    await tester.tap(find.text('Notizen'));
    await tester.pumpAndSettle();
    final composer = find.descendant(
      of: find.byType(SideColumn),
      matching: find.byType(TextField),
    );
    await tester.tap(composer.first);
    await tester.pumpAndSettle();
    await typist.type('Mehr Nebel');
    Future<void> away() async {
      await tester.tap(find.text('Rollen'));
      await tester.pumpAndSettle();
      expect(composer, findsNothing);
      await tester.tap(find.text('Notizen'));
      await tester.pumpAndSettle();
    }

    await away();
    expect(find.text('Mehr Nebel'), findsOneWidget);
    // One that is being changed keeps its text, and escape saves it.
    await tester.tap(tip('Randnotiz bearbeiten'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bearbeiten'));
    await tester.pumpAndSettle();
    await typist.type(' Bitte.');
    await away();
    expect(find.text('Kürzer? Bitte.'), findsOneWidget);
    expect(editor.source.notes.single.text, 'Kürzer?');
    await tester.tap(find.text('Kürzer? Bitte.'));
    await tester.pumpAndSettle();
    await typist.press(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(editor.source.notes.single.text, 'Kürzer? Bitte.');
    await settle(tester);
  }, variant: desktop);

  testWidgets('every step back to the empty page, and forth again', (
    tester,
  ) async {
    await open(tester, source: emptySource(), draft: true);
    await typist.type('Am Ufer');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await typist.type('ANNA: Kalt.');
    await typist.press(LogicalKeyboardKey.enter);
    await typist.type('BENNO: Und wie.');
    await tester.pumpAndSettle();
    String written() => [
      for (final s in editor.source.scenes) s.title,
      for (final b in editor.source.blocks) b.text,
    ].join('|');
    expect(written(), 'Am Ufer|Kalt.|Und wie.');
    for (var i = 0; i < 40 && editor.canUndo; i++) {
      await typist.press(LogicalKeyboardKey.keyZ, control: true);
      await tester.pumpAndSettle();
    }
    expect(written(), '');
    expect(find.text('Losschreiben'), findsOneWidget);
    for (var i = 0; i < 40 && editor.canRedo; i++) {
      await typist.press(LogicalKeyboardKey.keyZ, control: true, shift: true);
      await tester.pumpAndSettle();
    }
    expect(written(), 'Am Ufer|Kalt.|Und wie.');
    // And one simply goes on writing.
    await typist.type(' Brr.');
    await tester.pumpAndSettle();
    expect(written(), endsWith('Und wie. Brr.'));
    await settle(tester);
  }, variant: desktop);

  testWidgets('caret and place stay when the view changes', (tester) async {
    await open(tester, source: longPlay(200));
    final desk = tester
        .widget<ManuscriptView>(find.byType(ManuscriptView))
        .desk;
    final id = editor.source.blocks[120].id;
    desk.write(WritingPlace(id), offset: 3);
    await tester.pumpAndSettle();
    final top = tester.getTopLeft(
      find.byKey(ValueKey(PageRow(RowKind.line, id))).first,
    );
    await tester.tap(find.text('Figuren'));
    await tester.pumpAndSettle();
    expect(desk.place, isNull);
    await tester.tap(find.text('Schreiben'));
    await tester.pumpAndSettle();
    expect(desk.place, WritingPlace(id));
    expect(desk.text.extent, 3);
    expect(
      tester.getTopLeft(find.byKey(ValueKey(PageRow(RowKind.line, id))).first),
      top,
    );
    await settle(tester);
  }, variant: desktop);

  testWidgets('a menu gives the caret back', (tester) async {
    await open(tester, blockId: 'b4');
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    Future<void> menu(String item, {bool click = true}) async {
      await mouse.moveTo(tester.getCenter(tip('Mehr').first));
      await tester.tap(tip('Mehr').first, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await mouse.moveTo(tester.getCenter(find.text(item)));
      await tester.pumpAndSettle();
      if (click) {
        await tester.tap(find.text(item), kind: PointerDeviceKind.mouse);
      } else {
        await typist.press(LogicalKeyboardKey.escape);
      }
      await tester.pumpAndSettle();
    }

    await menu('Leseprobe', click: false);
    expect(find.text('Leseprobe'), findsNothing);
    expect(desk(tester).place, const WritingPlace('b4'));
    expect(desk(tester).field.hasFocus, isTrue);
    // The note is for the line one was writing.
    await menu('Randnotiz …');
    await typist.type('Schneller?');
    await tester.tap(find.widgetWithText(FilledButton, 'Anheften'));
    await tester.pumpAndSettle();
    expect(editor.source.notes.single.target, 'b4');
    expect(desk(tester).place, const WritingPlace('b4'));
    expect(desk(tester).field.hasFocus, isTrue);
    await settle(tester);
  }, variant: desktop);

  testWidgets('pasted text is shown first and goes back in one step', (
    tester,
  ) async {
    await open(tester);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => switch (call.method) {
        'Clipboard.getData' => {
          'text': 'ANNA: Und der Steg?\nDORA: Morsch.\n(Es knarrt.)',
        },
        'Clipboard.hasStrings' => {'value': true},
        _ => null,
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final before = editor.source.blocks.length;
    desk(tester).write(const WritingPlace('b4'));
    await tester.pump();
    await typist.press(LogicalKeyboardKey.keyV, control: true);
    await tester.pumpAndSettle();
    expect(find.text('So kommt es ins Stück'), findsOneWidget);
    expect(find.textContaining('DORA'), findsWidgets);
    expect(editor.source.blocks, hasLength(before));
    await tester.tap(find.widgetWithText(FilledButton, 'Einfügen'));
    await tester.pumpAndSettle();
    expect(editor.source.blocks, hasLength(before + 3));
    expect(editor.source.roles.map((r) => r.name), contains('DORA'));
    expect(find.text('3 Zeilen eingefügt'), findsOneWidget);
    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    expect(editor.source.blocks, hasLength(before));
    expect(editor.source.roles.map((r) => r.name), isNot(contains('DORA')));
    await settle(tester);
  }, variant: desktop);

  testWidgets('a conflict shows both texts, one of them stays', (tester) async {
    await open(tester);
    editor.clash('b3', 'Einer noch, bitte.');
    await tester.pumpAndSettle();
    expect(find.byType(ConflictCard), findsOneWidget);
    await tester.tap(find.text('Zeigen'));
    await tester.pumpAndSettle();
    expect(desk(tester).place, const WritingPlace('b3'));
    await tester.tap(find.text('Andere übernehmen'));
    await tester.pumpAndSettle();
    expect(text('b3'), 'Einer noch, bitte.');
    expect(find.byType(ConflictCard), findsNothing);
    expect(find.text('Zeigen'), findsNothing);
    await settle(tester);
  }, variant: desktop);

  testWidgets('an offer to undo ends with the next change, or by itself', (
    tester,
  ) async {
    await open(tester);
    final undo = find.widgetWithText(SnackBarAction, 'Rückgängig');
    Future<void> delete(String id) async {
      desk(tester).chooseOnly(id);
      desk(tester).deleteLines();
      await tester.pumpAndSettle();
      expect(undo, findsOneWidget);
    }

    await delete('b4');
    // It would take back this change now.
    editor.updateBlock('b3', text: 'Keiner mehr.');
    await tester.pumpAndSettle();
    expect(undo, findsNothing);
    await delete('b5');
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(undo, findsNothing);
    // The same for what is done in another view.
    await tester.tap(viewTab('Szenen'));
    await tester.pumpAndSettle();
    await tester.tap(
      find
          .descendant(
            of: find.byType(ScenePlanView),
            matching: find.byIcon(Icons.more_vert),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('In die Ablage legen'));
    await tester.pumpAndSettle();
    expect(undo, findsOneWidget);
    editor.updateBlock('b3', text: 'Einer noch.');
    await tester.pumpAndSettle();
    expect(undo, findsNothing);
    await settle(tester);
  }, variant: desktop);

  testWidgets('find, replace all, and undo it at once', (tester) async {
    await open(tester);
    await typist.press(LogicalKeyboardKey.keyF, control: true);
    await tester.pumpAndSettle();
    await typist.type('einer');
    await tester.pumpAndSettle();
    expect(find.textContaining('von'), findsWidgets);
    await tester.tap(tip('Ersetzen'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextField, 'Ersetzen durch'));
    await tester.pump();
    await typist.type('Keiner');
    final before = text('b3');
    await tester.tap(find.text('Alle ersetzen'));
    await tester.pumpAndSettle();
    expect(text('b3'), isNot(before));
    await typist.press(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    editor.undo();
    await tester.pumpAndSettle();
    expect(text('b3'), before);
    await settle(tester);
  }, variant: desktop);

  testWidgets('a line without a role is found before publishing', (
    tester,
  ) async {
    await open(tester);
    final id = editor.insertBlock(
      sceneId: 's1',
      after: 'b4',
      kind: BlockKind.dialogue,
      text: 'Wer war das?',
    );
    await tester.pumpAndSettle();
    expect(find.text('Rolle fehlt'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Veröffentlichen'));
    await tester.pumpAndSettle();
    expect(find.text('Bei einer Zeile fehlt die Rolle.'), findsOneWidget);
    final publish = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.widgetWithText(FilledButton, 'Veröffentlichen'),
    );
    expect(tester.widget<FilledButton>(publish).onPressed, isNull);
    await tester.tap(find.text('Zeigen'));
    await tester.pumpAndSettle();
    expect(desk(tester).place, WritingPlace(id, LinePart.role));
    await typist.type('clara');
    await typist.press(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Veröffentlichen'));
    await tester.pumpAndSettle();
    expect(find.text('1 neue Zeile'), findsOneWidget);
    expect(find.text('Neuer Text für: CLARA'), findsOneWidget);
    await tester.tap(publish);
    await tester.pumpAndSettle();
    expect(editor.hasUnpublished, isFalse);
    expect(find.text('Ausgabe 2 ist veröffentlicht'), findsOneWidget);
    await settle(tester);
  }, variant: desktop);

  testWidgets('an edition comes back, and so does what it replaced', (
    tester,
  ) async {
    await open(tester);
    editor.updateBlock('b3', text: 'Neu geschrieben.');
    await tester.tap(find.text('Verlauf'));
    await tester.pumpAndSettle();
    expect(find.text('Sicherungen'), findsNothing);
    Future<void> fetch(String title) async {
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      await tester.tap(find.text('In die Arbeitsfassung holen'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Holen'));
      await tester.pumpAndSettle();
    }

    await fetch('Ausgabe 1');
    expect(text('b3'), 'Einer noch.');
    expect(find.text('Sicherungen'), findsOneWidget);
    await fetch('Sicherung');
    expect(text('b3'), 'Neu geschrieben.');
    expect(find.text('Sicherung'), findsNWidgets(2));
    await settle(tester);
  }, variant: desktop);

  testWidgets('a new name also goes into the directions', (tester) async {
    await open(tester);
    final direction = editor.insertBlock(
      sceneId: 's1',
      kind: BlockKind.direction,
      text: 'BENNO kommt vom Steg, Benno friert.',
    );
    await settle(tester);
    Future<void> rename(String name) async {
      await tester.tap(tip('Mehr zu BENNO'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bearbeiten …'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Name im Drehbuch'),
        name,
      );
      await tester.pumpAndSettle();
    }

    await rename('anna');
    expect(find.textContaining('ANNA gibt es schon.'), findsOneWidget);
    final done = find.widgetWithText(FilledButton, 'Übernehmen');
    expect(tester.widget<FilledButton>(done).onPressed, isNull);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();

    await rename('Bruno');
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
    expect(find.textContaining('ersetzen, an'), findsOneWidget);
    await tester.tap(done);
    await tester.pumpAndSettle();
    expect(text(direction), 'BRUNO kommt vom Steg, Bruno friert.');
    expect(editor.source.roles.map((r) => r.name), contains('BRUNO'));
    // One step back for all of it.
    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    expect(text(direction), 'BENNO kommt vom Steg, Benno friert.');
    expect(editor.source.roles.map((r) => r.name), contains('BENNO'));

    await rename('Bruno');
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    await tester.tap(done);
    await tester.pumpAndSettle();
    expect(text(direction), 'BENNO kommt vom Steg, Benno friert.');
    await settle(tester);
  }, variant: desktop);

  testWidgets('a name nobody has any more is found and replaced', (
    tester,
  ) async {
    await open(tester);
    final benno = editor.source.roles.firstWhere((r) => r.name == 'BENNO');
    editor.updateBlock('b2', text: 'KASPAR sitzt am Ende des Stegs.');
    editor.formerRoleNames = {
      benno.id: {'KASPAR'},
    };
    await settle(tester);
    await tester.tap(find.textContaining('Prüfung'));
    await tester.pumpAndSettle();
    expect(find.text('KASPAR heißt jetzt BENNO.'), findsOneWidget);
    await tester.tap(find.text('Ersetzen'));
    await tester.pumpAndSettle();
    expect(text('b2'), 'BENNO sitzt am Ende des Stegs.');
    expect(find.text('KASPAR heißt jetzt BENNO.'), findsNothing);
    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    expect(text('b2'), 'KASPAR sitzt am Ende des Stegs.');
    await settle(tester);
  }, variant: desktop);

  testWidgets('a scene goes on the shelf and comes back', (tester) async {
    await open(tester);
    Future<void> choose(Finder more, String item) async {
      await tester.tap(more);
      await tester.pumpAndSettle();
      await tester.tap(find.text(item));
      await tester.pumpAndSettle();
    }

    final rows = find.descendant(
      of: find.byType(SceneRail),
      matching: find.byWidgetPredicate((w) => w is MoreButton),
    );
    await choose(rows.at(1), 'In die Ablage');
    expect(editor.source.played.scenes.map((s) => s.title), [
      'Der Steg',
      'Abschied',
    ]);
    // Nothing of it is lost: it can be read there and brought back.
    expect(editor.source.blocks.length, lakeSource().blocks.length);
    await tester.tap(find.text('Ablage (1)'));
    await tester.pumpAndSettle();
    await choose(rows.last, 'Zurück ins Stück');
    expect(editor.source.played.scenes.length, 3);
    expect(find.text('Ablage (1)'), findsNothing);
    await settle(tester);
  }, variant: desktop);

  testWidgets('a note is pinned with a key and shown in the margin', (
    tester,
  ) async {
    await open(tester);
    desk(tester).write(const WritingPlace('b4'));
    await tester.pump();
    await typist.press(LogicalKeyboardKey.keyM, control: true, shift: true);
    await tester.pumpAndSettle();
    await typist.type('Kürzer?');
    await tester.tap(find.widgetWithText(FilledButton, 'Anheften'));
    await tester.pumpAndSettle();
    expect(editor.source.notes.single.target, 'b4');
    // Back in the line, where one was.
    expect(desk(tester).place, const WritingPlace('b4'));
    expect(desk(tester).field.hasFocus, isTrue);
    await tester.tap(find.byIcon(Icons.sticky_note_2_outlined).first);
    await tester.pumpAndSettle();
    expect(find.text('Kürzer?'), findsOneWidget);
    await settle(tester);
  }, variant: desktop);

  testWidgets('jumping: a few letters lead to a scene', (tester) async {
    await open(tester, source: longPlay(2000));
    final last = editor.source.scenes.last;
    await typist.press(LogicalKeyboardKey.keyK, control: true);
    await tester.pumpAndSettle();
    await typist.type(last.number);
    await tester.pumpAndSettle();
    await typist.press(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    final place = desk(tester).place!;
    expect(editor.block(place.id).value!.sceneId, last.id);
    // Of 2,000 lines only those around are built.
    expect(tester.widgetList(find.byType(LineRow)).length, lessThan(60));
    await settle(tester);
  }, variant: desktop);

  testWidgets('only writing: everything else goes, escape brings it back', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byTooltip('Mehr'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nur schreiben'));
    await tester.pumpAndSettle();
    expect(find.byType(SceneRail), findsNothing);
    expect(find.text('Szenen'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(SceneRail), findsOneWidget);
    // Once is enough in the middle of a line, too.
    desk(tester).write(const WritingPlace('b4'));
    await tester.tap(find.byTooltip('Mehr'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nur schreiben'));
    await tester.pumpAndSettle();
    expect(find.byType(SceneRail), findsNothing);
    await typist.type(' Los!');
    expect(text('b4'), endsWith(' Los!'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(SceneRail), findsOneWidget);
    expect(find.text('Mit Esc kommt alles zurück'), findsNothing);
    await settle(tester);
  }, variant: desktop);

  group('on a phone', () {
    testWidgets('writing without a single key event', (tester) async {
      await open(tester, size: const Size(390, 844));
      desk(tester).write(const WritingPlace('b4'));
      await tester.pumpAndSettle();
      expect(find.byType(KeyboardBar), findsOneWidget);
      final was = text('b4'), count = editor.source.blocks.length;
      await typist.type('!\n');
      await tester.pumpAndSettle();
      expect(text('b4'), '$was!');
      expect(editor.source.blocks, hasLength(count + 1));
      final id = desk(tester).lineId!;
      expect(id, isNot('b4'));
      await typist.type('Ja');
      expect(text(id), 'Ja');
      await typist.erase();
      await typist.erase();
      expect(text(id), '');
      await typist.erase();
      await tester.pumpAndSettle();
      expect(editor.source.blocks, hasLength(count));
      expect(desk(tester).place, const WritingPlace('b4'));
      expect(desk(tester).text.extent, was.length + 1);
      await settle(tester);
    }, variant: phone);

    testWidgets('the bar changes who speaks and what a line is', (
      tester,
    ) async {
      await open(tester, size: const Size(390, 844));
      desk(tester).write(const WritingPlace('b4'));
      await tester.pumpAndSettle();
      final bar = find.byType(KeyboardBar);
      Finder chip(String label) =>
          find.descendant(of: bar, matching: find.text(label));
      await tester.tap(chip('CLARA'));
      await tester.pumpAndSettle();
      expect(desk(tester).speakers(editor.block('b4').value!), 'CLARA');
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.tap(find.bySemanticsLabel('Zeilenart: Text'));
      await tester.pumpAndSettle();
      await tester.tap(chip('Regie'));
      await tester.pumpAndSettle();
      expect(editor.block('b4').value!.kind, BlockKind.direction);
      await tester.tap(find.bySemanticsLabel('Rückgängig'));
      await tester.pumpAndSettle();
      expect(editor.block('b4').value!.kind, BlockKind.dialogue);
      await tester.tap(find.bySemanticsLabel('Fertig'));
      await tester.pumpAndSettle();
      expect(desk(tester).place, isNull);
      expect(tester.testTextInput.isVisible, isFalse);
      await settle(tester);
    }, variant: phone);

    testWidgets('a scene of the sheet is shown, the keyboard stays away', (
      tester,
    ) async {
      await open(tester, source: longPlay(200), size: const Size(390, 844));
      await tester.tap(tip('Szenen'));
      await tester.pumpAndSettle();
      final scene = editor.source.scenes[4];
      await tester.tap(find.text(scene.number).last);
      await tester.pumpAndSettle();
      expect(find.byType(SceneRail), findsNothing);
      expect(find.text('SZENE ${scene.number}'), findsOneWidget);
      expect(desk(tester).place, isNull);
      await settle(tester);
    }, variant: phone);
  });
}

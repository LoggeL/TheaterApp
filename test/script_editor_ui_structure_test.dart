import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/story_access.dart';
import 'package:theater_app/features/script_editor/ui/desk/writing_desk.dart';
import 'package:theater_app/features/script_editor/ui/free/free_sheet.dart';
import 'package:theater_app/features/script_editor/ui/free/structure_consent.dart';
import 'package:theater_app/features/script_editor/ui/manuscript/manuscript_view.dart';
import 'package:theater_app/features/script_editor/ui/panels/scene_rail.dart';
import 'package:theater_app/features/script_editor/ui/workspace/editor_workspace.dart';

import 'app_controller_test.dart' show signIn;
import 'probentag_fixture.dart' show loadRoboto, setDevice;
import 'scene_structure_test.dart' show StructureServer;
import 'script_editor_ui_free_test.dart' show harbour, sheet;
import 'script_editor_ui_keyboard.dart';
import 'script_editor_ui_memory.dart';
import 'story_fixture.dart' show loadStoryFonts;

/// A play in the hands of its author, where scenes can be put in order.
class _Author extends MemoryEditor implements ScriptEditorStructuring {
  _Author(super.source) : super(isDraft: true) {
    access.value = const StoryAccess(isOwner: true, hasStory: true);
  }
  @override
  final ValueNotifier<bool?> structuring = ValueNotifier(true);
}

/// From the blank page to the lines of a scene and back, with everything in
/// between as the author sees it. Everything in it is invented.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('de');
    await loadRoboto();
    await loadStoryFonts();
  });

  final desktop = TargetPlatformVariant.only(TargetPlatform.linux);
  final phone = TargetPlatformVariant.only(TargetPlatform.android);
  late StructureServer server;
  late AppController controller;
  late MemoryEditor editor;
  late Typist typist;
  final preview = find.text('So wird die Szene gegliedert');

  /// Only somebody who reads it knows who speaks here.
  const mist =
      'Ein Steg im Nebel. Hörst du das? Mira lauscht.\n'
      'Der Alte: Nur die Möwen.';

  Future<void> open(
    WidgetTester tester, {
    ScriptSource? source,
    Size size = const Size(1440, 900),
    bool begin = false,
  }) async {
    setDevice(tester, size);
    typist = Typist(tester);
    server = StructureServer();
    controller = server.controller();
    await signIn(controller);
    await StructureConsent(controller.scriptBackend).give();
    editor = _Author(source ?? harbour());
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.light),
        home: EditorWorkspace(
          editor: editor,
          title: 'Am Hafen',
          controller: controller,
          begin: begin,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    editor.dispose();
    controller.dispose();
  }

  WritingDesk desk(WidgetTester tester) =>
      tester.widget<ManuscriptView>(find.byType(ManuscriptView)).desk;

  /// The spinner of a run never comes to rest.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label).hitTestable().first);
    await settle(tester);
  }

  Future<void> undo(WidgetTester tester) async {
    await typist.press(LogicalKeyboardKey.keyZ, control: true);
    await settle(tester);
  }

  JsonMap line(String kind, String? role, String text) => {
    'kind': kind,
    'role': role,
    'text': text,
  };

  testWidgets('written, put in order, and back', (tester) async {
    await open(tester, source: emptySource(), begin: true);
    final scene = editor.source.scenes.single.id;
    expect(find.text('Gliedern'), findsNothing);
    await typist.type('(Ein Steg im Nebel.)');
    expect(find.text('Gliedern'), findsOneWidget);
    await typist.press(LogicalKeyboardKey.enter);
    await typist.press(LogicalKeyboardKey.enter);
    await typist.type('MIRA: Hörst du das?\n\nJONAS: Nur die Möwen.');
    final said = editor.draft(scene).value;
    final at = said.indexOf('das?');
    desk(tester).select(at, at);
    await tester.pump();

    await tap(tester, 'Gliedern');
    // Nothing has changed so far, and closing it changes nothing.
    expect(preview, findsOneWidget);
    expect(server.sent, isEmpty);
    expect(editor.draft(scene).value, said);
    await typist.press(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(preview, findsNothing);
    expect(desk(tester).place, sheet(scene));
    expect(desk(tester).text.extent, at);
    expect(desk(tester).field.hasFocus, isTrue);

    await tap(tester, 'Gliedern');
    await tap(tester, 'Übernehmen');
    expect(preview, findsNothing);
    expect(find.text('Szene gegliedert'), findsOneWidget);
    expect(find.byType(FreeSheet), findsNothing);
    expect(find.text('Gegliedert'), findsOneWidget);
    expect(editor.draft(scene).value, isEmpty);
    expect(
      [for (final b in editor.source.blocks) (b.kind, b.text)],
      [
        (BlockKind.direction, 'Ein Steg im Nebel.'),
        (BlockKind.dialogue, 'Hörst du das?'),
        (BlockKind.dialogue, 'Nur die Möwen.'),
      ],
    );
    expect([for (final r in editor.source.roles) r.name], ['MIRA', 'JONAS']);
    // One goes on writing where one was.
    final spoken = editor.source.blocks[1].id;
    expect(desk(tester).place, WritingPlace(spoken));
    expect(desk(tester).text.extent, 'Hörst du '.length);
    expect(desk(tester).field.hasFocus, isTrue);

    await undo(tester);
    expect(editor.draft(scene).value, said);
    expect(editor.source.blocks, isEmpty);
    expect(editor.source.roles, isEmpty);
    expect(find.byType(FreeSheet), findsOneWidget);
    expect(find.text('Gliedern'), findsOneWidget);
    expect(desk(tester).place, sheet(scene));
    expect(desk(tester).text.extent, at);
    await typist.type('wirklich ');
    expect(editor.draft(scene).value, contains('Hörst du wirklich das?'));

    // The next scene is a blank page again.
    await typist.press(LogicalKeyboardKey.enter, control: true);
    await settle(tester);
    expect(desk(tester).sheetId, editor.source.scenes.last.id);
    await close(tester);
  }, variant: desktop);

  testWidgets('one writes on elsewhere until it is done', (tester) async {
    await open(tester, source: harbour(first: mist));
    desk(tester).write(sheet('s1'), offset: 7);
    await settle(tester);
    final page = find.byType(FreeSheet).first;
    final stood = tester.getTopLeft(page).dy;
    await tap(tester, 'Gliedern');
    expect(preview, findsNothing);
    expect(find.text('Wird gegliedert'), findsOneWidget);
    expect(server.sent.single, {'sceneId': 's1', 'text': mist});
    // What it says takes no room from the page below.
    expect(tester.getTopLeft(page).dy, moreOrLessEquals(stood));
    expect(find.text('Wird gegliedert').hitTestable(), findsOneWidget);

    desk(tester).write(sheet('s3'));
    await settle(tester);
    await typist.type('\nDann kommt sie.', frames: false);
    await settle(tester);
    server.finish([
      line('direction', null, 'Ein Steg im Nebel.'),
      line('dialogue', 'MIRA', 'Hörst du das?'),
      line('direction', null, 'Mira lauscht.'),
      line('dialogue', 'DER ALTE', 'Nur die Möwen.'),
    ]);
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
    // Nothing comes in between.
    expect(preview, findsNothing);
    expect(find.text('Fertig gegliedert'), findsOneWidget);
    expect(desk(tester).place, sheet('s3'));
    expect(desk(tester).field.hasFocus, isTrue);
    await typist.type(' Endlich.');
    expect(editor.draft('s3').value, endsWith('Dann kommt sie. Endlich.'));

    await tap(tester, 'Ansehen');
    expect(preview, findsOneWidget);
    await tap(tester, 'Übernehmen');
    expect(find.text('Fertig gegliedert'), findsNothing);
    expect(editor.draft('s1').value, isEmpty);
    expect(desk(tester).linesOf('s1'), hasLength(4));
    // Among the scenes one still finds it by how it begins.
    await tester.pump(const Duration(seconds: 1));
    expect(
      find.descendant(
        of: find.byType(SceneRail),
        matching: find.text('Ein Steg im Nebel.'),
      ),
      findsOneWidget,
    );
    // It was another scene that was put in order.
    expect(desk(tester).place, sheet('s3'));
    expect(desk(tester).text.extent, editor.draft('s3').value.length);

    await undo(tester);
    expect(editor.draft('s1').value, mist);
    expect(desk(tester).linesOf('s1'), isEmpty);
    expect(desk(tester).place, sheet('s1'));
    expect(desk(tester).text.extent, 7);
    expect(editor.draft('s3').value, endsWith('Dann kommt sie. Endlich.'));
    await close(tester);
  }, variant: desktop);

  testWidgets('called off, nothing has happened', (tester) async {
    await open(tester, source: harbour(first: mist));
    await tap(tester, 'Gliedern');
    await tap(tester, 'Abbrechen');
    expect(find.text('Wird gegliedert'), findsNothing);
    expect(server.dropped, hasLength(1));
    expect(editor.changes, 0);
    expect(find.text('Gliedern'), findsNWidgets(2));
    await close(tester);
  }, variant: desktop);

  testWidgets('whatever the head has to say, the text stays', (tester) async {
    await open(
      tester,
      source: harbour(first: mist),
      size: const Size(390, 844),
    );
    final page = find.byType(FreeSheet).first;
    final stood = tester.getTopLeft(page).dy;
    await tap(tester, 'Gliedern');
    expect(find.text('Wird gegliedert').hitTestable(), findsOneWidget);
    expect(tester.getTopLeft(page).dy, moreOrLessEquals(stood));
    // One word is not what was written.
    server.finish([line('direction', null, 'Ein Steg im Regen.')]);
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
    expect(find.textContaining('ein Wort wäre anders'), findsOneWidget);
    expect(tester.getTopLeft(page).dy, moreOrLessEquals(stood));
    expect(editor.draft('s1').value, mist);
    await tester.tap(find.byTooltip('Ausblenden'));
    await settle(tester);
    expect(find.textContaining('ein Wort wäre anders'), findsNothing);
    expect(tester.getTopLeft(page).dy, moreOrLessEquals(stood));
    await close(tester);
  }, variant: phone);

  testWidgets('on a phone the keyboard does not cover the lines', (
    tester,
  ) async {
    await open(
      tester,
      source: harbour(first: '(Nebel.)\n\nMIRA: Hörst du das?'),
      size: const Size(390, 844),
    );
    desk(tester).write(sheet('s1'), offset: 14);
    await settle(tester);
    await tap(tester, 'Gliedern');
    expect(preview, findsOneWidget);
    await tap(tester, 'Übernehmen');
    expect(desk(tester).linesOf('s1'), hasLength(2));
    expect(desk(tester).place, isNull);
    expect(tester.testTextInput.isVisible, isFalse);
    await tap(tester, 'Rückgängig');
    expect(editor.draft('s1').value, '(Nebel.)\n\nMIRA: Hörst du das?');
    expect(desk(tester).place, sheet('s1'));
    expect(desk(tester).text.extent, 14);
    await close(tester);
  }, variant: phone);
}

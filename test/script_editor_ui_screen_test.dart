import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/story_access.dart';
import 'package:theater_app/features/script_editor/script_editor.dart';
import 'package:theater_app/features/script_editor/ui/manuscript/manuscript_view.dart';
import 'package:theater_app/features/script_editor/ui/workspace/view_tabs.dart';
import 'package:theater_app/features/script_editor/ui/workspace/workbench.dart';
import 'package:theater_app/features/scripts/ui/open_editor.dart';

import 'app_controller_test.dart' show jsonResponse, signIn;
import 'probentag_fixture.dart' show loadRoboto, setDevice;
import 'script_editor_ui_keyboard.dart';
import 'script_editor_ui_memory.dart';
import 'script_server_fixture.dart';

/// The page as the app opens it, with the real session behind it.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('de');
    await loadRoboto();
  });
  final desktop = TargetPlatformVariant.only(TargetPlatform.linux);

  Future<AppController> start(
    WidgetTester tester,
    ScriptServer server, {
    String? blockId,
  }) async {
    setDevice(tester, const Size(1440, 900));
    server.override = (request) => request.url.path.contains('/script/changes')
        ? Future.value(
            jsonResponse({
              'seq': server.seq,
              'batches': <Object>[],
              'editors': <Object>[],
            }),
          )
        : null;
    final controller = server.controller();
    await signIn(controller);
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => openScriptEditor(
                context,
                controller,
                playId,
                blockId: blockId,
              ),
              child: const Text('Öffnen'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Öffnen'));
    await tester.pumpAndSettle();
    return controller;
  }

  Future<void> close(WidgetTester tester, AppController controller) async {
    expect(tester.takeException(), isNull);
    if (find.byType(ScriptEditorScreen).evaluate().isNotEmpty) {
      Navigator.pop(tester.element(find.byType(ScriptEditorScreen)));
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
    controller.dispose();
  }

  WritingDesk desk(WidgetTester tester) =>
      tester.widget<ManuscriptView>(find.byType(ManuscriptView)).desk;

  testWidgets('opens at the line, saves what is written', (tester) async {
    final server = ScriptServer();
    final controller = await start(tester, server, blockId: 'lena-2');
    expect(desk(tester).place, const WritingPlace('lena-2'));
    expect(desk(tester).field.hasFocus, isTrue);
    final typist = Typist(tester);
    await typist.press(LogicalKeyboardKey.end);
    await typist.type(' Gar nichts.');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(server.block('lena-2')['text'], 'Da ist nichts. Gar nichts.');
    expect(find.textContaining('Gespeichert'), findsOneWidget);
    await close(tester, controller);
  }, variant: desktop);

  testWidgets('says why it does not open, and tries again', (tester) async {
    final server = ScriptServer()
      ..refuse = jsonResponse({'error': 'Der Server ruht gerade.'}, 503);
    final controller = await start(tester, server);
    expect(find.byType(ManuscriptView), findsNothing);
    expect(find.text('Der Server ruht gerade.'), findsOneWidget);
    server.refuse = null;
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(find.byType(ManuscriptView), findsOneWidget);
    await close(tester, controller);
  }, variant: desktop);

  testWidgets('without any text it opens where one was at work', (
    tester,
  ) async {
    final server = ScriptServer(draft: true)
      ..scenes = []
      ..blocks = [];
    final controller = await start(tester, server);
    EditorView view() => tester.widget<ViewTabs>(find.byType(ViewTabs)).view;
    expect(view(), EditorView.write);
    await tester.tap(find.text('Notizbuch'));
    await tester.pumpAndSettle();
    for (final (last, next) in [
      (EditorView.notebook, EditorView.write),
      // Back in the text it begins there again.
      (EditorView.write, null),
    ]) {
      Navigator.pop(tester.element(find.byType(ScriptEditorScreen)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Öffnen'));
      await tester.pumpAndSettle();
      expect(view(), last);
      if (next == null) continue;
      await tester.tap(find.text(next.label));
      await tester.pumpAndSettle();
    }
    await close(tester, controller);
  }, variant: desktop);

  testWidgets('a draft can be deleted by whoever may', (tester) async {
    final server = ScriptServer(draft: true);
    final controller = await start(tester, server);
    await tester.tap(find.byTooltip('Mehr'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Entwurf löschen …'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Löschen'));
    await tester.pumpAndSettle();
    expect(server.deletions, hasLength(1));
    expect(find.byType(ScriptEditorScreen), findsNothing);
    expect(find.text('Öffnen'), findsOneWidget);
    await close(tester, controller);
  }, variant: desktop);

  testWidgets('published plays and other drafts are not deleted here', (
    tester,
  ) async {
    for (final server in [
      ScriptServer(),
      ScriptServer(draft: true)..canDelete = false,
    ]) {
      final controller = await start(tester, server);
      await tester.tap(find.byTooltip('Mehr'));
      await tester.pumpAndSettle();
      expect(find.text('Leseprobe'), findsOneWidget);
      expect(find.text('Entwurf löschen …'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await close(tester, controller);
    }
  }, variant: desktop);

  testWidgets('without the right there is nothing to open', (tester) async {
    final controller = await start(tester, ScriptServer(permissions: const []));
    expect(find.byType(ManuscriptView), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await close(tester, controller);
  }, variant: desktop);

  testWidgets('deleted by somebody else: the text can still be copied', (
    tester,
  ) async {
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
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final editor = MemoryEditor(lakeSource(), isDraft: true)
      ..isDeleted = true
      ..problem = 'Dieses Drehbuch wurde inzwischen gelöscht.';
    setDevice(tester, const Size(1440, 900));
    final controller = ScriptServer().controller();
    await signIn(controller);
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.light),
        home: ScriptEditorScreen(
          controller: controller,
          productionId: playId,
          open: () async => editor,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Veröffentlichen'),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('Alles kopieren'));
    await tester.pumpAndSettle();
    expect(copied, contains('ANNA: Einer noch.'));
    expect(copied, contains('Szene 2'));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    controller.dispose();
  }, variant: desktop);

  for (final (size, owner, may) in [
    (const Size(1440, 900), true, true),
    (const Size(1440, 900), false, false),
    (const Size(390, 844), true, true),
    (const Size(390, 844), false, false),
  ]) {
    testWidgets('a private play is published by '
        '${owner ? 'its owner' : 'nobody else'} at ${size.width.round()}', (
      tester,
    ) async {
      final lake = lakeSource();
      final editor =
          MemoryEditor(
              ScriptSource(
                productionId: playId,
                roles: lake.roles,
                scenes: lake.scenes,
                blocks: lake.blocks,
              ),
            )
            ..access.value = StoryAccess(
              isOwner: owner,
              writes: true,
              areas: StoryArea.values.toSet(),
            );
      setDevice(tester, size);
      final server = ScriptServer()..describe(playId, {'scriptPrivate': true});
      final controller = server.controller();
      await signIn(controller);
      await tester.pumpWidget(
        MaterialApp(
          theme: StageTheme.build(Brightness.light),
          home: ScriptEditorScreen(
            controller: controller,
            productionId: playId,
            open: () async => editor,
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (size.width < 600) {
        await tester.tap(find.byTooltip('Mehr').last);
        await tester.pumpAndSettle();
      }
      expect(
        find.textContaining('Veröffentlichen'),
        may ? findsOneWidget : findsNothing,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
      controller.dispose();
    }, variant: desktop);
  }

  for (final secret in [true, false]) {
    testWidgets(
      secret
          ? 'the first edition ends the secret of its author'
          : 'the first edition of an open draft was read by all who write',
      (tester) async {
        final lake = lakeSource();
        final editor =
            MemoryEditor(
                ScriptSource(
                  productionId: playId,
                  roles: lake.roles,
                  scenes: lake.scenes,
                  blocks: lake.blocks,
                ),
                isDraft: true,
              )
              ..access.value = StoryAccess(
                isOwner: true,
                writes: true,
                areas: StoryArea.values.toSet(),
              );
        setDevice(tester, const Size(1440, 900));
        final server = ScriptServer(draft: true);
        if (secret) server.describe(playId, {'scriptSecret': true});
        final controller = server.controller();
        await signIn(controller);
        await tester.pumpWidget(
          MaterialApp(
            theme: StageTheme.build(Brightness.light),
            home: ScriptEditorScreen(
              controller: controller,
              productionId: playId,
              open: () async => editor,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Veröffentlichen'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            secret
                ? 'sehen es nur du und alle, für die du etwas freigegeben hast.'
                : 'sehen es nur alle, die mitschreiben.',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Abbrechen'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 5));
        controller.dispose();
      },
      variant: desktop,
    );
  }
}

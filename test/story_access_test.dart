import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/ui/dialogs/keys_help.dart';
import 'package:theater_app/features/script_editor/ui/manuscript/manuscript_view.dart';
import 'package:theater_app/features/script_editor/ui/planning/scene_plan_view.dart';
import 'package:theater_app/features/script_editor/ui/planning/scene_sheet.dart';
import 'package:theater_app/features/script_editor/ui/story/figures/figures_view.dart';
import 'package:theater_app/features/script_editor/ui/story/notebook/notebook_view.dart';
import 'package:theater_app/features/script_editor/ui/story/panel/story_panel.dart';
import 'package:theater_app/features/script_editor/ui/story/story_desk.dart';
import 'package:theater_app/features/script_editor/ui/story/timeline/timeline_view.dart';
import 'package:theater_app/features/script_editor/ui/workspace/editor_workspace.dart';
import 'package:theater_app/features/script_editor/ui/workspace/start_page.dart';
import 'package:theater_app/features/script_editor/ui/workspace/view_tabs.dart';
import 'package:theater_app/features/script_editor/ui/workspace/workbench.dart';

import 'script_editor_ui_memory.dart' show emptySource;
import 'story_fixture.dart';

/// The play as the server hands it to somebody without its story.
ScriptSource withoutStory(ScriptSource source) => ScriptSource(
  productionId: source.productionId,
  seq: source.seq,
  roles: source.roles,
  scenes: source.scenes,
  blocks: source.blocks,
  notes: source.notes,
);

void main() {
  group('Wem die Story gehört', () {
    test('steht so da, wie es der Server sagt', () {
      const owner = StoryAccess(isOwner: true, hasStory: true);
      for (final access in [owner, StoryAccess.all, StoryAccess.none]) {
        expect(StoryAccess.fromJson(access.toJson()), access);
      }
      expect(StoryAccess.fromJson(const {}), StoryAccess.none);
      // An older server may share single areas: there is no page for those.
      expect(
        StoryAccess.fromJson({
          'owner': false,
          'writes': true,
          'areas': ['figures', 'relations'],
        }),
        StoryAccess.none,
      );
    });

    test('Ohne Story bleiben Text, Szenen und Rollen', () {
      expect(EditorView.openFor(StoryAccess.none), [
        EditorView.write,
        EditorView.plan,
        EditorView.characters,
      ]);
      expect(EditorView.openFor(StoryAccess.all), EditorView.values);
      expect(
        [
          for (final area in StoryArea.values)
            if (StoryAccess.none.hasPage(area)) area,
        ],
        [StoryArea.scenes, StoryArea.figures],
      );
    });
  });

  group('Im Editor', () {
    setUpAll(() async {
      await initializeDateFormatting('de');
      await loadStoryFonts();
    });
    final desktop = TargetPlatformVariant.only(TargetPlatform.linux);
    late MemoryEditor editor;
    late List<StoryArea?> areas;

    Future<void> open(
      WidgetTester tester,
      StoryAccess access, {
      ScriptSource? script,
      Size size = const Size(1440, 900),
      double scale = 1,
      StoryArea? area,
    }) async {
      setDevice(tester, size, textScale: scale);
      final source = script ?? storyEditor().source;
      editor = MemoryEditor(access.hasStory ? source : withoutStory(source))
        ..access.value = access;
      areas = [];
      addTearDown(editor.dispose);
      await tester.pumpWidget(
        stageApp(
          EditorWorkspace(
            key: UniqueKey(),
            editor: editor,
            title: 'Der letzte Bus',
            area: area,
            onArea: areas.add,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Workbench bench(WidgetTester tester) =>
        tester.state<State<EditorWorkspace>>(find.byType(EditorWorkspace))
            as Workbench;
    List<String> tabs(WidgetTester tester) => [
      for (final tab in ViewTabs.tabsFor(
        tester.widget<ViewTabs>(find.byType(ViewTabs)).access,
      ))
        tab.label,
    ];
    Future<void> go(WidgetTester tester, StoryArea area) async {
      bench(tester).story.show(area);
      await tester.pumpAndSettle();
    }

    testWidgets('Ohne Story ist er wie vorher', (tester) async {
      await open(tester, StoryAccess.none);
      expect(tabs(tester), ['Schreiben', 'Szenen', 'Figuren']);
      expect(find.byType(StoryPanel), findsNothing);
      expect(find.text('Story'), findsNothing);
      expect(find.byIcon(Icons.lightbulb_outline_rounded), findsNothing);
      await shoot(tester, 'zugriff-ohne-text');

      // Nothing leads to what is not there, whichever way.
      for (final area in [
        StoryArea.strands,
        StoryArea.structure,
        StoryArea.timeline,
        StoryArea.notebook,
        StoryArea.concept,
      ]) {
        await go(tester, area);
        expect(find.byType(ManuscriptView), findsOneWidget, reason: '$area');
      }
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit5);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(areas, isEmpty);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.text('Gedanke festhalten'), findsNothing);
    }, variant: desktop);

    testWidgets('Ohne Story zeigt der Szenenplan nur die Szenen', (
      tester,
    ) async {
      await open(tester, StoryAccess.none);
      await go(tester, StoryArea.scenes);
      expect(find.byType(ScenePlanView), findsOneWidget);
      expect(find.text('Aufbruch'), findsNothing);
      await shoot(tester, 'zugriff-ohne-szenen');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(find.byType(SceneSheet), findsNothing);
    }, variant: desktop);

    testWidgets('Ohne Story zeigt eine Rolle, was im Stück steht', (
      tester,
    ) async {
      await open(tester, StoryAccess.none);
      await go(tester, StoryArea.figures);
      expect(find.byType(FiguresView), findsOneWidget);
      // One page alone needs no switch above it.
      expect(find.text('Beziehungen'), findsNothing);
      expect(find.byKey(const ValueKey('figure-new')), findsNothing);
      expect(find.text('Der letzte Fahrgast'), findsNothing);
      for (final word in ['Antrieb', 'Frage', 'Stränge', 'Notizen']) {
        expect(find.text(word), findsNothing, reason: word);
      }
      expect(find.text('Wer spielt das?'), findsNothing);
      expect(find.text('Rollenliste'), findsOneWidget);
      await shoot(tester, 'zugriff-ohne-figuren');
    }, variant: desktop);

    testWidgets('Text, Szenen und Rollen passen auf jedes Gerät', (
      tester,
    ) async {
      for (final area in [StoryArea.scenes, StoryArea.figures]) {
        for (final (size, scale) in [
          (const Size(1440, 900), 1.0),
          (const Size(390, 844), 1.0),
          (const Size(320, 640), 2.0),
        ]) {
          await open(
            tester,
            StoryAccess.none,
            size: size,
            scale: scale,
            area: area,
          );
          await go(tester, area);
          expect(tester.takeException(), isNull, reason: '$area $size $scale');
          expect(areas.last, area, reason: '$area');
          await shoot(tester, 'zugriff-nur-${area.name}-${size.width.toInt()}');
        }
      }
    }, variant: desktop);

    testWidgets('Gehört die Story jemand anderem, gehen ihre Seiten zu', (
      tester,
    ) async {
      await open(tester, StoryAccess.all);
      await go(tester, StoryArea.notebook);
      await go(tester, StoryArea.timeline);
      expect(find.byType(TimelineView), findsOneWidget);

      editor.access.value = StoryAccess.none;
      await tester.pumpAndSettle();
      expect(tabs(tester), ['Schreiben', 'Szenen', 'Figuren']);
      expect(find.byType(ManuscriptView), findsOneWidget);
      expect(areas.last, isNull);
      // Nor does the way back lead there.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(NotebookView), findsNothing);

      editor.access.value = StoryAccess.all;
      await tester.pumpAndSettle();
      expect(tabs(tester), hasLength(EditorView.values.length));
    }, variant: desktop);

    testWidgets('Zum Anfangen steht nur da, wofür es Platz gibt', (
      tester,
    ) async {
      await open(tester, StoryAccess.none, script: emptySource());
      expect(find.byType(StartPage), findsOneWidget);
      expect(find.text('Losschreiben'), findsOneWidget);
      for (final way in [
        'Eine Idee festhalten',
        'Eine Figur',
        'Der Stoff in einem Satz',
      ]) {
        expect(find.text(way), findsNothing, reason: way);
      }
    }, variant: desktop);

    testWidgets('Die Tasten nennen nur, was es gibt', (tester) async {
      setDevice(tester, const Size(1200, 900));
      await tester.pumpWidget(
        stageApp(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showKeysHelp(context, access: StoryAccess.none),
              child: const Text('Tasten?'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Tasten?'));
      await tester.pumpAndSettle();
      expect(find.textContaining('1 Schreiben, 2 Szenen'), findsOneWidget);
      for (final word in ['Notizbuch', 'Stränge', 'Gedanke festhalten']) {
        expect(find.text(word), findsNothing, reason: word);
      }
    }, variant: desktop);
  });
}

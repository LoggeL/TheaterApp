import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/ui/dialogs/keys_help.dart';
import 'package:theater_app/features/script_editor/ui/manuscript/manuscript_view.dart';
import 'package:theater_app/features/script_editor/ui/planning/scene_plan_view.dart';
import 'package:theater_app/features/script_editor/ui/planning/scene_sheet.dart';
import 'package:theater_app/features/script_editor/ui/story/capture/thought.dart';
import 'package:theater_app/features/script_editor/ui/story/concept/concept_view.dart';
import 'package:theater_app/features/script_editor/ui/story/figures/figures_view.dart';
import 'package:theater_app/features/script_editor/ui/story/notebook/notebook_view.dart';
import 'package:theater_app/features/script_editor/ui/story/panel/story_panel.dart';
import 'package:theater_app/features/script_editor/ui/story/story_desk.dart';
import 'package:theater_app/features/script_editor/ui/story/strands/strands_view.dart';
import 'package:theater_app/features/script_editor/ui/story/timeline/timeline_view.dart';
import 'package:theater_app/features/script_editor/ui/workspace/editor_workspace.dart';
import 'package:theater_app/features/script_editor/ui/workspace/start_page.dart';
import 'package:theater_app/features/script_editor/ui/workspace/tab_line.dart';
import 'package:theater_app/features/script_editor/ui/workspace/view_tabs.dart';
import 'package:theater_app/features/script_editor/ui/workspace/workbench.dart';

import 'script_editor_ui_memory.dart' show emptySource;
import 'story_fixture.dart';

StoryAccess writes(Set<StoryArea> areas) =>
    StoryAccess(writes: true, areas: areas);

/// The play as the server hands it to somebody with this [access].
ScriptSource seen(ScriptSource source, StoryAccess access) => ScriptSource(
  productionId: source.productionId,
  seq: source.seq,
  roles: source.roles,
  scenes: source.scenes,
  blocks: source.blocks,
  notes: source.notes,
  cards: [
    for (final card in source.cards)
      if (access.sees(StoryArea.of(card.kind)!))
        access.sees(StoryArea.wishes)
            ? card
            : StoryCard.fromJson(
                card.toJson()
                  ..remove('people')
                  ..remove('guest'),
              ),
  ],
);

void main() {
  group('Was freigegeben ist', () {
    test('steht so da, wie es der Server sagt', () {
      final access = StoryAccess.fromJson({
        'owner': false,
        'writes': true,
        'areas': ['figures', 'relations', 'von morgen'],
      });
      expect(access, writes({StoryArea.figures, StoryArea.relations}));
      expect(StoryAccess.fromJson(access.toJson()), access);
      expect(StoryAccess.fromJson(const {}), StoryAccess.none);
      expect(StoryAccess.all.isWhole, isTrue);
    });

    test('Eine Karte gehört zu einem Bereich', () {
      final access = writes({StoryArea.figures});
      expect(access.mayWrite(CardKind.figure, ['want']), isTrue);
      expect(access.mayWrite(CardKind.figure, ['want', 'people']), isFalse);
      expect(access.mayWrite(CardKind.figure, ['guest']), isFalse);
      expect(access.mayWrite(CardKind.page, ['text']), isFalse);
      expect(access.mayWrite(CardKind.other), isFalse);
      expect(
        writes({
          StoryArea.figures,
          StoryArea.wishes,
        }).mayWrite(CardKind.figure, ['people']),
        isTrue,
      );
    });

    test('Der Aufbau schreibt auch in Stoff, Szenen und Stränge', () {
      expect(writes({StoryArea.structure}).opens(StoryArea.structure), isFalse);
      expect(
        writes({
          StoryArea.structure,
          StoryArea.concept,
          StoryArea.scenes,
          StoryArea.strands,
        }).opens(StoryArea.structure),
        isTrue,
      );
    });

    test('Ohne Story bleiben Text, Szenen und Rollen', () {
      expect(EditorView.openFor(StoryAccess.none), [
        EditorView.write,
        EditorView.plan,
        EditorView.characters,
      ]);
      expect(EditorView.openFor(StoryAccess.all), EditorView.values);
      final time = writes({StoryArea.timeline});
      expect(EditorView.openFor(time), contains(EditorView.strands));
      expect(EditorView.strands.nameFor(time), 'Zeitleiste');
      expect(EditorView.strands.nameFor(StoryAccess.all), 'Stränge');
      expect(ThoughtKind.of(time), [ThoughtKind.scene]);
      expect(time.takesThoughts, isFalse);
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
      editor = MemoryEditor(seen(script ?? storyEditor().source, access))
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

    testWidgets('Ohne Freigabe ist er wie vor der Story', (tester) async {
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

    testWidgets('Ohne Freigabe zeigt der Szenenplan nur die Szenen', (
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

    testWidgets('Ohne Freigabe zeigt eine Rolle, was im Stück steht', (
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

    testWidgets('Von den Figuren führt nichts in die Beziehungen', (
      tester,
    ) async {
      await open(tester, writes({StoryArea.figures}));
      expect(tabs(tester), ['Schreiben', 'Szenen', 'Figuren']);
      await go(tester, StoryArea.relations);
      expect(find.byType(ManuscriptView), findsOneWidget);
      await go(tester, StoryArea.figures);
      expect(find.text('Antrieb'), findsOneWidget);
      expect(find.byKey(const ValueKey('figure-new')), findsOneWidget);
      expect(find.byKey(const ValueKey('figure-relate')), findsNothing);
      expect(find.text('Wer spielt das?'), findsNothing);
      await shoot(tester, 'zugriff-figuren');
    }, variant: desktop);

    testWidgets('Eine einzelne Seite hat ihren eigenen Namen', (tester) async {
      await open(tester, writes({StoryArea.timeline}));
      expect(tabs(tester).last, 'Zeitleiste');
      await tester.tap(
        find.descendant(
          of: find.byType(ViewTabs),
          matching: find.text('Zeitleiste'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(TimelineView), findsOneWidget);
      expect(find.byType(StrandsView), findsNothing);
      expect(areas.last, StoryArea.timeline);
    }, variant: desktop);

    testWidgets('Jeder Bereich für sich lässt sich öffnen', (tester) async {
      for (final area in StoryArea.values) {
        final access = writes({area, ...area.needs(writes: true)});
        for (final (size, scale) in [
          (const Size(1440, 900), 1.0),
          (const Size(390, 844), 1.0),
          (const Size(320, 640), 2.0),
        ]) {
          await open(tester, access, size: size, scale: scale, area: area);
          await go(tester, area);
          expect(tester.takeException(), isNull, reason: '$area $size $scale');
          expect(areas.last, area, reason: '$area');
          await shoot(tester, 'zugriff-nur-${area.name}-${size.width.toInt()}');
        }
      }
    }, variant: desktop);

    testWidgets('Wird eine Freigabe zurückgenommen, geht die Seite zu', (
      tester,
    ) async {
      await open(tester, StoryAccess.all);
      await go(tester, StoryArea.notebook);
      await go(tester, StoryArea.timeline);
      expect(find.byType(TimelineView), findsOneWidget);

      editor.access.value = writes({StoryArea.strands});
      await tester.pumpAndSettle();
      expect(tabs(tester), ['Schreiben', 'Szenen', 'Figuren', 'Stränge']);
      expect(find.byType(StrandsView), findsOneWidget);
      expect(find.byType(NotebookView, skipOffstage: false), findsNothing);
      expect(areas.last, StoryArea.strands);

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

    testWidgets('Der Stoff verweist nur auf Seiten, die es gibt', (
      tester,
    ) async {
      await open(tester, writes({StoryArea.concept}), script: emptySource());
      await go(tester, StoryArea.concept);
      expect(find.byType(ConceptView), findsOneWidget);
      expect(find.text('Mit einer Szene'), findsOneWidget);
      for (final way in ['Mit einer Figur', 'Mit einem Strang']) {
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

    testWidgets('Die Leiste zeigt zur Szene nur die freigegebenen Teile', (
      tester,
    ) async {
      await open(tester, writes({StoryArea.notebook}));
      expect(find.byType(StoryPanel), findsOneWidget);
      expect(find.text('Schritt'), findsNothing);
      expect(find.text('Wer dabei ist'), findsNothing);
      expect(find.text('Gedanke'), findsOneWidget);
      await shoot(tester, 'zugriff-leiste-notizbuch');
      expect(find.byType(LineTab), findsNothing);
    }, variant: desktop);
  });
}

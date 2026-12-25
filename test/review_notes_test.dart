import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/ui/manuscript/manuscript_view.dart';
import 'package:theater_app/features/script_editor/ui/panels/panel_parts.dart';
import 'package:theater_app/features/script_editor/ui/panels/scene_rail.dart';
import 'package:theater_app/features/script_editor/ui/panels/side_column.dart';
import 'package:theater_app/features/script_editor/ui/planning/planning.dart';
import 'package:theater_app/features/script_editor/ui/workspace/editor_workspace.dart';
import 'package:theater_app/features/script_editor/ui/workspace/tab_line.dart';
import 'package:theater_app/features/script_editor/ui/workspace/top_bar.dart';
import 'package:theater_app/features/script_editor/ui/workspace/view_tabs.dart';
import 'package:theater_app/features/script_editor/ui/workspace/workbench.dart';

import 'app_controller_test.dart' show signIn;
import 'page_quality.dart';
import 'probentag_fixture.dart';
import 'story_sharing_fixture.dart';

/// The editor at a play that is shared scene by scene and was remarked on.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('de');
    await loadRoboto();
  });

  final desktop = TargetPlatformVariant.only(TargetPlatform.linux);
  final phone = TargetPlatformVariant.only(TargetPlatform.android);
  late SharingServer server;
  late AppController controller;
  late ReviewedEditor editor;

  Future<void> open(
    WidgetTester tester, {
    bool owner = true,
    bool feature = true,
    Size size = const Size(1440, 900),
    double scale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    setDevice(tester, size, textScale: scale);
    server = SharingServer(sceneShares: feature)
      ..shares[5] = {
        'mode': 'review',
        'areas': <String>[],
        'writes': false,
        'scenes': ['s1', 's2'],
      }
      ..stands['s1'] = {'at': '2026-12-20T17:00:00.000Z', 'changed': true}
      ..stands['s2'] = {'at': '2026-12-20T17:00:00.000Z', 'changed': false}
      ..remarks = [
        remarkJson('late', 's2', text: 'Mehr Milch.', by: 'Jörg Köhler'),
        remarkJson(
          'line',
          's1',
          line: 'b3',
          quote: 'Einer noch.',
          text: 'Sagt man das so?',
          by: 'Clara Obermaier',
        ),
        remarkJson('gone', 's1', line: 'weg', quote: 'Früher', text: 'Schade.'),
        remarkJson('done', 's1', text: 'Tippfehler.', done: true),
      ];
    controller = server.controller();
    await signIn(controller);
    editor = ReviewedEditor(owner: owner)..remarksVersion.value = 4;
    await tester.pumpWidget(
      stageApp(
        EditorWorkspace(
          editor: editor,
          title: 'Am See',
          controller: controller,
        ),
        brightness: brightness,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    editor.dispose();
    controller.dispose();
  }

  WritingDesk desk(WidgetTester tester) =>
      tester.widget<ManuscriptView>(find.byType(ManuscriptView)).desk;

  Finder key(String key) => find.byKey(ValueKey(key));
  Finder tip(String message) => find.byWidgetPredicate(
    (w) => w is Tooltip && (w.message ?? '').startsWith(message),
  );
  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder notesTab() => find.descendant(
    of: find.descendant(
      of: find.byType(SideColumn),
      matching: find.byWidgetPredicate((w) => w is TabLine),
    ),
    matching: find.text('Notizen'),
  );

  testWidgets('remarks stand above the notes, lead to their place and are '
      'ticked off', (tester) async {
    await open(tester);
    // Three are open; the tab says so before it is opened.
    expect(
      find.descendant(of: find.byType(SideColumn), matching: find.text('3')),
      findsOneWidget,
    );
    await tap(tester, notesTab());
    expect(find.text('Von Reviewern'), findsOneWidget);
    double top(String id) => tester.getTopLeft(key('remark-$id')).dy;
    // In the order of the play; what lost its line stands with its scene.
    expect(top('gone'), lessThan(top('line')));
    expect(top('line'), lessThan(top('late')));
    expect(key('remark-done'), findsNothing);
    expect(find.text('„Einer noch.“'), findsOneWidget);
    expect(find.textContaining('Clara Obermaier · '), findsOneWidget);
    expect(find.textContaining('Zeile gelöscht'), findsOneWidget);

    await tap(tester, find.text('Sagt man das so?'));
    expect(desk(tester).place?.id, 'b3');

    await tap(
      tester,
      find.descendant(of: key('remark-line'), matching: find.byType(Checkbox)),
    );
    expect(key('remark-line'), findsNothing);
    expect(server.remarks[1]['done'], isTrue);
    await tap(tester, find.textContaining('Erledigt'));
    expect(key('remark-line'), findsOneWidget);
    expect(key('remark-done'), findsOneWidget);
    await close(tester);
  }, variant: desktop);

  testWidgets('a tick that does not arrive comes back and says why', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, notesTab());
    server.offline = true;
    await tap(
      tester,
      find.descendant(of: key('remark-late'), matching: find.byType(Checkbox)),
    );
    expect(key('remark-late'), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
    await close(tester);
  }, variant: desktop);

  testWidgets('the own notes stay below them', (tester) async {
    await open(tester);
    await tap(tester, notesTab());
    expect(find.text('Eure Randnotizen'), findsNothing);
    editor.addNote(on: NoteTarget.scene, target: 's1', text: 'Nebel?');
    await tester.pumpAndSettle();
    expect(find.text('Eure Randnotizen'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Nebel?')).dy,
      greaterThan(tester.getTopLeft(key('remark-late')).dy),
    );
    await close(tester);
  }, variant: desktop);

  testWidgets('a line and its scene show that there is something', (
    tester,
  ) async {
    await open(tester);
    expect(tip('1 Anmerkung von Reviewern'), findsWidgets);
    await tap(tester, tip('1 Anmerkung von Reviewern').first);
    expect(find.text('Von Reviewern'), findsOneWidget);
    await close(tester);
  }, variant: desktop);

  testWidgets(
    'the owner sees which scenes are shared and shares them there',
    (tester) async {
      await open(tester);
      expect(key('scene-shared-s1'), findsOneWidget);
      expect(key('scene-shared-s3'), findsNothing);
      final rail = find.byType(SceneRail);
      expect(
        find.descendant(
          of: rail,
          matching: find.textContaining('seit Freigabe geändert'),
        ),
        findsOneWidget,
      );
      await tap(
        tester,
        find.descendant(of: rail, matching: tip('Mehr zu')).last,
      );
      await tap(tester, find.text('Szene freigeben …'));
      expect(find.text('Szene freigeben'), findsOneWidget);
      await tap(tester, key('share-to-5'));
      await tap(tester, key('share-save'));
      expect(server.shares[5]!['scenes'], ['s1', 's2', 's3']);
      // Seen at once, without another question to the server.
      expect(key('scene-shared-s3'), findsOneWidget);
      await close(tester);
    },
    variant: desktop,
  );

  testWidgets('the cards of the scenes say and do the same', (tester) async {
    await open(tester);
    await tap(
      tester,
      find.descendant(
        of: find.byType(ViewTabs),
        matching: find.text(EditorView.plan.label),
      ),
    );
    expect(key('plan-shared-s1'), findsOneWidget);
    expect(key('plan-shared-s3'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(ScenePlanView),
        matching: find.textContaining('seit Freigabe geändert'),
      ),
      findsOneWidget,
    );
    await tap(
      tester,
      find.descendant(
        of: find.byType(ScenePlanView),
        matching: tip('Mehr zu Szene 3'),
      ),
    );
    await tap(tester, find.text('Szene freigeben …'));
    await tap(tester, key('share-to-5'));
    await tap(tester, key('share-save'));
    expect(key('plan-shared-s3'), findsOneWidget);
    await close(tester);
  }, variant: desktop);

  testWidgets('a co-author sees remarks, but shares nothing', (tester) async {
    await open(tester, owner: false);
    expect(key('scene-shared-s1'), findsNothing);
    await tap(
      tester,
      find
          .descendant(of: find.byType(SceneRail), matching: tip('Mehr zu'))
          .first,
    );
    expect(find.text('Szene freigeben …'), findsNothing);
    await tester.tapAt(const Offset(700, 890));
    await tester.pumpAndSettle();
    await tap(tester, notesTab());
    expect(find.text('Von Reviewern'), findsOneWidget);
    await close(tester);
  }, variant: desktop);

  testWidgets('without the feature everything is as before', (tester) async {
    await open(tester, feature: false);
    expect(key('scene-shared-s1'), findsNothing);
    await tap(tester, notesTab());
    expect(find.text('Von Reviewern'), findsNothing);
    await tap(
      tester,
      find
          .descendant(of: find.byType(SceneRail), matching: tip('Mehr zu'))
          .last,
    );
    expect(find.text('Szene freigeben …'), findsNothing);
    await close(tester);
  }, variant: desktop);

  testWidgets('the menu of the editor leads to all shares', (tester) async {
    await open(tester);
    await tap(
      tester,
      find.descendant(
        of: find.byType(TopBar),
        matching: find.byType(MoreButton),
      ),
    );
    await tap(tester, find.text('Freigeben …'));
    expect(key('share-changed'), findsOneWidget);
    await close(tester);
  }, variant: desktop);

  for (final (size, scale, brightness) in [
    (const Size(320, 700), 2.0, Brightness.light),
    (const Size(390, 844), 1.0, Brightness.dark),
  ]) {
    testWidgets(
      'remarks fit ${size.width.toInt()} px at $scale in ${brightness.name}',
      (tester) async {
        await open(tester, size: size, scale: scale, brightness: brightness);
        await tap(tester, tip('1 Anmerkung von Reviewern').first);
        expect(find.text('Von Reviewern'), findsOneWidget);
        expect(tester.takeException(), isNull);
        // A cue of the script behind it may, on so small a page.
        expect(
          brokenWords(tester).where((t) => !t.startsWith('Morgendämmerung')),
          isEmpty,
        );
        if (scale == 1) expect(await pageProblems(tester), isEmpty);
        await close(tester);
      },
      variant: phone,
    );
  }
}

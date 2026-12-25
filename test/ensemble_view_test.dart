import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/features/script_editor/domain/story/story_access.dart';
import 'package:theater_app/features/script_editor/domain/story/story_edits.dart';
import 'package:theater_app/features/script_editor/ui/dialogs/overview_screen.dart';
import 'package:theater_app/features/script_editor/ui/workspace/editor_workspace.dart';
import 'package:theater_app/features/script_editor/ui/workspace/workbench.dart';

import 'ensemble_fixture.dart';
import 'page_quality.dart' show pageProblems;
import 'probentag_fixture.dart';
import 'story_fixture.dart';
import 'story_look.dart' show LookScreen, lookScreens, openWorkspace;
import 'story_wish_test.dart' show castBus, theatre;

const _wide = (name: 'wide', size: Size(1440, 900), scale: 1.0, dark: false);
const _phone = (name: 'phone', size: Size(390, 844), scale: 1.0, dark: false);

void main() {
  setUpAll(() => initializeDateFormatting('de'));
  setUpAll(loadStoryFonts);

  late MemoryEditor editor;
  late Workbench bench;
  AppController? controller;

  Future<void> open(
    WidgetTester tester,
    LookScreen screen, {
    String play = fairPlay,
    Map<String, int>? casting = const {
      'WIRTIN': 6,
      'BÜRGERMEISTER': 3,
      'KUNDE': 3,
      'ENSEMBLE 1': 1,
    },
    void Function(MemoryEditor editor)? before,
    bool app = true,
    String tab = 'Ensemble',
  }) async {
    setDevice(tester, screen.size, textScale: screen.scale);
    controller = null;
    if (app) {
      final server = ensembleServer(people: 0);
      server.data['members'] = [
        for (final m in innMembers)
          {
            'id': m.id,
            'name': m.name,
            'roleIds': const ['role-1'],
          },
      ];
      if (casting != null) castBus(server, casting);
      controller = (await tester.runAsync(() => theatre(server)))!;
      addTearDown(controller!.dispose);
    }
    editor = MemoryEditor(innSource(play));
    addTearDown(editor.dispose);
    before?.call(editor);
    await openWorkspace(tester, editor, screen, controller: controller);
    bench =
        tester.state<State<EditorWorkspace>>(find.byType(EditorWorkspace))
            as Workbench;
    showOverview(tester.element(find.byType(EditorWorkspace)), bench);
    await tester.pumpAndSettle();
    if (tab != 'Rollen') {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
    }
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  }

  Finder text(String part) => find.textContaining(part);

  testWidgets('one entry in the menu, with two tabs', (tester) async {
    setDevice(tester, _phone.size);
    editor = MemoryEditor(innSource(fairPlay));
    addTearDown(editor.dispose);
    await openWorkspace(tester, editor, _phone);
    await tester.tap(find.byTooltip('Mehr').first);
    await tester.pumpAndSettle();
    expect(find.text('Rollenmatrix'), findsNothing);
    await tester.ensureVisible(find.text('Übersicht'));
    await tester.tap(find.text('Übersicht'));
    await tester.pumpAndSettle();
    expect(find.text('Rollen'), findsOne);
    expect(find.text('Ensemble'), findsOne);
    expect(text('ein Punkt heißt: ohne eigene Zeile dabei'), findsOne);
    await close(tester);
  });

  testWidgets('by person on a phone, and a tap leads into the text', (
    tester,
  ) async {
    await open(tester, _phone);
    expect(find.text('Alex Fern'), findsOne);
    expect(find.text('BÜRGERMEISTER, KUNDE'), findsOne);
    expect(find.text('Szene 1 · BÜRGERMEISTER'), findsOne);
    expect(
      find.text('1 Zeile: tritt auf und stolpert über den Besen'),
      findsOne,
    );
    final tray = find.text(
      'stumm: trägt das Tablett herein und stellt es auf den Tresen. Dann '
      'wartet sie auf Trinkgeld',
    );
    await tester.scrollUntilVisible(tray, 200);
    await tester.tap(tray);
    await tester.pumpAndSettle();
    expect(find.text('Übersicht'), findsNothing);
    final line = editor.source.blocks.singleWhere(
      (b) => b.text.startsWith('Kim trägt'),
    );
    // Without the keyboard, which would cover it.
    expect(bench.list.at(bench.list.height * .25 + 4)?.id, line.id);
    await close(tester);
  });

  testWidgets('by scene says who is there as what', (tester) async {
    await open(tester, _phone);
    await tester.tap(find.text('Nach Szene'));
    await tester.pumpAndSettle();
    expect(find.text('Szene 1 · Aufbau'), findsOne);
    expect(find.text('Sascha Klein · WIRTIN'), findsWidgets);
    expect(find.text('ENSEMBLE 3'), findsWidgets);
    expect(text('Noch offen · 1 Zeile: fegt den Platz'), findsOne);
    // Everybody at once is one entry.
    await tester.scrollUntilVisible(
      find.text('Szene 3 · Die Versammlung'),
      300,
    );
    await tester.scrollUntilVisible(find.text('ENSEMBLE'), 200);
    expect(text('Kim Beispiel, ENSEMBLE 2, ENSEMBLE 3'), findsOne);
    await close(tester);
  });

  testWidgets('hints wait behind one line', (tester) async {
    await open(tester, _phone);
    await tester.tap(find.text('4 Umzüge · 5 unbesetzt'));
    await tester.pumpAndSettle();
    expect(find.text('Hinweise zur Besetzung'), findsOne);
    expect(text('BÜRGERMEISTER, dann KUNDE'), findsWidgets);
    await close(tester);
  });

  testWidgets('names of the text are taken over with a tap, never before', (
    tester,
  ) async {
    await open(tester, _phone);
    String actor(String role) =>
        editor.source.roles.where((r) => r.name == role).firstOrNull?.actor ??
        '-';
    final roles = editor.source.roles.length;
    await tester.tap(find.text('2 Namen aus dem Text zuordnen'));
    await tester.pumpAndSettle();
    expect(find.text('ENSEMBLE 5: Robin Muster'), findsOne);
    expect(actor('ENSEMBLE 5'), '-');
    // Two are called Toni, so nothing is offered.
    expect(text('Toni Wald oder Toni Berg'), findsOne);
    expect(find.text('Übernehmen'), findsOne);

    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();
    expect(actor('ENSEMBLE 5'), 'Robin Muster');
    expect(editor.source.roles.length, roles + 1);
    expect(find.text('ENSEMBLE 5: Robin Muster'), findsNothing);
    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    expect(actor('ENSEMBLE 5'), '-');
    expect(find.text('Rückgängig'), findsNothing);

    await tester.tap(find.byTooltip('Nicht zuordnen').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Nicht zuordnen').first);
    await tester.pumpAndSettle();
    expect(find.text('Alles zugeordnet.'), findsOne);
    await tester.tapAt(const Offset(20, 40));
    await tester.pumpAndSettle();
    expect(text('aus dem Text zuordnen'), findsNothing);
    expect(controller!.preferences['story.bus.passedNames'], hasLength(2));
    await close(tester);
  });

  testWidgets('a person without a part gets one of the open ones or a new', (
    tester,
  ) async {
    await open(tester, _wide, casting: const {'WIRTIN': 6});
    await tester.tap(text('Namen aus dem Text zuordnen'));
    await tester.pumpAndSettle();
    expect(find.text('Kim Beispiel'), findsOne);
    await tester.tap(find.text('Zuordnen'));
    await tester.pumpAndSettle();
    expect(find.text('Als ENSEMBLE 1'), findsOne);
    // Robin is to have the fifth.
    expect(find.text('Als ENSEMBLE 5'), findsNothing);
    await tester.tap(find.text('Neu als ENSEMBLE 7'));
    await tester.pumpAndSettle();
    expect(
      editor.source.roles.singleWhere((r) => r.name == 'ENSEMBLE 7').actor,
      'Kim Beispiel',
    );
    await close(tester);
  });

  testWidgets('wishes say so, and only for who may see them', (tester) async {
    void wish(MemoryEditor editor) => editor.wishFor('role:KUNDE', ['4']);
    await open(tester, _phone, casting: null, before: wish);
    expect(find.text('KUNDE (Wunsch)'), findsWidgets);
    expect(find.text('Toni Wald'), findsOne);
    await close(tester);

    await open(
      tester,
      _phone,
      casting: null,
      before: (editor) {
        wish(editor);
        editor.access.value = const StoryAccess(
          writes: true,
          areas: {StoryArea.figures},
        );
      },
    );
    expect(text('Wunsch'), findsNothing);
    expect(find.text('Toni Wald'), findsNothing);
    expect(find.text('Noch unbesetzt'), findsOne);
    await close(tester);
  });

  testWidgets('without the app and with nobody cast there are the roles', (
    tester,
  ) async {
    await open(tester, _phone, app: false);
    expect(find.text('Noch unbesetzt'), findsOne);
    expect(find.text('WIRTIN'), findsOne);
    expect(find.textContaining(RegExp(r'\d unbesetzt')), findsNothing);
    await close(tester);
  });

  testWidgets('a long play with many people opens quickly', (tester) async {
    final play = StringBuffer();
    for (var s = 1; s <= 40; s++) {
      play.writeln('# $s | Szene $s');
      for (var i = 0; i < 75; i++) {
        play.writeln(
          i % 5 == 0
              ? '(Ensemble ${i % 9 + 1} trägt etwas herein.)'
              : 'ROLLE ${(s * 3 + i) % 45}: Ein Satz mit ein paar Worten.',
        );
      }
    }
    await open(tester, _wide, play: '$play', casting: const {'ROLLE 1': 1});
    await tester.tap(find.text('Rollen'));
    await tester.pump();
    final watch = Stopwatch()..start();
    await tester.tap(find.text('Ensemble'));
    await tester.pump();
    // ignore: avoid_print
    print('40 scenes, 54 roles: ${watch.elapsedMilliseconds} ms');
    expect(watch.elapsedMilliseconds, lessThan(3000));
    // Only what is in sight.
    expect(find.text('ROLLE 44'), findsNothing);
    await tester.pumpAndSettle();
    await close(tester);
  });

  for (final screen in lookScreens) {
    testWidgets(
      'looks right on ${screen.name}',
      (tester) async {
        await open(tester, screen, tab: 'Rollen');
        final problems = <String>[];
        Future<void> look(String name) async {
          final where = 'ensemble-$name-${screen.name}';
          await shoot(tester, where);
          expect(tester.takeException(), isNull, reason: where);
          expect(brokenWords(tester), isEmpty, reason: where);
          if (screen.scale == 1) {
            problems.addAll([
              for (final p in await pageProblems(
                tester,
                targets: screen.size.width < 1400,
              ))
                '$where: $p',
            ]);
          }
        }

        await look('roles');
        await tester.tap(find.text('Ensemble'));
        await tester.pumpAndSettle();
        await look('people');
        await tester.tap(text('Namen aus dem Text'));
        await tester.pumpAndSettle();
        await look('names');
        await tester.tapAt(const Offset(4, 4));
        await tester.pumpAndSettle();
        await tester.tap(text('unbesetzt').first);
        await tester.pumpAndSettle();
        await look('hints');
        await tester.tapAt(const Offset(4, 4));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Nach Szene'));
        await tester.tap(find.text('Nach Szene'));
        await tester.pumpAndSettle();
        await look('scenes');
        expect(problems, isEmpty);
        await close(tester);
      },
      variant: TargetPlatformVariant.only(switch (screen.name) {
        'wide' || 'wide-dark' => TargetPlatform.linux,
        _ => TargetPlatform.android,
      }),
    );
  }
}

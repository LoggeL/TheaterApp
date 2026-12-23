import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/ui/planning/planning.dart';

import 'app_controller_test.dart' show TestServer, signIn;
import 'page_quality.dart';
import 'probentag_fixture.dart';
import 'script_editor_planning_fixture.dart';
import 'script_editor_session_fixture.dart' hide line;

SourceNote note(
  String id,
  NoteTarget on,
  String target,
  String text, {
  bool done = false,
}) => SourceNote(
  id: id,
  on: on,
  target: target,
  text: text,
  done: done,
  byName: 'Sebastian Feder',
  at: DateTime.utc(2026, 12, 1),
);

final notes = [
  note('n1', NoteTarget.block, 'b7', 'Geht das schneller?'),
  note('n2', NoteTarget.scene, 's3', 'Warum geht niemand zu Fuß?'),
  note('n3', NoteTarget.block, 'gone', 'Den Witz retten.'),
  note('n4', NoteTarget.role, 'KIND', 'Ist das Kind wirklich da?'),
  note('n5', NoteTarget.scene, 's1', 'Uhrzeit angeglichen.', done: true),
];

MemoryScriptEditor busEditor() =>
    MemoryScriptEditor(readPlay(busPlay, notes: notes));

/// The invented play with three people on five of its roles.
Future<AppController> castController() async {
  final server = TestServer();
  server.data['productions'] = [
    ...jsonList(server.data['productions']),
    {
      'id': 'bus',
      'title': 'Der letzte Bus',
      'roles': const [],
      'casting': {'MARTA': 1, 'PAUL': 2, 'WIRT': 3, 'BUSFAHRER': 3, 'KIND': 1},
    },
  ];
  final controller = server.controller();
  await signIn(controller);
  return controller;
}

List<String> titles(MemoryScriptEditor editor) => [
  for (final s in editor.source.scenes)
    if (!s.parked) s.title,
];

Finder field(String key) => find.descendant(
  of: find.byKey(ValueKey(key)),
  matching: find.byType(EditableText),
);

void main() {
  setUpAll(loadRoboto);

  Widget page(Widget body, [Brightness brightness = Brightness.light]) =>
      stageApp(Scaffold(body: body), brightness: brightness);

  group('every page', () {
    testPage('The scene plan', (tester, brightness) async {
      await tester.pumpWidget(
        page(
          ScenePlanView(editor: busEditor(), onOpenScene: (_) {}),
          brightness,
        ),
      );
      return () {};
    });
    testPage('The list of characters', (tester, brightness) async {
      await tester.pumpWidget(
        page(CharactersView(editor: busEditor()), brightness),
      );
      return () {};
    });
    testPage('A character', (tester, brightness) async {
      await tester.pumpWidget(
        page(
          CharactersView(
            editor: busEditor(),
            initialRoleId: 'MARTA',
            onOpenBlock: (_) {},
            onOpenScene: (_) {},
          ),
          brightness,
        ),
      );
      return () {};
    });
    testPage('The notes', (tester, brightness) async {
      await tester.pumpWidget(
        page(
          NotesPanel(
            editor: busEditor(),
            currentBlockId: 'b4',
            onOpenBlock: (_) {},
            onOpenScene: (_) {},
          ),
          brightness,
        ),
      );
      return () {};
    });
    testPage('The casting', (tester, brightness) async {
      final controller = await castController();
      await tester.pumpWidget(
        page(
          CastingPanel(
            editor: busEditor(),
            controller: controller,
            onOpenBlock: (_) {},
          ),
          brightness,
        ),
      );
      return controller.dispose;
    });
    testPage('The read-through', (tester, brightness) async {
      await tester.pumpWidget(
        stageApp(
          ReadThroughScreen(
            editor: busEditor(),
            fromBlockId: 'b4',
            onOpenBlock: (_) {},
          ),
          brightness: brightness,
        ),
      );
      return () {};
    });
    for (final kind in ['Manuskript', 'Rollenheft', 'Cue-Liste']) {
      testPage('Printing ($kind)', (tester, brightness) async {
        final editor = busEditor();
        await tester.pumpWidget(
          page(
            Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    showPrintSheet(context, editor: editor, title: 'Der Bus'),
                child: const Text('Los'),
              ),
            ),
            brightness,
          ),
        );
        await tester.tap(find.text('Los'));
        await settlePage(tester);
        await tester.tap(find.text(kind));
        return () {};
      });
    }
  });

  group('the scene plan', () {
    testWidgets('a play is planned scene by scene from the keyboard', (
      tester,
    ) async {
      setDevice(tester, const Size(1200, 900));
      final editor = MemoryScriptEditor(readPlay('# 1 | | | | '));
      await tester.pumpWidget(page(ScenePlanView(editor: editor)));

      await tester.tap(field('plan-title-s1'));
      await tester.pump();
      tester.testTextInput.enterText('Ankunft');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(titles(editor), ['Ankunft', '']);
      tester.testTextInput.enterText('Streit');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      tester.testTextInput.enterText('Hof, Abend');
      await tester.pump();
      // From any field on to a new scene.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      tester.testTextInput.enterText('Versöhnung');
      await tester.pumpAndSettle();
      expect(titles(editor), ['Ankunft', 'Streit', 'Versöhnung']);
      expect(editor.source.scenes[1].setting, 'Hof, Abend');
      expect([for (final s in editor.source.scenes) s.number], ['1', '2', '3']);

      // Enter on an empty card ends the list instead of growing it.
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(titles(editor), hasLength(4));
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(titles(editor), ['Ankunft', 'Streit', 'Versöhnung']);
    });

    testWidgets('scenes move by key and backspace takes an empty one', (
      tester,
    ) async {
      setDevice(tester, const Size(1200, 900));
      final editor = busEditor();
      await tester.pumpWidget(page(ScenePlanView(editor: editor)));
      await tester.tap(field('plan-title-s2'));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(titles(editor).take(2), ['Fahrt ins Blaue', 'Der Aushang']);
      // The caret goes along.
      tester.testTextInput.enterText('Irrfahrt');
      await tester.pump();
      expect(titles(editor).first, 'Irrfahrt');

      await tester.tap(field('plan-title-s6'));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();
      expect(titles(editor), hasLength(5));
    });

    testWidgets('a card dropped on another goes beside it', (tester) async {
      setDevice(tester, const Size(1200, 1200));
      final editor = busEditor();
      await tester.pumpWidget(page(ScenePlanView(editor: editor)));
      final handles = find.byIcon(Icons.drag_indicator);
      final target = tester.getRect(
        find.byKey(const ValueKey('plan-title-s3')),
      );
      final drag = await tester.startGesture(
        tester.getCenter(handles.first),
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveBy(const Offset(20, 20));
      await tester.pump();
      await drag.moveTo(target.centerRight - const Offset(8, 0));
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      expect(titles(editor).take(3), [
        'Fahrt ins Blaue',
        'An der Haltestelle',
        'Der Aushang',
      ]);
    });

    testWidgets('a scene is put aside, fetched back and deleted', (
      tester,
    ) async {
      setDevice(tester, const Size(390, 3000));
      final editor = busEditor();
      await tester.pumpWidget(page(ScenePlanView(editor: editor)));
      await tester.tap(find.byTooltip('Mehr zu Szene 2'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('In die Ablage legen'));
      await tester.pumpAndSettle();
      expect(titles(editor), isNot(contains('Fahrt ins Blaue')));
      expect(editor.source.blocks.where((b) => b.sceneId == 's2'), isNotEmpty);
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(titles(editor)[1], 'Fahrt ins Blaue');

      // With lines in it, deleting asks first.
      await tester.tap(find.byTooltip('Mehr zu Szene 4'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Löschen'));
      await tester.pumpAndSettle();
      expect(find.textContaining('3 Zeilen gehen mit'), findsOneWidget);
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(titles(editor), contains('Der Schlüssel'));
    });

    testWidgets('status is set on the card and the way leads to the text', (
      tester,
    ) async {
      setDevice(tester, const Size(1200, 1200));
      final editor = busEditor();
      final opened = <String>[];
      await tester.pumpWidget(
        page(ScenePlanView(editor: editor, onOpenScene: opened.add)),
      );
      await tester.tap(find.text('Stand'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Idee').last);
      await tester.pumpAndSettle();
      expect(editor.source.scenes[5].status, SceneStatus.idea);
      await tester.tap(find.text('Zum Text').first);
      expect(opened, ['s1']);
      expect(find.textContaining('geplant: '), findsWidgets);
    });

    testWidgets('typing in a long play builds only the card itself', (
      tester,
    ) async {
      setDevice(tester, const Size(1200, 900));
      final editor = MemoryScriptEditor(longPlay(2000));
      await tester.pumpWidget(page(ScenePlanView(editor: editor)));
      // Cards beyond the screen are not there.
      expect(find.byType(EditableText).evaluate().length, lessThan(90));
      await tester.tap(find.byType(EditableText).first);
      await tester.pumpAndSettle();
      final built = <Key?>{};
      debugOnRebuildDirtyWidget = (element, _) {
        element.visitAncestorElements((above) {
          if ('${above.widget.runtimeType}' != '_SceneCard') return true;
          built.add(above.widget.key);
          return false;
        });
      };
      for (var i = 0; i < 20; i++) {
        tester.testTextInput.enterText('Titel $i');
        await tester.pump();
      }
      debugOnRebuildDirtyWidget = null;
      expect(built, hasLength(1));
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
    });
  });

  group('the notes', () {
    testWidgets('one is written to the current line, edited and done', (
      tester,
    ) async {
      setDevice(tester, const Size(390, 1600));
      final editor = busEditor();
      final opened = <String>[];
      await tester.pumpWidget(
        page(
          NotesPanel(
            editor: editor,
            currentBlockId: 'b3',
            onOpenBlock: opened.add,
          ),
        ),
      );
      expect(find.text('Offen 4'), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('note-text')), 'Kürzen');
      await tester.pump();
      await tester.tap(find.text('Anlegen'));
      await tester.pumpAndSettle();
      final written = editor.source.notes.last;
      expect((written.on, written.target), (NoteTarget.block, 'b3'));

      await tester.tap(find.text('Kürzen'));
      expect(opened, ['b3']);

      await tester.tap(find.byTooltip('Notiz bearbeiten oder löschen').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bearbeiten'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Stark kürzen');
      await tester.tap(find.text('Übernehmen'));
      await tester.pumpAndSettle();
      expect(editor.source.notes.last.text, 'Stark kürzen');

      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      expect(editor.source.notes.last.done, isTrue);
      expect(find.text('Stark kürzen'), findsNothing);
      // What lost its place says so.
      expect(find.text('Ohne Stelle'), findsOneWidget);
    });

    testWidgets('a deleted one comes back', (tester) async {
      setDevice(tester, const Size(390, 1600));
      final editor = busEditor();
      await tester.pumpWidget(page(NotesPanel(editor: editor)));
      await tester.tap(find.byTooltip('Notiz bearbeiten oder löschen').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Löschen'));
      await tester.pumpAndSettle();
      expect(editor.source.notes, hasLength(4));
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(editor.source.notes, hasLength(5));
    });
  });

  group('the characters', () {
    testWidgets('show their lines, who they meet and lead to the place', (
      tester,
    ) async {
      setDevice(tester, const Size(1200, 1400));
      final editor = busEditor();
      final opened = <String>[];
      await tester.pumpWidget(
        page(CharactersView(editor: editor, onOpenBlock: opened.add)),
      );
      await tester.tap(find.byKey(const ValueKey('character-MARTA')));
      await tester.pumpAndSettle();
      expect(find.text('PAUL: 1–3'), findsOneWidget);
      const line = 'Der hilft beim Umzug von Frau Kröger.';
      expect(find.text(line, findRichText: true), findsOneWidget);
      expect(find.textContaining('Und wer nicht mitfährt?'), findsNothing);
      await tester.tap(find.text('Stichworte'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Und wer nicht mitfährt?'), findsOneWidget);
      // Only the scene both are in.
      await tester.tap(find.text('KIND: 3'));
      await tester.pumpAndSettle();
      expect(find.text(line, findRichText: true), findsNothing);
      await tester.tap(
        find.text('Seit wann bist du denn hier?', findRichText: true),
      );
      expect(opened, hasLength(1));

      await tester.enterText(
        field('character-note-MARTA'),
        'Will weg, traut sich nicht.',
      );
      expect(
        editor.source.roles.firstWhere((r) => r.id == 'MARTA').description,
        'Will weg, traut sich nicht.',
      );
      // Put the choice back for the other tests.
      await tester.tap(find.text('Stichworte'));
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
    });

    testWidgets('on a phone the way to a line leaves the page', (tester) async {
      setDevice(tester, const Size(390, 1600));
      final editor = busEditor();
      final opened = <String>[];
      await tester.pumpWidget(
        page(CharactersView(editor: editor, onOpenBlock: opened.add)),
      );
      await tester.enterText(
        find.byKey(const ValueKey('character-new')),
        'Oma Hilde',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(editor.source.roles.last.name, 'Oma Hilde');
      expect(find.text('Noch kein Text'), findsOneWidget);
      await tester.tap(find.byTooltip('Mehr zu Oma Hilde'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Löschen'));
      await tester.pumpAndSettle();
      expect(
        editor.source.roles.map((r) => r.name),
        isNot(contains('Oma Hilde')),
      );

      await tester.tap(find.byKey(const ValueKey('character-WIRT')));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Letzte Runde', findRichText: true));
      await tester.pumpAndSettle();
      expect(opened, ['b9']);
      expect(find.byKey(const ValueKey('character-WIRT')), findsOneWidget);
    });
  });

  testWidgets('a page behind another rests and catches up', (tester) async {
    setDevice(tester, const Size(1200, 1400));
    final editor = busEditor();
    Widget shown(bool front) => page(
      TickerMode(
        enabled: front,
        child: ScenePlanView(editor: editor),
      ),
    );
    await tester.pumpWidget(shown(true));
    await tester.pumpWidget(shown(false));
    editor.updateScene('s1', title: 'Der Zettel');
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Der Zettel'), findsNothing);
    await tester.pumpWidget(shown(true));
    expect(find.text('Der Zettel'), findsOneWidget);
  });

  group('with the real editor', () {
    testWidgets('text written without a connection counts at once', (
      tester,
    ) async {
      setDevice(tester, const Size(390, 2400));
      final device = Device(ScriptServer(teaPlay()), 'Sebastian');
      final editor = await tester.open(device);
      await tester.pumpWidget(page(CharactersView(editor: editor)));
      await tester.tap(find.byKey(const ValueKey('character-otto')));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      device.trouble = Trouble.offline;
      editor.updateBlock('b3', text: 'Eins');
      await tester.pass(3);
      expect(editor.saveState, SaveState.offline);
      editor.updateBlock('b3', text: 'Dann eben kalt.');
      await tester.pass(1.2);
      expect(find.text('Dann eben kalt.', findRichText: true), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.close(editor);
    });

    testWidgets('a word others correct shows up while it is read', (
      tester,
    ) async {
      setDevice(tester, const Size(1000, 900));
      final device = Device(ScriptServer(teaPlay()), 'Sebastian');
      final editor = await tester.open(device);
      editor.visible = true;
      await tester.pumpWidget(
        stageApp(ReadThroughScreen(editor: editor, fromBlockId: 'b2')),
      );
      await tester.pass(1);
      device.server.changeText('b2', 'Der Tee ist eiskalt.');
      await tester.pass(20);
      expect(find.textContaining('eiskalt', findRichText: true), findsWidgets);
      await tester.pumpWidget(const SizedBox());
      await tester.close(editor);
    });

    testWidgets('scenes, notes and characters arrive on the server', (
      tester,
    ) async {
      setDevice(tester, const Size(1200, 1400));
      final device = Device(ScriptServer(teaPlay()), 'Sebastian');
      final editor = await tester.open(device);
      await tester.pumpWidget(page(ScenePlanView(editor: editor)));
      await tester.tap(field('plan-title-s1'));
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pass(0.5);
      tester.testTextInput.enterText('Der Brief');
      await tester.pass(0.5);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pass(3);
      expect(
        [for (final s in device.server.model.source.scenes) s.title],
        ['Teestunde', 'Der Gast', 'Der Brief', 'Abschied'],
      );
      await tester.pumpWidget(page(NotesPanel(editor: editor)));
      await tester.enterText(find.byKey(const ValueKey('note-text')), 'Ton?');
      await tester.pump();
      await tester.tap(find.text('Anlegen'));
      await tester.pass(3);
      expect(device.server.model.source.notes.single.text, 'Ton?');
      expect(
        fingerprint(device.server.model.source),
        fingerprint(editor.source),
      );
      await tester.pumpWidget(const SizedBox());
      await tester.close(editor);
    });
  });

  testWidgets('the casting names double roles, changes and open roles', (
    tester,
  ) async {
    setDevice(tester, const Size(390, 2400));
    final controller = await castController();
    final editor = busEditor();
    final opened = <String>[];
    await tester.pumpWidget(
      page(
        CastingPanel(
          editor: editor,
          controller: controller,
          onOpenBlock: opened.add,
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The same person speaks for MARTA and KIND in scene 3.
    expect(find.text('Geht nicht'), findsOneWidget);
    expect(find.textContaining('MARTA und KIND'), findsOneWidget);
    // Without a line between the scenes there is no time at all.
    expect(find.text('Keine Zeit'), findsOneWidget);
    expect(find.text('FRAU KRÖGER'), findsOneWidget);
    await tester.tap(find.text('Geht nicht'));
    expect(opened, isNotEmpty);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
}

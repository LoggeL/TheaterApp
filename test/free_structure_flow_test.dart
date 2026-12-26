import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/features/script_editor/domain/free/free_text.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/state/scene_structure.dart';
import 'package:theater_app/features/script_editor/ui/free/structure_consent.dart';
import 'package:theater_app/features/script_editor/ui/free/structure_flow.dart';
import 'package:theater_app/features/script_editor/ui/free/structure_status.dart';

import 'app_controller_test.dart' show signIn;
import 'free_structure_fixture.dart';
import 'page_quality.dart';
import 'probentag_fixture.dart' show brokenWords;
import 'scene_structure_test.dart' show FreeEditor, StructureServer;
import 'story_fixture.dart';
import 'story_sharing_fixture.dart';

/// From the free text of a scene to its lines: who is asked, and when.
void main() {
  setUpAll(loadStoryFonts);

  final desktop = TargetPlatformVariant.only(TargetPlatform.linux);
  final phone = TargetPlatformVariant.only(TargetPlatform.android);
  late AppController controller;
  late MemoryEditor editor;
  late FakeStructure codex;
  late SceneStructuring scenes;
  late bool here;
  late int done;

  /// The page with nothing but the head of the free scene.
  Future<void> open(
    WidgetTester tester, {
    String text = kitchenText,
    bool agreed = true,
    Size size = const Size(1440, 900),
    double scale = 1,
    Brightness brightness = Brightness.light,
    NavigatorObserver? observer,
  }) async {
    setDevice(tester, size, textScale: scale);
    controller = SharingServer().controller();
    await signIn(controller);
    if (agreed) await StructureConsent(controller.scriptBackend).give();
    editor = freeEditor(text: text);
    codex = FakeStructure(controller, editor);
    here = true;
    done = 0;
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: StageTheme.build(brightness),
        navigatorObservers: [?observer],
        home: Builder(
          builder: (context) {
            scenes = SceneStructuring(
              context,
              editor,
              controller: controller,
              runs: codex,
              isHere: () => here,
              onDone: () => done++,
            );
            return Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    ListenableBuilder(
                      listenable: codex,
                      builder: (_, _) =>
                          Text(codex.run('s2') == null ? 'Ruhe' : 'Lauf'),
                    ),
                    scenes.statusOf('s2'),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> close(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    scenes.dispose();
    editor.dispose();
    controller.dispose();
  }

  final preview = find.text('So wird die Szene gegliedert');
  final question = find.text('Szene gliedern lassen?');
  Finder key(String key) => find.byKey(ValueKey('structure-$key'));

  /// The spinner of a run never comes to rest.
  Future<void> settle(WidgetTester tester) => settlePage(tester);
  Future<void> start(WidgetTester tester) async {
    scenes.start('s2');
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await settle(tester);
  }

  testWidgets('what the device is sure about does not leave it', (
    tester,
  ) async {
    await open(
      tester,
      text: 'CLARA: Wer da?\n\n(Es klopft.)\n\nBENNO: Der Hund.',
      agreed: false,
    );
    await start(tester);
    expect(question, findsNothing);
    expect(preview, findsOneWidget);
    expect(find.text('3 Zeilen, 2 Rollen'), findsOneWidget);
    expect(codex.sent, isEmpty);
    await tap(tester, 'Übernehmen');
    expect(done, 1);
    await close(tester);
  }, variant: desktop);

  testWidgets(
    'what is said about a run takes the same room to its end',
    (tester) async {
      await open(tester);
      here = false;
      await start(tester);
      final status = find.byType(StructureStatus);
      final height = tester.getSize(status).height;
      final middle = tester.getCenter(find.text('Wird gegliedert')).dy;
      codex.finish('s2', kitchenPlan);
      await settle(tester);
      expect(preview, findsNothing);
      expect(tester.getSize(status).height, height);
      expect(tester.getCenter(find.text('Fertig gegliedert')).dy, middle);
      await close(tester);
    },
    variant: TargetPlatformVariant.all(),
  );

  testWidgets('asks before the first text goes out, and only then', (
    tester,
  ) async {
    await open(tester, agreed: false);
    await start(tester);
    expect(
      find.text(
        'Zum Gliedern geht der Text dieser Szene an OpenAI (Codex). '
        'Kein Wort wird geändert.',
      ),
      findsOneWidget,
    );
    expect(codex.sent, isEmpty);

    // Neither is anything sent when one backs out, nor is that an answer.
    await tap(tester, 'Abbrechen');
    expect(question, findsNothing);
    expect(preview, findsNothing);
    expect(codex.sent, isEmpty);
    await start(tester);
    expect(question, findsOneWidget);

    await tap(tester, 'Einverstanden');
    expect(codex.sent, [kitchenText]);
    expect(find.text('Wird gegliedert'), findsOneWidget);
    codex.finish('s2', kitchenPlan);
    await settle(tester);
    expect(preview, findsOneWidget);
    await tap(tester, 'Weiter frei schreiben');

    // Also when the editor is opened again.
    expect(await StructureConsent(controller.scriptBackend).isGiven, isTrue);
    await start(tester);
    expect(question, findsNothing);
    expect(codex.sent, hasLength(2));
    await close(tester);
  }, variant: desktop);

  testWidgets('without consent one puts it right oneself', (tester) async {
    await open(tester, agreed: false);
    await start(tester);
    await tap(tester, 'Selbst zuordnen');
    expect(preview, findsOneWidget);
    expect(key('note'), findsOneWidget);
    expect(codex.sent, isEmpty);
    expect(await StructureConsent(controller.scriptBackend).isGiven, isFalse);
    await close(tester);
  }, variant: phone);

  testWidgets('without Codex the device shows what it knows', (tester) async {
    await open(tester, agreed: false);
    codex.available = false;
    await start(tester);
    // No question for something that cannot happen.
    expect(question, findsNothing);
    expect(find.textContaining('Codex hilft gerade nicht.'), findsOneWidget);
    await tap(tester, 'Weiter frei schreiben');

    // Who may not use it hears nothing of it.
    codex.allowed = false;
    await start(tester);
    expect(preview, findsOneWidget);
    expect(find.textContaining('Codex'), findsNothing);
    expect(codex.sent, isEmpty);
    await close(tester);
  }, variant: desktop);

  testWidgets('Codex goes while one waits for it', (tester) async {
    await open(tester);
    await start(tester);
    codex.fail('s2', StructureFailure.unavailable);
    await settle(tester);
    expect(preview, findsOneWidget);
    expect(find.textContaining('Codex hilft gerade nicht.'), findsOneWidget);
    expect(editor.draft('s2').value, kitchenText);
    await close(tester);
  }, variant: desktop);

  testWidgets('says that a long scene takes a while', (tester) async {
    await open(tester);
    await start(tester);
    expect(find.text('Wird gegliedert'), findsOneWidget);
    await tester.pump(const Duration(seconds: 30));
    await tester.pump();
    expect(find.textContaining('dauern ein paar Minuten'), findsOneWidget);
    expect(find.text('Abbrechen'), findsOneWidget);
    // The next one begins anew.
    await tap(tester, 'Abbrechen');
    await start(tester);
    expect(find.text('Wird gegliedert'), findsOneWidget);
    await close(tester);
  }, variant: desktop);

  testWidgets('can be called off', (tester) async {
    await open(tester);
    await start(tester);
    // Once more does not send it twice.
    await start(tester);
    expect(codex.sent, hasLength(1));
    await tap(tester, 'Abbrechen');
    expect(codex.cancelled, ['s2']);
    expect(find.text('Ruhe'), findsOneWidget);
    expect(preview, findsNothing);
    expect(editor.draft('s2').value, kitchenText);
    await close(tester);
  }, variant: desktop);

  testWidgets('called off and begun again, it is shown once', (tester) async {
    await open(tester);
    final server = Completer<void>();
    codex.taken = server.future;
    await start(tester);
    await tap(tester, 'Abbrechen');
    await start(tester);
    server.complete();
    await settle(tester);
    codex.finish('s2', kitchenPlan);
    await settle(tester);
    expect(preview, findsOneWidget);
    await tap(tester, 'Weiter frei schreiben');
    expect(preview, findsNothing);
    await close(tester);
  }, variant: desktop);

  testWidgets('takes nothing over once the text has changed', (tester) async {
    await open(tester);
    await start(tester);
    const longer = '$kitchenText\n\nANNA: Oder doch nicht.';
    editor.updateScene('s2', draft: longer);
    codex.finish('s2', kitchenPlan);
    await settle(tester);
    expect(preview, findsNothing);
    expect(find.text('Der Text hat sich seitdem geändert.'), findsOneWidget);
    expect(find.text('Ansehen'), findsNothing);
    expect(editor.draft('s2').value, longer);
    await tap(tester, 'Noch einmal gliedern');
    expect(codex.sent, [kitchenText, longer]);
    await close(tester);
  }, variant: desktop);

  testWidgets('changes while the preview is open, it starts again', (
    tester,
  ) async {
    await open(tester);
    await start(tester);
    codex.finish('s2', kitchenPlan);
    await settle(tester);
    const longer = '$kitchenText\n\nANNA: Oder doch nicht.';
    editor.updateScene('s2', draft: longer);
    await settle(tester);
    expect(key('take'), findsNothing);
    await tester.tap(key('again'));
    await settle(tester);
    expect(preview, findsNothing);
    expect(codex.sent, [kitchenText, longer]);
    expect(editor.draft('s2').value, longer);
    expect(done, 0);
    await close(tester);
  }, variant: desktop);

  for (final (name, available) in [('Codex', true), ('the device', false)]) {
    testWidgets('$name: written while it is taken over, no word is lost', (
      tester,
    ) async {
      const longer = '$kitchenText\n\nANNA: Oder doch nicht.';
      // Another device, after the button was pressed and before the lines are
      // there: the preview cannot see that any more.
      final late = _OnPop(() => editor.updateScene('s2', draft: longer));
      await open(tester, observer: late);
      codex.available = available;
      await start(tester);
      if (available) {
        codex.finish('s2', kitchenPlan);
        await settle(tester);
      }
      final before = [for (final b in editor.source.blocks) b.text];
      late.armed = true;
      await tap(tester, 'Übernehmen');
      expect(late.armed, isFalse, reason: 'it was written in between');
      expect(done, 0);
      expect(editor.draft('s2').value, longer);
      expect([for (final b in editor.source.blocks) b.text], before);
      if (available) {
        // Nothing is sent without being asked.
        expect(codex.sent, [kitchenText]);
        expect(preview, findsNothing);
        expect(find.text('Noch einmal gliedern'), findsOneWidget);
      } else {
        expect(find.text('Oder doch nicht.', skipOffstage: false), findsAny);
      }
      await close(tester);
    }, variant: desktop);
  }

  testWidgets(
    'by hand: a preview left open does not take an old text over',
    (tester) async {
      await open(tester);
      codex.available = false;
      await start(tester);
      const longer = '$kitchenText\n\nANNA: Oder doch nicht.';
      editor.updateScene('s2', draft: longer);
      await settle(tester);
      expect(key('take'), findsNothing);
      expect(key('outdated'), findsOneWidget);
      await tester.tap(key('again'));
      await settle(tester);
      // Now with what was added.
      expect(key('outdated'), findsNothing);
      await tap(tester, 'Übernehmen');
      expect(done, 1);
      expect(editor.draft('s2').value, '');
      expect(
        editor.source.blocks.where((b) => b.sceneId == 's2').last.text,
        'Oder doch nicht.',
      );
      await close(tester);
    },
    variant: desktop,
  );

  for (final (name, busy) in <(String, void Function())>[
    ('writes elsewhere', () => editor.updateBlock('b3', text: 'Noch zwei.')),
    ('is on another page', () => here = false),
  ]) {
    testWidgets('does not burst in on somebody who $name', (tester) async {
      await open(tester);
      await start(tester);
      busy();
      codex.finish('s2', kitchenPlan);
      await settle(tester);
      expect(preview, findsNothing);
      expect(find.text('Fertig gegliedert'), findsOneWidget);
      await tap(tester, 'Ansehen');
      expect(preview, findsOneWidget);
      expect(codex.sent, hasLength(1));

      // Closed by the way it is still there.
      await tester.tap(find.byTooltip('Schließen'));
      await settle(tester);
      expect(find.text('Fertig gegliedert'), findsOneWidget);
      await close(tester);
    }, variant: desktop);
  }

  testWidgets('the lines come and the free text goes in one step', (
    tester,
  ) async {
    await open(tester);
    await start(tester);
    codex.finish('s2', kitchenPlan);
    await settle(tester);
    await tap(tester, 'Übernehmen');
    expect(done, 1);
    expect(find.text('Ruhe'), findsOneWidget);
    expect(editor.draft('s2').value, '');
    List<(BlockKind, String)> lines() => [
      for (final block in editor.source.blocks)
        if (block.sceneId == 's2' && isOnPage(block)) (block.kind, block.text),
    ];
    expect(lines(), [
      for (final line in kitchenPlan.lines) (line.kind, line.text),
    ]);
    expect(
      editor.source.roles.map((role) => role.name),
      containsAll(['TANTE LOTTE', 'BENNI']),
    );
    editor.undo();
    expect(editor.draft('s2').value, kitchenText);
    expect(lines(), hasLength(3));
    await close(tester);
  }, variant: desktop);

  for (final (reason, says, again, byHand) in [
    (StructureFailure.words, 'ein Wort wäre anders geworden', true, true),
    (StructureFailure.timeout, 'Teile die Szene in zwei', true, true),
    (StructureFailure.offline, 'fehlt gerade die Verbindung', true, true),
    (StructureFailure.tooLong, 'Teile sie in zwei', false, true),
    (StructureFailure.busy, 'eine andere Szene', true, false),
    (StructureFailure.limit, 'Morgen geht es wieder', false, true),
    (StructureFailure.failed, 'nicht geklappt', true, true),
  ]) {
    testWidgets('${reason.name}: says what is and what one can do', (
      tester,
    ) async {
      await open(tester);
      await start(tester);
      codex.fail('s2', reason);
      await settle(tester);
      expect(preview, findsNothing);
      expect(find.textContaining(says), findsOneWidget);
      expect(
        find.text('Noch einmal gliedern'),
        again ? findsOneWidget : findsNothing,
      );
      expect(editor.draft('s2').value, kitchenText);
      if (byHand) {
        await tap(tester, 'Selbst zuordnen');
        expect(preview, findsOneWidget);
        expect(codex.sent, hasLength(1));
        await tap(tester, 'Weiter frei schreiben');
      } else {
        await tester.tap(find.byTooltip('Ausblenden'));
        await settle(tester);
      }
      expect(find.text('Ruhe'), findsOneWidget);
      expect(editor.draft('s2').value, kitchenText);
      await close(tester);
    }, variant: desktop);
  }

  testWidgets('an empty page is nothing to put in order', (tester) async {
    await open(tester, text: ' \n ', agreed: false);
    await start(tester);
    expect(question, findsNothing);
    expect(preview, findsNothing);
    await close(tester);
  }, variant: desktop);

  testWidgets('without an account the device does what it can', (tester) async {
    await open(tester);
    final demo = SceneStructuring(scenes.page, editor);
    demo.start('s2');
    await settle(tester);
    expect(preview, findsOneWidget);
    expect(codex.sent, isEmpty);
    demo.dispose();
    await close(tester);
  }, variant: desktop);

  group('With the real run and a server', () {
    late StructureServer server;
    const text = 'Es dämmert. Komm rein! Gleich, sagt sie nicht.\nDOC: Hallo.';
    final lines = [
      {'kind': 'direction', 'role': null, 'text': 'Es dämmert.'},
      {'kind': 'dialogue', 'role': 'BENNO', 'text': 'Komm rein!'},
      {'kind': 'direction', 'role': '', 'text': 'Gleich, sagt sie nicht.'},
      {'kind': 'dialogue', 'role': 'DOC', 'text': 'Hallo.'},
    ];

    Future<void> openReal(WidgetTester tester) async {
      setDevice(tester, const Size(1440, 900));
      server = StructureServer();
      controller = server.controller(store: MemoryLocalStore());
      await signIn(controller);
      editor = FreeEditor()..updateScene('s2', draft: text);
      await tester.pumpWidget(
        stageApp(
          Builder(
            builder: (context) {
              scenes = SceneStructuring(
                context,
                editor,
                controller: controller,
              );
              return Scaffold(body: scenes.statusOf('s2'));
            },
          ),
        ),
      );
      await start(tester);
      await tap(tester, 'Einverstanden');
    }

    testWidgets('puts the scene in order', (tester) async {
      await openReal(tester);
      expect(server.sent.single, {'sceneId': 's2', 'text': text});
      expect(find.text('Wird gegliedert'), findsOneWidget);
      server.finish(lines);
      await tester.pump(const Duration(seconds: 3));
      await settle(tester);
      expect(preview, findsOneWidget);
      await tap(tester, 'Übernehmen');
      expect(find.byType(TextButton), findsNothing);
      expect(editor.draft('s2').value, '');
      expect(
        [
          for (final block in editor.source.blocks)
            if (block.sceneId == 's2' && isOnPage(block)) block.text,
        ],
        ['Es dämmert.', 'Komm rein!', 'Gleich, sagt sie nicht.', 'Hallo.'],
      );
      await close(tester);
    }, variant: desktop);

    testWidgets('a changed word is no result', (tester) async {
      await openReal(tester);
      server.finish([
        ...lines.take(3),
        {'kind': 'dialogue', 'role': 'DOC', 'text': 'Guten Tag.'},
      ]);
      await tester.pump(const Duration(seconds: 3));
      await settle(tester);
      expect(preview, findsNothing);
      expect(
        find.textContaining('ein Wort wäre anders geworden'),
        findsOneWidget,
      );
      expect(editor.draft('s2').value, text);
      await close(tester);
    }, variant: desktop);

    testWidgets('calling it off tells the server', (tester) async {
      await openReal(tester);
      await tap(tester, 'Abbrechen');
      expect(server.dropped, hasLength(1));
      expect(find.byType(TextButton), findsNothing);
      await close(tester);
    }, variant: desktop);
  });

  for (final brightness in Brightness.values) {
    for (final (name, size, scale) in [
      ('phone', const Size(390, 844), 1.0),
      ('large text', const Size(320, 700), 2.0),
    ]) {
      testWidgets(
        '$name, ${brightness.name}: question and news are readable',
        (tester) async {
          await open(
            tester,
            agreed: false,
            size: size,
            scale: scale,
            brightness: brightness,
          );
          Future<void> check(String what) async {
            expect(await pageProblems(tester), isEmpty, reason: what);
            expect(brokenWords(tester), isEmpty, reason: what);
          }

          await start(tester);
          await check('question');
          await tester.ensureVisible(find.text('Einverstanden'));
          await tap(tester, 'Einverstanden');
          await check('running');
          await tester.pump(const Duration(seconds: 30));
          await check('running for long');
          for (final reason in StructureFailure.values) {
            if (reason == StructureFailure.unavailable) continue;
            codex.fail('s2', reason);
            await settle(tester);
            await check(reason.name);
          }
          await close(tester);
        },
        variant: phone,
      );
    }
  }
}

/// Does something the moment a page is left, before anybody hears of it.
class _OnPop extends NavigatorObserver {
  _OnPop(this.run);
  final VoidCallback run;
  bool armed = false;

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (!armed) return;
    armed = false;
    run();
  }
}

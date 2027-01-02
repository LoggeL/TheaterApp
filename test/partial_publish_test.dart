import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/data/api_client.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/state/scene_sharing.dart';
import 'package:theater_app/features/script_editor/state/story_ai.dart';
import 'package:theater_app/features/script_editor/ui/dialogs/edition_screen.dart';
import 'package:theater_app/features/script_editor/ui/story/sharing/share_scenes_page.dart';
import 'package:theater_app/features/script_editor/ui/workspace/editor_workspace.dart';
import 'package:theater_app/features/script_editor/ui/workspace/share_button.dart';
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show signIn;
import 'page_quality.dart';
import 'script_editor_session_fixture.dart' as sess;
import 'story_ai_state_test.dart' show AiMemoryEditor, StoryAiServer;
import 'story_fixture.dart';
import 'story_sharing_fixture.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('de');
    await loadStoryFonts();
  });

  group('ScriptEditorSession partial publish', () {
    testWidgets(
      'posts to /publishscenes, scopes missing_role, keeps hasUnpublished and promotes when complete',
      (tester) async {
        final server = sess.ScriptServer(sess.teaPlay(), draft: true);
        final device = sess.Device(server, 'Sam');
        final session = await tester.open(device);

        // Add a dialogue line without speaker in s2 (unpublished scene).
        final unnamed = session.insertBlock(
          sceneId: 's2',
          kind: BlockKind.dialogue,
          text: 'Wer spricht hier?',
        );
        await tester.during(session.flush());

        // Full publish is rejected because of s2's missing speaker.
        final fullError = await tester.failure(session.publish(note: 'Alles'));
        expect(fullError, isA<ApiException>());
        expect((fullError! as ApiException).code, 'missing_role');

        // Partial publish of only s1 succeeds and ignores s2's missing speaker.
        final ed1 = await tester.during(
          session.publish(note: 'Szene 1 vorab', sceneIds: ['s1']),
        );
        expect(ed1.edition, 1);
        expect(ed1.partial, isTrue);
        expect(ed1.sceneIds, ['s1']);
        expect(session.isDraft, isFalse);
        expect(session.isPartiallyPublished, isTrue);
        expect(session.publishedEdition, 1);
        expect(session.publishedSceneIds, ['s1']);
        expect(session.hasUnpublished, isTrue);
        expect(
          device.requests.last.path,
          endsWith('/script/publishscenes'),
        );
        expect(device.requests.last.body!['sceneIds'], ['s1']);

        // Checking unpublishedChanges must never clear hasUnpublished on a partial edition.
        final diff = await tester.during(session.unpublishedChanges());
        expect(diff.isEmpty, isFalse);
        expect(session.hasUnpublished, isTrue);

        // editions() parses partial and sceneIds.
        final list1 = await tester.during(session.editions());
        expect(list1.single.partial, isTrue);
        expect(list1.single.sceneIds, ['s1']);

        // Restart offline: partial metadata survives in local storage.
        await tester.close(session);
        final restarted = device.restarted()..trouble = sess.Trouble.offline;
        final session2 = await tester.open(restarted);
        expect(session2.isDraft, isFalse);
        expect(session2.isPartiallyPublished, isTrue);
        expect(session2.publishedEdition, 1);
        expect(session2.publishedSceneIds, ['s1']);
        expect(session2.hasUnpublished, isTrue);

        // Reconnect, fix s2 speaker, and publish remaining scenes s2 + s3.
        restarted.trouble = sess.Trouble.none;
        session2.updateBlock(unnamed, roles: ['gast']);
        await tester.during(session2.flush());
        final ed2 = await tester.during(
          session2.publish(note: 'Rest', sceneIds: ['s2', 's3']),
        );
        // Server mixes s1 (unchanged) + s2 + s3 and auto-promotes to full.
        expect(ed2.edition, 2);
        expect(ed2.partial, isFalse);
        expect(ed2.sceneIds, isNull);
        expect(session2.isPartiallyPublished, isFalse);
        expect(session2.publishedEdition, 2);
        expect(session2.publishedSceneIds, isNull);
        expect(session2.hasUnpublished, isFalse);

        final list2 = await tester.during(session2.editions());
        expect(list2.first.edition, 2);
        expect(list2.first.partial, isFalse);
        expect(list2.last.edition, 1);
        expect(list2.last.partial, isTrue);

        await tester.close(session2);
      },
    );

    testWidgets(
      'partial -> full flip on identical content clears partial state without redundant edition',
      (tester) async {
        final server = sess.ScriptServer(sess.teaPlay(), draft: true);
        final device = sess.Device(server, 'Sam');
        final session = await tester.open(device);

        final ed1 = await tester.during(
          session.publish(note: 'Nur 1', sceneIds: ['s1']),
        );
        expect(ed1.edition, 1);
        expect(session.isPartiallyPublished, isTrue);

        // Remove unpublished scenes s2, s3 and unused role gast so working copy equals edition 1.
        session.deleteScene('s2');
        session.deleteScene('s3');
        session.deleteRole('gast');
        await tester.during(session.flush());
        // unpublishedChanges must NOT silently mark it non-partial.
        final emptyDiff = await tester.during(session.unpublishedChanges());
        expect(emptyDiff.isEmpty, isTrue);
        expect(session.isPartiallyPublished, isTrue);
        expect(session.hasUnpublished, isTrue);

        // Full publish flips edition 1 from partial to full without creating edition 2.
        final flipped = await tester.during(session.publish(note: 'Vollständig'));
        expect(flipped.edition, 1);
        expect(flipped.partial, isFalse);
        expect(session.publishedEdition, 1);
        expect(session.isPartiallyPublished, isFalse);
        expect(session.hasUnpublished, isFalse);

        await tester.close(session);
      },
    );
  });

  group('Partial publish UI', () {
    const wide = Size(1440, 900);
    late SharingServer server;
    late AppController controller;
    late ReviewedEditor editor;

    Future<void> open(
      WidgetTester tester, {
      Size size = wide,
      double scale = 1,
      Brightness brightness = Brightness.light,
      ScriptSource? source,
      void Function(ReviewedEditor editor)? prepare,
    }) async {
      setDevice(tester, size, textScale: scale);
      server = SharingServer(partialPublish: true)..reviewers.add(5);
      controller = server.controller();
      await signIn(controller);
      editor = ReviewedEditor(source: source);
      prepare?.call(editor);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        stageApp(
          Navigator(
            key: navigator,
            onGenerateRoute: (_) =>
                MaterialPageRoute<void>(builder: (_) => const Scaffold()),
          ),
          brightness: brightness,
        ),
      );
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => EditorWorkspace(
            editor: editor,
            title: 'Am See',
            controller: controller,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> close(WidgetTester tester) async {
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 6));
      editor.dispose();
      controller.dispose();
    }

    Finder key(String k) => find.byKey(ValueKey(k));
    final shareButton = find.byType(ShareButton);
    final publishItem = find.text('Veröffentlichen …');
    final publishConfirm = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.widgetWithText(FilledButton, 'Veröffentlichen'),
    );

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    testWidgets(
      'first publish starts unchecked, publishes subset, updates TopBar, ShareButton and HistoryPanel',
      (tester) async {
        await open(tester);

        await tap(tester, shareButton);
        expect(publishItem, findsOneWidget);
        expect(find.text('Ganzes Stück veröffentlichen …'), findsNothing);
        expect(
          find.textContaining('Text lernen und Besetzung'),
          findsOneWidget,
        );

        await tap(tester, publishItem);
        expect(find.text('Zum ersten Mal veröffentlichen?'), findsOneWidget);
        expect(key('publish-scenes-all'), findsOneWidget);
        // Nothing pre-checked on first publish.
        expect(tester.widget<SheetRow>(key('publish-scene-s1')).checked, isFalse);
        expect(tester.widget<SheetRow>(key('publish-scene-s2')).checked, isFalse);
        expect(tester.widget<SheetRow>(key('publish-scene-s3')).checked, isFalse);
        expect(tester.widget<FilledButton>(publishConfirm).onPressed, isNull);

        // Select scene 1 only.
        await tap(tester, key('publish-scene-s1'));
        expect(
          find.textContaining('1 Szene als Drehbuch'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Die übrigen 2 Szenen bleiben'),
          findsOneWidget,
        );
        expect(
          tester.widget<FilledButton>(publishConfirm).onPressed,
          isNotNull,
        );

        await tap(tester, publishConfirm);
        expect(find.text('Ausgabe 1 ist veröffentlicht'), findsOneWidget);
        expect(editor.lastPublishedSceneIds, ['s1']);
        expect(editor.isPartiallyPublished, isTrue);
        expect(find.textContaining('1/3 veröffentlicht'), findsOneWidget);

        // ShareButton menu reflects partial status.
        await tap(tester, shareButton);
        expect(
          find.textContaining('1 von 3 Szenen veröffentlicht.'),
          findsOneWidget,
        );
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        // HistoryPanel shows partial status and partial edition restore copy.
        await tap(tester, find.text('Verlauf'));
        expect(
          find.text(
            'Veröffentlicht sind 1 von 3 Szenen. Die übrigen Szenen siehst nur du.',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('1 Szene · Teilausgabe'), findsOneWidget);

        // Open edition 1 in EditionScreen and check partial restore notice.
        await tap(tester, find.text('Ausgabe 1'));
        expect(find.byType(EditionScreen), findsOneWidget);
        expect(find.textContaining('Teilausgabe'), findsOneWidget);
        await tap(tester, find.text('In die Arbeitsfassung holen'));
        expect(
          find.textContaining('Unveröffentlichte Szenen, Ablage und Notizen'),
          findsOneWidget,
        );
        await tap(tester, find.text('Abbrechen'));
        await tap(tester, find.byTooltip('Back'));

        await close(tester);
      },
    );

    testWidgets(
      'missing speaker or free text in unselected scenes does not block partial publish',
      (tester) async {
        await open(
          tester,
          prepare: (editor) {
            final lineInS2 = editor.source.blocks.firstWhere(
              (b) => b.sceneId == 's2' && b.kind == BlockKind.dialogue,
            );
            editor.updateBlock(lineInS2.id, roles: const []);
            editor.updateScene('s3', draft: 'Ein neuer Entwurf am Bahnhof.');
          },
        );

        await tap(tester, shareButton);
        await tap(tester, publishItem);

        // s3 is shown as free scene with Zur Szene, not a checkbox.
        expect(
          find.text('Frei geschrieben · Erst gliedern'),
          findsOneWidget,
        );
        expect(find.text('Zur Szene'), findsOneWidget);

        // Selecting s1 succeeds without missing-role warning.
        await tap(tester, key('publish-scene-s1'));
        expect(find.textContaining('fehlt die Rolle'), findsNothing);
        expect(
          tester.widget<FilledButton>(publishConfirm).onPressed,
          isNotNull,
        );

        // Selecting s2 shows the missing-role blocker and disables publish.
        await tap(tester, key('publish-scene-s2'));
        expect(find.text('Bei einer Zeile fehlt die Rolle.'), findsOneWidget);
        expect(tester.widget<FilledButton>(publishConfirm).onPressed, isNull);

        // Unselecting s2 clears the blocker and allows publishing s1.
        await tap(tester, key('publish-scene-s2'));
        expect(find.textContaining('fehlt die Rolle'), findsNothing);
        await tap(tester, publishConfirm);
        expect(editor.lastPublishedSceneIds, ['s1']);
        expect(editor.isPartiallyPublished, isTrue);

        await close(tester);
      },
    );

    testWidgets(
      'subsequent publish pre-checks only changed clean published scenes and updates diff live',
      (tester) async {
        await open(tester);
        await editor.publish(note: 'Vorab 1+2', sceneIds: ['s1', 's2']);
        // Edit s1 cleanly, break s2 with missing speaker, keep s3 unpublished.
        final s1Line = editor.source.blocks.firstWhere(
          (b) => b.sceneId == 's1' && b.kind == BlockKind.dialogue,
        );
        final s2Line = editor.source.blocks.firstWhere(
          (b) => b.sceneId == 's2' && b.kind == BlockKind.dialogue,
        );
        editor.updateBlock(s1Line.id, text: 'Noch ein letzter Stein.');
        editor.updateBlock(s2Line.id, roles: const []);
        await tester.pumpAndSettle();

        await tap(tester, shareButton);
        await tap(tester, publishItem);

        // s1 is pre-checked (changed & clean); s2 is NOT (missing role); s3 is NOT (unpublished).
        expect(tester.widget<SheetRow>(key('publish-scene-s1')).checked, isTrue);
        expect(tester.widget<SheetRow>(key('publish-scene-s2')).checked, isFalse);
        expect(tester.widget<SheetRow>(key('publish-scene-s3')).checked, isFalse);
        expect(
          find.text('Bleibt wie veröffentlicht · Rolle fehlt'),
          findsOneWidget,
        );
        expect(
          tester.widget<FilledButton>(publishConfirm).onPressed,
          isNotNull,
        );

        // Live diff reacts when checking s3 too.
        expect(find.textContaining('1 Szene geändert'), findsNothing);
        await tap(tester, key('publish-scene-s3'));
        expect(find.textContaining('1 Szene geändert'), findsOneWidget);

        // Unchecking both disables publish.
        await tap(tester, key('publish-scene-s1'));
        await tap(tester, key('publish-scene-s3'));
        expect(tester.widget<FilledButton>(publishConfirm).onPressed, isNull);

        // Re-check s1 and publish: only s1 is sent, s2 stays as published.
        await tap(tester, key('publish-scene-s1'));
        await tap(tester, publishConfirm);
        expect(editor.lastPublishedSceneIds, ['s1']);
        expect(editor.publishedEdition, 2);

        await close(tester);
      },
    );

    testWidgets(
      'parking a previously published scene shows a clear removal notice',
      (tester) async {
        await open(tester);
        await editor.publish(note: 'Vorab 1+2', sceneIds: ['s1', 's2']);
        editor.parkScene('s1');
        await tester.pumpAndSettle();

        await tap(tester, shareButton);
        await tap(tester, publishItem);
        expect(key('publish-removed-scenes'), findsOneWidget);
        expect(
          find.textContaining('entfällt mit der nächsten Ausgabe'),
          findsOneWidget,
        );
        await tap(tester, find.text('Abbrechen'));
        await close(tester);
      },
    );

    testWidgets(
      'legacy split scenes appear as one row and submit all parts together',
      (tester) async {
        final legacySource = ScriptSource(
          productionId: 'alt',
          roles: const [SourceRole(id: 'ANNA', name: 'ANNA')],
          scenes: const [
            SourceScene(id: '~0', number: '', title: ''),
            SourceScene(id: '1', number: '1', title: 'Auftakt'),
            SourceScene(id: '2', number: '2', title: 'Markt'),
            SourceScene(id: '2~2', number: '2', title: ''),
            SourceScene(id: '3', number: '3', title: 'Ende'),
          ],
          blocks: const [
            SourceBlock(
              id: 'b0',
              sceneId: '~0',
              kind: BlockKind.direction,
              text: 'Vor dem Vorhang.',
            ),
            SourceBlock(
              id: 'b1',
              sceneId: '1',
              kind: BlockKind.dialogue,
              roles: ['ANNA'],
              text: 'Los geht es.',
            ),
            SourceBlock(
              id: 'b2a',
              sceneId: '2',
              kind: BlockKind.dialogue,
              roles: ['ANNA'],
              text: 'Erster Teil.',
            ),
            SourceBlock(
              id: 'b2b',
              sceneId: '2~2',
              kind: BlockKind.dialogue,
              roles: ['ANNA'],
              text: 'Zweiter Teil.',
            ),
            SourceBlock(
              id: 'b3',
              sceneId: '3',
              kind: BlockKind.dialogue,
              roles: ['ANNA'],
              text: 'Vorbei.',
            ),
          ],
        );
        await open(tester, source: legacySource);
        await tap(tester, shareButton);
        await tap(tester, publishItem);

        // ~0 is hidden; 2 and 2~2 are collapsed into one row.
        expect(key('publish-scene-~0'), findsNothing);
        expect(key('publish-scene-2~2'), findsNothing);
        expect(key('publish-scene-1'), findsOneWidget);
        expect(key('publish-scene-2'), findsOneWidget);
        expect(key('publish-scene-3'), findsOneWidget);

        await tap(tester, key('publish-scene-2'));
        await tap(tester, publishConfirm);
        expect(editor.lastPublishedSceneIds, ['2', '2~2']);

        await close(tester);
      },
    );

    for (final (size, scale, brightness, platform) in [
      (wide, 1.0, Brightness.light, TargetPlatform.linux),
      (wide, 1.0, Brightness.dark, TargetPlatform.linux),
      (const Size(390, 844), 1.0, Brightness.light, TargetPlatform.android),
      (const Size(390, 844), 1.0, Brightness.dark, TargetPlatform.android),
      (const Size(320, 640), 2.0, Brightness.light, TargetPlatform.android),
    ]) {
      testWidgets(
        'PublishDialog fits ${size.width.round()} at $scale in ${brightness.name}',
        (tester) async {
          await open(
            tester,
            size: size,
            scale: scale,
            brightness: brightness,
          );
          await tap(tester, shareButton);
          await tap(tester, publishItem);
          await tester.scrollUntilVisible(
            key('publish-scene-s1'),
            150,
            scrollable: find.descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(Scrollable),
            ),
          );
          await tap(tester, key('publish-scene-s1'));
          if (scale == 1) {
            final touch = platform == TargetPlatform.android;
            expect(await pageProblems(tester, targets: touch), isEmpty);
          }
          await close(tester);
        },
        variant: TargetPlatformVariant.only(platform),
      );
    }
  });

  group('ShareScenesPage & SceneSharing with partial editions', () {
    testWidgets(
      'ShareScenesPage distinguishes published vs unpublished scenes on partial editions (B8)',
      (tester) async {
        setDevice(tester, const Size(420, 1400));
        final server = SharingServer(partialPublish: true)
          ..reviewers.add(3)
          ..show('s1', 'review', at: null, changed: false, published: true)
          ..show('s3', 'review', at: null, changed: false, published: false);
        final controller = server.controller();
        await signIn(controller);
        final editor = ReviewedEditor();
        await editor.publish(note: 'Nur 1', sceneIds: ['s1']);
        final sharing = SceneSharing(controller, editor);

        await tester.pumpWidget(
          stageApp(
            Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showSharing(
                    context,
                    controller,
                    sharing: sharing,
                    title: 'Am See',
                  ),
                  child: const Text('Öffnen'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Öffnen'));
        await tester.pumpAndSettle();

        // s1 is published -> "Wie veröffentlicht"; s3 is NOT -> "Noch kein Stand freigegeben".
        expect(find.text('Wie veröffentlicht'), findsOneWidget);
        expect(find.text('Noch kein Stand freigegeben'), findsOneWidget);
        expect(
          find.text('Eine freigegebene Szene hat noch keinen Stand.'),
          findsOneWidget,
        );
        expect(
          find.textContaining('liest man gerade wie veröffentlicht'),
          findsNothing,
        );

        // Selecting unpublished s3 with at == null under its existing reader group
        // enables "Neuen Stand freigeben" and releases its stand.
        await tester.tap(find.byKey(const ValueKey('share-scene-s3')));
        await tester.pumpAndSettle();
        final saveButton = find.byKey(const ValueKey('share-save'));
        expect(tester.widget<FilledButton>(saveButton).onPressed, isNotNull);
        expect(find.text('Neuen Stand freigeben'), findsOneWidget);

        // Switching to "Nur du" says only author sees it.
        await tester.tap(find.byKey(const ValueKey('share-to-author')));
        await tester.pumpAndSettle();
        expect(
          tester.widget<WholeText>(find.byKey(const ValueKey('share-effect'))).text,
          'Dann siehst nur noch du sie.',
        );

        // Adding published s1 -> mixed explanation.
        await tester.tap(find.byKey(const ValueKey('share-scene-s1')));
        await tester.pumpAndSettle();
        expect(
          tester.widget<WholeText>(find.byKey(const ValueKey('share-effect'))).text,
          contains('Veröffentlichte Szenen lesen alle'),
        );

        // Selecting only published s1 -> published edition explanation.
        await tester.tap(find.byKey(const ValueKey('share-scene-s3')));
        await tester.pumpAndSettle();
        expect(
          tester.widget<WholeText>(find.byKey(const ValueKey('share-effect'))).text,
          'Alle lesen dann nur die veröffentlichte Ausgabe.',
        );

        // Actually release a stand for s3 under its existing Reviewer group.
        await tester.tap(find.byKey(const ValueKey('share-scene-s1')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('share-scene-s3')));
        await tester.pumpAndSettle();
        await tester.tap(saveButton);
        await tester.pumpAndSettle();
        expect(server.changes.last['release'], ['s3']);
        expect(server.shown['s3']!['at'], isNotNull);

        await tester.pumpWidget(const SizedBox());
        sharing.dispose();
        editor.dispose();
        controller.dispose();
      },
    );

    testWidgets(
      'SceneSharing refreshes shares after a partial publish even though hasUnpublished stays true',
      (tester) async {
        final server = SharingServer(partialPublish: true)
          ..reviewers.add(3)
          ..show('s1', 'review', at: SharingServer.now, changed: false, published: false);
        final controller = server.controller();
        await signIn(controller);
        final editor = ReviewedEditor();
        final sharing = SceneSharing(controller, editor);
        await tester.pump(const Duration(milliseconds: 50));
        expect(sharing.shares?.scenes['s1']?.published, isFalse);

        // Simulate server state after s1 is published partially.
        server.show('s1', 'review', at: null, changed: false, published: true);
        await editor.publish(note: 'Nur 1', sceneIds: ['s1']);
        expect(editor.hasUnpublished, isTrue);
        await tester.pump(const Duration(milliseconds: 50));
        expect(sharing.shares?.scenes['s1']?.published, isTrue);

        sharing.dispose();
        editor.dispose();
        controller.dispose();
      },
    );
  });

  group('Partial publish + Story AI coexistence', () {
    for (final (size, scale, brightness, platform, expectTopAi, wordedShare)
        in [
      (const Size(1440, 900), 1.0, Brightness.light, TargetPlatform.linux, true, true),
      (const Size(700, 900), 1.0, Brightness.dark, TargetPlatform.android, true, true),
      (const Size(390, 844), 1.0, Brightness.light, TargetPlatform.android, false, true),
      (const Size(360, 740), 1.0, Brightness.dark, TargetPlatform.android, false, true),
      (const Size(320, 640), 2.0, Brightness.light, TargetPlatform.android, false, false),
    ]) {
      testWidgets(
        'TopBar shows partial publish status, KI icon and Freigeben cleanly at ${size.width.round()}@${scale}x (${brightness.name})',
        (tester) async {
          setDevice(tester, size, textScale: scale);
          final server = StoryAiServer(feature: true, available: true);
          final caps = Map<String, Object?>.from(
            server.data['capabilities'] as Map,
          );
          caps['features'] = [
            ...(caps['features'] as List),
            'sceneShares',
            'scriptDraft',
            'partialPublish',
          ];
          server.data['capabilities'] = caps;
          final controller = server.controller();
          await signIn(controller);

          final editor = AiMemoryEditor(
            ReviewedEditor().source,
            isDraft: true,
            owner: true,
          );
          editor.storyAi.value = true;
          await editor.publish(note: 'Vorab', sceneIds: ['s1']);
          final ai = StoryAi(
            controller,
            editor,
            poll: const Duration(milliseconds: 10),
          );

          final navigator = GlobalKey<NavigatorState>();
          await tester.pumpWidget(
            stageApp(
              Navigator(
                key: navigator,
                onGenerateRoute: (_) =>
                    MaterialPageRoute<void>(builder: (_) => const Scaffold()),
              ),
              brightness: brightness,
            ),
          );
          navigator.currentState!.push(
            MaterialPageRoute<void>(
              builder: (_) => EditorWorkspace(
                editor: editor,
                title: 'Am See',
                controller: controller,
                storyAi: ai,
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const ValueKey('top-bar-ai')),
            expectTopAi ? findsOneWidget : findsNothing,
          );
          expect(
            wordedShare
                ? find.text('Freigeben').hitTestable()
                : find.byTooltip('Freigeben').hitTestable(),
            findsOneWidget,
          );
          if (size.width >= 700) {
            expect(find.textContaining('1/3 veröffentlicht'), findsOneWidget);
          }
          if (scale == 1) {
            final touch = platform == TargetPlatform.android;
            expect(await pageProblems(tester, targets: touch), isEmpty);
          }

          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 6));
          ai.dispose();
          editor.dispose();
          controller.dispose();
        },
        variant: TargetPlatformVariant.only(platform),
      );
    }
  });
}

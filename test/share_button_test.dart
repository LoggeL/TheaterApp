import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/features/script_editor/domain/free/free_text.dart'
    show firstWords, isOnPage;
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/ui/workspace/editor_workspace.dart';
import 'package:theater_app/features/script_editor/ui/workspace/share_button.dart';
import 'package:theater_app/features/script_editor/ui/workspace/workbench.dart';
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show signIn;
import 'page_quality.dart';
import 'probentag_fixture.dart' show brokenWords;
import 'script_editor_ui_keyboard.dart';
import 'story_fixture.dart';
import 'story_sharing_fixture.dart';

/// The one button at the top right that lets others read.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('de');
    await loadStoryFonts();
  });

  final desktop = TargetPlatformVariant.only(TargetPlatform.linux);
  final phone = TargetPlatformVariant.only(TargetPlatform.android);
  const wide = Size(1440, 900), small = Size(390, 844);
  late SharingServer server;
  late AppController controller;
  late ReviewedEditor editor;

  Future<void> open(
    WidgetTester tester, {
    Size size = wide,
    double scale = 1,
    Brightness brightness = Brightness.light,
    bool owner = true,
    bool sharing = true,
    void Function(ReviewedEditor editor)? prepare,
  }) async {
    setDevice(tester, size, textScale: scale);
    server = SharingServer(sharing: sharing)..reviewers.add(5);
    controller = server.controller();
    await signIn(controller);
    editor = ReviewedEditor(owner: owner);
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
    // As in the app, with somewhere to go back to.
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => EditorWorkspace(
          editor: editor,
          title: 'Der letzte Bus',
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

  Finder key(String key) => find.byKey(ValueKey(key));
  final share = find.byType(ShareButton);
  final scenes = find.text('Szenen freigeben …');
  final whole = find.text('Ganzes Stück veröffentlichen …');
  final publish = find.widgetWithText(FilledButton, 'Veröffentlichen');

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> ways(WidgetTester tester) => tap(tester, share);

  for (final (name, size, variant) in [
    ('a wide window', wide, desktop),
    ('a phone', small, phone),
  ]) {
    group('On $name', () {
      testWidgets(
        'one button says who reads what, before anything happens',
        (tester) async {
          await open(tester, size: size);
          expect(find.text('Freigeben').hitTestable(), findsOneWidget);
          expect(find.textContaining('Veröffentlichen'), findsNothing);
          await ways(tester);
          expect(scenes, findsOneWidget);
          expect(
            find.text(
              'Reviewer oder alle in der App lesen nur die Szenen, die du '
              'auswählst.',
            ),
            findsOneWidget,
          );
          expect(whole, findsOneWidget);
          expect(
            find.text('Alle in der App lesen danach das ganze Stück.'),
            findsOneWidget,
          );
          expect(server.changes, isEmpty);
          await close(tester);
        },
        variant: variant,
      );

      testWidgets('leads to single scenes', (tester) async {
        await open(tester, size: size);
        await ways(tester);
        await tap(tester, scenes);
        expect(key('share-scene-s1'), findsOneWidget);
        expect(find.byType(AlertDialog), findsNothing);
        await close(tester);
      }, variant: variant);

      testWidgets('leads to the whole play, which still asks', (tester) async {
        await open(tester, size: size);
        await ways(tester);
        await tap(tester, whole);
        expect(find.text('Zum ersten Mal veröffentlichen?'), findsOneWidget);
        await tap(
          tester,
          find.descendant(of: find.byType(AlertDialog), matching: publish),
        );
        expect(editor.isDraft, isFalse);
        expect(find.text('Ausgabe 1 ist veröffentlicht'), findsOneWidget);
        await close(tester);
      }, variant: variant);

      testWidgets('does not say it twice', (tester) async {
        await open(tester, size: size);
        await tap(tester, find.byTooltip('Mehr').first);
        expect(find.textContaining('reigeben'), findsNWidgets(1));
        expect(find.textContaining('eröffentlichen'), findsNothing);
        // What gave way to it on a phone is still at hand.
        expect(find.text('Gedanke festhalten …'), findsOneWidget);
        await close(tester);
      }, variant: variant);

      testWidgets('says what is new once the play is published', (
        tester,
      ) async {
        await open(
          tester,
          size: size,
          prepare: (editor) => editor.isDraft = false,
        );
        await ways(tester);
        expect(
          find.text('Alle in der App lesen es schon so, wie es jetzt dasteht.'),
          findsOneWidget,
        );
        await tap(tester, whole);
        expect(find.byType(AlertDialog), findsNothing);
        // A single scene can be shown at any time.
        await tap(tester, scenes);
        expect(key('share-scene-s1'), findsOneWidget);
        await close(tester);
      }, variant: variant);
    });
  }

  testWidgets('whoever only writes along publishes as before', (tester) async {
    await open(tester, owner: false);
    expect(share, findsNothing);
    await tap(tester, publish);
    expect(find.byType(AlertDialog), findsOneWidget);
    await close(tester);
  }, variant: desktop);

  testWidgets('without shared scenes there is only publishing', (tester) async {
    await open(tester, sharing: false);
    expect(share, findsNothing);
    expect(publish, findsOneWidget);
    await close(tester);
  }, variant: desktop);

  testWidgets('a deleted draft can no longer be shared', (tester) async {
    await open(tester);
    editor
      ..isDeleted = true
      ..problem = 'Dieses Drehbuch wurde inzwischen gelöscht.'
      ..saveState = SaveState.failed;
    await tester.pumpAndSettle();
    await ways(tester);
    expect(scenes, findsNothing);
    await close(tester);
  }, variant: desktop);

  testWidgets('the keyboard finds both ways', (tester) async {
    await open(tester);
    final typist = Typist(tester);
    final button = tester.widget<FilledButton>(
      find.descendant(of: share, matching: find.byType(FilledButton)),
    );
    button.focusNode!.requestFocus();
    await tester.pumpAndSettle();
    await typist.press(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(scenes, findsOneWidget);
    // The first one is in front right away.
    await typist.press(LogicalKeyboardKey.arrowDown);
    await typist.press(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Zum ersten Mal veröffentlichen?'), findsOneWidget);
    await close(tester);
  }, variant: desktop);

  testWidgets('the palette knows both ways as well', (tester) async {
    await open(tester);
    final typist = Typist(tester);
    await typist.press(LogicalKeyboardKey.keyK, control: true);
    await tester.pumpAndSettle();
    await typist.type('freigeben');
    await tester.pumpAndSettle();
    await tap(tester, find.textContaining('Szenen freigeben').last);
    expect(key('share-scene-s1'), findsOneWidget);
    await close(tester);
  }, variant: desktop);

  for (final (size, scale, brightness, platform, worded) in [
    (wide, 1.0, Brightness.light, TargetPlatform.linux, true),
    (wide, 1.0, Brightness.dark, TargetPlatform.linux, true),
    (const Size(700, 900), 1.0, Brightness.light, TargetPlatform.android, true),
    (small, 1.0, Brightness.light, TargetPlatform.android, true),
    (const Size(360, 740), 1.0, Brightness.dark, TargetPlatform.android, true),
    // The word has no room any more; its sign has a name.
    (
      const Size(320, 640),
      2.0,
      Brightness.light,
      TargetPlatform.android,
      false,
    ),
  ]) {
    testWidgets(
      'fits ${size.width.round()} at $scale in ${brightness.name}',
      (tester) async {
        await open(tester, size: size, scale: scale, brightness: brightness);
        expect(
          worded
              ? find.text('Freigeben').hitTestable()
              : find.byTooltip('Freigeben').hitTestable(),
          findsOneWidget,
        );
        await ways(tester);
        // A cue of the script behind it breaks on so small a page.
        expect(
          brokenWords(tester).where((text) => !text.startsWith('Morgend')),
          isEmpty,
        );
        if (scale == 1) {
          final touch = platform == TargetPlatform.android;
          expect(await pageProblems(tester, targets: touch), isEmpty);
        }
        await close(tester);
      },
      variant: TargetPlatformVariant.only(platform),
    );
  }

  group('Scenes that are written freely', () {
    /// s2 is free above its lines; the last one never was in order.
    void free(ReviewedEditor editor) {
      editor.updateScene('s2', draft: 'Clara sucht die Milch. Wer war das?');
      editor.insertScene(after: 's3', draft: 'Noch ein Morgen am See.');
    }

    String last() => editor.source.scenes.last.id;

    testWidgets('wait on the page to share them, the others do not', (
      tester,
    ) async {
      await open(tester, prepare: free);
      await ways(tester);
      await tap(tester, scenes);
      expect(
        find.text(
          'Frei geschrieben, nicht dabei. Erst gliedern, dann freigeben',
        ),
        findsNWidgets(2),
      );
      await tap(tester, key('share-scenes-all'));
      await tap(tester, key('share-to-review'));
      await tap(tester, key('share-save'));
      expect(server.shown.keys, unorderedEquals(['s1', 's3']));
      // A tap leads to the scene, where it can be put in order.
      await tester.ensureVisible(key('share-scene-${last()}'));
      await tester.pumpAndSettle();
      await tap(tester, key('share-scene-${last()}'));
      expect(key('share-scenes-all'), findsNothing);
      await close(tester);
    }, variant: desktop);

    testWidgets('opened from the menu of such a scene nothing is chosen', (
      tester,
    ) async {
      await open(tester, prepare: free);
      final bench =
          tester.state<State<EditorWorkspace>>(find.byType(EditorWorkspace))
              as Workbench;
      bench.desk.onShare!('s2');
      await tester.pumpAndSettle();
      expect(key('share-scene-s2'), findsOneWidget);
      expect(key('share-save'), findsNothing);
      await close(tester);
    }, variant: desktop);

    testWidgets('that were shared before keep their state, and go back', (
      tester,
    ) async {
      await open(tester, prepare: free);
      server.show(
        's2',
        'review',
        at: '2026-12-20T17:00:00.000Z',
        changed: true,
      );
      await ways(tester);
      await tap(tester, scenes);
      expect(
        find.textContaining('der freie Text ist nicht dabei'),
        findsOneWidget,
      );
      // There is nothing newer to give out.
      expect(key('share-changed'), findsNothing);
      await tap(tester, key('share-scene-s2'));
      await tap(tester, key('share-to-all'));
      expect(
        tester.widget<WholeText>(key('share-effect')).text,
        contains('letzten gegliederten Stand'),
      );
      await tap(tester, key('share-save'));
      expect(server.changes.last['release'] ?? const [], isEmpty);
      expect(server.shown['s2']!['readers'], 'all');
      await tap(tester, key('share-scene-s2'));
      await tap(tester, key('share-to-author'));
      await tap(tester, key('share-save'));
      expect(server.shown, isEmpty);
      await close(tester);
    }, variant: desktop);

    testWidgets('are not said to be read already', (tester) async {
      for (final (drafts, said) in [
        (
          ['s2'],
          'Veröffentlicht. Der freie Text von Szene 2 ist noch nicht dabei.',
        ),
        (
          ['s1', 's3'],
          'Veröffentlicht. Der freie Text der Szenen 1, 3 ist noch nicht '
              'dabei.',
        ),
      ]) {
        await open(
          tester,
          prepare: (editor) {
            for (final id in drafts) {
              editor.updateScene(id, draft: 'Es regnet auf den Steg.');
            }
            // Free texts are nothing the server would publish.
            editor
              ..isDraft = false
              ..hasUnpublished = false;
          },
        );
        await ways(tester);
        expect(find.text(said), findsOneWidget);
        expect(find.textContaining('lesen es schon so'), findsNothing);
        await close(tester);
      }
    }, variant: desktop);

    testWidgets('without a title go by their first words, for the owner', (
      tester,
    ) async {
      await open(
        tester,
        prepare: (editor) {
          free(editor);
          editor.updateScene('s3', title: '');
        },
      );
      await ways(tester);
      await tap(tester, scenes);
      // By the free text, and in order by the first line.
      expect(find.text('Szene 4 · Noch ein Morgen am See.'), findsOneWidget);
      final begins = firstWords(
        editor.source.blocks
            .firstWhere((b) => b.sceneId == 's3' && isOnPage(b))
            .text,
      );
      expect(find.text('Szene 3 · $begins'), findsOneWidget);
      await tap(tester, key('share-scenes-all'));
      await tap(tester, key('share-to-all'));
      await tap(tester, key('share-save'));
      expect(server.shown.keys, unorderedEquals(['s1', 's3']));
      expect('${server.changes}', isNot(contains(begins)));
      expect('${server.changes}', isNot(contains('Noch ein Morgen')));
      await close(tester);
    }, variant: desktop);

    testWidgets('head their changes before publishing in the same way', (
      tester,
    ) async {
      for (final owner in [true, false]) {
        await open(
          tester,
          owner: owner,
          prepare: (editor) {
            editor
              ..isDraft = false
              ..updateScene('s1', title: '');
          },
        );
        final first = editor.source.blocks.firstWhere(
          (b) => b.sceneId == 's1' && isOnPage(b),
        );
        if (owner) {
          await ways(tester);
          await tap(tester, whole);
        } else {
          await tap(tester, publish);
        }
        await tap(tester, find.text('Änderungen ansehen'));
        expect(
          find.text(owner ? 'Szene 1 · ${firstWords(first.text)}' : 'Szene 1'),
          findsOneWidget,
        );
        await close(tester);
      }
    }, variant: desktop);

    testWidgets('go by their number for whoever only writes along', (
      tester,
    ) async {
      await open(
        tester,
        owner: false,
        prepare: (editor) =>
            editor.insertScene(after: 's3', draft: 'Noch ein Morgen am See.'),
      );
      await tap(tester, publish);
      expect(find.text('Szene 4 ist noch frei geschrieben.'), findsOneWidget);
      await close(tester);
    }, variant: desktop);

    testWidgets('are named before publishing, the rest goes all the same', (
      tester,
    ) async {
      await open(tester, prepare: free);
      await ways(tester);
      await tap(tester, whole);
      expect(
        find.text('Szenen 2, 4 sind noch frei geschrieben.'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Der freie Text geht nicht mit. Szene 2 erscheint mit dem letzten '
          'gegliederten Stand. Szene 4 erscheint nur als Überschrift.',
        ),
        findsOneWidget,
      );
      final button = find.descendant(
        of: find.byType(AlertDialog),
        matching: publish,
      );
      expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
      await tap(tester, find.text('Zeigen'));
      expect(find.byType(AlertDialog), findsNothing);
      await ways(tester);
      await tap(tester, whole);
      await tap(tester, button);
      expect(editor.isDraft, isFalse);
      await close(tester);
    }, variant: desktop);

    testWidgets('hold it up while a line below them has nobody', (
      tester,
    ) async {
      await open(
        tester,
        prepare: (editor) {
          free(editor);
          final line = editor.source.blocks.firstWhere(
            (b) => b.sceneId == 's2' && b.kind == BlockKind.dialogue,
          );
          editor.updateBlock(line.id, roles: const []);
        },
      );
      await ways(tester);
      await tap(tester, whole);
      expect(
        find.text('In Szene 2 fehlt unter dem freien Text noch eine Rolle.'),
        findsOneWidget,
      );
      final button = find.descendant(
        of: find.byType(AlertDialog),
        matching: publish,
      );
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      await close(tester);
    }, variant: desktop);

    testWidgets('are no edition as long as there is nothing else', (
      tester,
    ) async {
      await open(
        tester,
        prepare: (editor) {
          for (final scene in ['s1', 's2', 's3']) {
            editor.deleteScene(scene);
          }
          editor.insertScene(draft: 'Es regnet auf den Steg.');
        },
      );
      await ways(tester);
      await tap(tester, whole);
      expect(
        find.text(
          'Szene 1 („Es regnet auf den Steg.“) ist noch frei geschrieben.',
        ),
        findsOneWidget,
      );
      final button = find.descendant(
        of: find.byType(AlertDialog),
        matching: publish,
      );
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      await close(tester);
    }, variant: desktop);
  });
}

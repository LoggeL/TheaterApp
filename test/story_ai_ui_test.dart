import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/features/script_editor/domain/story/story_access.dart';
import 'package:theater_app/features/script_editor/domain/story/story_book.dart';
import 'package:theater_app/features/script_editor/state/story_ai.dart';
import 'package:theater_app/features/script_editor/ui/workspace/editor_workspace.dart';

import 'app_controller_test.dart' show signIn;
import 'page_quality.dart';
import 'probentag_fixture.dart' show brokenWords;
import 'script_editor_ui_keyboard.dart';
import 'script_editor_ui_memory.dart' show lakeSource;
import 'story_ai_state_test.dart' show AiMemoryEditor, StoryAiServer;
import 'story_fixture.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('de');
    await loadStoryFonts();
  });

  final desktop = TargetPlatformVariant.only(TargetPlatform.linux);
  final phone = TargetPlatformVariant.only(TargetPlatform.android);
  const wide = Size(1440, 900);
  const small = Size(390, 844);

  late StoryAiServer server;
  late AppController controller;
  late AiMemoryEditor editor;
  late StoryAi ai;

  Future<void> open(
    WidgetTester tester, {
    Size size = wide,
    double scale = 1,
    Brightness brightness = Brightness.light,
    bool owner = true,
    bool feature = true,
    bool available = true,
    bool withStory = false,
    void Function(StoryAiServer server, AiMemoryEditor editor)? prepare,
  }) async {
    setDevice(tester, size, textScale: scale);
    server = StoryAiServer(feature: feature, available: available);
    // Also enable sceneShares so Freigeben + KI coexistence is tested.
    final caps = Map<String, Object?>.from(server.data['capabilities'] as Map);
    caps['features'] = [
      ...(caps['features'] as List),
      'sceneShares',
      'scriptDraft',
    ];
    server.data['capabilities'] = caps;
    controller = server.controller();
    await signIn(controller);

    final baseSource = withStory ? storyEditor().source : lakeSource();
    editor = AiMemoryEditor(baseSource, isDraft: true, owner: owner);
    editor.storyAi.value = owner && feature ? available : null;
    prepare?.call(server, editor);
    ai = StoryAi(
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
          title: withStory ? 'Der letzte Bus' : 'Am See',
          controller: controller,
          storyAi: feature ? ai : null,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
    ai.dispose();
    editor.dispose();
    controller.dispose();
  }

  Finder key(String name) => find.byKey(ValueKey(name));

  Future<void> tapNoSettle(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(finder);
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  group('Visibility & autor-nicht-ueberfordern', () {
    testWidgets('shown for owner with feature flag on wide, hidden for non-owner, no flag, and quiet mode', (
      tester,
    ) async {
      await open(tester, owner: true, feature: true);
      expect(key('top-bar-ai'), findsOneWidget);
      expect(find.text('Freigeben'), findsOneWidget);

      // JumpPalette lists KI-Hilfe exactly once (not duplicated).
      final typist = Typist(tester);
      await typist.press(LogicalKeyboardKey.keyK, control: true);
      await tester.pumpAndSettle();
      await typist.type('KI-Hilfe');
      await tester.pumpAndSettle();
      expect(find.text('KI-Hilfe …'), findsOneWidget);
      await typist.press(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      // Quiet ("Nur schreiben") hides TopBar & KI button completely.
      await tap(tester, find.byTooltip('Mehr').first);
      await tap(tester, find.text('Nur schreiben'));
      expect(key('top-bar-ai'), findsNothing);
      await close(tester);

      // Non-owner: never shown anywhere.
      await open(tester, owner: false, feature: true);
      expect(key('top-bar-ai'), findsNothing);
      await tap(tester, find.byTooltip('Mehr').first);
      expect(find.text('KI-Hilfe …'), findsNothing);
      await close(tester);

      // Server without storyAi feature flag: never shown anywhere.
      await open(tester, owner: true, feature: false);
      expect(key('top-bar-ai'), findsNothing);
      await tap(tester, find.byTooltip('Mehr').first);
      expect(find.text('KI-Hilfe …'), findsNothing);
      await close(tester);
    }, variant: desktop);

    testWidgets('keeps Freigeben worded on 390px and 360px phones; KI-Hilfe lives in More', (
      tester,
    ) async {
      for (final size in [small, const Size(360, 740)]) {
        await open(tester, size: size, owner: true, feature: true);
        expect(find.text('Freigeben').hitTestable(), findsOneWidget);
        expect(key('top-bar-ai'), findsNothing);
        await tap(tester, find.byTooltip('Mehr').first);
        expect(find.text('KI-Hilfe …'), findsOneWidget);
        await close(tester);
      }
    }, variant: phone);
  });

  group('On-demand menu, last run, running state & no double confirmation', () {
    testWidgets('shows 5 actions + last run, starts immediately without confirmation, allows Weiter schreiben & cancel', (
      tester,
    ) async {
      await open(
        tester,
        prepare: (server, _) {
          server.setLast(
            'logic',
            at: '2026-12-26T10:15:00.000Z',
            count: 2,
            changed: true,
            result: {'findings': []},
          );
        },
      );

      await tap(tester, key('top-bar-ai'));
      await shoot(tester, 'story_ai_overview_wide');

      // All 5 actions visible with last-run info.
      for (final action in StoryAiAction.values) {
        expect(key('ai-action-${action.name}'), findsOneWidget);
      }
      expect(find.textContaining('2 Hinweise'), findsOneWidget);
      expect(find.textContaining('Text geändert'), findsOneWidget);
      expect(key('ai-view-logic'), findsOneWidget);
      expect(
        find.descendant(
          of: key('ai-run-logic'),
          matching: find.text('Neu prüfen'),
        ),
        findsOneWidget,
      );

      // Clicking Prüfen starts immediately — zero consent or confirmation dialogs!
      await tapNoSettle(tester, key('ai-run-summary'));
      expect(find.byType(AlertDialog), findsNothing);
      expect(server.started, hasLength(1));
      expect(server.started.single['action'], 'summary');
      expect(key('ai-running-card'), findsOneWidget);

      // Non-blocking: "Weiter schreiben" closes dialog while run stays active.
      await tapNoSettle(tester, key('ai-keep-writing'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(key('ai-running-card'), findsNothing);
      expect(find.byTooltip('KI-Hilfe läuft …'), findsOneWidget);

      // Background completion shows quiet snackbar with "Ansehen".
      server.finishJob(
        'job-1',
        action: 'summary',
        count: 1,
        result: {
          'logline': 'Ein Morgen am See.',
          'synopsis': 'Anna und Benno sprechen am Steg.',
          'scenes': [
            {'sceneId': 's1', 'summary': 'Anna wirft Steine ins Wasser.'},
          ],
        },
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(find.text('Zusammenfassung ist fertig'), findsOneWidget);

      // Re-start and explicitly cancel via Abbrechen.
      await tap(tester, key('top-bar-ai'));
      await tapNoSettle(tester, key('ai-run-figures'));
      expect(key('ai-running-card'), findsOneWidget);
      await tapNoSettle(tester, key('ai-cancel-run'));
      await tester.pumpAndSettle();
      expect(server.cancelled, contains('job-2'));
      expect(key('ai-running-card'), findsNothing);

      await close(tester);
    }, variant: desktop);

    testWidgets('unavailable Codex still allows viewing saved last runs', (
      tester,
    ) async {
      await open(
        tester,
        available: false,
        prepare: (server, _) {
          server.setLast(
            'logic',
            at: '2026-12-26T10:15:00.000Z',
            count: 1,
            result: {
              'findings': [
                {
                  'id': 'l1',
                  'kind': 'stage',
                  'title': 'Benno geht nicht ab',
                  'detail': 'Er steht am Ende noch auf der Bühne.',
                  'places': [
                    {'sceneId': 's1', 'blockId': 'b4', 'quote': 'Komm rein'},
                  ],
                },
              ],
            },
          );
        },
      );

      await tap(tester, key('top-bar-ai'));
      expect(key('ai-unavailable'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(key('ai-run-logic')).onPressed,
        isNull,
      );
      await tap(tester, key('ai-view-logic'));
      expect(find.text('Benno geht nicht ab'), findsOneWidget);
      await close(tester);
    }, variant: desktop);

    testWidgets('cancelling a rerun with a cached prior run stays on overview', (
      tester,
    ) async {
      await open(
        tester,
        prepare: (server, _) {
          server.setLast(
            'logic',
            at: '2026-12-26T10:15:00.000Z',
            count: 1,
            result: {
              'findings': [
                {
                  'id': 'l1',
                  'kind': 'stage',
                  'title': 'Alter Befund',
                  'detail': 'Aus dem früheren Lauf.',
                  'places': [
                    {'sceneId': 's1', 'blockId': 'b4', 'quote': 'Komm rein'},
                  ],
                },
              ],
            },
          );
        },
      );

      // View & cache the prior run first, then go back to overview.
      await tap(tester, key('top-bar-ai'));
      await tap(tester, key('ai-view-logic'));
      expect(find.text('Alter Befund'), findsOneWidget);
      await tap(tester, key('ai-back'));

      // Start "Neu prüfen", then cancel -> must stay on overview, NOT open old result!
      await tapNoSettle(tester, key('ai-run-logic'));
      expect(key('ai-running-card'), findsOneWidget);
      await tapNoSettle(tester, key('ai-cancel-run'));
      await tester.pumpAndSettle();
      expect(key('ai-running-card'), findsNothing);
      expect(find.text('Alter Befund'), findsNothing);
      expect(key('ai-action-logic'), findsOneWidget);
      await close(tester);
    }, variant: desktop);

    testWidgets('losing ownership closes an open AI dialog immediately', (
      tester,
    ) async {
      await open(tester);
      await tap(tester, key('top-bar-ai'));
      expect(find.text('KI-Hilfe'), findsOneWidget);

      editor.access.value = StoryAccess.none;
      await tester.pumpAndSettle();
      expect(find.text('KI-Hilfe'), findsNothing);
      expect(key('top-bar-ai'), findsNothing);
      await close(tester);
    }, variant: desktop);
  });

  group('All 5 action flows (selective apply + inline Undo)', () {
    testWidgets('1. Lektorat: apply fix + inline Undo, dismiss, no auto-fix on repetition', (
      tester,
    ) async {
      await open(
        tester,
        prepare: (server, editor) {
          editor.updateBlock('b3', text: 'Einer nohc.');
          server.setLast(
            'proofread',
            sceneId: 's1',
            at: '2026-12-26T11:00:00.000Z',
            count: 2,
            result: {
              'sceneId': 's1',
              'inDraft': false,
              'findings': [
                {
                  'id': 'p1',
                  'sceneId': 's1',
                  'blockId': 'b3',
                  'category': 'spelling',
                  'quote': 'nohc',
                  'start': 6,
                  'end': 10,
                  'replacement': 'noch',
                  'explanation': 'Buchstabendreher.',
                  'ambiguous': false,
                },
                {
                  'id': 'p2',
                  'sceneId': 's1',
                  'blockId': 'b4',
                  'category': 'repetition',
                  'quote': 'Steinen',
                  'start': 21,
                  'end': 28,
                  'replacement': null,
                  'explanation': 'Kommt kurz danach erneut vor.',
                  'ambiguous': false,
                },
              ],
            },
          );
        },
      );

      await tap(tester, key('top-bar-ai'));
      await tap(tester, key('ai-view-proofread'));
      await shoot(tester, 'story_ai_proofread_wide');

      expect(key('ai-proofread-apply-p1'), findsOneWidget);
      expect(key('ai-proofread-apply-p2'), findsNothing);

      // Apply typo fix -> updates editor & offers inline Undo inside dialog.
      await tap(tester, key('ai-proofread-apply-p1'));
      expect(editor.block('b3').value!.text, 'Einer noch.');
      expect(key('ai-inline-feedback'), findsOneWidget);

      await tap(
        tester,
        find.descendant(
          of: key('ai-inline-feedback'),
          matching: find.text('Rückgängig'),
        ),
      );
      expect(editor.block('b3').value!.text, 'Einer nohc.');

      // Dismiss repetition finding.
      await tap(tester, key('ai-proofread-dismiss-p2'));
      expect(key('ai-proofread-p2'), findsNothing);

      await close(tester);
    }, variant: desktop);

    testWidgets('1b. Lektorat: multi-select 2 fixes in 1 block & conflict locks apply', (
      tester,
    ) async {
      await open(
        tester,
        prepare: (server, editor) {
          editor.updateBlock('b4', text: 'Dsa hast du vor zehn Steinen ahc gesagt.');
          editor.clash('b5', 'Fremde Änderung');
          server.setLast(
            'proofread',
            sceneId: 's1',
            at: '2026-12-26T11:05:00.000Z',
            count: 3,
            result: {
              'sceneId': 's1',
              'inDraft': false,
              'findings': [
                {
                  'id': 'm1',
                  'sceneId': 's1',
                  'blockId': 'b4',
                  'category': 'spelling',
                  'quote': 'Dsa',
                  'start': 0,
                  'end': 3,
                  'replacement': 'Das',
                  'explanation': 'Tippfehler.',
                  'ambiguous': false,
                },
                {
                  'id': 'm2',
                  'sceneId': 's1',
                  'blockId': 'b4',
                  'category': 'spelling',
                  'quote': 'ahc',
                  'start': 29,
                  'end': 32,
                  'replacement': 'auch',
                  'explanation': 'Tippfehler.',
                  'ambiguous': false,
                },
                {
                  'id': 'm3',
                  'sceneId': 's1',
                  'blockId': 'b5',
                  'category': 'spelling',
                  'quote': 'wusste',
                  'start': 3,
                  'end': 9,
                  'replacement': 'wüsste',
                  'explanation': 'Konflikt-Zeile.',
                  'ambiguous': false,
                },
              ],
            },
          );
        },
      );

      await tap(tester, key('top-bar-ai'));
      await tap(tester, key('ai-view-proofread'));

      // Conflicted finding m3 has no apply button.
      expect(key('ai-proofread-apply-m3'), findsNothing);
      expect(
        find.textContaining('gleichzeitige Änderung offen'),
        findsOneWidget,
      );

      // Multi-select m1 & m2 on the same block and apply in 1 undo step.
      await tap(tester, key('ai-proofread-select-toggle'));
      await tap(tester, key('ai-proofread-check-m1'));
      await tap(tester, key('ai-proofread-check-m2'));
      await tap(tester, key('ai-proofread-apply-selected'));

      expect(
        editor.block('b4').value!.text,
        'Das hast du vor zehn Steinen auch gesagt.',
      );

      // Single undo reverts both fixes at once.
      await tap(
        tester,
        find.descendant(
          of: key('ai-inline-feedback'),
          matching: find.text('Rückgängig'),
        ),
      );
      expect(
        editor.block('b4').value!.text,
        'Dsa hast du vor zehn Steinen ahc gesagt.',
      );
      await close(tester);
    }, variant: desktop);

    testWidgets('1c. Lektorat: 2 sequential fixes then 1 Undo preserves fix 1 state & delta', (
      tester,
    ) async {
      await open(
        tester,
        prepare: (server, editor) {
          // "ahc" appears TWICE so f2 relies on exact start..end + f1's length delta!
          editor.updateBlock('b4', text: 'Dsa sagte er ahc und ahc nochmal.');
          server.setLast(
            'proofread',
            sceneId: 's1',
            at: '2026-12-26T11:06:00.000Z',
            count: 2,
            result: {
              'sceneId': 's1',
              'inDraft': false,
              'findings': [
                {
                  'id': 'seq1',
                  'sceneId': 's1',
                  'blockId': 'b4',
                  'category': 'spelling',
                  'quote': 'Dsa',
                  'start': 0,
                  'end': 3,
                  'replacement': 'Das da', // +3 chars delta
                  'explanation': 'Tippfehler.',
                  'ambiguous': false,
                },
                {
                  'id': 'seq2',
                  'sceneId': 's1',
                  'blockId': 'b4',
                  'category': 'spelling',
                  'quote': 'ahc',
                  'start': 21, // second "ahc" in original string
                  'end': 24,
                  'replacement': 'auch',
                  'explanation': 'Tippfehler.',
                  'ambiguous': false,
                },
              ],
            },
          );
        },
      );

      await tap(tester, key('top-bar-ai'));
      await tap(tester, key('ai-view-proofread'));

      // Apply fix 1 (+3 length delta), then fix 2.
      await tap(tester, key('ai-proofread-apply-seq1'));
      expect(
        editor.block('b4').value!.text,
        'Das da sagte er ahc und ahc nochmal.',
      );
      await tap(tester, key('ai-proofread-apply-seq2'));
      expect(
        editor.block('b4').value!.text,
        'Das da sagte er ahc und auch nochmal.',
      );

      // Single Undo reverts ONLY fix 2; fix 1 stays "Übernommen" with its delta!
      await tap(
        tester,
        find.descendant(
          of: key('ai-inline-feedback'),
          matching: find.text('Rückgängig'),
        ),
      );
      expect(
        editor.block('b4').value!.text,
        'Das da sagte er ahc und ahc nochmal.',
      );
      expect(key('ai-proofread-apply-seq1'), findsNothing);
      expect(
        find.descendant(
          of: key('ai-proofread-seq1'),
          matching: find.text('Übernommen'),
        ),
        findsOneWidget,
      );
      // Fix 2 can still be cleanly re-applied using fix 1's preserved +3 delta!
      expect(key('ai-proofread-apply-seq2'), findsOneWidget);
      await tap(tester, key('ai-proofread-apply-seq2'));
      expect(
        editor.block('b4').value!.text,
        'Das da sagte er ahc und auch nochmal.',
      );
      await close(tester);
    }, variant: desktop);

    testWidgets('2. Logik & Vergessenes: findings only (no rewrite buttons) + jump to line', (
      tester,
    ) async {
      await open(
        tester,
        prepare: (server, _) {
          server.setLast(
            'logic',
            at: '2026-12-26T11:10:00.000Z',
            count: 1,
            result: {
              'findings': [
                {
                  'id': 'l1',
                  'kind': 'contradiction',
                  'title': 'Hund erwähnt, aber nicht vorhanden',
                  'detail': 'Benno nennt einen Hund, Clara widerspricht.',
                  'places': [
                    {'sceneId': 's2', 'blockId': 'b9', 'quote': 'Der Hund.'},
                  ],
                },
              ],
            },
          );
        },
      );

      await tap(tester, key('top-bar-ai'));
      await tap(tester, key('ai-view-logic'));
      await shoot(tester, 'story_ai_logic_wide');

      expect(find.text('Hund erwähnt, aber nicht vorhanden'), findsOneWidget);
      expect(find.text('Übernehmen'), findsNothing);
      expect(find.text('Ersetzen'), findsNothing);

      // Tapping place closes dialog and jumps to the line.
      await tap(tester, find.textContaining('Der Hund.'));
      expect(find.text('Logik & Vergessenes'), findsNothing);
      await close(tester);
    }, variant: desktop);

    testWidgets('3. Steckbrief-Vorschläge: adopts individual field & undoable', (
      tester,
    ) async {
      await open(
        tester,
        withStory: true,
        prepare: (server, _) {
          server.setLast(
            'figures',
            at: '2026-12-26T11:20:00.000Z',
            count: 2,
            result: {
              'figures': [
                {
                  'roleId': 'PAUL',
                  'name': 'PAUL',
                  'suggestions': [
                    {
                      'field': 'age',
                      'value': 'Mitte 40',
                      'evidence': [
                        {
                          'sceneId': 's1',
                          'blockId': null,
                          'quote': 'seit zwanzig Jahren im Verein',
                        },
                      ],
                    },
                    {
                      'field': 'want',
                      'value': 'Lieber zu Hause bleiben.',
                      'evidence': [],
                    },
                  ],
                },
              ],
            },
          );
        },
      );

      await tap(tester, key('top-bar-ai'));
      await tap(tester, key('ai-view-figures'));
      await shoot(tester, 'story_ai_figures_wide');

      // Empty field shows Übernehmen; filled field shows Ersetzen + Ergänzen.
      await tap(tester, key('ai-figure-apply-PAUL-age'));
      expect(
        StoryBook.of(editor.source).figure('role:PAUL')!['age'],
        'Mitte 40',
      );
      expect(key('ai-figure-replace-PAUL-want'), findsOneWidget);
      expect(key('ai-figure-append-PAUL-want'), findsOneWidget);

      await tap(
        tester,
        find.descendant(
          of: key('ai-inline-feedback'),
          matching: find.text('Rückgängig'),
        ),
      );
      expect(StoryBook.of(editor.source).figure('role:PAUL')!['age'], isEmpty);
      // B6: Undo inside the KI-Hilfe dialog must keep the dialog open and stay
      // on the current view instead of jumping away via StoryChange travel.
      expect(find.byType(Dialog), findsOneWidget);
      expect(key('ai-figure-apply-PAUL-age'), findsOneWidget);
      await close(tester);
    }, variant: desktop);

    testWidgets('4. Zeitleiste & Stränge: adopts strand + event & flags existing match', (
      tester,
    ) async {
      await open(
        tester,
        withStory: true,
        prepare: (server, _) {
          server.setLast(
            'strands',
            at: '2026-12-26T11:30:00.000Z',
            count: 3,
            result: {
              'strands': [
                {
                  'id': 'st-existing',
                  'title': 'Marta und Paul',
                  'question': '',
                  'stakes': '',
                  'conflict': '',
                  'outcome': '',
                  'text': 'Bereits vorhanden.',
                  'beats': [],
                },
                {
                  'id': 'st-new',
                  'title': 'Die alte Fahrkarte',
                  'question': 'Wohin führt sie?',
                  'stakes': '',
                  'conflict': '',
                  'outcome': '',
                  'text': 'Ein Fundstück im Bus.',
                  'beats': [
                    {
                      'id': 'b-new',
                      'title': 'Karte gefunden',
                      'text': 'Paul hebt sie auf.',
                      'sceneId': 's2',
                      'step': 'setup',
                    },
                  ],
                },
              ],
              'events': [
                {
                  'id': 'ev-new',
                  'title': 'Sturmwarnung im Radio',
                  'when': 'Samstag, 19 Uhr',
                  'text': 'Der Fahrer dreht das Radio lauter.',
                  'sceneId': 's3',
                },
              ],
            },
          );
        },
      );

      await tap(tester, key('top-bar-ai'));
      await tap(tester, key('ai-view-strands'));
      expect(find.text('Ähnlicher Strang vorhanden'), findsOneWidget);

      await tap(tester, key('ai-strand-apply-all-st-new'));
      expect(
        StoryBook.of(editor.source).strands.any(
          (s) => s.title == 'Die alte Fahrkarte',
        ),
        isTrue,
      );

      // B6: Undo strand adoption keeps the KI-Hilfe dialog open without
      // navigating away to the Stränge view.
      await tap(
        tester,
        find.descendant(
          of: key('ai-inline-feedback'),
          matching: find.text('Rückgängig'),
        ),
      );
      expect(
        StoryBook.of(editor.source).strands.any(
          (s) => s.title == 'Die alte Fahrkarte',
        ),
        isFalse,
      );
      expect(find.byType(Dialog), findsOneWidget);
      expect(key('ai-strand-apply-all-st-new'), findsOneWidget);

      await tap(tester, key('ai-strand-apply-all-st-new'));
      expect(
        StoryBook.of(editor.source).strands.any(
          (s) => s.title == 'Die alte Fahrkarte',
        ),
        isTrue,
      );

      await tap(tester, key('ai-event-apply-ev-new'));
      expect(
        StoryBook.of(editor.source).events.any(
          (e) => e.title == 'Sturmwarnung im Radio',
        ),
        isTrue,
      );
      await close(tester);
    }, variant: desktop);

    testWidgets('5. Zusammenfassung: adopts empty scene summary, protects filled summary, fills concept text', (
      tester,
    ) async {
      await open(
        tester,
        prepare: (server, editor) {
          editor.updateScene('s1', summary: 'Bereits ausgefüllt.');
          server.setLast(
            'summary',
            at: '2026-12-26T11:40:00.000Z',
            count: 3,
            result: {
              'logline': 'Ein Tag am See bringt alte Fragen zurück.',
              'synopsis': 'Anna, Benno und Clara treffen sich am See.',
              'scenes': [
                {'sceneId': 's1', 'summary': 'Vorschlag für Szene 1.'},
                {'sceneId': 's2', 'summary': 'Streit um die Milch.'},
                {'sceneId': 's3', 'summary': 'Abschied am Bahnhof.'},
              ],
            },
          );
        },
      );

      await tap(tester, key('top-bar-ai'));
      await tap(tester, key('ai-view-summary'));

      // s1 already filled -> no Übernehmen button, Kopieren still present!
      expect(key('ai-summary-apply-s1'), findsNothing);
      expect(key('ai-summary-copy-s1'), findsOneWidget);

      // Batch fill empty scenes fills s2 & s3 in 1 undo step, leaves s1 intact.
      await tap(tester, key('ai-summary-fill-empty'));
      expect(
        editor.source.scenes.firstWhere((s) => s.id == 's1').summary,
        'Bereits ausgefüllt.',
      );
      expect(
        editor.source.scenes.firstWhere((s) => s.id == 's2').summary,
        'Streit um die Milch.',
      );
      expect(
        editor.source.scenes.firstWhere((s) => s.id == 's3').summary,
        'Abschied am Bahnhof.',
      );

      await tap(
        tester,
        find.descendant(
          of: key('ai-inline-feedback'),
          matching: find.text('Rückgängig'),
        ),
      );
      expect(
        editor.source.scenes.firstWhere((s) => s.id == 's2').summary,
        isEmpty,
      );
      expect(
        editor.source.scenes.firstWhere((s) => s.id == 's3').summary,
        isEmpty,
      );
      await close(tester);
    }, variant: desktop);
  });

  group('Responsive layout & accessibility quality', () {
    for (final (size, scale, brightness, platform) in [
      (wide, 1.0, Brightness.light, TargetPlatform.linux),
      (wide, 1.0, Brightness.dark, TargetPlatform.linux),
      (const Size(1080, 800), 1.0, Brightness.light, TargetPlatform.linux),
      (const Size(900, 800), 1.0, Brightness.light, TargetPlatform.linux),
      (const Size(600, 800), 1.0, Brightness.light, TargetPlatform.android),
      (small, 1.0, Brightness.light, TargetPlatform.android),
      (small, 1.0, Brightness.dark, TargetPlatform.android),
      (const Size(360, 740), 1.0, Brightness.light, TargetPlatform.android),
      (const Size(320, 640), 2.0, Brightness.light, TargetPlatform.android),
    ]) {
      testWidgets(
        'fits ${size.width.round()}x${size.height.round()} @${scale}x ${brightness.name}',
        (tester) async {
          await open(
            tester,
            size: size,
            scale: scale,
            brightness: brightness,
            prepare: (server, _) {
              server.setLast(
                'logic',
                at: '2026-12-26T10:00:00.000Z',
                count: 1,
                changed: true,
                result: {
                  'findings': [
                    {
                      'id': 'l1',
                      'kind': 'stage',
                      'title': 'Figur geht doppelt ab',
                      'detail': 'Kurzbeschreibung.',
                      'places': [
                        {'sceneId': 's1', 'blockId': 'b4', 'quote': 'Komm rein'},
                      ],
                    },
                  ],
                },
              );
            },
          );

          // Open KI-Hilfe via TopBar on >=600px normal text, else via More.
          if (size.width >= 600 && scale < 1.3) {
            await tap(tester, key('top-bar-ai'));
          } else {
            await tap(tester, find.byTooltip('Mehr').first);
            await tap(tester, find.text('KI-Hilfe …'));
          }
          if (size == small && brightness == Brightness.light && scale == 1.0) {
            await shoot(tester, 'story_ai_overview_phone');
          }

          // A cue of the script behind it breaks on 320px@2.0x (as in share_button_test).
          expect(
            brokenWords(tester).where((text) => !text.startsWith('Morgend')),
            isEmpty,
          );
          if (scale == 1.0) {
            final touch = platform == TargetPlatform.android;
            expect(await pageProblems(tester, targets: touch), isEmpty);
          }
          await close(tester);
        },
        variant: TargetPlatformVariant.only(platform),
      );
    }
  });
}

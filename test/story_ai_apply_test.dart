import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/data/story_ai_client.dart';
import 'package:theater_app/features/script_editor/domain/story/story_book.dart';
import 'package:theater_app/features/script_editor/domain/story_ai_apply.dart';

import 'script_editor_ui_memory.dart' show lakeSource;
import 'story_fixture.dart';

void main() {
  group('Proofread apply & guards', () {
    test('applies single fix in its own undo step (never merged with typing)', () {
      final editor = MemoryEditor(lakeSource(), isDraft: true);
      addTearDown(editor.dispose);
      // Simulate recent manual typing in block b3 ("Einer noch.").
      editor.updateBlock('b3', text: 'Einer nohc.');
      final result = const ProofreadResult(
        sceneId: 's1',
        inDraft: false,
        findings: [
          ProofreadFinding(
            id: 'f1',
            sceneId: 's1',
            blockId: 'b3',
            category: ProofreadCategory.spelling,
            quote: 'nohc',
            start: 6,
            end: 10,
            replacement: 'noch',
            explanation: 'Buchstabendreher.',
          ),
        ],
      );

      final outcome = applyProofreadFinding(editor, result, result.findings[0]);
      expect(outcome.status, StoryAiApplyStatus.applied);
      expect(editor.block('b3').value!.text, 'Einer noch.');

      // One Undo reverts ONLY the AI fix, preserving the prior manual edit.
      editor.undo();
      expect(editor.block('b3').value!.text, 'Einer nohc.');
      editor.undo();
      expect(editor.block('b3').value!.text, 'Einer noch.');
    });

    test('applies 2 fixes in 1 block sequentially with offset delta tracking', () {
      final editor = MemoryEditor(lakeSource(), isDraft: true);
      addTearDown(editor.dispose);
      editor.updateBlock('b4', text: 'Dsa hast du vor zehn Steinen ahc gesagt.');
      const f1 = ProofreadFinding(
        id: 'f1',
        sceneId: 's1',
        blockId: 'b4',
        category: ProofreadCategory.spelling,
        quote: 'Dsa',
        start: 0,
        end: 3,
        replacement: 'Das da',
        explanation: 'Vertippt.',
      );
      const f2 = ProofreadFinding(
        id: 'f2',
        sceneId: 's1',
        blockId: 'b4',
        category: ProofreadCategory.spelling,
        quote: 'ahc',
        start: 29,
        end: 32,
        replacement: 'auch',
        explanation: 'Vertippt.',
      );
      const result = ProofreadResult(
        sceneId: 's1',
        inDraft: false,
        findings: [f1, f2],
      );

      final first = applyProofreadFinding(editor, result, f1);
      expect(first.status, StoryAiApplyStatus.applied);
      expect(first.delta!.delta, 3);
      expect(
        editor.block('b4').value!.text,
        'Das da hast du vor zehn Steinen ahc gesagt.',
      );

      final second = applyProofreadFinding(
        editor,
        result,
        f2,
        deltas: [first.delta!],
      );
      expect(second.status, StoryAiApplyStatus.applied);
      expect(
        editor.block('b4').value!.text,
        'Das da hast du vor zehn Steinen auch gesagt.',
      );
    });

    test('batch multi-apply applies 2 fixes in 1 block in one undo step and locks overlap', () {
      final editor = MemoryEditor(lakeSource(), isDraft: true);
      addTearDown(editor.dispose);
      editor.updateBlock('b4', text: 'Dsa hast du vor zehn Steinen ahc gesagt.');
      const f1 = ProofreadFinding(
        id: 'f1',
        sceneId: 's1',
        blockId: 'b4',
        category: ProofreadCategory.spelling,
        quote: 'Dsa',
        start: 0,
        end: 3,
        replacement: 'Das',
        explanation: 'Tippfehler.',
      );
      const overlap = ProofreadFinding(
        id: 'f-overlap',
        sceneId: 's1',
        blockId: 'b4',
        category: ProofreadCategory.grammar,
        quote: 'Dsa hast',
        start: 0,
        end: 8,
        replacement: 'Das hat',
        explanation: 'Überschneidung.',
      );
      const f2 = ProofreadFinding(
        id: 'f2',
        sceneId: 's1',
        blockId: 'b4',
        category: ProofreadCategory.spelling,
        quote: 'ahc',
        start: 29,
        end: 32,
        replacement: 'auch',
        explanation: 'Tippfehler.',
      );
      const result = ProofreadResult(
        sceneId: 's1',
        inDraft: false,
        findings: [f1, overlap, f2],
      );

      final batch = applyProofreadFindings(editor, result, [f1, overlap, f2]);
      expect(batch.statuses['f1'], StoryAiApplyStatus.applied);
      expect(batch.statuses['f-overlap'], StoryAiApplyStatus.overlapping);
      expect(batch.statuses['f2'], StoryAiApplyStatus.applied);
      expect(
        editor.block('b4').value!.text,
        'Das hast du vor zehn Steinen auch gesagt.',
      );

      // Single undo reverts both fixes at once.
      editor.undo();
      expect(
        editor.block('b4').value!.text,
        'Dsa hast du vor zehn Steinen ahc gesagt.',
      );
    });

    test('fallback unique quote search works after earlier edit and respects word boundaries', () {
      final editor = MemoryEditor(lakeSource(), isDraft: true);
      addTearDown(editor.dispose);
      // Author inserted a prefix after the AI run so offset shifted.
      editor.updateBlock('b3', text: 'Warte mal: Einer nohc.');
      const f1 = ProofreadFinding(
        id: 'f1',
        sceneId: 's1',
        blockId: 'b3',
        category: ProofreadCategory.spelling,
        quote: 'nohc',
        start: 6,
        end: 10,
        replacement: 'noch',
        explanation: 'Tippfehler.',
      );
      const result = ProofreadResult(
        sceneId: 's1',
        inDraft: false,
        findings: [f1],
      );
      expect(
        applyProofreadFinding(editor, result, f1).status,
        StoryAiApplyStatus.applied,
      );
      expect(editor.block('b3').value!.text, 'Warte mal: Einer noch.');

      // Word boundary guard: "das" must NOT match inside "dasselbe".
      editor.updateBlock('b4', text: 'Das ist dasselbe Problem.');
      const badBoundary = ProofreadFinding(
        id: 'f-bound',
        sceneId: 's1',
        blockId: 'b4',
        category: ProofreadCategory.spelling,
        quote: 'das',
        start: 0,
        end: 3,
        replacement: 'dies',
        explanation: 'Sollte nicht in dasselbe treffen.',
      );
      expect(
        checkProofreadFinding(
          editor,
          const ProofreadResult(
            sceneId: 's1',
            inDraft: false,
            findings: [badBoundary],
          ),
          badBoundary,
        ).status,
        StoryAiApplyStatus.outdated,
      );
    });

    test('locks on open conflict, mode mismatch (inDraft), repetition, ambiguous, and length cap', () {
      final editor = MemoryEditor(lakeSource(), isDraft: true);
      addTearDown(editor.dispose);
      const f1 = ProofreadFinding(
        id: 'f1',
        sceneId: 's1',
        blockId: 'b3',
        category: ProofreadCategory.spelling,
        quote: 'Einer',
        start: 0,
        end: 5,
        replacement: 'Eine',
        explanation: 'Test.',
      );
      const res = ProofreadResult(sceneId: 's1', inDraft: false, findings: [f1]);

      // Conflict locks apply.
      editor.clash('b3', 'Anderer Text');
      expect(
        checkProofreadFinding(editor, res, f1).status,
        StoryAiApplyStatus.conflict,
      );
      editor.resolveConflict('b3', keepMine: true);

      // Switching scene to free text locks structured finding (no fallback!).
      editor.updateScene('s1', draft: 'Einer noch.');
      expect(
        checkProofreadFinding(editor, res, f1).status,
        StoryAiApplyStatus.outdated,
      );

      // Free-text finding applies cleanly when inDraft == true.
      const draftFinding = ProofreadFinding(
        id: 'fd',
        sceneId: 's1',
        category: ProofreadCategory.spelling,
        quote: 'Einer',
        start: 0,
        end: 5,
        replacement: 'Eine',
        explanation: 'Freitext.',
      );
      const draftRes = ProofreadResult(
        sceneId: 's1',
        inDraft: true,
        findings: [draftFinding],
      );
      expect(
        applyProofreadFinding(editor, draftRes, draftFinding).status,
        StoryAiApplyStatus.applied,
      );
      expect(editor.draft('s1').value, 'Eine noch.');
      editor.undo();
      expect(editor.draft('s1').value, 'Einer noch.');

      // Repetition & ambiguous cannot be applied.
      const rep = ProofreadFinding(
        id: 'rep',
        sceneId: 's1',
        category: ProofreadCategory.repetition,
        quote: 'noch',
        explanation: 'Wiederholung.',
      );
      const amb = ProofreadFinding(
        id: 'amb',
        sceneId: 's1',
        category: ProofreadCategory.spelling,
        quote: 'noch',
        replacement: 'auch',
        explanation: 'Mehrdeutig.',
        ambiguous: true,
      );
      expect(
        checkProofreadFinding(editor, draftRes, rep).status,
        StoryAiApplyStatus.notAllowed,
      );
      expect(
        checkProofreadFinding(editor, draftRes, amb).status,
        StoryAiApplyStatus.notAllowed,
      );

      // Length cap guard on block text.
      editor.updateScene('s1', draft: '');
      editor.updateBlock('b3', text: 'A' * 19995 + 'Einer');
      const longFix = ProofreadFinding(
        id: 'long',
        sceneId: 's1',
        blockId: 'b3',
        category: ProofreadCategory.spelling,
        quote: 'Einer',
        start: 19995,
        end: 20000,
        replacement: 'Eine sehr lange Ersetzung',
        explanation: 'Zu lang.',
      );
      expect(
        checkProofreadFinding(editor, res, longFix).status,
        StoryAiApplyStatus.tooLong,
      );
    });
  });

  group('Figures apply & allowlist', () {
    test('enforces strict allowlist and adopts into existing figure with single-step undo', () {
      final editor = storyEditor();
      addTearDown(editor.dispose);
      const proposal = FigureProposal(
        roleId: 'PAUL',
        name: 'PAUL',
        suggestions: [
          FigureFieldSuggestion(field: 'age', value: 'Ende 40', evidence: []),
          FigureFieldSuggestion(
            field: 'text',
            value: 'Darf nicht überschreiben',
            evidence: [],
          ),
          FigureFieldSuggestion(
            field: 'title',
            value: 'UMBENANNT',
            evidence: [],
          ),
          FigureFieldSuggestion(
            field: 'want',
            value: 'Seine Ruhe haben.',
            evidence: [],
          ),
        ],
      );

      // Forbidden fields blocked.
      expect(
        applyFigureSuggestion(editor, proposal, proposal.suggestions[1]),
        StoryAiApplyStatus.notAllowed,
      );
      expect(
        applyFigureSuggestion(editor, proposal, proposal.suggestions[2]),
        StoryAiApplyStatus.notAllowed,
      );

      // Line field cannot append, can replace/set.
      expect(
        applyFigureSuggestion(
          editor,
          proposal,
          proposal.suggestions[0],
          append: true,
        ),
        StoryAiApplyStatus.notAllowed,
      );
      expect(
        applyFigureSuggestion(editor, proposal, proposal.suggestions[0]),
        StoryAiApplyStatus.applied,
      );
      expect(StoryBook.of(editor.source).figure('role:PAUL')!['age'], 'Ende 40');

      // Text field supports append.
      expect(
        applyFigureSuggestion(
          editor,
          proposal,
          proposal.suggestions[3],
          append: true,
        ),
        StoryAiApplyStatus.applied,
      );
      expect(
        StoryBook.of(editor.source).figure('role:PAUL')!['want'],
        'Nicht beim Umzug helfen müssen.\n\nSeine Ruhe haben.',
      );

      editor.undo();
      expect(
        StoryBook.of(editor.source).figure('role:PAUL')!['want'],
        'Nicht beim Umzug helfen müssen.',
      );
    });

    test('creates idea figure without polluting cast list and avoids duplicates', () {
      final editor = storyEditor();
      addTearDown(editor.dispose);
      final rolesBefore = editor.source.roles.length;
      const proposal = FigureProposal(
        name: 'Postbotin Gerda',
        suggestions: [
          FigureFieldSuggestion(field: 'job', value: 'Postbotin', evidence: []),
          FigureFieldSuggestion(field: 'age', value: 'Um die 60', evidence: []),
        ],
      );

      expect(
        applyFigureSuggestion(editor, proposal, proposal.suggestions[0]),
        StoryAiApplyStatus.applied,
      );
      expect(
        applyFigureSuggestion(editor, proposal, proposal.suggestions[1]),
        StoryAiApplyStatus.applied,
      );

      expect(editor.source.roles.length, rolesBefore);
      final matches = StoryBook.of(editor.source).figures
          .where((f) => f.name == 'Postbotin Gerda')
          .toList();
      expect(matches, hasLength(1));
      expect(matches.single['job'], 'Postbotin');
      expect(matches.single['age'], 'Um die 60');
    });
  });

  group('Strands, beats & events apply', () {
    test('adopts strand + beats with step and valid played scene in one undo step', () {
      final editor = storyEditor();
      addTearDown(editor.dispose);
      const strand = StrandProposal(
        id: 'st1',
        title: 'Der verlorene Koffer',
        question: 'Taucht der Koffer auf?',
        stakes: 'Die Reisekasse ist darin.',
        conflict: 'Niemand will ihn getragen haben.',
        outcome: 'Er steht im Gepäckfach.',
        text: 'Ein Nebenstrang um den Koffer.',
        beats: [
          BeatProposal(
            id: 'bt1',
            title: 'Koffer fehlt',
            text: 'Marta sucht ihn.',
            sceneId: 's2',
            step: 'setup',
          ),
          BeatProposal(
            id: 'bt2',
            title: 'Geparkte Szene ignorieren',
            text: 'Nicht verknüpfen.',
            sceneId: 's7', // parked in busPlay!
            step: 'invalid-step',
          ),
        ],
      );

      final res = applyStrandProposal(editor, strand, withBeats: true);
      expect(res.status, StoryAiApplyStatus.applied);
      expect(res.strandId, isNotNull);
      expect(res.beatIds.keys, unorderedEquals(['bt1', 'bt2']));

      final book = StoryBook.of(editor.source);
      final card = book.card(res.strandId!)!;
      expect(card['question'], 'Taucht der Koffer auf?');
      expect(card['stakes'], 'Die Reisekasse ist darin.');
      final b1 = book.card(res.beatIds['bt1']!)!;
      final b2 = book.card(res.beatIds['bt2']!)!;
      expect(b1.scene, 's2');
      expect(b1['step'], 'setup');
      expect(b2.scene, isEmpty, reason: 'parked scene must not be linked');
      expect(b2['step'], isEmpty, reason: 'unknown step ignored');

      // Single undo removes strand and both beats cleanly.
      editor.undo();
      expect(editor.card(res.strandId!), isNull);
      expect(editor.card(res.beatIds['bt1']!), isNull);
      expect(editor.card(res.beatIds['bt2']!), isNull);
    });

    test('adopts timeline event with when, text, and scene in one undo step', () {
      final editor = storyEditor();
      addTearDown(editor.dispose);
      const event = EventProposal(
        id: 'ev1',
        title: 'Regen setzt ein',
        when: 'Gegen 20 Uhr',
        text: 'Alle drängen ins Wartehäuschen.',
        sceneId: 's3',
      );
      final res = applyEventProposal(editor, event);
      expect(res.status, StoryAiApplyStatus.applied);
      final card = editor.card(res.eventId!)!;
      expect(card.title, 'Regen setzt ein');
      expect(card['when'], 'Gegen 20 Uhr');
      expect(card.text, 'Alle drängen ins Wartehäuschen.');
      expect(card.scene, 's3');

      editor.undo();
      expect(editor.card(res.eventId!), isNull);
    });
  });

  group('Summary apply & guards', () {
    test('writes synopsis to concept text field and never overwrites non-empty scene summary', () {
      final editor = MemoryEditor(lakeSource(), isDraft: true);
      addTearDown(editor.dispose);
      editor.updateScene('s1', summary: 'Eigener Text von Hanna.');

      expect(
        applyConceptLogline(editor, 'Ein ruhiger Morgen am See.'),
        StoryAiApplyStatus.applied,
      );
      expect(editor.card(conceptId)!['logline'], 'Ein ruhiger Morgen am See.');

      expect(
        applyConceptSynopsis(editor, 'Anna und Benno reden am Steg.'),
        StoryAiApplyStatus.applied,
      );
      // Must write to 'text', NEVER 'synopsis'.
      expect(editor.card(conceptId)!['text'], 'Anna und Benno reden am Steg.');
      expect(editor.card(conceptId)!.fields.containsKey('synopsis'), isFalse);

      // Non-empty scene summary is NEVER overwritten.
      expect(
        applySceneSummary(editor, 's1', 'KI-Text.'),
        StoryAiApplyStatus.alreadyFilled,
      );
      expect(
        editor.source.scenes.firstWhere((s) => s.id == 's1').summary,
        'Eigener Text von Hanna.',
      );

      // Empty scenes fill in one batch together step; parked scenes skipped.
      editor.parkScene('s3');
      final filled = applyEmptySceneSummaries(editor, const [
        SceneSummaryProposal(sceneId: 's1', summary: 'Ignoriert'),
        SceneSummaryProposal(sceneId: 's2', summary: 'Streit um die Milch.'),
        SceneSummaryProposal(sceneId: 's3', summary: 'Geparkt, ignoriert.'),
      ]);
      expect(filled, 1);
      expect(
        editor.source.scenes.firstWhere((s) => s.id == 's2').summary,
        'Streit um die Milch.',
      );
      expect(
        editor.source.scenes.firstWhere((s) => s.id == 's3').summary,
        isEmpty,
      );

      // Single undo clears the filled scene summary.
      editor.undo();
      expect(
        editor.source.scenes.firstWhere((s) => s.id == 's2').summary,
        isEmpty,
      );

      // Over-limit scene summary refused (not truncated).
      expect(
        applySceneSummary(editor, 's2', 'X' * (storyAiSceneSummaryLimit + 1)),
        StoryAiApplyStatus.tooLong,
      );
    });
  });

  group('B5: Proofread idempotency when replacement contains quote', () {
    test('re-applying "weiß" -> "weiß," and "das" -> "dass" without deltas returns alreadySame and never corrupts text', () {
      final editor = MemoryEditor(lakeSource(), isDraft: true);
      addTearDown(editor.dispose);
      editor.updateBlock('b3', text: 'Ich weiß das es stimmt.');

      const f1 = ProofreadFinding(
        id: 'p-comma',
        sceneId: 's1',
        blockId: 'b3',
        category: ProofreadCategory.grammar,
        quote: 'weiß',
        start: 4,
        end: 8,
        replacement: 'weiß,',
        explanation: 'Komma vor Nebensatz.',
      );
      const f2 = ProofreadFinding(
        id: 'p-dass',
        sceneId: 's1',
        blockId: 'b3',
        category: ProofreadCategory.spelling,
        quote: 'das',
        start: 9,
        end: 12,
        replacement: 'dass',
        explanation: 'Konjunktion mit Doppel-s.',
      );
      const result = ProofreadResult(
        sceneId: 's1',
        inDraft: false,
        findings: [f1, f2],
      );

      // First apply via batch (updates both cleanly).
      final first = applyProofreadFindings(editor, result, [f1, f2]);
      expect(first.statuses['p-comma'], StoryAiApplyStatus.applied);
      expect(first.statuses['p-dass'], StoryAiApplyStatus.applied);
      expect(editor.block('b3').value!.text, 'Ich weiß, dass es stimmt.');

      // Re-applying individually with EMPTY deltas (e.g. after reopening editor):
      // both MUST return alreadySame and leave text untouched!
      final again1 = applyProofreadFinding(editor, result, f1);
      expect(again1.status, StoryAiApplyStatus.alreadySame);
      expect(editor.block('b3').value!.text, 'Ich weiß, dass es stimmt.');

      // Separate single-fix run for "das" -> "dass" at live start=10, applied twice without deltas.
      const f2AtLive = ProofreadFinding(
        id: 'p-dass-live',
        sceneId: 's1',
        blockId: 'b3',
        category: ProofreadCategory.spelling,
        quote: 'das',
        start: 10,
        end: 13,
        replacement: 'dass',
        explanation: 'Konjunktion mit Doppel-s.',
      );
      const liveResult = ProofreadResult(
        sceneId: 's1',
        inDraft: false,
        findings: [f1, f2AtLive],
      );
      final again2 = applyProofreadFinding(editor, liveResult, f2AtLive);
      expect(again2.status, StoryAiApplyStatus.alreadySame);
      expect(editor.block('b3').value!.text, 'Ich weiß, dass es stimmt.');

      // Batch re-apply with empty deltas must also apply 0 and keep text intact.
      final batchAgain = applyProofreadFindings(editor, liveResult, [
        f1,
        f2AtLive,
      ]);
      expect(batchAgain.statuses['p-comma'], StoryAiApplyStatus.alreadySame);
      expect(
        batchAgain.statuses['p-dass-live'],
        StoryAiApplyStatus.alreadySame,
      );
      expect(batchAgain.deltas, isEmpty);
      expect(editor.block('b3').value!.text, 'Ich weiß, dass es stimmt.');
    });

    test('fallback after reopening never corrupts another valid occurrence when replacement is already present', () {
      final editor = MemoryEditor(lakeSource(), isDraft: true);
      addTearDown(editor.dispose);

      // Example 1: "Ich weiß das das stimmt." -> applied weiß->weiß, + das->dass (start 9)
      // -> "Ich weiß, dass das stimmt." -> reopen (empty deltas) must NOT touch "das" at index 15!
      editor.updateBlock('b3', text: 'Ich weiß das das stimmt.');
      const fComma = ProofreadFinding(
        id: 'ex1-comma',
        sceneId: 's1',
        blockId: 'b3',
        category: ProofreadCategory.grammar,
        quote: 'weiß',
        start: 4,
        end: 8,
        replacement: 'weiß,',
        explanation: 'Komma vor Nebensatz.',
      );
      const fDass = ProofreadFinding(
        id: 'ex1-dass',
        sceneId: 's1',
        blockId: 'b3',
        category: ProofreadCategory.spelling,
        quote: 'das',
        start: 9,
        end: 12,
        replacement: 'dass',
        explanation: 'Konjunktion mit Doppel-s.',
      );
      const res1 = ProofreadResult(
        sceneId: 's1',
        inDraft: false,
        findings: [fComma, fDass],
      );
      final applied1 = applyProofreadFindings(editor, res1, [fComma, fDass]);
      expect(applied1.statuses['ex1-comma'], StoryAiApplyStatus.applied);
      expect(applied1.statuses['ex1-dass'], StoryAiApplyStatus.applied);
      expect(editor.block('b3').value!.text, 'Ich weiß, dass das stimmt.');

      // Re-apply single and batch with empty deltas -> outdated, text unchanged!
      final single1 = applyProofreadFinding(editor, res1, fDass);
      expect(single1.status, StoryAiApplyStatus.outdated);
      expect(editor.block('b3').value!.text, 'Ich weiß, dass das stimmt.');
      final batch1 = applyProofreadFindings(editor, res1, [fComma, fDass]);
      expect(batch1.statuses['ex1-comma'], StoryAiApplyStatus.alreadySame);
      expect(batch1.statuses['ex1-dass'], StoryAiApplyStatus.outdated);
      expect(batch1.deltas, isEmpty);
      expect(editor.block('b3').value!.text, 'Ich weiß, dass das stimmt.');

      // Example 2: "Ihr seid hier seid gestern" -> applied seid->seit (start 14)
      // -> "Ihr seid hier seit gestern" -> reopen (empty deltas) must NOT touch valid "seid" at index 4!
      editor.updateBlock('b4', text: 'Ihr seid hier seid gestern.');
      const fSeit = ProofreadFinding(
        id: 'ex2-seit',
        sceneId: 's1',
        blockId: 'b4',
        category: ProofreadCategory.spelling,
        quote: 'seid',
        start: 14,
        end: 18,
        replacement: 'seit',
        explanation: 'Zeitangabe mit t.',
      );
      const res2 = ProofreadResult(
        sceneId: 's1',
        inDraft: false,
        findings: [fSeit],
      );
      expect(
        applyProofreadFinding(editor, res2, fSeit).status,
        StoryAiApplyStatus.applied,
      );
      expect(editor.block('b4').value!.text, 'Ihr seid hier seit gestern.');

      // Re-apply single and batch with empty deltas -> outdated, text unchanged!
      expect(
        applyProofreadFinding(editor, res2, fSeit).status,
        StoryAiApplyStatus.outdated,
      );
      expect(editor.block('b4').value!.text, 'Ihr seid hier seit gestern.');
      final batch2 = applyProofreadFindings(editor, res2, [fSeit]);
      expect(batch2.statuses['ex2-seit'], StoryAiApplyStatus.outdated);
      expect(batch2.deltas, isEmpty);
      expect(editor.block('b4').value!.text, 'Ihr seid hier seit gestern.');
    });
  });
}

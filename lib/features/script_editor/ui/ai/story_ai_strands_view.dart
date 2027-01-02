import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/format.dart';
import '../../../../shared/widgets/notice_bar.dart';
import '../../../../shared/widgets/whole_words.dart';
import '../../domain/planning/scene_plan.dart' show sceneName;
import '../../domain/story/story_book.dart';
import '../../domain/story/story_words.dart';
import '../../domain/story_ai_apply.dart';
import '../../state/story_ai.dart';
import 'story_ai_parts.dart';

/// Displays extracted plot strands, beats, and timeline events with selective
/// undoable adoption into story cards.
class StoryAiStrandsView extends StatelessWidget {
  const StoryAiStrandsView({
    super.key,
    required this.ai,
    required this.run,
    required this.actions,
  });

  final StoryAi ai;
  final StoryAiRun run;
  final StoryAiViewActions actions;

  void _adoptStrand(StrandProposal strand, {required bool withBeats}) {
    final skip = {
      for (final beat in strand.beats)
        if (ai.isBeatAdopted(run, beat.id)) beat.id,
    };
    final res = applyStrandProposal(
      ai.editor,
      strand,
      withBeats: withBeats,
      skipBeatIds: skip,
    );
    if (res.status == StoryAiApplyStatus.applied && res.strandId != null) {
      ai.recordAdoptedStrand(run, strand.id, res.strandId!);
      for (final e in res.beatIds.entries) {
        ai.recordAdoptedBeat(run, e.key, e.value);
      }
      actions.onFeedback(
        withBeats && res.beatIds.isNotEmpty
            ? 'Strang und ${Fmt.count(res.beatIds.length, 'Schritt', 'Schritte')} übernommen'
            : 'Strang übernommen',
        undoable: true,
      );
    } else {
      actions.onFeedback(storyAiApplyMessage(res.status), undoable: false);
    }
  }

  void _adoptBeat(
    StrandProposal strand,
    BeatProposal beat, {
    String? strandId,
  }) {
    final res = applyBeatProposal(
      ai.editor,
      strand,
      beat,
      existingStrandId: strandId,
    );
    if (res.status == StoryAiApplyStatus.applied &&
        res.strandId != null &&
        res.beatId != null) {
      if (ai.adoptedStrandCardId(run, strand.id) == null) {
        ai.recordAdoptedStrand(run, strand.id, res.strandId!);
      }
      ai.recordAdoptedBeat(run, beat.id, res.beatId!);
      actions.onFeedback('Schritt übernommen', undoable: true);
    } else {
      actions.onFeedback(storyAiApplyMessage(res.status), undoable: false);
    }
  }

  void _adoptEvent(EventProposal event) {
    final res = applyEventProposal(ai.editor, event);
    if (res.status == StoryAiApplyStatus.applied && res.eventId != null) {
      ai.recordAdoptedEvent(run, event.id, res.eventId!);
      actions.onFeedback('Ereignis in die Zeitleiste übernommen', undoable: true);
    } else {
      actions.onFeedback(storyAiApplyMessage(res.status), undoable: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final editor = ai.editor;
    final book = StoryBook.of(editor.source);
    final result = run.result as StrandsResult;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        StageSpace.l,
        StageSpace.m,
        StageSpace.l,
        StageSpace.xl,
      ),
      children: [
        if (run.changed)
          const Padding(
            padding: EdgeInsets.only(bottom: StageSpace.m),
            child: NoticeBar(
              'Das Stück wurde seit diesem Lauf geändert.',
              key: ValueKey('ai-run-changed'),
              icon: Icons.history_edu_outlined,
              tone: NoticeTone.neutral,
            ),
          ),
        if (result.strands.isEmpty && result.events.isEmpty)
          const StoryAiEmptyState(
            icon: Icons.timeline_rounded,
            title: 'Keine Stränge oder Ereignisse gefunden',
            detail:
                'Aus dem vorhandenen Text ließen sich keine Vorschläge ableiten.',
          )
        else ...[
          if (result.strands.isNotEmpty) ...[
            Semantics(
              header: true,
              child: const WholeText('Handlungsstränge', style: StageText.section),
            ),
            const SizedBox(height: StageSpace.s),
            for (final strand in result.strands)
              Padding(
                padding: const EdgeInsets.only(bottom: StageSpace.m),
                child: _StrandCard(
                  key: ValueKey('ai-strand-${strand.id}'),
                  ai: ai,
                  run: run,
                  book: book,
                  strand: strand,
                  actions: actions,
                  onAdoptStrand: (withBeats) =>
                      _adoptStrand(strand, withBeats: withBeats),
                  onAdoptBeat: (beat, strandId) =>
                      _adoptBeat(strand, beat, strandId: strandId),
                ),
              ),
          ],
          if (result.events.isNotEmpty) ...[
            if (result.strands.isNotEmpty) const SizedBox(height: StageSpace.s),
            Semantics(
              header: true,
              child: const WholeText('Zeitleiste', style: StageText.section),
            ),
            const SizedBox(height: StageSpace.s),
            for (final event in result.events)
              Padding(
                padding: const EdgeInsets.only(bottom: StageSpace.s),
                child: _EventCard(
                  key: ValueKey('ai-event-${event.id}'),
                  ai: ai,
                  run: run,
                  book: book,
                  event: event,
                  actions: actions,
                  scheme: scheme,
                  onAdopt: () => _adoptEvent(event),
                ),
              ),
          ],
        ],
      ],
    );
  }
}

class _StrandCard extends StatelessWidget {
  const _StrandCard({
    super.key,
    required this.ai,
    required this.run,
    required this.book,
    required this.strand,
    required this.actions,
    required this.onAdoptStrand,
    required this.onAdoptBeat,
  });

  final StoryAi ai;
  final StoryAiRun run;
  final StoryBook book;
  final StrandProposal strand;
  final StoryAiViewActions actions;
  final ValueChanged<bool> onAdoptStrand;
  final void Function(BeatProposal beat, String? strandId) onAdoptBeat;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final adoptedId = ai.adoptedStrandCardId(run, strand.id);
    final existing = adoptedId != null
        ? book.card(adoptedId)
        : findMatchingStrand(book, strand.title);
    final targetStrandId = adoptedId ?? existing?.id;

    final details = [
      ('text', strand.text),
      ('question', strand.question),
      ('stakes', strand.stakes),
      ('conflict', strand.conflict),
      ('outcome', strand.outcome),
    ].where((e) => e.$2.trim().isNotEmpty).toList();

    return StoryAiCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          WholeText(strand.title, style: StageText.rowStrong),
          for (final (field, value) in details) ...[
            const SizedBox(height: StageSpace.xs),
            Text(
              '${cardFieldLabel(field, CardKind.strand)}: $value',
              style: StageText.note.copyWith(color: scheme.onSurface),
            ),
          ],
          const SizedBox(height: StageSpace.s),
          Wrap(
            spacing: StageSpace.s,
            runSpacing: StageSpace.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (adoptedId != null) ...[
                const StoryAiDoneNote('Strang übernommen'),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: () => actions.onOpenRef(cardRef(adoptedId)),
                  child: const Text('Ansehen'),
                ),
              ] else if (existing != null) ...[
                const StoryAiTag('Ähnlicher Strang vorhanden'),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: () => actions.onOpenRef(cardRef(existing.id)),
                  child: const Text('Öffnen'),
                ),
                OutlinedButton(
                  key: ValueKey('ai-strand-apply-${strand.id}'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                  ),
                  onPressed: () => onAdoptStrand(false),
                  child: const Text('Trotzdem anlegen'),
                ),
              ] else ...[
                if (strand.beats.isNotEmpty)
                  FilledButton.tonal(
                    key: ValueKey('ai-strand-apply-all-${strand.id}'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 44),
                    ),
                    onPressed: () => onAdoptStrand(true),
                    child: Text(
                      'Strang & ${Fmt.count(strand.beats.length, 'Schritt', 'Schritte')} übernehmen',
                    ),
                  ),
                OutlinedButton(
                  key: ValueKey('ai-strand-apply-${strand.id}'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                  ),
                  onPressed: () => onAdoptStrand(false),
                  child: Text(
                    strand.beats.isEmpty
                        ? 'Strang übernehmen'
                        : 'Nur Strang',
                  ),
                ),
              ],
            ],
          ),
          if (strand.beats.isNotEmpty) ...[
            Divider(
              height: StageSpace.l,
              color: scheme.outlineVariant.withValues(alpha: .5),
            ),
            for (final (i, beat) in strand.beats.indexed) ...[
              if (i > 0) const SizedBox(height: StageSpace.s),
              _BeatRow(
                ai: ai,
                run: run,
                book: book,
                beat: beat,
                targetStrandId: targetStrandId,
                actions: actions,
                onAdopt: () => onAdoptBeat(beat, targetStrandId),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _BeatRow extends StatelessWidget {
  const _BeatRow({
    required this.ai,
    required this.run,
    required this.book,
    required this.beat,
    required this.targetStrandId,
    required this.actions,
    required this.onAdopt,
  });

  final StoryAi ai;
  final StoryAiRun run;
  final StoryBook book;
  final BeatProposal beat;
  final String? targetStrandId;
  final StoryAiViewActions actions;
  final VoidCallback onAdopt;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final adopted = ai.isBeatAdopted(run, beat.id);
    final existing = !adopted && targetStrandId != null
        ? findMatchingBeat(book, targetStrandId!, beat)
        : null;
    final scene = beat.sceneId == null ? null : book.scene(beat.sceneId!);
    final validScene = scene != null && !scene.parked;
    final stepLabel = beatSteps[beat.step];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(StageSpace.s),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: .35),
        borderRadius: StageRadius.controlAll,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: StageSpace.xs,
            runSpacing: StageSpace.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              WholeText(beat.title, style: StageText.row),
              if (stepLabel != null) StoryAiTag(stepLabel),
            ],
          ),
          if (beat.text.trim().isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              beat.text,
              style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
          const SizedBox(height: StageSpace.xs),
          Wrap(
            spacing: StageSpace.s,
            runSpacing: StageSpace.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (validScene)
                TextButton.icon(
                  style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: () => actions.onJumpScene(scene.id),
                  icon: const Icon(Icons.near_me_outlined, size: 16),
                  label: Text(sceneName(scene)),
                ),
              if (adopted)
                const StoryAiDoneNote('Übernommen')
              else if (existing != null)
                const StoryAiTag('Ähnlicher Schritt vorhanden')
              else
                TextButton(
                  key: ValueKey('ai-beat-apply-${beat.id}'),
                  style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: onAdopt,
                  child: const Text('Schritt übernehmen'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EventCard extends StatelessWidget {
  const _EventCard({
    super.key,
    required this.ai,
    required this.run,
    required this.book,
    required this.event,
    required this.actions,
    required this.scheme,
    required this.onAdopt,
  });

  final StoryAi ai;
  final StoryAiRun run;
  final StoryBook book;
  final EventProposal event;
  final StoryAiViewActions actions;
  final ColorScheme scheme;
  final VoidCallback onAdopt;

  @override
  Widget build(BuildContext context) {
    final adopted = ai.isEventAdopted(run, event.id);
    final existing = adopted ? null : findMatchingEvent(book, event);
    final scene = event.sceneId == null ? null : book.scene(event.sceneId!);
    final validScene = scene != null && !scene.parked;

    return StoryAiCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (event.when.trim().isNotEmpty) ...[
            StoryAiTag(event.when.trim()),
            const SizedBox(height: StageSpace.xs),
          ],
          WholeText(event.title, style: StageText.rowStrong),
          if (event.text.trim().isNotEmpty) ...[
            const SizedBox(height: StageSpace.xs),
            Text(
              event.text,
              style: StageText.note.copyWith(color: scheme.onSurface),
            ),
          ],
          const SizedBox(height: StageSpace.xs),
          Wrap(
            spacing: StageSpace.s,
            runSpacing: StageSpace.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (validScene)
                TextButton.icon(
                  style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: () => actions.onJumpScene(scene.id),
                  icon: const Icon(Icons.near_me_outlined, size: 16),
                  label: Text(sceneName(scene)),
                ),
              if (adopted)
                const StoryAiDoneNote('Übernommen')
              else if (existing != null) ...[
                const StoryAiTag('Schon in der Zeitleiste'),
                TextButton(
                  key: ValueKey('ai-event-apply-${event.id}'),
                  style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: onAdopt,
                  child: const Text('Trotzdem übernehmen'),
                ),
              ] else
                FilledButton.tonal(
                  key: ValueKey('ai-event-apply-${event.id}'),
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: onAdopt,
                  child: const Text('Übernehmen'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

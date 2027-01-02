import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/format.dart';
import '../../../../shared/widgets/notice_bar.dart';
import '../../../../shared/widgets/whole_words.dart';
import '../../domain/planning/scene_plan.dart' show sceneName;
import '../../domain/script_source.dart';
import '../../domain/story/story_card.dart';
import '../../domain/story_ai_apply.dart';
import '../../state/story_ai.dart';
import 'story_ai_parts.dart';

/// Displays generated play and scene summaries as raw material: copyable and
/// selectively adoptable into `concept` (`logline` / `text`) and empty
/// `scene.summary` fields (never overwriting existing scene summaries).
class StoryAiSummaryView extends StatelessWidget {
  const StoryAiSummaryView({
    super.key,
    required this.ai,
    required this.run,
    required this.actions,
  });

  final StoryAi ai;
  final StoryAiRun run;
  final StoryAiViewActions actions;

  void _copy(String text, [String label = 'Kopiert']) {
    unawaited(Clipboard.setData(ClipboardData(text: text)));
    actions.onFeedback(label, undoable: false);
  }

  void _adoptLogline(String logline) {
    final status = applyConceptLogline(ai.editor, logline);
    if (status == StoryAiApplyStatus.applied) {
      actions.onFeedback('„In einem Satz“ übernommen', undoable: true);
    } else {
      actions.onFeedback(storyAiApplyMessage(status), undoable: false);
    }
  }

  void _adoptSynopsis(String synopsis, {bool append = false}) {
    final status = applyConceptSynopsis(ai.editor, synopsis, append: append);
    if (status == StoryAiApplyStatus.applied) {
      actions.onFeedback('Exposé übernommen', undoable: true);
    } else {
      actions.onFeedback(storyAiApplyMessage(status), undoable: false);
    }
  }

  void _adoptScene(String sceneId, String summary) {
    final status = applySceneSummary(ai.editor, sceneId, summary);
    if (status == StoryAiApplyStatus.applied) {
      actions.onFeedback('Szenen-Inhalt übernommen', undoable: true);
    } else {
      actions.onFeedback(storyAiApplyMessage(status), undoable: false);
    }
  }

  void _fillEmptyScenes(List<SceneSummaryProposal> scenes) {
    final count = applyEmptySceneSummaries(ai.editor, scenes);
    if (count > 0) {
      actions.onFeedback(
        '${Fmt.count(count, 'Szenen-Inhalt', 'Szenen-Inhalte')} übernommen',
        undoable: true,
      );
    } else {
      actions.onFeedback(
        'Alle Szenen haben bereits einen Inhalt.',
        undoable: false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final editor = ai.editor;
    final result = run.result as SummaryResult;
    final scenesById = {for (final s in editor.source.scenes) s.id: s};
    final concept = editor.card(conceptId);
    final hasAny =
        result.logline.trim().isNotEmpty ||
        result.synopsis.trim().isNotEmpty ||
        result.scenes.isNotEmpty;

    final emptyReady = [
      for (final item in result.scenes)
        if (checkSceneSummary(editor, item.sceneId, item.summary) ==
            StoryAiApplyStatus.applied)
          item,
    ];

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
        if (!hasAny)
          const StoryAiEmptyState(
            icon: Icons.summarize_outlined,
            title: 'Keine Zusammenfassung erstellt',
            detail: 'Es gab keinen Text zum Zusammenfassen.',
          )
        else ...[
          Padding(
            padding: const EdgeInsets.only(bottom: StageSpace.m),
            child: Wrap(
              spacing: StageSpace.s,
              runSpacing: StageSpace.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Rohstoff zum Weiterbearbeiten.',
                  style: StageText.note.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                OutlinedButton.icon(
                  key: const ValueKey('ai-summary-copy-all'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                  ),
                  onPressed: () => _copy(
                    formatSummaryAsText(editor.source, result),
                    'Zusammenfassung kopiert',
                  ),
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('Alles kopieren'),
                ),
              ],
            ),
          ),
          if (result.logline.trim().isNotEmpty) ...[
            _ConceptCard(
              key: const ValueKey('ai-summary-logline'),
              title: 'In einem Satz',
              proposed: result.logline.trim(),
              existing: (concept?['logline'] ?? '').trim(),
              status: checkConceptField(editor, 'logline', result.logline),
              appendStatus: null,
              onCopy: () => _copy(result.logline.trim()),
              onAdopt: () => _adoptLogline(result.logline),
              onAppend: null,
            ),
            const SizedBox(height: StageSpace.s),
          ],
          if (result.synopsis.trim().isNotEmpty) ...[
            _ConceptCard(
              key: const ValueKey('ai-summary-synopsis'),
              title: 'Exposé',
              proposed: result.synopsis.trim(),
              existing: (concept?['text'] ?? '').trim(),
              status: checkConceptField(editor, 'text', result.synopsis),
              appendStatus: (concept?['text'] ?? '').trim().isNotEmpty
                  ? checkConceptField(
                      editor,
                      'text',
                      result.synopsis,
                      append: true,
                    )
                  : null,
              onCopy: () => _copy(result.synopsis.trim()),
              onAdopt: () => _adoptSynopsis(result.synopsis),
              onAppend: () => _adoptSynopsis(result.synopsis, append: true),
            ),
            const SizedBox(height: StageSpace.m),
          ],
          if (result.scenes.isNotEmpty) ...[
            Wrap(
              spacing: StageSpace.s,
              runSpacing: StageSpace.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Semantics(
                  header: true,
                  child: const WholeText('Szenen', style: StageText.section),
                ),
                if (emptyReady.length >= 2)
                  FilledButton.tonal(
                    key: const ValueKey('ai-summary-fill-empty'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 44),
                    ),
                    onPressed: () => _fillEmptyScenes(result.scenes),
                    child: Text(
                      'Alle ${emptyReady.length} leeren Szenen ausfüllen',
                    ),
                  ),
              ],
            ),
            const SizedBox(height: StageSpace.s),
            for (final item in result.scenes)
              Padding(
                padding: const EdgeInsets.only(bottom: StageSpace.s),
                child: _SceneSummaryCard(
                  key: ValueKey('ai-summary-scene-${item.sceneId}'),
                  scene: scenesById[item.sceneId],
                  proposal: item,
                  status: checkSceneSummary(editor, item.sceneId, item.summary),
                  onCopy: () => _copy(item.summary.trim()),
                  onAdopt: () => _adoptScene(item.sceneId, item.summary),
                  onJump: scenesById[item.sceneId] == null
                      ? null
                      : () => actions.onJumpScene(item.sceneId),
                ),
              ),
          ],
        ],
      ],
    );
  }
}

class _ConceptCard extends StatelessWidget {
  const _ConceptCard({
    super.key,
    required this.title,
    required this.proposed,
    required this.existing,
    required this.status,
    required this.appendStatus,
    required this.onCopy,
    required this.onAdopt,
    required this.onAppend,
  });

  final String title, proposed, existing;
  final StoryAiApplyStatus status;
  final StoryAiApplyStatus? appendStatus;
  final VoidCallback onCopy, onAdopt;
  final VoidCallback? onAppend;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return StoryAiCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          WholeText(title, style: StageText.rowStrong),
          const SizedBox(height: StageSpace.xs),
          if (existing.isNotEmpty &&
              status != StoryAiApplyStatus.alreadySame) ...[
            Text(
              'Bisher: $existing',
              style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: StageSpace.xs),
          ],
          Text(proposed, style: StageText.row),
          const SizedBox(height: StageSpace.s),
          Wrap(
            spacing: StageSpace.s,
            runSpacing: StageSpace.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (status == StoryAiApplyStatus.alreadySame)
                const StoryAiDoneNote('Steht schon im Stoff')
              else if (status == StoryAiApplyStatus.applied &&
                  existing.isEmpty)
                FilledButton.tonal(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: onAdopt,
                  child: const Text('In Stoff übernehmen'),
                )
              else if (status == StoryAiApplyStatus.applied) ...[
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                  ),
                  onPressed: onAdopt,
                  child: const Text('Ersetzen'),
                ),
                if (onAppend != null &&
                    appendStatus == StoryAiApplyStatus.applied)
                  TextButton(
                    style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                    onPressed: onAppend,
                    child: const Text('Ergänzen'),
                  ),
              ] else
                Text(
                  storyAiApplyMessage(status),
                  style: StageText.note.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              TextButton.icon(
                style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: onCopy,
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Kopieren'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SceneSummaryCard extends StatelessWidget {
  const _SceneSummaryCard({
    super.key,
    required this.scene,
    required this.proposal,
    required this.status,
    required this.onCopy,
    required this.onAdopt,
    required this.onJump,
  });

  final SourceScene? scene;
  final SceneSummaryProposal proposal;
  final StoryAiApplyStatus status;
  final VoidCallback onCopy, onAdopt;
  final VoidCallback? onJump;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final heading = scene == null ? 'Gelöschte Szene' : sceneName(scene!);
    final existing = scene?.summary.trim() ?? '';

    return StoryAiCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: WholeText(heading, style: StageText.rowStrong)),
              if (onJump != null)
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: onJump,
                  child: const Text('Zeigen'),
                ),
            ],
          ),
          if (existing.isNotEmpty &&
              status != StoryAiApplyStatus.alreadySame) ...[
            const SizedBox(height: StageSpace.xs),
            Text(
              'Bisher: $existing',
              style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
          const SizedBox(height: StageSpace.xs),
          Text(proposal.summary.trim(), style: StageText.row),
          const SizedBox(height: StageSpace.s),
          Wrap(
            spacing: StageSpace.s,
            runSpacing: StageSpace.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (status == StoryAiApplyStatus.applied)
                FilledButton.tonal(
                  key: ValueKey('ai-summary-apply-${proposal.sceneId}'),
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: onAdopt,
                  child: const Text('Übernehmen'),
                )
              else if (status == StoryAiApplyStatus.alreadySame)
                const StoryAiDoneNote('Steht schon an der Szene')
              else if (status == StoryAiApplyStatus.alreadyFilled)
                Text(
                  'Szene hat schon eigenen Inhalt',
                  style: StageText.note.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                )
              else
                Text(
                  storyAiApplyMessage(status),
                  style: StageText.note.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              TextButton.icon(
                key: ValueKey('ai-summary-copy-${proposal.sceneId}'),
                style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: onCopy,
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Kopieren'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

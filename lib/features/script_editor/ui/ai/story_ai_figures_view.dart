import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/widgets/notice_bar.dart';
import '../../../../shared/widgets/whole_words.dart';
import '../../domain/script_editor.dart';
import '../../domain/story/story_book.dart';
import '../../domain/story/story_words.dart';
import '../../domain/story_ai_apply.dart';
import '../../state/story_ai.dart';
import 'story_ai_parts.dart';

/// Displays extracted character facts per figure compared against live figure
/// card fields, with selective undoable per-field adoption.
class StoryAiFiguresView extends StatelessWidget {
  const StoryAiFiguresView({
    super.key,
    required this.ai,
    required this.run,
    required this.actions,
  });

  final StoryAi ai;
  final StoryAiRun run;
  final StoryAiViewActions actions;

  void _adopt(
    FigureProposal proposal,
    FigureFieldSuggestion suggestion, {
    bool append = false,
  }) {
    final status = applyFigureSuggestion(
      ai.editor,
      proposal,
      suggestion,
      append: append,
    );
    if (status == StoryAiApplyStatus.applied) {
      final label = cardFieldLabel(suggestion.field, CardKind.figure);
      actions.onFeedback(
        '$label für ${proposal.name} übernommen',
        undoable: true,
      );
    } else {
      actions.onFeedback(storyAiApplyMessage(status), undoable: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final result = run.result as FiguresResult;
    final proposals = [
      for (final fig in result.figures)
        if (fig.suggestions.any(
          (s) => allowedFigureAiFields.contains(s.field),
        ))
          fig,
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
        if (proposals.isEmpty)
          const StoryAiEmptyState(
            icon: Icons.badge_outlined,
            title: 'Keine Steckbrief-Vorschläge gefunden',
            detail:
                'Aus dem vorhandenen Text ließen sich keine belegten Angaben '
                'ableiten.',
          )
        else
          for (final proposal in proposals)
            Padding(
              padding: const EdgeInsets.only(bottom: StageSpace.m),
              child: _FigureCard(
                key: ValueKey(
                  'ai-figure-${proposal.roleId ?? proposal.name}',
                ),
                ai: ai,
                proposal: proposal,
                actions: actions,
                onAdopt: _adopt,
                scheme: scheme,
              ),
            ),
      ],
    );
  }
}

class _FigureCard extends StatelessWidget {
  const _FigureCard({
    super.key,
    required this.ai,
    required this.proposal,
    required this.actions,
    required this.onAdopt,
    required this.scheme,
  });

  final StoryAi ai;
  final FigureProposal proposal;
  final StoryAiViewActions actions;
  final void Function(
    FigureProposal proposal,
    FigureFieldSuggestion suggestion, {
    bool append,
  })
  onAdopt;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final editor = ai.editor;
    final existing = resolveFigureForProposal(editor, proposal);
    final suggestions = [
      for (final s in proposal.suggestions)
        if (allowedFigureAiFields.contains(s.field)) s,
    ];

    return StoryAiCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    WholeText(proposal.name, style: StageText.section),
                    if (existing == null)
                      Text(
                        'Wird als Figur im Story-Bereich angelegt (noch keine '
                        'Rolle im Stück).',
                        style: StageText.note.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              if (existing != null)
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: () => actions.onOpenRef(existing.ref),
                  child: const Text('Zum Steckbrief'),
                ),
            ],
          ),
          const SizedBox(height: StageSpace.s),
          for (final (i, s) in suggestions.indexed) ...[
            if (i > 0)
              Divider(
                height: StageSpace.l,
                color: scheme.outlineVariant.withValues(alpha: .5),
              ),
            _SuggestionRow(
              editor: editor,
              proposal: proposal,
              existing: existing,
              suggestion: s,
              actions: actions,
              onAdopt: ({bool append = false}) =>
                  onAdopt(proposal, s, append: append),
            ),
          ],
        ],
      ),
    );
  }
}

class _SuggestionRow extends StatelessWidget {
  const _SuggestionRow({
    required this.editor,
    required this.proposal,
    required this.existing,
    required this.suggestion,
    required this.actions,
    required this.onAdopt,
  });

  final ScriptEditor editor;
  final FigureProposal proposal;
  final Figure? existing;
  final FigureFieldSuggestion suggestion;
  final StoryAiViewActions actions;
  final void Function({bool append}) onAdopt;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = cardFieldLabel(suggestion.field, CardKind.figure);
    final current = existing?[suggestion.field].trim() ?? '';
    final replaceStatus = checkFigureSuggestion(editor, proposal, suggestion);
    final appendStatus =
        current.isNotEmpty && canAppendFigureField(suggestion.field)
        ? checkFigureSuggestion(editor, proposal, suggestion, append: true)
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WholeText(
          label,
          style: StageText.note.copyWith(
            fontWeight: FontWeight.w700,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        if (current.isNotEmpty &&
            replaceStatus != StoryAiApplyStatus.alreadySame) ...[
          Text(
            'Bisher: $current',
            style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 4),
        ],
        Text(suggestion.value, style: StageText.row),
        if (suggestion.evidence.isNotEmpty) ...[
          const SizedBox(height: StageSpace.xs),
          for (final place in suggestion.evidence)
            StoryAiPlaceButton(
              editor: editor,
              place: place,
              actions: actions,
            ),
        ],
        const SizedBox(height: StageSpace.xs),
        Wrap(
          spacing: StageSpace.s,
          runSpacing: StageSpace.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (replaceStatus == StoryAiApplyStatus.alreadySame)
              const StoryAiDoneNote('Steht schon im Steckbrief')
            else if (replaceStatus == StoryAiApplyStatus.applied &&
                current.isEmpty)
              FilledButton.tonal(
                key: ValueKey(
                  'ai-figure-apply-${proposal.roleId ?? proposal.name}-${suggestion.field}',
                ),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: () => onAdopt(),
                child: const Text('Übernehmen'),
              )
            else if (replaceStatus == StoryAiApplyStatus.applied) ...[
              OutlinedButton(
                key: ValueKey(
                  'ai-figure-replace-${proposal.roleId ?? proposal.name}-${suggestion.field}',
                ),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 44),
                ),
                onPressed: () => onAdopt(),
                child: const Text('Ersetzen'),
              ),
              if (appendStatus == StoryAiApplyStatus.applied)
                TextButton(
                  key: ValueKey(
                    'ai-figure-append-${proposal.roleId ?? proposal.name}-${suggestion.field}',
                  ),
                  style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: () => onAdopt(append: true),
                  child: const Text('Ergänzen'),
                ),
            ] else
              Text(
                storyAiApplyMessage(replaceStatus),
                style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
              ),
          ],
        ),
      ],
    );
  }
}

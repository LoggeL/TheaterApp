import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/format.dart';
import '../../../../shared/widgets/notice_bar.dart';
import '../../../../shared/widgets/whole_words.dart';
import '../../domain/planning/scene_plan.dart' show sceneName;
import '../../domain/script_source.dart';
import '../../domain/story_ai_apply.dart';
import '../../state/story_ai.dart';
import '../actions/line_actions.dart';
import '../panels/panel_parts.dart';
import '../planning/planning_parts.dart' show hasKeyboard;
import 'story_ai_parts.dart';

/// Displays Lektorat findings for one scene with safe, undoable individual
/// (and optional multi-selected) typo/grammar adoption.
class StoryAiProofreadView extends StatefulWidget {
  const StoryAiProofreadView({
    super.key,
    required this.ai,
    required this.run,
    required this.playedScenes,
    required this.onSelectScene,
    required this.actions,
  });

  final StoryAi ai;
  final StoryAiRun run;
  final List<SourceScene> playedScenes;
  final ValueChanged<String> onSelectScene;
  final StoryAiViewActions actions;

  @override
  State<StoryAiProofreadView> createState() => _StoryAiProofreadViewState();
}

class _StoryAiProofreadViewState extends State<StoryAiProofreadView> {
  bool _showDismissed = false;
  bool _selecting = false;
  final _selected = <String>{};

  ProofreadResult get _result => widget.run.result as ProofreadResult;

  @override
  void didUpdateWidget(StoryAiProofreadView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.ai.runIdOf(oldWidget.run) != widget.ai.runIdOf(widget.run)) {
      _showDismissed = false;
      _selecting = false;
      _selected.clear();
    }
  }

  static (String label, Color Function(Brightness) color) _categoryLook(
    ProofreadCategory category,
  ) => switch (category) {
    ProofreadCategory.spelling => ('Rechtschreibung', StageTheme.redTone.of),
    ProofreadCategory.grammar => ('Grammatik', StageTheme.amberTone.of),
    ProofreadCategory.repetition => (
      'Wortwiederholung',
      StageTheme.neutralTone.of,
    ),
  };

  void _applyOne(ProofreadFinding finding) {
    final deltas = widget.ai.proofreadDeltasFor(widget.run, _result, finding);
    final outcome = applyProofreadFinding(
      widget.ai.editor,
      _result,
      finding,
      deltas: deltas,
    );
    if (outcome.status == StoryAiApplyStatus.applied && outcome.delta != null) {
      widget.ai.recordProofreadApplied(
        widget.run,
        _result,
        finding,
        outcome.delta!,
      );
      _selected.remove(finding.id);
      widget.actions.onFeedback('Änderung übernommen', undoable: true);
    } else {
      widget.actions.onFeedback(
        storyAiApplyMessage(outcome.status),
        undoable: false,
      );
    }
  }

  void _applySelected(List<ProofreadFinding> chosen) {
    if (chosen.isEmpty) return;
    final outcome = applyProofreadFindings(
      widget.ai.editor,
      _result,
      chosen,
      existingDeltas: widget.ai.allProofreadDeltas(widget.run),
    );
    final appliedIds = [
      for (final e in outcome.statuses.entries)
        if (e.value == StoryAiApplyStatus.applied) e.key,
    ];
    if (appliedIds.isNotEmpty) {
      widget.ai.recordProofreadBatchApplied(
        widget.run,
        appliedIds,
        outcome.deltas,
      );
      setState(() {
        _selected.removeAll(appliedIds);
        if (_selected.isEmpty) _selecting = false;
      });
      widget.actions.onFeedback(
        '${Fmt.count(appliedIds.length, 'Änderung', 'Änderungen')} übernommen',
        undoable: true,
      );
    } else {
      final first = outcome.statuses.values.firstOrNull;
      widget.actions.onFeedback(
        storyAiApplyMessage(first ?? StoryAiApplyStatus.outdated),
        undoable: false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final editor = widget.ai.editor;
    final liveTargets = <Listenable>[
      if (_result.inDraft)
        editor.draft(_result.sceneId)
      else
        for (final id in {for (final f in _result.findings) ?f.blockId})
          editor.block(id),
    ];
    return ListenableBuilder(
      listenable: Listenable.merge(liveTargets),
      builder: (context, _) => _buildList(context),
    );
  }

  Widget _buildList(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final ai = widget.ai, editor = ai.editor;
    final currentScene = widget.playedScenes
        .where((s) => s.id == _result.sceneId)
        .firstOrNull;
    final findings = _result.findings;
    final dismissed = [
      for (final f in findings)
        if (ai.isDismissed(widget.run, f.id)) f,
    ];
    final visible = [
      for (final f in findings)
        if (_showDismissed || !ai.isDismissed(widget.run, f.id)) f,
    ];

    final applicable = <ProofreadFinding>[];
    for (final f in visible) {
      if (ai.isProofreadApplied(widget.run, f.id) ||
          ai.isDismissed(widget.run, f.id) ||
          !f.canSuggestFix) {
        continue;
      }
      final check = checkProofreadFinding(
        editor,
        _result,
        f,
        deltas: ai.proofreadDeltasFor(widget.run, _result, f),
      );
      if (check.status == StoryAiApplyStatus.applied) applicable.add(f);
    }
    final selectedReady = [
      for (final f in applicable)
        if (_selected.contains(f.id)) f,
    ];

    final hasTopBar =
        widget.playedScenes.length > 1 || applicable.length >= 2;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasTopBar)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              StageSpace.l,
              StageSpace.m,
              StageSpace.l,
              StageSpace.xs,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.playedScenes.length > 1)
                  Row(
                    children: [
                      Expanded(
                        child: MoreButton(
                          key: const ValueKey('ai-proofread-scene-picker'),
                          title: 'Szene wählen',
                          touch: !hasKeyboard,
                          actions: () => [
                            for (final scene in widget.playedScenes)
                              DeskAction(
                                Icons.article_outlined,
                                sceneName(scene),
                                () => widget.onSelectScene(scene.id),
                                checked: scene.id == _result.sceneId,
                              ),
                          ],
                          button: (focus, open) => OutlinedButton(
                            focusNode: focus,
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              alignment: AlignmentDirectional.centerStart,
                            ),
                            onPressed: open,
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    currentScene == null
                                        ? 'Szene wählen'
                                        : sceneName(currentScene),
                                    textAlign: TextAlign.start,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: StageSpace.xs),
                                const Icon(Icons.expand_more_rounded, size: 18),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                if (applicable.length >= 2)
                  Padding(
                    padding: EdgeInsets.only(
                      top: widget.playedScenes.length > 1 ? StageSpace.xs : 0,
                    ),
                    child: Wrap(
                      spacing: StageSpace.s,
                      runSpacing: StageSpace.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        TextButton(
                          key: const ValueKey('ai-proofread-select-toggle'),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 44),
                          ),
                          onPressed: () => setState(() {
                            _selecting = !_selecting;
                            if (!_selecting) _selected.clear();
                          }),
                          child: Text(
                            _selecting ? 'Auswahl beenden' : 'Mehrere wählen',
                          ),
                        ),
                        if (_selecting && selectedReady.isNotEmpty)
                          FilledButton.tonal(
                            key: const ValueKey('ai-proofread-apply-selected'),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 44),
                            ),
                            onPressed: () => _applySelected(selectedReady),
                            child: Text(
                              'Auswahl übernehmen (${selectedReady.length})',
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              StageSpace.l,
              hasTopBar ? StageSpace.s : StageSpace.m,
              StageSpace.l,
              StageSpace.xl,
            ),
            children: [
              if (widget.run.changed)
                const Padding(
                  padding: EdgeInsets.only(bottom: StageSpace.m),
                  child: NoticeBar(
                    'Der Text der Szene wurde seit diesem Lauf geändert.',
                    key: ValueKey('ai-run-changed'),
                    icon: Icons.history_edu_outlined,
                    tone: NoticeTone.neutral,
                  ),
                ),
              if (findings.isEmpty)
                const StoryAiEmptyState(
                  icon: Icons.check_circle_outline_rounded,
                  title: 'Keine Auffälligkeiten gefunden',
                  detail:
                      'In dieser Szene ist dem Lektorat nichts aufgefallen.',
                )
              else if (visible.isEmpty)
                StoryAiEmptyState(
                  icon: Icons.visibility_off_outlined,
                  title: 'Alle Hinweise ausgeblendet',
                  detail:
                      '${Fmt.count(dismissed.length, 'Hinweis', 'Hinweise')} '
                      'ausgeblendet.',
                )
              else
                for (final finding in visible)
                  Padding(
                    padding: const EdgeInsets.only(bottom: StageSpace.s),
                    child: _ProofreadCard(
                      key: ValueKey('ai-proofread-${finding.id}'),
                      ai: ai,
                      run: widget.run,
                      result: _result,
                      finding: finding,
                      categoryLook: _categoryLook(finding.category),
                      selecting: _selecting,
                      selected: _selected.contains(finding.id),
                      onToggleSelected: (checked) => setState(() {
                        if (checked) {
                          _selected.add(finding.id);
                        } else {
                          _selected.remove(finding.id);
                        }
                      }),
                      onApply: () => _applyOne(finding),
                      actions: widget.actions,
                    ),
                  ),
              if (dismissed.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: StageSpace.s),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: () =>
                          setState(() => _showDismissed = !_showDismissed),
                      child: Text(
                        _showDismissed
                            ? 'Ausgeblendete wieder verbergen'
                            : '${Fmt.count(dismissed.length, 'Hinweis', 'Hinweise')} '
                                  'ausgeblendet · anzeigen',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ProofreadCard extends StatelessWidget {
  const _ProofreadCard({
    super.key,
    required this.ai,
    required this.run,
    required this.result,
    required this.finding,
    required this.categoryLook,
    required this.selecting,
    required this.selected,
    required this.onToggleSelected,
    required this.onApply,
    required this.actions,
  });

  final StoryAi ai;
  final StoryAiRun run;
  final ProofreadResult result;
  final ProofreadFinding finding;
  final (String, Color Function(Brightness)) categoryLook;
  final bool selecting, selected;
  final ValueChanged<bool> onToggleSelected;
  final VoidCallback onApply;
  final StoryAiViewActions actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final editor = ai.editor;
    final applied = ai.isProofreadApplied(run, finding.id);
    final dismissed = ai.isDismissed(run, finding.id);
    final deltas = ai.proofreadDeltasFor(run, result, finding);
    final check = !applied && finding.canSuggestFix
        ? checkProofreadFinding(editor, result, finding, deltas: deltas)
        : null;
    final canApplyNow = check?.status == StoryAiApplyStatus.applied;

    final place = StoryAiPlace(
      sceneId: finding.sceneId,
      blockId: result.inDraft ? null : finding.blockId,
      quote: finding.quote,
    );
    final (catLabel, catColor) = categoryLook;

    return StoryAiCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (selecting && canApplyNow)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: StageSpace.xs),
                  child: Checkbox(
                    key: ValueKey('ai-proofread-check-${finding.id}'),
                    value: selected,
                    onChanged: (v) => onToggleSelected(v ?? false),
                  ),
                ),
              Flexible(
                child: StoryAiTag(catLabel, color: catColor(theme.brightness)),
              ),
              const SizedBox(width: StageSpace.s),
              if (dismissed)
                TextButton(
                  onPressed: () => ai.restoreItem(run, finding.id),
                  child: const Text('Wieder zeigen'),
                ),
            ],
          ),
          const SizedBox(height: StageSpace.s),
          if (finding.quote.isNotEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(StageSpace.s),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: .45),
                borderRadius: StageRadius.controlAll,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    finding.quote,
                    style: StageText.row.copyWith(
                      decoration: finding.replacement != null
                          ? TextDecoration.lineThrough
                          : null,
                      color: finding.replacement != null
                          ? scheme.onSurfaceVariant
                          : scheme.onSurface,
                    ),
                  ),
                  if (finding.replacement case final repl?) ...[
                    const SizedBox(height: 4),
                    Text(
                      repl,
                      style: StageText.rowStrong.copyWith(
                        color: StageTheme.tintedLabel(
                          StageTheme.green,
                          theme.brightness,
                          minimum: 4.5,
                        ).foreground,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          if (finding.explanation.isNotEmpty) ...[
            const SizedBox(height: StageSpace.s),
            WholeText(
              finding.explanation,
              style: StageText.note.copyWith(color: scheme.onSurface),
            ),
          ],
          const SizedBox(height: StageSpace.xs),
          StoryAiPlaceButton(
            editor: editor,
            place: place,
            actions: actions,
            start: finding.start,
          ),
          const SizedBox(height: StageSpace.xs),
          Wrap(
            spacing: StageSpace.s,
            runSpacing: StageSpace.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (applied)
                const StoryAiDoneNote('Übernommen')
              else if (canApplyNow)
                FilledButton.tonal(
                  key: ValueKey('ai-proofread-apply-${finding.id}'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 44),
                  ),
                  onPressed: onApply,
                  child: const Text('Übernehmen'),
                )
              else if (check != null)
                Text(
                  storyAiApplyMessage(check.status),
                  style: StageText.note.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                )
              else if (finding.ambiguous)
                Text(
                  'Mehrdeutige Stelle — bitte direkt im Text prüfen.',
                  style: StageText.note.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                )
              else if (finding.category == ProofreadCategory.repetition)
                Text(
                  'Nur als Hinweis — kein automatischer Ersatz.',
                  style: StageText.note.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                )
              else
                Text(
                  'Bitte direkt im Text prüfen.',
                  style: StageText.note.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              if (!applied && !dismissed)
                TextButton(
                  key: ValueKey('ai-proofread-dismiss-${finding.id}'),
                  style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: () => ai.dismissItem(run, finding.id),
                  child: const Text('Ausblenden'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

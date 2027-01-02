import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/layout/breakpoints.dart';
import '../../../../shared/widgets/notice_bar.dart';
import '../../../../shared/widgets/row_sheet.dart';
import '../../../../shared/widgets/whole_words.dart';
import '../../domain/planning/scene_plan.dart' show sceneName;
import '../../domain/script_source.dart';
import '../../state/story_ai.dart';
import '../actions/line_actions.dart';
import '../panels/panel_parts.dart';
import '../planning/planning_parts.dart' show hasKeyboard;
import 'story_ai_figures_view.dart';
import 'story_ai_logic_view.dart';
import 'story_ai_parts.dart';
import 'story_ai_proofread_view.dart';
import 'story_ai_strands_view.dart';
import 'story_ai_summary_view.dart';

/// Opens the responsive KI-Hilfe dialog (centered dialog on wide windows,
/// full-screen dialog on compact phones, matching `structure_preview.dart`).
Future<void> showStoryAiSheet(
  BuildContext context, {
  required StoryAi ai,
  required String? initialSceneId,
  required StoryAiViewActions actions,
  required VoidCallback onUndo,
  StoryAiRun? initialRun,
  void Function(BuildContext dialogContext)? onDialogContext,
}) {
  final size = MediaQuery.sizeOf(context);
  return showDialog<void>(
    context: context,
    useRootNavigator: false,
    builder: (dialogContext) {
      onDialogContext?.call(dialogContext);
      final sheet = _StoryAiDialogBody(
        ai: ai,
        initialSceneId: initialSceneId,
        actions: actions,
        onUndo: onUndo,
        initialRun: initialRun,
      );
      return size.width < Breakpoints.compact
          ? Dialog.fullscreen(child: SafeArea(child: sheet))
          : Dialog(
              clipBehavior: Clip.antiAlias,
              child: SizedBox(
                width: 720,
                height: math.min(size.height * .88, 860),
                child: sheet,
              ),
            );
    },
  );
}

class _StoryAiDialogBody extends StatefulWidget {
  const _StoryAiDialogBody({
    required this.ai,
    required this.initialSceneId,
    required this.actions,
    required this.onUndo,
    this.initialRun,
  });

  final StoryAi ai;
  final String? initialSceneId;
  final StoryAiViewActions actions;
  final VoidCallback onUndo;
  final StoryAiRun? initialRun;

  @override
  State<_StoryAiDialogBody> createState() => _StoryAiDialogBodyState();
}

class _StoryAiDialogBodyState extends State<_StoryAiDialogBody> {
  static const _patience = Duration(seconds: 30);

  StoryAiRun? _viewing;
  bool _loadingResult = false;
  String? _proofreadSceneId;

  /// Inline status message inside the dialog (SnackBars sit behind dialogs).
  ({String message, bool undoable})? _feedback;

  Timer? _patienceTimer;
  bool _longRun = false;
  String? _timedJobId;

  StoryAi get _ai => widget.ai;

  List<SourceScene> get _playedScenes => [
    for (final scene in _ai.editor.source.scenes)
      if (!scene.parked) scene,
  ];

  String? _resolveProofreadScene(String? preferred) {
    final played = _playedScenes;
    if (played.isEmpty) return null;
    if (preferred != null && played.any((s) => s.id == preferred)) {
      return preferred;
    }
    return played.first.id;
  }

  /// Tracks the previous running state so we transition smoothly to the new
  /// result when a job finishes while this dialog is open.
  bool _wasRunning = false;
  StoryAiAction? _runningAction;
  String? _runningSceneId;

  @override
  void initState() {
    super.initState();
    _viewing = widget.initialRun;
    _proofreadSceneId = _resolveProofreadScene(
      widget.initialRun?.sceneId ?? widget.initialSceneId,
    );
    _wasRunning = _ai.isRunning;
    _runningAction = _ai.activeAction;
    _runningSceneId = _ai.activeSceneId;
    _syncPatience();
    _ai.addListener(_onAiChanged);
  }

  @override
  void dispose() {
    _patienceTimer?.cancel();
    _ai.removeListener(_onAiChanged);
    super.dispose();
  }

  void _onAiChanged() {
    if (!mounted) return;
    _syncPatience();
    final nowRunning = _ai.isRunning;
    if (_wasRunning && !nowRunning && _ai.error == null) {
      final finishedAction = _runningAction;
      final finishedScene = _runningSceneId;
      if (finishedAction != null) {
        final done = _ai.cachedRun(finishedAction, sceneId: finishedScene);
        if (done != null) {
          _viewing = done;
          if (done.sceneId != null) {
            _proofreadSceneId = _resolveProofreadScene(done.sceneId);
          }
          _loadingResult = false;
        }
      }
    }
    _wasRunning = nowRunning;
    if (nowRunning) {
      _runningAction = _ai.activeAction;
      _runningSceneId = _ai.activeSceneId;
    } else {
      _runningAction = null;
      _runningSceneId = null;
    }
    setState(() {});
  }

  void _syncPatience() {
    final jobId = _ai.activeJob?.job ?? (_ai.isRunning ? '__starting__' : null);
    if (jobId == _timedJobId) return;
    _patienceTimer?.cancel();
    _timedJobId = jobId;
    _longRun = false;
    if (jobId == null) return;
    final started = _ai.activeJob?.startedAt;
    if (started != null && DateTime.now().difference(started) >= _patience) {
      _longRun = true;
      return;
    }
    final remaining = started == null
        ? _patience
        : _patience - DateTime.now().difference(started);
    _patienceTimer = Timer(remaining, () {
      if (mounted) setState(() => _longRun = true);
    });
  }

  void _showFeedback(String message, {bool undoable = false}) {
    if (!mounted) return;
    setState(() => _feedback = (message: message, undoable: undoable));
  }

  void _undo() {
    if (!_ai.editor.canUndo) return;
    widget.onUndo();
    if (_viewing case final run? when run.action == StoryAiAction.proofread) {
      _ai.clearProofreadTracking(run);
    }
    setState(() {
      _feedback = (message: 'Rückgängig gemacht', undoable: false);
    });
  }

  StoryAiViewActions get _wrappedActions => StoryAiViewActions(
    onJumpBlock: widget.actions.onJumpBlock,
    onJumpScene: widget.actions.onJumpScene,
    onJumpDraft: widget.actions.onJumpDraft,
    onOpenRef: widget.actions.onOpenRef,
    onFeedback: _showFeedback,
  );

  Future<void> _openLast(StoryAiAction action, {String? sceneId}) async {
    final targetScene = action.isPerScene
        ? _resolveProofreadScene(sceneId ?? _proofreadSceneId)
        : null;
    setState(() {
      _loadingResult = true;
      _feedback = null;
    });
    final run = await _ai.loadLastRun(action, sceneId: targetScene);
    if (!mounted) return;
    setState(() {
      _loadingResult = false;
      if (run != null) _viewing = run;
    });
  }

  Future<void> _startAction(StoryAiAction action, {String? sceneId}) async {
    final targetScene = action.isPerScene
        ? _resolveProofreadScene(sceneId ?? _proofreadSceneId)
        : null;
    setState(() {
      _feedback = null;
      // Return to overview while running so the active progress banner is in view.
      _viewing = null;
    });
    await _ai.start(action, sceneId: targetScene);
  }

  Future<void> _selectProofreadScene(
    String sceneId, {
    required bool openIfAvailable,
  }) async {
    setState(() {
      _proofreadSceneId = sceneId;
      _feedback = null;
    });
    if (!openIfAvailable) return;
    final hasLast =
        _ai.summaryOf(StoryAiAction.proofread, sceneId: sceneId) != null;
    if (hasLast) {
      await _openLast(StoryAiAction.proofread, sceneId: sceneId);
    } else {
      // No last run for this scene yet — show overview with this scene chosen.
      setState(() => _viewing = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editor = _ai.editor;
    return ListenableBuilder(
      listenable: Listenable.merge([
        _ai,
        editor,
        editor.structure,
        editor.cards,
        editor.drafts,
      ]),
      builder: (context, _) {
        final scheme = Theme.of(context).colorScheme;
        _proofreadSceneId = _resolveProofreadScene(_proofreadSceneId);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(context),
            Divider(
              height: 1,
              thickness: 1,
              color: scheme.outlineVariant.withValues(alpha: .6),
            ),
            if (_feedback case final fb?)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  StageSpace.l,
                  StageSpace.s,
                  StageSpace.l,
                  0,
                ),
                child: NoticeBar(
                  fb.message,
                  key: const ValueKey('ai-inline-feedback'),
                  icon: Icons.check_circle_outline_rounded,
                  tone: NoticeTone.accent,
                  actionLabel: fb.undoable && editor.canUndo
                      ? 'Rückgängig'
                      : 'OK',
                  onAction: fb.undoable && editor.canUndo
                      ? _undo
                      : () => setState(() => _feedback = null),
                ),
              ),
            Expanded(
              child: _loadingResult
                  ? const Center(child: CircularProgressIndicator())
                  : _viewing == null
                  ? _overview(context)
                  : _resultView(context, _viewing!),
            ),
          ],
        );
      },
    );
  }

  Widget _header(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final viewing = _viewing;
    final title = viewing == null
        ? 'KI-Hilfe'
        : storyAiMeta(viewing.action).title;
    final subtitle = viewing == null
        ? null
        : 'Stand: ${storyAiTimeLabel(viewing.at)}';
    final canRerun =
        viewing != null && _ai.available && !_ai.isRunning;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        StageSpace.m,
        StageSpace.s,
        StageSpace.xs,
        StageSpace.s,
      ),
      child: Row(
        children: [
          if (viewing != null)
            IconButton(
              key: const ValueKey('ai-back'),
              tooltip: 'Zurück zur Übersicht',
              onPressed: () => setState(() {
                _viewing = null;
                _feedback = null;
              }),
              icon: const Icon(Icons.arrow_back_rounded),
            )
          else
            const SizedBox(width: StageSpace.s),
          Expanded(
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.34,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    header: true,
                    child: WholeText(title, style: StageText.spotlight),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle,
                      style: StageText.note.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (viewing != null)
            TextButton(
              key: const ValueKey('ai-result-rerun'),
              style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: canRerun
                  ? () => _startAction(
                      viewing.action,
                      sceneId: viewing.sceneId,
                    )
                  : null,
              child: const Text('Neu prüfen'),
            ),
          IconButton(
            key: const ValueKey('ai-close'),
            tooltip: 'Schließen',
            onPressed: () => Navigator.maybePop(context),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }

  Widget _overview(BuildContext context) {
    final played = _playedScenes;
    final selectedScene = played
        .where((s) => s.id == _proofreadSceneId)
        .firstOrNull;
    final error = _ai.error;
    final problem = _ai.overviewProblem;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        StageSpace.l,
        StageSpace.m,
        StageSpace.l,
        StageSpace.xl,
      ),
      children: [
        if (!_ai.available)
          const Padding(
            padding: EdgeInsets.only(bottom: StageSpace.m),
            child: NoticeBar(
              'Die KI-Hilfe ist gerade nicht erreichbar. Letzte Ergebnisse '
              'kannst du weiter ansehen.',
              key: ValueKey('ai-unavailable'),
              icon: Icons.cloud_off_outlined,
              tone: NoticeTone.neutral,
            ),
          ),
        if (_ai.isRunning)
          Padding(
            padding: const EdgeInsets.only(bottom: StageSpace.m),
            child: _runningCard(context),
          ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: StageSpace.m),
            child: NoticeBar(
              error.message,
              key: const ValueKey('ai-error'),
              icon: Icons.error_outline_rounded,
              tone: NoticeTone.error,
              actionLabel: 'Verstanden',
              onAction: _ai.clearError,
            ),
          )
        else if (problem != null)
          Padding(
            padding: const EdgeInsets.only(bottom: StageSpace.m),
            child: NoticeBar(
              problem,
              key: const ValueKey('ai-overview-problem'),
              icon: Icons.cloud_off_outlined,
              tone: NoticeTone.neutral,
              actionLabel: 'Erneut laden',
              onAction: _ai.refreshOverview,
            ),
          ),
        LayoutBuilder(
          builder: (context, box) {
            final inline = box.maxWidth >= 480 && !StageText.isLarge(context);
            return RowSheet(
              children: [
                for (final action in StoryAiAction.values)
                  _actionRow(
                    context,
                    action,
                    played: played,
                    selectedScene: selectedScene,
                    inline: inline,
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _runningCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final action = _ai.activeAction;
    final meta = action == null ? null : storyAiMeta(action);
    final sceneId = _ai.activeSceneId;
    final scene = sceneId == null
        ? null
        : _playedScenes.where((s) => s.id == sceneId).firstOrNull;
    final label = meta == null
        ? 'Prüfung läuft …'
        : scene == null
        ? '${meta.title} läuft …'
        : '${meta.title} (${sceneName(scene)}) läuft …';

    return StoryAiCard(
      key: const ValueKey('ai-running-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: StageSpace.m),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: WholeText(label, style: StageText.rowStrong),
                ),
              ),
            ],
          ),
          const SizedBox(height: StageSpace.xs),
          Text(
            _longRun
                ? 'Bei langen Stücken dauert die Prüfung ein paar Minuten. '
                      'Du kannst solange weiter schreiben.'
                : 'Läuft im Hintergrund — du kannst solange weiter schreiben.',
            style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: StageSpace.s),
          Wrap(
            spacing: StageSpace.s,
            runSpacing: StageSpace.xs,
            children: [
              OutlinedButton(
                key: const ValueKey('ai-keep-writing'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 44),
                ),
                onPressed: () => Navigator.maybePop(context),
                child: const Text('Weiter schreiben'),
              ),
              TextButton(
                key: const ValueKey('ai-cancel-run'),
                style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: _ai.cancelActive,
                child: const Text('Abbrechen'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _actionRow(
    BuildContext context,
    StoryAiAction action, {
    required List<SourceScene> played,
    required SourceScene? selectedScene,
    required bool inline,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final meta = storyAiMeta(action);
    final isProofread = action == StoryAiAction.proofread;
    final sceneId = isProofread ? selectedScene?.id : null;
    final summary = _ai.summaryOf(action, sceneId: sceneId);
    final hasText = _ai.hasTextFor(action, sceneId: sceneId);
    final canStart = _ai.available && !_ai.isRunning && hasText;

    final statusLine = summary == null
        ? 'Noch nicht geprüft'
        : [
            'Zuletzt: ${storyAiTimeLabel(summary.at)}',
            storyAiCountLabel(action, summary.count),
            if (summary.changed) 'Text geändert',
          ].join(' · ');

    final buttons = Wrap(
      spacing: StageSpace.s,
      runSpacing: StageSpace.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (summary != null)
          OutlinedButton(
            key: ValueKey('ai-view-${action.name}'),
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
            onPressed: () => _openLast(action, sceneId: sceneId),
            child: const Text('Ansehen'),
          ),
        FilledButton.tonal(
          key: ValueKey('ai-run-${action.name}'),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
          onPressed: canStart
              ? () => _startAction(action, sceneId: sceneId)
              : null,
          child: Text(summary != null ? 'Neu prüfen' : 'Prüfen'),
        ),
      ],
    );

    final scenePicker = isProofread && played.isNotEmpty
        ? (played.length == 1
              ? Text(
                  sceneName(played.single),
                  style: StageText.note.copyWith(
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                )
              : MoreButton(
                  key: const ValueKey('ai-overview-scene-picker'),
                  title: 'Szene für Lektorat',
                  touch: !hasKeyboard,
                  actions: () => [
                    for (final scene in played)
                      DeskAction(
                        Icons.article_outlined,
                        sceneName(scene),
                        () => _selectProofreadScene(
                          scene.id,
                          openIfAvailable: false,
                        ),
                        checked: scene.id == selectedScene?.id,
                        note: switch (_ai.summaryOf(
                          StoryAiAction.proofread,
                          sceneId: scene.id,
                        )) {
                          final run? =>
                            'Zuletzt: ${storyAiTimeLabel(run.at)} · '
                                '${storyAiCountLabel(StoryAiAction.proofread, run.count)}',
                          null => null,
                        },
                      ),
                  ],
                  button: (focus, open) => OutlinedButton(
                    focusNode: focus,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(
                        horizontal: StageSpace.m,
                      ),
                    ),
                    onPressed: open,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            selectedScene == null
                                ? 'Szene wählen'
                                : sceneName(selectedScene),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(Icons.expand_more_rounded, size: 18),
                      ],
                    ),
                  ),
                ))
        : null;

    final subtitleWidget = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          meta.subtitle,
          style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 2),
        Text(
          hasText ? statusLine : 'Noch kein Text zum Prüfen',
          key: ValueKey('ai-status-${action.name}'),
          style: StageText.note.copyWith(
            fontSize: 12,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );

    if (inline && !isProofread) {
      return SheetRow(
        key: ValueKey('ai-action-${action.name}'),
        icon: meta.icon,
        title: meta.title,
        subtitle: meta.subtitle,
        subtitleWidget: subtitleWidget,
        trailing: buttons,
      );
    }

    return SheetRow(
      key: ValueKey('ai-action-${action.name}'),
      icon: meta.icon,
      title: meta.title,
      subtitle: meta.subtitle,
      subtitleWidget: subtitleWidget,
      trailing: inline && scenePicker != null ? buttons : const SizedBox.shrink(),
      below: inline && scenePicker != null
          ? Align(
              alignment: AlignmentDirectional.centerStart,
              child: scenePicker,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (scenePicker != null) ...[
                  scenePicker,
                  const SizedBox(height: StageSpace.s),
                ],
                buttons,
              ],
            ),
    );
  }

  Widget _resultView(BuildContext context, StoryAiRun run) =>
      switch (run.result) {
        ProofreadResult() => StoryAiProofreadView(
          ai: _ai,
          run: run,
          playedScenes: _playedScenes,
          onSelectScene: (id) =>
              _selectProofreadScene(id, openIfAvailable: true),
          actions: _wrappedActions,
        ),
        LogicResult() => StoryAiLogicView(
          ai: _ai,
          run: run,
          actions: _wrappedActions,
        ),
        FiguresResult() => StoryAiFiguresView(
          ai: _ai,
          run: run,
          actions: _wrappedActions,
        ),
        StrandsResult() => StoryAiStrandsView(
          ai: _ai,
          run: run,
          actions: _wrappedActions,
        ),
        SummaryResult() => StoryAiSummaryView(
          ai: _ai,
          run: run,
          actions: _wrappedActions,
        ),
      };
}

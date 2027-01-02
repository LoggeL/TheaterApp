import 'dart:async';

import 'package:flutter/material.dart';

import '../../domain/story_ai_apply.dart' show findDraftJumpOffset;
import '../../state/story_ai.dart';
import '../workspace/workbench.dart';
import 'story_ai_parts.dart';
import 'story_ai_sheet.dart';

/// Connects [StoryAi] state with [EditorWorkspace]: opens the responsive dialog,
/// closes it immediately on ownership loss, jumps cleanly into manuscript or
/// story pages, and posts a quiet non-blocking snackbar when a background run
/// finishes.
class StoryAiFlow {
  StoryAiFlow({
    required this.page,
    required this.bench,
    required this.ai,
    required this.openSheet,
    required this.isForeground,
    required this.onClosed,
  }) {
    ai.onRunCompleted = _onRunCompleted;
    ai.onLostAccess = _onLostAccess;
  }

  final BuildContext page;
  final Workbench bench;
  final StoryAi ai;
  final void Function(String sceneId, int offset) openSheet;
  final bool Function() isForeground;
  final VoidCallback onClosed;

  bool _open = false;
  BuildContext? _dialogContext;

  bool get isOpen => _open;

  Future<void> open({StoryAiRun? initialRun}) async {
    if (!ai.allowed || !page.mounted || _open) return;
    _open = true;
    unawaited(ai.refreshOverview());
    final actions = StoryAiViewActions(
      onJumpBlock: (id) {
        _closeDialog();
        bench.openBlock(id);
      },
      onJumpScene: (id) {
        _closeDialog();
        bench.openScene(id);
      },
      onJumpDraft: (sceneId, {int? start, String quote = ''}) {
        _closeDialog();
        final draft = bench.editor.draft(sceneId).value;
        final offset = findDraftJumpOffset(draft, start: start, quote: quote);
        openSheet(sceneId, offset);
      },
      onOpenRef: (ref) {
        _closeDialog();
        bench.story.open(ref);
      },
      onFeedback: (_, {bool undoable = false}) {},
    );
    try {
      await showStoryAiSheet(
        page,
        ai: ai,
        initialSceneId: bench.reading.value,
        actions: actions,
        onUndo: () => bench.editor.undo(),
        initialRun: initialRun,
        onDialogContext: (ctx) => _dialogContext = ctx,
      );
    } finally {
      _open = false;
      _dialogContext = null;
      onClosed();
    }
  }

  void _onRunCompleted(StoryAiRun run) {
    // If the dialog is open it transitions directly to the new result.
    if (_open || !page.mounted || !isForeground()) return;
    final label = storyAiMeta(run.action).title;
    // Queue without calling removeCurrentSnackBar() so an active Undo bar stays.
    ScaffoldMessenger.of(page).showSnackBar(
      SnackBar(
        content: Text('$label ist fertig'),
        action: SnackBarAction(
          label: 'Ansehen',
          onPressed: () => unawaited(open(initialRun: run)),
        ),
      ),
    );
  }

  void _closeDialog() {
    final ctx = _dialogContext;
    if (_open && ctx != null && ctx.mounted) {
      Navigator.of(ctx).pop();
    }
  }

  void _onLostAccess() => _closeDialog();

  void dispose() {
    if (ai.onRunCompleted == _onRunCompleted) ai.onRunCompleted = null;
    if (ai.onLostAccess == _onLostAccess) ai.onLostAccess = null;
    _dialogContext = null;
  }
}

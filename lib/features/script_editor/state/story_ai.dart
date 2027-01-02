import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/app_controller.dart';
import '../../../data/api_client.dart';
import '../data/story_ai_client.dart';
import '../domain/script_editor.dart';
import '../domain/script_source.dart';
import '../domain/story_ai_apply.dart';

export '../data/story_ai_client.dart';

/// Why starting or running an AI action failed.
enum StoryAiFailure {
  emptyText,
  tooLong,
  busy,
  limit,
  unavailable,
  offline,
  timeout,
  failed,
}

@immutable
class StoryAiError {
  const StoryAiError({
    required this.action,
    this.sceneId,
    required this.failure,
  });

  final StoryAiAction action;
  final String? sceneId;
  final StoryAiFailure failure;

  String get message => switch (failure) {
    StoryAiFailure.emptyText => 'Da steht noch kein Text zum Prüfen.',
    StoryAiFailure.tooLong =>
      'Der Text ist für einen Durchgang zu lang.',
    StoryAiFailure.busy =>
      'Es läuft gerade schon eine KI-Prüfung. Versuch es gleich noch einmal.',
    StoryAiFailure.limit =>
      'Für heute ist die KI-Hilfe aufgebraucht. Morgen geht es wieder.',
    StoryAiFailure.unavailable => 'Die KI-Hilfe ist gerade nicht erreichbar.',
    StoryAiFailure.offline =>
      'Für die KI-Hilfe fehlt gerade die Verbindung.',
    StoryAiFailure.timeout =>
      'Die Prüfung hat zu lange gedauert. Versuch es gleich noch einmal.',
    StoryAiFailure.failed =>
      'Die Prüfung hat nicht geklappt. Dein Text ist unverändert.',
  };
}

typedef _RunKey = (StoryAiAction action, String? sceneId);

/// Manages on-demand AI runs, last-run summaries, polling, cancellation, and
/// session-local adoption/dismissal state for one open script.
///
/// Strictly owner-only and never persists AI outputs to local storage.
class StoryAi extends ChangeNotifier {
  StoryAi(
    this._controller,
    this.editor, {
    this.poll = const Duration(seconds: 2),
    this.onRunCompleted,
    this.onLostAccess,
  }) {
    _available = editor.storyAi?.value;
    editor.access.addListener(_accessChanged);
    editor.storyAi?.addListener(_availabilityChanged);
  }

  final AppController _controller;
  final ScriptEditor editor;
  final Duration poll;

  /// Fired when an active run finishes with a result.
  void Function(StoryAiRun run)? onRunCompleted;

  /// Fired when story ownership is revoked so any open AI dialog closes.
  VoidCallback? onLostAccess;

  /// How many consecutive retryable poll failures to tolerate before failing.
  static const patience = 60;

  /// Reactive indicator for the TopBar button without rebuilding the whole bar.
  final running = ValueNotifier<bool>(false);

  bool _disposed = false;
  int _generation = 0;

  bool? _available;
  bool _loadedOverview = false;
  bool _loadingOverview = false;
  bool _starting = false;
  bool _cancelPending = false;
  StoryAiAction? _startingAction;
  String? _startingSceneId;
  StoryAiActiveJob? _active;
  StoryAiError? _error;
  String? _overviewProblem;
  Timer? _pollTimer;
  int _missed = 0;

  final _runs = <_RunKey, StoryAiRunSummary>{};
  final _cache = <_RunKey, StoryAiRun>{};
  int _completedSeq = 0;
  StoryAiRun? _lastCompleted;

  // Session-local UI tracking keyed by run identity (never persisted).
  final _dismissed = <String, Set<String>>{};
  final _proofreadSteps =
      <String, List<({Set<String> findingIds, Map<String, List<ProofreadDelta>> deltas})>>{};
  final _adoptedStrands = <String, Map<String, String>>{};
  final _adoptedBeats = <String, Map<String, String>>{};
  final _adoptedEvents = <String, Map<String, String>>{};

  /// Whether this account may use the on-demand AI assistant on this play.
  bool get allowed => _controller.hasStoryAi && editor.access.value.isOwner;

  /// Whether the AI worker is currently available for starting new runs.
  /// Last runs remain readable even when this is false.
  bool get available => allowed && (_available ?? true);

  bool get loadedOverview => _loadedOverview;
  bool get loadingOverview => _loadingOverview;
  bool get isRunning => _starting || _active != null;
  StoryAiActiveJob? get activeJob => _active;
  StoryAiAction? get activeAction => _active?.action ?? _startingAction;
  String? get activeSceneId => _active?.sceneId ?? _startingSceneId;
  StoryAiError? get error => _error;
  String? get overviewProblem => _overviewProblem;

  /// Monotonic counter incremented strictly on genuine `StoryAiJobDone`
  /// completions (never on cancel, failure, or job-404 reload).
  int get completedSeq => _completedSeq;

  /// The run produced by the most recent `StoryAiJobDone` completion.
  StoryAiRun? get lastCompleted => _lastCompleted;

  /// All known last-run summaries, newest first.
  List<StoryAiRunSummary> get runs {
    final list = _runs.values.toList()..sort((a, b) => b.at.compareTo(a.at));
    return List.unmodifiable(list);
  }

  _RunKey _key(StoryAiAction action, String? sceneId) =>
      (action, action.isPerScene ? sceneId : null);

  /// Last-run summary for [action] (and [sceneId] for `proofread`).
  StoryAiRunSummary? summaryOf(StoryAiAction action, {String? sceneId}) =>
      _runs[_key(action, sceneId)];

  /// Cached full run if already loaded in this session.
  StoryAiRun? cachedRun(StoryAiAction action, {String? sceneId}) =>
      _cache[_key(action, sceneId)];

  void clearError() {
    if (_error == null && _overviewProblem == null) return;
    _error = null;
    _overviewProblem = null;
    notifyListeners();
  }

  // ------------------------------------------------------- Access & Sync

  void _availabilityChanged() {
    final next = editor.storyAi?.value;
    if (next == null || next == _available) return;
    _available = next;
    notifyListeners();
  }

  void _accessChanged() {
    if (editor.access.value.isOwner) {
      _available = editor.storyAi?.value ?? _available;
      notifyListeners();
      return;
    }
    _resetAll();
    onLostAccess?.call();
  }

  void _resetAll() {
    _generation++;
    _pollTimer?.cancel();
    _pollTimer = null;
    _available = null;
    _loadedOverview = false;
    _loadingOverview = false;
    _starting = false;
    _cancelPending = false;
    _startingAction = null;
    _startingSceneId = null;
    _active = null;
    _error = null;
    _overviewProblem = null;
    _missed = 0;
    _runs.clear();
    _cache.clear();
    _lastCompleted = null;
    _dismissed.clear();
    _proofreadSteps.clear();
    _adoptedStrands.clear();
    _adoptedBeats.clear();
    _adoptedEvents.clear();
    running.value = false;
    if (!_disposed) notifyListeners();
  }

  // ------------------------------------------------------- Overview & Last

  /// Loads `GET /script/ai` (availability, active job, last-run summaries).
  Future<void> refreshOverview() async {
    if (!allowed || _disposed) return;
    final gen = _generation;
    _loadingOverview = true;
    _overviewProblem = null;
    notifyListeners();
    try {
      final overview = await _controller.fetchStoryAiOverview(
        editor.productionId,
      );
      if (_disposed || gen != _generation || !allowed) return;
      _loadingOverview = false;
      _loadedOverview = true;
      _available = overview.available;
      _adoptSummaries(overview.runs);
      if (overview.active case final job?) {
        final sameJob = _active?.job == job.job;
        _active = job;
        _starting = false;
        _startingAction = null;
        _startingSceneId = null;
        running.value = true;
        if (!sameJob || _pollTimer == null) {
          _missed = 0;
          _schedulePoll(gen);
        }
      } else if (!_starting) {
        _pollTimer?.cancel();
        _pollTimer = null;
        _active = null;
        running.value = false;
      }
      notifyListeners();
    } on ApiException catch (e) {
      if (_disposed || gen != _generation || !allowed) return;
      _loadingOverview = false;
      _overviewProblem = e.retryable
          ? 'Für die KI-Hilfe fehlt gerade die Verbindung.'
          : 'Die KI-Übersicht konnte gerade nicht geladen werden.';
      notifyListeners();
    } catch (_) {
      if (_disposed || gen != _generation || !allowed) return;
      _loadingOverview = false;
      _overviewProblem = 'Die KI-Übersicht konnte gerade nicht geladen werden.';
      notifyListeners();
    }
  }

  void _adoptSummaries(List<StoryAiRunSummary> list) {
    final next = <_RunKey, StoryAiRunSummary>{};
    for (final summary in list) {
      final k = _key(summary.action, summary.sceneId);
      next[k] = summary;
      final cached = _cache[k];
      if (cached != null) {
        if (cached.at != summary.at) {
          _cache.remove(k);
        } else if (cached.changed != summary.changed) {
          _cache[k] = cached.copyWith(changed: summary.changed);
        }
      }
    }
    _runs
      ..clear()
      ..addAll(next);
    _cache.removeWhere((k, _) => !_runs.containsKey(k));
  }

  /// Fetches (or returns cached) full last run for [action] / [sceneId].
  Future<StoryAiRun?> loadLastRun(
    StoryAiAction action, {
    String? sceneId,
    bool force = false,
  }) async {
    if (!allowed || _disposed) return null;
    final k = _key(action, sceneId);
    final summary = _runs[k];
    final cached = _cache[k];
    if (!force &&
        cached != null &&
        (summary == null || summary.at == cached.at)) {
      return cached;
    }
    final gen = _generation;
    try {
      final run = await _controller.fetchStoryAiLast(
        editor.productionId,
        action,
        sceneId: k.$2,
      );
      if (_disposed || gen != _generation || !allowed) return null;
      if (run == null) {
        _runs.remove(k);
        _cache.remove(k);
        notifyListeners();
        return null;
      }
      _storeRun(run);
      notifyListeners();
      return run;
    } on ApiException catch (e) {
      if (_disposed || gen != _generation || !allowed) return null;
      if (e.statusCode == 404) {
        _runs.remove(k);
        _cache.remove(k);
        notifyListeners();
        return null;
      }
      _error = StoryAiError(
        action: action,
        sceneId: k.$2,
        failure: e.retryable ? StoryAiFailure.offline : StoryAiFailure.failed,
      );
      notifyListeners();
      return null;
    } catch (_) {
      if (_disposed || gen != _generation || !allowed) return null;
      _error = StoryAiError(
        action: action,
        sceneId: k.$2,
        failure: StoryAiFailure.failed,
      );
      notifyListeners();
      return null;
    }
  }

  void _storeRun(StoryAiRun run) {
    final k = _key(run.action, run.sceneId);
    _cache[k] = run;
    _runs[k] = run.toSummary();
  }

  // --------------------------------------------------------- Start & Poll

  /// Checks locally whether there is text to analyze, avoiding a `flush()` on
  /// an empty `_onlyRoom` draft.
  bool hasTextFor(StoryAiAction action, {String? sceneId}) {
    final source = editor.source;
    if (action == StoryAiAction.proofread) {
      if (sceneId == null || sceneId.isEmpty) return false;
      final scene =
          source.scenes.where((s) => s.id == sceneId && !s.parked).firstOrNull;
      if (scene == null) return false;
      if (scene.isFree) return true;
      return source.blocks.any(
        (b) =>
            b.sceneId == scene.id &&
            (b.kind == BlockKind.dialogue || b.kind == BlockKind.direction) &&
            b.text.trim().isNotEmpty,
      );
    }
    final playedIds = {
      for (final s in source.scenes)
        if (!s.parked) s.id,
    };
    if (playedIds.isEmpty) return false;
    if (source.scenes.any((s) => !s.parked && s.isFree)) return true;
    return source.blocks.any(
      (b) =>
          playedIds.contains(b.sceneId) &&
          (b.kind == BlockKind.dialogue ||
              b.kind == BlockKind.direction ||
              (action == StoryAiAction.logic && b.kind == BlockKind.props)) &&
          b.text.trim().isNotEmpty,
    );
  }

  /// Starts [action] immediately (no confirmation dialog). Flushes unsaved
  /// edits first, checks offline/failed state, sends `seq` via `withSeq`, and
  /// retries once on `409 version_conflict`.
  Future<bool> start(StoryAiAction action, {String? sceneId}) async {
    if (!allowed || _disposed) return false;
    // Block double-taps synchronously before any await.
    if (_starting || _active != null) return false;

    final targetScene = action.isPerScene ? sceneId : null;
    if (!hasTextFor(action, sceneId: targetScene)) {
      _error = StoryAiError(
        action: action,
        sceneId: targetScene,
        failure: StoryAiFailure.emptyText,
      );
      notifyListeners();
      return false;
    }

    _starting = true;
    _cancelPending = false;
    _startingAction = action;
    _startingSceneId = targetScene;
    _error = null;
    running.value = true;
    notifyListeners();

    final gen = _generation;

    Future<bool> flushReady() async {
      await editor.flush();
      if (_disposed || gen != _generation || !allowed) return false;
      if (_cancelPending) {
        _finishCancelledStart();
        return false;
      }
      switch (editor.saveState) {
        case SaveState.offline:
          _failStart(action, targetScene, StoryAiFailure.offline);
          return false;
        case SaveState.failed:
          _failStart(action, targetScene, StoryAiFailure.failed);
          return false;
        case SaveState.saved || SaveState.saving:
          return true;
      }
    }

    if (!await flushReady()) return false;

    StoryAiActiveJob? started;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        started = await editor.withSeq(
          (seq) => _controller.startStoryAi(
            editor.productionId,
            action,
            sceneId: targetScene,
            seq: seq,
          ),
        );
        break;
      } on ApiException catch (e) {
        if (_disposed || gen != _generation || !allowed) return false;
        if (_cancelPending) {
          _finishCancelledStart();
          return false;
        }
        if (e.code == 'version_conflict' && attempt == 0) {
          if (!await flushReady()) return false;
          continue;
        }
        final failure = _failureOf(e);
        if (failure == StoryAiFailure.unavailable) _available = false;
        _failStart(action, targetScene, failure);
        return false;
      } catch (_) {
        if (_disposed || gen != _generation || !allowed) return false;
        if (_cancelPending) {
          _finishCancelledStart();
          return false;
        }
        _failStart(action, targetScene, StoryAiFailure.failed);
        return false;
      }
    }

    if (started == null) return false;
    if (_disposed || gen != _generation || !allowed) return false;
    if (_cancelPending) {
      _finishCancelledStart();
      unawaited(
        _controller
            .cancelStoryAiJob(editor.productionId, started.job)
            .catchError((Object _) {}),
      );
      return false;
    }

    _starting = false;
    _startingAction = null;
    _startingSceneId = null;
    _active = started;
    _missed = 0;
    running.value = true;
    notifyListeners();
    _schedulePoll(gen);
    return true;
  }

  void _finishCancelledStart() {
    _starting = false;
    _cancelPending = false;
    _startingAction = null;
    _startingSceneId = null;
    running.value = false;
    notifyListeners();
  }

  void _failStart(
    StoryAiAction action,
    String? sceneId,
    StoryAiFailure failure,
  ) {
    _starting = false;
    _cancelPending = false;
    _startingAction = null;
    _startingSceneId = null;
    _error = StoryAiError(action: action, sceneId: sceneId, failure: failure);
    running.value = false;
    notifyListeners();
  }

  void _schedulePoll(int gen) {
    _pollTimer?.cancel();
    _pollTimer = Timer(poll, () => unawaited(_pollOnce(gen)));
  }

  Future<void> _pollOnce(int gen) async {
    final job = _active;
    if (_disposed || gen != _generation || !allowed || job == null) return;
    try {
      final answer = await _controller.pollStoryAiJob(
        editor.productionId,
        job.job,
      );
      if (_disposed || gen != _generation || !allowed) return;
      if (_active?.job != job.job) return;
      _missed = 0;
      switch (answer) {
        case StoryAiJobWaiting(:final state, :final startedAt):
          if (state != job.state || startedAt != job.startedAt) {
            _active = StoryAiActiveJob(
              job: job.job,
              action: job.action,
              sceneId: job.sceneId,
              state: state,
              startedAt: startedAt ?? job.startedAt,
            );
            notifyListeners();
          }
          _schedulePoll(gen);
        case StoryAiJobDone(:final run):
          _pollTimer?.cancel();
          _pollTimer = null;
          _active = null;
          _error = null;
          running.value = false;
          _storeRun(run);
          _completedSeq++;
          _lastCompleted = run;
          notifyListeners();
          onRunCompleted?.call(run);
        case StoryAiJobFailed(:final reason):
          _pollTimer?.cancel();
          _pollTimer = null;
          _active = null;
          running.value = false;
          _error = StoryAiError(
            action: job.action,
            sceneId: job.sceneId,
            failure: reason == 'timeout'
                ? StoryAiFailure.timeout
                : StoryAiFailure.failed,
          );
          notifyListeners();
      }
    } on ApiException catch (e) {
      if (_disposed || gen != _generation || !allowed) return;
      if (_active?.job != job.job) return;
      if (e.statusCode == 404) {
        // E.g. server restarted or job expired: reload overview calmly.
        _pollTimer?.cancel();
        _pollTimer = null;
        _active = null;
        running.value = false;
        notifyListeners();
        unawaited(refreshOverview());
        return;
      }
      if (e.retryable && ++_missed < patience) {
        _schedulePoll(gen);
        return;
      }
      _pollTimer?.cancel();
      _pollTimer = null;
      _active = null;
      running.value = false;
      _error = StoryAiError(
        action: job.action,
        sceneId: job.sceneId,
        failure: e.retryable ? StoryAiFailure.offline : StoryAiFailure.failed,
      );
      notifyListeners();
    } catch (_) {
      if (_disposed || gen != _generation || !allowed) return;
      if (_active?.job != job.job) return;
      _pollTimer?.cancel();
      _pollTimer = null;
      _active = null;
      running.value = false;
      _error = StoryAiError(
        action: job.action,
        sceneId: job.sceneId,
        failure: StoryAiFailure.failed,
      );
      notifyListeners();
    }
  }

  /// Explicitly cancels the active run on the server (preserves saved SQLite
  /// last runs).
  Future<void> cancelActive() async {
    if (_starting) {
      _cancelPending = true;
      _starting = false;
      _startingAction = null;
      _startingSceneId = null;
      running.value = false;
      notifyListeners();
      return;
    }
    final job = _active;
    if (job == null) return;
    _pollTimer?.cancel();
    _pollTimer = null;
    _active = null;
    running.value = false;
    notifyListeners();
    try {
      await _controller.cancelStoryAiJob(editor.productionId, job.job);
    } catch (_) {
      // Server cleans up expired jobs automatically.
    }
  }

  static StoryAiFailure _failureOf(ApiException error) =>
      switch ((error.code, error.statusCode)) {
        ('empty_text', _) => StoryAiFailure.emptyText,
        ('too_long', _) || (_, 413) => StoryAiFailure.tooLong,
        ('busy', _) => StoryAiFailure.busy,
        ('limit', _) || (_, 429) => StoryAiFailure.limit,
        ('unavailable', _) || (_, 503) => StoryAiFailure.unavailable,
        (_, 0 || 408 || 502 || 504) => StoryAiFailure.offline,
        _ => StoryAiFailure.failed,
      };

  // ----------------------------------------- Session-local UI tracking

  /// Stable identity for one completed run in memory.
  String runIdOf(StoryAiRun run) =>
      '${run.action.name}|${run.sceneId ?? ''}|${run.at.toUtc().toIso8601String()}';

  bool isDismissed(StoryAiRun run, String itemId) =>
      _dismissed[runIdOf(run)]?.contains(itemId) ?? false;

  void dismissItem(StoryAiRun run, String itemId) {
    (_dismissed[runIdOf(run)] ??= {}).add(itemId);
    notifyListeners();
  }

  void restoreItem(StoryAiRun run, String itemId) {
    if (_dismissed[runIdOf(run)]?.remove(itemId) ?? false) notifyListeners();
  }

  bool isProofreadApplied(StoryAiRun run, String findingId) =>
      _proofreadSteps[runIdOf(run)]?.any(
        (step) => step.findingIds.contains(findingId),
      ) ??
      false;

  List<ProofreadDelta> proofreadDeltasFor(
    StoryAiRun run,
    ProofreadResult result,
    ProofreadFinding finding,
  ) {
    final steps = _proofreadSteps[runIdOf(run)];
    if (steps == null || steps.isEmpty) return const [];
    final key = proofreadTargetKey(result, finding);
    return [
      for (final step in steps) ...?step.deltas[key],
    ];
  }

  Map<String, List<ProofreadDelta>> allProofreadDeltas(StoryAiRun run) {
    final steps = _proofreadSteps[runIdOf(run)];
    if (steps == null || steps.isEmpty) return const {};
    final merged = <String, List<ProofreadDelta>>{};
    for (final step in steps) {
      for (final MapEntry(:key, :value) in step.deltas.entries) {
        (merged[key] ??= []).addAll(value);
      }
    }
    return merged;
  }

  void recordProofreadApplied(
    StoryAiRun run,
    ProofreadResult result,
    ProofreadFinding finding,
    ProofreadDelta delta,
  ) {
    final id = runIdOf(run);
    (_proofreadSteps[id] ??= []).add((
      findingIds: {finding.id},
      deltas: {
        proofreadTargetKey(result, finding): [delta],
      },
    ));
    notifyListeners();
  }

  void recordProofreadBatchApplied(
    StoryAiRun run,
    Iterable<String> findingIds,
    Map<String, List<ProofreadDelta>> deltas,
  ) {
    final id = runIdOf(run);
    (_proofreadSteps[id] ??= []).add((
      findingIds: {...findingIds},
      deltas: {
        for (final MapEntry(:key, :value) in deltas.entries) key: [...value],
      },
    ));
    notifyListeners();
  }

  /// Pops only the most recent applied proofread step (preserving earlier
  /// applied findings and their UTF-16 offset deltas).
  void popLastProofreadStep(StoryAiRun run) {
    final steps = _proofreadSteps[runIdOf(run)];
    if (steps == null || steps.isEmpty) return;
    steps.removeLast();
    if (steps.isEmpty) _proofreadSteps.remove(runIdOf(run));
    notifyListeners();
  }

  String? adoptedStrandCardId(StoryAiRun run, String strandProposalId) {
    final cardId = _adoptedStrands[runIdOf(run)]?[strandProposalId];
    if (cardId == null) return null;
    // Automatically reflects Undo if the card was removed.
    return editor.card(cardId)?.kind == CardKind.strand ? cardId : null;
  }

  void recordAdoptedStrand(
    StoryAiRun run,
    String strandProposalId,
    String cardId,
  ) {
    (_adoptedStrands[runIdOf(run)] ??= {})[strandProposalId] = cardId;
    notifyListeners();
  }

  bool isBeatAdopted(StoryAiRun run, String beatProposalId) {
    final cardId = _adoptedBeats[runIdOf(run)]?[beatProposalId];
    if (cardId == null) return false;
    return editor.card(cardId)?.kind == CardKind.beat;
  }

  void recordAdoptedBeat(
    StoryAiRun run,
    String beatProposalId,
    String cardId,
  ) {
    (_adoptedBeats[runIdOf(run)] ??= {})[beatProposalId] = cardId;
    notifyListeners();
  }

  bool isEventAdopted(StoryAiRun run, String eventProposalId) {
    final cardId = _adoptedEvents[runIdOf(run)]?[eventProposalId];
    if (cardId == null) return false;
    return editor.card(cardId)?.kind == CardKind.event;
  }

  void recordAdoptedEvent(
    StoryAiRun run,
    String eventProposalId,
    String cardId,
  ) {
    (_adoptedEvents[runIdOf(run)] ??= {})[eventProposalId] = cardId;
    notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    // Stop local polling without DELETE-cancelling the server job, so
    // reopening the editor seamlessly resumes via GET /script/ai.
    _disposed = true;
    _generation++;
    _pollTimer?.cancel();
    _pollTimer = null;
    editor.access.removeListener(_accessChanged);
    editor.storyAi?.removeListener(_availabilityChanged);
    running.dispose();
    super.dispose();
  }
}

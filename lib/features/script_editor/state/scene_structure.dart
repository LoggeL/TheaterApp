import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/app_controller.dart';
import '../../../data/api_client.dart';
import '../data/scene_structuring.dart';
import '../domain/free/free_text.dart';
import '../domain/script_editor.dart';

export '../domain/free/free_text.dart' show StructurePlan, StructuredLine;

enum StructureState { running, done, failed }

/// Why a scene was not put in order.
enum StructureFailure {
  /// The answer did not keep every word.
  words,

  /// It took too long.
  timeout,

  /// No connection.
  offline,

  /// The text is too long for one go.
  tooLong,

  /// Another scene of this account is being put in order.
  busy,

  /// Enough for today.
  limit,

  /// Nobody there to do it at the moment.
  unavailable,

  /// Anything else, also when the server has forgotten about it.
  failed,
}

/// One go at putting a scene in order.
class StructureRun {
  const StructureRun({
    required this.sceneId,
    required this.text,
    this.state = StructureState.running,
    this.plan,
    this.reason,
  });
  final String sceneId;

  /// What was sent.
  final String text;
  final StructureState state;

  /// Once it is [StructureState.done].
  final StructurePlan? plan;

  /// Once it has [StructureState.failed].
  final StructureFailure? reason;
}

/// How much the server puts in order in one go.
const structureTextLimit = 30000;

/// Has Codex put free scenes in order: one run for each scene, kept until it
/// is looked at. Nothing is changed in the script here.
class SceneStructure extends ChangeNotifier {
  SceneStructure(
    this._controller,
    this.editor, {
    this.poll = const Duration(seconds: 2),
  }) {
    editor.structuring?.addListener(notifyListeners);
    editor.drafts.addListener(_look);
    editor.structure.addListener(_arranged);
  }

  final AppController _controller;
  final ScriptEditor editor;

  /// Between two questions whether it is done.
  final Duration poll;

  /// How often it is asked in vain, without a connection or while the server
  /// starts again.
  static const patience = 60;

  final _goes = <String, _Go>{};
  bool _disposed = false;

  /// Whether the member may have scenes put in order at all.
  bool get allowed =>
      _controller.writesFreely && editor.structuring?.value != null;

  /// Whether that works at the moment.
  bool get available =>
      _controller.writesFreely && editor.structuring?.value == true;

  /// Null when nothing is going on.
  StructureRun? run(String sceneId) => _goes[sceneId]?.run;

  /// Whether the scene says something else by now than what was sent.
  bool isOutdated(String sceneId) => _goes[sceneId]?.outdated ?? false;

  /// Sends [text], the scene as it stands on this device. What was going on
  /// for the scene before ends. It takes as long as it takes, some minutes for
  /// a long scene. Where nothing stands there is nothing to begin.
  Future<void> start(String sceneId, String text) async {
    if (text.trim().isEmpty) return cancel(sceneId);
    _drop(sceneId);
    final go = _goes[sceneId] = _Go(StructureRun(sceneId: sceneId, text: text));
    go.outdated = _isOutdated(go.run);
    if (text.length > structureTextLimit) {
      _fail(go, StructureFailure.tooLong);
      return;
    }
    notifyListeners();
    await _begin(go);
  }

  /// Ends the run of the scene, or puts aside what came of it.
  void cancel(String sceneId) {
    if (_drop(sceneId)) notifyListeners();
  }

  bool _drop(String sceneId) {
    final go = _goes.remove(sceneId);
    if (go == null) return false;
    go.timer?.cancel();
    if (go.job case final job? when go.run.state == StructureState.running) {
      _tellServer(job);
    }
    return true;
  }

  /// The runs the server was told to end: it takes a new one only then.
  Future<void> _ending = Future.value();

  void _tellServer(String job) => _ending = Future.wait([
    _ending,
    _controller.dropStructure(editor.productionId, job).catchError((Object _) {
      // It forgets by itself.
    }),
  ]);

  bool _isOn(_Go go) => !_disposed && identical(_goes[go.run.sceneId], go);

  Future<void> _begin(_Go go) async {
    await _ending;
    if (!_isOn(go)) return;
    try {
      final job = await _controller.beginStructure(
        editor.productionId,
        sceneId: go.run.sceneId,
        text: go.run.text,
      );
      if (!_isOn(go)) return _tellServer(job);
      go.job = job;
      _askLater(go);
    } on ApiException catch (error) {
      _fail(go, _reasonOf(error));
    } catch (_) {
      _fail(go, StructureFailure.failed);
    }
  }

  void _askLater(_Go go) => go.timer = Timer(poll, () => _ask(go));

  Future<void> _ask(_Go go) async {
    try {
      final answer = await _controller.structureAnswer(
        editor.productionId,
        go.job!,
      );
      if (!_isOn(go)) return;
      go.missed = 0;
      switch (answer) {
        case StructureWaiting():
          _askLater(go);
        case StructureLines(:final lines):
          final plan = planFrom(go.run.text, lines, editor.source);
          plan == null || plan.lines.isEmpty
              ? _fail(go, StructureFailure.words)
              : _end(go, StructureState.done, plan: plan);
        case StructureFailed(:final reason):
          _fail(go, switch (reason) {
            'words' => StructureFailure.words,
            'timeout' => StructureFailure.timeout,
            _ => StructureFailure.failed,
          });
      }
    } on ApiException catch (error) {
      if (!_isOn(go)) return;
      if (error.statusCode == 404) {
        // The server was started again, and with it everything it had begun is
        // gone. Once is no reason to bother anybody.
        go.job = null;
        if (go.again) return _fail(go, StructureFailure.failed);
        go.again = true;
        return _begin(go);
      }
      if (!error.retryable) return _fail(go, StructureFailure.failed);
      if (++go.missed >= patience) {
        return _fail(go, StructureFailure.offline);
      }
      _askLater(go);
    } catch (_) {
      _fail(go, StructureFailure.failed);
    }
  }

  static StructureFailure _reasonOf(ApiException error) =>
      switch ((error.code, error.statusCode)) {
        ('too_long', _) || (_, 413) => StructureFailure.tooLong,
        ('busy', _) => StructureFailure.busy,
        ('limit', _) || (_, 429) => StructureFailure.limit,
        ('unavailable', _) || (_, 503) => StructureFailure.unavailable,
        (_, 0 || 408 || 502 || 504) => StructureFailure.offline,
        _ => StructureFailure.failed,
      };

  void _fail(_Go go, StructureFailure reason) =>
      _end(go, StructureState.failed, reason: reason);

  void _end(
    _Go go,
    StructureState state, {
    StructurePlan? plan,
    StructureFailure? reason,
  }) {
    if (!_isOn(go)) return;
    go.run = StructureRun(
      sceneId: go.run.sceneId,
      text: go.run.text,
      state: state,
      plan: plan,
      reason: reason,
    );
    notifyListeners();
  }

  // ------------------------------------------------------- What was changed

  bool _isOutdated(StructureRun run) {
    final now = editor.draft(run.sceneId).value;
    return run.text !=
        (now.trim().isEmpty ? freeTextOf(editor.source, run.sceneId) : now);
  }

  /// Somebody wrote: is it one of the scenes that are looked after here?
  void _look() {
    var changed = false;
    for (final go in _goes.values) {
      final outdated = _isOutdated(go.run);
      changed |= outdated != go.outdated;
      go.outdated = outdated;
    }
    if (changed) notifyListeners();
  }

  void _arranged() {
    if (_goes.isEmpty) return;
    final there = {for (final scene in editor.source.scenes) scene.id};
    final gone = [
      for (final id in _goes.keys)
        if (!there.contains(id)) id,
    ]..forEach(_drop);
    if (gone.isNotEmpty) notifyListeners();
    _look();
  }

  @override
  void dispose() {
    [..._goes.keys].forEach(_drop);
    _disposed = true;
    editor.structuring?.removeListener(notifyListeners);
    editor.drafts.removeListener(_look);
    editor.structure.removeListener(_arranged);
    super.dispose();
  }
}

/// A run with what is needed to go on with it.
class _Go {
  _Go(this.run);
  StructureRun run;

  /// How the server calls it, once it has begun.
  String? job;
  Timer? timer;

  /// How often in a row nobody answered.
  int missed = 0;

  /// Begun a second time, because the server had forgotten the first.
  bool again = false;
  bool outdated = false;
}

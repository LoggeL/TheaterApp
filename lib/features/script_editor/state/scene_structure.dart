import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/app_controller.dart';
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

/// Has Codex put free scenes in order: one run for each scene, kept until it
/// is looked at. Nothing is changed in the script here.
class SceneStructure extends ChangeNotifier {
  SceneStructure(
    this._controller,
    this.editor, {
    this.poll = const Duration(seconds: 2),
  });

  // ignore: unused_field
  final AppController _controller;
  final ScriptEditor editor;

  /// Between two questions whether it is done.
  final Duration poll;

  final _runs = <String, StructureRun>{};

  /// Whether the member may have scenes put in order at all.
  bool get allowed => false;

  /// Whether that works at the moment.
  bool get available => false;

  /// Null when nothing is going on.
  StructureRun? run(String sceneId) => _runs[sceneId];

  /// Whether the scene says something else by now than what was sent.
  bool isOutdated(String sceneId) => false;

  /// Sends [text], the scene as it stands on this device.
  Future<void> start(String sceneId, String text) async {}

  /// Ends the run of the scene, or puts aside what came of it.
  void cancel(String sceneId) {
    if (_runs.remove(sceneId) != null) notifyListeners();
  }
}

import 'dart:math';

import '../../../core/json.dart';
import 'script_source.dart';

/// The line somebody worked on last, and where it stood: so that the place is
/// found again when the line is gone.
class LastPlace {
  const LastPlace._(this.line, this.scene, this._inScene, this._inPlay);
  final String line, scene;

  /// How many lines were before it.
  final int _inScene, _inPlay;

  /// Null when [script] does not know the line.
  static LastPlace? of(ScriptSource script, String line) {
    final at = script.blocks.indexWhere((block) => block.id == line);
    if (at < 0) return null;
    final scene = script.blocks[at].sceneId;
    final before = script.blocks.take(at).where((b) => b.sceneId == scene);
    return LastPlace._(line, scene, before.length, at);
  }

  factory LastPlace.fromJson(JsonMap json) => LastPlace._(
    textValue(json['line']),
    textValue(json['scene']),
    max(0, intValue(json['inScene'])),
    max(0, intValue(json['inPlay'])),
  );
  JsonMap toJson() => {
    'line': line,
    'scene': scene,
    'inScene': _inScene,
    'inPlay': _inPlay,
  };

  /// The line to go on at in [script]: this one, else what stands in its place
  /// now. Null when there are no lines.
  String? findIn(ScriptSource script) {
    final lines = script.blocks;
    if (lines.any((block) => block.id == line)) return line;
    final near = lines.where((block) => block.sceneId == scene).toList();
    if (near.isNotEmpty) return near[min(_inScene, near.length - 1)].id;
    return lines.isEmpty ? null : lines[min(_inPlay, lines.length - 1)].id;
  }
}

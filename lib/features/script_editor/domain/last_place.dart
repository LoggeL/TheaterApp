import 'dart:math';

import '../../../core/json.dart';
import 'script_source.dart';

/// The line somebody worked on last, and where it stood: so that the place is
/// found again when the line is gone.
class LastPlace {
  const LastPlace._(
    this.line,
    this.scene,
    this._inScene,
    this._inPlay, [
    this.offset,
  ]);

  /// In a scene written freely, so many characters into its text.
  const LastPlace.onSheet(String scene, int offset)
    : this._('', scene, 0, 0, offset);
  final String line, scene;

  /// Null in a line.
  final int? offset;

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
    json['offset'] == null ? null : max(0, intValue(json['offset'])),
  );
  JsonMap toJson() => {
    'line': line,
    'scene': scene,
    'inScene': _inScene,
    'inPlay': _inPlay,
    'offset': ?offset,
  };

  /// The line to go on at in [script]: this one, else what stands in its place
  /// now; or the scene that is written freely. Null when there is nothing.
  String? findIn(ScriptSource script) {
    final free = script.scenes.any((s) => s.id == scene && s.isFree);
    if (free && offset != null) return scene;
    final lines = script.blocks;
    if (lines.any((block) => block.id == line)) return line;
    final near = lines.where((block) => block.sceneId == scene).toList();
    if (near.isNotEmpty) return near[min(_inScene, near.length - 1)].id;
    return lines.isEmpty ? null : lines[min(_inPlay, lines.length - 1)].id;
  }
}

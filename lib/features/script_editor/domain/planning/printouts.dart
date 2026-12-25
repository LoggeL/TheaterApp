import '../../../scripts/domain/cue_list.dart';
import '../script_source.dart';
import 'stage_presence.dart';

export '../../../scripts/domain/cue_list.dart' show cueWords;

/// One entry in the booklet of a role.
sealed class PartEntry {
  const PartEntry(this.block);
  final SourceBlock block;
}

/// What is said before the own line.
class PartCue extends PartEntry {
  const PartCue(super.block, this.text);
  final String text;
}

class PartLine extends PartEntry {
  const PartLine(super.block);
}

class PartDirection extends PartEntry {
  const PartDirection(super.block);
}

/// One scene in the booklet of a role.
class PartScene {
  const PartScene(this.scene, this.entries);
  final SourceScene scene;
  final List<PartEntry> entries;

  /// On stage without a line.
  bool get silent => !entries.any((e) => e is PartLine);
}

/// The booklet of one role: its lines with the words before each, the
/// directions in between and those that name it.
class RolePart {
  const RolePart(this.role, this.scenes);
  final SourceRole role;
  final List<PartScene> scenes;
  int get lines =>
      scenes.fold(0, (sum, s) => sum + s.entries.whereType<PartLine>().length);
}

/// The booklets of [roleIds], or of every role that has a line, in the order
/// of the cast list.
List<RolePart> roleParts(ScriptSource played, {Set<String>? roleIds}) {
  final presence = StagePresence.of(played);
  final blocks = <String, List<SourceBlock>>{};
  for (final block in played.blocks) {
    if (block.text.trim().isEmpty) continue;
    if (block.kind == BlockKind.dialogue || block.kind == BlockKind.direction) {
      (blocks[block.sceneId] ??= []).add(block);
    }
  }
  final parts = <RolePart>[];
  for (final role in played.roles) {
    if (roleIds != null && !roleIds.contains(role.id)) continue;
    final scenes = <PartScene>[];
    for (final scene in played.scenes) {
      final entries = <PartEntry>[];
      SourceBlock? before;
      var between = <SourceBlock>[];
      for (final block in blocks[scene.id] ?? const <SourceBlock>[]) {
        final direction = block.kind == BlockKind.direction;
        if (presence.rolesIn(block).contains(role.id)) {
          // An entrance has a cue just like a line.
          if (before != null) {
            entries.add(PartCue(before, cueWords(before.text)));
          }
          entries
            ..addAll(between.map(PartDirection.new))
            ..add(direction ? PartDirection(block) : PartLine(block));
          before = null;
          between = [];
        } else if (direction) {
          between.add(block);
        } else {
          before = block;
          between = [];
        }
      }
      if (entries.isNotEmpty) scenes.add(PartScene(scene, entries));
    }
    final part = RolePart(role, scenes);
    if (part.lines > 0 || roleIds != null && scenes.isNotEmpty) parts.add(part);
  }
  return parts;
}

/// The cues of [kinds] scene by scene, numbered as the ensemble will read them.
List<CueScene> cueSheet(ScriptSource played, {Set<BlockKind>? kinds}) {
  final roles = {for (final role in played.roles) role.id: role};
  final scenes = {for (final scene in played.scenes) scene.id: scene};
  final byScene = <String, List<SourceBlock>>{};
  for (final block in played.blocks) {
    (byScene[block.sceneId] ??= []).add(block);
  }
  final all = listCues(
    [
      for (final scene in played.scenes)
        for (final block in byScene[scene.id] ?? const <SourceBlock>[])
          (
            id: block.id,
            sceneId: scene.id,
            kind: block.kind.name,
            text: block.text,
            microphone: block.microphone,
            speaker: block.kind == BlockKind.dialogue
                ? speakersOf(block, roles)
                : '',
          ),
    ],
    (id) => CueScene(
      id: id,
      number: scenes[id]!.number.trim(),
      title: scenes[id]!.title.trim(),
      setting: scenes[id]!.setting.trim(),
      cues: const [],
    ),
  );
  return cuesOfKinds(
    all,
    kinds == null ? null : {for (final k in kinds) k.name},
  );
}

/// Who speaks [block], as the reader writes it: 'MARTA & PAUL'.
String speakersOf(SourceBlock block, Map<String, SourceRole> roles) =>
    [for (final id in block.roles) roles[id]?.name ?? id].join(' & ');

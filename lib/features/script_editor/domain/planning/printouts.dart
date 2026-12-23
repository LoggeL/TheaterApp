import '../script_source.dart';
import 'stage_presence.dart';

final _inBrackets = RegExp(r'\([^()]*\)|\[[^\[\]]*\]');
final _gaps = RegExp(r'\s+');
final _sentenceEnd = RegExp(r'[.!?…:][»“”"‘’]*$');

/// The last words of [text] to wait for: the end of a longer line, from the
/// beginning of its last sentence if that is not far.
String cueWords(String text, {int words = 10}) {
  final flat = text.replaceAll(_inBrackets, ' ').replaceAll(_gaps, ' ').trim();
  final all = flat.split(' ');
  if (all.length <= words + 2) return flat;
  var start = all.length - words;
  for (var i = start; i <= all.length - 4; i++) {
    if (_sentenceEnd.hasMatch(all[i - 1])) {
      start = i;
      break;
    }
  }
  return '… ${all.sublist(start).join(' ')}';
}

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

/// One cue for the crew.
class CueEntry {
  const CueEntry({
    required this.number,
    required this.block,
    this.after,
    this.before,
  });

  /// Scene and place in it: '3.2'.
  final String number;
  final SourceBlock block;

  /// The line or direction it follows, and the next one: a cue at the very
  /// beginning of a scene only has that.
  final SourceBlock? after, before;
}

class CueScene {
  const CueScene(this.scene, this.cues);
  final SourceScene scene;
  final List<CueEntry> cues;
}

/// The cues of [kinds] scene by scene. The numbers count all cues, so that
/// the lists of light and sound speak of the same ones.
List<CueScene> cueSheet(ScriptSource played, {Set<BlockKind>? kinds}) {
  final byScene = <String, List<SourceBlock>>{};
  for (final block in played.blocks) {
    if (block.text.trim().isNotEmpty) {
      (byScene[block.sceneId] ??= []).add(block);
    }
  }
  bool isCue(SourceBlock b) =>
      b.kind != BlockKind.dialogue && b.kind != BlockKind.direction;
  final scenes = <CueScene>[];
  for (final (i, scene) in played.scenes.indexed) {
    final blocks = byScene[scene.id] ?? const <SourceBlock>[];
    final number = scene.number.trim().isEmpty ? '${i + 1}' : scene.number;
    final cues = <CueEntry>[];
    SourceBlock? after;
    var count = 0;
    for (final (at, block) in blocks.indexed) {
      if (!isCue(block)) {
        after = block;
        continue;
      }
      count++;
      if (kinds != null && !kinds.contains(block.kind)) continue;
      cues.add(
        CueEntry(
          number: '$number.$count',
          block: block,
          after: after,
          before: blocks.skip(at + 1).where((b) => !isCue(b)).firstOrNull,
        ),
      );
    }
    if (cues.isNotEmpty) scenes.add(CueScene(scene, cues));
  }
  return scenes;
}

/// Who speaks [block], as the reader writes it: 'MARTA & PAUL'.
String speakersOf(SourceBlock block, Map<String, SourceRole> roles) =>
    [for (final id in block.roles) roles[id]?.name ?? id].join(' & ');

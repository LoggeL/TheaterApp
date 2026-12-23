import '../script_source.dart';
import 'script_timeline.dart';
import 'stage_presence.dart';

/// One line of a character with the one that cues it.
class CharacterLine {
  const CharacterLine({required this.block, this.cue});
  final SourceBlock block;

  /// The spoken line before it in the same scene, unless the character
  /// speaks that one too and it is in the list already.
  final SourceBlock? cue;
}

/// Another role and the scenes both are in.
class SharedScenes {
  const SharedScenes(this.role, this.scenes);
  final SourceRole role;
  final List<SourceScene> scenes;
}

/// One role of the play and all it does.
class Character {
  const Character({
    required this.role,
    this.lines = const [],
    this.words = 0,
    this.speaking = Duration.zero,
    this.scenes = const [],
    this.silent = const [],
    this.shared = const [],
    this.apart = const [],
  });
  final SourceRole role;
  final List<CharacterLine> lines;
  final int words;

  /// How long the role speaks, estimated.
  final Duration speaking;

  /// The scenes it speaks in, and those where only a direction names it.
  final List<SourceScene> scenes, silent;

  /// Who it shares scenes with, most scenes first.
  final List<SharedScenes> shared;

  /// Speaking roles it never meets: one player could take both.
  final List<SourceRole> apart;
}

/// All roles, those with the most text first.
List<Character> charactersOf(ScriptSource played) {
  final presence = StagePresence.of(played);
  final lines = {for (final r in played.roles) r.id: <CharacterLine>[]};
  SourceBlock? before;
  for (final block in played.blocks) {
    if (block.kind != BlockKind.dialogue) continue;
    final cue = before?.sceneId == block.sceneId ? before : null;
    for (final id in block.roles.toSet()) {
      lines[id]?.add(
        CharacterLine(
          block: block,
          cue: cue != null && cue.roles.contains(id) ? null : cue,
        ),
      );
    }
    before = block;
  }
  // Where each role is on stage, spoken or silent.
  final onStage = {
    for (final role in played.roles)
      role.id: {
        for (final s in played.scenes)
          if (presence.speaks(s.id, role.id) ||
              presence.isSilent(s.id, role.id))
            s.id,
      },
  };
  final characters = <Character>[];
  for (final role in played.roles) {
    final own = lines[role.id]!;
    final shared = <SharedScenes>[], apart = <SourceRole>[];
    for (final other in played.roles) {
      if (other.id == role.id || onStage[other.id]!.isEmpty) continue;
      final together = [
        for (final s in played.scenes)
          if (onStage[role.id]!.contains(s.id) &&
              onStage[other.id]!.contains(s.id))
            s,
      ];
      if (together.isNotEmpty) {
        shared.add(SharedScenes(other, together));
      } else if (lines[other.id]!.isNotEmpty && own.isNotEmpty) {
        apart.add(other);
      }
    }
    final place = {for (final (i, s) in shared.indexed) s.role.id: i};
    shared.sort((a, b) {
      final count = b.scenes.length.compareTo(a.scenes.length);
      return count != 0
          ? count
          : place[a.role.id]!.compareTo(place[b.role.id]!);
    });
    var words = 0, time = Duration.zero;
    for (final line in own) {
      words += wordsOf(line.block);
      time += estimatedTime(line.block);
    }
    characters.add(
      Character(
        role: role,
        lines: own,
        words: words,
        speaking: time,
        scenes: [
          for (final s in played.scenes)
            if (presence.speaks(s.id, role.id)) s,
        ],
        silent: [
          for (final s in played.scenes)
            if (presence.isSilent(s.id, role.id)) s,
        ],
        shared: shared,
        apart: apart,
      ),
    );
  }
  final place = {for (final (i, r) in played.roles.indexed) r.id: i};
  return characters..sort((a, b) {
    final words = b.words.compareTo(a.words);
    return words != 0 ? words : place[a.role.id]!.compareTo(place[b.role.id]!);
  });
}

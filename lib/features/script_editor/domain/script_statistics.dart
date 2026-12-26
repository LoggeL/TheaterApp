import 'free/free_lines.dart';
import 'script_source.dart';

/// What one role has to say.
class RoleStatistics {
  const RoleStatistics({
    required this.roleId,
    this.lines = 0,
    this.words = 0,
    this.sceneIds = const [],
  });
  final String roleId;

  /// [words] are the spoken ones, without directions in parentheses.
  final int lines, words;

  /// The scenes it speaks in, in playing order.
  final List<String> sceneIds;
}

/// How much happens in one scene.
class SceneStatistics {
  const SceneStatistics({
    required this.sceneId,
    this.lines = 0,
    this.words = 0,
    this.linesByRole = const {},
    this.duration = Duration.zero,
  });
  final String sceneId;
  final int lines, words;

  /// Spoken lines by role id; a role that does not speak is missing.
  final Map<String, int> linesByRole;

  /// Estimated, see [ScriptStatistics.assumption].
  final Duration duration;
}

/// Lines, words and scenes of every role, and the estimated playing time.
/// Parked scenes do not count: a role that only speaks there has no lines. A
/// scene that is written freely counts as it reads there.
class ScriptStatistics {
  const ScriptStatistics({
    this.roles = const [],
    this.scenes = const [],
    this.lines = 0,
    this.words = 0,
    this.duration = Duration.zero,
  });

  /// What the estimated time assumes.
  static const wordsPerMinute = 130;
  static const pausePerLine = Duration(seconds: 1),
      perDirection = Duration(seconds: 5);
  static const assumption =
      'Geschätzt mit 130 gesprochenen Wörtern je Minute, 1 Sekunde je '
      'Sprechzeile und 5 Sekunden je Regieanweisung.';

  /// In the order of the script's role list.
  final List<RoleStatistics> roles;

  /// In playing order.
  final List<SceneStatistics> scenes;
  final int lines, words;
  final Duration duration;

  /// The matrix scene × role: how many lines [roleId] has in [sceneId].
  int linesIn(String sceneId, String roleId) {
    for (final scene in scenes) {
      if (scene.sceneId == sceneId) return scene.linesByRole[roleId] ?? 0;
    }
    return 0;
  }

  factory ScriptStatistics.of(ScriptSource script) {
    final source = asWritten(script.played);
    final roles = {for (final r in source.roles) r.id: _RoleCount()};
    final scenes = {for (final s in source.scenes) s.id: _SceneCount()};
    for (final block in source.blocks) {
      final scene = scenes[block.sceneId] ??= _SceneCount();
      if (block.kind == BlockKind.direction) scene.directions++;
      if (block.kind != BlockKind.dialogue || isNameAlone(block)) continue;
      final words = wordsOf(block);
      scene
        ..lines += 1
        ..words += words;
      for (final id in block.roles.toSet()) {
        (roles[id] ??= _RoleCount())
          ..lines += 1
          ..words += words
          ..scenes.add(block.sceneId);
        scene.byRole[id] = (scene.byRole[id] ?? 0) + 1;
      }
    }
    var lines = 0, words = 0, duration = Duration.zero;
    final sceneList = <SceneStatistics>[];
    for (final MapEntry(key: id, value: count) in scenes.entries) {
      final time =
          Duration(milliseconds: count.words * 60000 ~/ wordsPerMinute) +
          pausePerLine * count.lines +
          perDirection * count.directions;
      lines += count.lines;
      words += count.words;
      duration += time;
      sceneList.add(
        SceneStatistics(
          sceneId: id,
          lines: count.lines,
          words: count.words,
          linesByRole: count.byRole,
          duration: time,
        ),
      );
    }
    return ScriptStatistics(
      roles: [
        for (final MapEntry(key: id, value: count) in roles.entries)
          RoleStatistics(
            roleId: id,
            lines: count.lines,
            words: count.words,
            sceneIds: [
              for (final s in scenes.keys)
                if (count.scenes.contains(s)) s,
            ],
          ),
      ],
      scenes: sceneList,
      lines: lines,
      words: words,
      duration: duration,
    );
  }
}

class _RoleCount {
  int lines = 0, words = 0;
  final scenes = <String>{};
}

class _SceneCount {
  int lines = 0, words = 0, directions = 0;
  final byRole = <String, int>{};
}

final _parenthesis = RegExp(r'\([^()]*\)|\[[^\[\]]*\]');
final _word = RegExp(r"[\p{L}\p{N}]+(?:['’\-][\p{L}\p{N}]+)*", unicode: true);

final _counted = Expando<int>();

/// The spoken words of [block], counted once.
int wordsOf(SourceBlock block) => block.kind == BlockKind.dialogue
    ? _counted[block] ??= spokenWords(saidIn(block))
    : 0;

/// The words of [text] that are spoken: directions in parentheses are not.
int spokenWords(String text) =>
    _word.allMatches(text.replaceAll(_parenthesis, ' ')).length;

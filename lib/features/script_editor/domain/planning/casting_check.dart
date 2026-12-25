import '../script_source.dart';
import 'script_timeline.dart';
import 'stage_presence.dart';

/// Who plays a role: a person of the app, or only a name in the cast list.
class Player {
  const Player({required this.key, required this.name, this.personId});
  final String key, name;
  final int? personId;
}

/// One person with two roles in the same scene.
class DoubleRole {
  const DoubleRole({
    required this.player,
    required this.scene,
    required this.roles,
    required this.blockId,
    this.silent = const {},
  });
  final Player player;
  final SourceScene scene;
  final List<SourceRole> roles;

  /// Where the second of them comes in.
  final String blockId;

  /// Ids of [roles] that only a direction names in this scene.
  final Set<String> silent;

  /// Both speak: this cannot be played.
  bool get certain => silent.isEmpty;
}

/// One person changing from one role into another.
class QuickChange {
  const QuickChange({
    required this.player,
    required this.from,
    required this.to,
    required this.fromScene,
    required this.toScene,
    required this.fromBlockId,
    required this.toBlockId,
    required this.time,
  });
  final Player player;
  final SourceRole from, to;
  final SourceScene fromScene, toScene;

  /// The last line in the old and the first one in the new role.
  final String fromBlockId, toBlockId;

  /// Between the two, estimated; changes of the set are not in it.
  final Duration time;

  /// Too little for more than a hat.
  bool get tight => time < const Duration(minutes: 1);
}

/// How much one person has to learn.
class PlayerLoad {
  const PlayerLoad({
    required this.player,
    required this.roles,
    required this.lines,
    required this.words,
    required this.scenes,
    required this.share,
  });
  final Player player;
  final List<SourceRole> roles;
  final int lines, words, scenes;

  /// Of the text of all persons, 0 to 1.
  final double share;
}

class CastingCheck {
  const CastingCheck({
    this.doubles = const [],
    this.changes = const [],
    this.loads = const [],
    this.open = const [],
  });

  /// Certain ones first, then in playing order.
  final List<DoubleRole> doubles;

  /// Least time first.
  final List<QuickChange> changes;

  /// Most text first.
  final List<PlayerLoad> loads;

  /// Speaking roles nobody plays, most text first.
  final List<({SourceRole role, int lines, int words})> open;

  /// A change over a whole scene in between only counts with less time than
  /// this; into the very next scene it always does.
  static const short = Duration(minutes: 2);
}

/// Checks the casting [playerOf] gives against [played]. Who is on stage when
/// is read from the text unless [presence] says so.
CastingCheck checkCasting(
  ScriptSource played,
  Player? Function(SourceRole role) playerOf, {
  StagePresence? presence,
}) {
  final timeline = ScriptTimeline.of(played);
  presence ??= StagePresence.of(played);
  final roles = {for (final r in played.roles) r.id: r};
  final players = {for (final r in played.roles) r.id: ?playerOf(r)};
  final lines = <String, int>{}, words = <String, int>{};
  // By person the scenes they are in, and there the first and last line of
  // each of their roles.
  final paths = <String, List<_Stay>>{};
  final sceneAt = {for (final (i, s) in played.scenes.indexed) s.id: i};
  for (final block in played.blocks) {
    if (block.kind == BlockKind.dialogue) {
      for (final id in block.roles.toSet()) {
        lines[id] = (lines[id] ?? 0) + 1;
        words[id] = (words[id] ?? 0) + wordsOf(block);
      }
    }
    final scene = sceneAt[block.sceneId];
    if (scene == null) continue;
    for (final id in presence.rolesIn(block)) {
      final player = players[id];
      if (player == null) continue;
      final path = paths[player.key] ??= [];
      if (path.isEmpty || path.last.scene != scene) path.add(_Stay(scene));
      path.last.add(id, block.id);
    }
  }

  final doubles = <DoubleRole>[], changes = <QuickChange>[];
  final byKey = {for (final p in players.values) p.key: p};
  for (final MapEntry(:key, value: path) in paths.entries) {
    final player = byKey[key]!;
    for (final (i, stay) in path.indexed) {
      final scene = played.scenes[stay.scene];
      if (stay.first.length > 1) {
        final silent = {
          for (final id in stay.first.keys)
            if (!presence.speaks(scene.id, id)) id,
        };
        doubles.add(
          DoubleRole(
            player: player,
            scene: scene,
            roles: [for (final id in stay.first.keys) roles[id]!],
            blockId: stay.first.values.elementAt(1),
            // Two that speak and a third that is only named stay certain.
            silent: stay.first.length - silent.length > 1 ? const {} : silent,
          ),
        );
      }
      if (i == 0) continue;
      final before = path[i - 1];
      final from = before.last.keys.last, to = stay.first.keys.first;
      if (from == to) continue;
      final leaves = before.last[from]!, enters = stay.first[to]!;
      final time = timeline.startOf(enters) - timeline.endOf(leaves);
      if (stay.scene > before.scene + 1 && time >= CastingCheck.short) {
        continue;
      }
      changes.add(
        QuickChange(
          player: player,
          from: roles[from]!,
          to: roles[to]!,
          fromScene: played.scenes[before.scene],
          toScene: scene,
          fromBlockId: leaves,
          toBlockId: enters,
          time: time,
        ),
      );
    }
  }
  int place(SourceScene scene) => sceneAt[scene.id]!;
  doubles.sort((a, b) {
    if (a.certain != b.certain) return a.certain ? -1 : 1;
    return place(a.scene).compareTo(place(b.scene));
  });
  changes.sort((a, b) {
    final time = a.time.compareTo(b.time);
    return time != 0 ? time : place(a.toScene).compareTo(place(b.toScene));
  });

  final loads = <PlayerLoad>[];
  final cast = <String, List<SourceRole>>{};
  for (final role in played.roles) {
    if (players[role.id] case final player?) {
      (cast[player.key] ??= []).add(role);
    }
  }
  int sum(Map<String, int> counts, List<SourceRole> of) =>
      of.fold(0, (total, r) => total + (counts[r.id] ?? 0));
  final all = cast.values.fold(0, (total, r) => total + sum(words, r));
  for (final MapEntry(:key, value: own) in cast.entries) {
    final count = sum(words, own);
    loads.add(
      PlayerLoad(
        player: byKey[key]!,
        roles: own,
        lines: sum(lines, own),
        words: count,
        scenes: paths[key]?.length ?? 0,
        share: all == 0 ? 0 : count / all,
      ),
    );
  }
  loads.sort((a, b) {
    final count = b.words.compareTo(a.words);
    return count != 0 ? count : a.player.name.compareTo(b.player.name);
  });
  final open = [
    for (final role in played.roles)
      if (!players.containsKey(role.id) && (lines[role.id] ?? 0) > 0)
        (role: role, lines: lines[role.id]!, words: words[role.id]!),
  ]..sort((a, b) => b.words.compareTo(a.words));
  return CastingCheck(
    doubles: doubles,
    changes: changes,
    loads: loads,
    open: open,
  );
}

/// One person in one scene.
class _Stay {
  _Stay(this.scene);
  final int scene;

  /// The block each role comes in with, and the last one it has; both in
  /// playing order.
  final first = <String, String>{}, last = <String, String>{};

  void add(String roleId, String blockId) {
    first.putIfAbsent(roleId, () => blockId);
    last
      ..remove(roleId)
      ..[roleId] = blockId;
  }
}

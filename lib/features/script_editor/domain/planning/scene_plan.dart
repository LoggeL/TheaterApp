import '../free/free_lines.dart';
import '../script_source.dart';
import 'script_timeline.dart';
import 'source_memo.dart';
import 'stage_presence.dart';

/// What the card of one scene shows.
class PlanCard {
  const PlanCard({
    required this.scene,
    this.roles = const [],
    this.planned = const [],
    this.lines = 0,
    this.words = 0,
    this.blocks = 0,
    this.notes = 0,
    this.duration = Duration.zero,
  });
  final SourceScene scene;

  /// Who speaks here, most lines first; [planned] are roles the title or the
  /// content name although they have no line yet.
  final List<SourceRole> roles, planned;

  /// [blocks] counts everything written, cues included; [notes] the open ones
  /// on the scene and its lines.
  final int lines, words, blocks, notes;
  final Duration duration;

  /// Nothing written on the card itself.
  bool get isBlank =>
      blocks == 0 &&
      scene.title.trim().isEmpty &&
      scene.summary.trim().isEmpty &&
      scene.setting.trim().isEmpty;

  /// Whether [other] shows the very same, so that its card can stay.
  bool same(PlanCard other) =>
      identical(scene, other.scene) &&
      lines == other.lines &&
      words == other.words &&
      blocks == other.blocks &&
      notes == other.notes &&
      duration == other.duration &&
      sameEntries(roles, other.roles) &&
      sameEntries(planned, other.planned);
}

/// The whole play as cards, and what lies aside.
class ScenePlan {
  const ScenePlan({
    this.played = const [],
    this.parked = const [],
    this.duration = Duration.zero,
  });
  final List<PlanCard> played, parked;

  /// Of the played scenes.
  final Duration duration;

  int withStatus(SceneStatus status) =>
      played.where((c) => c.scene.status == status).length;

  /// Whether the numbers are 1, 2, 3 and so on.
  bool get inSequence {
    for (final (i, card) in played.indexed) {
      if (card.scene.number.trim() != '${i + 1}') return false;
    }
    return true;
  }

  factory ScenePlan.of(ScriptSource source) {
    final names = RoleNames(source.roles);
    final roles = {for (final r in source.roles) r.id: r};
    final counts = {for (final s in source.scenes) s.id: _Count()};
    final notes = <String, int>{};
    for (final note in source.notes) {
      if (note.done || note.on == NoteTarget.role) continue;
      notes[note.target] = (notes[note.target] ?? 0) + 1;
    }
    if (notes.isNotEmpty) {
      for (final block in source.blocks) {
        counts[block.sceneId]?.notes += notes[block.id] ?? 0;
      }
    }
    for (final block in asWritten(source).blocks) {
      final count = counts[block.sceneId];
      if (count == null) continue;
      count
        ..blocks += 1
        ..time += estimatedTime(block);
      if (block.kind != BlockKind.dialogue || isNameAlone(block)) continue;
      count
        ..lines += 1
        ..words += wordsOf(block);
      for (final id in block.roles.toSet()) {
        count.byRole[id] = (count.byRole[id] ?? 0) + 1;
      }
    }
    PlanCard card(SourceScene scene) {
      final count = counts[scene.id]!;
      final speaking = [
        for (final id in count.byRole.keys)
          if (roles.containsKey(id)) id,
      ];
      final place = {for (final (i, id) in speaking.indexed) id: i};
      speaking.sort((a, b) {
        final lines = count.byRole[b]!.compareTo(count.byRole[a]!);
        return lines != 0 ? lines : place[a]!.compareTo(place[b]!);
      });
      return PlanCard(
        scene: scene,
        roles: [for (final id in speaking) roles[id]!],
        planned: [
          for (final id in names.idsIn(
            // On a free page they come without a line of their own.
            '${scene.title}\n${scene.summary}'
            '${scene.isFree ? '\n${scene.draft}' : ''}',
          ))
            if (!count.byRole.containsKey(id)) roles[id]!,
        ],
        lines: count.lines,
        words: count.words,
        blocks: count.blocks,
        notes: count.notes + (notes[scene.id] ?? 0),
        duration: count.time,
      );
    }

    final played = <PlanCard>[], parked = <PlanCard>[];
    var duration = Duration.zero;
    for (final scene in source.scenes) {
      final entry = card(scene);
      if (scene.parked) {
        parked.add(entry);
      } else {
        played.add(entry);
        duration += entry.duration;
      }
    }
    return ScenePlan(played: played, parked: parked, duration: duration);
  }
}

class _Count {
  int lines = 0, words = 0, blocks = 0, notes = 0;
  var time = Duration.zero;
  final byRole = <String, int>{};
}

/// How a scene is called: 'Szene 3', in the store its title alone.
String sceneLabel(SourceScene scene) => scene.parked
    ? 'Ablage'
    : scene.number.trim().isEmpty
    ? 'Szene'
    : 'Szene ${scene.number.trim()}';

/// The label with the title: 'Szene 3 · Der Streit'.
String sceneName(SourceScene scene) => scene.title.trim().isEmpty
    ? sceneLabel(scene)
    : '${sceneLabel(scene)} · ${scene.title.trim()}';

/// The numbers of [scenes], those that follow each other in [order] in
/// short: '1–4, 7'.
String sceneNumbers(Iterable<SourceScene> scenes, List<SourceScene> order) {
  final place = {for (final (i, s) in order.indexed) s.id: i};
  final sorted = scenes.toList()
    ..sort((a, b) => (place[a.id] ?? 0).compareTo(place[b.id] ?? 0));
  String name(SourceScene s) => s.number.trim().isEmpty ? '?' : s.number.trim();
  final parts = <String>[];
  for (var start = 0; start < sorted.length;) {
    var end = start;
    while (end + 1 < sorted.length &&
        place[sorted[end + 1].id] == place[sorted[end].id]! + 1) {
      end++;
    }
    if (end - start >= 2) {
      parts.add('${name(sorted[start])}–${name(sorted[end])}');
      start = end + 1;
    } else {
      parts.add(name(sorted[start++]));
    }
  }
  return parts.join(', ');
}

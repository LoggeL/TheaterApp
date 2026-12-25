import '../../../../shared/format.dart';
import '../script_source.dart';
import 'ensemble_plan.dart';
import 'scene_plan.dart' show sceneLabel;

/// '3 Zeilen', 'stumm', 'mit allen, 1 Zeile'.
String partWords(ScenePart part) => [
  if (!part.own) 'mit allen',
  if (part.lines > 0) Fmt.count(part.lines, 'Zeile', 'Zeilen'),
  if (part.together > 0)
    part.own
        ? '${part.together} gemeinsam'
        : Fmt.count(part.together, 'Zeile', 'Zeilen'),
  if (part.own && part.silent) 'stumm',
].join(', ');

/// What somebody does in a scene: 'stumm: trägt das Tablett herein'.
String doingWords(ScenePart part) =>
    _with(partWords(part), part.actions.map((a) => a.text));

String groupWords(SceneGroup group) => _with(
  group.lines == 0 ? 'stumm' : Fmt.count(group.lines, 'Zeile', 'Zeilen'),
  group.actions.map((a) => a.text),
);

String _with(String count, Iterable<String> actions) =>
    actions.isEmpty ? count : '$count: ${actions.join('; ')}';

/// 'WIRTIN, ENSEMBLE 3 (Wunsch)'.
String rolesWords(PlanRow row) => [
  for (final (:role, :origin) in row.roles) castName(role, origin),
].join(', ');

String castName(SourceRole role, PartOrigin? origin) =>
    origin == PartOrigin.wish ? '${role.name} (Wunsch)' : role.name;

/// Who plays a part, for the lists by scene.
String playerWords(ScenePart part) => switch (part.cast) {
  null => 'Noch offen',
  (:final player, origin: PartOrigin.wish) => '${player.name} (Wunsch)',
  (:final player, origin: _) => player.name,
};

/// '1, 3 und 4', by the numbers of the scenes.
String sceneWords(Iterable<SourceScene> scenes) {
  final names = [
    for (final s in scenes)
      s.number.trim().isEmpty ? sceneLabel(s) : s.number.trim(),
  ];
  if (names.length < 2) return names.join();
  return '${names.take(names.length - 1).join(', ')} und ${names.last}';
}

/// Who is in a scene as one of all, or 'Alle' where that is not known.
String groupMembers(SceneGroup group) => group.parts.isEmpty
    ? 'Alle'
    : {for (final part in group.parts) part.cast?.player.name ?? part.role.name}
          .join(', ');

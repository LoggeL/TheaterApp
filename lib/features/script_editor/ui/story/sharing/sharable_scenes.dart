import '../../../domain/planning/scene_plan.dart';
import '../../../domain/planning/stage_presence.dart';
import '../../../domain/script_source.dart';
import '../../../domain/story/story_book.dart';

/// The scenes there are to share, and who is in them. What lies aside is not
/// among them.
class SharableScenes {
  SharableScenes.of(ScriptSource source)
    : scenes = source.played.scenes,
      aside = {
        for (final scene in source.scenes)
          if (scene.parked) scene.id,
      },
      _presence = StagePresence.of(source.played),
      _roles = {for (final role in source.roles) role.id: role} {
    for (final figure in StoryBook.of(source).figures) {
      final role = figure.role?.id;
      if (role == null || scenesWith(role).isEmpty) continue;
      for (final person in figure.people) {
        if (int.tryParse(person) case final id?) {
          (_wishes[id] ??= []).add(role);
        }
      }
    }
  }

  final List<SourceScene> scenes;

  /// Those that lie aside: whoever has one of them reads it again as soon as
  /// it is back in the play.
  final Set<String> aside;
  final StagePresence _presence;
  final Map<String, SourceRole> _roles;
  final _wishes = <int, List<String>>{};

  late final Set<String> ids = {for (final scene in scenes) scene.id};

  /// The roles that are in some scene, in the order of the cast list.
  late final List<SourceRole> roles = [
    for (final role in _roles.values)
      if (scenesWith(role.id).isNotEmpty) role,
  ];

  /// Where the role speaks, or a direction names it.
  Set<String> scenesWith(String roleId) => {
    for (final scene in scenes)
      if ((_presence.speaking[scene.id]?.contains(roleId) ?? false) ||
          (_presence.named[scene.id]?.contains(roleId) ?? false))
        scene.id,
  };

  Set<String> scenesWithAny(Iterable<String> roleIds) => {
    for (final id in roleIds) ...scenesWith(id),
  };

  /// The roles the author imagines a person in; nobody else knows.
  List<String> wishesFor(int personId) => _wishes[personId] ?? const [];

  /// The names of [roleIds], without those that are no longer there.
  String namesOf(Iterable<String> roleIds) => [
    for (final id in roleIds)
      if (_roles[id]?.name case final name? when name.isNotEmpty) name,
  ].join(', ');

  /// The numbers of the scenes with these [ids]: '1–4, 7'.
  String numbersOf(Set<String> ids) =>
      sceneNumbers(scenes.where((scene) => ids.contains(scene.id)), scenes);

  /// How many of [ids] there still are.
  int count(Set<String> ids) => this.ids.intersection(ids).length;
}

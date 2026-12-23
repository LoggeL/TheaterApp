import '../../../core/json.dart';
import 'production.dart';
import 'script_document.dart';

/// Built when the script or the selected roles change. Scene participation
/// is independent of the current view, including hidden stage directions.
class ReaderCast {
  ReaderCast(ScriptDocument document, Set<String> selected) {
    final keys = {for (final id in selected) _key(id)}..remove('');
    final names = <String>{};
    final own = rolesMeant(selected, document.roles).toSet();
    final ids = {for (final role in document.roles) _key(role.id)};
    for (final role in document.roles) {
      final id = _key(role.id), name = _key(role.name);
      final actor = role.actor.trim();
      if (name.isNotEmpty) _actors.putIfAbsent(name, () => actor);
      if (id.isNotEmpty) {
        _actors[id] = actor;
        if (document.hasFixedIds) _names[id] = role.name;
      }
      if (own.contains(role)) {
        _selected.add(id);
        if (!ids.contains(name)) _selected.add(name);
        // A direction may say LAURENTIA where the cast lists Schwester Laurentia.
        if (name.isNotEmpty) names.add(name);
        if (id.isNotEmpty && int.tryParse(id) == null) names.add(id);
        names.addAll(
          role.directionAliases.map(_key).where((s) => s.isNotEmpty),
        );
      }
    }
    _selected.addAll(keys);
    _selected.remove('');
    if (_selected.isEmpty) return;

    // Match whole role names, allowing extra spaces in imported scripts.
    // In particular, ENSEMBLE 1 must not match ENSEMBLE 10.
    final pattern = names
        .map(
          (name) => name.split(RegExp(r'\s+')).map(RegExp.escape).join(r'\s+'),
        )
        .join('|');
    final mention = pattern.isEmpty
        ? null
        : RegExp(
            r'(?:^|[^\p{L}\p{N}])(?:' + pattern + r')(?=$|[^\p{L}\p{N}])',
            caseSensitive: false,
            unicode: true,
          );
    for (final scene in document.scenes) {
      if (scene.roles.any((role) => _selected.contains(_key(role)))) {
        _lines[scene.id] = 0;
      }
    }
    final appearances = <ScriptCue>[];
    for (final cue in document.cues) {
      if (ownsLine(cue)) {
        _lines[cue.sceneId] = (_lines[cue.sceneId] ?? 0) + 1;
        continue;
      }
      // Mentions in dialogue and scene summaries do not imply an entrance.
      final instruction = cue.kind == 'direction' || cue.isTechnical;
      if (cue.isAutoMic || (!instruction && cue.kind != 'dialogue')) continue;
      if (cue.spokenByNormalized(_selected) ||
          (instruction && mention?.hasMatch(cue.text) == true)) {
        _lines[cue.sceneId] ??= 0;
        if (cue.kind == 'direction') directionCueIds.add(cue.id);
        appearances.add(cue);
      }
    }
    for (final cue in appearances) {
      if (isSilent(cue.sceneId)) silentCueIds.add(cue.id);
    }
  }

  final _selected = <String>{};
  final _actors = <String, String>{}, _names = <String, String>{};
  final _lines = <String, int>{};
  final silentCueIds = <String>{};
  // A named action can follow the last spoken line in the same scene.
  // Mark it without counting it as dialogue or hiding it in practice mode.
  final directionCueIds = <String>{};

  bool ownsLine(ScriptCue cue) =>
      cue.kind == 'dialogue' &&
      cue.spokenByNormalized(_selected) &&
      cue.text.trim().isNotEmpty;

  /// Null for an unrelated scene, zero for an appearance without lines.
  int? lineCount(String sceneId) => _lines[sceneId];
  bool isSilent(String sceneId) => _lines[sceneId] == 0;

  String speakerLabel(ScriptCue cue) {
    if (cue.kind != 'dialogue') return cue.role;
    final speakers = cue.roles;
    String label(String id) {
      final name = _names[_key(id)] ?? '';
      final role = speakers.length == 1 && cue.role.isNotEmpty
          ? cue.role
          : name.isEmpty
          ? id
          : name;
      final actor = _actors[_key(id)];
      return actor == null || actor.isEmpty ? role : '$role ($actor)';
    }

    return speakers.isEmpty ? cue.role : speakers.map(label).join(' & ');
  }
}

String _key(String value) => value.trim().toUpperCase();

/// The [roles] that [ids] stand for, in their order. Ids match
/// case-insensitively by id or name; the id counts first, because a renamed
/// role keeps it and another role may have taken over the name.
List<ScriptRole> rolesMeant(Iterable<String> ids, List<ScriptRole> roles) {
  final wanted = {for (final id in ids) _key(id)}..remove('');
  if (wanted.isEmpty) return const [];
  final known = {for (final role in roles) _key(role.id)};
  return [
    for (final role in roles)
      if (wanted.contains(_key(role.id)) ||
          wanted.contains(_key(role.name)) && !known.contains(_key(role.name)))
        role,
  ];
}

/// Display names for the selected role [ids], in the order of [roles] (see
/// [rolesMeant]); unknown ids keep their spelling.
List<String> roleNames(Iterable<String> ids, List<ScriptRole> roles) {
  final known = {
    for (final role in roles) ...[_key(role.id), _key(role.name)],
  };
  return [
    for (final role in rolesMeant(ids, roles))
      role.name.isEmpty ? role.id : role.name,
    for (final id in ids)
      if (!known.contains(_key(id))) id.trim(),
  ];
}

/// A short label for the selected roles: the name for one role, otherwise
/// the count ('2 Rollen'). Empty when nothing is selected.
String roleLabel(Iterable<String> ids, List<ScriptRole> roles) {
  final names = roleNames(ids, roles);
  return switch (names.length) {
    0 => '',
    1 => names.single,
    _ => '${names.length} Rollen',
  };
}

/// Ids of the roles the cast list assigns to [personId].
Set<String> assignedRoleIds(List<ScriptRole> roles, int? personId) => {
  if (personId != null)
    for (final role in roles)
      if (role.personId == personId) role.id,
};

/// The roles a production card shows: the reader selection when one is
/// stored, otherwise the roles the cast list assigns to [personId].
List<String> cardRoleNames(
  Production production,
  JsonMap preferences,
  int? personId,
) {
  final prefix = 'reader.${production.id}';
  final selected = {
    ...jsonList(preferences['$prefix.roles']).map((v) => v.toString()),
    if ((preferences['$prefix.role'] as String? ?? '').isNotEmpty)
      preferences['$prefix.role'] as String,
  };
  if (selected.isNotEmpty) return roleNames(selected, production.roles);
  if (preferences['$prefix.assignedRoles'] == false) return const [];
  return roleNames(
    assignedRoleIds(production.roles, personId),
    production.roles,
  );
}

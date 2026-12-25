import '../../../scripts/domain/line_learning.dart' show isGroupSpeaker;
import '../script_source.dart';

final _spaces = RegExp(r'\s+');

/// Finds the roles a text calls by their name. Whole names only: ROBERT 1 is
/// not found in 'Robert 10', a genitive ('Martas Brief') counts for nobody.
class RoleNames {
  RoleNames(Iterable<SourceRole> roles) {
    for (final role in roles) {
      final name = role.name.trim();
      if (name.length > 1 &&
          name.contains(RegExp(r'\p{L}', unicode: true)) &&
          !isGroupSpeaker(name)) {
        _ids.putIfAbsent(_key(name), () => role.id);
      }
    }
    if (_ids.isEmpty) return;
    final names = _ids.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    _pattern = RegExp(
      r'(?:^|[^\p{L}\p{N}])('
      '${names.map((n) => n.split(' ').map(RegExp.escape).join(r'\s+')).join('|')}'
      r')(?=$|[^\p{L}\p{N}])',
      caseSensitive: false,
      unicode: true,
    );
  }
  final _ids = <String, String>{};
  RegExp? _pattern;

  static String _key(String name) =>
      name.trim().replaceAll(_spaces, ' ').toUpperCase();

  /// The ids of the roles [text] names, in the order they appear.
  Set<String> idsIn(String text) => {for (final m in placesIn(text)) m.id};

  /// The same with where the names stand.
  Iterable<({String id, int start, int end})> placesIn(String text) sync* {
    final pattern = _pattern;
    if (pattern == null) return;
    for (final match in pattern.allMatches(text)) {
      final id = _ids[_key(match.group(1)!)];
      if (id == null) continue;
      yield (id: id, start: match.end - match[1]!.length, end: match.end);
    }
  }
}

/// Who is on stage in which scene: a role that speaks there, or that a
/// direction names.
class StagePresence {
  StagePresence._(this.speaking, this.named, this._namedIn);

  factory StagePresence.of(ScriptSource source) {
    final names = RoleNames(source.roles);
    final speaking = <String, Set<String>>{}, named = <String, Set<String>>{};
    final namedIn = <String, Set<String>>{};
    for (final block in source.blocks) {
      if (block.kind == BlockKind.dialogue) {
        (speaking[block.sceneId] ??= {}).addAll(block.roles);
      } else if (block.kind == BlockKind.direction) {
        final ids = names.idsIn(block.text);
        if (ids.isEmpty) continue;
        (named[block.sceneId] ??= {}).addAll(ids);
        namedIn[block.id] = ids;
      }
    }
    return StagePresence._(speaking, named, namedIn);
  }

  /// With [namedIn], the role ids by block, for somebody who has read more
  /// out of the text than the names of the roles.
  factory StagePresence.reading(
    ScriptSource source,
    Map<String, Set<String>> namedIn,
  ) {
    final speaking = <String, Set<String>>{}, named = <String, Set<String>>{};
    for (final block in source.blocks) {
      if (block.kind == BlockKind.dialogue) {
        (speaking[block.sceneId] ??= {}).addAll(block.roles);
      }
      if (namedIn[block.id] case final ids?) {
        (named[block.sceneId] ??= {}).addAll(ids);
      }
    }
    return StagePresence._(speaking, named, namedIn);
  }

  /// Role ids by scene id, in the order they appear.
  final Map<String, Set<String>> speaking, named;
  final Map<String, Set<String>> _namedIn;

  /// The roles that speak in [block] or that it names.
  Iterable<String> rolesIn(SourceBlock block) =>
      block.kind == BlockKind.dialogue
      ? {...block.roles, ...?_namedIn[block.id]}
      : _namedIn[block.id] ?? const {};

  bool speaks(String sceneId, String roleId) =>
      speaking[sceneId]?.contains(roleId) ?? false;

  /// Whether a direction names the role in a scene it has no line in.
  bool isSilent(String sceneId, String roleId) =>
      !speaks(sceneId, roleId) && (named[sceneId]?.contains(roleId) ?? false);
}

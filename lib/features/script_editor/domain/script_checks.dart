import 'dart:math';

import 'free/free_lines.dart';
import 'planning/stage_presence.dart' show RoleNames;
import 'script_source.dart';
import 'script_statistics.dart';

/// What [checkScript] found.
enum ScriptIssueKind {
  roleWithoutLines,
  similarRoles,
  emptyScene,
  emptyLine,

  /// A spoken line without a speaker: cannot be published.
  lineWithoutRole,
  sameSceneNumber,
  unusualMicrophone,

  /// Two roles of one scene with the same microphone.
  sharedMicrophone,
}

/// Something worth a look. The ids say where to jump to.
class ScriptIssue {
  const ScriptIssue(
    this.kind,
    this.message, {
    this.sceneId,
    this.blockId,
    this.roleIds = const [],
  });
  final ScriptIssueKind kind;
  final String message;
  final String? sceneId, blockId;
  final List<String> roleIds;

  /// Whether publishing is refused because of it.
  bool get blocksPublishing => kind == ScriptIssueKind.lineWithoutRole;
}

/// All issues of [source]: first the roles, then the script in playing
/// order. Parked scenes are not looked at, and in one that is written freely
/// nothing is wrong yet.
List<ScriptIssue> checkScript(ScriptSource source) {
  final script = source.played;
  final statistics = ScriptStatistics.of(script);
  final byRole = {for (final r in statistics.roles) r.roleId: r};
  final roles = {for (final r in script.roles) r.id: r};
  final issues = <ScriptIssue>[];

  final parked = {
    for (final s in source.scenes)
      if (s.parked) s.id,
  };
  final parkedRoles = {
    for (final b in source.blocks)
      if (parked.contains(b.sceneId)) ...b.roles,
  };
  final free = [
    for (final s in script.scenes)
      if (s.isFree) s,
  ];
  final roleNames = free.isEmpty ? null : RoleNames(script.roles);
  final onFreePages = {for (final s in free) ...roleNames!.idsIn(s.draft)};
  for (final role in script.roles) {
    if (byRole[role.id]!.lines == 0 && !onFreePages.contains(role.id)) {
      issues.add(
        ScriptIssue(
          ScriptIssueKind.roleWithoutLines,
          parkedRoles.contains(role.id)
              ? '${role.name} hat nur Text in der Ablage.'
              : '${role.name} hat keinen Text.',
          roleIds: [role.id],
        ),
      );
    }
    if (_unusual(role.microphone)) {
      issues.add(
        ScriptIssue(
          ScriptIssueKind.unusualMicrophone,
          'Ungewöhnliches Mikrofon bei ${role.name}: „${role.microphone}“',
          roleIds: [role.id],
        ),
      );
    }
  }
  final names = [for (final r in script.roles) _letters(r.name)];
  for (var i = 0; i < names.length; i++) {
    for (var j = i + 1; j < names.length; j++) {
      final a = script.roles[i], b = script.roles[j];
      // A slip of the pen gives a role with hardly any lines; two that both
      // speak a lot are meant that way (ARIA and DARIA).
      final rare = min(byRole[a.id]!.lines, byRole[b.id]!.lines);
      if (names[i] == names[j] || rare <= 3 && _similar(names[i], names[j])) {
        issues.add(
          ScriptIssue(
            ScriptIssueKind.similarRoles,
            '${a.name} und ${b.name} heißen fast gleich.',
            roleIds: [a.id, b.id],
          ),
        );
      }
    }
  }

  final numbers = <String, int>{};
  for (final s in script.scenes) {
    numbers[s.number.trim()] = (numbers[s.number.trim()] ?? 0) + 1;
  }
  final lines = <String, List<SourceBlock>>{};
  for (final b in script.blocks) {
    (lines[b.sceneId] ??= []).add(b);
  }
  final linesByScene = {for (final s in statistics.scenes) s.sceneId: s};
  for (final scene in script.scenes) {
    final name = sceneName(scene), blocks = lines[scene.id] ?? const [];
    void add(
      ScriptIssueKind kind,
      String message, {
      String? blockId,
      List<String> roleIds = const [],
    }) => issues.add(
      ScriptIssue(
        kind,
        message,
        sceneId: scene.id,
        blockId: blockId,
        roleIds: roleIds,
      ),
    );
    if (scene.number.trim().isNotEmpty && numbers[scene.number.trim()]! > 1) {
      add(
        ScriptIssueKind.sameSceneNumber,
        'Die Nummer ${scene.number.trim()} gibt es mehrmals.',
      );
    }
    if (scene.isFree) continue;
    if (blocks.every((b) => b.text.trim().isEmpty)) {
      add(ScriptIssueKind.emptyScene, '$name ist noch leer.');
    }
    final microphones = <String, List<String>>{};
    for (final id in linesByScene[scene.id]?.linesByRole.keys ?? <String>[]) {
      final number = roles[id]?.microphone.trim() ?? '';
      if (int.tryParse(number) != null) {
        (microphones[number] ??= []).add(id);
      }
    }
    for (final MapEntry(key: number, value: ids) in microphones.entries) {
      if (ids.length < 2) continue;
      add(
        ScriptIssueKind.sharedMicrophone,
        '$name: ${ids.map((id) => roles[id]!.name).join(' und ')} haben '
        'beide Mikrofon $number.',
        roleIds: ids,
      );
    }
    for (final block in blocks) {
      if (block.kind == BlockKind.dialogue &&
          !block.roles.any(roles.containsKey)) {
        add(
          ScriptIssueKind.lineWithoutRole,
          'Rolle fehlt in $name.',
          blockId: block.id,
        );
      } else if (block.text.trim().isEmpty && block.microphone.trim().isEmpty) {
        add(
          ScriptIssueKind.emptyLine,
          'Leere Zeile in $name.',
          blockId: block.id,
        );
      }
      if (_unusual(block.microphone)) {
        add(
          ScriptIssueKind.unusualMicrophone,
          'Ungewöhnliches Mikrofon in $name: „${block.microphone}“',
          blockId: block.id,
          roleIds: block.roles,
        );
      }
    }
  }
  return issues;
}

/// The played scenes that are written freely: they have to be put in order
/// before they can be published.
List<SourceScene> freeScenes(ScriptSource source) => [
  for (final scene in source.scenes)
    if (!scene.parked && scene.isFree) scene,
];

/// The played lines whose speaker is missing; publishing asks for one.
/// With [sceneIds], only lines in those scenes are checked.
List<String> linesWithoutRole(ScriptSource source, {Set<String>? sceneIds}) => [
  for (final block in withoutHidden(source.played).blocks)
    if ((sceneIds == null || sceneIds.contains(block.sceneId)) &&
        block.kind == BlockKind.dialogue &&
        block.roles.isEmpty)
      block.id,
];

/// What people call [scene]: 'Szene 3', or its title when it has no number.
String sceneName(SourceScene scene) {
  final number = scene.number.trim(), title = scene.title.trim();
  if (number.isEmpty) return title.isEmpty ? 'Szene' : '„$title“';
  return RegExp(r'^\d').hasMatch(number) ? 'Szene $number' : number;
}

/// The theater has microphones 1 to 24, and hand-held and standing ones.
bool _unusual(String microphone) {
  for (final part in microphone.split(RegExp(r'[,/+&]|\bund\b'))) {
    final text = part.trim().toLowerCase();
    if (text.isEmpty) continue;
    final number = int.tryParse(text);
    if (number == null
        ? !RegExp(r'mikro|headset|funk|hand|stand|steh').hasMatch(text)
        : number < 1 || number > 24) {
      return true;
    }
  }
  return false;
}

/// Names that differ only in case, spaces, accents or signs are the same.
String _letters(String name) => name
    .toLowerCase()
    .replaceAll('ß', 'ss')
    .replaceAll('ä', 'ae')
    .replaceAll('ö', 'oe')
    .replaceAll('ü', 'ue')
    .replaceAll(RegExp('[éèê]'), 'e')
    .replaceAll(RegExp('[áàâ]'), 'a')
    .replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

final _digits = RegExp(r'\d+');

bool _similar(String a, String b) {
  // WACHE 1 and WACHE 2 are two roles.
  if (a.contains(_digits) || b.contains(_digits)) return false;
  final shorter = min(a.length, b.length);
  if (shorter < 4 || (a.length - b.length).abs() > 2) return false;
  return letterDistance(a, b) <= (shorter < 8 ? 1 : 2);
}

/// How many letters to add, drop, change or swap with the next one.
int letterDistance(String a, String b) {
  var before = <int>[], last = [for (var j = 0; j <= b.length; j++) j];
  for (var i = 1; i <= a.length; i++) {
    final row = [i, ...List.filled(b.length, 0)];
    for (var j = 1; j <= b.length; j++) {
      final same = a[i - 1] == b[j - 1];
      row[j] = min(min(row[j - 1], last[j]) + 1, last[j - 1] + (same ? 0 : 1));
      if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) {
        row[j] = min(row[j], before[j - 2] + 1);
      }
    }
    before = last;
    last = row;
  }
  return last.last;
}

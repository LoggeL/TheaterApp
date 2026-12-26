import 'dart:math';

import 'free/free_lines.dart';
import 'script_checks.dart';
import 'script_editor.dart';
import 'script_search.dart';
import 'script_source.dart';

// Roles are also named in directions and cues ("MARTA geht ab"). Automatic
// microphone cues and a member's own entrances go by these names, so they
// have to follow when a role is renamed.

/// A place where a role is named. It ends with the name itself.
class Mention extends SearchHit {
  const Mention(
    super.blockId,
    super.start,
    super.end, {
    super.sceneId,
    super.parked,
    this.ending = 0,
  });

  /// How many characters of a genitive follow: one in 'Idas Hut' and 'Klaus’
  /// Hut', two in 'Ida's Hut'.
  final int ending;
}

/// Where directions and cues name the role [roleId], also in the genitive, in
/// playing order, those in parked scenes last. In a free text the names of
/// who speaks count as well: they are all it has of its roles. 'FRAU KRÖGER' does not name
/// KRÖGER when both are roles, or when that is to be the [newName].
List<Mention> roleMentions(
  ScriptSource source,
  String roleId, {
  String newName = '',
}) {
  final name = source.roles.where((r) => r.id == roleId).firstOrNull?.name;
  if (name == null) return const [];
  return _find(source, [
    name,
    newName,
    for (final role in source.roles)
      if (role.id != roleId) role.name,
  ], (found) => found == roleName(name));
}

/// Places where any of [names] stands and [wanted] accepts it; the longest
/// name counts.
List<Mention> _find(
  ScriptSource source,
  Iterable<String> names,
  bool Function(String name) wanted,
) {
  final all = {for (final name in names) roleName(name)}..remove('');
  if (all.isEmpty) return const [];
  final longest = all.toList()..sort((a, b) => b.length.compareTo(a.length));
  final pattern = RegExp(
    '(?:${longest.map((n) => RegExp.escape(n).replaceAll(' ', r'\s+')).join('|')})'
    r'(?=s?(?![\p{L}\p{N}]))',
    caseSensitive: false,
    unicode: true,
  );
  final parked = {
    for (final s in source.scenes)
      if (s.parked) s.id,
  };
  return [
    for (final block in asWritten(source).blocks)
      if (block.kind != BlockKind.dialogue || block is FreeLine)
        for (final m in pattern.allMatches(block.text))
          if (!_afterLetter(block.text, m.start) &&
              wanted(roleName(m[0]!)) &&
              !(block is FreeLine &&
                  block.kind == BlockKind.dialogue &&
                  m.end > block.lead))
            if (_ending(block.text, m) case final ending?)
              if (hitIn(block, m.start, m.end) case final hit)
                Mention(
                  hit.blockId,
                  hit.start,
                  hit.end,
                  sceneId: hit.sceneId,
                  parked: parked.contains(block.sceneId),
                  ending: ending,
                ),
  ];
}

/// What a genitive adds to the name [m], as a length; null when it is not
/// the name but another word.
int? _ending(String text, Match m) {
  final next = text.substring(m.end, min(m.end + 3, text.length));
  if (_letter.matchAsPrefix(next) != null) {
    // 'Ottos', but not 'eins' for the role EIN.
    final first = m[0]![0];
    return first == first.toUpperCase() ? 1 : null;
  }
  if (next.isEmpty || !_apostrophe.hasMatch(next[0])) return 0;
  if (RegExp(
    r'^.s(?![\p{L}\p{N}])',
    caseSensitive: false,
    unicode: true,
  ).hasMatch(next)) {
    return 2;
  }
  // Not the end of a quotation.
  final quoted = m.start > 0 && RegExp('[\'‚‘]').hasMatch(text[m.start - 1]);
  return _hisses(m[0]!) && !quoted ? 1 : 0;
}

final _apostrophe = RegExp("['’]");

/// Names that take an apostrophe in the genitive: 'Klaus’ Hut'.
bool _hisses(String name) =>
    RegExp(r'[sßxz]$', caseSensitive: false).hasMatch(name);

final _letter = RegExp(r'[\p{L}\p{N}]', unicode: true);
bool _afterLetter(String text, int index) =>
    index > 0 && _letter.hasMatch(text[index - 1]);

/// A name in a direction or cue that is no role, but probably means
/// [roleId]: what the role was called before, or a slip of the pen.
class StaleMention {
  const StaleMention({
    required this.hit,
    required this.found,
    required this.roleId,
    required this.former,
  });
  final SearchHit hit;

  /// As it stands there.
  final String found;
  final String roleId;

  /// Its earlier name; otherwise one that is nearly the same.
  final bool former;
}

/// The mentions that no longer find their role. Only names in capitals
/// count, as the plays write them, so that 'der Gast' is not taken for a
/// role. [formerNames] holds earlier names by role id. Parked scenes and those
/// that are written freely are not looked at.
List<StaleMention> staleMentions(
  ScriptSource source, {
  Map<String, Set<String>> formerNames = const {},
}) {
  final script = _structured(source.played);
  final names = {for (final r in script.roles) roleName(r.name)};
  final former = <String, String>{};
  for (final role in script.roles) {
    for (final name in {
      // Roles of an old play have their first name for an id.
      if (role.id == role.id.toUpperCase()) role.id,
      ...?formerNames[role.id],
    }) {
      final key = roleName(name);
      if (key.length > 1 && _letter.hasMatch(key) && !names.contains(key)) {
        former[key] = role.id;
      }
    }
  }
  final blocks = {for (final b in script.blocks) b.id: b};
  String textAt(SearchHit hit) =>
      blocks[hit.blockId]!.text.substring(hit.start, hit.end);
  bool loud(String text) => text == text.toUpperCase();
  final stale = [
    if (former.isNotEmpty)
      for (final hit in _find(script, [
        ...names,
        ...former.keys,
      ], former.containsKey))
        if (loud(textAt(hit)))
          StaleMention(
            hit: hit,
            found: textAt(hit),
            roleId: former[roleName(textAt(hit))]!,
            former: true,
          ),
  ];

  // Words of the names, and whose they are.
  final words = <String, String>{};
  for (final role in script.roles) {
    for (final word in roleName(role.name).split(' ')) {
      words[word] = role.id;
    }
  }
  final known = {
    ...words.keys,
    for (final name in former.keys) ...name.split(' '),
  };
  final odd = <String, List<SearchHit>>{};
  for (final block in script.blocks) {
    // Where everything is in capitals, they say nothing.
    if (block.kind == BlockKind.dialogue || loud(block.text)) continue;
    for (final m in _loudWord.allMatches(block.text)) {
      if (_afterLetter(block.text, m.start) || known.contains(m[0])) continue;
      (odd[m[0]!] ??= []).add(SearchHit(block.id, m.start, m.end));
    }
  }
  for (final MapEntry(key: word, value: hits) in odd.entries) {
    // What stands there again and again is meant.
    if (hits.length > 2) continue;
    final meant = words.keys.where((name) => _slip(word, name)).toList();
    if (meant.length != 1) continue;
    for (final hit in hits) {
      stale.add(
        StaleMention(
          hit: hit,
          found: word,
          roleId: words[meant.single]!,
          former: false,
        ),
      );
    }
  }
  final order = {for (final (i, b) in script.blocks.indexed) b.id: i};
  return stale..sort((a, b) {
    final lines = order[a.hit.blockId]!.compareTo(order[b.hit.blockId]!);
    return lines != 0 ? lines : a.hit.start.compareTo(b.hit.start);
  });
}

/// Only what is in order: without the free texts and what lies beneath them.
ScriptSource _structured(ScriptSource source) {
  final hidden = withoutHidden(source);
  return identical(hidden, source)
      ? source
      : ScriptSource(
          productionId: source.productionId,
          roles: source.roles,
          scenes: [
            for (final scene in source.scenes)
              if (!scene.isFree) scene,
          ],
          blocks: hidden.blocks,
        );
}

final _loudWord = RegExp(r'\p{Lu}{5,}(?![\p{L}\p{N}])', unicode: true);

/// MATRA for MARTA; but WACHEN are several WACHE, and BRÜDER more than one
/// BRUDER.
bool _slip(String word, String name) {
  if (name.length < 5 || word.startsWith(name) || name.startsWith(word)) {
    return false;
  }
  String plain(String text) =>
      text.replaceAll('Ä', 'A').replaceAll('Ö', 'O').replaceAll('Ü', 'U');
  return plain(word) != plain(name) && letterDistance(word, name) == 1;
}

/// Puts [name] in place of [hits], in capitals where they are and otherwise
/// like a name ('Frau Kröger'), in the genitive where that stood. One step of
/// undo; returns how many.
int replaceMentions(
  ScriptEditor editor,
  Iterable<SearchHit> hits,
  String name,
) => editor.together(() {
  final byText = <(String, String), List<SearchHit>>{};
  for (final hit in hits) {
    (byText[(hit.blockId, hit.sceneId)] ??= []).add(hit);
  }
  var count = 0;
  for (final MapEntry(key: (id, sceneId), value: places) in byText.entries) {
    var text = id.isEmpty
        ? editor.draft(sceneId).value
        : editor.block(id).value?.text;
    if (text == null) continue;
    places.sort((a, b) => b.start.compareTo(a.start));
    for (final hit in places) {
      final end = hit.end + (hit is Mention ? hit.ending : 0);
      if (end > text!.length) continue;
      final there = text.substring(hit.start, hit.end);
      final loud = there == there.toUpperCase();
      final ending = text.substring(hit.end, end);
      text = text.replaceRange(
        hit.start,
        end,
        [
          loud ? roleName(name) : _asName(name),
          if (ending.isNotEmpty)
            if (_hisses(name))
              '’'
            else if (_letter.hasMatch(ending))
              ending
            else
              loud ? 'S' : 's',
        ].join(),
      );
      count++;
    }
    id.isEmpty
        ? editor.updateScene(sceneId, draft: text)
        : editor.updateBlock(id, text: text);
  }
  return count;
});

/// 'FRAU KRÖGER' as it stands in a sentence.
String _asName(String name) => roleName(name).replaceAllMapped(
  RegExp(r'(\p{L})(\p{L}*)', unicode: true),
  (m) => '${m[1]}${m[2]!.toLowerCase()}',
);

extension RoleMentions on ScriptEditor {
  /// See [roleMentions].
  List<Mention> mentionsOf(String roleId, {String newName = ''}) =>
      roleMentions(source, roleId, newName: newName);

  /// Renames a role and, with [mentions], also where directions and cues
  /// name it: one step of undo. Returns how many places that were. When
  /// another role has the name already, nothing happens but what
  /// [updateRole] says.
  int renameRole(String id, String name, {bool mentions = true}) => together(
    () {
      final hits = mentions ? mentionsOf(id, newName: name) : const <Mention>[];
      String? called() =>
          source.roles.where((r) => r.id == id).firstOrNull?.name;
      final was = called();
      updateRole(id, name: name);
      final now = called();
      if (now == null || roleName(now) != roleName(name)) return 0;
      // Its sheet has the name as well, for the time without the role.
      for (final card in source.cards) {
        if (card.kind == CardKind.figure &&
            card.role == id &&
            roleName(card.title) == roleName(was!)) {
          updateCard(card.id, {'title': now});
        }
      }
      return hits.isEmpty ? 0 : replaceMentions(this, hits, name);
    },
  );

  /// See [staleMentions]; knows the names roles had while this device
  /// followed the script, and in the editions it looked at.
  List<StaleMention> findStaleMentions() => staleMentions(
    source,
    formerNames: switch (this) {
      ScriptEditorHistory(:final formerRoleNames) => formerRoleNames,
      _ => const {},
    },
  );
}

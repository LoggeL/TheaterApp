import '../../../casting/domain/casting.dart' show normalizeName;
import '../../../scripts/domain/line_learning.dart' show isGroupSpeaker;
import '../script_source.dart';
import 'casting_check.dart' show Player;
import 'stage_presence.dart';

// Who a direction means: 'Ensemble 1 und 3 tragen den Tisch', 'ENSEMBLE 2
// (Kim)', 'Kim stolpert', 'Das Ensemble tanzt'.

final _letter = RegExp(r'[\p{L}\p{N}]', unicode: true);
bool _afterLetter(String text, int at) =>
    at > 0 && (_letter.hasMatch(text[at - 1]) || text[at - 1] == '-');

/// The parts that are not roles of their own.
const ensembleName = 'ENSEMBLE';

/// 'ENSEMBLE 3', 'WACHE 2 (KIM)': one of several, and which.
({String name, int number})? numberedName(String name) {
  final m = _numberedName.firstMatch(roleName(name));
  return m == null ? null : (name: m[1]!, number: int.parse(m[2]!));
}

final _numberedName = RegExp(
  r'^(.*\p{L})\s*(\d{1,3})(?:\s*\(.*\))?$',
  unicode: true,
);

/// Whether [name] is one part of the ensemble, 'ENSEMBLE 3' or 'ENSEMBLE
/// (KIM)', and not all of it.
bool isEnsemblePart(String name) =>
    roleName(name).startsWith(RegExp('$ensembleName[ \\d(]')) &&
    !isGroupSpeaker(name);

/// People as a text names them: with all of their name, the first one alone,
/// or with the beginning of the last ('Kim B.').
class PeopleNames {
  PeopleNames(Iterable<Player> people) {
    for (final player in people) {
      final words = [
        for (final word in player.name.split(RegExp(r'\s+')))
          if (normalizeName(word) case final plain when plain.isNotEmpty) plain,
      ];
      if (words.isEmpty) continue;
      final named = (player: player, words: words);
      (_byFirst[words.first] ??= []).add(named);
      if (words.length > 1) (_byLast[words.last] ??= []).add(named);
    }
  }
  final _byFirst = <String, List<_Named>>{}, _byLast = <String, List<_Named>>{};

  static const _name = r"\p{Lu}[\p{L}\p{M}]*(?:[-'’]\p{L}[\p{L}\p{M}]*)*";
  static final _word = RegExp(_name, unicode: true);
  static final _next = RegExp('[ \u00a0]+($_name)(\\.?)', unicode: true);
  static final _small = RegExp(r'\p{Ll}', unicode: true);

  /// 'Eine Rose' is a flower.
  static final _counted = RegExp(
    r'(?:^|[^\p{L}])(?:k?ein(?:e[rnms]?)?|zwei|drei)\s+$',
    caseSensitive: false,
    unicode: true,
  );

  /// Everybody [text] names; with more than one of [PersonPlace.people] it
  /// does not say who of them. A genitive ('Kims Hut') counts for nobody.
  List<PersonPlace> placesIn(String text) {
    final places = <PersonPlace>[];
    if (_byFirst.isEmpty) return places;
    var from = 0;
    for (final m in _word.allMatches(text)) {
      if (m.start < from || _afterLetter(text, m.start)) continue;
      final place = _placeAt(text, m);
      if (place == null) continue;
      places.add(place);
      from = place.end;
    }
    return places;
  }

  PersonPlace? _placeAt(String text, Match m) {
    var people = _byFirst[normalizeName(m[0]!)];
    if (people == null) return null;
    final before = text.substring(m.start < 8 ? 0 : m.start - 8, m.start);
    if (_counted.hasMatch(before)) return null;
    var end = m.end;
    while (true) {
      final next = _next.matchAsPrefix(text, end);
      if (next == null) break;
      final written = next[1]!, word = normalizeName(written);
      final whole = people!
          .where((p) => p.words.skip(1).contains(word))
          .toList();
      final short = whole.isNotEmpty || written.length > 3
          ? const <_Named>[]
          : people
                .where((p) => p.words.skip(1).any((w) => w.startsWith(word)))
                .toList();
      if (whole.isNotEmpty) {
        people = whole;
        end = next.end - next[2]!.length;
      } else if (short.isNotEmpty &&
          (written.length == 1 || next[2]!.isNotEmpty)) {
        people = short;
        end = next.end;
      } else {
        // 'Kim Schulze' is somebody else than Kim Beispiel.
        if (end == m.end &&
            !isGroupSpeaker(written) &&
            (written.length == 1 || _small.hasMatch(written))) {
          return null;
        }
        break;
      }
    }
    // 'Klaus’ Hut', but not the end of a quotation.
    if (end < text.length &&
        '\'’'.contains(text[end]) &&
        !(m.start > 0 && '\'‚‘'.contains(text[m.start - 1]))) {
      return null;
    }
    final plain = normalizeName(text.substring(m.start, end));
    final exact = people!.where((p) => p.words.join(' ') == plain).toList();
    return PersonPlace(m.start, end, text.substring(m.start, end), [
      for (final p in exact.isEmpty ? people : exact) p.player,
    ]);
  }

  /// Whom [text] means if it is nothing but a name, here also the last one
  /// alone; nobody when it is something else.
  List<Player> called(String text) {
    final name = text.trim();
    final place = placesIn(name).firstOrNull;
    if (place != null && place.start == 0) {
      final rest = name.substring(place.end);
      if (rest.isEmpty || rest == '.') return place.people;
      return const [];
    }
    return [
      if (name.isNotEmpty && _word.matchAsPrefix(name) != null)
        for (final p in _byLast[normalizeName(name)] ?? const <_Named>[])
          p.player,
    ];
  }

  bool isFirst(String word) => _byFirst.containsKey(normalizeName(word));
}

typedef _Named = ({Player player, List<String> words});

/// Where a text names somebody by their own name.
class PersonPlace {
  const PersonPlace(this.start, this.end, this.text, this.people);
  final int start, end;
  final String text;
  final List<Player> people;
}

/// Where a text names a part, with the name of a person who is to play it if
/// there is one beside it.
class PartPlace {
  const PartPlace(this.role, this.start, this.end, [this.called]);
  final SourceRole role;
  final int start, end;
  final Called? called;

  PartPlace _by(Called called, {int? from, int? to}) =>
      PartPlace(role, from ?? start, to ?? end, called);
}

typedef Called = ({String text, List<Player> people});

/// Where a text names everybody of a group: 'Das Ensemble tanzt'.
class GroupPlace {
  const GroupPlace(this.name, this.start, this.end);
  final String name;
  final int start, end;
}

typedef DirectionReading = ({
  List<PartPlace> parts,
  List<GroupPlace> groups,

  /// Beside those of [PartPlace.called].
  List<PersonPlace> people,
});

/// Reads who a direction is about.
class DirectionReader {
  DirectionReader(this.roles, this.names) : _roleNames = RoleNames(roles) {
    for (final role in roles) {
      _byId[role.id] = role;
      final numbered = numberedName(role.name);
      if (numbered != null) {
        (_families[numbered.name] ??= {}).putIfAbsent(
          numbered.number,
          () => role,
        );
      }
      if (isEnsemblePart(role.name)) continue;
      _roleWords.addAll(normalizeName(role.name).split(' '));
    }
    _families[ensembleName] ??= {};
    final bases = _families.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    _numbered = RegExp(
      '(${bases.map((b) => RegExp.escape(b).replaceAll(' ', r'\s+')).join('|')})'
      r'\s*(?:Nr\.?\s*)?(\d{1,3})(?![\p{L}\p{N}])',
      caseSensitive: false,
      unicode: true,
    );
  }
  final List<SourceRole> roles;
  final PeopleNames names;
  final RoleNames _roleNames;
  final _byId = <String, SourceRole>{};

  /// 'ENSEMBLE' with its parts by their numbers, and other names like it.
  final _families = <String, Map<int, SourceRole>>{};

  /// Of names that roles have, so that a character called like a member is
  /// not taken for them.
  final _roleWords = <String>{};
  late final RegExp _numbered;

  /// Parts of the ensemble a text names, but the cast list does not.
  static const _unlisted = 'unlisted:';
  static bool isUnlisted(SourceRole role) => role.id.startsWith(_unlisted);

  /// The parts of a group: of 'ENSEMBLE' the numbered ones, those found so
  /// far included.
  Iterable<SourceRole> partsOf(String group) =>
      _families[roleName(group)]?.values ?? const [];

  SourceRole? _partOf(String family, int number) {
    final parts = _families[family]!;
    if (family != ensembleName) return parts[number];
    return parts[number] ??= SourceRole(
      id: '$_unlisted$family $number',
      name: '$family $number',
    );
  }

  /// The name for one more.
  String get nextPart {
    final taken = _families[ensembleName]!.keys;
    final most = taken.fold(0, (most, n) => n > most ? n : most);
    return '$ensembleName ${most + 1}';
  }

  static final _bracket = RegExp(r'\s*\(([^()]{1,80})\)');
  static final _and = RegExp(r'\s*(?:,|/|&|\+|\bund\b)\s*');
  static final _more = RegExp(
    r'\s*(,\s*und|,|/|&|\+|und|u\.|sowie|bis|-|–)\s*(\d{1,3})'
    r'(?![\p{L}\p{N}]|[.:]\d)',
    unicode: true,
  );
  static final _noun = RegExp(r'\s+(\p{Lu}\p{Ll}+)', unicode: true);
  static final _is = RegExp(r'\s*(?:=|:|–|-|,?\s*gespielt von)\s*');
  static final _roleIs = RegExp(r'\s*(?:=|,?\s*gespielt von)\s*');
  static final _over = RegExp(r'\s*(?:$|[,;.)/\n])');
  static final _before = RegExp(r'^\s*(\(|als|=|:|–)\s*$');
  static final _closing = RegExp(r'\s*\)');
  static final _group = RegExp(
    r'(ALLE ANDEREN|ALLE|BEIDE|CHOR|ENSEMBLE|GRUPPE|STIMMEN|Ensemble|Chor)'
    r'(?![\p{L}\p{N}]|-\p{L})',
    unicode: true,
  );

  /// The people in brackets, one entry for each; null when anything else
  /// stands there.
  List<Called>? _calledIn(String inside) {
    final called = [
      for (final name in inside.split(_and))
        (text: name.trim(), people: names.called(name)),
    ];
    return called.any((c) => c.people.isEmpty) ? null : called;
  }

  static Called _oneOf(List<Called> called) => (
    text: called.map((c) => c.text).join(', '),
    people: {
      for (final c in called)
        for (final p in c.people) p.key: p,
    }.values.toList(),
  );

  DirectionReading read(String text) {
    final parts = _partsIn(text);
    final people = names.placesIn(text);
    bool within(int at) => parts.any((p) => at >= p.start && at < p.end);

    // 'Kim (Ensemble 3)', 'Kim als Ensemble 3'.
    for (final (i, part) in parts.indexed) {
      if (part.called != null) continue;
      final place = people.where((p) => p.end <= part.start).lastOrNull;
      if (place == null || within(place.start)) continue;
      final between = _before.firstMatch(text.substring(place.end, part.start));
      if (between == null) continue;
      final closing = between[1] == '('
          ? _closing.matchAsPrefix(text, part.end)
          : null;
      if (between[1] == '(' && closing == null) continue;
      parts[i] = part._by(
        (text: place.text, people: place.people),
        from: place.start,
        to: closing?.end,
      );
    }

    final groups = <GroupPlace>[];
    for (final m in _group.allMatches(text)) {
      if (_afterLetter(text, m.start) || within(m.start)) continue;
      // 'Ensemble (Kim, Robin)' and 'Kim (Ensemble)' are not everybody.
      final bracket = _bracket.matchAsPrefix(text, m.end);
      if (bracket != null && _calledIn(bracket[1]!) != null) continue;
      final before = people.where((p) => p.end <= m.start).lastOrNull;
      if (before != null &&
          _before.hasMatch(text.substring(before.end, m.start))) {
        continue;
      }
      groups.add(GroupPlace(roleName(m[1]!), m.start, m.end));
    }
    return (
      parts: parts,
      groups: groups,
      people: [
        for (final place in people)
          if (!within(place.start) &&
              !_roleWords.contains(normalizeName(place.text)))
            place,
      ],
    );
  }

  List<PartPlace> _partsIn(String text) {
    final parts = <PartPlace>[];
    var from = 0;
    for (final m in _numbered.allMatches(text)) {
      if (m.start < from || _afterLetter(text, m.start)) continue;
      from = _numberedAt(text, m, parts);
    }
    for (final place in _roleNames.placesIn(text)) {
      if (parts.any((p) => place.start < p.end && place.end > p.start)) {
        continue;
      }
      final (called, end) = _calledAfter(text, place.end, _roleIs);
      parts.add(PartPlace(_byId[place.id]!, place.start, end, called));
    }
    return parts..sort((a, b) => a.start.compareTo(b.start));
  }

  /// 'ENSEMBLE 1, 2 und 4', 'Ensemble 1 (Kim), 3 (Robin)'. Returns where it
  /// ends.
  int _numberedAt(String text, Match m, List<PartPlace> into) {
    final family = roleName(m[1]!);
    final found = <PartPlace>[];
    // Those no name was given for yet.
    var open = <int>[];
    void add(int number, int start, int end) {
      final role = _partOf(family, number);
      if (role == null) return;
      open.add(found.length);
      found.add(PartPlace(role, start, end));
    }

    var last = int.parse(m[2]!), at = m.end;
    add(last, m.start, at);
    while (true) {
      final bracket = _bracket.matchAsPrefix(text, at);
      final called = bracket == null ? null : _calledIn(bracket[1]!);
      if (called != null && open.isNotEmpty) {
        if (called.length == open.length) {
          for (final (i, index) in open.indexed) {
            found[index] = found[index]._by(called[i], to: bracket!.end);
          }
        } else if (open.length == 1) {
          found[open.single] = found[open.single]._by(
            _oneOf(called),
            to: bracket!.end,
          );
        }
        open = [];
        at = bracket!.end;
      }
      final more = _more.matchAsPrefix(text, at);
      if (more == null) break;
      // 'Ensemble 1 und 3 Stühle'.
      final noun = _noun.matchAsPrefix(text, more.end)?[1];
      if (noun != null && !isGroupSpeaker(noun) && !names.isFirst(noun)) break;
      final number = int.parse(more[2]!);
      if (const {'bis', '-', '–'}.contains(more[1])) {
        if (number <= last || number - last > 40) break;
        for (var n = last + 1; n < number; n++) {
          add(n, at, more.end);
        }
      }
      add(number, at, more.end);
      last = number;
      at = more.end;
    }
    if (open.length == 1 && found.length == 1) {
      final (called, end) = _calledAfter(text, at, _is);
      if (called != null) {
        found[0] = found[0]._by(called, to: end);
        at = end;
      }
    }
    into.addAll(found);
    return at;
  }

  /// Who is named right after a part: '(Kim)', '= Kim'.
  (Called?, int end) _calledAfter(String text, int at, RegExp sign) {
    if (_bracket.matchAsPrefix(text, at) case final bracket?) {
      final called = _calledIn(bracket[1]!);
      return called == null ? (null, at) : (_oneOf(called), bracket.end);
    }
    final equals = sign.matchAsPrefix(text, at);
    if (equals == null || equals.end == at) return (null, at);
    final place = names
        .placesIn(text.substring(equals.end))
        .where((p) => p.start == 0)
        .firstOrNull;
    if (place == null) return (null, at);
    final end = equals.end + place.end;
    if (_over.matchAsPrefix(text, end) == null) return (null, at);
    return ((text: place.text, people: place.people), end);
  }

  /// Who the name of a role itself says: 'ENSEMBLE 3 (KIM)', 'ENSEMBLE KIM'.
  Called? calledBy(SourceRole role) {
    final name = role.name.trim();
    final bracket = RegExp(r'\(([^()]+)\)$').firstMatch(name);
    final rest =
        bracket?[1] ??
        (isEnsemblePart(name)
            ? name
                  .substring(ensembleName.length)
                  .replaceFirst(RegExp(r'^[\s\d\-–:,/]+'), '')
            : '');
    final people = names.called(rest);
    return people.isEmpty ? null : (text: rest.trim(), people: people);
  }

  /// A line that begins with the name of who says it: '(Kim) Hierher!'.
  Called? calledAtStart(String text) {
    if (!text.startsWith('(')) return null;
    final bracket = _bracket.matchAsPrefix(text);
    if (bracket == null) return null;
    final called = _calledIn(bracket[1]!);
    return called?.length == 1 ? called!.single : null;
  }
}

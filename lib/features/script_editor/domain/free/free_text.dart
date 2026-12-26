import '../export/exported_text.dart';
import '../script_checks.dart' show letterDistance;
import '../script_parser.dart';
import '../script_source.dart';
import '../story/story_text.dart';

export 'apply_structure.dart' show applyStructure;

/// How much a free text may hold; the server refuses more.
const freeTextLimit = 60000;

/// How long the text of one line may be; the server refuses a longer one.
const lineTextLimit = 20000;

/// Whether the scene is written freely at the moment: its [SourceScene.draft]
/// stands for it, not its lines.
bool isFree(SourceScene scene) => scene.isFree;

/// The lines of a scene as one would write them on a page, to go on freely:
/// 'ANNA: Text', directions in brackets, and between two of them an empty
/// line. [planLocally] reads the same lines from it again. Cues are not on the
/// page; they stay with the lines.
String freeTextOf(ScriptSource source, String sceneId) {
  final names = {for (final role in source.roles) role.id: role.name};
  return [
    for (final block in source.blocks)
      if (block.sceneId == sceneId && isOnPage(block)) _written(block, names),
  ].join('\n\n');
}

/// Whether [block] is part of the text one writes freely: something is said
/// or done in it.
bool isOnPage(SourceBlock block) =>
    (block.kind == BlockKind.dialogue || block.kind == BlockKind.direction) &&
    block.text.trim().isNotEmpty;

String _written(SourceBlock block, Map<String, String> names) {
  final text = trimmedLines(block.text);
  final whole = block.kind == BlockKind.direction
      ? directionText(text)
      : '${_label(block, names)}: $text';
  // Further lines of the same one are known by the space before them.
  return whole.replaceAll('\n', '\n${ExportWords.goesOn}');
}

String _label(SourceBlock block, Map<String, String> names) {
  final known = [for (final id in block.roles) ?names[id]];
  return known.isEmpty ? ExportWords.nobody : known.join(' & ');
}

/// [text] without blanks around it and at the ends of its lines.
String trimmedLines(String text) =>
    text.trim().split('\n').map((line) => line.trimRight()).join('\n');

/// The first words of a free text, for a list in which the scene has no title.
/// Costs the same however long the text is.
String firstWords(String text, {int most = 40}) {
  var from = 0;
  while (from < text.length && text[from].trim().isEmpty) {
    from++;
  }
  // Enough to know how it goes on, also with an indent here and there.
  final end = from + most * 4;
  return shortened(
    text.substring(from, end < text.length ? end : text.length),
    most,
  );
}

/// How a passage reads as a speech and as a direction: what [name] says, and
/// all of it as it stands in the text.
typedef SpeechReading = ({String name, String said, String written});

/// One line a free text is to become.
class StructuredLine {
  const StructuredLine({
    required this.kind,
    this.role,
    required this.text,
    this.speech,
    this.unclear = false,
  });

  /// [BlockKind.dialogue] or [BlockKind.direction].
  final BlockKind kind;

  /// Who speaks, as a role of the script is written or a new name; several
  /// are joined with ' & '. Null for a direction, and for a speech nobody has
  /// yet.
  final String? role;
  final String text;

  /// Both readings of the passage, when a name stands before it. [copyWith]
  /// goes from one to the other without losing the name.
  final SpeechReading? speech;

  /// Worth a look: a guess of this device; from Codex the first line of a new
  /// role whose name does not surely stand there, or one this device was sure
  /// about and reads differently.
  final bool unclear;

  /// With another [kind] or [role]. A speech that turns out to be a direction
  /// has the name before it back, and the other way round.
  StructuredLine copyWith({
    BlockKind? kind,
    String? role,
    String? text,
    bool? unclear,
  }) {
    final next = kind ?? this.kind, spoken = next == BlockKind.dialogue;
    final turned = next != this.kind, speech = this.speech;
    return StructuredLine(
      kind: next,
      role: spoken ? role ?? this.role ?? speech?.name : null,
      text:
          text ??
          (speech == null || !turned
              ? this.text
              : spoken && this.text == speech.written
              ? speech.said
              : !spoken && this.text == speech.said
              ? speech.written
              : this.text),
      speech: speech,
      unclear: unclear ?? this.unclear,
    );
  }
}

/// How a free text is to be put in order, to look through first.
class StructurePlan {
  const StructurePlan({
    required this.lines,
    this.newRoles = const [],
    this.sure = false,
  });

  /// With the names in [lines] that are no role of [source] yet.
  factory StructurePlan.of(
    List<StructuredLine> lines,
    ScriptSource source, {
    bool sure = false,
  }) {
    final known = {for (final role in source.roles) roleName(role.name)};
    final added = <String, String>{};
    for (final line in lines) {
      if (line.role case final role? when line.kind == BlockKind.dialogue) {
        for (final name in speakersNamed(role, source.roles)) {
          final key = roleName(name);
          if (!known.contains(key)) added[key] ??= name;
        }
      }
    }
    return StructurePlan(
      lines: List.unmodifiable(lines),
      newRoles: List.unmodifiable(added.values),
      sure: sure,
    );
  }

  final List<StructuredLine> lines;

  /// Names in [lines] that are no role of the script yet.
  final List<String> newRoles;

  /// No line is [StructuredLine.unclear], and no word got lost.
  final bool sure;
}

/// Puts [text] in order on this device, by the names and signs in it. What is
/// not surely a speech is a direction with all its words.
StructurePlan planLocally(String text, ScriptSource source) {
  final passages = readFreely(text, roles: source.roles);
  SpeechReading reading(List<String> speakers, String said, String written) =>
      (name: speakers.join(' & '), said: said, written: written);
  final lines = [
    for (final p in passages)
      p.spoken
          ? StructuredLine(
              kind: BlockKind.dialogue,
              role: p.speakers.isEmpty ? null : p.speakers.join(' & '),
              text: p.text,
              speech: reading(p.speakers, p.text, p.written),
              unclear: !p.sure,
            )
          : StructuredLine(
              kind: BlockKind.direction,
              text: p.text,
              speech: switch (p.maybe) {
                final maybe? => reading(maybe.speakers, maybe.text, p.written),
                null => null,
              },
              unclear: !p.sure,
            ),
  ];
  final plan = StructurePlan.of(lines, source);
  return StructurePlan(
    lines: plan.lines,
    newRoles: plan.newRoles,
    sure:
        lines.isNotEmpty &&
        !lines.any((line) => line.unclear) &&
        sameWords(text, plan),
  );
}

/// Whether [plan] says what [text] says, but for the names of the speakers:
/// every word and every full stop, in the same order.
bool sameWords(String text, StructurePlan plan) =>
    _placesIn(text, plan.lines) != null;

/// The plan Codex made of [text] in [lines], if it kept all words; null
/// otherwise. Brackets around directions go, as on this device. A line is
/// [StructuredLine.unclear] when this device was sure about the passage and
/// reads it differently, and when it is the first one of a new role whose name
/// does not surely stand there.
StructurePlan? planFrom(
  String text,
  List<StructuredLine> lines,
  ScriptSource source,
) {
  final places = _placesIn(text, lines);
  if (places == null) return null;
  final met = {for (final role in source.roles) roleName(role.name)};
  List<String> speakers(StructuredLine line) =>
      line.kind == BlockKind.dialogue && line.role != null
      ? [
          for (final name in speakersNamed(line.role!, source.roles))
            roleName(name),
        ]
      : const [];
  final own = planLocally(text, source).lines;
  final ownPlaces = _placesIn(text, own) ?? const [];
  var next = 0;

  /// What this device was sure of at [place].
  Iterable<StructuredLine> sureAt(_Place place) {
    while (next < ownPlaces.length && ownPlaces[next].end <= place.start) {
      next++;
    }
    var end = next;
    while (end < ownPlaces.length && ownPlaces[end].start < place.end) {
      end++;
    }
    return own.sublist(next, end).where((line) => !line.unclear);
  }

  String plain(String text) =>
      trimmedLines(text.replaceAll('\n${ExportWords.goesOn}', '\n'));
  final read = <StructuredLine>[];
  for (final (i, line) in lines.indexed) {
    final said = plain(line.text), place = places[i];
    // Only a bracket. A name nobody has written anything for yet stays.
    if (said.isEmpty &&
        (line.kind != BlockKind.dialogue || line.role == null)) {
      continue;
    }
    final names = speakers(line), here = sureAt(place);
    final named = {for (final line in here) ...speakers(line)};
    final unclear =
        here.any(
          (own) =>
              own.kind != line.kind ||
              speakers(own).join('&') != names.join('&'),
        ) ||
        names.any((name) => !met.contains(name) && !named.contains(name));
    met.addAll(names);
    read.add(
      line.kind == BlockKind.dialogue
          ? StructuredLine(
              kind: BlockKind.dialogue,
              role: line.role,
              text: said,
              speech: (
                name: line.role ?? '',
                said: said,
                written: plain(text.substring(place.start, place.end)),
              ),
              unclear: unclear,
            )
          : StructuredLine(
              kind: BlockKind.direction,
              text: bareDirection(said),
              unclear: unclear,
            ),
    );
  }
  return StructurePlan.of(
    read,
    source,
    sure: !read.any((line) => line.unclear),
  );
}

/// The scenes [text] consists of, if it has two or more headings that are
/// surely some; null otherwise. What stands before the first one comes without
/// a title. Only the headings go, and with them their numbers: a scene has one
/// by itself.
List<({String title, String text})>? splitScenes(String text) {
  final lines = text.replaceAll(RegExp(r'\r\n?'), '\n').split('\n');
  final headings = <int, String>{};
  for (final (i, line) in lines.indexed) {
    if (line.trim().isEmpty || line.startsWith(ExportWords.goesOn)) continue;
    // "…in der / 3. Szene: da war es kalt" is a sentence that goes on.
    final before = i == 0 ? '' : lines[i - 1].trimRight();
    if (before.isNotEmpty && !_sentenceEnd.hasMatch(before)) continue;
    if (sureHeading(line) case final heading?) headings[i] = heading.title;
  }
  if (headings.length < 2) return null;
  final starts = headings.keys.toList();
  String part(int from, int to) =>
      lines.sublist(from, to).join('\n').replaceAll(_blankLines, '');
  final before = part(0, starts.first);
  return [
    if (before.isNotEmpty) (title: '', text: before),
    for (final (i, start) in starts.indexed)
      (
        title: headings[start]!,
        text: part(
          start + 1,
          i + 1 < starts.length ? starts[i + 1] : lines.length,
        ),
      ),
  ];
}

final _sentenceEnd = RegExp(r'[.!?…:)\]]["”“»«’)\]]*$');

/// Around a text, but not the blanks a line begins with.
final _blankLines = RegExp(r'^(?:[^\S\n]*\n)+|\s+$');

typedef _Place = ({int start, int end});

/// Where each of [lines] stands in [text], with the name before it; null when
/// words are missing, new or changed.
List<_Place>? _placesIn(String text, List<StructuredLine> lines) {
  final signs = _Signs(text);
  // Where each line may end, and with which beginning. Hardly ever more than
  // one.
  final ways = <Map<int, int>>[
    {0: 0},
  ];
  for (final line in lines) {
    final wanted = _Signs(line.text), ends = <int, int>{};
    for (final from in ways.last.keys) {
      for (final said in _beginnings(line, wanted, signs, from)) {
        ends[said + wanted.length] ??= from;
      }
    }
    if (ends.isEmpty) return null;
    ways.add(ends);
  }
  var end = signs.length;
  if (!ways.last.containsKey(end)) return null;
  final places = <_Place>[];
  for (final way in ways.skip(1).toList().reversed) {
    final from = way[end]!;
    places.add((start: signs.placeOf(from), end: signs.placeOf(end)));
    end = from;
  }
  return places.reversed.toList();
}

/// Where the words of [line] may begin in [text] when it does so at [from]:
/// there, or behind the name of who speaks.
List<int> _beginnings(
  StructuredLine line,
  _Signs wanted,
  _Signs text,
  int from,
) {
  final spoken = line.kind == BlockKind.dialogue, start = text.placeOf(from);
  final found = [if (text.has(wanted, from)) from];
  for (
    var i = from + 1;
    i <= text.length && text.placeOf(i) - start <= 160;
    i++
  ) {
    if (!text.has(wanted, i)) continue;
    final before = text.text.substring(start, text.placeOf(i));
    if (spoken ? _isName(before, line) : _isDirection.hasMatch(before)) {
      found.add(i);
    }
  }
  return found;
}

final _isDirection = RegExp(
  r'^[^\p{L}\p{N}]*(?:regie|regieanweisung|anweisung)\s*:[^\p{L}\p{N}]*$',
  caseSensitive: false,
  unicode: true,
);
final _nameEnd = RegExp(r'[^\p{L}\p{N}]+$', unicode: true);
final _name = RegExp(
  r"^[^\p{L}\p{N}]*[\p{L}\p{N}][\p{L}\p{N}\s.,'’&+/\-–()]*$",
  unicode: true,
);
final _letters = RegExp(r'[\p{L}\p{N}]+', unicode: true);
final _setOff = RegExp(r'[^\p{L}\p{N} ]|  ', unicode: true);

/// Whether [before] is only the name of who speaks [line], and what sets it
/// off: 'IDA:', 'Ida –', 'IDA' in the line above, 'I.' for short.
bool _isName(String before, StructuredLine line) {
  final name = before.replaceFirst(_nameEnd, '');
  if (!_name.hasMatch(name)) return false;
  final end = before.substring(name.length), here = _nameWords(name);
  final who = _nameWords('${line.role ?? ''} ${line.speech?.name ?? ''}');
  final capitals = name == roleName(name);
  if (here.any((word) => who.any((other) => _isShortFor(word, other)))) {
    // What stands in brackets behind it is said.
    return (capitals && end.isNotEmpty || _setOff.hasMatch(end)) &&
        (!name.contains('(') || here.every(who.contains));
  }
  // Somebody else has it now.
  return capitals && end.contains(':') && !name.contains('(');
}

Set<String> _nameWords(String text) => {
  for (final m in _letters.allMatches(roleName(text))) m[0]!,
};

/// 'KL' and 'KLR' are KLARA, and 'KLRAA' is only written in a hurry.
bool _isShortFor(String word, String name) {
  if (name.startsWith(word)) return true;
  if (word[0] != name[0]) return false;
  var at = 0;
  for (final letter in word.split('')) {
    at = name.indexOf(letter, at) + 1;
    if (at == 0) return word.length > 3 && letterDistance(word, name) <= 2;
  }
  return true;
}

/// The signs of a text that count as its words: no blanks, and nothing that
/// only sets off names and directions.
class _Signs {
  _Signs(this.text) {
    for (var i = 0; i < text.length; i++) {
      final unit = text.codeUnitAt(i);
      if (_isSilent(unit)) continue;
      _units.add(unit);
      _places.add(i);
    }
  }
  final String text;
  final _units = <int>[], _places = <int>[];

  int get length => _units.length;
  int placeOf(int index) => index < length ? _places[index] : text.length;

  bool has(_Signs other, int from) {
    if (from + other.length > length) return false;
    for (var i = 0; i < other.length; i++) {
      if (_units[from + i] != other._units[i]) return false;
    }
    return true;
  }

  static final _silent = '()[]:-*_#\\|~`<>=•'.codeUnits.toSet();
  static bool _isSilent(int unit) =>
      unit <= 0x20 ||
      _silent.contains(unit) ||
      const {0x85, 0xa0, 0xad, 0x1680, 0x3000, 0xfeff}.contains(unit) ||
      // Spaces, hyphens and dashes.
      unit >= 0x2000 && unit <= 0x2015 ||
      unit >= 0x2028 && unit <= 0x202f ||
      unit >= 0x205f && unit <= 0x2064;
}

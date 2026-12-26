import 'dart:math';

import '../export/exported_text.dart';
import '../script_parser.dart';
import '../script_source.dart';
import '../story/story_text.dart';
import 'speaker_label.dart';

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

/// How the scenes of [source] that have no title begin, by their id: with the
/// first words of their free text, or of their lines. These are words of the
/// play, so only for whom may read all of it.
Map<String, String> sceneBeginnings(ScriptSource source) {
  final begins = {
    for (final scene in source.scenes)
      if (scene.title.trim().isEmpty)
        scene.id: scene.isFree ? firstWords(scene.draft) : '',
  };
  for (final block in source.blocks) {
    if (begins[block.sceneId] == '' && isOnPage(block)) {
      begins[block.sceneId] = firstWords(block.text);
    }
  }
  return begins..removeWhere((_, words) => words.isEmpty);
}

/// A passage with a word before it that says what it is, a [kind] of line: what
/// it is without that, and all of it as it stands in the text. Before a speech
/// the [name] is that of who speaks, and empty where the app wrote that nobody
/// has it yet; before a cue it is the word itself, which may turn out to be a
/// role; before a direction there is none.
typedef LabelReading = ({
  BlockKind kind,
  String name,
  String said,
  String written,
});

/// One line a free text is to become.
class StructuredLine {
  const StructuredLine({
    required this.kind,
    this.role,
    required this.text,
    this.label,
    this.meant,
    this.unclear = false,
  });

  /// The server only knows speeches and directions; the cues among these are
  /// found by [planFrom].
  final BlockKind kind;

  /// Who speaks, as a role of the script is written or a new name; several
  /// are joined with ' & '. Null for what nobody says, and for a speech
  /// nobody has yet.
  final String? role;
  final String text;

  /// The passage with the word before it, if one stands there. [copyWith]
  /// takes it for a label only where it says what the line is: in "Emmi – komm
  /// her!" the name is one for EMMI, and a word when ANNA says it, as "LICHT:"
  /// is in a direction.
  final LabelReading? label;

  /// Who the name before the passage is, once somebody has said that it is
  /// another one for a role: 'BENNO' where 'Benni' stands.
  final String? meant;

  /// Worth a look: a guess of this device; from Codex the first line of a new
  /// role whose name does not surely stand there, or one this device was sure
  /// about and reads differently.
  final bool unclear;

  /// Whether the word before the passage is not in [text], but became [role]
  /// or [kind].
  bool get dropsLabel =>
      label != null && text == label!.said && text != label!.written;

  /// With another [kind] or [role]. The word before the passage goes when it
  /// says just that, and is there again for everything else.
  StructuredLine copyWith({
    BlockKind? kind,
    String? role,
    String? text,
    String? meant,
    bool? unclear,
  }) {
    final next = kind ?? this.kind, spoken = next == BlockKind.dialogue;
    final who = !spoken
        ? null
        : role ??
              this.role ??
              switch (label) {
                (kind: BlockKind.dialogue, name: != '', said: _, written: _) =>
                  label!.name,
                _ => null,
              };
    return StructuredLine(
      kind: next,
      role: who,
      text:
          text ??
          (this.text == _reading(this.kind, this.role, this.meant)
              ? _reading(next, who, meant ?? this.meant)
              : this.text),
      label: label,
      meant: meant ?? this.meant,
      unclear: unclear ?? this.unclear,
    );
  }

  String _reading(BlockKind kind, String? role, String? meant) =>
      switch (label) {
        null => text,
        final label =>
          _says(label, kind, role, meant) ? label.said : label.written,
      };

  /// Whether the word of [label] says no more than that a line is of this
  /// [kind], or that [role] speaks.
  static bool _says(
    LabelReading label,
    BlockKind kind,
    String? role,
    String? meant,
  ) => kind != BlockKind.dialogue || label.name.isEmpty
      ? label.kind == kind
      : samePeople(label.name, role) ||
            meant != null && samePeople(meant, role);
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
/// not surely a speech or a cue is a direction with all its words.
StructurePlan planLocally(String text, ScriptSource source) {
  final passages = readFreely(text, roles: source.roles);
  LabelReading reading(
    BlockKind kind,
    List<String> speakers,
    String said,
    String written,
  ) => (
    kind: kind,
    name: kind.isCue
        ? cueIn(written, maybe: true)?.word ?? ''
        : speakers.join(' & '),
    said: said,
    written: written,
  );
  final lines = [
    for (final p in passages)
      StructuredLine(
        kind: p.kind,
        role: p.speakers.isEmpty ? null : p.speakers.join(' & '),
        text: p.text,
        label: switch (p.maybe) {
          final maybe? => reading(
            maybe.kind,
            maybe.speakers,
            maybe.text,
            p.written,
          ),
          null when p.kind == BlockKind.direction => _asDirection(
            p.text,
            p.written,
          ),
          null => reading(p.kind, p.speakers, p.text, p.written),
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

/// How a direction reads that has lost the word before it; null if it has not.
LabelReading? _asDirection(String text, String written) =>
    _Signs(text).length == _Signs(written).length
    ? null
    : (kind: BlockKind.direction, name: '', said: text, written: written);

/// Whether [plan] says what [text] says, but for the words before the
/// passages: every word and every full stop, in the same order. A name may
/// only be missing where it is the one of who speaks there, or was said to be
/// ([StructuredLine.meant]), and "LICHT:" only before a cue of that kind.
bool sameWords(String text, StructurePlan plan) =>
    _placesIn(text, plan.lines) != null;

/// The plan Codex made of [text] in [lines], if it kept all words; null
/// otherwise. Brackets around directions go, as on this device, and cues are
/// what this device takes for one: to Codex they are directions. A line is
/// [StructuredLine.unclear] when this device was sure about the passage and
/// reads it differently, and when it is the first one of a new role whose name
/// does not surely stand there.
StructurePlan? planFrom(
  String text,
  List<StructuredLine> lines,
  ScriptSource source,
) {
  final found = _placesIn(text, lines);
  if (found == null) return null;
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
  final (answer, places) = _withCues(
    text,
    (lines, found),
    [
      for (final (i, place) in ownPlaces.indexed)
        if (own[i].label?.kind.isCue ?? false) (own[i], place),
    ],
  );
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
  for (final (i, line) in answer.indexed) {
    final said = plain(line.text), place = places[i];
    // Only a bracket. A name nobody has written anything for yet stays.
    if (said.isEmpty &&
        (line.kind != BlockKind.dialogue || line.role == null)) {
      continue;
    }
    final names = speakers(line), here = sureAt(place);
    final written = plain(text.substring(place.start, place.end));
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
      line.label != null
          ? line.copyWith(unclear: unclear || line.unclear)
          : line.kind == BlockKind.dialogue
          ? StructuredLine(
              kind: BlockKind.dialogue,
              role: line.role,
              text: said,
              label: (
                kind: BlockKind.dialogue,
                name: speakersNamed(line.role ?? '', source.roles).join(' & '),
                said: said,
                written: written,
              ),
              unclear: unclear,
            )
          : StructuredLine(
              kind: BlockKind.direction,
              text: bareDirection(said),
              label: _asDirection(bareDirection(said), written),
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

/// The [answer] of Codex with the [cues] of this device in the directions they
/// begin in; what stands around one there is a direction of its own.
(List<StructuredLine>, List<_Place>) _withCues(
  String text,
  (List<StructuredLine>, List<_Place>) answer,
  List<(StructuredLine, _Place)> cues,
) {
  final lines = <StructuredLine>[], places = <_Place>[];
  void add(StructuredLine line, _Place place) {
    lines.add(line);
    places.add(place);
  }

  var next = 0;
  for (final (i, line) in answer.$1.indexed) {
    final place = answer.$2[i];
    var at = place.start;
    void rest(int end) {
      final said = text.substring(at, end);
      if (_Signs(said).length == 0) return;
      add(StructuredLine(kind: line.kind, text: said), (start: at, end: end));
    }

    while (next < cues.length && cues[next].$2.start < place.start) {
      next++;
    }
    for (; next < cues.length && cues[next].$2.start < place.end; next++) {
      if (line.kind != BlockKind.direction) continue;
      final (cue, here) = cues[next];
      final whole = here.end <= place.end, end = whole ? here.end : place.end;
      final own = whole ? cue : _shorter(cue, text.substring(here.start, end));
      if (own == null) continue;
      rest(here.start);
      add(own, (start: here.start, end: end));
      at = end;
    }
    at == place.start ? add(line, place) : rest(place.end);
  }
  return (lines, places);
}

/// The [cue] as far as [written] goes, where Codex begins another line in it.
StructuredLine? _shorter(StructuredLine cue, String written) {
  final whole = trimmedLines(written), label = cue.label!;
  final here = cueIn(whole, maybe: true);
  if (here == null) return null;
  return StructuredLine(
    kind: cue.kind,
    text: cue.kind.isCue ? here.text : whole,
    label: (
      kind: label.kind,
      name: label.name,
      said: here.text,
      written: whole,
    ),
    unclear: cue.unclear || here.text == whole,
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

/// Where each of [lines] stands in [text], with the word before it; null when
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
        // As little as possible is a name: in "Anna: Anna / ANNA: Ja." she
        // says hers first.
        final end = said + wanted.length;
        ends[end] = max(from, ends[end] ?? 0);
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
/// there, or behind the name of who speaks or the kind of cue.
List<int> _beginnings(
  StructuredLine line,
  _Signs wanted,
  _Signs text,
  int from,
) {
  final found = [if (text.has(wanted, from)) from];
  final start = text.placeOf(from), spoken = line.kind == BlockKind.dialogue;
  bool labels(String before) => spoken
      ? labelNames(before, line.label?.name ?? line.role ?? '')
      : line.kind == BlockKind.direction
      ? _isDirection.hasMatch(before)
      : labelsCue(before, line.kind);
  if (line.label case final label?) {
    // It counts only for what it was read for.
    final written = _Signs(label.written);
    final begin = from + written.length - wanted.length;
    if (line.dropsLabel &&
        begin > from &&
        StructuredLine._says(label, line.kind, line.role, line.meant) &&
        text.has(written, from) &&
        text.has(wanted, begin) &&
        labels(text.text.substring(start, text.placeOf(begin)))) {
      found.add(begin);
    }
    return found;
  }
  for (
    var i = from + 1;
    i <= text.length && text.placeOf(i) - start <= 160;
    i++
  ) {
    if (!text.has(wanted, i)) continue;
    final at = text.placeOf(i), before = text.text.substring(start, at);
    if ((!spoken || _isSetOff(before, text.text, at)) && labels(before)) {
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
final _nameEnd = RegExp(r'[^\p{L}\p{M}\p{N}]*$', unicode: true);
final _setOff = RegExp(r'[^\p{L}\p{M}\p{N} ,]|  ', unicode: true);
final _lineBegins = RegExp(r'(?:^|\n)[^\p{L}\p{M}\p{N}\n]*$', unicode: true);
final _smallLetter = RegExp(r'\p{Ll}', unicode: true);
final _adverb = RegExp(r'\p{Ll}[^\n:.!?„“"]{0,40}:', unicode: true);

/// Whether [before], up to [at] in [text], ends like a name before a speech:
/// 'IDA:', 'Ida –', 'IDA' in the line above, 'Ida leise:', and 'Ida' alone in
/// the last line, with nothing to say yet. "Otto kommt." does not.
bool _isSetOff(String before, String text, int at) {
  final name = before.replaceFirst(_nameEnd, '');
  final end = before.substring(name.length);
  if (end.isEmpty) {
    return at == text.length &&
        _lineBegins.hasMatch(text.substring(0, at - before.length));
  }
  return _setOff.hasMatch(end) ||
      _adverb.matchAsPrefix(text, at) != null ||
      // "ANNA Guten Morgen", but not "ANNA geht ab".
      !end.contains(',') &&
          name == roleName(name) &&
          _smallLetter.matchAsPrefix(text, at) == null;
}

/// The signs of a text that count as its words: no blanks, and nothing that
/// only sets off names and directions.
class _Signs {
  _Signs(this.text) {
    for (var i = 0; i < text.length; i++) {
      final unit = text.codeUnitAt(i);
      if (_isSilent(unit)) continue;
      // "(Er geht ab)." is closed by both, and both go.
      if (unit == 0x2e && i > 0 && ')]'.contains(text[i - 1])) continue;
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

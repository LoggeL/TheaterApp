import 'dart:math';

import 'export/exported_text.dart';
import 'script_editor.dart';
import 'script_source.dart';

/// Recognizes a script in pasted text: a manuscript from a word processor, a
/// PDF or a mail, or rows of the former spreadsheet. [roles] are the ones the
/// script already has. Nothing is dropped: what fits nowhere becomes a
/// direction and is listed in [ParsedScript.unclear]. What the app itself has
/// written into a file comes back as it was ([ExportedText]).
ParsedScript parseScript(String text, {Iterable<SourceRole> roles = const []}) {
  final names = _Names([for (final r in roles) r.name]);
  final result = _Result(names);
  if (ExportedText.of(text) case final export?) {
    for (final role in export.cast) {
      names.listed[role.name] = role.name;
      result.cast[names.written(role.name)] = role;
    }
    _TextParser.exported(export, result).run();
  } else if (!_parseTable(text, result)) {
    _TextParser(_clean(text), result).run();
  }
  return result.build();
}

/// One passage of a text somebody writes freely, see [readFreely].
typedef FreePassage = ({
  BlockKind kind,

  /// Who speaks, as the script writes them or as new names.
  List<String> speakers,
  String text,

  /// The whole passage with the names or the kind of cue before it, as it was
  /// written.
  String written,

  /// What such a word before it says, for a passage of which that is not sure.
  FreeReading? maybe,
  bool sure,
});

/// What a passage is when the word before it is no part of the text.
typedef FreeReading = ({BlockKind kind, List<String> speakers, String text});

/// The speeches, directions and cues of one scene somebody writes freely. The
/// same signs count as in [parseScript], but every line is a paragraph,
/// nothing is taken for a heading or a cast list, and what is not surely a
/// speech or a cue becomes a direction that is not [FreePassage.sure].
List<FreePassage> readFreely(
  String text, {
  Iterable<SourceRole> roles = const [],
}) => _TextParser.free(
  text
      .replaceAll(_goesOn, '')
      .replaceAll(RegExp(r'\r\n?|[\u2028\u2029\u0085\u000B\u000C]'), '\n')
      .replaceAll('\n${ExportWords.goesOn}', '\n$_goesOn'),
  _Result(_Names([for (final r in roles) r.name])),
).readFreely();

/// The roles [name] stands for, as [roles] writes them: more than one for
/// 'ANNA & BENNO', none for [ExportWords.nobody].
List<String> speakersNamed(String name, Iterable<SourceRole> roles) {
  final names = _Names([for (final r in roles) r.name]);
  return names.exactly(name) ?? names.split(name);
}

/// The heading [line] surely is, for a text that comes in several scenes.
({String number, String title})? sureHeading(String line) {
  final heading = _heading(line);
  return heading == null || !heading.sure
      ? null
      : (number: heading.number, title: heading.title);
}

/// The cue [line] is, if it begins like one: 'LICHT: aus', also in brackets.
/// 'LICHT – aus' [maybe] is one too. Its word may be the name of a role; then
/// somebody says it.
({BlockKind kind, String word, String text})? cueIn(
  String line, {
  bool maybe = false,
}) {
  final text = _unwrapped(line) ?? line, match = _cue.firstMatch(text);
  if (match == null || !maybe && !_cueWithColon.hasMatch(text)) return null;
  final kind = _cueKind(match[1]!), said = _cueText(match);
  return kind == BlockKind.direction
      ? null
      : (kind: kind, word: match[1]!, text: said.isEmpty ? text : said);
}

/// What follows the word; the number of a cue stays.
String _cueText(RegExpMatch cue) =>
    (cue[2] == null ? cue[3]! : '${cue[2]}: ${cue[3]}').trim();

/// Whether [label], written before a text, says that it is a [kind] of cue,
/// and nothing else.
bool labelsCue(String label, BlockKind kind) =>
    _cueLabels[kind]!.hasMatch(label);
final _cueLabels = {
  for (final MapEntry(key: kind, value: words) in _cueWords.entries)
    kind: RegExp(
      '^[^\\p{L}\\p{N}]*(?:$words)[^\\p{L}\\p{N}]*\$',
      caseSensitive: false,
      unicode: true,
    ),
};

/// Without the brackets around the whole of it, or the word before it that
/// says it is a direction.
String bareDirection(String text) =>
    _unwrapped(text) ??
    switch (_direction.firstMatch(text)) {
      final m? when m[1]!.trim().isNotEmpty => m[1]!.trim(),
      _ => text,
    };

/// In place of [ExportWords.goesOn], which is a space like any other below.
const _goesOn = '\u0001';

String _clean(String text) => text
    .replaceAll(_goesOn, '')
    .replaceAll(RegExp(r'\r\n?|[\u2028\u2029\u0085\u000B\u000C]'), '\n')
    .replaceAllMapped(
      RegExp(r'\\?\n' + ExportWords.goesOn + r'(\S?)'),
      (m) => m[1]!.isEmpty ? '\n' : '\n$_goesOn${m[1]}',
    )
    .replaceAll(RegExp(r'[\u00A0\u1680\u2000-\u200A\u202F\u205F\u3000]'), ' ')
    // The sign U+200D holds some emoji together.
    .replaceAll(RegExp(r'[\u00AD\u200B\u200C\u200E\u200F\u2060\uFEFF]'), '')
    // Bold names of a chat or a wiki, and what stands in italics as a whole.
    .replaceAll('**', '')
    .replaceAllMapped(_slanted, (m) => m[1]!)
    .replaceAllMapped(RegExp(r'\\([\\`*_~<>\[\]#|&])'), (m) => m[1]!);
final _slanted = RegExp(
  '^\\*((?:\\(|${ExportWords.setting}:)(?:.|\\n$_goesOn)*)\\*\$',
  multiLine: true,
);

/// Separates people who speak together, as `shared-speakers.mjs` does.
final _together = RegExp(
  r'\s*[,&+/]\s*|\s+(?:und|u\.)\s+',
  caseSensitive: false,
);

class _Names {
  _Names(Iterable<String> known)
    : known = {for (final n in known) roleName(n): n};

  /// The names of the script's roles by their [roleName].
  final Map<String, String> known;

  /// The same for the roles an exported file lists.
  final listed = <String, String>{};

  bool knows(String name) => _find(name) != null;
  String? _find(String name) {
    final id = roleName(name);
    return known[id] ?? listed[id];
  }

  /// As the script writes it.
  String written(String name) => _find(name) ?? roleName(name);

  /// The roles [label] names just as the app writes them, whatever signs are
  /// in their names; null if it is anything else.
  List<String>? exactly(String label) {
    if (roleName(label) == ExportWords.nobody && !knows(label)) return const [];
    final parts = label.split(' & ');
    List<String>? from(int start) {
      if (start == parts.length) return const [];
      for (var end = start + 1; end <= parts.length; end++) {
        final name = _find(parts.sublist(start, end).join(' & '));
        final rest = name == null ? null : from(end);
        if (rest != null) return {name!, ...rest}.toList();
      }
      return null;
    }

    return from(0);
  }

  /// The people [label] stands for: 'ROMEO UND JULIA' are two, unless there
  /// is a role of that name only.
  List<String> split(String label) {
    final parts = [
      for (final p in label.split(_together))
        if (p.trim().isNotEmpty) p.trim(),
    ];
    final single = parts.length < 2 || knows(label) && !parts.every(knows);
    return {
      for (final name in single ? [label] : parts) written(name),
    }.toList();
  }
}

class _Block {
  _Block(
    this.kind,
    this.text, {
    this.roles = const [],
    this.microphone = '',
    this.unclear = false,
    this.scene = 0,
  });
  BlockKind kind;
  String text;
  List<String> roles;
  final String microphone;
  bool unclear;

  /// Its scene: 0 is the one the text is pasted into.
  final int scene;
}

class _Scene {
  _Scene(this.number, this.title);
  final String number;
  String title, setting = '';
}

class _Result {
  _Result(this.names);
  final _Names names;
  final blocks = <_Block>[];
  final scenes = <_Scene>[];
  final cast = <String, SourceRole>{};

  /// Each begins with the scene of that number, from 1 on.
  final acts = <({String title, int scene})>[];

  /// How many scenes are played; those after them were put aside.
  int? played;

  ParsedScript build() {
    // The lines of a scene stay together, also when it came in two parts.
    final ordered = [
      for (var scene = 0; scene <= scenes.length; scene++)
        for (final b in blocks)
          if (b.scene == scene) b,
    ];
    return ParsedScript(
      roles: {
        for (final name in [...cast.keys, for (final b in ordered) ...b.roles])
          if (!names.known.containsKey(roleName(name))) name,
      }.toList(),
      scenes: [
        for (final (i, s) in scenes.indexed)
          SourceScene(
            id: 'scene-${i + 1}',
            number: s.number,
            title: s.title,
            setting: s.setting,
            parked: i >= (played ?? scenes.length),
          ),
      ],
      blocks: [
        for (final (i, b) in ordered.indexed)
          SourceBlock(
            id: 'block-${i + 1}',
            sceneId: b.scene == 0 ? '' : 'scene-${b.scene}',
            kind: b.kind,
            roles: b.roles,
            text: b.text.trim(),
            microphone: b.microphone,
          ),
      ],
      unclear: [
        for (final (i, b) in ordered.indexed)
          if (b.unclear) i,
      ],
      cast: cast.values.toList(),
      acts: [
        for (final act in acts)
          if (act.scene <= (played ?? scenes.length))
            (title: act.title, sceneId: 'scene-${act.scene}'),
      ],
    );
  }
}

// ---------------------------------------------------------------- Tables

const _categories = {
  'schauspieler': BlockKind.dialogue,
  'anweisung': BlockKind.direction,
  'technik': BlockKind.technical,
  'licht': BlockKind.lighting,
  'einspieler': BlockKind.audio,
  'ton': BlockKind.audio,
  'requisiten': BlockKind.props,
  'requisite': BlockKind.props,
  'mikrofon': BlockKind.microphone,
};
bool _isCategory(String cell) {
  final name = cell.trim().toLowerCase();
  return _categories.containsKey(name) ||
      name == 'rolle' ||
      name == 'szenenbeginn';
}

typedef _Columns = ({int scene, int category, int role, int mic, int text});

/// Rows copied from the spreadsheet or its CSV file, with or without the
/// headings; false when [text] is something else.
bool _parseTable(String pasted, _Result result) {
  // Other line breaks belong into a cell.
  final text = pasted
      .replaceAll(RegExp('\r\n?'), '\n')
      .replaceAll('\uFEFF', '');
  for (final separator in const ['\t', ';', ',']) {
    if (!text.contains(separator)) continue;
    final rows = [
      for (final row in _cells(text, separator))
        if (row.any((c) => c.trim().isNotEmpty)) row,
    ];
    final columns = _columns(rows);
    if (columns == null) continue;
    _readTable(
      _header(rows.first) == null ? rows : rows.sublist(1),
      columns,
      result,
    );
    return true;
  }
  return false;
}

List<List<String>> _cells(String text, String separator) {
  final rows = <List<String>>[];
  var row = <String>[], at = 0;
  while (at <= text.length) {
    String cell;
    var end = -1;
    if (at < text.length && text[at] == '"') {
      // The closing quote stands before the next cell; two are one quote.
      for (var i = text.indexOf('"', at + 1); i >= 0;) {
        if (i + 1 < text.length && text[i + 1] == '"') {
          i = text.indexOf('"', i + 2);
          continue;
        }
        if (i + 1 == text.length ||
            text[i + 1] == separator ||
            text[i + 1] == '\n') {
          end = i + 1;
        }
        break;
      }
    }
    if (end >= 0) {
      cell = text.substring(at + 1, end - 1).replaceAll('""', '"');
    } else {
      end = at;
      while (end < text.length && text[end] != separator && text[end] != '\n') {
        end++;
      }
      cell = text.substring(at, end);
    }
    row.add(_clean(cell).trim());
    if (end >= text.length || text[end] == '\n') {
      rows.add(row);
      row = [];
    }
    at = end + 1;
  }
  return rows;
}

_Columns? _header(List<String> row) {
  int find(String pattern) =>
      row.indexWhere((c) => RegExp(pattern, caseSensitive: false).hasMatch(c));
  final category = find(r'^kategorie$'), text = find(r'^text|^anweisung$');
  return category < 0 || text < 0
      ? null
      : (
          scene: find(r'^szene$'),
          category: category,
          role: find(r'^(charakter|rolle|figur|sprecher)$'),
          mic: find(r'^mikro'),
          text: text,
        );
}

_Columns? _columns(List<List<String>> rows) {
  if (rows.isEmpty) return null;
  final header = _header(rows.first);
  if (header != null) return header;
  for (final first in const [1, 0]) {
    final fitting = rows
        .where((r) => r.length > first + 1 && _isCategory(r[first]))
        .length;
    if (fitting * 5 < rows.length * 3) continue;
    return (
      scene: first - 1,
      category: first,
      role: first + 1,
      mic: first + 2,
      text: first + 3,
    );
  }
  return null;
}

void _readTable(List<List<String>> rows, _Columns at, _Result result) {
  String cell(List<String> row, int column) =>
      column < 0 || column >= row.length ? '' : row[column];
  final numbers = {
    for (final row in rows)
      if (cell(row, at.scene) case final n when n.isNotEmpty && n != '0') n,
  };
  // Some lines of one scene go into the scene they are pasted into.
  final keepScenes =
      numbers.length > 1 ||
      rows.any((r) => cell(r, at.category).toLowerCase() == 'szenenbeginn');
  final scenes = <String, int>{};
  int? last;
  for (final row in rows) {
    final number = cell(row, at.scene),
        category = cell(row, at.category),
        role = cell(row, at.role),
        microphone = cell(row, at.mic);
    // Anything behind the last column belongs to the text, too.
    var text = [
      cell(row, at.text),
      for (final c in row.skip(max(at.text, 4) + 1))
        if (c.isNotEmpty) c,
    ].join(' ').trim();
    final name = category.toLowerCase();
    if (name == 'rolle' && role.isNotEmpty) {
      // 'ROMEO UND JULIA' in the cast list is no third person.
      final people = result.names.split(role);
      if (people.length == 1 ||
          !people.every(
            (p) => result.names.knows(p) || result.cast.containsKey(p),
          )) {
        final id = people.length == 1 ? people.single : roleName(role);
        result.cast[id] = SourceRole(
          id: '',
          name: id,
          actor: text,
          microphone: microphone,
        );
      }
      continue;
    }
    var scene = 0, again = false;
    if (keepScenes && number.isNotEmpty && number != '0') {
      scene = scenes[number] ?? 0;
      if (scene == 0) {
        result.scenes.add(_Scene(number, ''));
        scene = scenes[number] = result.scenes.length;
      } else {
        again = last != null && last != scene;
      }
    }
    if (scene != 0) last = scene;
    if (name == 'szenenbeginn' && scene != 0) {
      final heading = _heading(text);
      result.scenes[scene - 1].title = heading == null ? text : heading.title;
      continue;
    }
    final kind =
        _categories[name] ??
        (name.isEmpty && role.isNotEmpty
            ? BlockKind.dialogue
            : BlockKind.direction);
    if (!_categories.containsKey(name) && category.isNotEmpty) {
      text = '$category: $text';
    }
    final spoken = kind == BlockKind.dialogue;
    if (!spoken && role.isNotEmpty) text = '$role: $text';
    result.blocks.add(
      _Block(
        kind,
        text,
        roles: spoken && role.isNotEmpty ? result.names.split(role) : const [],
        microphone: microphone,
        scene: scene,
        unclear:
            again ||
            !_categories.containsKey(name) ||
            spoken && role.isEmpty ||
            !spoken && role.isNotEmpty,
      ),
    );
  }
}

// ------------------------------------------------------------ Manuscripts

const _cueWords = {
  BlockKind.lighting: r'licht|beleuchtung|lichtwechsel|lichtstimmung',
  BlockKind.audio:
      r'ton|sound|musik|einspieler|einspielung|audio|geräusche?|toneinspieler',
  BlockKind.technical: r'technik|bühnentechnik|bühne|umbau|nebel|video|beamer',
  BlockKind.props: r'requisiten?|props?',
  BlockKind.microphone: r'mikrofone?|mikrophone?|mikros?|mics?',
  BlockKind.direction: r'anweisung|regie|regieanweisung',
};
final _anyCue = _cueWords.values.join('|');
final _cue = RegExp(
  '^($_anyCue)\\s*(\\d+(?:[.,]\\d+)?)?\\s*(?::|\\s[–—-]\\s)\\s*(.*)\$',
  caseSensitive: false,
  dotAll: true,
);
final _cueInCapitals = RegExp('^(${roleName(_anyCue)})(?:\\s+(.*))?\$');
final _cueWithColon = RegExp(
  '^(?:$_anyCue)\\s*(?:\\d+(?:[.,]\\d+)?)?\\s*:',
  caseSensitive: false,
);

/// What an author says to himself in the middle of a text: nobody's name.
final _remark = RegExp(
  r'^(?:achtung|anmerkung|frage|hinweis|idee|merke|notiz|offen|ort|todo|to do|'
  r'vorsicht|wichtig|zeit)$',
  caseSensitive: false,
);
final _direction = RegExp(
  '^(?:${_cueWords[BlockKind.direction]})\\s*:\\s*(.*)\$',
  caseSensitive: false,
  dotAll: true,
);
BlockKind _cueKind(String word) => _cueWords.entries
    .firstWhere(
      (e) => RegExp('^(?:${e.value})\$', caseSensitive: false).hasMatch(word),
    )
    .key;

const _sceneWord = r'(?:szene|scene|bild|auftritt)';
const _roman = r'(?:\d+|[IVX]+)';
final _numberedScene = RegExp(
  '^(?:($_roman)\\.?\\s*(?:akt|aufzug)\\s*[,;:–—-]?\\s*)?'
  '(\\d+(?:[.,]\\d+)?)\\s*\\.\\s*$_sceneWord\\b\\s*([:.,–—-]*)\\s*(.*)\$',
  caseSensitive: false,
);
final _sceneNumber = RegExp(
  '^(?:(?:(?:akt|aufzug)\\s*($_roman)|($_roman)\\.\\s*(?:akt|aufzug))'
  '\\s*[,;:/–—-]?\\s*)?'
  '$_sceneWord\\s*(?:nr\\.?\\s*)?(\\d+(?:[.,]\\d+)?[a-z]?)\\b'
  '\\s*([:.,–—-]*)\\s*(.*)\$',
  caseSensitive: false,
);
const _ordinals = [
  'erste', 'zweite', 'dritte', 'vierte', 'fünfte', 'sechste', //
  'siebte', 'achte', 'neunte', 'zehnte', 'elfte', 'zwölfte',
];
final _spelledScene = RegExp(
  '^(${_ordinals.join('|')})[rs]?\\s+$_sceneWord\\b\\s*([:.,–—-]*)\\s*(.*)\$',
  caseSensitive: false,
);
final _unnumberedScene = RegExp(
  '^(?:neue\\s+)?szene(?:\\s*[:–—-]\\s*(.*))?\$',
  caseSensitive: false,
);
final _prologue = RegExp(
  r'^(prolog|epilog|vorspiel|nachspiel|zwischenspiel)(?:\s*[:–—-]\s*(.*))?$',
  caseSensitive: false,
);

final _setting = RegExp('^${ExportWords.setting}\\s*:\\s*(.*)\$');

/// How a cue or a direction is written so that it is read as one again.
String directionText(String text, {String label = 'REGIE'}) {
  final inner = _unwrapped(text);
  // Whoever writes the brackets along means the same.
  if (inner != null && !_cue.hasMatch(inner)) return text;
  return _unwrapped('($text)') != null && !_cue.hasMatch(text)
      ? '($text)'
      : '$label: $text';
}

/// The text of a direction in brackets around the whole line.
String? _unwrapped(String text) {
  if (text.isEmpty) return null;
  final close = switch (text[0]) {
    '(' => ')',
    '[' => ']',
    _ => null,
  };
  if (close == null) return null;
  final end = text.endsWith('$close.') ? text.length - 2 : text.length - 1;
  if (text[end] != close) return null;
  var depth = 0;
  for (var i = 0; i <= end; i++) {
    if (text[i] == text[0]) depth++;
    if (text[i] == close && --depth == 0 && i < end) return null;
  }
  return depth == 0 ? text.substring(1, end).trim() : null;
}

typedef _Heading = ({String number, String title, bool sure});

/// A scene heading; not sure when it could also be a sentence that begins
/// with the word.
_Heading? _heading(String line) {
  final text = line
      .replaceAll(RegExp(r'^[#*_\s]+|[*_\s]+$'), '')
      .replaceAll(RegExp(r'^\[(.*)\]$'), r'$1');
  if (text.length > 120) return null;
  _Heading? make(String number, String? act, String separator, String rest) {
    var title = rest.trim();
    if (title.startsWith('(') && title.endsWith(')')) {
      title = title.substring(1, title.length - 1).trim();
    }
    final sure = title.isEmpty || separator.isNotEmpty;
    if (!sure &&
        (title.split(' ').length > 8 || RegExp(r'[.!?…]$').hasMatch(title))) {
      return null;
    }
    if (act != null) title = title.isEmpty ? 'Akt $act' : 'Akt $act – $title';
    return (number: number.replaceAll(',', '.'), title: title, sure: sure);
  }

  if (_numberedScene.firstMatch(text) case final m?) {
    return make(m[2]!, m[1], m[3]!, m[4]!);
  }
  if (_sceneNumber.firstMatch(text) case final m?) {
    return make(m[3]!, m[1] ?? m[2], m[4]!, m[5]!);
  }
  if (_spelledScene.firstMatch(text) case final m?) {
    final number = _ordinals.indexOf(m[1]!.toLowerCase()) + 1;
    return make('$number', null, m[2]!, m[3]!);
  }
  if (_unnumberedScene.firstMatch(text) case final m?) {
    return make('', null, ':', m[1] ?? '');
  }
  if (_prologue.firstMatch(text) case final m?) {
    final name = '${m[1]![0].toUpperCase()}${m[1]!.substring(1).toLowerCase()}';
    final rest = m[2]?.trim() ?? '';
    return (
      number: '',
      title: rest.isEmpty ? name : '$name – $rest',
      sure: true,
    );
  }
  return null;
}

final _castHeading = RegExp(
  r'^(?:die\s+)?(?:personen|rollen|besetzung|figuren|charaktere|es spielen|mitwirkende|rollenliste|personenverzeichnis)\s*:?$',
  caseSensitive: false,
);
final _castEntry = RegExp(
  r'^(.{1,40}?)(?:\s*[:=]\s*|\s+[–—-]+\s+|\s*\.{2,}\s*|\s*\t+\s*|\s{2,}|\s*\()'
  r'(.+?)\)?$',
);

final _pageNumber = RegExp(
  r'^(?:[-–—]\s*)?(?:seite\s+)?\d{1,4}(?:\s*(?:/|von)\s*\d{1,4})?(?:\s*[-–—])?$',
  caseSensitive: false,
);
final _aside = r'(?:\(([^()]*)\)|\[([^\[\]]*)\])';
final _colon = RegExp('^([^:()\\[\\]]{1,60}?)\\s*(?:$_aside)?\\s*:\\s*(.*)\$');
final _alone = RegExp('^([^:()\\[\\]]{1,60}?)\\s*(?:$_aside)?\\s*:?\$');
final _column = RegExp(
  '^([^:()\\[\\]]{1,60}?)\\s*(?:$_aside)?(?:\\t+| {3,})\\s*(\\S.*)\$',
);
final _dashed = RegExp(
  '^([^:()\\[\\]]{1,60}?)\\s*(?:$_aside)?(?:\\s+[–—-]\\s+|\\.\\s+)(\\S.*)\$',
);
final _adverb = RegExp(
  r'^([^:,()\[\]]{1,40}?),\s*(\p{Ll}[^:]{1,40}):\s*(.*)$',
  unicode: true,
);

final _nameWord = RegExp(r"^[\p{L}\p{N}][\p{L}\p{N}.'’\-]*$", unicode: true);
final _capital = RegExp(r'^[\p{Lu}\p{N}]', unicode: true);
final _smallStart = RegExp(r'^\p{Ll}', unicode: true);
final _letter = RegExp(r'\p{L}', unicode: true);
final _sentenceEnd = RegExp(r'[.!?…:]["“”»«’)\]]*$');
const _smallNameWords = {
  'von',
  'der',
  'die',
  'das',
  'den',
  'dem',
  'des',
  'de',
  'zu',
  'vom',
  'im',
  'und',
  'u.',
  'mit',
};

enum _Case { none, mixed, capitals }

/// Whether [text] could be a name, and how it is written.
_Case _nameCase(String text) {
  if (!_letter.hasMatch(text) || text.length > 60) return _Case.none;
  final parts = text.split(_together);
  // 'der' and 'und' may stand in a name, but are none.
  var capitals = true, named = false;
  for (final part in parts) {
    final words = part.trim().split(RegExp(r'\s+'));
    if (words.length > 4 || part.trim().isEmpty) return _Case.none;
    for (final word in words) {
      if (!_nameWord.hasMatch(word)) return _Case.none;
      if (_smallNameWords.contains(word)) continue;
      if (!_capital.hasMatch(word)) return _Case.none;
      if (word != word.toUpperCase()) capitals = false;
      named = true;
    }
  }
  if (!named) return _Case.none;
  if (RegExp(r'[.]$').hasMatch(text) && text.length > 4 && !capitals) {
    return _Case.none;
  }
  return capitals ? _Case.capitals : _Case.mixed;
}

/// Where the name stands: before its text, or alone above it.
enum _Form { inline, above }

class _Speaker {
  const _Speaker(this.name, this.form, this.text, this.how, {this.roles});
  final String name;

  /// Where it names them exactly.
  final List<String>? roles;
  final _Form form;

  /// What follows on the same line, with a direction from behind the name.
  final String text;
  final _Case how;
}

/// A passage of a free text while it is put together.
class _Passage {
  _Passage(
    this.text, {
    required this.written,
    this.kind = BlockKind.direction,
    this.speakers = const [],
    this.above = false,
    this.maybe,
    this.sure = true,
  });
  String text, written;
  final BlockKind kind;
  bool get spoken => kind == BlockKind.dialogue;
  List<String> speakers;

  /// The name stands in the line above.
  final bool above;
  FreeReading? maybe;
  bool sure;

  /// Without a [joint] [line] was only broken where the paper ended.
  void goOn(String line, String? joint) {
    String on(String text) =>
        joint == null ? _TextParser._join(text, line) : '$text$joint$line';
    text = on(text);
    if (maybe case (:final kind, :final speakers, :final text)?) {
      maybe = (kind: kind, speakers: speakers, text: on(text));
    }
    written = '$written\n$line';
  }
}

enum _LineKind {
  blank,
  heading,
  setting,
  cast,
  cue,
  aside,
  speaker,
  number,
  plain,

  /// Only in what the app has written.
  act,
  store,
}

class _Line {
  _Line(this.raw) : text = raw.trim().replaceAll(RegExp(r' +'), ' ');

  /// One of [ExportedText.lines]: nothing about it is changed.
  _Line.exact(String line)
    : raw = line.split('\n').first,
      text = line.split('\n').first.trim(),
      more = line.contains('\n') ? line.substring(line.indexOf('\n')) : '';
  final String raw, text;

  /// Of a free text, in which nothing is changed.
  _Line.free(this.raw) : text = raw.trim();

  /// What else belongs to it, with the line breaks; most have nothing.
  String more = '';
  String get whole => '$text$more';
  _LineKind kind = _LineKind.plain;
  _Heading? heading;
  _Speaker? speaker;

  /// Whether the speaker, the cue or the heading was guessed.
  bool guessed = false;
}

class _TextParser {
  _TextParser(String text, this.result) : exported = false {
    for (final raw in text.split('\n')) {
      final line = _Line(raw.replaceFirst(_goesOn, ''));
      if (raw.startsWith(_goesOn) &&
          _exact(line) == null &&
          !_cue.hasMatch(line.text) &&
          _heading(line.text) == null) {
        final last = lines.lastIndexWhere((l) => l.text.isNotEmpty);
        if (last >= 0 &&
            !_castHeading.hasMatch(lines[last].text) &&
            !_pageNumber.hasMatch(lines[last].text)) {
          lines[last].more += '\n' * (lines.length - last) + line.text;
          lines.length = last + 1;
          continue;
        }
      }
      lines.add(line);
    }
  }

  _TextParser.exported(ExportedText text, this.result) : exported = true {
    lines.addAll(text.lines.map(_Line.exact));
  }
  _TextParser.free(String text, this.result) : exported = false {
    for (final raw in text.split('\n')) {
      final line = _Line.free(raw.replaceFirst(_goesOn, ''));
      final last = raw.startsWith(_goesOn)
          ? lines.lastIndexWhere((l) => l.text.isNotEmpty)
          : -1;
      if (last < 0) {
        lines.add(line);
        continue;
      }
      lines[last].more += '\n' * (lines.length - last) + line.text;
      lines.length = last + 1;
    }
    // Empty lines that go on with nothing.
    for (final line in lines) {
      line.more = line.more.trimRight();
    }
  }
  final _Result result;

  /// Whether the app has written it. Somebody may have changed it since, so
  /// only what looks just as the app writes it is taken for that.
  final bool exported;
  final lines = <_Line>[];
  final counts = <String, int>{};
  int width = 0;

  List<String> _rolesOf(_Speaker speaker) =>
      speaker.roles ?? result.names.split(speaker.name);

  /// A line that begins with roles there are, as the app writes it.
  _Speaker? _exact(_Line line) {
    final text = line.text;
    for (
      var at = text.lastIndexOf(':', min(text.length, 2000));
      at > 0;
      at = text.lastIndexOf(':', at - 1)
    ) {
      final label = text.substring(0, at).trim();
      final roles = result.names.exactly(label);
      if (roles == null) continue;
      return _Speaker(
        label,
        _Form.inline,
        text.substring(at + 1).trimLeft(),
        _Case.capitals,
        roles: roles,
      );
    }
    return null;
  }

  _Heading? _headingIn(_Line line) {
    final found = exported ? ExportWords.readScene(line.text) : null;
    return found == null
        ? _heading(line.text)
        : (number: found.number, title: found.title, sure: true);
  }

  void _countSpeakers() {
    for (final line in lines) {
      width = max(width, line.text.length);
      final found = _exact(line) ?? _speakerIn(line);
      if (found == null) continue;
      for (final name in _rolesOf(found)) {
        counts[name] = (counts[name] ?? 0) + 1;
      }
    }
  }

  void run() {
    _countSpeakers();
    for (var i = lines.length - 1; i >= 0; i--) {
      _classify(i);
    }
    _build();
  }

  bool _known(String name) =>
      result.names.split(name).every(result.names.knows);
  bool _often(String name) =>
      result.names.split(name).every((n) => (counts[n] ?? 0) > 1);

  static String _withAside(RegExpMatch m, String text) {
    final aside = m[2] ?? m[3];
    return aside == null || aside.trim().isEmpty
        ? text.trim()
        : '(${aside.trim()}) ${text.trim()}'.trim();
  }

  /// The speaker a line may name, by its form alone.
  _Speaker? _speakerIn(_Line line) {
    final text = line.text;
    if (text.isEmpty || _heading(text) != null || _pageNumber.hasMatch(text)) {
      return null;
    }
    if (_cue.hasMatch(text) && !_known(_cue.firstMatch(text)![1]!)) return null;
    _Speaker? speaker(RegExpMatch? m, _Form form, String Function() rest) {
      if (m == null) return null;
      final name = m[1]!.trim(), how = _nameCase(name);
      return how == _Case.none ? null : _Speaker(name, form, rest(), how);
    }

    if (speaker(_alone.firstMatch(text), _Form.above, () => '') != null) {
      final m = _alone.firstMatch(text)!;
      return speaker(m, _Form.above, () => _withAside(m, ''));
    }
    for (final pattern in [_colon, _column, _dashed]) {
      final m = pattern.firstMatch(pattern == _column ? line.raw.trim() : text);
      final found = speaker(m, _Form.inline, () => _withAside(m!, m[4]!));
      if (found == null) continue;
      // Without a colon only a name used as one, and never a whole sentence
      // that happens to begin with a name.
      if (pattern == _dashed &&
          found.how != _Case.capitals &&
          !_known(found.name)) {
        continue;
      }
      return found;
    }
    final adverb = _adverb.firstMatch(text);
    if (adverb != null && _nameCase(adverb[1]!) == _Case.capitals) {
      return _Speaker(
        adverb[1]!.trim(),
        _Form.inline,
        '(${adverb[2]!.trim()}) ${adverb[3]!}'.trim(),
        _Case.capitals,
      );
    }
    return null;
  }

  void _classify(int index) {
    final line = lines[index], text = line.text;
    if (text.isEmpty) {
      line.kind = _LineKind.blank;
      return;
    }
    if (exported && ExportWords.readAct(text) != null) {
      line.kind = _LineKind.act;
      return;
    }
    if (exported && text == ExportWords.store) {
      line.kind = _LineKind.store;
      return;
    }
    if (_setting.hasMatch(text)) {
      final above = lines.lastIndexWhere((l) => l.text.isNotEmpty, index - 1);
      if (index > 0 && above >= 0 && _headingIn(lines[above]) != null) {
        line.kind = _LineKind.setting;
        return;
      }
    }
    if (_exact(line) case final speaker?) {
      line
        ..kind = _LineKind.speaker
        ..speaker = speaker;
      return;
    }
    final heading = _headingIn(line);
    if (heading != null) {
      final before = index > 0 ? lines[index - 1].text : '';
      // "…in der / 3. Szene war es kalt": the sentence goes on.
      if (heading.sure || before.isEmpty || _sentenceEnd.hasMatch(before)) {
        line
          ..kind = _LineKind.heading
          ..heading = heading;
        return;
      }
    }
    if (_castHeading.hasMatch(text)) {
      line.kind = _LineKind.cast;
      return;
    }
    if (_pageNumber.hasMatch(text)) {
      line.kind = _LineKind.number;
      return;
    }
    final inner = _unwrapped(line.whole);
    final cue = _cue.firstMatch(inner ?? line.whole);
    if (cue != null && !_known(cue[1]!)) {
      line.kind = _LineKind.cue;
      return;
    }
    if (inner != null) {
      line.kind = _LineKind.aside;
      return;
    }
    final capitals = _cueInCapitals.firstMatch(text);
    if (capitals != null && !_known(text) && !_known(capitals[1]!)) {
      line
        ..kind = _LineKind.cue
        ..guessed = true;
      return;
    }
    final speaker = _speakerIn(line);
    if (speaker == null) return;
    final known = _known(speaker.name), often = _often(speaker.name);
    var next = index + 1;
    while (next < lines.length && lines[next].text.isEmpty) {
      next++;
    }
    final below = next < lines.length ? lines[next] : null;
    final hasTextBelow =
        below != null &&
        const {_LineKind.plain, _LineKind.aside}.contains(below.kind);
    final bool take, guessed;
    if (speaker.form == _Form.above) {
      final directly = hasTextBelow && next == index + 1;
      take = speaker.how == _Case.capitals
          ? known || (often ? below != null : directly)
          : known && directly || often && directly;
      guessed = !known && (!often || speaker.how == _Case.mixed);
    } else {
      final colon = _colon.hasMatch(text) || _adverb.hasMatch(text);
      take = speaker.how == _Case.capitals && colon || known || often || colon;
      guessed = !known && !often && !(speaker.how == _Case.capitals && colon);
      // "Merke: …" in the middle of a paragraph is no speaker.
      if (guessed && index > 0) {
        final before = lines[index - 1].text;
        if (before.isNotEmpty && !_sentenceEnd.hasMatch(before)) return;
      }
    }
    if (!take) return;
    line
      ..kind = _LineKind.speaker
      ..speaker = speaker
      ..guessed = guessed;
  }

  /// Whether the writer ended [line] although the next word had room.
  bool _short(String line) =>
      width < 50 || width > 120 || line.length < width * .75;

  static final _hyphen = RegExp(r'\p{Ll}-$', unicode: true);

  static String _join(String a, String b) {
    if (a.isEmpty) return b;
    if (_hyphen.hasMatch(a) && _smallStart.hasMatch(b)) {
      return a.substring(0, a.length - 1) + b;
    }
    return a.endsWith('-') && !a.endsWith(' -') ? '$a$b' : '$a $b';
  }

  /// Everybody who is a role already or speaks in the pasted text.
  late final _people = {
    ...result.names.known.keys,
    for (final line in lines)
      if (line.kind == _LineKind.speaker)
        for (final name in _rolesOf(line.speaker!)) roleName(name),
  };
  late final _peopleInCapitals = RegExp(
    '(?:^|[^\\p{L}])(?:${_people.where((n) => n.length > 2).map(RegExp.escape).join('|')})(?!\\p{L})',
    unicode: true,
  );

  /// "Julia tritt auf.", "Musik, ROMEO dreht sich um.": tells what a role
  /// does instead of speaking.
  bool _tells(String text) {
    final words = text.split(' ');
    for (var n = min(3, words.length - 1); n > 0; n--) {
      final name = roleName(words.take(n).join(' ').replaceAll(',', ''));
      if (_people.contains(name) && _smallStart.hasMatch(words[n])) {
        return true;
      }
    }
    final outside = text.replaceAll(RegExp(r'\([^()]*\)'), ' ');
    return _people.any((n) => n.length > 2) &&
        outside != outside.toUpperCase() &&
        _peopleInCapitals.hasMatch(outside);
  }

  void _build() {
    var scene = 0;
    _Block? open; // The block a following line may continue.
    _Form? form; // How the speaker of [open] was written.
    List<String>? speakers; // Who goes on after a direction or cue.
    var strays = <_Block>[];
    String lastLine = '';
    void close() {
      result.blocks.addAll(strays);
      strays = [];
      open = null;
    }

    _Block add(
      BlockKind kind,
      String text, {
      List<String> roles = const [],
      bool unclear = false,
    }) {
      close();
      final block = _Block(
        kind,
        text,
        roles: roles,
        unclear: unclear,
        scene: scene,
      );
      result.blocks.add(block);
      return open = block;
    }

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i], text = line.text;
      if (line.kind == _LineKind.blank) continue;
      final afterBlank = i > 0 && lines[i - 1].text.isEmpty;
      final current = open;
      final waiting =
          current != null &&
          current.kind == BlockKind.dialogue &&
          form == _Form.above &&
          (current.text.isEmpty ||
              current.text.endsWith(')') && speakers == null);
      final previous = lastLine;
      lastLine = line.whole;
      switch (line.kind) {
        case _LineKind.blank:
          break;
        case _LineKind.heading:
          close();
          final heading = line.heading!;
          result.scenes.add(_Scene(heading.number, heading.title));
          scene = result.scenes.length;
          speakers = null;
          if (line.more.isNotEmpty) {
            add(BlockKind.direction, line.more.trim(), unclear: true);
          }
        case _LineKind.setting:
          result.scenes.last.setting =
              '${_setting.firstMatch(text)![1]}${line.more}'.replaceAll(
                RegExp(r'\s*\n\s*'),
                ' ',
              );
        case _LineKind.act:
          close();
          result.acts.add((
            title: ExportWords.readAct(text)!,
            scene: result.scenes.length + 1,
          ));
        case _LineKind.store:
          close();
          result.played ??= result.scenes.length;
        case _LineKind.cast:
          close();
          final end = _readCast(i + 1);
          if (end == i + 1) {
            add(BlockKind.direction, text, unclear: true);
            open = null;
          }
          i = end - 1;
          lastLine = '';
        case _LineKind.number:
          if (waiting && current.text.isEmpty) {
            current.text = text;
            break;
          }
          // A page number must not cut the speech around it in two.
          strays.add(
            _Block(BlockKind.direction, text, unclear: true, scene: scene),
          );
          lastLine = previous;
          if (open == null) close();
        case _LineKind.cue:
          final inner = _unwrapped(line.whole) ?? line.whole;
          final m = _cue.firstMatch(inner),
              c = _cueInCapitals.firstMatch(inner);
          if (m == null && waiting && current.text.isEmpty && !afterBlank) {
            // "LICHT AUS!" as the first words of a speech.
            current
              ..text = text
              ..unclear = true;
            break;
          }
          final content = m != null ? _cueText(m) : c![2] ?? '';
          final roles = current?.kind == BlockKind.dialogue
              ? current!.roles
              : speakers;
          add(
            _cueKind((m ?? c)![1]!),
            content.trim().isEmpty ? inner : content,
            unclear: line.guessed || content.trim().isEmpty,
          );
          speakers = form == _Form.above ? roles : null;
        case _LineKind.aside:
          final next = i + 1 < lines.length ? lines[i + 1] : null;
          final goesOn =
              !exported &&
              current?.kind == BlockKind.dialogue &&
              !afterBlank &&
              next?.kind == _LineKind.plain &&
              !_tells(next!.text) &&
              (form == _Form.above || !_sentenceEnd.hasMatch(previous));
          if (waiting && current.text.isEmpty || goesOn) {
            current!.text = _join(current.text, line.whole);
            break;
          }
          final roles = current?.kind == BlockKind.dialogue
              ? current!.roles
              : speakers;
          add(BlockKind.direction, _unwrapped(line.whole)!);
          open = null;
          speakers = form == _Form.above ? roles : null;
        case _LineKind.speaker:
          final speaker = line.speaker!;
          final roles = _rolesOf(speaker);
          if (waiting && current.text.isEmpty && !afterBlank) {
            if (line.guessed &&
                speaker.form == _Form.above &&
                !_known(speaker.name)) {
              // "NEIN" below a name is what is said.
              current.text = text;
              break;
            }
            if (speaker.form == _Form.above) {
              // Two names above one text speak it together.
              current
                ..roles = {...current.roles, ...roles}.toList()
                ..text = speaker.text
                ..unclear = true;
              break;
            }
          }
          add(
            BlockKind.dialogue,
            '${speaker.text}${line.more}',
            roles: roles,
            unclear: line.guessed,
          );
          form = speaker.form;
          speakers = null;
        case _LineKind.plain:
          final text = line.whole;
          final opening = _openAside(i);
          final behind = opening == null || opening.last + 1 >= lines.length
              ? null
              : lines[opening.last + 1];
          if (opening != null &&
              !(current?.kind == BlockKind.dialogue &&
                  !afterBlank &&
                  (current!.text.isEmpty ||
                      behind?.kind == _LineKind.plain &&
                          !_tells(behind!.text)))) {
            final roles = current?.kind == BlockKind.dialogue
                ? current!.roles
                : speakers;
            add(BlockKind.direction, opening.text);
            open = null;
            speakers = form == _Form.above ? roles : null;
            i = opening.last;
            break;
          }
          if (current == null) {
            if (speakers != null && !_tells(text)) {
              final roles = speakers;
              add(BlockKind.dialogue, text, roles: roles, unclear: true);
              form = _Form.above;
              speakers = null;
            } else {
              add(BlockKind.direction, text, unclear: true);
            }
            break;
          }
          if (current.text.isEmpty) {
            current.text = text;
            break;
          }
          final spoken = current.kind == BlockKind.dialogue;
          // A cue is a few words without a full stop.
          final ended =
              _sentenceEnd.hasMatch(previous) ||
              previous.endsWith(')') ||
              !spoken &&
                  current.kind != BlockKind.direction &&
                  _short(previous);
          final sameSentence =
              !ended || _smallStart.hasMatch(text) && !(spoken && _tells(text));
          if (sameSentence && (!afterBlank || _smallStart.hasMatch(text)) ||
              !afterBlank && !_short(previous) && !(spoken && _tells(text))) {
            current.text = _join(current.text, text);
          } else if (spoken && waiting) {
            current.text = _join(current.text, text);
          } else if (spoken && form == _Form.above && !_tells(text)) {
            // The next paragraph under the same name.
            current
              ..text = '${current.text}\n$text'
              ..unclear = true;
          } else {
            final roles = spoken ? current.roles : speakers;
            add(BlockKind.direction, text, unclear: true);
            speakers = form == _Form.above ? roles : null;
          }
      }
    }
    // Names without a text below them.
    for (final block in result.blocks) {
      if (block.kind == BlockKind.dialogue && block.text.trim().isEmpty) {
        block.unclear = true;
      }
    }
    close();
  }

  // ------------------------------------------------------------ Freely

  List<FreePassage> readFreely() {
    _countSpeakers();
    for (var i = lines.length - 1; i >= 0; i--) {
      _classifyFreely(i);
    }
    return _buildFreely();
  }

  /// Like [_classify], but only what leaves no doubt is a speech or a cue.
  /// What might be a speech stays plain and keeps its [_Line.speaker].
  void _classifyFreely(int index) {
    final line = lines[index], text = line.text;
    if (text.isEmpty) {
      line.kind = _LineKind.blank;
      return;
    }
    if (_exact(line) case final speaker?) {
      line
        ..kind = _LineKind.speaker
        ..speaker = speaker;
      return;
    }
    if (_unwrapped(line.whole) != null) {
      final cue = cueIn(line.whole);
      line.kind = cue != null && !_known(cue.word)
          ? _LineKind.cue
          : _LineKind.aside;
      return;
    }
    final cue = _cue.firstMatch(line.whole);
    if (cue != null && !_known(cue[1]!)) {
      line
        ..kind = _LineKind.cue
        ..guessed = !_cueWithColon.hasMatch(text);
      return;
    }
    final speaker = _speakerIn(line);
    if (speaker == null) return;
    final known = _known(speaker.name), often = _often(speaker.name);
    final capitals = speaker.how == _Case.capitals;
    final bool sure;
    if (speaker.form == _Form.above) {
      final below = index + 1 < lines.length ? lines[index + 1].kind : null;
      sure =
          capitals &&
          (below == _LineKind.plain || below == _LineKind.aside) &&
          (known || often && (index == 0 || lines[index - 1].text.isEmpty));
      if (!sure) return;
    } else {
      sure = _colon.hasMatch(text) || _adverb.hasMatch(text)
          ? known || often || capitals && !_remark.hasMatch(speaker.name)
          : capitals && known && _column.hasMatch(line.raw.trim());
    }
    line.speaker = speaker;
    if (sure) line.kind = _LineKind.speaker;
  }

  List<FreePassage> _buildFreely() {
    final passages = <_Passage>[];
    _Passage? open; // What a following line may belong to.
    void add(_Passage passage, {bool stays = true}) {
      passages.add(passage);
      open = stays ? passage : null;
    }

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i], whole = line.whole, current = open;
      final afterBlank = i > 0 && lines[i - 1].text.isEmpty;
      final waiting = current != null && current.spoken && current.text.isEmpty;
      switch (line.kind) {
        case _LineKind.speaker:
          final speaker = line.speaker!;
          if (waiting && !afterBlank && speaker.form == _Form.above) {
            // Two names above one text speak it together.
            current
              ..speakers = {...current.speakers, ..._rolesOf(speaker)}.toList()
              ..written += '\n$whole'
              ..sure = false;
            break;
          }
          add(
            _Passage(
              '${speaker.text}${line.more}'.trim(),
              written: whole,
              kind: BlockKind.dialogue,
              speakers: _rolesOf(speaker),
              above: speaker.form == _Form.above,
            ),
          );
        case _LineKind.aside when waiting && current.above && !afterBlank:
          current
            ..text = whole
            ..written += '\n$whole';
        case _LineKind.aside:
          add(_Passage(_unwrapped(whole)!, written: whole), stays: false);
        case _LineKind.cue:
          // The brackets around it are no part of any reading.
          final inner = _unwrapped(whole) ?? whole;
          final cue = cueIn(whole, maybe: true);
          add(
            cue != null && !line.guessed
                ? _Passage(
                    cue.text,
                    written: inner,
                    kind: cue.kind,
                    // Nothing stands behind the word yet.
                    sure: cue.text != inner,
                  )
                : _Passage(
                    bareDirection(whole),
                    written: whole,
                    sure: !line.guessed,
                    maybe: cue == null
                        ? null
                        : (kind: cue.kind, speakers: const [], text: cue.text),
                  ),
          );
        case _LineKind.plain:
          final opening = waiting ? null : _openAside(i, breaks: true);
          if (opening != null) {
            add(
              _Passage(
                opening.text,
                written: [
                  for (var j = i; j <= opening.last; j++) lines[j].whole,
                ].join('\n'),
              ),
              stays: false,
            );
            i = opening.last;
            break;
          }
          if (waiting) {
            current
              ..text = whole
              ..written += '${afterBlank ? '\n\n' : '\n'}$whole'
              ..sure &= !afterBlank;
            break;
          }
          final previous = i > 0 ? lines[i - 1].whole : '';
          final below = current != null && !afterBlank;
          if (below && current.above && _unwrapped(current.text) != null) {
            // How it is said stands between the name and the speech.
            current.goOn(whole, '\n');
          } else if (below &&
              _smallStart.hasMatch(whole) &&
              !_sentenceEnd.hasMatch(previous) &&
              !previous.endsWith(')')) {
            // The sentence goes on.
            current
              ..goOn(whole, _short(previous) ? '\n' : null)
              ..sure = false;
          } else if (below &&
              current.spoken &&
              current.above &&
              !_tells(whole)) {
            current
              ..goOn(whole, '\n')
              ..sure = false;
          } else {
            add(
              _Passage(
                whole,
                written: whole,
                sure: false,
                maybe: switch (line.speaker) {
                  final speaker? => (
                    kind: BlockKind.dialogue,
                    speakers: _rolesOf(speaker),
                    text: '${speaker.text}${line.more}'.trim(),
                  ),
                  null => null,
                },
              ),
            );
          }
        default:
      }
    }
    return [
      for (final p in passages)
        (
          kind: p.kind,
          speakers: p.speakers,
          text: p.text,
          written: p.written,
          maybe: p.maybe,
          // A name without a word is not finished.
          sure: p.sure && p.text.isNotEmpty,
        ),
    ];
  }

  /// A direction in brackets over several lines, from line [first]; with
  /// [breaks] they stay lines.
  ({String text, int last})? _openAside(int first, {bool breaks = false}) {
    final start = lines[first].whole;
    if (!start.startsWith('(') && !start.startsWith('[')) return null;
    var text = start;
    for (var i = first + 1; i < lines.length && i < first + 15; i++) {
      if (lines[i].text.isEmpty) return null;
      text = breaks ? '$text\n${lines[i].whole}' : _join(text, lines[i].whole);
      final inner = _unwrapped(text);
      if (inner != null) return (text: inner, last: i);
    }
    return null;
  }

  /// The cast list from line [first]; returns the line after it.
  int _readCast(int first) {
    var i = first;
    final found = <String>{};
    for (; i < lines.length; i++) {
      final line = lines[i];
      if (line.text.isEmpty) {
        if (found.isEmpty) continue;
        break;
      }
      if (line.kind == _LineKind.heading) break;
      final m = _castEntry.firstMatch('${line.raw.trim()}${line.more}');
      final name = (m?[1] ?? line.text).trim(), actor = m?[2]?.trim() ?? '';
      if (_nameCase(name) == _Case.none ||
          actor.split(' ').length > 5 ||
          RegExp(r'[!?…]$').hasMatch(actor)) {
        break;
      }
      final id = result.names.known[roleName(name)] ?? roleName(name);
      if (!found.add(id)) break;
      result.cast[id] = SourceRole(id: '', name: id, actor: actor);
    }
    return found.isEmpty ? first : i;
  }
}

import 'dart:math';

import 'script_editor.dart';
import 'script_source.dart';

/// Recognizes a script in pasted text: a manuscript from a word processor, a
/// PDF or a mail, or rows of the former spreadsheet. [roles] are the ones the
/// script already has. Nothing is dropped: what fits nowhere becomes a
/// direction and is listed in [ParsedScript.unclear].
ParsedScript parseScript(String text, {Iterable<SourceRole> roles = const []}) {
  final names = _Names([for (final r in roles) r.name]);
  final result = _Result(names);
  if (!_parseTable(text, result)) _TextParser(_clean(text), result).run();
  return result.build();
}

String _clean(String text) => text
    .replaceAll(RegExp(r'\r\n?|[\u2028\u2029\u0085\u000B\u000C]'), '\n')
    .replaceAll(RegExp(r'[\u00A0\u1680\u2000-\u200A\u202F\u205F\u3000]'), ' ')
    .replaceAll(RegExp(r'[\u00AD\u200B-\u200F\u2060\uFEFF]'), '')
    // Bold names of a chat or a wiki.
    .replaceAll('**', '');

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

  bool knows(String name) => known.containsKey(roleName(name));

  /// The people [label] stands for: 'ROMEO UND JULIA' are two, unless there
  /// is a role of that name only.
  List<String> split(String label) {
    final parts = [
      for (final p in label.split(_together))
        if (p.trim().isNotEmpty) p.trim(),
    ];
    final single = parts.length < 2 || knows(label) && !parts.every(knows);
    return {
      for (final name in single ? [label] : parts)
        known[roleName(name)] ?? roleName(name),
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

class _Result {
  _Result(this.names);
  final _Names names;
  final blocks = <_Block>[];
  final scenes = <({String number, String title})>[];
  final cast = <String, SourceRole>{};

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
          if (!names.knows(name)) name,
      }.toList(),
      scenes: [
        for (final (i, s) in scenes.indexed)
          SourceScene(id: 'scene-${i + 1}', number: s.number, title: s.title),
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
        result.scenes.add((number: number, title: ''));
        scene = scenes[number] = result.scenes.length;
      } else {
        again = last != null && last != scene;
      }
    }
    if (scene != 0) last = scene;
    if (name == 'szenenbeginn' && scene != 0) {
      final heading = _heading(text);
      result.scenes[scene - 1] = (
        number: number,
        title: heading == null ? text : heading.title,
      );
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
  var capitals = true;
  for (final part in parts) {
    final words = part.trim().split(RegExp(r'\s+'));
    if (words.length > 4 || part.trim().isEmpty) return _Case.none;
    for (final word in words) {
      if (!_nameWord.hasMatch(word)) return _Case.none;
      if (_smallNameWords.contains(word)) continue;
      if (!_capital.hasMatch(word)) return _Case.none;
      if (word != word.toUpperCase()) capitals = false;
    }
  }
  if (RegExp(r'[.]$').hasMatch(text) && text.length > 4 && !capitals) {
    return _Case.none;
  }
  return capitals ? _Case.capitals : _Case.mixed;
}

/// Where the name stands: before its text, or alone above it.
enum _Form { inline, above }

class _Speaker {
  const _Speaker(this.name, this.form, this.text, this.how);
  final String name;
  final _Form form;

  /// What follows on the same line, with a direction from behind the name.
  final String text;
  final _Case how;
}

enum _LineKind { blank, heading, cast, cue, aside, speaker, number, plain }

class _Line {
  _Line(this.raw) : text = raw.trim().replaceAll(RegExp(r' +'), ' ');
  final String raw, text;
  _LineKind kind = _LineKind.plain;
  _Heading? heading;
  _Speaker? speaker;

  /// Whether the speaker, the cue or the heading was guessed.
  bool guessed = false;
}

class _TextParser {
  _TextParser(String text, this.result)
    : lines = [for (final l in text.split('\n')) _Line(l)];
  final _Result result;
  final List<_Line> lines;
  final counts = <String, int>{};
  int width = 0;

  void run() {
    for (final line in lines) {
      width = max(width, line.text.length);
      final found = _speakerIn(line);
      if (found == null) continue;
      for (final name in result.names.split(found.name)) {
        counts[name] = (counts[name] ?? 0) + 1;
      }
    }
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
    final heading = _heading(text);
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
    final inner = _unwrapped(text);
    final cue = _cue.firstMatch(inner ?? text);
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

  /// The text of a direction in brackets around the whole line.
  static String? _unwrapped(String text) {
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
        for (final name in result.names.split(line.speaker!.name))
          roleName(name),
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
      lastLine = text;
      switch (line.kind) {
        case _LineKind.blank:
          break;
        case _LineKind.heading:
          close();
          final heading = line.heading!;
          result.scenes.add((number: heading.number, title: heading.title));
          scene = result.scenes.length;
          speakers = null;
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
          final inner = _unwrapped(text) ?? text;
          final m = _cue.firstMatch(inner),
              c = _cueInCapitals.firstMatch(inner);
          if (m == null && waiting && current.text.isEmpty && !afterBlank) {
            // "LICHT AUS!" as the first words of a speech.
            current
              ..text = text
              ..unclear = true;
            break;
          }
          final String content;
          if (m != null) {
            content = m[2] == null ? m[3]! : '${m[2]}: ${m[3]}';
          } else {
            content = c![2] ?? '';
          }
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
              current?.kind == BlockKind.dialogue &&
              !afterBlank &&
              next?.kind == _LineKind.plain &&
              !_tells(next!.text) &&
              (form == _Form.above || !_sentenceEnd.hasMatch(previous));
          if (waiting && current.text.isEmpty || goesOn) {
            current!.text = _join(current.text, text);
            break;
          }
          final roles = current?.kind == BlockKind.dialogue
              ? current!.roles
              : speakers;
          add(BlockKind.direction, _unwrapped(text)!);
          open = null;
          speakers = form == _Form.above ? roles : null;
        case _LineKind.speaker:
          final speaker = line.speaker!;
          final roles = result.names.split(speaker.name);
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
            speaker.text,
            roles: roles,
            unclear: line.guessed,
          );
          form = speaker.form;
          speakers = null;
        case _LineKind.plain:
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

  /// A direction in brackets over several lines, from line [first].
  ({String text, int last})? _openAside(int first) {
    final start = lines[first].text;
    if (!start.startsWith('(') && !start.startsWith('[')) return null;
    var text = start;
    for (var i = first + 1; i < lines.length && i < first + 15; i++) {
      if (lines[i].text.isEmpty) return null;
      text = _join(text, lines[i].text);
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
      final m = _castEntry.firstMatch(line.raw.trim());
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

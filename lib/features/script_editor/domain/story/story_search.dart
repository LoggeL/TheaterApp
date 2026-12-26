import 'story_book.dart';
import 'story_words.dart';

/// Characters [start] to [end] of a text.
typedef StoryMark = ({int start, int end});

/// Something in the story a search found. Excerpt and marks are worked out
/// when they are first read: a letter alone finds half the story, and a list
/// shows ten of it.
class StoryHit {
  StoryHit._(this._entry, this._words);
  final _Entry _entry;
  final List<_Word> _words;

  /// The link to it, as `StoryDesk.open` takes it.
  String get ref => _entry.ref;

  /// What it is. A scene and what drives it are one hit, as are a role and its
  /// sheet.
  CardKind get kind => _entry.kind;

  /// Its name, or how it begins.
  String get title => _entry.title;
  late final List<StoryMark> titleMarks = _marksIn(title, _words);

  /// Where it belongs, for the second line: the strand and scene of a beat,
  /// the folder of a page, the two of a relation; often empty.
  late final String where = _entry.where();

  /// The passage around the first place, on one line; how the text begins when
  /// only the title fits, and empty when there is no text.
  String get excerpt => _passage.text;
  List<StoryMark> get marks => _passage.marks;

  /// What the passage is called on its page: 'Fürchtet', 'Inhalt'.
  String get label => _passage.label;

  late final _passage = _find();

  ({String label, String text, List<StoryMark> marks}) _find() {
    _Text? best;
    var most = -1;
    for (final text in _entry.texts) {
      final here = _words.where((word) => text.fit(word) != _Fit.none).length;
      if (here > most) {
        best = text;
        most = here;
      }
    }
    if (best == null) return (label: '', text: '', marks: const []);
    final (text, marks) = _cut(best.text, _words);
    return (label: best.label, text: text, marks: marks);
  }
}

/// Everything in the story that has all words of [query], the best first: a
/// title that begins with it, then titles, then texts, each in the order of
/// the story. Case, umlauts (`ue` is `ü`, `ss` is `ß`) and accents do not
/// matter. [kinds] looks only for some of them.
///
/// Quick enough for every key: what was read once is kept with [book] and its
/// cards.
List<StoryHit> searchStory(
  StoryBook book,
  String query, {
  Set<CardKind>? kinds,
}) {
  final words = _wordsOf(query);
  if (words.isEmpty) return const [];
  final whole = _fold(query.trim());
  final found = <(int, int, StoryHit)>[];
  for (final (i, entry) in (_entries[book] ??= _entriesOf(book)).indexed) {
    if (!(kinds?.contains(entry.kind) ?? true)) continue;
    final rank = entry.rank(words, whole);
    if (rank != null) found.add((rank, i, StoryHit._(entry, words)));
  }
  found.sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
  return [for (final (_, _, hit) in found) hit];
}

/// Where the words of [query] are in [text], in the same way; for marking them
/// on an open page.
List<StoryMark> marksOf(String text, String query) =>
    _marksIn(text, _wordsOf(query));

// ------------------------------------------------------------- What is read

final _entries = Expando<List<_Entry>>();

/// Texts by the card, role or scene they are of: after a change only that one
/// is read again.
final _read = Expando<List<_Text>>();

class _Entry {
  _Entry({
    required this.kind,
    required this.ref,
    required this.title,
    required this.names,
    required this.texts,
    this.where = _nowhere,
  });
  final CardKind kind;
  final String ref, title;

  /// What it is called; any of them counts as its title.
  final List<_Text> names;
  final List<_Text> texts;
  final String Function() where;
  static String _nowhere() => '';

  /// How well it fits, 0 best; null when a word is missing.
  int? rank(List<_Word> words, String whole) {
    var best = 9;
    for (final name in names) {
      final fits = [for (final word in words) name.fit(word)];
      if (fits.contains(_Fit.none)) continue;
      final rank = name.folded == whole
          ? 0
          : fits.first == _Fit.first
          ? 1
          : fits.contains(_Fit.inside)
          ? 3
          : 2;
      if (rank < best) best = rank;
    }
    if (best < 9) return best;
    var named = false, inside = false;
    for (final word in words) {
      if (names.any((name) => name.fit(word) != _Fit.none)) {
        named = true;
        continue;
      }
      var fit = _Fit.none;
      for (final text in texts) {
        final here = text.fit(word);
        if (here == _Fit.none) continue;
        fit = here;
        if (here != _Fit.inside) break;
      }
      if (fit == _Fit.none) return null;
      if (fit == _Fit.inside) inside = true;
    }
    return named
        ? 4
        : inside
        ? 6
        : 5;
  }
}

/// How a word is found in a text.
enum _Fit { none, inside, word, first }

class _Text {
  _Text(this.field, this.label, this.text);

  /// Of the card; other names for what a role or scene has.
  final String field, label, text;
  late final String folded = _fold(text);

  /// With `ü` as `u`, for those who leave the dots out.
  late final String? _plain = _umlaut.hasMatch(text)
      ? _fold(text, plain: true)
      : null;

  _Fit fit(_Word word) {
    final fit = _fitIn(folded, word.text);
    if (_plain case final plain? when !word.dotted && fit != _Fit.first) {
      final other = _fitIn(plain, word.text);
      if (other.index > fit.index) return other;
    }
    return fit;
  }

  static _Fit _fitIn(String text, String word) {
    var at = text.indexOf(word);
    if (at < 0) return _Fit.none;
    var letters = false;
    for (var i = 0; i < at && !letters; i++) {
      letters = _isLetter(text.codeUnitAt(i));
    }
    if (!letters) return _Fit.first;
    for (; at >= 0; at = text.indexOf(word, at + 1)) {
      if (!_isLetter(text.codeUnitAt(at - 1))) return _Fit.word;
    }
    return _Fit.inside;
  }
}

List<_Entry> _entriesOf(StoryBook book) {
  _Text name(String text) => _Text('title', '', text);
  String join(Iterable<String> parts) =>
      parts.where((p) => p.isNotEmpty).join(' · ');
  String sceneOf(StoryCard card) => switch (book.scene(card.scene)) {
    final scene? => StoryBook.sceneLabel(scene),
    null => '',
  };

  _Entry card(
    StoryCard card, {
    String? title,
    List<_Text> more = const [],
    String Function() where = _Entry._nowhere,
  }) {
    // Without a title it goes by how it begins, and is found by that.
    final named = '${card.title}${card.text}'.trim().isNotEmpty;
    final label = title ?? StoryBook.cardLabel(card);
    return _Entry(
      kind: card.kind,
      ref: cardRef(card.id),
      title: label,
      names: [if (named || title != null) name(label)],
      texts: [..._textsOf(card), ...more],
      where: where,
    );
  }

  return [
    for (final figure in book.figures)
      _Entry(
        kind: CardKind.figure,
        ref: figure.ref,
        title: figure.name.isEmpty ? 'Figur ohne Namen' : figure.name,
        names: [name(figure.name)],
        texts: [
          if (figure.role case final role?)
            ..._read[role] ??= [
              if (role.description.trim().isNotEmpty)
                _Text(
                  'text',
                  cardFieldLabel('text', CardKind.figure),
                  role.description,
                ),
            ],
          if (figure.card case final card?)
            for (final text in _textsOf(card))
              // Of a role that is its description.
              if (!figure.inPlay || text.field != 'text') text,
        ],
        where: () => figure.inPlay ? '' : 'Einfall',
      ),
    for (final scene in book.source.scenes)
      _Entry(
        kind: CardKind.scene,
        ref: sceneRef(scene.id),
        title: StoryBook.sceneLabel(scene),
        names: [
          for (final text in [
            scene.title,
            scene.number,
            if (scene.number.isNotEmpty) 'Szene ${scene.number}',
            StoryBook.sceneLabel(scene),
          ])
            if (text.isNotEmpty) name(text),
        ],
        texts: [
          ..._read[scene] ??= [
            if (scene.summary.trim().isNotEmpty)
              _Text('summary', 'Inhalt', scene.summary),
            if (scene.setting.trim().isNotEmpty)
              _Text('setting', 'Ort', scene.setting),
            if (scene.isFree) _Text('draft', 'Freier Text', scene.draft),
          ],
          if (book.sheetOf(scene.id) case final sheet?) ..._textsOf(sheet),
        ],
        where: () => scene.parked ? 'Ablage' : '',
      ),
    for (final strand in book.strands) card(strand),
    for (final beat in book.beats)
      card(
        beat,
        where: () => join([book.card(beat.strand)?.title ?? '', sceneOf(beat)]),
      ),
    for (final page in book.pages)
      card(
        page,
        where: () => join([page.folder, pageStates[page.state] ?? '']),
      ),
    for (final event in book.events)
      card(event, where: () => join([event['when'], sceneOf(event)])),
    for (final act in book.acts)
      card(
        act,
        where: () => switch (sceneOf(act)) {
          '' => '',
          final scene => 'ab $scene',
        },
      ),
    for (final relation in book.relations)
      if ([
            for (final link in relation.links) ?book.figure(link)?.name,
          ].join(' und ')
          case final names)
        card(
          relation,
          title: relation.title.trim().isEmpty && names.isNotEmpty
              ? names
              : null,
          more: [if (names.isNotEmpty) _Text('links', 'Zwischen', names)],
          where: () => names,
        ),
    if (book.concept case final concept?) card(concept, title: 'Stoff'),
  ];
}

/// Everything written on a card but its title.
List<_Text> _textsOf(StoryCard card) => _read[card] ??= [
  for (final field in [
    // The outline says less in a glance than the sentence.
    if (card.kind != CardKind.concept) 'text',
    for (final MapEntry(key: field, value: kind) in cardFields.entries)
      if (kind == CardFieldKind.text || kind == CardFieldKind.line)
        if (!const {'title', 'text', 'minutes'}.contains(field)) field,
    if (card.kind == CardKind.concept) 'text',
  ])
    if (card[field].trim().isNotEmpty)
      _Text(field, cardFieldLabel(field, card.kind), card[field]),
];

// -------------------------------------------------------------- Same letters

class _Word {
  _Word(String word) : text = _fold(word), dotted = _umlaut.hasMatch(word);
  final String text;

  /// Written with an umlaut: `müll` does not mean `Mull`.
  final bool dotted;
}

final _gaps = RegExp(r'\s+');
final _umlaut = RegExp('[äöüÄÖÜ]|[aouAOU]\u0308');

List<_Word> _wordsOf(String query) => [
  for (final word in query.trim().split(_gaps))
    if (_Word(word) case final read when read.text.isNotEmpty) read,
];

/// Whether a sign of a folded text belongs to a word.
bool _isLetter(int unit) =>
    unit >= 0x61 && unit <= 0x7a ||
    unit >= 0x30 && unit <= 0x39 ||
    unit >= 0xc0 && !(unit >= 0x2000 && unit < 0x2070);

/// Signs that are written differently but mean the same, by code unit.
final _same = <int, String>{
  for (final MapEntry(key: to, value: from) in const {
    'a': 'àáâãåāăąÀÁÂÃÅĀĂĄ',
    'ae': 'æÆ',
    'c': 'çćĉċčÇĆĈĊČ',
    'd': 'ďđðĎĐÐ',
    'e': 'èéêëēĕėęěÈÉÊËĒĔĖĘĚ',
    'g': 'ĝğġģĜĞĠĢ',
    'h': 'ĥħĤĦ',
    'i': 'ìíîïĩīĭįıÌÍÎÏĨĪĬĮİ',
    'j': 'ĵĴ',
    'k': 'ķĶ',
    'l': 'ĺļľłĹĻĽŁ',
    'n': 'ñńņňÑŃŅŇ',
    'o': 'òóôõøōŏőÒÓÔÕØŌŎŐ',
    'oe': 'œŒ',
    'r': 'ŕŗřŔŖŘ',
    's': 'śŝşšșŚŜŞŠȘ',
    'ss': 'ßẞ',
    't': 'ţťŧțŢŤŦȚ',
    'th': 'þÞ',
    'u': 'ùúûũūŭůűųÙÚÛŨŪŬŮŰŲ',
    'w': 'ŵŴ',
    'y': 'ýÿŷÝŶŸ',
    'z': 'źżžŹŻŽ',
    '"': '„“”‟«»',
    "'": '‚‘’‛‹›´`',
    '-': '‐‑‒–—',
    '...': '…',
    ' ': '\u00a0\u202f\u2009',
    '': '\u00ad\u200b\u200c\u200d\u2060\ufeff',
  }.entries)
    for (final unit in from.codeUnits) unit: to,
};
const _dotted = {
  0xe4: 'a',
  0xc4: 'a',
  0xf6: 'o',
  0xd6: 'o',
  0xfc: 'u',
  0xdc: 'u',
};

/// [text] in small letters without accents, umlauts as `ue`, or with [plain]
/// as `u`. [places] gets the place in [text] each sign comes from.
String _fold(String text, {bool plain = false, List<int>? places}) {
  final out = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i), at = i;
    // The dots may follow on their own, in text from a Mac.
    final dots = i + 1 < text.length && text.codeUnitAt(i + 1) == 0x308;
    final String sign;
    if (unit < 0x80) {
      final small = unit >= 0x41 && unit <= 0x5a ? unit + 0x20 : unit;
      final base = String.fromCharCode(small);
      final umlaut = dots && (small == 0x61 || small == 0x6f || small == 0x75);
      if (umlaut) i++;
      sign = umlaut && !plain ? '${base}e' : base;
    } else if (_dotted[unit] case final base?) {
      sign = plain ? base : '${base}e';
    } else if (unit >= 0x300 && unit < 0x370) {
      sign = '';
    } else {
      sign = _same[unit] ?? String.fromCharCode(unit).toLowerCase();
    }
    out.write(sign);
    if (places != null) {
      for (var n = 0; n < sign.length; n++) {
        places.add(at);
      }
    }
  }
  return out.toString();
}

// ---------------------------------------------------------------- Passages

List<StoryMark> _marksIn(String text, List<_Word> words) {
  final marks = <StoryMark>[];
  void look(bool plain) {
    final places = <int>[];
    final folded = _fold(text, plain: plain, places: places);
    for (final word in words) {
      if (plain && word.dotted) continue;
      for (
        var at = folded.indexOf(word.text);
        at >= 0;
        at = folded.indexOf(word.text, at + word.text.length)
      ) {
        // An umlaut is two signs here and is marked as a whole.
        final last = places[at + word.text.length - 1];
        var end = at + word.text.length;
        while (end < places.length && places[end] == last) {
          end++;
        }
        marks.add((
          start: places[at],
          end: end < places.length ? places[end] : text.length,
        ));
      }
    }
  }

  look(false);
  if (_umlaut.hasMatch(text)) look(true);
  marks.sort((a, b) => a.start != b.start ? a.start - b.start : a.end - b.end);
  final joined = <StoryMark>[];
  for (final mark in marks) {
    final last = joined.lastOrNull;
    if (last != null && mark.start <= last.end) {
      if (mark.end > last.end) {
        joined.last = (start: last.start, end: mark.end);
      }
    } else {
      joined.add(mark);
    }
  }
  return joined;
}

/// How much of a text is shown, and how much of that before the place.
const _length = 160, _before = 48;

(String, List<StoryMark>) _cut(String text, List<_Word> words) {
  final flat = text.replaceAll(_gaps, ' ').trim();
  final marks = _marksIn(flat, words);
  if (flat.length <= _length) return (flat, marks);
  // Around the beginning of a word rather than the middle of another.
  bool begins(StoryMark mark) => mark.start == 0 || flat[mark.start - 1] == ' ';
  final place = marks.where(begins).firstOrNull ?? marks.firstOrNull;
  var from = (place?.start ?? 0) - _before, to = flat.length;
  if (from <= 0) {
    from = 0;
  } else {
    if (from > flat.length - _length) from = flat.length - _length;
    final gap = flat.indexOf(' ', from);
    if (gap >= 0 && gap < place!.start) from = gap + 1;
  }
  if (from + _length < flat.length) {
    to = from + _length;
    final gap = flat.lastIndexOf(' ', to);
    if (gap > (place?.end ?? from)) to = gap;
  }
  // Not through a sign of two units.
  if (_isLow(flat, from)) from--;
  if (_isLow(flat, to)) to--;
  final lead = from > 0 ? '… ' : '';
  return (
    '$lead${flat.substring(from, to)}${to < flat.length ? ' …' : ''}',
    [
      for (final mark in marks)
        if (mark.start >= from && mark.start < to)
          (
            start: mark.start - from + lead.length,
            end: (mark.end < to ? mark.end : to) - from + lead.length,
          ),
    ],
  );
}

bool _isLow(String text, int at) =>
    at > 0 && at < text.length && (text.codeUnitAt(at) & 0xfc00) == 0xdc00;

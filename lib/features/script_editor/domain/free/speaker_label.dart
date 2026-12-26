import '../export/exported_text.dart';
import '../script_source.dart';

/// Whether [a] and [b] are the same people, in whatever order: 'IDA & OTTO'.
bool samePeople(String? a, String? b) {
  if (a == b) return true;
  final one = _people(a), other = _people(b);
  return one.length == other.length && one.containsAll(other);
}

Set<String> _people(String? role) => {
  for (final name in (role ?? '').split(' & '))
    if (name.trim().isNotEmpty) roleName(name),
};

/// Whether [label], written before a speech, says exactly who [role] is: the
/// name or names, or what one writes for short. A word more or less, or
/// another name, is a word of the text.
bool labelNames(String label, String role) {
  final here = _words(label);
  if (here.isEmpty || !_onlyLabel.hasMatch(label)) return false;
  // Nobody has written that: it stands where the app knows no speaker.
  if (here.join(' ') == ExportWords.nobody) return true;
  if (here.join() == _words(role).join()) return true;
  final named = _groups(label, _between), who = _groups(role, ' & ');
  if (named.isEmpty || named.length != who.length) return false;
  for (var i = 0; i < named.length; i++) {
    if (!_isShortFor(named[i], who[i])) return false;
  }
  return true;
}

/// No other sign stands in a name or sets it off; 'IDA!' is what somebody says.
final _onlyLabel = RegExp(
  r"^[\p{L}\p{M}\p{N}\s\p{Cf}.,:=|'’&+/\-‐-―()\[\]*_#<>~`\\•]*$",
  unicode: true,
);
final _between = RegExp(
  r'\s*[,&+/\n]\s*|\s+(?:und|u\.)\s+',
  caseSensitive: false,
);

/// The words of each name; nobody counts twice.
List<List<String>> _groups(String names, Pattern between) => {
  for (final name in names.split(between))
    if (_words(name) case final words when words.isNotEmpty)
      words.join(): words,
}.values.toList();

/// As they are compared, however the letters are made up.
List<String> _words(String text) => [
  for (final match in _word.allMatches(
    roleName(
      text.replaceAll(_unseen, ''),
    ).replaceAllMapped(_apart, (m) => 'ÄÖÜ'['AOU'.indexOf(m[1]!)]),
  ))
    match[0]!,
];
final _word = RegExp(r'[\p{L}\p{M}\p{N}]+', unicode: true);
final _unseen = RegExp(r'[\u00ad\u200b-\u200d\u2060\ufeff]');
final _apart = RegExp(r'([AOU])\u0308');

const _articles = {'DER', 'DIE', 'DAS'};
final _number = RegExp(r'^\p{N}+$', unicode: true);
final _onlyConsonants = RegExp(r'^[^AEIOUÄÖÜY\p{N}]{2,4}$', unicode: true);

/// Whether [label] is [name], without its article or shortened. One letter off
/// is somebody else: MARIE may be the sister of MARIA.
bool _isShortFor(List<String> label, List<String> name) {
  final joined = label.join(), whole = name.join();
  if (joined == whole) return true;
  if (label.length > 1 &&
      _articles.contains(label.first) &&
      label.skip(1).join() == whole) {
    return true;
  }
  // 'E1' is ENSEMBLE 1, 'TL' is TANTE LOTTE.
  if (label.length == 1 &&
      name.length > 1 &&
      joined == [for (final n in name) _number.hasMatch(n) ? n : n[0]].join()) {
    return true;
  }
  String numbers(List<String> words) => words.where(_number.hasMatch).join(' ');
  if (numbers(label) != numbers(name)) return false;
  // 'Fr. Klein' and 'Klein' are FRAU KLEIN.
  var at = 0;
  final beginnings = label.every((word) {
    while (at < name.length && !name[at].startsWith(word)) {
      at++;
    }
    return at++ < name.length;
  });
  if (beginnings) return true;
  // 'Klr' is KLARA; without a vowel it is no word.
  if (label.length > 1 ||
      !_onlyConsonants.hasMatch(joined) ||
      whole[0] != joined[0]) {
    return false;
  }
  var from = 0;
  return joined
      .split('')
      .every((letter) => (from = whole.indexOf(letter, from) + 1) > 0);
}

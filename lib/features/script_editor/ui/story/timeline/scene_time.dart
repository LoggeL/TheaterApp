/// When a scene takes place, out of its field „Ort und Zeit“: „Vereinsheim,
/// Dienstagabend“ gives „Dienstagabend“. Only parts that say nothing but a
/// time count; where place and time cannot be told apart, or there is no time
/// at all, the answer is ''.
String timeIn(String setting) {
  final time = [
    for (final part in setting.split(_between))
      if (_isTime(part)) part.trim(),
  ].join(', ');
  return time.isEmpty ? '' : time[0].toUpperCase() + time.substring(1);
}

final _between = RegExp(r'[,;|/·()\n]|\s[-–—]\s');
final _words = RegExp(r'[^\s.]+');
final _clock = RegExp(r'^\d{1,2}:\d{2}$'), _number = RegExp(r'^\d{1,4}$');

bool _isTime(String part) {
  var time = false;
  for (final match in _words.allMatches(part.toLowerCase())) {
    final word = match[0]!;
    if (_clock.hasMatch(word) ||
        _times.contains(word) ||
        _endings.any(word.endsWith)) {
      time = true;
    } else if (_number.hasMatch(word)) {
      // A year stands for itself, „Zimmer 12“ does not.
      time |= word.length == 4;
    } else if (!_joints.contains(word)) {
      return false;
    }
  }
  return time;
}

/// Also at the end of a longer word: „Dienstagabend“, „Hochsommer“.
const _endings = [
  'montag', 'dienstag', 'mittwoch', 'donnerstag', 'freitag', 'samstag', //
  'sonnabend', 'sonntag', 'abend', 'abends', 'nacht', 'nachts', 'morgen',
  'morgens', 'mittag', 'mittags', 'dämmerung', 'frühling', 'frühjahr',
  'sommer', 'herbst', 'winter', 'geburtstag', 'feiertag', 'wochenende',
  'weihnachten', 'stunde', 'stunden', 'minuten', 'jahrhundert',
];

const _times = {
  'tag', 'tage', 'tagen', 'tags', 'woche', 'wochen', 'monat', 'monate', //
  'monaten', 'jahr', 'jahre', 'jahren', 'jahres', 'uhr', 'früh', 'spät',
  'später', 'früher', 'vorher', 'nachher', 'danach', 'davor', 'zuvor',
  'gestern', 'vorgestern', 'heute', 'jetzt', 'gleichzeitig', 'damals',
  'januar', 'februar', 'märz', 'april', 'mai', 'juni', 'juli', 'august',
  'september', 'oktober', 'november', 'dezember', 'silvester', 'neujahr',
  'ostern', 'pfingsten', 'sonnenaufgang', 'sonnenuntergang',
  'gegenwart', 'zukunft', 'vergangenheit',
};

/// What may stand beside a time without saying where.
const _joints = {
  'am', 'an', 'im', 'in', 'um', 'zu', 'zur', 'zum', 'gegen', 'kurz', //
  'vor', 'nach', 'bei', 'seit', 'ab', 'bis', 'und', 'oder', 'von', 'der',
  'die', 'das', 'dem', 'den', 'des', 'ein', 'eine', 'einem', 'einen',
  'einer', 'eines', 'nächste', 'nächsten', 'nächster', 'nächstes',
  'folgenden', 'letzte', 'letzten', 'letzter', 'selbe', 'selben', 'gleichen',
  'derselbe', 'derselben', 'dieselbe', 'dieselben', 'ersten', 'zweiten',
  'dritten',
  'frühe',
  'frühen',
  'frühem',
  'späte',
  'späten',
  'spätem',
  'tiefe',
  'tiefer',
  'halb',
  'viertel',
  'dreiviertel',
  'etwa', 'ungefähr', 'circa', 'ca', 'noch', 'wieder', 'schon', 'einige',
  'wenige', 'paar', 'viele', 'zwei', 'drei', 'vier', 'fünf', 'sechs',
  'sieben', 'acht', 'neun', 'zehn', 'elf', 'zwölf', 'zwanzig', 'dreißig',
  'vierzig', 'fünfzig', 'hundert', 'zeit', 'ende', 'anfang', 'mitte',
};

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_custom.dart';
import 'package:intl/date_symbols.dart' as intl;
import 'package:intl/intl.dart' as intl;

// The app speaks German only. `GlobalMaterialLocalizations.delegates` and
// `initializeDateFormatting` would bring the texts and dates of some 80 more
// languages into the start file; these bring the same German ones alone.
// german_localizations_test.dart compares both, also after a Flutter update.

/// Makes German the language of every [intl.DateFormat] and
/// [intl.NumberFormat], also of those that name none. Before the first of
/// them is used; further calls change nothing.
void initializeGermanDates() {
  if (_datesReady) return;
  _datesReady = true;
  intl.Intl.defaultLocale = _de;
  initializeDateFormattingCustom(
    locale: _de,
    symbols: _symbols,
    patterns: _patterns,
  );
}

bool _datesReady = false;
const _de = 'de';

/// The German texts of Flutter's own widgets: calendars, menus, what screen
/// readers say.
const germanLocalizations = <LocalizationsDelegate<dynamic>>[
  _MaterialDelegate(),
  _CupertinoDelegate(),
  _WidgetsDelegate(),
];

abstract class _GermanDelegate<T> extends LocalizationsDelegate<T> {
  const _GermanDelegate();

  T create();

  @override
  bool isSupported(Locale locale) => locale.languageCode == _de;

  @override
  Future<T> load(Locale locale) {
    initializeGermanDates();
    return SynchronousFuture(create());
  }

  @override
  bool shouldReload(LocalizationsDelegate<T> old) => false;
}

class _MaterialDelegate extends _GermanDelegate<MaterialLocalizations> {
  const _MaterialDelegate();

  @override
  MaterialLocalizations create() => MaterialLocalizationDe(
    fullYearFormat: intl.DateFormat.y(_de),
    compactDateFormat: intl.DateFormat.yMd(_de),
    shortDateFormat: intl.DateFormat.yMMMd(_de),
    mediumDateFormat: intl.DateFormat.MMMEd(_de),
    longDateFormat: intl.DateFormat.yMMMMEEEEd(_de),
    yearMonthFormat: intl.DateFormat.yMMMM(_de),
    shortMonthDayFormat: intl.DateFormat.MMMd(_de),
    decimalFormat: intl.NumberFormat.decimalPattern(_de),
    twoDigitZeroPaddedFormat: intl.NumberFormat('00', _de),
  );
}

class _CupertinoDelegate extends _GermanDelegate<CupertinoLocalizations> {
  const _CupertinoDelegate();

  @override
  CupertinoLocalizations create() => CupertinoLocalizationDe(
    fullYearFormat: intl.DateFormat.y(_de),
    dayFormat: intl.DateFormat.d(_de),
    weekdayFormat: intl.DateFormat.E(_de),
    mediumDateFormat: intl.DateFormat.MMMEd(_de),
    singleDigitHourFormat: intl.DateFormat('HH', _de),
    singleDigitMinuteFormat: intl.DateFormat.m(_de),
    doubleDigitMinuteFormat: intl.DateFormat('mm', _de),
    singleDigitSecondFormat: intl.DateFormat.s(_de),
    decimalFormat: intl.NumberFormat.decimalPattern(_de),
  );
}

class _WidgetsDelegate extends _GermanDelegate<WidgetsLocalizations> {
  const _WidgetsDelegate();

  @override
  WidgetsLocalizations create() => const WidgetsLocalizationDe();
}

// The German entry of flutter_localizations'
// generated_date_localizations.dart, unchanged.
final _symbols = intl.DateSymbols(
  NAME: 'de',
  ERAS: const <String>['v. Chr.', 'n. Chr.'],
  ERANAMES: const <String>['v. Chr.', 'n. Chr.'],
  NARROWMONTHS: const <String>[
    'J',
    'F',
    'M',
    'A',
    'M',
    'J',
    'J',
    'A',
    'S',
    'O',
    'N',
    'D',
  ],
  STANDALONENARROWMONTHS: const <String>[
    'J',
    'F',
    'M',
    'A',
    'M',
    'J',
    'J',
    'A',
    'S',
    'O',
    'N',
    'D',
  ],
  MONTHS: const <String>[
    'Januar',
    'Februar',
    'März',
    'April',
    'Mai',
    'Juni',
    'Juli',
    'August',
    'September',
    'Oktober',
    'November',
    'Dezember',
  ],
  STANDALONEMONTHS: const <String>[
    'Januar',
    'Februar',
    'März',
    'April',
    'Mai',
    'Juni',
    'Juli',
    'August',
    'September',
    'Oktober',
    'November',
    'Dezember',
  ],
  SHORTMONTHS: const <String>[
    'Jan.',
    'Feb.',
    'März',
    'Apr.',
    'Mai',
    'Juni',
    'Juli',
    'Aug.',
    'Sept.',
    'Okt.',
    'Nov.',
    'Dez.',
  ],
  STANDALONESHORTMONTHS: const <String>[
    'Jan',
    'Feb',
    'Mär',
    'Apr',
    'Mai',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Okt',
    'Nov',
    'Dez',
  ],
  WEEKDAYS: const <String>[
    'Sonntag',
    'Montag',
    'Dienstag',
    'Mittwoch',
    'Donnerstag',
    'Freitag',
    'Samstag',
  ],
  STANDALONEWEEKDAYS: const <String>[
    'Sonntag',
    'Montag',
    'Dienstag',
    'Mittwoch',
    'Donnerstag',
    'Freitag',
    'Samstag',
  ],
  SHORTWEEKDAYS: const <String>[
    'So.',
    'Mo.',
    'Di.',
    'Mi.',
    'Do.',
    'Fr.',
    'Sa.',
  ],
  STANDALONESHORTWEEKDAYS: const <String>[
    'So',
    'Mo',
    'Di',
    'Mi',
    'Do',
    'Fr',
    'Sa',
  ],
  NARROWWEEKDAYS: const <String>['S', 'M', 'D', 'M', 'D', 'F', 'S'],
  STANDALONENARROWWEEKDAYS: const <String>['S', 'M', 'D', 'M', 'D', 'F', 'S'],
  SHORTQUARTERS: const <String>['Q1', 'Q2', 'Q3', 'Q4'],
  QUARTERS: const <String>[
    '1. Quartal',
    '2. Quartal',
    '3. Quartal',
    '4. Quartal',
  ],
  AMPMS: const <String>['AM', 'PM'],
  DATEFORMATS: const <String>[
    'EEEE, d. MMMM y',
    'd. MMMM y',
    'dd.MM.y',
    'dd.MM.yy',
  ],
  TIMEFORMATS: const <String>[
    'HH:mm:ss zzzz',
    'HH:mm:ss z',
    'HH:mm:ss',
    'HH:mm',
  ],
  FIRSTDAYOFWEEK: 0,
  WEEKENDRANGE: const <int>[5, 6],
  FIRSTWEEKCUTOFFDAY: 3,
  DATETIMEFORMATS: const <String>[
    '{1}, {0}',
    '{1}, {0}',
    '{1}, {0}',
    '{1}, {0}',
  ],
);

const _patterns = <String, String>{
  'd': 'd',
  'E': 'ccc',
  'EEEE': 'cccc',
  'LLL': 'LLL',
  'LLLL': 'LLLL',
  'M': 'L',
  'Md': 'd.M.',
  'MEd': 'EEE, d.M.',
  'MMM': 'LLL',
  'MMMd': 'd. MMM',
  'MMMEd': 'EEE, d. MMM',
  'MMMM': 'LLLL',
  'MMMMd': 'd. MMMM',
  'MMMMEEEEd': 'EEEE, d. MMMM',
  'QQQ': 'QQQ',
  'QQQQ': 'QQQQ',
  'y': 'y',
  'yM': 'M/y',
  'yMd': 'd.M.y',
  'yMEd': 'EEE, d.M.y',
  'yMMM': 'MMM y',
  'yMMMd': 'd. MMM y',
  'yMMMEd': 'EEE, d. MMM y',
  'yMMMM': 'MMMM y',
  'yMMMMd': 'd. MMMM y',
  'yMMMMEEEEd': 'EEEE, d. MMMM y',
  'yQQQ': 'QQQ y',
  'yQQQQ': 'QQQQ y',
  'H': "HH 'Uhr'",
  'Hm': 'HH:mm',
  'Hms': 'HH:mm:ss',
  'j': "HH 'Uhr'",
  'jm': 'HH:mm',
  'jms': 'HH:mm:ss',
  'jmv': 'HH:mm v',
  'jmz': 'HH:mm z',
  'jz': "HH 'Uhr' z",
  'm': 'm',
  'ms': 'mm:ss',
  's': 's',
  'v': 'v',
  'z': 'z',
  'zzzz': 'zzzz',
  'ZZZZ': 'ZZZZ',
};

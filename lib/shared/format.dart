import 'package:intl/intl.dart';

/// The app's date and number formats, each created once on first use:
/// building a [DateFormat] parses its pattern, too much for every row.
///
/// Dates are formatted as they are; call `toLocal()` first where needed.
abstract final class Fmt {
  /// Donnerstag, 24. Dezember
  static final weekdayDate = DateFormat('EEEE, d. MMMM', 'de');

  /// Donnerstag, 24. Dezember 2026
  static final weekdayDateYear = DateFormat('EEEE, d. MMMM y', 'de');

  /// Do. 24. Dez.
  static final shortDate = DateFormat('EEE d. MMM', 'de');

  /// 24. Dezember
  static final dayMonth = DateFormat('d. MMMM', 'de');

  /// 24. Dezember 2026
  static final dayMonthYear = DateFormat('d. MMMM y', 'de');

  /// 24. Dezember · 19:00
  static final dayMonthTime = DateFormat('d. MMMM · HH:mm', 'de');

  /// Dezember 2026
  static final monthYear = DateFormat('MMMM y', 'de');

  /// 24.12.
  static final numericDay = DateFormat('dd.MM.', 'de');

  /// 24.12.2026
  static final numericDate = DateFormat('dd.MM.yyyy', 'de');

  /// 24.12.2026, 19:00
  static final numericDateTime = DateFormat('dd.MM.yyyy, HH:mm', 'de');

  /// 12.345
  static final integer = NumberFormat.decimalPattern('de');

  static const _weekdays = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];

  /// Do
  static String weekday(DateTime date) => _weekdays[date.weekday - 1];

  /// 19:05
  static String time(DateTime time) => '${two(time.hour)}:${two(time.minute)}';

  /// 05
  static String two(int value) => value < 10 ? '0$value' : '$value';

  /// "1 Person", "3 Personen", "0 Personen"
  static String count(int count, String one, String many) =>
      '${integer.format(count)} ${count == 1 ? one : many}';

  /// "a", "a und b", "a, b und c"
  static String listed(List<String> words) => words.length < 2
      ? words.join()
      : '${words.take(words.length - 1).join(', ')} und ${words.last}';
}

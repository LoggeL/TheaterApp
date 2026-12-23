const _monthNames = [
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
];

/// Europe/Berlin's offset from UTC at [utc]: summer time from the last
/// Sunday in March to the last Sunday in October, 01:00 UTC each.
Duration _berlinOffset(DateTime utc) {
  final at = utc.toUtc();
  DateTime switchOf(int month) {
    final last = DateTime.utc(at.year, month + 1, 0);
    return DateTime.utc(last.year, last.month, last.day - last.weekday % 7, 1);
  }

  final summer = !at.isBefore(switchOf(3)) && at.isBefore(switchOf(10));
  return Duration(hours: summer ? 2 : 1);
}

/// The wall clock in Berlin at [time].
DateTime berlinWallClock(DateTime time) =>
    time.toUtc().add(_berlinOffset(time));

final _monthRe = RegExp(r'^(\d{4})-(\d{2})$');
final _weekRe = RegExp(r'W(\d{1,2})$');

/// The headline of a month list: "Oktober 2026 · noch 3 Tage", today
/// included, counted in German time; "· letzter Tag" on the last one.
/// [month] is `YYYY-MM`; once [endsAt] has passed only the month shows.
String? monthHeadline(String? month, DateTime? endsAt, DateTime now) {
  final m = _monthRe.firstMatch(month ?? '');
  if (m == null) return null;
  final year = int.parse(m[1]!), index = int.parse(m[2]!);
  if (index < 1 || index > 12) return null;
  final name = '${_monthNames[index - 1]} $year';
  if (endsAt != null && !now.isBefore(endsAt)) return name;
  final wall = now.toUtc().add(_berlinOffset(now));
  final next = DateTime.utc(year, index + 1);
  final days = DateTime.utc(year, index + 1, 0).day;
  final left = next
      .difference(DateTime.utc(wall.year, wall.month, wall.day))
      .inDays
      .clamp(0, days);
  if (left > 1) return '$name · noch $left Tage';
  if (left == 1) return '$name · letzter Tag';
  return name;
}

/// "Woche 46 · 9.–15. November": the ISO week of the Wochenprobe and its
/// days in Berlin; [startsAt] and [endsAt] are Monday 00:00 there.
String weeklyHeadline(String week, DateTime startsAt, DateTime endsAt) {
  final number = _weekRe.firstMatch(week)?[1];
  final first = berlinWallClock(startsAt);
  final last = berlinWallClock(endsAt).subtract(const Duration(days: 1));
  final days = first.month == last.month
      ? '${first.day}.–${last.day}. ${_monthNames[last.month - 1]}'
      : '${first.day}. ${_monthNames[first.month - 1]} – '
            '${last.day}. ${_monthNames[last.month - 1]}';
  return number == null ? days : 'Woche ${int.parse(number)} · $days';
}

/// "Neue Strecke in 2 Tagen 5 Std.": how long this week's course stays.
String weeklyCountdown(DateTime endsAt, DateTime now) {
  final left = endsAt.difference(now);
  if (left <= Duration.zero) return 'Die neue Strecke ist da';
  final days = left.inDays, hours = left.inHours % 24;
  final minutes = left.inMinutes % 60;
  if (days > 0) {
    return 'Neue Strecke in $days ${days == 1 ? 'Tag' : 'Tagen'}'
        '${hours > 0 ? ' $hours Std.' : ''}';
  }
  if (hours > 0) return 'Neue Strecke in $hours Std. $minutes Min.';
  return 'Neue Strecke in ${minutes < 1 ? 1 : minutes} Min.';
}

/// "Versuch 2 von 3": the next ranked attempt, or that none is left.
String weeklyAttemptsText(int used, int max) =>
    used >= max ? 'Alle $max Versuche genutzt' : 'Versuch ${used + 1} von $max';

/// "1 Wochenkiste", "2 Wochenkisten".
String weeklyCratesText(int crates) =>
    crates == 1 ? '1 Wochenkiste' : '$crates Wochenkisten';

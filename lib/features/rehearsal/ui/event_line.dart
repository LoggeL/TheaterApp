import '../../../core/models.dart';
import '../../../shared/format.dart';
import '../../events/domain/event_format.dart';

/// 'gestern', 'heute', 'morgen' or 'Di. 29. Dez.' for [day], seen from [now].
String relativeDay(DateTime day, DateTime now) {
  final today = DateTime.utc(now.year, now.month, now.day);
  return switch (DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(today).inDays) {
    -1 => 'gestern',
    0 => 'heute',
    1 => 'morgen',
    _ => Fmt.shortDate.format(day),
  };
}

/// 'morgen, 19:00' for a row that names [event]; stays on one line, so that
/// no date ends as 'Sa. 26.' above 'Dez.'.
String eventMoment(TheaterEvent event, DateTime now) {
  final start = event.startsAt;
  return start == null
      ? 'Datum offen'
      : '${relativeDay(start, now)}, ${Fmt.time(start)}'.replaceAll(
          ' ',
          '\u00a0',
        );
}

/// 'Morgen, Do. 24. Dez. · 19:00–21:00' for the head of a page or card.
String eventMomentLong(TheaterEvent event, DateTime now) {
  final start = event.startsAt;
  if (start == null) return 'Datum noch offen';
  final date = Fmt.shortDate.format(start);
  return [
    switch (relativeDay(start, now)) {
      'heute' => 'Heute, $date',
      'morgen' => 'Morgen, $date',
      _ => date,
    },
    eventTimeShort(event),
  ].join(' · ');
}

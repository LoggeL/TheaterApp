import 'package:flutter/material.dart';

import '../../../app/theme/stage_tokens.dart';
import '../../../core/models.dart';
import '../../../shared/format.dart';
import '../domain/event_dates.dart';
import 'build_on_change.dart';
import 'event_style.dart';

class RehearsalCalendar extends StatefulWidget {
  const RehearsalCalendar({
    super.key,
    required this.selected,
    required this.onSelected,
    required this.events,
    this.displayedMonth,
    this.onMonthChanged,
    this.today,
  });

  /// The chosen day, if there is one.
  final DateTime? selected;
  final ValueChanged<DateTime> onSelected;
  final List<TheaterEvent> events;

  /// The month on screen. Without it the calendar pages on its own and
  /// follows [selected] whenever that moves to another month.
  final DateTime? displayedMonth;

  /// Called when the member pages to another month. The calendar itself
  /// never changes the selected day by that.
  final ValueChanged<DateTime>? onMonthChanged;

  /// The current day, normally `controller.now`; defaults to the device time.
  final DateTime? today;
  @override
  State<RehearsalCalendar> createState() => _RehearsalCalendarState();
}

class _RehearsalCalendarState extends State<RehearsalCalendar> {
  late DateTime _month = _monthOf(
    widget.displayedMonth ?? widget.selected ?? _today,
  );
  bool _legend = false;

  DateTime get _today => widget.today ?? DateTime.now();

  static DateTime _monthOf(DateTime day) => DateTime(day.year, day.month);

  static int _dayKey(DateTime d) => d.year * 10000 + d.month * 100 + d.day;

  /// Buckets [events] by local calendar day key for the shown days in one
  /// O(events) pass instead of scanning all events for every day.
  static Map<int, List<TheaterEvent>> _bucketEvents(
    List<TheaterEvent> events,
    List<DateTime> days,
  ) {
    if (events.isEmpty || days.isEmpty) return const {};
    final first = days.first;
    final last = days.last;
    final gridStart = DateTime(first.year, first.month, first.day);
    final gridEnd = DateTime(last.year, last.month, last.day + 1);
    final buckets = <int, List<TheaterEvent>>{};
    for (final e in events) {
      final start = e.startsAt?.toLocal();
      if (start == null || !start.isBefore(gridEnd)) continue;
      final end = e.endsAt?.toLocal();
      final effectiveEnd = end != null && end.isAfter(start) ? end : null;
      if (effectiveEnd != null) {
        if (!effectiveEnd.isAfter(gridStart)) continue;
      } else if (start.isBefore(gridStart)) {
        continue;
      }
      var cursor = start.isBefore(gridStart)
          ? gridStart
          : DateTime(start.year, start.month, start.day);
      final lastMoment = effectiveEnd ?? start;
      while (cursor.isBefore(gridEnd)) {
        final next = DateTime(cursor.year, cursor.month, cursor.day + 1);
        final hits = effectiveEnd != null
            ? start.isBefore(next) && effectiveEnd.isAfter(cursor)
            : start.isBefore(next) && !start.isBefore(cursor);
        if (hits) (buckets[_dayKey(cursor)] ??= <TheaterEvent>[]).add(e);
        if (!lastMoment.isAfter(next)) break;
        cursor = next;
      }
    }
    return buckets;
  }

  /// The days of the four to six weeks that [month] touches.
  static List<DateTime> _weeksOf(DateTime month) {
    final before = DateTime(month.year, month.month).weekday - 1;
    final length = DateTime(month.year, month.month + 1, 0).day;
    return calendarDays(month).sublist(0, ((before + length) / 7).ceil() * 7);
  }

  @override
  void didUpdateWidget(RehearsalCalendar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final selected = widget.selected, before = oldWidget.selected;
    if (widget.displayedMonth != null) {
      _month = _monthOf(widget.displayedMonth!);
    } else if (selected != null &&
        (before == null || _monthOf(selected) != _monthOf(before))) {
      _month = _monthOf(selected);
    }
  }

  void _show(DateTime month) {
    month = _monthOf(month);
    if (month == _month) return;
    setState(() => _month = month);
    widget.onMonthChanged?.call(month);
  }

  void _page(int delta) => _show(DateTime(_month.year, _month.month + delta));

  /// Selecting a day also brings its month on screen.
  void _select(DateTime day) {
    _show(day);
    widget.onSelected(day);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final now = _today;
    return RepaintBoundary(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Vorheriger Monat',
                onPressed: () => _page(-1),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Text(
                  Fmt.monthYear.format(_month),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'Nächster Monat',
                onPressed: () => _page(1),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          BuildOnChange(
            on: (
              widget.events,
              _month,
              widget.selected == null
                  ? null
                  : DateUtils.dateOnly(widget.selected!),
              DateUtils.dateOnly(now),
            ),
            builder: (context) => _MonthGrid(
              month: _month,
              days: _weeksOf(_month),
              byDay: _bucketEvents(widget.events, _weeksOf(_month)),
              selected: widget.selected,
              today: DateUtils.dateOnly(now),
              onSelected: _select,
            ),
          ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(
                expanded: _legend,
                child: TextButton(
                  style: TextButton.styleFrom(foregroundColor: muted),
                  onPressed: () => setState(() => _legend = !_legend),
                  child: const Text('Zeichen erklären'),
                ),
              ),
              TextButton(
                onPressed: () => _select(now),
                child: const Text('Heute'),
              ),
            ],
          ),
          if (_legend)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                StageSpace.m,
                0,
                StageSpace.m,
                StageSpace.s,
              ),
              child: _ResponseLegend(
                planned: widget.events.any((e) => e.autoAccept),
              ),
            ),
        ],
      ),
    );
  }
}

/// The weekday names and the days of one month.
class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.month,
    required this.days,
    required this.byDay,
    required this.selected,
    required this.today,
    required this.onSelected,
  });
  final DateTime month, today;
  final DateTime? selected;
  final List<DateTime> days;
  final Map<int, List<TheaterEvent>> byDay;
  final ValueChanged<DateTime> onSelected;

  static const _weekdays = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final style = Theme.of(context).textTheme.labelSmall;
      final wide = constraints.maxWidth >= 700;
      return Column(
        children: [
          Row(
            children: [
              for (final day in _weekdays)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: StageSpace.s),
                    child: Text(day, textAlign: TextAlign.center, style: style),
                  ),
                ),
            ],
          ),
          for (var week = 0; week < days.length; week += 7)
            Row(
              children: [
                for (final day in days.getRange(week, week + 7))
                  Expanded(
                    child: _DayCell(
                      day: day,
                      events:
                          byDay[_RehearsalCalendarState._dayKey(day)] ??
                          const [],
                      inMonth: day.month == month.month,
                      chosen: DateUtils.isSameDay(day, selected),
                      today: day == today,
                      past: day.isBefore(today),
                      wide: wide,
                      onTap: () => onSelected(day),
                    ),
                  ),
              ],
            ),
        ],
      );
    },
  );
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.events,
    required this.inMonth,
    required this.chosen,
    required this.today,
    required this.past,
    required this.wide,
    required this.onTap,
  });
  final DateTime day;
  final List<TheaterEvent> events;

  /// [wide] cells have room for the titles.
  final bool inMonth, chosen, today, past, wide;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final count = events.length;
    final textScaler = MediaQuery.textScalerOf(context);
    final height =
        (26 +
                textScaler.scale(14) * 1.5 +
                (wide ? textScaler.scale(11) * 3 + 8 : 0))
            .clamp(wide ? 96.0 : 48.0, double.infinity);

    // Performances and dress rehearsals tint their day.
    TheaterEvent? highlight;
    if (!past) {
      for (final e in events) {
        if (isProminentKind(e.kind)) {
          highlight = e;
          break;
        }
      }
    }
    // Marks show the own response; open ones stay hollow, an implicit yes
    // ("Eingeplant") is a lighter yes.
    Color dotColor(TheaterEvent event) => responseColor(
      displayResponse(event),
      dark: dark,
    ).withValues(alpha: (past ? .5 : 1) * (event.implicitYes ? .6 : 1));
    BoxDecoration dot(TheaterEvent event) {
      final answered = hasResponse(event.response) || event.implicitYes;
      return BoxDecoration(
        color: answered ? dotColor(event) : null,
        shape: BoxShape.circle,
        border: !answered || chosen
            ? Border.all(color: chosen ? scheme.onPrimary : dotColor(event))
            : null,
      );
    }

    final foreground = chosen
        ? scheme.onPrimary
        : !inMonth
        ? scheme.onSurfaceVariant.withValues(alpha: .55)
        : past
        ? scheme.onSurfaceVariant
        : scheme.onSurface;
    return SizedBox(
      height: height,
      child: Semantics(
        button: true,
        selected: chosen,
        label:
            '${Fmt.weekdayDateYear.format(day)}, '
            '${count == 1 ? '1 Termin' : '$count Termine'}',
        excludeSemantics: true,
        child: InkWell(
          borderRadius: StageRadius.controlAll,
          onTap: onTap,
          child: Container(
            margin: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              // Days with events stand out from empty ones; performances
              // tint stronger in their colour.
              color: chosen
                  ? scheme.primary
                  : highlight != null
                  ? eventKindColor(
                      highlight.kind,
                      dark: dark,
                    ).withValues(alpha: .22)
                  : count > 0
                  ? scheme.primary.withValues(
                      alpha: past ? .05 : (dark ? .16 : .1),
                    )
                  : null,
              borderRadius: StageRadius.controlAll,
              border: today && !chosen
                  ? Border.all(color: scheme.primary, width: 2)
                  : null,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${day.day}',
                    style: TextStyle(
                      color: foreground,
                      fontSize: 14,
                      fontWeight: chosen || today || (count > 0 && !past)
                          ? FontWeight.w800
                          : FontWeight.normal,
                    ),
                  ),
                ),
                if (wide)
                  for (final event in events.take(2))
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 3,
                            height: 11,
                            child: ColoredBox(color: dotColor(event)),
                          ),
                          const SizedBox(width: StageSpace.xs),
                          Expanded(
                            child: Text(
                              event.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: foreground,
                                fontWeight: isProminentKind(event.kind)
                                    ? FontWeight.w700
                                    : null,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                const SizedBox(height: 3),
                SizedBox(
                  height: 7,
                  child: count == 0
                      ? null
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            for (final event in events.take(3))
                              Container(
                                width: 7,
                                height: 7,
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 1,
                                ),
                                decoration: dot(event),
                              ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Explains the response colours of the calendar marks.
class _ResponseLegend extends StatelessWidget {
  const _ResponseLegend({this.planned = false});

  /// Whether events where everyone counts as attending are shown, and with
  /// them the "Eingeplant" mark.
  final bool planned;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Wrap(
      spacing: StageSpace.m,
      runSpacing: StageSpace.xs,
      children: [
        for (final (status, label) in [
          ('yes', 'Zugesagt'),
          if (planned) ('auto', 'Eingeplant'),
          ('late', 'Später'),
          ('no', 'Abgesagt'),
          ('open', 'Offen'),
        ])
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: status == 'auto'
                      ? responseColor(status, dark: dark).withValues(alpha: .6)
                      : hasResponse(status)
                      ? responseColor(status, dark: dark)
                      : null,
                  shape: BoxShape.circle,
                  border: hasResponse(status) || status == 'auto'
                      ? null
                      : Border.all(color: responseColor(status, dark: dark)),
                ),
              ),
              const SizedBox(width: 5),
              Text(label, style: theme.textTheme.labelSmall),
            ],
          ),
      ],
    );
  }
}

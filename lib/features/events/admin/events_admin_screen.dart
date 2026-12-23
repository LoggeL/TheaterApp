import 'package:flutter/material.dart';

import '../../../core/account_permissions.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/one_line_segmented_button.dart';
import '../../../shared/widgets/visible_listenable_builder.dart';
import '../domain/event_dates.dart';
import '../domain/event_format.dart';
import '../domain/event_types.dart';
import '../ui/event_card.dart';
import '../ui/event_style.dart';
import '../ui/rehearsal_calendar.dart';
import 'event_editor_screen.dart';

class EventsAdminScreen extends StatefulWidget {
  const EventsAdminScreen({super.key, required this.controller});
  final AppController controller;
  @override
  State<EventsAdminScreen> createState() => _EventsAdminScreenState();
}

/// One row of the list.
sealed class _Entry {
  const _Entry();
}

class _Single extends _Entry {
  const _Single(this.event, {required this.past});
  final TheaterEvent event;
  final bool past;
}

/// The events of a series still ahead, in one row at the next of them.
class _Series extends _Entry {
  _Series(TheaterEvent first) : events = [first];
  final List<TheaterEvent> events;
  TheaterEvent get next => events.first;

  /// What the events of one row share.
  Object get key => keyOf(next);
  static Object keyOf(TheaterEvent e) => (e.seriesId, e.title, e.kind);
}

/// A day of the calendar without events.
class _EmptyDay extends _Entry {
  const _EmptyDay(this.day);
  final DateTime day;
}

class _EventsAdminScreenState extends State<EventsAdminScreen> {
  static const _rehearsals = {
    'rehearsal',
    'readthrough',
    'technical',
    'costume',
    'dress',
  };
  static bool _ahead(_Entry entry, [bool Function(String kind)? kind]) =>
      switch (entry) {
        _Single(:final event, past: false) => kind == null || kind(event.kind),
        _Series(:final next) => kind == null || kind(next.kind),
        _ => false,
      };
  static final _filters = [
    const ListFilter<_Entry>('Kommend', _ahead),
    ListFilter<_Entry>('Proben', (e) => _ahead(e, _rehearsals.contains)),
    ListFilter<_Entry>(
      'Aufführungen',
      (e) => _ahead(e, (kind) => kind == 'performance'),
    ),
    ListFilter<_Entry>('Abgesagt', (e) => e is _Single && e.event.cancelled),
    ListFilter<_Entry>('Vergangen', (e) => e is _Single && e.past),
  ];

  bool _calendar = false;
  late DateTime _day = DateUtils.dateOnly(widget.controller.now);

  // The rows are worked out again only for a new plan, day or minute.
  List<TheaterEvent>? _events;
  Object? _builtFor;
  List<_Entry> _entries = const [];

  /// The series whose events are listed below their row.
  final _open = <Object>{};

  List<_Entry> _items() {
    final events = widget.controller.events, now = widget.controller.now;
    final view = _calendar
        ? _day
        : DateTime(now.year, now.month, now.day, now.hour, now.minute);
    if (!identical(events, _events) || _builtFor != (_calendar, view)) {
      _events = events;
      _builtFor = (_calendar, view);
      _entries = _calendar ? _onDay(events, now) : _all(events, now);
    }
    return _entries;
  }

  static int _byStart(TheaterEvent a, TheaterEvent b) =>
      (a.startsAt ?? DateTime(9999)).compareTo(b.startsAt ?? DateTime(9999));

  /// What is ahead from now on, a series in one row, then what is over, the
  /// most recent first.
  static List<_Entry> _all(List<TheaterEvent> events, DateTime now) {
    final sorted = [...events]..sort(_byStart);
    final ahead = <_Entry>[];
    final series = <Object, _Series>{};
    for (final e in sorted) {
      if (eventIsPast(e, now)) continue;
      // One that was cancelled, renamed or became another kind of event is
      // no longer one of many: it keeps its own row.
      if (!e.inSeries || e.cancelled) {
        ahead.add(_Single(e, past: false));
        continue;
      }
      final key = _Series.keyOf(e);
      if (series[key] case final known?) {
        known.events.add(e);
      } else {
        ahead.add(series[key] = _Series(e));
      }
    }
    return [
      for (final entry in ahead)
        entry is _Series && entry.events.length == 1
            ? _Single(entry.next, past: false)
            : entry,
      for (final e in sorted.reversed)
        if (eventIsPast(e, now)) _Single(e, past: true),
    ];
  }

  List<_Entry> _onDay(List<TheaterEvent> events, DateTime now) {
    final entries = <_Entry>[
      for (final e in events)
        if (eventOnDay(e, _day)) _Single(e, past: eventIsPast(e, now)),
    ];
    return entries.isEmpty ? [_EmptyDay(_day)] : entries;
  }

  String _month(_Entry entry) => switch (entry) {
    _Single(:final event) => _monthOf(event),
    _Series(:final next) => _monthOf(next),
    _EmptyDay(:final day) => Fmt.monthYear.format(day),
  };

  static String _monthOf(TheaterEvent event) => event.startsAt == null
      ? 'Ohne Datum'
      : Fmt.monthYear.format(event.startsAt!.toLocal());

  String _searchText(_Entry entry) => switch (entry) {
    _Single(:final event) => _wordsOf(event),
    _Series(:final events) => events.map(_wordsOf).toSet().join(' '),
    _EmptyDay() => '',
  };

  String _wordsOf(TheaterEvent event) => [
    event.title,
    event.place,
    eventTypeLabel(event.kind),
    for (final p in widget.controller.productions)
      if (p.id == event.productionId) p.title,
  ].join(' ');

  Widget _row(BuildContext context, _Entry entry) => switch (entry) {
    _Single(:final event, :final past) => _EventRow(
      key: ValueKey(event.id),
      controller: widget.controller,
      event: event,
      past: past,
    ),
    _Series(:final events, :final key) => _SeriesRow(
      key: ValueKey(key),
      controller: widget.controller,
      events: events,
      open: _open.contains(key),
      onToggle: () => setState(() => _open.remove(key) || _open.add(key)),
    ),
    _EmptyDay(:final day) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: StageSpace.l),
      child: EmptyRow(nothingPlannedOn(day)),
    ),
  };

  @override
  Widget build(BuildContext context) => VisibleListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) => AdminListPage<_Entry>(
      // The calendar has neither a search nor filters that could carry over.
      key: ValueKey(_calendar),
      controller: widget.controller,
      permission: eventsPermission,
      title: 'Termine verwalten',
      header: [
        OneLineSegmentedButton<bool>(
          segments: const [
            ButtonSegment(
              value: false,
              label: Text('Liste'),
              icon: Icon(Icons.view_agenda_outlined),
            ),
            ButtonSegment(
              value: true,
              label: Text('Kalender'),
              icon: Icon(Icons.calendar_month_outlined),
            ),
          ],
          selected: {_calendar},
          onSelectionChanged: (value) =>
              setState(() => _calendar = value.single),
        ),
        if (_calendar)
          RehearsalCalendar(
            selected: _day,
            onSelected: (value) => setState(() => _day = value),
            events: widget.controller.events,
            today: widget.controller.now,
          ),
      ],
      items: _items(),
      row: _row,
      searchText: _calendar ? null : _searchText,
      searchHint: 'Titel, Ort oder Stück suchen',
      filters: _calendar ? const [] : _filters,
      sectionOf: _calendar ? (_) => Fmt.weekdayDateYear.format(_day) : _month,
      emptyTitle: 'Keine kommenden Termine',
      emptyIcon: Icons.event_outlined,
      // The one way to create an event; in the calendar on the selected day.
      createLabel: _calendar
          ? 'Termin am ${Fmt.dayMonth.format(_day)} anlegen'
          : 'Termin anlegen',
      onCreate: () => openPage(
        context,
        EventEditorScreen(
          controller: widget.controller,
          initialDay: _calendar ? _day : null,
        ),
      ),
    ),
  );
}

/// A series in one row; a tap lists its events below it.
class _SeriesRow extends StatelessWidget {
  const _SeriesRow({
    super.key,
    required this.controller,
    required this.events,
    required this.open,
    required this.onToggle,
  });
  final AppController controller;
  final List<TheaterEvent> events;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final next = events.first, last = events.last.startsAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetRow(
          leading: EventDateBlock(next),
          title: next.title,
          strong: true,
          subtitle: [
            '${events.length} Termine'
                '${last == null ? '' : ' bis ${Fmt.dayMonth.format(last)}'}',
            eventTimeShort(next),
            if (next.place.isNotEmpty) next.place,
          ].join(' · '),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _SeriesMark(),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: StageSpace.m),
                child: Icon(
                  open ? Icons.expand_less : Icons.expand_more,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          expanded: open,
          onTap: onToggle,
        ),
        if (open)
          for (final event in events) ...[
            Divider(
              height: 1,
              thickness: 1,
              indent: SheetRow.textEdge(),
              color: scheme.outlineVariant.withValues(alpha: .6),
            ),
            _EventRow(
              key: ValueKey(event.id),
              controller: controller,
              event: event,
              past: false,
              listed: true,
            ),
          ],
      ],
    );
  }
}

class _SeriesMark extends StatelessWidget {
  const _SeriesMark();
  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Serientermin',
    child: Icon(
      Icons.repeat,
      size: 18,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

/// One event: a tap opens it, the button its editor.
class _EventRow extends StatelessWidget {
  const _EventRow({
    super.key,
    required this.controller,
    required this.event,
    required this.past,
    this.listed = false,
  });
  final AppController controller;
  final TheaterEvent event;
  final bool past;

  /// Below the row of its series, where only the date tells them apart.
  final bool listed;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    // Steps back in colour only: a translucent layer per row is expensive.
    final quiet = past || event.cancelled;
    return SheetRow(
      leading: listed
          ? const SizedBox.shrink()
          : EventDateBlock(event, quiet: quiet),
      title: listed ? eventDate(event) : event.title,
      strong: !listed,
      titleStyle: quiet ? cancelledTitle(event, TextStyle(color: muted)) : null,
      subtitle: [
        eventTimeShort(event),
        if (event.place.isNotEmpty) event.place,
        if (event.fromSlotPool) 'Terminfinder',
        if (event.cancelled) 'Abgesagt',
      ].join(' · '),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (event.inSeries && !listed) const _SeriesMark(),
          // Slot pool events follow their bookings and are edited in the pool.
          IconButton(
            tooltip: event.fromSlotPool
                ? 'Im Terminfinder öffnen'
                : 'Termin bearbeiten',
            onPressed: () => editEvent(context, controller, event),
            icon: Icon(
              event.fromSlotPool
                  ? Icons.edit_calendar_outlined
                  : Icons.edit_outlined,
            ),
          ),
        ],
      ),
      onTap: () => openEvent(context, controller, event.id),
    );
  }
}

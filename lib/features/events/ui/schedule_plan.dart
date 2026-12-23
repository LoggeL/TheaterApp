import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/format.dart';
import '../../slots/domain/slot_pool.dart';
import '../domain/event_dates.dart';

enum ScheduleFilter {
  upcoming('Kommend', 'Noch keine Termine.'),
  open('Offen', 'Keine offenen Rückmeldungen.'),
  attending('Zugesagt', 'Noch keine Zusage.'),
  past('Vergangen', 'Noch keine vergangenen Termine.');

  const ScheduleFilter(this.label, this.emptyText);
  final String label, emptyText;
}

/// One line of the plan: an event or an own absence.
class ScheduleEntry {
  const ScheduleEntry.event(TheaterEvent this.event) : absence = null;
  const ScheduleEntry.absence(Absence this.absence) : event = null;
  final TheaterEvent? event;
  final Absence? absence;

  Key get key => event != null
      ? ValueKey('schedule-event-${event!.id}')
      : ValueKey('schedule-absence-${absence!.id}');
}

/// The entries below one heading: a week, a month or „Datum offen“.
class ScheduleSection {
  ScheduleSection(this.title);
  final String title;
  final List<ScheduleEntry> entries = [];
  late final Map<Key, int> _index = {
    for (final (i, entry) in entries.indexed) entry.key: i,
  };
  int? indexOfKey(Key key) => _index[key];
}

/// The plan as the list shows it. Filtering, counting and grouping happen
/// once per state of the data; [matches] tells when time has changed
/// something as well (an event starts or ends, a new day begins).
class SchedulePlan {
  SchedulePlan._({
    required this.filter,
    required this.version,
    required this.user,
    required this.validFrom,
    required this.validUntil,
    required this.sections,
    required this.events,
    required this.open,
    required this.nextId,
    required this.pools,
  });

  final ScheduleFilter filter;
  final int version;
  final AppUser? user;
  final DateTime validFrom, validUntil;
  final List<ScheduleSection> sections;

  /// The events of all [sections], in the same order.
  final List<TheaterEvent> events;

  /// Upcoming events that still wait for an answer, whatever the filter.
  final List<TheaterEvent> open;

  /// The chronologically next event the member is invited to.
  final String? nextId;

  /// Slot pools in which the member still has to choose a time.
  final List<SlotPool> pools;

  bool matches(AppController controller, ScheduleFilter filter) {
    final now = controller.now;
    return this.filter == filter &&
        version == controller.dataVersion &&
        identical(user, controller.user) &&
        !now.isBefore(validFrom) &&
        now.isBefore(validUntil);
  }

  factory SchedulePlan.of(AppController controller, ScheduleFilter filter) {
    final now = controller.now;
    final today = DateUtils.dateOnly(now);
    // Weeks begin on Monday.
    final nextWeek = DateTime(
      today.year,
      today.month,
      today.day - today.weekday + 8,
    );
    final weekAfter = DateTime(nextWeek.year, nextWeek.month, nextWeek.day + 7);
    var validUntil = DateTime(today.year, today.month, today.day + 1);
    void boundary(DateTime? time) {
      if (time != null && time.isAfter(now) && time.isBefore(validUntil)) {
        validUntil = time;
      }
    }

    final past = filter == ScheduleFilter.past;
    final events = <TheaterEvent>[], open = <TheaterEvent>[];
    String? nextId;
    for (final e in controller.events) {
      final start = e.startsAt, over = eventIsPast(e, now);
      if (!over) {
        boundary(start);
        boundary(e.endsAt);
        if (start != null) {
          boundary(start.subtract(TheaterEvent.declineCutoff));
        }
        if (e.needsResponse && e.acceptsResponsesAt(now)) open.add(e);
        if (nextId == null &&
            start != null &&
            e.addressedToMe &&
            !e.cancelled) {
          nextId = e.id;
        }
      }
      if (switch (filter) {
        ScheduleFilter.upcoming => !over,
        ScheduleFilter.attending => !over && e.attending,
        ScheduleFilter.past => over,
        ScheduleFilter.open => false,
      }) {
        events.add(e);
      }
    }
    final pools = slotPoolsToChoose(controller);
    for (final pool in pools) {
      for (final slot in pool.slots) {
        boundary(slot.startsAt);
      }
    }
    final shown = filter == ScheduleFilter.open
        ? open
        // The most recent past events come first.
        : past
        ? events.reversed.toList()
        : events;

    final sections = <ScheduleSection>[];
    void add(ScheduleEntry entry, DateTime? start) {
      final title = start == null
          ? 'Datum offen'
          : past
          ? Fmt.monthYear.format(start)
          : start.isBefore(nextWeek)
          ? 'Diese Woche'
          : start.isBefore(weekAfter)
          ? 'Nächste Woche'
          : Fmt.monthYear.format(start);
      if (sections.isEmpty || sections.last.title != title) {
        sections.add(ScheduleSection(title));
      }
      sections.last.entries.add(entry);
    }

    // The own absences explain gaps in the plan; other filters are about
    // events only.
    final absences = [
      if (filter == ScheduleFilter.upcoming)
        for (final a in controller.absences)
          if (!DateUtils.dateOnly(a.to.toLocal()).isBefore(today)) a,
    ]..sort((a, b) => a.from.compareTo(b.from));
    var i = 0;
    void addAbsencesUntil(TheaterEvent? event) {
      for (; i < absences.length; i++) {
        final from = DateUtils.dateOnly(absences[i].from.toLocal());
        final start = event?.startsAt;
        if (start != null && from.isAfter(start)) return;
        add(ScheduleEntry.absence(absences[i]), from);
      }
    }

    for (final e in shown) {
      addAbsencesUntil(e);
      add(ScheduleEntry.event(e), e.startsAt);
    }
    addAbsencesUntil(null);

    return SchedulePlan._(
      filter: filter,
      version: controller.dataVersion,
      user: controller.user,
      validFrom: now,
      validUntil: validUntil,
      sections: sections,
      events: shown,
      open: open,
      nextId: nextId,
      pools: pools,
    );
  }
}

/// "01.02.–08.02.", or one date for a single day.
String absencePeriod(Absence absence) {
  final from = absence.from.toLocal(), to = absence.to.toLocal();
  final first = Fmt.numericDay.format(from);
  return DateUtils.isSameDay(from, to)
      ? first
      : '$first–${Fmt.numericDay.format(to)}';
}

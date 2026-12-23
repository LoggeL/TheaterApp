import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/layout/breakpoints.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/visible_listenable_builder.dart';
import '../../absences/ui/absences_screen.dart';
import '../../settings/settings.dart'
    show CalendarFeedScreen, calendarFeedAvailable;
import '../../slots/ui/slot_pools_screen.dart';
import '../admin/event_editor_screen.dart';
import '../admin/events_admin_screen.dart';
import '../domain/event_dates.dart';
import '../domain/event_format.dart';
import 'build_on_change.dart';
import 'event_detail_screen.dart';
import 'rehearsal_calendar.dart';
import 'schedule_list.dart';
import 'schedule_plan.dart';

/// All events: a list by weeks and months with four filters, or a calendar.
/// On wide screens the chosen event stands beside it.
class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({super.key, required this.controller});
  final AppController controller;
  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> {
  ScheduleFilter _filter = ScheduleFilter.upcoming;
  bool _calendar = false;

  /// The day tapped in the calendar; without one the list below shows the
  /// whole month.
  DateTime? _day;
  late DateTime _month = _monthOf(controller.now);

  /// The event beside the list on wide screens.
  String? _selectedId;

  /// The event whose answers were last opened or given in the list.
  TheaterEvent? _answering;

  /// Counts the changes made here; together with the plan it decides
  /// whether anything has to be built again.
  int _revision = 0;
  SchedulePlan? _plan;

  static final _monthName = DateFormat('MMMM', 'de');
  static const double _listWidth = 392;

  AppController get controller => widget.controller;

  static DateTime _monthOf(DateTime day) => DateTime(day.year, day.month);

  void _update(VoidCallback change) => setState(() {
    change();
    _revision++;
  });

  SchedulePlan _currentPlan() {
    final plan = _plan;
    return plan != null && plan.matches(controller, _filter)
        ? plan
        : _plan = SchedulePlan.of(controller, _filter);
  }

  @override
  Widget build(BuildContext context) => VisibleListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final plan = _currentPlan();
      return BuildOnChange(
        on: (plan, _revision),
        builder: (context) => Scaffold(
          backgroundColor: Colors.transparent,
          floatingActionButton: _canManage
              ? FloatingActionButton.extended(
                  // Other tabs of the shell have buttons of their own.
                  heroTag: 'schedule-create-event',
                  onPressed: _create,
                  icon: const Icon(Icons.add),
                  label: const Text('Termin anlegen'),
                )
              : null,
          body: LayoutBuilder(
            builder: (context, constraints) =>
                constraints.maxWidth >= Breakpoints.scheduleMasterDetail &&
                    MediaQuery.textScalerOf(context).scale(14) <= 21
                ? _wide(context, plan)
                : _narrow(context, plan),
          ),
        ),
      );
    },
  );

  bool get _canManage => controller.user?.canManageEvents == true;

  void _create() => openPage(
    context,
    EventEditorScreen(
      controller: controller,
      initialDay: _calendar ? _day : null,
    ),
  );

  void _toggleCalendar() => _update(() {
    _calendar = !_calendar;
    _day = null;
    _answering = null;
    // Beside the list the calendar opens where the chosen event is.
    final shown = _selectedId == null
        ? null
        : controller.eventById(_selectedId!)?.startsAt;
    if (_calendar) _month = _monthOf(shown ?? controller.now);
    _selectedId = null;
  });

  Widget _header() => BuildOnChange(
    on: _calendar,
    builder: (_) => StageHeader(
      'Termine.',
      actions: [
        IconButton(
          tooltip: _calendar ? 'Liste' : 'Kalender',
          onPressed: _toggleCalendar,
          icon: Icon(
            _calendar
                ? Icons.view_agenda_outlined
                : Icons.calendar_month_outlined,
          ),
        ),
        _moreMenu(),
      ],
    ),
  );

  /// Scheduling tasks beside the plan itself; managing all events is the
  /// entry for admins and holders of the right "Termine verwalten".
  Widget _moreMenu() => PopupMenuButton<String>(
    tooltip: 'Weitere Optionen',
    icon: const Icon(Icons.more_vert),
    onSelected: (choice) => openPage(context, switch (choice) {
      'manage' => EventsAdminScreen(controller: controller),
      'slots' => SlotPoolsScreen(controller: controller),
      'subscribe' => CalendarFeedScreen(controller: controller),
      _ => AddAbsenceScreen(controller: controller),
    }),
    itemBuilder: (context) => [
      if (calendarFeedAvailable(controller))
        const PopupMenuItem(
          value: 'subscribe',
          child: ListTile(
            leading: Icon(Icons.event_repeat_outlined),
            title: Text('Kalender abonnieren'),
          ),
        ),
      if (_canManage)
        const PopupMenuItem(
          value: 'manage',
          child: ListTile(
            leading: Icon(Icons.edit_calendar_outlined),
            title: Text('Termine verwalten'),
          ),
        ),
      const PopupMenuItem(
        value: 'slots',
        child: ListTile(
          leading: Icon(Icons.event_available_outlined),
          title: Text('Terminfinder'),
        ),
      ),
      const PopupMenuItem(
        value: 'absence',
        child: ListTile(
          leading: Icon(Icons.beach_access_outlined),
          title: Text('Abwesenheit melden'),
        ),
      ),
    ],
  );

  Widget _filters(SchedulePlan plan) => FilterChips<ScheduleFilter>(
    options: [
      for (final filter in ScheduleFilter.values)
        FilterOption(
          filter,
          filter.label,
          count: filter == ScheduleFilter.open ? plan.open.length : null,
        ),
    ],
    selected: _filter,
    onSelected: (filter) => _update(() {
      _filter = filter;
      _selectedId = null;
      _answering = null;
    }),
  );

  /// Shown while a slot pool still waits for the member's choice.
  Widget? _slotNotice(SchedulePlan plan) {
    final pools = plan.pools;
    if (pools.isEmpty) return null;
    return Padding(
      padding: const EdgeInsets.only(bottom: StageSpace.m),
      child: NoticeBar(
        pools.length == 1
            ? '${pools.single.title}: Zeit wählen'
            : 'Terminfinder: ${pools.length} Zeiten wählen',
        icon: Icons.event_available_outlined,
        onTap: () => pools.length == 1
            ? openSlotPool(context, controller, pools.single.id)
            : openPage(context, SlotPoolsScreen(controller: controller)),
      ),
    );
  }

  Widget _calendarPart() => RehearsalCalendar(
    selected: _day,
    displayedMonth: _month,
    // The list below follows the month on screen.
    onMonthChanged: (month) => _update(() {
      _month = _monthOf(month);
      _day = null;
      _selectedId = null;
    }),
    onSelected: (day) => _update(() {
      _day = DateUtils.dateOnly(day);
      _month = _monthOf(day);
      _selectedId = null;
    }),
    events: controller.events,
    today: controller.now,
  );

  /// The events of the calendar's day or month.
  ScheduleSection _calendarSection() {
    final day = _day;
    final section = ScheduleSection(
      day == null
          ? 'Termine im ${_monthName.format(_month)}'
          : Fmt.weekdayDateYear.format(day),
    );
    final next = DateTime(_month.year, _month.month + 1);
    for (final e in controller.events) {
      if (day != null
          ? eventOnDay(e, day)
          : e.startsAt != null &&
                e.startsAt!.isBefore(next) &&
                (eventOnDay(e, _month) || !e.startsAt!.isBefore(_month))) {
        section.entries.add(ScheduleEntry.event(e));
      }
    }
    return section;
  }

  /// Which row of the list shows its answers: the one opened by a tap, and
  /// with the filter „Offen“ always one, after an answer the next.
  ({String? id, bool settle}) _answeringNow(SchedulePlan plan) {
    final last = _answering;
    for (final e in plan.open) {
      if (e.id == last?.id) return (id: e.id, settle: false);
    }
    if (_calendar || _filter != ScheduleFilter.open) {
      return (id: null, settle: false);
    }
    final after = last?.startsAt;
    final next =
        plan.open
            .where(
              (e) =>
                  after != null &&
                  (e.startsAt == null || !e.startsAt!.isBefore(after)),
            )
            .firstOrNull ??
        plan.open.firstOrNull;
    return (id: next?.id, settle: last != null);
  }

  /// The list itself, the same on narrow and wide screens.
  List<Widget> _sections(
    BuildContext context,
    SchedulePlan plan, {
    required EdgeInsets padding,
    required ScheduleSection? calendar,
    ScheduleAnswering? answering,
    String? selectedId,
    ValueChanged<TheaterEvent>? onSelect,
  }) {
    ScheduleSectionSliver sliver(
      ScheduleSection section, {
      Widget? heading,
      bool first = false,
    }) => ScheduleSectionSliver(
      key: ValueKey(section.title),
      section: section,
      plan: plan,
      controller: controller,
      padding: padding,
      heading: heading,
      first: first,
      answering: answering,
      selectedId: selectedId,
      onSelect: onSelect,
    );
    Widget box(Widget child) => SliverPadding(
      padding: padding,
      sliver: SliverToBoxAdapter(child: child),
    );

    if (calendar != null) {
      final heading = SectionHead(
        calendar.title,
        top: StageSpace.l,
        action: _day == null ? null : 'Ganzer Monat',
        onAction: () => _update(() {
          _day = null;
          _selectedId = null;
        }),
      );
      if (calendar.entries.isNotEmpty) {
        return [sliver(calendar, heading: heading)];
      }
      return [
        box(heading),
        box(
          EmptyRow(
            _day == null
                ? 'In diesem Monat ist nichts geplant.'
                : nothingPlannedOn(_day!),
          ),
        ),
      ];
    }
    if (plan.sections.isEmpty) {
      return [
        box(
          FirstSyncPlaceholder(
            controller: controller,
            child: EmptyState(
              icon: Icons.event_available_outlined,
              title: _filter.emptyText,
            ),
          ),
        ),
      ];
    }
    return [
      for (final (i, section) in plan.sections.indexed)
        sliver(section, first: i == 0),
    ];
  }

  Widget _narrow(BuildContext context, SchedulePlan plan) {
    final side = StageSpace.page(context);
    final (:id, :settle) = _answeringNow(plan);
    return RefreshIndicator(
      onRefresh: () => refreshWithFeedback(context, controller),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: side),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _header(),
                  ?_slotNotice(plan),
                  if (_calendar) _calendarPart() else _filters(plan),
                ],
              ),
            ),
          ),
          ..._sections(
            context,
            plan,
            padding: EdgeInsets.symmetric(horizontal: side),
            calendar: _calendar ? _calendarSection() : null,
            answering: ScheduleAnswering(
              id: id,
              settle: settle,
              onAnswer: (event) => _update(() => _answering = event),
              // Shows once the answer has changed the event.
              onAnswered: (event) => _answering = event,
            ),
          ),
          // Room for the create button below the last row.
          SliverToBoxAdapter(
            child: SizedBox(height: _canManage ? 88 : StageSpace.xl),
          ),
        ],
      ),
    );
  }

  Widget _wide(BuildContext context, SchedulePlan plan) {
    final calendar = _calendar ? _calendarSection() : null;
    final events = calendar == null
        ? plan.events
        : [for (final entry in calendar.entries) entry.event!];
    // Stays with an event that has just left the filter, e.g. by an answer.
    final selected =
        (_selectedId == null ? null : controller.eventById(_selectedId!)) ??
        // A month begins with what is over.
        (_calendar
            ? events.where((e) => !eventIsPast(e, controller.now)).firstOrNull
            : null) ??
        events.firstOrNull;
    _selectedId = selected?.id;
    final side = StageSpace.page(context);
    final padding = EdgeInsets.fromLTRB(side, 0, StageSpace.l, 0);
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: side),
          child: _header(),
        ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: _listWidth,
                child: RefreshIndicator(
                  onRefresh: () => refreshWithFeedback(context, controller),
                  child: CustomScrollView(
                    key: const PageStorageKey('schedule-agenda'),
                    primary: false,
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverPadding(
                        padding: padding,
                        sliver: SliverToBoxAdapter(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ?_slotNotice(plan),
                              if (_calendar)
                                _calendarPart()
                              else
                                _filters(plan),
                            ],
                          ),
                        ),
                      ),
                      ..._sections(
                        context,
                        plan,
                        padding: padding,
                        calendar: calendar,
                        selectedId: selected?.id,
                        onSelect: (event) =>
                            _update(() => _selectedId = event.id),
                      ),
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: _canManage ? 88 : StageSpace.xl,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              VerticalDivider(width: 1, color: scheme.outlineVariant),
              Expanded(
                child: selected == null
                    ? EmptyState(
                        icon: Icons.event_available_outlined,
                        title: 'Kein Termin ausgewählt',
                        message: _calendar && _day != null
                            ? nothingPlannedOn(_day!)
                            : '',
                      )
                    : EventDetailContent(
                        key: ValueKey(selected.id),
                        controller: controller,
                        event: selected,
                        embedded: true,
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

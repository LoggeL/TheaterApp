import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../absences/ui/absences_screen.dart';
import '../domain/event_dates.dart';
import 'build_on_change.dart';
import 'event_card.dart';
import 'schedule_plan.dart';

/// Answering inside the list: at most one row shows its answers.
class ScheduleAnswering {
  const ScheduleAnswering({
    required this.id,
    required this.settle,
    required this.onAnswer,
    required this.onAnswered,
  });

  /// The row that shows its answers.
  final String? id;

  /// The row opened by itself after an answer to another one: it takes taps
  /// only a moment later, so that a double tap does not answer it as well.
  final bool settle;
  final ValueChanged<TheaterEvent> onAnswer, onAnswered;
}

/// The heading and rows of one [ScheduleSection].
class ScheduleSectionSliver extends StatelessWidget {
  const ScheduleSectionSliver({
    super.key,
    required this.section,
    required this.plan,
    required this.controller,
    required this.padding,
    this.heading,
    this.first = false,
    this.answering,
    this.selectedId,
    this.onSelect,
  });
  final ScheduleSection section;
  final SchedulePlan plan;
  final AppController controller;

  /// Left and right of the sheet.
  final EdgeInsets padding;

  /// In place of the title of [section].
  final Widget? heading;
  final bool first;

  /// Null where answers are given elsewhere, beside the list.
  final ScheduleAnswering? answering;

  /// The event shown beside the list, and how to choose another one.
  final String? selectedId;
  final ValueChanged<TheaterEvent>? onSelect;

  @override
  Widget build(BuildContext context) => BuildOnChange(
    // A change of the data mostly concerns one section: the others stay whole,
    // with all the rows they have kept.
    on: _Values([
      section.title,
      (padding, heading, first, answering == null, onSelect == null),
      for (final entry in section.entries) (entry.key, _state(entry)),
    ]),
    builder: (_) => _FromNear(
      // Rough height, only for the scroll bar until the section comes near.
      estimate: 60 + 65.0 * section.entries.length,
      child: SliverMainAxisGroup(
        slivers: [
          SliverPadding(
            padding: padding.copyWith(bottom: StageSpace.s),
            sliver: SliverToBoxAdapter(
              child:
                  heading ??
                  SectionHead(
                    section.title,
                    top: first ? StageSpace.l : StageSpace.xl,
                  ),
            ),
          ),
          SliverRowSheet.builder(
            padding: padding,
            itemCount: section.entries.length,
            indexOfKey: section.indexOfKey,
            itemBuilder: (context, i) => _row(section.entries[i]),
          ),
        ],
      ),
    ),
  );

  /// All that an [EventRow] shows of [event]. Every change of the data brings
  /// new objects for all events, but an answer changes a single row. The row
  /// that shows its answers needs the event itself.
  Object _shown(TheaterEvent event) {
    final now = controller.now;
    return (
      (event.title, event.kind, event.place),
      (event.startsAt, event.endsAt, event.time),
      (event.cancelled, event.cancelReason, event.addressedToMe),
      (event.response, event.implicitYes, event.expectedArrivalAt),
      (event.locked, event.fromSlotPool, event.autoAccept),
      eventMarker(event, now),
      eventIsPast(event, now),
      controller.canRespondTo(event),
    );
  }

  /// Everything the row of [entry] depends on, compared by value.
  Object _state(ScheduleEntry entry) {
    final event = entry.event;
    if (event == null) {
      final absence = entry.absence!;
      return (absencePeriod(absence), absence.reason);
    }
    final open = answering?.id == event.id;
    return (
      _shown(event),
      isNext: event.id == plan.nextId,
      open: open ? event : null,
      settle: open && answering!.settle,
      selected: selectedId == event.id,
    );
  }

  Widget _row(ScheduleEntry entry) {
    final event = entry.event;
    if (event == null) {
      return _AbsenceRow(entry.absence!, controller, entry.key);
    }
    final open = answering?.id == event.id;
    return BuildOnChange(
      key: entry.key,
      on: _state(entry),
      builder: (_) => _KeptRow(
        settle: open && answering!.settle,
        child: EventRow(
          event: event,
          controller: controller,
          isNext: event.id == plan.nextId,
          answering: open,
          onAnswer: answering != null
              ? () => answering!.onAnswer(event)
              : onSelect == null
              ? null
              : () => onSelect!(event),
          onAnswered: answering == null
              ? null
              : () => answering!.onAnswered(event),
          onTap: onSelect == null ? null : () => onSelect!(event),
          selected: selectedId == event.id,
        ),
      ),
    );
  }
}

/// An own absence between the events, in quiet colours.
class _AbsenceRow extends StatelessWidget {
  const _AbsenceRow(this.absence, this.controller, Key key) : super(key: key);
  final Absence absence;
  final AppController controller;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SheetRow(
      icon: Icons.beach_access_outlined,
      iconColor: StageTheme.neutralTone.of(theme.brightness),
      title: 'Abwesend ${absencePeriod(absence)}',
      titleStyle: TextStyle(color: theme.colorScheme.onSurfaceVariant),
      subtitle: absence.reason.isEmpty ? null : absence.reason,
      onTap: () => openPage(context, AbsencesScreen(controller: controller)),
    );
  }
}

/// Keeps a row once it was built: scrolling back shows it again instead of
/// building it anew. Takes no taps for a moment after [settle] has turned on.
/// Draws nothing itself.
class _KeptRow extends StatefulWidget {
  const _KeptRow({required this.settle, required this.child});
  final bool settle;
  final Widget child;
  @override
  State<_KeptRow> createState() => _KeptRowState();
}

class _KeptRowState extends State<_KeptRow>
    with
        SingleTickerProviderStateMixin<_KeptRow>,
        AutomaticKeepAliveClientMixin<_KeptRow> {
  AnimationController? _wait;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    if (widget.settle) _start();
  }

  @override
  void didUpdateWidget(_KeptRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.settle && !oldWidget.settle) _start();
  }

  void _start() {
    _wait ??=
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 400),
        )..addStatusListener((status) {
          if (status.isCompleted && mounted) setState(() {});
        });
    _wait!.forward(from: 0);
  }

  @override
  void dispose() {
    _wait?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return IgnorePointer(
      ignoring: _wait != null && !_wait!.isCompleted,
      child: widget.child,
    );
  }
}

/// A list compared by what it holds.
class _Values {
  const _Values(this.values);
  final List<Object> values;
  @override
  bool operator ==(Object other) =>
      other is _Values && listEquals(values, other.values);
  @override
  int get hashCode => Object.hashAll(values);
}

/// Builds the sliver [child] once the list has come near it, and keeps it from
/// then on together with its rows. A lazy list builds its first row wherever
/// it is, and a season has many months.
class _FromNear extends StatefulWidget {
  const _FromNear({required this.estimate, required this.child});
  final double estimate;
  final Widget child;
  @override
  State<_FromNear> createState() => _FromNearState();
}

class _FromNearState extends State<_FromNear> {
  bool _near = false;
  late Widget _far = _placeholder();

  Widget _placeholder() =>
      SliverToBoxAdapter(child: SizedBox(height: widget.estimate));

  @override
  void didUpdateWidget(_FromNear oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.estimate == widget.estimate) return;
    // Other rows, e.g. by another filter: far away they wait again.
    _far = _placeholder();
    _near = false;
  }

  // Called for every scrolled pixel, but returns the same widget then.
  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, constraints) =>
        (_near |= constraints.remainingCacheExtent > 0) ? widget.child : _far,
  );
}

import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../accounts/ui/accounts_admin_screen.dart';
import '../../casting/ui/casting_screen.dart';
import '../../polls/ui/poll_detail_screen.dart';
import '../../rehearsal/data/response_groups.dart';
import '../../rehearsal/ui/attendance_screen.dart';
import '../../rehearsal/ui/event_line.dart';
import '../../rehearsal/ui/remind_open.dart';
import '../../rehearsal/ui/responses_screen.dart';
import '../../rehearsal/ui/scene_planner_screen.dart';
import '../../slots/domain/slot_pool.dart';
import '../../slots/ui/slot_pool_screen.dart';
import '../domain/admin_digest.dart';
import 'admin_rows.dart';

/// "Zu erledigen": what is waiting for the leaders, most pressing first.
class AdminTaskList extends StatefulWidget {
  const AdminTaskList({
    super.key,
    required this.controller,
    required this.tasks,
    this.top = StageSpace.xl,
  });
  final AppController controller;
  final List<AdminTask> tasks;

  /// Space above the heading.
  final double top;

  /// Rows shown before the rest has to be asked for.
  static const shown = 5;

  @override
  State<AdminTaskList> createState() => _AdminTaskListState();
}

class _AdminTaskListState extends State<AdminTaskList> {
  bool _all = false;

  /// The event whose reminder is on its way.
  String? _reminding;

  AppController get _controller => widget.controller;

  @override
  Widget build(BuildContext context) {
    final tasks = widget.tasks;
    if (tasks.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(top: widget.top - StageSpace.s),
        child: EmptyRow(
          'Nichts zu erledigen.',
          icon: Icons.check_circle_outline,
          iconColor: Theme.of(context).colorScheme.secondary,
        ),
      );
    }
    final more = tasks.length > AdminTaskList.shown;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHead('Zu erledigen', count: tasks.length, top: widget.top),
        AdminRows([
          for (final task in _all ? tasks : tasks.take(AdminTaskList.shown))
            _entry(task),
          if (more)
            AdminRow(
              icon: _all ? Icons.expand_less : Icons.expand_more,
              title: _all ? 'Weniger zeigen' : 'Alle ${tasks.length} zeigen',
              trailing: const SizedBox.shrink(),
              onTap: () => setState(() => _all = !_all),
            ),
        ]),
      ],
    );
  }

  AdminRow _entry(AdminTask task) {
    final n = task.count, event = task.event;
    final now = _controller.now;
    AdminRow row(
      IconData icon,
      String title,
      String subtitle,
      Widget target, [
      Widget? trailing,
    ]) => AdminRow(
      icon: icon,
      title: title,
      subtitle: subtitle,
      strong: true,
      trailing: trailing,
      onTap: () => openPage(context, target),
    );
    String about(TheaterEvent event) =>
        '${event.title} · ${eventMoment(event, now)}';
    return switch (task.kind) {
      AdminTaskKind.registrations => row(
        Icons.how_to_reg_outlined,
        n == 1 ? '1 Registrierung wartet' : '$n Registrierungen warten',
        'Prüfen und mit einer Person verknüpfen',
        AccountsAdminScreen(controller: _controller),
      ),
      AdminTaskKind.attendance => row(
        Icons.fact_check_outlined,
        'Anwesenheit fehlt noch',
        about(event!),
        AttendanceEditorScreen(controller: _controller, event: event),
      ),
      AdminTaskKind.responses => row(
        Icons.notifications_active_outlined,
        n == 1 ? '1 Rückmeldung offen' : '$n Rückmeldungen offen',
        '${about(event!)}${task.scenesMissing ? ' · Szenen fehlen' : ''}',
        ResponsesAdminScreen(
          controller: _controller,
          event: event,
          initialFilter: 'open',
        ),
        _remind(event),
      ),
      AdminTaskKind.scenes => row(
        Icons.playlist_add_check,
        'Szenen noch nicht geplant',
        about(event!),
        ScenePlannerScreen(controller: _controller, event: event),
      ),
      AdminTaskKind.slots => row(
        Icons.edit_calendar_outlined,
        '$n ohne Zeitfenster',
        _slots(task.pool!, now),
        SlotPoolScreen(controller: _controller, poolId: task.pool!.id),
      ),
      AdminTaskKind.poll => row(
        Icons.poll_outlined,
        'Abstimmung endet ${relativeDay(task.poll!.closesAt!.toLocal(), now)}',
        '${task.poll!.title} · $n ${n == 1 ? 'fehlt' : 'fehlen'}',
        PollDetailScreen(controller: _controller, pollId: task.poll!.id),
      ),
      AdminTaskKind.casting => row(
        Icons.theater_comedy_outlined,
        n == 1 ? '1 Rolle nicht besetzt' : '$n Rollen nicht besetzt',
        task.production!.title,
        CastingScreen(
          controller: _controller,
          productionId: task.production!.id,
        ),
      ),
    };
  }

  static String _slots(SlotPool pool, DateTime now) {
    if (!pool.hasFreeSlotAt(now)) return '${pool.title} · nichts mehr frei';
    final free = pool.slots.firstWhere((s) => !s.startedAt(now) && !s.full);
    return '${pool.title} · ab ${Fmt.shortDate.format(free.startsAt)}';
  }

  /// The reminder on the row itself; null (the usual chevron) where nobody
  /// can be reminded by push.
  Widget? _remind(TheaterEvent event) {
    if (!canRemindOpen(_controller, event)) return null;
    final quiet = StageText.note.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    if (_controller.isOffline) return Text('Offline', style: quiet);
    if (remindedJustNow(_controller, event)) {
      return Text('Eben erinnert', style: quiet);
    }
    return OutlinedButton(
      key: ValueKey('admin-remind-${event.id}'),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: StageSpace.m),
      ),
      onPressed: _reminding != null
          ? null
          : () => remindOpenPeople(
              context,
              _controller,
              event,
              ResponseGroups.of(_controller, event)['open'],
              onSending: (sending) {
                if (mounted) {
                  setState(() => _reminding = sending ? event.id : null);
                }
              },
            ),
      child: const Text('Erinnern'),
    );
  }
}

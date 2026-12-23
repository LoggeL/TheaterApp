import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../rehearsal/domain/implicit_attendance.dart';
import '../../rehearsal/ui/attendance_screen.dart';
import '../../rehearsal/ui/responses_screen.dart';
import '../../rehearsal/ui/scene_planner_screen.dart';
import '../../scripts/domain/scene_numbers.dart';
import '../admin/event_cancel.dart';
import 'build_on_change.dart';

/// "14 dabei · 2 später · 9 offen": the answers of the active invitees, the
/// way the page behind it counts them.
String eventResponseTally(AppController controller, TheaterEvent event) {
  final answers = plannedResponses(controller, event);
  var yes = 0, late = 0, no = 0, open = 0;
  for (final m in _invited(controller, event)) {
    switch (answers['${m.id}']) {
      case 'yes':
        yes++;
      case 'late':
        late++;
      case 'no':
        no++;
      default:
        open++;
    }
  }
  if (yes + late + no + open == 0) return 'Niemand eingeladen';
  return [
    '$yes dabei',
    if (late > 0) '$late später',
    if (no > 0) '$no abgesagt',
    if (open > 0) '$open offen',
  ].join(' · ');
}

/// "12 da · 3 gefehlt · 5 offen", or that nothing is recorded yet.
String eventAttendanceTally(AppController controller, TheaterEvent event) {
  final saved = readJsonMap(controller.checkinsByEvent[event.id]);
  if (saved.isEmpty) return 'Noch nicht erfasst';
  var here = 0, away = 0, open = 0;
  for (final m in _invited(controller, event)) {
    switch (saved['${m.id}']) {
      case true:
        here++;
      case false:
        away++;
      default:
        open++;
    }
  }
  if (here + away == 0) return 'Noch nicht erfasst';
  return [
    '$here da',
    if (away > 0) '$away gefehlt',
    if (open > 0) '$open offen',
  ].join(' · ');
}

Iterable<TheaterMember> _invited(AppController controller, TheaterEvent event) {
  final ensembles = controller.ensemblesOf(event.productionIds);
  return controller.members.where(
    (m) => m.active && m.inAudience(event.roleIds, event.personIds, ensembles),
  );
}

/// What those managing events do for one of them, each with its state.
class EventLeadSection extends StatelessWidget {
  const EventLeadSection({
    super.key,
    required this.controller,
    required this.event,
  });
  final AppController controller;
  final TheaterEvent event;

  /// Several people may plan events; the latest version counts.
  TheaterEvent get _current => controller.eventById(event.id) ?? event;

  @override
  Widget build(BuildContext context) {
    final responses = eventResponseTally(controller, event);
    final attendance = eventAttendanceTally(controller, event);
    final canCancel = canCancelEvent(controller, event);
    final canUncancel = canUncancelEvent(controller, event);
    final scenes = scenesLabel(
      controller.scripts[event.productionId],
      event.sceneIds,
      numbers: controller
          .productionById(event.productionId ?? '')
          ?.sceneNumbers,
    );
    final editor = event.lastEditedBy == null
        ? null
        : controller.memberById(event.lastEditedBy!)?.name;
    return BuildOnChange(
      on: (
        responses,
        attendance,
        canCancel,
        canUncancel,
        editor,
        event.cancelled,
        scenes,
      ),
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionHead('Probenleitung'),
            RowSheet(
              children: [
                SheetRow(
                  icon: Icons.people_outline,
                  title: 'Rückmeldungen',
                  subtitle: responses,
                  onTap: () => openPage(
                    context,
                    ResponsesAdminScreen(
                      controller: controller,
                      event: _current,
                    ),
                  ),
                ),
                // Nobody attends a cancelled event.
                if (!event.cancelled)
                  SheetRow(
                    icon: Icons.fact_check_outlined,
                    title: 'Anwesenheit',
                    subtitle: attendance,
                    onTap: () => openPage(
                      context,
                      AttendanceEditorScreen(
                        controller: controller,
                        event: _current,
                      ),
                    ),
                  ),
                SheetRow(
                  icon: Icons.link,
                  title: 'Szenen planen',
                  subtitle: scenes ?? 'Noch keine Szenen',
                  onTap: () => openPage(
                    context,
                    ScenePlannerScreen(controller: controller, event: _current),
                  ),
                ),
                if (canCancel)
                  SheetRow(
                    key: const ValueKey('event-cancel'),
                    icon: Icons.event_busy_outlined,
                    iconColor: scheme.error,
                    title: 'Termin absagen',
                    titleStyle: TextStyle(color: scheme.error),
                    trailing: const SizedBox.shrink(),
                    onTap: () => cancelEvent(context, controller, _current),
                  )
                else if (canUncancel)
                  SheetRow(
                    key: const ValueKey('event-uncancel'),
                    icon: Icons.event_available_outlined,
                    title: 'Absage zurücknehmen',
                    trailing: const SizedBox.shrink(),
                    onTap: () => uncancelEvent(context, controller, _current),
                  ),
              ],
            ),
            if (editor != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(2, StageSpace.s, 2, 0),
                // Who changed it last helps to ask.
                child: Text(
                  'Zuletzt geändert von $editor',
                  style: StageText.note.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

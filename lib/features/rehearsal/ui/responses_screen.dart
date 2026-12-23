import 'package:flutter/material.dart';

import '../../../core/account_permissions.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import 'attendance_screen.dart';
import 'responses_view.dart';
import 'scene_planner_screen.dart';
import 'whole_words.dart';

export 'responses_view.dart' show memberResponseLabel, plannedReminderNote;

/// Who is coming to an event, who is not and who still has to answer.
class ResponsesAdminScreen extends StatelessWidget {
  const ResponsesAdminScreen({
    super.key,
    required this.controller,
    required this.event,
    this.initialFilter,
  });
  final AppController controller;
  final TheaterEvent event;

  /// The response ('open', 'yes', 'late', 'no') shown at first.
  final String? initialFilter;

  @override
  Widget build(BuildContext context) => AdminScaffold(
    controller: controller,
    permission: eventsPermission,
    title: 'Rückmeldungen',
    body: (context) {
      final current = controller.eventById(event.id) ?? event;
      final icons = !rowsWithoutIcons(context);
      return ResponsesView(
        controller: controller,
        event: event,
        initialFilter: initialFilter,
        next: [
          // Nobody attends a cancelled event.
          if (!current.cancelled)
            SheetRow(
              icon: icons ? Icons.fact_check_outlined : null,
              title: 'Anwesenheit erfassen',
              onTap: () => openPage(
                context,
                AttendanceEditorScreen(controller: controller, event: current),
              ),
            ),
          SheetRow(
            icon: icons ? Icons.auto_stories_outlined : null,
            title: 'Szenen planen',
            onTap: () => openPage(
              context,
              ScenePlannerScreen(controller: controller, event: current),
            ),
          ),
        ],
      );
    },
  );
}

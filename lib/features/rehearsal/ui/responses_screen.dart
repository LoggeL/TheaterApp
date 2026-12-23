import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import 'event_people_page.dart';

export 'responses_view.dart' show memberResponseLabel, plannedReminderNote;

/// Who is coming to an event, who is not and who still has to answer: the
/// page of its people, opened on the answers.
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
  Widget build(BuildContext context) => EventPeoplePage(
    controller: controller,
    event: event,
    initialTab: EventPeopleTab.responses,
    initialFilter: initialFilter,
  );
}

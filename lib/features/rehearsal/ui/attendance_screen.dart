import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import 'event_people_page.dart';

/// Records who was there at an event: the page of its people, opened on the
/// attendance.
class AttendanceEditorScreen extends StatelessWidget {
  const AttendanceEditorScreen({
    super.key,
    required this.controller,
    required this.event,
  });
  final AppController controller;
  final TheaterEvent event;

  @override
  Widget build(BuildContext context) => EventPeoplePage(
    controller: controller,
    event: event,
    initialTab: EventPeopleTab.attendance,
  );
}

import 'package:flutter/material.dart';

import '../../../core/account_permissions.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/visible_listenable_builder.dart';
import 'attendance_draft.dart';
import 'attendance_view.dart';
import 'scene_planner_screen.dart';

/// Records who was there at an event.
class AttendanceEditorScreen extends StatefulWidget {
  const AttendanceEditorScreen({
    super.key,
    required this.controller,
    required this.event,
  });
  final AppController controller;
  final TheaterEvent event;
  @override
  State<AttendanceEditorScreen> createState() => _AttendanceEditorScreenState();
}

class _AttendanceEditorScreenState extends State<AttendanceEditorScreen> {
  late final _draft = AttendanceDraft(widget.controller, widget.event);

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  Future<void> _save({bool openScenes = false}) async {
    final saved = await saveAttendance(context, _draft);
    if (saved && openScenes && mounted) {
      openPage(
        context,
        ScenePlannerScreen(controller: widget.controller, event: _draft.event),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _draft.dirty,
    builder: (context, dirty, child) =>
        DiscardGuard(dirty: dirty, child: child!),
    child: VisibleListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) => Scaffold(
        body: AdminScaffold(
          controller: widget.controller,
          permission: eventsPermission,
          title: 'Anwesenheit',
          body: (context) => AttendanceView(
            controller: widget.controller,
            draft: _draft,
            onScenes: () => _save(openScenes: true),
          ),
        ),
        bottomNavigationBar:
            widget.controller.user?.can(eventsPermission) == true
            ? AttendanceBar(draft: _draft, onSave: _save)
            : null,
      ),
    ),
  );
}

/// Saves the marks of [draft] and reports the result. False when they could
/// not be saved; they are still there then.
Future<bool> saveAttendance(BuildContext context, AttendanceDraft draft) async {
  try {
    final outcome = await draft.save();
    if (outcome != null && context.mounted) {
      showDone(
        context,
        outcomeText(
          outcome,
          done: 'Anwesenheit gespeichert.',
          queued: 'Anwesenheit vorgemerkt – wird bei Verbindung gesendet.',
        ),
      );
    }
    return true;
  } catch (e) {
    if (context.mounted) showProblem(context, e);
    return false;
  }
}

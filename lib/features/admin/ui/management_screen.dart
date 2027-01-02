import 'package:flutter/material.dart';

import '../../../core/account_permissions.dart';
import '../../../core/app_controller.dart';
import '../../../shared/feedback.dart';
import '../../../shared/layout/breakpoints.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../accounts/ui/accounts_admin_screen.dart';
import '../../ensemble/admin/roles_admin_screen.dart';
import '../../events/admin/event_editor_screen.dart';
import '../../events/admin/events_admin_screen.dart';
import '../../feedback/feedback.dart';
import '../../forms/ui/forms_admin_screen.dart';
import '../../galleries/ui/gallery_list_screen.dart';
import '../../messages/ui/message_composer_screen.dart';
import '../../messages/ui/push_admin_screen.dart';
import '../../participation/ui/participation_screen.dart';
import '../../polls/ui/poll_editor_screen.dart';
import '../../polls/ui/polls_screen.dart';
import '../../productions/admin/ensembles_admin_screen.dart';
import '../../productions/admin/productions_admin_screen.dart';
import '../../rehearsal/ui/event_line.dart';
import '../../rehearsal/ui/scene_planner_screen.dart';
import '../../slots/ui/slot_pools_screen.dart';
import '../domain/admin_digest.dart';
import 'admin_rows.dart';
import 'admin_task_list.dart';
import 'next_event_card.dart';

export '../domain/admin_digest.dart' show nextScenePlanningEvent;

/// The hub of the leaders: the next event and what is waiting first, then
/// creating something new, then the areas that are needed less often.
class ManagementScreen extends StatelessWidget {
  const ManagementScreen({
    super.key,
    required this.controller,
    this.embedded = false,
  });
  final AppController controller;

  /// Shown as a main section below the app bar instead of its own page.
  final bool embedded;

  @override
  Widget build(BuildContext context) => embedded
      ? _body(context)
      : AdminScaffold(controller: controller, title: 'Admin', body: _body);

  Widget _body(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth >= Breakpoints.editorTwoColumn;
      final side = StageSpace.page(context);
      final digest = AdminDigest.of(controller);
      final card = NextEventCard(controller: controller, digest: digest);
      final tasks = AdminTaskList(controller: controller, tasks: digest.tasks);
      // Phones name the section in the app bar already.
      final headed =
          embedded && MediaQuery.sizeOf(context).width >= Breakpoints.rail;
      final page = RefreshIndicator(
        onRefresh: () => refreshWithFeedback(context, controller),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(side, 0, side, StageSpace.xxl),
          children: [
            if (!headed) const SizedBox(height: StageSpace.s),
            if (columns)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [card, tasks],
                    ),
                  ),
                  const SizedBox(width: StageSpace.xl),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ..._create(context, top: 0),
                        _areas(context, digest),
                      ],
                    ),
                  ),
                ],
              )
            else ...[
              card,
              tasks,
              ..._create(context),
              _areas(context, digest),
            ],
          ],
        ),
      );
      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: columns ? Breakpoints.widePage : Breakpoints.readablePage,
          ),
          child: headed
              ? StagePage(
                  header: const StageHeader('Admin.'),
                  side: side,
                  child: page,
                )
              : page,
        ),
      );
    },
  );

  List<Widget> _create(BuildContext context, {double top = StageSpace.xl}) {
    AdminRow tile(IconData icon, String title, Widget target) => AdminRow(
      icon: icon,
      title: title,
      onTap: () => openPage(context, target),
    );
    return [
      SectionHead('Neu anlegen', top: top),
      CreateTiles([
        tile(
          Icons.event_outlined,
          'Termin',
          EventEditorScreen(controller: controller),
        ),
        tile(
          Icons.edit_outlined,
          'Mitteilung',
          MessageComposerScreen(controller: controller),
        ),
        tile(
          Icons.poll_outlined,
          'Abstimmung',
          PollEditorScreen(controller: controller),
        ),
        tile(
          Icons.notifications_outlined,
          'Push',
          PushAdminScreen(controller: controller),
        ),
      ]),
    ];
  }

  Widget _areas(BuildContext context, AdminDigest digest) {
    final registrations = controller.openRegistrationCount;
    final next = digest.next, rehearsal = digest.rehearsal;
    AdminRow row(
      IconData icon,
      String title,
      Widget target,
      String subtitle, [
      Color? subtitleColor,
    ]) => AdminRow(
      icon: icon,
      title: title,
      subtitle: subtitle,
      subtitleColor: subtitleColor,
      onTap: () => openPage(context, target),
    );
    String running(int count) => count == 1 ? '1 läuft' : '$count laufen';
    final areas = {
      'Proben & Termine': [
        row(
          Icons.calendar_month_outlined,
          'Termine verwalten',
          EventsAdminScreen(controller: controller),
          next == null
              ? 'Anlegen, ändern, Kalender'
              : [
                  '${digest.upcomingCount} kommend',
                  if (next.startsAt != null)
                    'nächster ${relativeDay(next.startsAt!, controller.now)}',
                ].join(' · '),
        ),
        row(
          Icons.edit_calendar_outlined,
          'Terminfinder',
          SlotPoolsScreen(controller: controller),
          digest.openPools == 0
              ? 'Zeitfenster zum Buchen, z. B. für Fototermine'
              : [
                  running(digest.openPools),
                  if (digest.withoutSlot > 0)
                    '${digest.withoutSlot} ohne Zeitfenster',
                ].join(' · '),
        ),
        if (rehearsal != null)
          row(
            Icons.playlist_add_check,
            'Szenen planen',
            ScenePlannerScreen(controller: controller, event: rehearsal),
            'Für ${rehearsal.title} · ${eventMoment(rehearsal, controller.now)}',
          ),
        row(
          Icons.event_available_outlined,
          'Teilnahme im Ensemble',
          ParticipationScreen(controller: controller, ensemble: true),
          'Rückmeldungen und Anwesenheit der letzten sechs Monate',
        ),
      ],
      'Mitteilungen': [
        row(
          Icons.chat_bubble_outline,
          'Mitteilung schreiben',
          MessageComposerScreen(controller: controller),
          'An alle, Rollen, Stücke oder einzelne Personen',
        ),
        row(
          Icons.poll_outlined,
          'Abstimmungen',
          PollsScreen(controller: controller),
          digest.openPolls == 0
              ? 'Fragen stellen und auswerten'
              : running(digest.openPolls),
        ),
        if (!controller.isDemo && controller.supports('forms'))
          row(
            Icons.description_outlined,
            'Formulare',
            FormsAdminScreen(controller: controller),
            'Erstellen und an Mitteilungen anhängen',
          ),
        row(
          Icons.notifications_outlined,
          'Push senden',
          PushAdminScreen(controller: controller),
          'Eigene Pushes und Versandstatus',
        ),
      ],
      'Stücke & Besetzung': [
        row(
          Icons.auto_stories_outlined,
          'Produktionen & Besetzung',
          ProductionsAdminScreen(controller: controller),
          'Stücke, Rollen im Drehbuch, Regie',
        ),
        row(
          Icons.diversity_3_outlined,
          'Ensembles & Verteiler',
          EnsemblesAdminScreen(controller: controller),
          'Wer zu welchem Stück gehört und warum',
        ),
      ],
      'Personen': [
        row(
          Icons.groups_outlined,
          'Personen & Zugänge',
          AccountsAdminScreen(controller: controller),
          registrations == 0
              ? Fmt.count(
                  digest.activePeople,
                  'aktive Person',
                  'aktive Personen',
                )
              : registrations == 1
              ? '1 neue Registrierung wartet auf Zuordnung'
              : '$registrations neue Registrierungen warten auf Zuordnung',
          registrations == 0 ? null : Theme.of(context).colorScheme.primary,
        ),
        row(
          Icons.badge_outlined,
          'Rollen verwalten',
          RolesAdminScreen(controller: controller),
          controller.supports(rolePermissionsFeature)
              ? 'Rollen und App-Rechte verwalten'
              : 'Eigene Rollen und Mehrfachzuordnung',
        ),
      ],
      'Medien & Feedback': [
        row(
          Icons.photo_library_outlined,
          'Galerien',
          GalleryListScreen(controller: controller),
          'Alben und Freigaben',
        ),
        if (feedbackAvailable(controller))
          row(
            Icons.feedback_outlined,
            'Feedback',
            FeedbackAdminScreen(controller: controller),
            'Ideen und Fehlermeldungen der Mitglieder',
          ),
      ],
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final MapEntry(key: title, value: rows) in areas.entries) ...[
          SectionHead(title),
          AdminRows(rows),
        ],
      ],
    );
  }
}

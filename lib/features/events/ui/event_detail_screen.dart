import 'package:flutter/material.dart';

import '../../../app/shell/app_navigation.dart';
import '../../../app/shell/app_section.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/layout/breakpoints.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/visible_listenable_builder.dart';
import '../../scripts/domain/scene_numbers.dart';
import '../../scripts/ui/script_reader_screen.dart';
import '../../slots/ui/slot_event_notice.dart';
import '../admin/event_editor_screen.dart';
import '../data/ics_export.dart';
import '../domain/event_dates.dart';
import 'build_on_change.dart';
import 'event_facts.dart';
import 'event_lead_section.dart';
import 'event_style.dart';
import 'rsvp/rsvp_actions.dart';
import 'rsvp/rsvp_panel.dart';

class EventDetailScreen extends StatefulWidget {
  const EventDetailScreen({
    super.key,
    required this.controller,
    required this.eventId,
    this.openDecline = false,
  });
  final AppController controller;
  final String eventId;

  /// Opens the decline sheet once the event is there, e.g. from the
  /// "Du bist eingeplant" reminder (`?intent=decline`).
  final bool openDecline;
  @override
  State<EventDetailScreen> createState() => _EventDetailScreenState();
}

class _EventDetailScreenState extends State<EventDetailScreen> {
  /// The decline sheet opens at most once, also across rebuilds.
  late bool _declinePending = widget.openDecline;

  AppController get controller => widget.controller;

  /// A deep link can arrive before the first refresh: this waits until the
  /// event is loaded.
  void _offerDecline(TheaterEvent event) {
    _declinePending = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || event.response == 'no' || !event.addressedToMe) return;
      if (!controller.canDecline(event)) {
        showDone(
          context,
          controller.canRespondTo(event)
              ? 'Ab einer Stunde vor Beginn ist keine Absage mehr möglich. '
                    'Bitte melde dich direkt bei der Probenleitung.'
              : 'Für diesen Termin sind keine Rückmeldungen mehr möglich.',
        );
        return;
      }
      declineEvent(context, controller, event);
    });
  }

  // The frame follows only what its bar shows; the content listens itself.
  @override
  Widget build(BuildContext context) => VisibleListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final event = controller.eventById(widget.eventId);
      if (_declinePending && event != null) _offerDecline(event);
      return BuildOnChange(
        on: (
          event == null,
          event?.fromSlotPool,
          event?.startsAt == null,
          controller.user?.canManageEvents,
        ),
        builder: (context) => DesktopRouteFrame(
          controller: controller,
          selectedIndex: AppSection.schedule.index,
          child: event == null ? _missing() : _page(event),
        ),
      );
    },
  );

  Widget _missing() => Scaffold(
    appBar: AppBar(title: const Text('Termin')),
    body: FirstSyncPlaceholder(
      controller: controller,
      child: const EmptyState(
        icon: Icons.event_busy,
        title: 'Termin nicht verfügbar',
        message:
            'Der Termin wurde entfernt oder ist für dein Konto nicht sichtbar.',
      ),
    ),
  );

  Widget _page(TheaterEvent event) => Scaffold(
    appBar: AppBar(
      title: const Text('Termin'),
      actions: [
        ..._EventActions.of(
          controller,
          event,
          // A deleted event leaves nothing to show here.
          onDeleted: () => Navigator.of(context).pop(),
        ),
        const SizedBox(width: StageSpace.xs),
      ],
    ),
    body: VisibleListenableBuilder(
      listenable: controller,
      // Kept for the moment in which a deleted event closes the page.
      builder: (context, _) => EventDetailContent(
        controller: controller,
        event: controller.eventById(widget.eventId) ?? event,
      ),
    ),
  );
}

/// Editing (for those who may) and the calendar export: in the app bar of
/// the page, beside the title where the event stands next to the list.
abstract final class _EventActions {
  static List<Widget> of(
    AppController controller,
    TheaterEvent event, {
    VoidCallback? onDeleted,
  }) {
    TheaterEvent current() => controller.eventById(event.id) ?? event;
    return [
      if (controller.user?.canManageEvents == true)
        Builder(
          builder: (context) => IconButton(
            tooltip: event.fromSlotPool
                ? 'Im Terminfinder öffnen'
                : 'Termin bearbeiten',
            onPressed: () async {
              final result = await editEvent(context, controller, current());
              if (result == EventEditorResult.deleted) onDeleted?.call();
            },
            icon: Icon(
              event.fromSlotPool
                  ? Icons.edit_calendar_outlined
                  : Icons.edit_outlined,
            ),
          ),
        ),
      Builder(
        builder: (context) => IconButton(
          tooltip: 'In Kalender übernehmen',
          onPressed: event.startsAt == null
              ? null
              : () => runAction(context, () => exportEvent(context, current())),
          icon: const Icon(Icons.ios_share),
        ),
      ),
    ];
  }
}

/// The same event controls used by the route and desktop selection. Every
/// part is built again only when something it shows has changed.
class EventDetailContent extends StatelessWidget {
  const EventDetailContent({
    super.key,
    required this.controller,
    required this.event,
    this.embedded = false,
  });
  final AppController controller;
  final TheaterEvent event;

  /// Beside the list, without an app bar of its own.
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final now = controller.now;
    // What the running clock changes, as far as the page shows it.
    final phase = (
      eventIsPast(event, now),
      eventMarker(event, now),
      controller.canRespondTo(event),
      controller.canDecline(event),
      now.year,
    );
    return BuildOnChange(
      on: (
        event,
        embedded,
        controller.dataVersion,
        controller.user,
        controller.scripts[event.productionId],
        phase,
      ),
      builder: _content,
    );
  }

  Widget _content(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final margin = embedded ? StageSpace.xl : StageSpace.page(context);
      final free = constraints.maxWidth - Breakpoints.readableWidth;
      final side = free > 0 ? free / 2 + margin : margin;
      return ListView(
        primary: false,
        padding: EdgeInsets.fromLTRB(side, StageSpace.s, side, StageSpace.xxl),
        children: [
          if (event.cancelled) _cancelled(),
          _head(),
          const SizedBox(height: StageSpace.l),
          _facts(),
          ..._response(),
          if (event.declineReason.isNotEmpty && !event.fromSlotPool)
            Padding(
              padding: const EdgeInsets.only(top: StageSpace.s),
              child: Text(
                'Dein Absagegrund: ${event.declineReason}',
                style: StageText.note.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          if (event.description.isNotEmpty) ...[
            const SectionHead('Beschreibung'),
            _Description(event.description),
          ],
          if (event.productionId != null) _script(),
          if (controller.user?.canManageEvents == true)
            EventLeadSection(controller: controller, event: event),
        ],
      );
    },
  );

  /// Says that the event is called off, with the reason if one was given
  /// and, for those managing events, who called it off.
  Widget _cancelled() {
    final by =
        controller.user?.canManageEvents == true && event.cancelledBy != null
        ? controller.memberById(event.cancelledBy!)?.name
        : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: StageSpace.l),
      child: NoticeBar(
        'Dieser Termin ist abgesagt',
        key: const ValueKey('event-cancelled-notice'),
        tone: NoticeTone.error,
        icon: Icons.event_busy_outlined,
        detail: [
          if (event.cancelReason.isNotEmpty) 'Grund: ${event.cancelReason}',
          'Eine Rückmeldung ist nicht mehr nötig.',
          if (by != null) 'Abgesagt von $by',
        ].join('\n'),
      ),
    );
  }

  Widget _head() {
    final now = controller.now;
    final marker = eventMarker(event, now), past = eventIsPast(event, now);
    return BuildOnChange(
      on: (
        event.title,
        event.kind,
        event.cancelled,
        event.inSeries,
        event.addressedToMe,
        event.autoAccept,
        event.fromSlotPool,
        event.startsAt == null,
        marker,
        past,
        embedded,
        controller.user?.canManageEvents,
      ),
      builder: (context) {
        final muted = Theme.of(context).colorScheme.onSurfaceVariant;
        final title = Semantics(
          header: true,
          child: Text(
            event.title,
            style: cancelledTitle(
              event,
              StageText.detail.copyWith(
                color: event.cancelled
                    ? muted
                    : Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (embedded)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: StageSpace.s),
                      child: title,
                    ),
                  ),
                  ..._EventActions.of(controller, event),
                ],
              )
            else
              title,
            const SizedBox(height: StageSpace.s),
            Wrap(
              spacing: StageSpace.s,
              runSpacing: StageSpace.s,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (event.cancelled) const CancelledPill(),
                EventKindPill(event.kind),
                if (marker != null) EventMarker(marker),
                if (event.inSeries)
                  Tooltip(
                    message: 'Serientermin',
                    child: StatePill('Serie', color: muted, icon: Icons.repeat),
                  ),
                if (past)
                  StatePill('Vorbei', color: muted, icon: Icons.history),
                if (!event.addressedToMe) const NotInvitedPill(),
                if (event.autoAccept && !event.fromSlotPool)
                  StatePill(
                    'Alle gelten als zugesagt',
                    color: muted,
                    icon: Icons.how_to_reg_outlined,
                  ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _facts() {
    final when = eventWhen(event, controller.now);
    // Who is invited; shown for every event, also for ensembles only.
    final label = controller.audienceLabel(
      event.roleIds,
      event.personIds,
      event.productionIds,
    );
    final audience = 'Für ${label == 'Alle' ? 'alle' : label}';
    return BuildOnChange(
      on: (when, event.place, audience),
      builder: (_) =>
          EventFacts(when: when, place: event.place, audience: audience),
    );
  }

  List<Widget> _response() {
    if (event.cancelled) return const [];
    if (event.fromSlotPool) {
      return [
        const SizedBox(height: StageSpace.xl),
        SlotEventNotice(controller: controller, event: event),
      ];
    }
    if (!event.addressedToMe) {
      return [
        const SizedBox(height: StageSpace.l),
        RowSheet(
          children: [
            SheetRow(
              icon: Icons.person_off_outlined,
              title: 'Du bist nicht eingeladen',
              subtitle: controller.user?.isAdmin == true
                  ? 'Der Termin richtet sich an andere. Du siehst ihn, weil du Admin bist.'
                  : 'Der Termin richtet sich an andere. Du siehst ihn, weil du Termine verwaltest.',
            ),
          ],
        ),
      ];
    }
    return [
      BuildOnChange(
        key: ValueKey(event.id),
        on: (
          event.title,
          event.startsAt,
          event.endsAt,
          event.locked,
          event.response,
          event.declineReason,
          event.expectedArrivalAt,
          event.autoAccept,
          event.implicitYes,
          controller.canRespondTo(event),
          controller.canDecline(event),
          controller.responsePending(event.id),
        ),
        builder: (_) => Padding(
          padding: const EdgeInsets.only(top: StageSpace.xl),
          child: RsvpPanel(controller: controller, event: event),
        ),
      ),
    ];
  }

  Widget _script() {
    final subtitle = _scriptLine();
    final first = scenesInOrder(
      controller.scripts[event.productionId!],
      event.sceneIds,
      numbers: controller.productionById(event.productionId!)?.sceneNumbers,
    ).firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(top: StageSpace.xl),
      child: BuildOnChange(
        on: (event.productionId, first, subtitle),
        builder: (context) => RowSheet(
          children: [
            SheetRow(
              icon: Icons.menu_book_outlined,
              title: 'Zum Drehbuch',
              subtitle: subtitle,
              onTap: () => openPage(
                context,
                ScriptReaderScreen(
                  controller: controller,
                  productionId: event.productionId!,
                  initialSceneId: first,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The planned scenes, a single one with its title once the script is
  /// there, and the play.
  String _scriptLine() {
    final id = event.productionId!, ids = event.sceneIds.toSet();
    final script = controller.scripts[id];
    final production = controller.productionById(id);
    final name = ids.length != 1
        ? null
        : script?.scenes.where((s) => s.id == ids.single).firstOrNull?.title;
    final scenes = [
      ?scenesLabel(script, ids, numbers: production?.sceneNumbers),
      if (name != null && name.isNotEmpty) '„$name“',
    ].join(' ');
    return [
      if (scenes.isNotEmpty) scenes,
      production?.title ?? 'Die verknüpfte Produktion öffnen',
    ].join(' · ');
  }
}

/// The text members may want to copy from.
class _Description extends StatelessWidget {
  const _Description(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => SelectableText(
    text,
    style: Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.45),
  );
}

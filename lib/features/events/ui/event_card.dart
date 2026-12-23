import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../app/theme/stage_tokens.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/format.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets/row_sheet.dart';
import '../../../shared/widgets/whole_words.dart';
import '../domain/event_dates.dart';
import '../domain/event_format.dart';
import '../domain/event_types.dart';
import 'event_detail_screen.dart';
import 'event_style.dart';
import 'rsvp/rsvp_bar.dart';
import 'rsvp/rsvp_status_badge.dart';

void openEvent(BuildContext context, AppController controller, String id) =>
    openPage(context, EventDetailScreen(controller: controller, eventId: id));

/// An event as a row of a `RowSheet` or `SliverRowSheet`: date, title, time
/// and place, and the own response on the right. Looks the same everywhere.
///
/// While [answering] the three answers show below the row. [onAnswer] makes
/// „Antworten“ a button of its own, e.g. to set [answering]; without it the
/// whole row just opens the event.
class EventRow extends StatelessWidget {
  const EventRow({
    super.key,
    required this.event,
    required this.controller,
    this.isNext = false,
    this.answering = false,
    this.onAnswer,
    this.onAnswered,
    this.onTap,
    this.selected = false,
  });
  final TheaterEvent event;
  final AppController controller;

  /// Marks the chronologically next event of the whole plan.
  final bool isNext;
  final bool answering;
  final VoidCallback? onAnswer;

  /// Called right before an answer given below the row is sent.
  final VoidCallback? onAnswered;

  /// Opens the event when not set.
  final VoidCallback? onTap;

  /// The row whose event is shown next to the list.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final now = controller.now;
    final past = eventIsPast(event, now);
    // Past and cancelled events stay readable but step back behind what is
    // still ahead: in colour only, a translucent layer per row is expensive.
    final quiet = past || event.cancelled;
    final marker = eventMarker(event, now, isNext: isNext);
    final place = event.cancelled && event.cancelReason.isNotEmpty
        ? event.cancelReason
        : event.place;
    final open =
        !past &&
        !event.cancelled &&
        event.addressedToMe &&
        event.response == 'open' &&
        !event.implicitYes &&
        controller.canRespondTo(event);
    // The date stays, so the state has to make room for the title.
    final bare = rowsWithoutIcons(context);
    final line = [
      eventTimeShort(event),
      if (place.isNotEmpty) place,
    ].join(' · ');
    return SheetRow(
      leading: EventDateBlock(event, quiet: quiet),
      title: event.title,
      strong: true,
      titleStyle: quiet
          ? cancelledTitle(event, TextStyle(color: scheme.onSurfaceVariant))
          : null,
      subtitle: line,
      subtitleWidget: Text.rich(
        TextSpan(
          children: [
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 5),
                child: Icon(
                  eventKindIcon(event.kind),
                  size: 14,
                  color: quiet
                      ? scheme.onSurfaceVariant
                      : eventAccent(context, event),
                  semanticLabel: eventTypeLabel(event.kind),
                ),
              ),
            ),
            if (marker != null)
              TextSpan(
                text: '$marker · ',
                style: TextStyle(
                  color: scheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            TextSpan(text: line),
          ],
        ),
        maxLines: StageText.isLarge(context) ? null : 1,
        overflow: StageText.isLarge(context) ? null : TextOverflow.ellipsis,
        style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
      ),
      trailing: open && answering
          ? const SizedBox.shrink()
          : EventStatus(
              event: event,
              controller: controller,
              onAnswer: open ? onAnswer : null,
            ),
      stackTrailing: EventStatus.isLabel(event, controller) || bare,
      below: open && answering
          ? RsvpBar(event: event, controller: controller, onAnswer: onAnswered)
          : null,
      selected: selected,
      onTap: onTap ?? () => openEvent(context, controller, event.id),
    );
  }
}

/// The state of an event for the member, on the right of its row: the own
/// response, „Antworten“ while it is open, or why there is none.
class EventStatus extends StatelessWidget {
  const EventStatus({
    super.key,
    required this.event,
    required this.controller,
    this.onAnswer,
  });
  final TheaterEvent event;
  final AppController controller;
  final VoidCallback? onAnswer;

  /// Whether the state is a label rather than a mere icon.
  static bool isLabel(TheaterEvent event, AppController controller) =>
      event.cancelled ||
      !event.addressedToMe ||
      const ['open', 'late'].contains(displayResponse(event));

  @override
  Widget build(BuildContext context) {
    if (event.cancelled) return const CancelledPill();
    if (!event.addressedToMe) return const NotInvitedPill();
    final past = eventIsPast(event, controller.now);
    final status = displayResponse(event);
    return RsvpStatusBadge(
      status: status,
      expectedArrivalAt: event.expectedArrivalAt,
      // Everything past is closed: the lock would tell nothing there.
      locked: responsesClosed(controller, event) && (!past || status == 'open'),
      emphasizeOpen: !past && !event.fromSlotPool,
      // On a line of its own the icon alone would say too little.
      showLabel: status == 'open' || rowsWithoutIcons(context),
      onAnswer: onAnswer,
    );
  }
}

/// Day and weekday on a 44 block in the colour of the event's kind; filled
/// for performances and dress rehearsals.
class EventDateBlock extends StatelessWidget {
  const EventDateBlock(this.event, {super.key, this.quiet = false});
  final TheaterEvent event;

  /// Without colour, for past and cancelled events.
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final start = event.startsAt;
    final (:fill, :foreground) = quiet
        ? StageTheme.tintedLabel(
            StageTheme.neutralTone.of(brightness),
            brightness,
          )
        : switch (event.kind) {
            'performance' => (
              fill: StageTheme.orangeDeep,
              foreground: Colors.white,
            ),
            'dress' => (
              fill: StageTheme.violetTone.light,
              foreground: Colors.white,
            ),
            _ => StageTheme.tintedLabel(
              eventKindColor(event.kind, dark: brightness == Brightness.dark),
              brightness,
            ),
          };
    return Semantics(
      label: eventDate(event),
      excludeSemantics: true,
      child: Container(
        width: SheetRow.leadingSize,
        constraints: const BoxConstraints(minHeight: SheetRow.leadingSize),
        alignment: Alignment.center,
        // Shows only once large text makes the block taller.
        padding: const EdgeInsets.symmetric(vertical: StageSpace.xs),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: StageRadius.controlAll,
        ),
        // The block keeps its width: its text grows with the system size
        // only as far as two digits fit.
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.6,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                start == null ? '–' : Fmt.two(start.day),
                style: StageText.section.copyWith(
                  color: foreground,
                  height: 1.1,
                  letterSpacing: 0,
                ),
              ),
              Text(
                start == null ? 'offen' : Fmt.weekday(start),
                style: StageText.small.copyWith(color: foreground, height: 1.1),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A single [EventRow] on its own card, for screens that still list events
/// one card each. New lists put [EventRow]s on one shared sheet.
class EventCard extends StatelessWidget {
  const EventCard({
    super.key,
    required this.event,
    required this.controller,
    this.isNext = false,
  });
  final TheaterEvent event;
  final AppController controller;

  /// Marks the chronologically next event of the whole plan.
  final bool isNext;

  @override
  Widget build(BuildContext context) => RowSheet(
    children: [EventRow(event: event, controller: controller, isNext: isNext)],
  );
}

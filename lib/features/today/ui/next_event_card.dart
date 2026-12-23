import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../shared/widgets.dart';
import '../../events/events.dart';

/// 'Heute', 'Morgen' or 'Do. 31. Dez.'
String relativeDay(DateTime day, DateTime now) {
  final today = now.toLocal();
  // In UTC every day has 24 hours.
  final days = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
  return switch (days) {
    0 => 'Heute',
    1 => 'Morgen',
    _ => Fmt.shortDate.format(day),
  };
}

/// When [event] takes place, seen from [now]: 'Morgen, 19:00–21:00' or, once
/// it has begun, 'Läuft gerade · bis 21:00'.
String relativeTime(TheaterEvent event, DateTime now) {
  final start = event.startsAt, end = event.endsAt;
  if (start == null) {
    return event.time.isEmpty
        ? 'Datum noch offen'
        : 'Datum noch offen, ${event.time}';
  }
  if (end != null && eventIsRunning(event, now)) {
    final until = relativeDay(end, now);
    return until == 'Heute'
        ? 'Läuft gerade · bis ${Fmt.time(end)}'
        : 'Läuft gerade · bis $until, ${Fmt.time(end)}';
  }
  return '${relativeDay(start, now)}, ${eventTimeShort(event)}';
}

/// The next event of the person: the answer in place, the whole head opens
/// the event and the last row the script to rehearse.
class NextEventCard extends StatefulWidget {
  const NextEventCard({
    super.key,
    required this.event,
    required this.controller,
    required this.now,
    required this.open,
    this.waiting = false,
    this.scriptLabel,
    this.onScript,
  });
  final TheaterEvent event;
  final AppController controller;
  final DateTime now;

  /// Whether the event still waits for an answer.
  final bool open;

  /// The given answer could not be sent yet.
  final bool waiting;

  /// The last row, e.g. 'Drehbuch · Szenen 1, 3, 4'; none without a script.
  final String? scriptLabel;
  final VoidCallback? onScript;

  @override
  State<NextEventCard> createState() => _NextEventCardState();
}

class _NextEventCardState extends State<NextEventCard> {
  /// The three answers show again below the given one.
  bool _changing = false;

  @override
  void didUpdateWidget(NextEventCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final event = widget.event, before = oldWidget.event;
    // Not when an answer is tapped: „Kann nicht“ asks for the reason first
    // and needs the buttons to stay until then.
    if (event.id != before.id ||
        event.response != before.response ||
        event.expectedArrivalAt != before.expectedArrivalAt) {
      _changing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final event = widget.event, controller = widget.controller;
    return SpotlightCard(
      key: ValueKey(widget.open ? 'today-next-open' : 'today-next-compact'),
      eyebrow: relativeTime(event, widget.now),
      title: event.title,
      subtitle: [
        eventTypeLabel(event.kind),
        event.place.isEmpty ? 'Ort folgt' : event.place,
      ].join(' · '),
      subtitleIcon: eventKindIcon(event.kind),
      subtitleIconColor: eventKindColor(event.kind, dark: true),
      ticket: event.kind == 'performance',
      onTap: () => openEvent(context, controller, event.id),
      footer: widget.scriptLabel == null
          ? null
          : SpotlightLink(
              widget.scriptLabel!,
              icon: Icons.menu_book_outlined,
              onTap: widget.onScript,
            ),
      child: widget.open
          ? RsvpBar(event: event, controller: controller, onDark: true)
          : _answered(context),
    );
  }

  /// One line with the given answer, as high as the three buttons before.
  Widget _answered(BuildContext context) {
    final event = widget.event, controller = widget.controller;
    final (icon, text) = _state(event, controller);
    final change = controller.canRespondTo(event)
        ? TextButton(
            style: TextButton.styleFrom(
              foregroundColor: StageTheme.onInkAccent,
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: StageSpace.s),
            ),
            onPressed: () => setState(() => _changing = !_changing),
            child: Text(_changing ? 'Schließen' : 'Ändern'),
          )
        : null;
    final large = StageText.isLarge(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              Icon(
                icon,
                size: 22,
                color: responseColor(displayResponse(event), dark: true),
              ),
              const SizedBox(width: StageSpace.s),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      text,
                      style: StageText.button.copyWith(color: Colors.white),
                    ),
                    if (widget.waiting)
                      Text(
                        'Auf diesem Gerät vorgemerkt',
                        style: StageText.note.copyWith(
                          color: SpotlightCard.muted,
                        ),
                      ),
                    if (large) ?change,
                  ],
                ),
              ),
              if (!large) ?change,
            ],
          ),
        ),
        if (_changing && change != null) ...[
          const SizedBox(height: StageSpace.xs),
          RsvpBar(event: event, controller: controller, onDark: true),
        ],
      ],
    );
  }

  static (IconData, String) _state(
    TheaterEvent event,
    AppController controller,
  ) {
    final arrival = event.expectedArrivalAt;
    return switch (event.response) {
      _ when event.implicitYes => (
        Icons.event_available_outlined,
        'Du bist eingeplant',
      ),
      'yes' => (Icons.thumb_up_alt, 'Du bist dabei'),
      'late' => (
        Icons.schedule,
        arrival == null
            ? 'Du kommst später'
            : 'Du kommst später · ab ${Fmt.time(arrival)}',
      ),
      'no' => (Icons.thumb_down_alt, 'Du bist nicht dabei'),
      _ when event.fromSlotPool => (
        Icons.event_available_outlined,
        'Zeitfenster gebucht',
      ),
      _ when !controller.canRespondTo(event) => (
        Icons.lock_outline,
        'Rückmeldung geschlossen',
      ),
      _ => (Icons.help_outline, 'Rückmeldung offen'),
    };
  }
}

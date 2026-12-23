import 'package:flutter/material.dart';

import '../../../app/theme/stage_tokens.dart';
import '../../../core/models.dart';
import '../../../shared/format.dart';
import '../../../shared/widgets/row_sheet.dart';
import '../domain/event_format.dart';
import 'event_place.dart';

/// Date and time in one line: 'Dienstag, 5. Januar · 18:00–21:00 Uhr'. The
/// year appears when it is not the current one, the last day when the event
/// goes on for longer than a night.
String eventWhen(TheaterEvent event, DateTime now) {
  final start = event.startsAt, end = event.endsAt;
  if (start == null) return '${eventDate(event)} · ${eventTime(event)}';
  final date = start.year == now.year ? Fmt.weekdayDate : Fmt.weekdayDateYear;
  if (event.time.isEmpty &&
      end != null &&
      end.difference(start) >= const Duration(hours: 18) &&
      !DateUtils.isSameDay(start, end)) {
    return '${date.format(start)}, ${Fmt.time(start)} Uhr bis '
        '${date.format(end)}, ${Fmt.time(end)} Uhr';
  }
  // "Uhr" does not stand on a line of its own.
  final time = eventTime(event).replaceFirst(' Uhr', '\u00a0Uhr');
  return '${date.format(start)} · $time';
}

/// When, where and for whom, on one sheet.
class EventFacts extends StatelessWidget {
  const EventFacts({
    super.key,
    required this.when,
    required this.place,
    required this.audience,
  });
  final String when, place, audience;

  @override
  Widget build(BuildContext context) => RowSheet(
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: StageSpace.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            EventFact(Icons.schedule, when),
            EventPlaceRow(place),
            _Audience(audience),
          ],
        ),
      ),
    ],
  );
}

/// One line of [EventFacts]: an icon, the text and what goes with it.
class EventFact extends StatelessWidget {
  const EventFact(
    this.icon,
    this.text, {
    super.key,
    this.maxLines,
    this.trailing,
  });
  final IconData icon;
  final String text;
  final int? maxLines;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // With large text the label goes below, for whole words in both.
    final stacked = trailing != null && StageText.isLarge(context);
    final label = Text(
      text,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
      style: StageText.row.copyWith(fontSize: 15, color: scheme.onSurface),
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: StageSpace.l,
          vertical: StageSpace.s,
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: scheme.onSurfaceVariant),
            const SizedBox(width: StageSpace.m),
            Expanded(
              child: stacked
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [label, trailing!],
                    )
                  : label,
            ),
            if (!stacked) ?trailing,
          ],
        ),
      ),
    );
  }
}

/// Who is invited; a long list of names opens with a tap.
class _Audience extends StatefulWidget {
  const _Audience(this.text);
  final String text;
  @override
  State<_Audience> createState() => _AudienceState();
}

class _AudienceState extends State<_Audience> {
  bool _all = false;

  /// About three lines on a phone.
  static const _long = 100;

  @override
  Widget build(BuildContext context) {
    if (widget.text.length <= _long) {
      return EventFact(Icons.group_outlined, widget.text);
    }
    return Semantics(
      button: true,
      expanded: _all,
      child: InkWell(
        borderRadius: StageRadius.controlAll,
        onTap: () => setState(() => _all = !_all),
        child: EventFact(
          Icons.group_outlined,
          widget.text,
          maxLines: _all ? null : 2,
          trailing: Icon(_all ? Icons.expand_less : Icons.expand_more),
        ),
      ),
    );
  }
}

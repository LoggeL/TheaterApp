import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../../../../core/app_controller.dart';
import '../../../../core/models.dart';
import '../../../../shared/format.dart';
import '../../domain/event_format.dart';
import '../event_style.dart';

/// The own response to an event: a thumb, a calendar for the implicit yes, a
/// clock with the arrival time, or „Antworten“ while it is still open.
class RsvpStatusBadge extends StatelessWidget {
  const RsvpStatusBadge({
    super.key,
    required this.status,
    this.expectedArrivalAt,
    this.locked = false,
    this.onDark = false,
    this.emphasizeOpen = false,
    this.showLabel = false,
    this.onAnswer,
  });

  /// A response, or 'auto' for the implicit yes of an auto-accepted event
  /// (see [displayResponse]).
  final String status;
  final DateTime? expectedArrivalAt;
  final bool locked, onDark;

  /// Shows an open, still answerable response as „Antworten“.
  final bool emphasizeOpen;

  /// Spells out a response that is otherwise an icon only: 'Zugesagt',
  /// 'Offen', 'Geschlossen' once responses are closed, 'Eingeplant'.
  final bool showLabel;

  /// Makes „Antworten“ a button; otherwise a tap goes to what is below.
  final VoidCallback? onAnswer;

  static const double _height = 32;

  @override
  Widget build(BuildContext context) {
    final brightness = onDark ? Brightness.dark : Theme.of(context).brightness;
    if (emphasizeOpen && status == 'open' && !locked) {
      return _answer(context, brightness);
    }
    final arrival = status == 'late' && expectedArrivalAt != null
        ? Fmt.time(expectedArrivalAt!.toLocal())
        : null;
    final short = switch (status) {
      'late' => arrival ?? 'Später',
      'auto' when showLabel => 'Eingeplant',
      'open' when showLabel => locked ? 'Geschlossen' : 'Offen',
      'yes' || 'no' when showLabel => statusText(status),
      _ => null,
    };
    final label = [
      switch (status) {
        'open' => 'Rückmeldung offen',
        'auto' => 'Eingeplant',
        _ => statusText(status),
      },
      if (status == 'late') arrival ?? 'Uhrzeit offen',
      if (locked) 'Rückmeldung geschlossen',
    ].join(' · ');
    final icon = switch (status) {
      'yes' => Icons.thumb_up_alt,
      'no' => Icons.thumb_down_alt,
      'late' => Icons.schedule,
      'auto' => Icons.event_available_outlined,
      _ => locked ? Icons.lock_outline : Icons.help_outline,
    };
    final (:fill, foreground: color) = StageTheme.tintedLabel(
      responseColor(status, dark: brightness == Brightness.dark),
      brightness,
    );
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: short == null ? 22 : 16, color: color),
        if (short != null) ...[
          const SizedBox(width: 5),
          Flexible(
            child: Text(short, style: StageText.chip.copyWith(color: color)),
          ),
        ],
        if (locked && status != 'open') ...[
          const SizedBox(width: 4),
          Icon(Icons.lock_outline, size: 12, color: color),
        ],
      ],
    );
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        label: label,
        excludeSemantics: true,
        child: short == null
            ? ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: _height,
                  minHeight: _height,
                ),
                child: content,
              )
            : _pill(fill, content),
      ),
    );
  }

  Widget _pill(Color fill, Widget child) => DecoratedBox(
    decoration: BoxDecoration(
      color: fill,
      borderRadius: StageRadius.controlAll,
    ),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _height),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: child,
      ),
    ),
  );

  Widget _answer(BuildContext context, Brightness brightness) {
    final foreground = StageTheme.onSelectedTint(brightness);
    final fill = StageTheme.selectedTint(brightness);
    final text = Text(
      'Antworten',
      style: StageText.chip.copyWith(color: foreground),
    );
    if (onAnswer == null) {
      return Semantics(
        label: 'Rückmeldung offen',
        excludeSemantics: true,
        child: _pill(
          fill,
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [Flexible(child: text)],
          ),
        ),
      );
    }
    return Semantics(
      label: 'Rückmeldung offen',
      child: TextButton(
        style: TextButton.styleFrom(
          backgroundColor: fill,
          foregroundColor: foreground,
          minimumSize: const Size(44, 36),
          padding: const EdgeInsets.symmetric(horizontal: StageSpace.m),
          shape: const RoundedRectangleBorder(
            borderRadius: StageRadius.controlAll,
          ),
          // Taps count on 48 around the button.
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
        onPressed: onAnswer,
        child: text,
      ),
    );
  }
}

/// Whether the badge shows a lock. Slot pool events have no responses at
/// all; their attendance follows the booking, so no lock is shown.
bool responsesClosed(AppController controller, TheaterEvent event) =>
    !event.fromSlotPool && !controller.canRespondTo(event);

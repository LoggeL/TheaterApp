import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../../../../core/app_controller.dart';
import '../../../../core/models.dart';
import '../../../../shared/feedback.dart';
import '../../../../shared/format.dart';
import '../../../../shared/widgets/spotlight_card.dart';
import '../event_style.dart';
import 'rsvp_actions.dart';

/// Asks for the expected arrival of a late member; see [pickLateArrival].
typedef ArrivalPicker =
    Future<LateArrival?> Function(BuildContext context, TheaterEvent event);

Future<LateArrival?> _pickArrival(BuildContext context, TheaterEvent event) =>
    pickLateArrival(context, event, initial: event.expectedArrivalAt);

/// The three answers to an event side by side, 48 high; below each other
/// from a text scale of 1.3 on. All three look the same until one is given.
/// Draws only: see [RsvpBar] for the one that also sends the answer.
class RsvpChoices extends StatelessWidget {
  const RsvpChoices({
    super.key,
    this.selected,
    this.implicit = false,
    this.onDark = false,
    required this.onYes,
    required this.onLate,
    required this.onNo,
  });

  /// 'yes', 'late' or 'no'; anything else selects nothing.
  final String? selected;

  /// The selected yes was not given by the member („automatisch“).
  final bool implicit;

  /// On the dark card.
  final bool onDark;

  /// An answer without a callback is shown as unavailable.
  final VoidCallback? onYes, onLate, onNo;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    role: SemanticsRole.radioGroup,
    label: 'Bist du dabei?',
    child: LayoutBuilder(builder: _layout),
  );

  Widget _layout(BuildContext context, BoxConstraints constraints) {
    // The longest word of a label, „später“ or „automatisch“: it is never
    // broken. Without room for it beside the icon, the icon goes above.
    final word = MediaQuery.textScalerOf(context).scale(implicit ? 66 : 46);
    final button = (constraints.maxWidth - 2 * StageSpace.s) / 3;
    final stacked =
        StageText.isLarge(context) || button < word + 2 * RsvpChoice._side;
    final iconAbove = !stacked && button < word + RsvpChoice._beside;
    RsvpChoice choice(
      String status,
      String label,
      IconData icon,
      VoidCallback? onTap,
    ) => RsvpChoice(
      status: status,
      label: label,
      icon: icon,
      iconAbove: iconAbove,
      selected: selected == status,
      note: implicit && status == 'yes' && selected == 'yes'
          ? 'automatisch'
          : null,
      onDark: onDark,
      onTap: onTap,
    );
    final choices = [
      choice('yes', 'Bin dabei', Icons.thumb_up_alt, onYes),
      choice('late', 'Komme später', Icons.schedule, onLate),
      choice('no', 'Kann nicht', Icons.thumb_down_alt, onNo),
    ];
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, choice) in choices.indexed) ...[
            if (i > 0) const SizedBox(height: StageSpace.s),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: choice,
            ),
          ],
        ],
      );
    }
    // A label that wraps makes all three taller.
    return IntrinsicHeight(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, choice) in choices.indexed) ...[
              if (i > 0) const SizedBox(width: StageSpace.s),
              Expanded(child: choice),
            ],
          ],
        ),
      ),
    );
  }
}

/// One of the three exclusive answers, announced as a radio button. Only the
/// given answer is filled in a colour and carries an icon.
class RsvpChoice extends StatelessWidget {
  const RsvpChoice({
    super.key,
    required this.status,
    required this.label,
    required this.icon,
    this.iconAbove = false,
    this.selected = false,
    this.onDark = false,
    this.note,
    required this.onTap,
  });
  final String status, label;

  /// Shown on the given answer, so that it is not told by colour alone.
  final IconData icon;

  /// Above the label instead of beside it.
  final bool iconAbove;
  final bool selected, onDark;
  final String? note;
  final VoidCallback? onTap;

  static const double _side = 5, _iconSize = 18, _iconGap = 6;
  static const double _beside = 2 * _side + _iconSize + _iconGap;

  /// The calm plane of an answer that is not given. Flat instead of outlined:
  /// a thin rounded outline needs shader programs of its own. Warm on light
  /// ground, where grey would look unavailable.
  static Color plane({required bool dark, bool enabled = true}) => dark
      ? Colors.white.withValues(alpha: enabled ? .14 : .07)
      : enabled
      ? StageTheme.orange.withValues(alpha: .26)
      : StageTheme.ink.withValues(alpha: .07);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = onDark || theme.brightness == Brightness.dark;
    final enabled = onTap != null;
    final (background, foreground) = selected
        ? onDark
              ? (Colors.white, StageTheme.ink)
              : (
                  responseColor(status, dark: dark),
                  dark ? StageTheme.ink : Colors.white,
                )
        : (
            plane(dark: dark, enabled: enabled),
            enabled
                ? (onDark ? Colors.white : scheme.onSurface)
                : (onDark
                      ? StageTheme.neutralTone.dark
                      : scheme.onSurfaceVariant),
          );
    Widget content = Text(
      label,
      textAlign: TextAlign.center,
      // A wrapped label stays next to its icon.
      textWidthBasis: TextWidthBasis.longestLine,
      style: StageText.chip.copyWith(color: foreground),
    );
    if (note != null) {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          content,
          Text(
            note!,
            textAlign: TextAlign.center,
            style: StageText.small.copyWith(
              color: foreground,
              fontWeight: FontWeight.w400,
            ),
          ),
        ],
      );
    }
    if (selected) {
      final mark = Icon(icon, size: _iconSize, color: foreground);
      content = iconAbove
          ? Column(mainAxisSize: MainAxisSize.min, children: [mark, content])
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                mark,
                const SizedBox(width: _iconGap),
                Flexible(child: content),
              ],
            );
    }
    return Semantics(
      container: true,
      enabled: enabled,
      // The web app reads a checked radio out as chosen, but a selected
      // button only as the current one.
      checked: selected,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: background,
        shape: const RoundedRectangleBorder(
          borderRadius: StageRadius.controlAll,
        ),
        child: InkWell(
          borderRadius: StageRadius.controlAll,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: _side, vertical: 2),
            child: Center(widthFactor: 1, heightFactor: 1, child: content),
          ),
        ),
      ),
    );
  }
}

/// Answers an event in place: the three answers and what goes with them
/// (arrival time, reason for declining, errors). The same on the start page,
/// in the event list and on the dark card.
class RsvpBar extends StatefulWidget {
  const RsvpBar({
    super.key,
    required this.event,
    required this.controller,
    this.onDark = false,
    this.onAnswer,
    this.pickArrival = _pickArrival,
  });
  final TheaterEvent event;
  final AppController controller;

  /// On a [SpotlightCard].
  final bool onDark;

  /// Called right before an answer is sent, e.g. to keep the card in place
  /// while it collapses.
  final VoidCallback? onAnswer;

  /// Replaceable in tests, where the platform time picker is awkward.
  final ArrivalPicker pickArrival;
  @override
  State<RsvpBar> createState() => _RsvpBarState();
}

class _RsvpBarState extends State<RsvpBar> {
  bool _busy = false;

  // The event itself shows the new status. A successful answer has no
  // snackbar action that could change it again after the bar is gone.
  Future<void> _send(String status, {DateTime? arrival}) async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);
    final controller = widget.controller;
    final event = widget.event;
    widget.onAnswer?.call();
    setState(() => _busy = true);
    try {
      await controller.respond(event.id, status, expectedArrivalAt: arrival);
    } catch (e) {
      // The row may already have disappeared from the open responses.
      if (messenger.mounted) {
        messenger.showSnackBar(SnackBar(content: Text(userMessage(e))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _late() async {
    final event = widget.event;
    final start = event.startsAt, end = event.endsAt;
    DateTime? arrival;
    // Without a start or an end there is no window to pick a time in; the
    // arrival then simply stays open.
    if (start != null && end != null) {
      final picked = await widget.pickArrival(context, event);
      if (picked == null || !mounted) return;
      arrival = picked.arrival;
      if (arrival != null &&
          (!arrival.isAfter(start) || !arrival.isBefore(end))) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Die Ankunft muss zwischen ${Fmt.time(start)} und '
              '${Fmt.time(end)} Uhr liegen.',
            ),
          ),
        );
        return;
      }
    }
    await _send('late', arrival: arrival);
  }

  Future<void> _decline() async {
    if (_busy) return;
    widget.onAnswer?.call();
    await declineEvent(context, widget.controller, widget.event);
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final event = widget.event;
    final note = StageText.note.copyWith(
      color: widget.onDark
          ? SpotlightCard.muted
          : Theme.of(context).colorScheme.onSurfaceVariant,
    );
    // A cancelled event takes no answers; the row says so instead.
    if (event.cancelled) {
      return Text(
        'Termin abgesagt – keine Rückmeldung nötig.',
        key: const ValueKey('quick-rsvp-cancelled'),
        style: note,
      );
    }
    final canRespond = controller.canRespondTo(event);
    final canDecline = controller.canDecline(event);
    final answered = displayResponse(event);
    final choices = RsvpChoices(
      selected: answered == 'auto'
          ? 'yes'
          : hasResponse(answered)
          ? answered
          : null,
      implicit: answered == 'auto',
      onDark: widget.onDark,
      onYes: _busy || !canRespond ? null : () => _send('yes'),
      onLate: _busy || !canRespond ? null : _late,
      onNo: _busy || !canDecline ? null : _decline,
    );
    // Shortly before the start only confirming or arriving late is left.
    if (canDecline || !canRespond) return choices;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        choices,
        const SizedBox(height: StageSpace.s),
        Text(
          'Absage nicht mehr möglich – bitte melde dich direkt bei der '
          'Probenleitung.',
          style: note,
        ),
      ],
    );
  }
}

import 'package:flutter/material.dart';

import '../../../app/theme/stage_tokens.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../events/ui/rsvp/rsvp_actions.dart';
import '../../events/ui/rsvp/rsvp_bar.dart';

export '../../events/ui/rsvp/rsvp_bar.dart' show ArrivalPicker;

/// The [RsvpBar] on the start page: with its question on the dark card, bare
/// in a row.
class QuickRsvp extends StatelessWidget {
  const QuickRsvp({
    super.key,
    required this.event,
    required this.controller,
    this.dense = false,
    this.onAnswer,
    this.pickArrival = pickLateArrival,
  });
  final TheaterEvent event;
  final AppController controller;

  /// In a row on a light card instead of on the dark next-event card.
  final bool dense;

  /// See [RsvpBar.onAnswer].
  final VoidCallback? onAnswer;

  /// See [RsvpBar.pickArrival].
  final ArrivalPicker pickArrival;

  @override
  Widget build(BuildContext context) {
    final bar = RsvpBar(
      event: event,
      controller: controller,
      onDark: !dense,
      onAnswer: onAnswer,
      pickArrival: pickArrival,
    );
    if (dense || event.cancelled) return bar;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Bist du dabei?',
          style: StageText.button.copyWith(color: Colors.white),
        ),
        const SizedBox(height: StageSpace.s),
        bar,
      ],
    );
  }
}

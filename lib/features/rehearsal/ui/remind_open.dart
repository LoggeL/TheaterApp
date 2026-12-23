import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/nudges.dart';

/// Whether the open invitees of [event] can be reminded by push at all.
bool canRemindOpen(AppController controller, TheaterEvent event) =>
    !event.autoAccept &&
    controller.pushConfigured &&
    controller.canRespondTo(event);

/// Whether the server would refuse another reminder for [event] right now.
bool remindedJustNow(
  AppController controller,
  TheaterEvent event, [
  DateTime? lastReminded,
]) =>
    controller.supports('nudges') &&
    remindCoolingDown(lastReminded ?? event.lastRemindedAt, controller.now);

/// Asks before the push to the [people] without an answer goes out, naming
/// who will get it, sends it and reports the result. [onSending] tells while
/// it is on its way.
Future<void> remindOpenPeople(
  BuildContext context,
  AppController controller,
  TheaterEvent event,
  List<TheaterMember> people, {
  required ValueChanged<bool> onSending,
}) async {
  final open = people.length;
  const shown = 8;
  final names = [
    ...people.take(shown).map((m) => m.name),
    if (open > shown) 'und ${open - shown} weitere',
  ].join(', ');
  final confirmed = await confirmAction(
    context,
    title: 'Offene erinnern?',
    message:
        '${open == 1 ? 'Eine Person bekommt' : '$open Personen bekommen'} '
        'eine Push-Erinnerung an diesen Termin: $names.',
    confirmLabel: 'Erinnerung senden',
    scrollable: true,
  );
  if (!confirmed || !context.mounted) return;
  onSending(true);
  try {
    final result = await controller.performActionWithResult({
      'action': 'event.remindOpen',
      'eventId': event.id,
    });
    if (context.mounted) {
      final count = intValue(result.data?['recipients'], open);
      final who = count == 1 ? '1 Person' : '$count Personen';
      showDone(
        context,
        outcomeText(
          result.outcome,
          done: 'Erinnerung an $who gesendet.',
          queued:
              'Erinnerung an $who vorgemerkt – wird bei Verbindung gesendet.',
        ),
      );
    }
  } catch (e) {
    if (context.mounted) showProblem(context, e);
  } finally {
    onSending(false);
  }
}

import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../../../../core/app_controller.dart';
import '../../../../core/models.dart';
import '../../../../shared/feedback.dart';
import '../../../../shared/format.dart';
import '../../../../shared/widgets/row_sheet.dart';
import '../../domain/event_format.dart';
import '../event_style.dart';
import 'rsvp_actions.dart';
import 'rsvp_bar.dart';
import 'rsvp_status_badge.dart';

class RsvpPanel extends StatefulWidget {
  const RsvpPanel({super.key, required this.controller, required this.event});
  final AppController controller;
  final TheaterEvent event;
  @override
  State<RsvpPanel> createState() => _RsvpPanelState();
}

class _RsvpPanelState extends State<RsvpPanel> {
  bool _editingLate = false, _busy = false;
  DateTime? _arrival;

  /// Saves [status]; [done] confirms it, or [queued] while it waits in the
  /// outbox for a connection.
  Future<void> _save(String status, {String? done, String? queued}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final outcome = await widget.controller.respond(
        widget.event.id,
        status,
        expectedArrivalAt: status == 'late' ? _arrival : null,
      );
      if (mounted) setState(() => _editingLate = false);
      if (done != null && mounted) {
        showDone(
          context,
          outcomeText(outcome, done: done, queued: queued ?? done),
        );
      }
    } catch (e) {
      if (mounted) showProblem(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickTime() async {
    final picked = await pickLateArrival(
      context,
      widget.event,
      initial: _arrival,
    );
    if (picked == null || !mounted) return;
    setState(() => _arrival = picked.arrival);
  }

  // On ordinary events the answer becomes open. On auto-accepted ones
  // an absence or the decline cutoff can require an explicit yes instead.
  void _withdrawDecline() {
    final e = widget.event, start = e.startsAt;
    if (!e.autoAccept) {
      _save('open');
      return;
    }
    final absent =
        start != null &&
        widget.controller.absences.any((a) => a.coversDay(start));
    _save(
      widget.controller.canDecline(e) && !absent ? 'open' : 'yes',
      done: 'Du bist wieder eingeplant.',
      queued: 'Rücknahme vorgemerkt – wird bei Verbindung gesendet',
    );
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.event;
    final canRespond = widget.controller.canRespondTo(e);
    final canDecline = widget.controller.canDecline(e);
    final pending = widget.controller.responsePending(e.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          !canRespond
              ? 'Deine Rückmeldung'
              // Planned in means attending: an absence without a decline
              // row ends the implicit yes as well.
              : e.autoAccept && e.attending
              ? 'Du bist eingeplant'
              : 'Bist du dabei?',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: StageSpace.m),
        if (canRespond)
          RsvpChoices(
            // The implicit yes of an auto-accepted event shows as chosen.
            selected: _editingLate
                ? 'late'
                : e.implicitYes
                ? 'yes'
                : hasResponse(e.response)
                ? e.response
                : null,
            implicit: !_editingLate && e.implicitYes,
            onYes: _busy ? null : () => _save('yes'),
            onLate: _busy
                ? null
                : () => setState(() {
                    _editingLate = true;
                    _arrival = e.expectedArrivalAt;
                  }),
            onNo: _busy || !canDecline
                ? null
                : () => declineEvent(context, widget.controller, e),
          )
        else
          Row(
            children: [
              RsvpStatusBadge(
                status: displayResponse(e),
                expectedArrivalAt: e.expectedArrivalAt,
                locked: true,
              ),
              const SizedBox(width: StageSpace.s),
              // In words as well; the badge announces it already.
              Expanded(
                child: ExcludeSemantics(
                  child: Text(switch (displayResponse(e)) {
                    'open' => 'Keine Rückmeldung',
                    'auto' => 'Eingeplant',
                    final status => statusText(status),
                  }, style: StageText.row),
                ),
              ),
            ],
          ),
        if (!canRespond)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              e.locked
                  ? 'Rückmeldungen sind geschlossen.'
                  : 'Der Termin ist vorbei. Rückmeldungen sind geschlossen.',
            ),
          ),
        if (canRespond && !canDecline)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              'Ab einer Stunde vor Beginn ist keine Absage mehr möglich. '
              'Bitte melde dich direkt bei der Probenleitung.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (_editingLate && canRespond) ...[
          const SizedBox(height: 12),
          const Text('Voraussichtlich da ab'),
          const SizedBox(height: 8),
          if (e.startsAt == null || e.endsAt == null)
            Text(
              e.startsAt == null
                  ? 'Für diesen Termin steht noch keine Uhrzeit fest, '
                        'deshalb bleibt deine Ankunft offen.'
                  : 'Für diesen Termin ist keine Endzeit eingetragen, '
                        'deshalb bleibt deine Ankunft offen.',
              style: Theme.of(context).textTheme.bodySmall,
            )
          else
            RowSheet(
              children: [
                SheetRow(
                  icon: Icons.schedule,
                  title: _arrival == null
                      ? 'Uhrzeit optional'
                      : '${Fmt.time(_arrival!)} Uhr',
                  onTap: _pickTime,
                  trailing: _arrival == null
                      ? const Icon(Icons.edit_outlined)
                      : IconButton(
                          tooltip: 'Uhrzeit entfernen',
                          onPressed: () => setState(() => _arrival = null),
                          icon: const Icon(Icons.close),
                        ),
                ),
              ],
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : () => _save('late'),
            child: const Text('Späterkommen speichern'),
          ),
          TextButton(
            onPressed: _busy
                ? null
                : () => setState(() => _editingLate = false),
            child: const Text('Abbrechen'),
          ),
        ] else if (e.response == 'late') ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Theme.of(context).brightness == Brightness.dark
                  ? StageTheme.amberTone.dark.withValues(alpha: .12)
                  : const Color(0xFFFFE9BF).withValues(alpha: .35),
              borderRadius: StageRadius.sheetAll,
            ),
            child: Row(
              children: [
                Icon(
                  Icons.schedule,
                  color: responseColor(
                    'late',
                    dark: Theme.of(context).brightness == Brightness.dark,
                  ),
                  size: 30,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        e.expectedArrivalAt == null
                            ? 'Später · Uhrzeit offen'
                            : 'Voraussichtlich ${Fmt.time(e.expectedArrivalAt!)} Uhr',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 5),
                      Text(
                        pending
                            ? 'Auf diesem Gerät vorgemerkt'
                            : 'Rückmeldung gespeichert',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ] else if (e.implicitYes && canRespond)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              // A withdrawn decline waiting in the outbox is not saved yet.
              pending
                  ? 'Auf diesem Gerät vorgemerkt'
                  : 'Alle gelten als zugesagt. Kannst du nicht? Bitte absagen.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          )
        else if (e.response != 'open' && (canRespond || pending))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              pending
                  ? 'Auf diesem Gerät vorgemerkt'
                  : 'Rückmeldung gespeichert',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        // A commitment can only be cancelled through the decline sheet.
        if (!_editingLate &&
            e.response == 'no' &&
            (e.autoAccept ? canRespond : canDecline))
          TextButton(
            onPressed: _busy ? null : _withdrawDecline,
            child: const Text('Absage zurücknehmen'),
          ),
      ],
    );
  }
}

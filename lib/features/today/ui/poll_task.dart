import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../polls/ui/poll_detail_screen.dart';

/// The polls still waiting for a vote as one row of "Zu erledigen". Opened,
/// it shows the first of them to vote in right there.
class PollTask extends StatefulWidget {
  const PollTask({
    super.key,
    required this.poll,
    required this.count,
    required this.queued,
    required this.controller,
    required this.open,
    required this.onToggle,
    required this.onAllPolls,
    required this.onMultiVote,
    required this.onDone,
  });

  /// The first open poll, or the multiple-choice one being answered.
  final Poll poll;

  /// How many polls still wait for a vote.
  final int count;

  /// A vote in [poll] waits to be sent.
  final bool queued;
  final AppController controller;
  final bool open;
  final VoidCallback onToggle, onAllPolls;

  /// Called right before a multiple-choice vote, which leaves the poll here
  /// for further ticks; [onDone] ends that.
  final VoidCallback onMultiVote, onDone;

  @override
  State<PollTask> createState() => _PollTaskState();
}

class _PollTaskState extends State<PollTask> {
  /// Options whose votes are currently being sent.
  final Set<String> _sending = {};

  Future<void> _vote(String optionId) async {
    final poll = widget.poll;
    if (_sending.contains(optionId)) return;
    if (!poll.allowMultiple && _sending.isNotEmpty) return;
    // A cast single-choice vote moves the poll out of the open items, so the
    // confirmation goes through the captured messenger.
    final messenger = ScaffoldMessenger.of(context);
    if (poll.allowMultiple) widget.onMultiVote();
    setState(() => _sending.add(optionId));
    try {
      final outcome = await widget.controller.vote(poll.id, optionId);
      if (!poll.allowMultiple) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              outcomeText(
                outcome,
                done: 'Stimme gespeichert',
                queued: 'Stimme vorgemerkt – wird bei Verbindung gesendet',
              ),
            ),
          ),
        );
      }
    } catch (e) {
      if (messenger.mounted) {
        messenger.showSnackBar(SnackBar(content: Text(userMessage(e))));
      }
    } finally {
      if (mounted) setState(() => _sending.remove(optionId));
    }
  }

  Future<void> _details() async {
    await openPage(
      context,
      PollDetailScreen(controller: widget.controller, pollId: widget.poll.id),
    );
    if (mounted) widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final poll = widget.poll, open = widget.open;
    final several = widget.count > 1;
    final closes = poll.closesAt;
    final terms = [
      closes == null
          ? 'Ohne Frist'
          : 'Bis ${Fmt.dayMonthTime.format(closes.toLocal())}',
      poll.privacyLabel,
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetRow(
          icon: Icons.how_to_vote_outlined,
          title: several ? '${widget.count} offene Abstimmungen' : poll.title,
          titleMaxLines: 3,
          strong: true,
          subtitle: several ? poll.title : terms,
          trailing: Icon(
            open ? Icons.expand_less : Icons.expand_more,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          expanded: open,
          onTap: widget.onToggle,
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              StageSpace.m,
              0,
              StageSpace.m,
              StageSpace.s,
            ),
            child: _ballot(context, several ? terms : null),
          ),
      ],
    );
  }

  /// The question with its first answers; [terms] when the row above does
  /// not show them.
  Widget _ballot(BuildContext context, String? terms) {
    final poll = widget.poll;
    final scheme = Theme.of(context).colorScheme;
    final note = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (terms != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: StageSpace.xs),
            child: Text(terms, style: note),
          ),
        if (poll.allowMultiple)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: StageSpace.xs),
            child: Text('Du kannst mehrere Antworten wählen.', style: note),
          ),
        for (final option in poll.options.take(3))
          _PollChoice(
            option: option,
            multiple: poll.allowMultiple,
            selected: poll.selectedOptionIds.contains(option.id),
            busy: _sending.contains(option.id),
            onTap:
                (poll.allowMultiple
                    ? _sending.contains(option.id)
                    : _sending.isNotEmpty)
                ? null
                : () => _vote(option.id),
          ),
        if (poll.options.length > 3)
          Padding(
            padding: const EdgeInsets.all(StageSpace.xs),
            child: Text(
              '+ ${Fmt.count(poll.options.length - 3, 'weitere Antwort', 'weitere Antworten')}',
              style: note,
            ),
          ),
        if (widget.queued)
          Padding(
            padding: const EdgeInsets.all(StageSpace.xs),
            child: Text(
              'Deine Auswahl wird synchronisiert, sobald eine Verbindung '
              'besteht.',
              style: note,
            ),
          ),
        Wrap(
          children: [
            if (poll.hasVoted)
              TextButton(onPressed: widget.onDone, child: const Text('Fertig')),
            TextButton(
              onPressed: _details,
              child: const Text('Abstimmung öffnen'),
            ),
            if (widget.count > 1)
              TextButton(
                onPressed: widget.onAllPolls,
                child: const Text('Alle Abstimmungen'),
              ),
          ],
        ),
      ],
    );
  }
}

/// One answer: a tap votes.
class _PollChoice extends StatelessWidget {
  const _PollChoice({
    required this.option,
    required this.multiple,
    required this.selected,
    required this.busy,
    required this.onTap,
  });
  final PollOption option;
  final bool multiple, selected, busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    inMutuallyExclusiveGroup: !multiple,
    checked: selected,
    enabled: onTap != null,
    label: '${option.label}, ${Fmt.count(option.votes, 'Stimme', 'Stimmen')}',
    excludeSemantics: true,
    onTap: onTap,
    child: InkWell(
      borderRadius: StageRadius.controlAll,
      onTap: onTap,
      child: ConstrainedBox(
        // One tap votes: a full-size target avoids mis-taps.
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: StageSpace.xs,
            vertical: StageSpace.s,
          ),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 24,
                child: busy
                    ? const Padding(
                        padding: EdgeInsets.all(StageSpace.xs),
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        multiple
                            ? (selected
                                  ? Icons.check_box
                                  : Icons.check_box_outline_blank)
                            : selected
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        size: 22,
                        color: Theme.of(context).colorScheme.primary,
                      ),
              ),
              const SizedBox(width: StageSpace.m),
              Expanded(
                child: Text(
                  option.label,
                  style: StageText.row.copyWith(fontSize: 15),
                ),
              ),
              const SizedBox(width: StageSpace.m),
              Text(
                '${option.votes}',
                style: StageText.note.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

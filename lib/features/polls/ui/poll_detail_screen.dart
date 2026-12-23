import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/audience/audience_pickers.dart';
import '../../../shared/feedback.dart';
import '../../../shared/layout/content_width.dart';
import '../../../shared/navigation.dart';
import '../../../shared/nudges.dart';
import '../../../shared/widgets.dart';
import '../domain/poll_selectors.dart';
import 'poll_editor_screen.dart';
import 'widgets/linked_text.dart';
import 'widgets/poll_updates.dart';
import 'widgets/share_bar.dart';

class PollDetailScreen extends StatefulWidget {
  const PollDetailScreen({
    super.key,
    required this.controller,
    required this.pollId,
  });
  final AppController controller;
  final String pollId;
  @override
  State<PollDetailScreen> createState() => _PollDetailScreenState();
}

class _PollDetailScreenState extends State<PollDetailScreen> {
  bool _busy = false;
  final Set<String> _busyOptions = {};

  bool get _anyBusy => _busy || _busyOptions.isNotEmpty;

  Future<void> _vote(Poll poll, String id) async {
    if (_busy || _busyOptions.contains(id)) return;
    if (!poll.allowMultiple && _busyOptions.isNotEmpty) return;
    setState(() => _busyOptions.add(id));
    try {
      final outcome = await widget.controller.vote(poll.id, id);
      // Checkboxes and the inline sync status give feedback on each tap.
      if (mounted && !poll.allowMultiple) {
        showDone(
          context,
          outcomeText(
            outcome,
            done: 'Stimme gespeichert',
            queued: 'Stimme vorgemerkt – wird bei Verbindung gesendet',
          ),
        );
      }
    } catch (e) {
      if (mounted) showProblem(context, e);
    } finally {
      if (mounted) setState(() => _busyOptions.remove(id));
    }
  }

  /// Ends voting now, or opens it again: without a deadline or, on servers
  /// with `pollDelete`, with a new one.
  Future<void> _setClosed(Poll poll, bool closed) async {
    DateTime? closesAt;
    if (closed) {
      final confirmed = await confirmDestructive(
        context,
        title: 'Abstimmung beenden?',
        message:
            'Danach kann niemand mehr abstimmen. Du kannst sie später wieder öffnen.',
        confirmLabel: 'Beenden',
      );
      if (!confirmed) return;
    } else if (widget.controller.supports('pollDelete')) {
      final choice = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Abstimmung wieder öffnen?'),
          content: const Text(
            'Alle können wieder abstimmen. Ohne Frist läuft sie, bis du sie beendest.',
          ),
          actions: [
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context),
              child: const Text('Abbrechen'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, 'open'),
              child: const Text('Ohne Frist'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, 'deadline'),
              child: const Text('Neue Frist wählen'),
            ),
          ],
        ),
      );
      if (choice == null || !mounted) return;
      if (choice == 'deadline') {
        closesAt = await _pickDeadline();
        if (closesAt == null) return;
      }
    } else {
      final confirmed = await confirmAction(
        context,
        title: 'Abstimmung wieder öffnen?',
        message:
            'Die Frist wird entfernt. Alle können wieder abstimmen, bis du sie beendest.',
        confirmLabel: 'Wieder öffnen',
      );
      if (!confirmed) return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      final outcome = await widget.controller.performAction({
        'action': 'poll.close',
        'id': poll.id,
        'version': poll.version,
        'closed': closed,
        if (closesAt != null) 'closesAt': closesAt.toUtc().toIso8601String(),
      });
      if (mounted) {
        showDone(
          context,
          outcomeText(
            outcome,
            done: closed ? 'Abstimmung beendet' : 'Abstimmung wieder geöffnet',
            queued: closed
                ? 'Beenden vorgemerkt – wird bei Verbindung gesendet'
                : 'Wiedereröffnung vorgemerkt – wird bei Verbindung gesendet',
          ),
        );
      }
    } catch (e) {
      if (mounted) showProblem(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// A new deadline in the future, or null when the admin cancels.
  Future<DateTime?> _pickDeadline() async {
    final now = widget.controller.now;
    final initial = now.add(const Duration(days: 7));
    final date = await showDatePicker(
      context: context,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 730)),
      initialDate: initial,
      helpText: 'Neue Frist',
    );
    if (date == null || !mounted) return null;
    final time = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 20, minute: 0),
    );
    if (time == null || !mounted) return null;
    final picked = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    if (!picked.isAfter(widget.controller.now)) {
      showProblem(context, 'Die neue Frist muss in der Zukunft liegen.');
      return null;
    }
    return picked;
  }

  Future<void> _delete(Poll poll) async {
    final confirmed = await confirmDestructive(
      context,
      title: 'Abstimmung löschen?',
      message:
          'Die Abstimmung und alle Stimmen werden für alle entfernt. Das lässt sich nicht rückgängig machen.',
      confirmLabel: 'Löschen',
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      final outcome = await widget.controller.performAction({
        'action': 'poll.delete',
        'id': poll.id,
        'version': poll.version,
      });
      if (!mounted) return;
      showDone(
        context,
        outcomeText(
          outcome,
          done: 'Abstimmung gelöscht',
          queued: 'Löschen vorgemerkt – wird bei Verbindung gesendet',
        ),
      );
      Navigator.pop(context);
    } catch (e) {
      if (mounted) showProblem(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Pushes a reminder to everyone who may vote but has not yet.
  Future<void> _remind(Poll poll, int open) async {
    final confirmed = await confirmAction(
      context,
      title: 'Offene erinnern?',
      message:
          '${open == 1 ? 'Eine Person bekommt' : '$open Personen bekommen'} '
          'eine Push-Erinnerung an diese Abstimmung.',
      confirmLabel: 'Erinnerung senden',
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      final result = await widget.controller.performActionWithResult({
        'action': 'poll.remindOpen',
        'id': poll.id,
      });
      if (!mounted) return;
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
    } catch (e) {
      if (mounted) showProblem(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// "12 von 30 haben abgestimmt" and, while voting runs, the reminder.
  Widget _participation(AppController c, Poll poll, bool closed) {
    final eligible = poll.eligibleCount!,
        voted = poll.eligibleVotes ?? poll.totalVotes;
    final open = eligible - voted;
    final last = poll.lastRemindedAt;
    final note = StageText.note.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final coolingDown = c.supports('nudges') && remindCoolingDown(last, c.now);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHead('Beteiligung'),
        Text(
          '$voted von $eligible ${voted == 1 ? 'hat' : 'haben'} abgestimmt',
          style: note,
        ),
        if (c.supports('pollRemind') &&
            c.pushConfigured &&
            !closed &&
            open > 0) ...[
          const SizedBox(height: StageSpace.s),
          FilledButton.tonalIcon(
            onPressed: _busy || coolingDown ? null : () => _remind(poll, open),
            icon: const Icon(Icons.notifications_active_outlined),
            label: const Text('Offene erinnern'),
          ),
        ],
        if (last != null) ...[
          const SizedBox(height: StageSpace.xs),
          Text(lastRemindedLabel(last, poll.remindCount, c.now), style: note),
        ],
      ],
    );
  }

  List<Widget> _content(AppController c, Poll poll, bool closed) {
    final scheme = Theme.of(context).colorScheme;
    final note = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final addressed = pollAddressesUser(c, poll);
    final canVote = !closed && addressed;
    final end = poll.closesAt?.toLocal();
    final queued = c.outbox.any(
      (action) =>
          !action.failed &&
          action.payload['action'] == 'poll.vote' &&
          action.payload['pollId'] == poll.id,
    );
    return [
      WholeText(poll.title, style: Theme.of(context).textTheme.headlineMedium!),
      const SizedBox(height: StageSpace.m),
      _Fact(
        poll.privacyLabel,
        icon: poll.anonymous
            ? Icons.visibility_off_outlined
            : Icons.people_outline,
      ),
      const SizedBox(height: StageSpace.xs),
      _Fact(
        closed
            ? 'Abgeschlossen · ${poll.voteCountLabel}'
            : '${poll.voteCountLabel}${end == null ? '' : ' · Bis ${Fmt.dayMonthTime.format(end)}'}',
        icon: closed ? Icons.lock_outline : Icons.schedule,
      ),
      if (poll.hasAudience) ...[
        const SizedBox(height: StageSpace.xs),
        AudienceBadge(
          controller: c,
          roleIds: poll.roleIds,
          personIds: poll.personIds,
          productionIds: poll.productionIds,
        ),
      ],
      if (poll.description.isNotEmpty) ...[
        const SizedBox(height: StageSpace.l),
        LinkedText(
          poll.description,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
      ],
      const SizedBox(height: StageSpace.xl),
      if (canVote && poll.allowMultiple) ...[
        Text(
          'Du kannst mehrere Antworten wählen. Tippe erneut auf eine gewählte Antwort, um sie zurückzunehmen.',
          style: note,
        ),
        const SizedBox(height: StageSpace.s),
      ] else if (!closed && !addressed) ...[
        Text('Diese Abstimmung richtet sich nicht an dich.', style: note),
        const SizedBox(height: StageSpace.s),
      ],
      RowSheet(
        children: [
          for (final option in poll.options)
            _OptionRow(
              poll: poll,
              option: option,
              busy: _busyOptions.contains(option.id),
              onTap:
                  _busy ||
                      !canVote ||
                      _busyOptions.contains(option.id) ||
                      (!poll.allowMultiple && _busyOptions.isNotEmpty)
                  ? null
                  : () => _vote(poll, option.id),
            ),
        ],
      ),
      if (queued) ...[
        const SizedBox(height: StageSpace.m),
        const NoticeBar(
          'Deine Stimme wird synchronisiert, sobald eine Verbindung besteht.',
          icon: Icons.cloud_upload_outlined,
          tone: NoticeTone.neutral,
        ),
      ],
      const SizedBox(height: StageSpace.m),
      if (canVote && !poll.allowMultiple)
        Text('Du kannst deine Stimme bis zum Ende ändern.', style: note),
      Text(
        poll.anonymous
            ? 'Die Antworten werden ohne Namen angezeigt.'
            : 'Alle Mitglieder sehen, wer welche Antwort gewählt hat.',
        style: note,
      ),
      if (c.user?.isAdmin == true && poll.eligibleCount != null)
        _participation(c, poll, closed),
    ];
  }

  @override
  Widget build(BuildContext context) => PollUpdates(
    controller: widget.controller,
    builder: (context, _) {
      final c = widget.controller;
      final poll = c.polls.where((p) => p.id == widget.pollId).firstOrNull;
      final admin = c.user?.isAdmin == true;
      final closed = poll?.isClosedAt(c.now) ?? true;
      return Scaffold(
        appBar: AppBar(
          title: const Text('Abstimmung'),
          actions: [
            if (admin && poll != null) ...[
              IconButton(
                tooltip: 'Abstimmung bearbeiten',
                onPressed: () => openPage(
                  context,
                  PollEditorScreen(controller: c, poll: poll),
                ),
                icon: const Icon(Icons.edit_outlined),
              ),
              PopupMenuButton<String>(
                tooltip: 'Weitere Aktionen',
                enabled: !_anyBusy,
                onSelected: (value) => switch (value) {
                  'delete' => _delete(poll),
                  _ => _setClosed(poll, value == 'close'),
                },
                itemBuilder: (context) => [
                  closed
                      ? const PopupMenuItem(
                          value: 'reopen',
                          child: ListTile(
                            leading: Icon(Icons.lock_open_outlined),
                            title: Text('Wieder öffnen'),
                          ),
                        )
                      : const PopupMenuItem(
                          value: 'close',
                          child: ListTile(
                            leading: Icon(Icons.stop_circle_outlined),
                            title: Text('Beenden'),
                          ),
                        ),
                  if (c.supports('pollDelete'))
                    const PopupMenuItem(
                      value: 'delete',
                      child: ListTile(
                        leading: Icon(Icons.delete_outline),
                        title: Text('Löschen'),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
        body: poll == null
            ? FirstSyncPlaceholder(
                controller: c,
                child: const EmptyState(
                  icon: Icons.poll_outlined,
                  title: 'Abstimmung nicht verfügbar',
                  message:
                      'Die Abstimmung wurde entfernt oder ist für dein Konto nicht freigegeben.',
                ),
              )
            : ListView(
                padding: pagePadding(context, top: StageSpace.s),
                children: _content(c, poll, closed),
              ),
      );
    },
  );
}

/// One line about the poll with an icon.
class _Fact extends StatelessWidget {
  const _Fact(this.text, {required this.icon});
  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: StageSpace.s),
        Expanded(
          child: Text(text, style: StageText.note.copyWith(color: color)),
        ),
      ],
    );
  }
}

/// One answer with the share of participants who selected it.
class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.poll,
    required this.option,
    this.busy = false,
    this.onTap,
  });
  final Poll poll;
  final PollOption option;

  final bool busy;
  final VoidCallback? onTap;

  static const double _inset = StageSpace.xs;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final selected = poll.selectedOptionIds.contains(option.id);
    final votes = option.votes == 1 ? '1 Stimme' : '${option.votes} Stimmen';
    final voters = poll.anonymous
        ? ''
        : option.voters.map((voter) => voter.name).join(', ');
    final note = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final large = StageText.isLarge(context);
    final count = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: Text(votes, style: note)),
        if (busy) ...[
          const SizedBox(width: StageSpace.s),
          const SizedBox.square(
            dimension: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ],
      ],
    );
    return Semantics(
      inMutuallyExclusiveGroup: !poll.allowMultiple,
      checked: selected,
      enabled: onTap != null,
      button: true,
      label: [option.label, votes, if (voters.isNotEmpty) voters].join(', '),
      excludeSemantics: true,
      onTap: onTap,
      // The choice is a filled shape within the row, with the same corners all
      // around wherever the row is on the sheet.
      child: Padding(
        padding: const EdgeInsets.all(_inset),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected ? StageTheme.selectedTint(theme.brightness) : null,
            borderRadius: StageRadius.controlAll,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              borderRadius: StageRadius.controlAll,
              child: Padding(
                padding: const EdgeInsets.all(StageSpace.m - _inset),
                child: Row(
                  children: [
                    SizedBox(
                      width: SheetRow.leadingSize,
                      child: Icon(
                        poll.allowMultiple
                            ? (selected
                                  ? Icons.check_box
                                  : Icons.check_box_outline_blank)
                            : selected
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        color: selected
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: StageSpace.m),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  option.label,
                                  style:
                                      (selected
                                              ? StageText.rowStrong
                                              : StageText.row)
                                          .copyWith(color: scheme.onSurface),
                                ),
                              ),
                              if (!large) ...[
                                const SizedBox(width: StageSpace.m),
                                count,
                              ],
                            ],
                          ),
                          if (large) count,
                          const SizedBox(height: StageSpace.s),
                          ShareBar(
                            poll.totalVotes == 0
                                ? 0
                                : option.votes / poll.totalVotes,
                          ),
                          if (voters.isNotEmpty) ...[
                            const SizedBox(height: StageSpace.s),
                            Text(voters, style: note),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/layout/content_width.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/visible_listenable_builder.dart';
import '../../events/domain/event_format.dart';
import '../../events/ui/build_on_change.dart';
import '../domain/absence_impact.dart';

/// "01.02.2026 – 08.02.2026", or one date for a single day.
String _period(DateTime from, DateTime to) => DateUtils.isSameDay(from, to)
    ? Fmt.numericDate.format(from)
    : '${Fmt.numericDate.format(from)} – ${Fmt.numericDate.format(to)}';

String _events(int count) => count == 1 ? '1 Termin' : '$count Termine';

class AbsencesScreen extends StatefulWidget {
  const AbsencesScreen({super.key, required this.controller});
  final AppController controller;
  @override
  State<AbsencesScreen> createState() => _AbsencesScreenState();
}

class _AbsencesScreenState extends State<AbsencesScreen> {
  bool _showPast = false;
  AppController get controller => widget.controller;

  Future<void> _delete(Absence absence) async {
    final reopenable =
        controller.supports('absenceOutcome') &&
        !absence.id.startsWith('local:');
    final bool? reopen;
    if (reopenable) {
      reopen = await showDialog<bool>(
        context: context,
        builder: (context) => const _DeleteAbsenceDialog(),
      );
      if (reopen == null) return;
    } else {
      final confirmed = await confirmDestructive(
        context,
        title: 'Abwesenheit entfernen?',
        message:
            'Bereits gespeicherte Absagen bleiben bestehen. Ändere sie bei Bedarf im jeweiligen Termin.',
        confirmLabel: 'Entfernen',
      );
      if (!confirmed) return;
      reopen = false;
    }
    if (!mounted) return;
    try {
      final result = await controller.deleteAbsence(absence.id, reopen: reopen);
      final reopened = jsonList(result.data?['reopenedEventIds']).length;
      if (mounted) {
        showDone(
          context,
          reopened == 0
              ? 'Abwesenheit entfernt.'
              : 'Abwesenheit entfernt · ${_events(reopened)} wieder geöffnet.',
        );
      }
    } catch (e) {
      if (mounted) showProblem(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Abwesenheiten'),
      actions: [
        IconButton(
          tooltip: 'Zeitraum melden',
          icon: const Icon(Icons.add),
          onPressed: _add,
        ),
      ],
    ),
    body: VisibleListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final today = dateOnly(controller.now);
        return BuildOnChange(
          on: (controller.dataVersion, today, _showPast),
          builder: (context) => _content(context, today),
        );
      },
    ),
  );

  void _add() => openPage(context, AddAbsenceScreen(controller: controller));

  Widget _content(BuildContext context, String today) {
    final absences = [...controller.absences]
      ..sort((a, b) => a.from.compareTo(b.from));
    final current = <Absence>[], past = <Absence>[];
    for (final absence in absences) {
      (dateOnly(absence.to).compareTo(today) >= 0 ? current : past).add(
        absence,
      );
    }
    return ListView(
      padding: pagePadding(context, top: StageSpace.s),
      children: [
        const Text('Passende Termine werden abgesagt.'),
        if (absences.isEmpty)
          EmptyState(
            icon: Icons.beach_access_outlined,
            title: 'Keine Abwesenheiten',
            message:
                'Urlaub, Arbeit oder eine Pause: Melde hier deinen Zeitraum.',
            action: FilledButton(
              onPressed: _add,
              child: const Text('Zeitraum melden'),
            ),
          )
        else ...[
          const SectionHead('Aktuell & geplant'),
          const SizedBox(height: StageSpace.s),
          if (current.isEmpty)
            const EmptyRow('Gerade ist keine Abwesenheit gemeldet.')
          else
            RowSheet(children: [for (final a in current) _row(a)]),
          if (past.isNotEmpty) ...[
            const SizedBox(height: StageSpace.xl),
            RowSheet(
              children: [
                SheetRow(
                  icon: Icons.history,
                  title: 'Vergangen (${past.length})',
                  expanded: _showPast,
                  trailing: Icon(
                    _showPast ? Icons.expand_less : Icons.expand_more,
                  ),
                  onTap: () => setState(() => _showPast = !_showPast),
                ),
                if (_showPast)
                  for (final a in past.reversed) _row(a),
              ],
            ),
          ],
        ],
      ],
    );
  }

  Widget _row(Absence absence) => _AbsenceRow(
    key: ValueKey('absence-${absence.id}'),
    absence: absence,
    onDelete: () => _delete(absence),
  );
}

/// Confirms removing an absence and asks whether the events it declined
/// should be reopened (servers with `absenceOutcome`). Resolves to null when
/// the member cancels, else to the reopen choice.
class _DeleteAbsenceDialog extends StatefulWidget {
  const _DeleteAbsenceDialog();
  @override
  State<_DeleteAbsenceDialog> createState() => _DeleteAbsenceDialogState();
}

class _DeleteAbsenceDialogState extends State<_DeleteAbsenceDialog> {
  bool _reopen = true;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      scrollable: true,
      title: const Text('Abwesenheit entfernen?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Termine, die beim Melden automatisch abgesagt wurden, kannst du wieder öffnen. Gesperrte Termine und solche, die bald beginnen, bleiben abgesagt.',
          ),
          const SizedBox(height: 8),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _reopen,
            onChanged: (value) => setState(() => _reopen = value ?? false),
            title: const Text('Abgesagte Termine wieder öffnen'),
          ),
        ],
      ),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          onPressed: () => Navigator.pop(context, _reopen),
          child: const Text('Entfernen'),
        ),
      ],
    );
  }
}

class _AbsenceRow extends StatelessWidget {
  const _AbsenceRow({super.key, required this.absence, required this.onDelete});
  final Absence absence;
  final VoidCallback onDelete;
  @override
  Widget build(BuildContext context) {
    final reason = absence.reason;
    // Created offline; the server has not confirmed it yet.
    final waiting = absence.id.startsWith('local:');
    return SheetRow(
      // Large dates need the room and would break within the year.
      icon: StageText.isLarge(context) ? null : Icons.date_range_outlined,
      title: _period(absence.from, absence.to),
      titleMaxLines: null,
      strong: true,
      subtitleWidget: reason.isEmpty && !waiting
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (reason.isNotEmpty)
                  Text(
                    reason,
                    style: StageText.note.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                if (waiting)
                  const Padding(
                    padding: EdgeInsets.only(top: StageSpace.xs),
                    child: StatePill(
                      'Wird übertragen',
                      color: StageTheme.orange,
                      icon: Icons.cloud_upload_outlined,
                    ),
                  ),
              ],
            ),
      trailing: IconButton(
        tooltip: 'Abwesenheit löschen',
        icon: const Icon(Icons.delete_outline),
        onPressed: onDelete,
      ),
    );
  }
}

class AddAbsenceScreen extends StatefulWidget {
  const AddAbsenceScreen({super.key, required this.controller});
  final AppController controller;
  @override
  State<AddAbsenceScreen> createState() => _AddAbsenceScreenState();
}

class _AddAbsenceScreenState extends State<AddAbsenceScreen> {
  DateTimeRange? _range;
  final _reason = TextEditingController();
  bool _saving = false;
  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final range = _range;
    if (range == null || _saving) return;
    final controller = widget.controller;
    final declined = affectedEventsForAbsence(
      controller,
      range.start,
      range.end,
    ).length;
    setState(() => _saving = true);
    try {
      final result = await controller.addAbsence(
        range.start,
        range.end,
        _reason.text.trim(),
      );
      if (!mounted) return;
      // The server knows best which events it declined (Berlin dates, events
      // this device has not loaded yet); the preview is the fallback.
      final serverIds = result.data?['declinedEventIds'];
      final ids = jsonList(serverIds).map((e) => '$e').toList();
      final count = serverIds is List ? ids.length : declined;
      final suffix = count == 0 ? '' : ' · ${_events(count)} abgesagt';
      final navigator = Navigator.of(context);
      final shown = [
        for (final event in controller.events)
          if (ids.contains(event.id)) event,
      ];
      showDone(
        context,
        outcomeText(
          result.outcome,
          done: 'Abwesenheit gespeichert$suffix',
          queued:
              'Abwesenheit vorgemerkt$suffix – wird bei Verbindung gesendet',
        ),
        actionLabel: shown.isEmpty ? null : 'Termine ansehen',
        onAction: () => showModalBottomSheet<void>(
          context: navigator.context,
          showDragHandle: true,
          builder: (_) => _DeclinedEventsSheet(events: shown),
        ),
      );
      navigator.pop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 6),
          content: Text(
            'Die Abwesenheit wurde nicht gespeichert: ${userMessage(e)}',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final range = _range;
    final now = widget.controller.now;
    return ListenableBuilder(
      listenable: _reason,
      builder: (_, child) => DiscardGuard(
        dirty: !_saving && (range != null || _reason.text.trim().isNotEmpty),
        child: child!,
      ),
      child: Scaffold(
        appBar: AppBar(title: const Text('Abwesenheit melden')),
        body: ListView(
          padding: pagePadding(context, top: StageSpace.s),
          children: [
            const Text(
              'Termine in diesem Zeitraum werden beim Speichern automatisch abgesagt.',
            ),
            const SizedBox(height: StageSpace.l),
            RowSheet(
              children: [
                SheetRow(
                  icon: Icons.calendar_month,
                  title: range == null
                      ? 'Zeitraum auswählen'
                      : _period(range.start, range.end),
                  titleMaxLines: null,
                  strong: true,
                  onTap: _saving
                      ? null
                      : () async {
                          final picked = await showDateRangePicker(
                            context: context,
                            firstDate: now.subtract(const Duration(days: 365)),
                            lastDate: now.add(const Duration(days: 730)),
                            initialDateRange: _range,
                          );
                          if (mounted && picked != null) {
                            setState(() => _range = picked);
                          }
                        },
                ),
              ],
            ),
            if (range != null) ...[
              const SizedBox(height: StageSpace.m),
              _AffectedEvents(
                events: affectedEventsForAbsence(
                  widget.controller,
                  range.start,
                  range.end,
                ),
              ),
            ],
            const SizedBox(height: StageSpace.l),
            TextField(
              controller: _reason,
              decoration: const InputDecoration(
                labelText: 'Grund (freiwillig)',
                hintText: 'Zum Beispiel: Urlaub',
              ),
              minLines: 3,
              maxLines: 5,
              maxLength: 500,
            ),
            const SizedBox(height: StageSpace.l),
            FilledButton(
              onPressed: range == null || _saving ? null : _save,
              child: Text(
                _saving ? 'Wird gespeichert …' : 'Abwesenheit melden',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The events the server declined for a newly reported absence.
class _DeclinedEventsSheet extends StatelessWidget {
  const _DeclinedEventsSheet({required this.events});
  final List<TheaterEvent> events;
  @override
  Widget build(BuildContext context) => SafeArea(
    child: ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            'Abgesagte Termine',
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        for (final event in events)
          ListTile(
            leading: const Icon(Icons.event_busy_outlined),
            title: Text(event.title),
            subtitle: Text(eventDate(event)),
          ),
      ],
    ),
  );
}

/// Preview of the events the chosen period declines.
class _AffectedEvents extends StatelessWidget {
  const _AffectedEvents({required this.events});
  final List<TheaterEvent> events;
  static const _shown = 5;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      NoticeBar(
        events.isEmpty
            ? 'Damit sagst du keine Termine ab.'
            : 'Damit sagst du ${_events(events.length)} ab',
        icon: events.isEmpty
            ? Icons.event_available_outlined
            : Icons.event_busy_outlined,
        tone: events.isEmpty ? NoticeTone.neutral : NoticeTone.accent,
      ),
      for (final line in [
        for (final event in events.take(_shown))
          '${event.title} · ${eventDate(event)}',
        if (events.length > _shown) '+ ${events.length - _shown} weitere',
      ])
        Padding(
          padding: const EdgeInsets.fromLTRB(
            StageSpace.m,
            StageSpace.s,
            StageSpace.m,
            0,
          ),
          child: Text(
            line,
            style: StageText.note.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
    ],
  );
}

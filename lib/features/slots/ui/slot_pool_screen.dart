import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/layout/content_width.dart';
import '../../../shared/navigation.dart';
import '../../../shared/nudges.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/visible_listenable_builder.dart';
import '../../events/ui/build_on_change.dart';
import '../../events/ui/event_facts.dart';
import '../../events/ui/event_place.dart';
import '../../events/ui/event_style.dart';
import '../admin/slot_pool_editor_screen.dart';
import '../domain/slot_pool.dart';
import 'slot_chip.dart';
import 'slot_format.dart';
import 'slot_sheet.dart';

class SlotPoolScreen extends StatefulWidget {
  const SlotPoolScreen({
    super.key,
    required this.controller,
    required this.poolId,
  });
  final AppController controller;
  final String poolId;
  @override
  State<SlotPoolScreen> createState() => _SlotPoolScreenState();
}

class _SlotPoolScreenState extends State<SlotPoolScreen> {
  bool _busy = false;

  /// The time a member has tapped; the bar below books it.
  String? _selectedId;

  /// Whether those without a slot are listed (for those who manage it).
  bool _showMissing = false;
  AppController get _controller => widget.controller;

  /// Sends [action]; [done] or, given the server's reply, [doneWith] names
  /// the result. Offline it only waits to be sent, and [queued] says what does.
  Future<bool> _run(
    JsonMap action, {
    required String queued,
    String? done,
    String? Function(JsonMap? data)? doneWith,
  }) async {
    if (_busy) return false;
    setState(() => _busy = true);
    try {
      final result = await _controller.performActionWithResult(action);
      final text = switch (result.outcome) {
        ActionOutcome.queued =>
          '$queued vorgemerkt – wird bei Verbindung gesendet.',
        ActionOutcome.synced => doneWith?.call(result.data) ?? done,
      };
      if (mounted && text != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(text)));
      }
      return true;
    } catch (e) {
      if (mounted) showProblem(context, e);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _book(SlotPool pool, TimeSlot slot) async {
    final ok = await _run(
      {'action': 'slot.book', 'poolId': pool.id, 'slotId': slot.id},
      queued: 'Buchung',
      done: 'Gebucht: ${slotLabel(slot)}',
    );
    if (ok && mounted) setState(() => _selectedId = null);
  }

  Future<void> _cancel(SlotPool pool, TimeSlot slot) async {
    if (!await confirmDestructive(
      context,
      title: 'Zeitfenster freigeben?',
      message:
          'Dein Zeitfenster ${slotLabel(slot)} wird für andere frei. '
          'Der Termin verschwindet aus deinem Kalender.',
      confirmLabel: 'Freigeben',
    )) {
      return;
    }
    await _run(
      {'action': 'slot.cancel', 'poolId': pool.id},
      queued: 'Freigabe',
      done: 'Zeitfenster freigegeben.',
    );
  }

  /// " · benachrichtigt" once the server queued a push for the person.
  static String _notified(JsonMap? data) =>
      data?['pushQueued'] == true ? ' · benachrichtigt' : '';

  Future<void> _assign(SlotPool pool, TimeSlot slot) async {
    final bookedIn = {
      for (final s in pool.slots)
        for (final p in s.people) p.personId: s,
    };
    final ensembles = _controller.ensemblesOf(pool.productionIds);
    final member = await pickPerson(
      context,
      _controller,
      title: 'Person für ${slotLabel(slot)}',
      people: [
        for (final m in _controller.members)
          if (m.active && bookedIn[m.id]?.id != slot.id) m,
      ],
      detail: (m) => [
        if (m.roleIds.isNotEmpty) _controller.roleNames(m.roleIds),
        if (bookedIn[m.id] case final booked?)
          'Wird umgebucht von ${slotTime(booked)}'
        else if (!m.inAudience(pool.roleIds, pool.personIds, ensembles))
          'Nicht eingeladen',
      ].join(' · '),
    );
    if (member == null || !mounted) return;
    await _run(
      {
        'action': 'slot.assign',
        'poolId': pool.id,
        'personId': member.id,
        'slotId': slot.id,
      },
      queued: member.name,
      doneWith: (data) => data?['pushQueued'] == true
          ? '${member.name} eingetragen: ${slotLabel(slot)}${_notified(data)}'
          : null,
    );
  }

  /// For those who manage the pool: who is in [slot] and what to do there.
  Future<void> _openSlot(
    SlotPool pool,
    TimeSlot slot, {
    required bool canBook,
    required bool canCancel,
  }) async {
    final choice = await showSlotSheet(
      context,
      slot,
      mine: slot.id == pool.myBooking,
      canBook: canBook,
      hasBooking: pool.mySlot != null,
      canCancel: canCancel,
      canAssign: !slot.startedAt(_controller.now) && !slot.full,
    );
    if (!mounted) return;
    switch (choice) {
      case SlotAssign():
        await _assign(pool, slot);
      case SlotRemove(:final personId, :final name):
        await _remove(pool, slot, (personId: personId, name: name));
      case SlotBook():
        await _book(pool, slot);
      case SlotCancel():
        await _cancel(pool, slot);
      case null:
    }
  }

  /// The assign flow started from a person: choose the slot for them.
  Future<void> _assignPerson(SlotPool pool, TheaterMember member) async {
    final now = _controller.now;
    final slots = pool.slots
        .where((s) => !s.startedAt(now) && !s.full)
        .toList();
    final slot = await showModalBottomSheet<TimeSlot>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .7,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                child: Text(
                  'Zeitfenster für ${member.name}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (slots.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('Kein Zeitfenster mehr frei.'),
                ),
              for (final s in slots)
                ListTile(
                  leading: const Icon(Icons.schedule),
                  title: Text(slotLabel(s)),
                  subtitle: Text(
                    s.free == 1 ? '1 Platz frei' : '${s.free} Plätze frei',
                  ),
                  onTap: () => Navigator.pop(context, s),
                ),
            ],
          ),
        ),
      ),
    );
    if (slot == null || !mounted) return;
    await _run(
      {
        'action': 'slot.assign',
        'poolId': pool.id,
        'personId': member.id,
        'slotId': slot.id,
      },
      queued: member.name,
      doneWith: (data) =>
          '${member.name} eingetragen: ${slotLabel(slot)}${_notified(data)}',
    );
  }

  /// Pushes a reminder to the invitees who have not booked yet.
  Future<void> _remindOpen(SlotPool pool, int open) async {
    if (!await confirmAction(
      context,
      title: 'Offene erinnern?',
      message:
          '${open == 1 ? 'Eine Person ohne Zeitfenster bekommt' : '$open Personen ohne Zeitfenster bekommen'} '
          'eine Push-Erinnerung an diesen Terminfinder.',
      confirmLabel: 'Erinnerung senden',
    )) {
      return;
    }
    await _run(
      {'action': 'slotPool.remindOpen', 'id': pool.id},
      queued: 'Erinnerung',
      doneWith: (data) {
        final count = intValue(data?['recipients'], open);
        return 'Erinnerung an ${count == 1 ? '1 Person' : '$count Personen'} gesendet.';
      },
    );
  }

  Future<void> _remove(
    SlotPool pool,
    TimeSlot slot,
    ({int personId, String name}) person,
  ) async {
    if (!await confirmDestructive(
      context,
      title: '${person.name} entfernen?',
      message:
          '${person.name} wird aus dem Zeitfenster ${slotLabel(slot)} entfernt '
          'und kann danach selbst neu buchen.',
      confirmLabel: 'Entfernen',
    )) {
      return;
    }
    await _run(
      {
        'action': 'slot.assign',
        'poolId': pool.id,
        'personId': person.personId,
        'slotId': null,
      },
      queued: 'Änderung',
      doneWith: (data) => data?['pushQueued'] == true
          ? '${person.name} entfernt · benachrichtigt'
          : null,
    );
  }

  Future<void> _menu(SlotPool pool, String choice) async {
    switch (choice) {
      case 'edit':
        openPage(
          context,
          SlotPoolEditorScreen(
            controller: _controller,
            pool: _controller.slotPools
                .where((p) => p['id'] == pool.id)
                .firstOrNull,
          ),
        );
      case 'close':
        await _run(
          {
            'action': 'slotPool.close',
            'id': pool.id,
            'version': pool.version,
            'closed': !pool.closed,
          },
          queued: pool.closed ? 'Wiedereröffnung' : 'Schließen',
          done: pool.closed
              ? 'Buchung wieder geöffnet.'
              : 'Buchung geschlossen.',
        );
      case 'delete':
        if (!await confirmDestructive(
          context,
          title: 'Terminfinder löschen?',
          message:
              'Der Terminfinder, alle Buchungen und die daraus erzeugten '
              'Termine werden für alle entfernt.',
          confirmLabel: 'Löschen',
        )) {
          return;
        }
        final ok = await _run({
          'action': 'slotPool.delete',
          'id': pool.id,
          'version': pool.version,
        }, queued: 'Löschen');
        if (ok && mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => VisibleListenableBuilder(
    listenable: _controller,
    builder: (context, _) {
      final pool = slotPoolsOf(
        _controller,
      ).where((p) => p.id == widget.poolId).firstOrNull;
      final now = _controller.now;
      return BuildOnChange(
        on: (
          pool,
          _controller.dataVersion,
          _controller.user,
          // Times that have begun can no longer be chosen.
          pool?.slots.where((s) => s.startedAt(now)).length,
          pool != null && _pending(pool),
          pool != null && remindCoolingDown(pool.lastRemindedAt, now),
          _busy,
          _selectedId,
          _showMissing,
        ),
        builder: (context) => pool == null ? _gone() : _page(context, pool),
      );
    },
  );

  bool _pending(SlotPool pool) => _controller.outbox.any(
    (a) =>
        !a.failed &&
        textValue(a.payload['action']).startsWith('slot.') &&
        a.payload['poolId'] == pool.id,
  );

  Widget _gone() => Scaffold(
    appBar: AppBar(title: const Text('Terminfinder')),
    body: FirstSyncPlaceholder(
      controller: _controller,
      child: const EmptyState(
        icon: Icons.edit_calendar_outlined,
        title: 'Terminfinder nicht verfügbar',
        message:
            'Der Terminfinder wurde entfernt oder ist für dein Konto nicht freigegeben.',
      ),
    ),
  );

  Widget _page(BuildContext context, SlotPool pool) {
    // Admins and holders of the right "Termine verwalten" run the pool.
    final admin = _controller.user?.canManageEvents == true;
    final now = _controller.now;
    final invited = invitedToSlotPool(_controller, pool);
    final mine = pool.mySlot;
    // Neither booking nor giving back once the own slot has begun.
    final open =
        invited && !pool.closed && !(mine != null && mine.startedAt(now));
    bool canBook(TimeSlot slot) =>
        open && slot.id != mine?.id && !slot.startedAt(now) && !slot.full;
    final days = <DateTime, List<TimeSlot>>{};
    for (final slot in pool.slots) {
      days.putIfAbsent(DateUtils.dateOnly(slot.startsAt), () => []).add(slot);
    }
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Terminfinder'),
        actions: [if (admin && !_controller.isDemo) _manageMenu(pool)],
      ),
      bottomNavigationBar: admin
          ? null
          : _bar(pool, open: open, canBook: canBook),
      body: RefreshIndicator(
        onRefresh: _controller.refresh,
        child: ListView(
          padding: pagePadding(context, top: StageSpace.s),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            Semantics(
              header: true,
              child: WholeText(
                pool.title,
                style: StageText.detail.copyWith(color: scheme.onSurface),
              ),
            ),
            const SizedBox(height: StageSpace.s),
            Wrap(
              spacing: StageSpace.s,
              runSpacing: StageSpace.s,
              children: [
                EventKindPill(pool.kind),
                if (pool.closed)
                  StatePill(
                    'Geschlossen',
                    color: scheme.onSurfaceVariant,
                    icon: Icons.lock_outline,
                  ),
              ],
            ),
            const SizedBox(height: StageSpace.l),
            RowSheet(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: StageSpace.xs),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      EventFact(Icons.schedule, slotPoolRange(pool)),
                      EventPlaceRow(pool.place),
                      EventFact(
                        Icons.group_outlined,
                        'Eingeladen: ${_controller.audienceLabel(pool.roleIds, pool.personIds, pool.productionIds)}',
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (pool.description.isNotEmpty) ...[
              const SizedBox(height: StageSpace.l),
              SelectableText(pool.description),
            ],
            const SizedBox(height: StageSpace.l),
            _status(pool, invited, admin, now),
            if (_busy || _pending(pool))
              EmptyRow(
                _busy
                    ? 'Wird gesendet …'
                    : 'Deine Auswahl wird übertragen, sobald eine Verbindung besteht.',
                icon: Icons.sync,
              ),
            if (admin) _missing(context, pool),
            if (pool.slots.isEmpty)
              const EmptyState(
                icon: Icons.schedule,
                title: 'Keine Zeitfenster',
                message: 'Für diesen Terminfinder gibt es keine Zeitfenster.',
              ),
            for (final day in days.entries) ...[
              SectionHead(Fmt.weekdayDate.format(day.key)),
              const SizedBox(height: StageSpace.s),
              SlotChips(
                slots: day.value,
                mineId: pool.myBooking,
                selectedId: admin ? null : _selectedId,
                now: now,
                onTap: _busy
                    ? null
                    : (slot) => admin
                          ? _openSlot(
                              pool,
                              slot,
                              canBook: canBook(slot),
                              canCancel: open && slot.id == mine?.id,
                            )
                          : setState(
                              () => _selectedId = _selectedId == slot.id
                                  ? null
                                  : slot.id,
                            ),
              ),
              // Those who manage it see at a glance who comes when.
              if (admin && day.value.any((slot) => slot.people.isNotEmpty))
                Padding(
                  padding: const EdgeInsets.only(top: StageSpace.s),
                  child: Text(
                    [
                      for (final slot in day.value)
                        if (slot.people.isNotEmpty)
                          '${Fmt.time(slot.startsAt)} · '
                              '${slot.people.map((p) => p.name).join(', ')}',
                    ].join('\n'),
                    style: StageText.note.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _manageMenu(SlotPool pool) => PopupMenuButton<String>(
    tooltip: 'Terminfinder verwalten',
    enabled: !_busy,
    onSelected: (choice) => _menu(pool, choice),
    itemBuilder: (_) => [
      const PopupMenuItem(
        value: 'edit',
        child: ListTile(
          leading: Icon(Icons.edit_outlined),
          title: Text('Bearbeiten'),
        ),
      ),
      PopupMenuItem(
        value: 'close',
        child: ListTile(
          leading: Icon(
            pool.closed ? Icons.lock_open_outlined : Icons.lock_outline,
          ),
          title: Text(
            pool.closed ? 'Buchung wieder öffnen' : 'Buchung schließen',
          ),
        ),
      ),
      const PopupMenuItem(
        value: 'delete',
        child: ListTile(
          leading: Icon(Icons.delete_outline),
          title: Text('Löschen'),
        ),
      ),
    ],
  );

  /// What the member can do with the tapped time, or with the own one while
  /// none is tapped.
  Widget? _bar(
    SlotPool pool, {
    required bool open,
    required bool Function(TimeSlot) canBook,
  }) {
    final mine = pool.mySlot;
    final slot =
        pool.slots.where((s) => s.id == _selectedId).firstOrNull ??
        (open ? mine : null);
    if (slot == null) return null;
    final own = slot.id == mine?.id;
    final time = Fmt.time(slot.startsAt);
    final others = [
      for (final p in slot.people)
        if (!own || p.personId != _controller.user?.personId) p.name,
    ];
    return BottomActionBar(
      message: slotLabel(slot),
      detail: [
        if (!own) slotState(slot, _controller.now),
        if (others.isNotEmpty) 'mit ${others.join(', ')}',
      ].join(' · '),
      action: own
          ? OutlinedButton(
              onPressed: _busy || !open ? null : () => _cancel(pool, slot),
              child: const Text('Freigeben'),
            )
          : FilledButton(
              onPressed: _busy || !canBook(slot)
                  ? null
                  : () => _book(pool, slot),
              child: Text(
                mine == null ? '$time Uhr buchen' : 'Auf $time Uhr umbuchen',
              ),
            ),
    );
  }

  Widget _status(SlotPool pool, bool invited, bool admin, DateTime now) {
    final mine = pool.mySlot;
    final (
      NoticeTone tone,
      IconData icon,
      String title,
      String text,
    ) = switch ((invited, mine)) {
      (true, final TimeSlot slot) => (
        NoticeTone.accent,
        Icons.event_available_outlined,
        'Dein Zeitfenster: ${slotLabel(slot)}',
        pool.closed || slot.startedAt(now)
            ? 'Der Termin steht in deinem Kalender.'
            : 'Der Termin steht in deinem Kalender. Du kannst umbuchen oder freigeben.',
      ),
      (true, null) when pool.closed => (
        NoticeTone.neutral,
        Icons.lock_outline,
        'Buchung geschlossen',
        'Die Theaterleitung hat die Buchung geschlossen.',
      ),
      (true, null) when !pool.hasFreeSlotAt(now) => (
        NoticeTone.neutral,
        Icons.event_busy_outlined,
        'Kein Zeitfenster mehr frei',
        'Bitte melde dich bei der Theaterleitung.',
      ),
      (true, null) => (
        NoticeTone.accent,
        Icons.touch_app_outlined,
        'Noch kein Zeitfenster gewählt',
        'Tippe unten auf eine freie Uhrzeit.',
      ),
      _ => (
        NoticeTone.neutral,
        Icons.info_outline,
        'Du bist nicht eingeladen',
        !admin
            ? 'Du kannst hier kein Zeitfenster buchen.'
            : _controller.user?.isAdmin == true
            ? 'Als Admin kannst du Personen eintragen: Tippe auf eine Uhrzeit.'
            : 'Weil du Termine verwaltest, kannst du Personen eintragen: Tippe auf eine Uhrzeit.',
      ),
    };
    return NoticeBar(title, detail: text, icon: icon, tone: tone);
  }

  /// Invited active people without a slot, so admins can follow up.
  Widget _missing(BuildContext context, SlotPool pool) {
    final booked = {
      for (final s in pool.slots)
        for (final p in s.people) p.personId,
    };
    final invited = _controller.members
        .where(
          (m) =>
              m.active &&
              m.inAudience(
                pool.roleIds,
                pool.personIds,
                _controller.ensemblesOf(pool.productionIds),
              ),
        )
        .toList();
    final missing = invited.where((m) => !booked.contains(m.id)).toList();
    if (invited.isEmpty) return const SizedBox.shrink();
    final now = _controller.now, last = pool.lastRemindedAt;
    final remindable =
        _controller.supports('slotNotices') &&
        _controller.pushConfigured &&
        !pool.closed &&
        pool.hasFreeSlotAt(now) &&
        missing.isNotEmpty;
    final coolingDown =
        _controller.supports('nudges') && remindCoolingDown(last, now);
    return Padding(
      padding: const EdgeInsets.only(top: StageSpace.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RowSheet(
            children: [
              SheetRow(
                icon: Icons.groups_outlined,
                title:
                    '${invited.length - missing.length} von ${invited.length} '
                    'Eingeladenen haben gebucht',
                subtitle: missing.isEmpty
                    ? 'Alle Eingeladenen haben ein Zeitfenster.'
                    : 'Noch ohne Zeitfenster: ${missing.length}',
                expanded: missing.isEmpty ? null : _showMissing,
                trailing: missing.isEmpty
                    ? null
                    : Icon(
                        _showMissing ? Icons.expand_less : Icons.expand_more,
                      ),
                onTap: missing.isEmpty
                    ? null
                    : () => setState(() => _showMissing = !_showMissing),
              ),
              if (_showMissing && missing.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.all(StageSpace.m),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Tippe auf eine Person, um ihr ein Zeitfenster zuzuweisen.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: StageSpace.s),
                      Wrap(
                        spacing: StageSpace.s,
                        children: [
                          for (final m in missing)
                            ActionChip(
                              avatar: const Icon(
                                Icons.person_add_alt,
                                size: 18,
                              ),
                              label: Text(m.name),
                              tooltip: '${m.name} ein Zeitfenster zuweisen',
                              onPressed: _busy
                                  ? null
                                  : () => _assignPerson(pool, m),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
          if (remindable) ...[
            const SizedBox(height: StageSpace.s),
            FilledButton.tonalIcon(
              onPressed: _busy || coolingDown
                  ? null
                  : () => _remindOpen(pool, missing.length),
              icon: const Icon(Icons.notifications_active_outlined),
              label: Text('Offene erinnern (${missing.length})'),
            ),
          ],
          if (last != null) ...[
            const SizedBox(height: StageSpace.xs),
            Text(
              lastRemindedLabel(last, pool.remindCount, now),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

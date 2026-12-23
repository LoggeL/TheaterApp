import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../casting/domain/casting.dart';
import '../../casting/ui/casting_screen.dart';
import '../domain/ensemble_membership.dart';

/// "Ensembles & Verteiler": who belongs to which production's ensemble and
/// why. People added by hand ("weitere Mitwirkende") are added and removed
/// here; cast people and directors are shown with their reason and change
/// under "Besetzung & Team". Both edit the same production record through
/// `production.cast`, so there is no second list to keep in sync.
class EnsemblesAdminScreen extends StatefulWidget {
  const EnsemblesAdminScreen({
    super.key,
    required this.controller,
    this.productionId,
  });
  final AppController controller;

  /// The production shown first; the newest active one when not set, a draft
  /// only without any other.
  final String? productionId;
  @override
  State<EnsemblesAdminScreen> createState() => _EnsemblesAdminScreenState();
}

class _EnsemblesAdminScreenState extends State<EnsemblesAdminScreen> {
  late String? _selected = widget.productionId;
  int _pending = 0;

  // Kept, because a change can be undone after the page was closed.
  late final AppController _controller = widget.controller;
  late ScaffoldMessengerState _messenger;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.of(context);
  }

  // What the page shows of the chosen production, read once per change.
  _View? _view;
  (int, String?)? _viewFor;

  _View? _currentView() {
    final key = (_controller.dataVersion, _selected);
    if (_viewFor == key) return _view;
    _viewFor = key;
    final record = _record;
    if (record == null) return _view = null;
    final cast = ProductionCast.fromRecord(record);
    final memberships = ensembleMemberships(cast)
      ..sort(
        (a, b) => normalizeName(
          _name(a.personId),
        ).compareTo(normalizeName(_name(b.personId))),
      );
    final now = _controller.now;
    return _view = (
      cast: cast,
      byHand: memberships.where((m) => m.byHand).toList(),
      viaCasting: memberships.where((m) => !m.byHand).toList(),
      events: _controller.events
          .where(
            (e) =>
                e.productionIds.contains(cast.id) &&
                e.slotPoolId == null &&
                (e.endsAt ?? e.startsAt)?.isAfter(now) == true,
          )
          .length,
      choices: [
        for (final p in _choices)
          (
            id: textValue(p['id']),
            label:
                '${textValue(p['title'])}'
                '${p['scriptDraft'] == true ? ' (Entwurf)' : ''}',
            people: ProductionCast.fromRecord(p).ensemble.length,
          ),
      ],
    );
  }

  /// Active productions, newest first, plus the chosen one when archived.
  List<JsonMap> get _choices => _controller.productionRecords
      .where((p) => p['archived'] != true || p['id'] == _selected)
      .toList();

  JsonMap? get _record {
    final choices = _choices;
    return choices.where((p) => p['id'] == _selected).firstOrNull ??
        choices.where((p) => p['scriptDraft'] != true).firstOrNull ??
        choices.firstOrNull;
  }

  TheaterMember? _member(int id) => _controller.memberById(id);

  String _name(int id) => _member(id)?.name ?? 'Unbekannte Person';

  Widget _avatar(int id) {
    final member = _member(id);
    return MemberAvatar(
      controller: _controller,
      avatarId: member?.avatarId,
      initials: member?.initials.isNotEmpty == true
          ? member!.initials
          : (member?.name.isNotEmpty == true ? member!.name[0] : '?'),
    );
  }

  /// Sends [changes]; the confirmation comes from [done] with the server's
  /// reply, [undo] reverts them from the SnackBar.
  Future<void> _apply(
    String productionId,
    List<JsonMap> changes, {
    required String Function(JsonMap? data) done,
    required String queued,
    List<JsonMap>? undo,
  }) async {
    if (mounted) setState(() => _pending++);
    try {
      final result = await _controller.performActionWithResult({
        'action': 'production.cast',
        'id': productionId,
        'changes': changes,
      });
      final message = outcomeText(
        result.outcome,
        done: done(result.data),
        queued: queued,
      );
      if (undo == null) {
        _messenger.showSnackBar(SnackBar(content: Text(message)));
        return;
      }
      showActionMessage(
        _messenger,
        message,
        actionLabel: 'Rückgängig',
        onAction: () => _apply(
          productionId,
          undo,
          done: (_) => 'Rückgängig gemacht.',
          queued: 'Rückgängig vorgemerkt – wird bei Verbindung gesendet.',
        ),
      );
    } catch (e) {
      _messenger.showSnackBar(SnackBar(content: Text(userMessage(e))));
    } finally {
      if (mounted) setState(() => _pending--);
    }
  }

  Future<void> _add(ProductionCast cast) async {
    // Active people not yet in the ensemble.
    final ensemble = cast.ensemble;
    final person = await pickPerson(
      context,
      _controller,
      title: 'Zum Ensemble hinzufügen',
      people: [
        for (final m in _controller.members)
          if (m.active && !ensemble.contains(m.id)) m,
      ]..sort((a, b) => normalizeName(a.name).compareTo(normalizeName(b.name))),
    );
    if (person == null || !mounted) return;
    final personId = person.id;
    final name = _name(personId);
    await _apply(
      cast.id,
      [
        // The server tells the person once if events now apply to them.
        {'kind': 'member', 'personId': personId, 'on': true, 'notify': true},
      ],
      done: (data) {
        final count = intValue(jsonMap(data?['newEvents'])['$personId']);
        final notified = jsonList(
          data?['notified'],
        ).map(intValue).contains(personId);
        if (count == 0) return '$name gehört jetzt zum Ensemble.';
        return '$name gehört jetzt zum Ensemble. '
            '${count == 1 ? '1 kommender Termin gilt' : '$count kommende Termine gelten'} '
            'jetzt auch für $name'
            '${notified ? ' – eine kurze Push-Info ist unterwegs' : ''}.';
      },
      queued: '$name vorgemerkt – wird bei Verbindung gesendet.',
      undo: [
        {'kind': 'member', 'personId': personId, 'on': false},
      ],
    );
  }

  Future<void> _remove(ProductionCast cast, EnsembleMembership m) async {
    final name = _name(m.personId);
    await _apply(
      cast.id,
      [
        {'kind': 'member', 'personId': m.personId, 'on': false},
      ],
      done: (_) => m.viaCasting
          ? '$name ist nicht mehr unter „Weitere Mitwirkende“, bleibt aber '
                'über ${m.castingReasons.join(' und ')} im Ensemble.'
          : '$name gehört nicht mehr zum Ensemble und sieht Termine nur '
                'fürs Ensemble nicht mehr.',
      queued: 'Änderung vorgemerkt – wird bei Verbindung gesendet.',
      // Undo restores the function, but never notifies again.
      undo: [
        {
          'kind': 'member',
          'personId': m.personId,
          'on': true,
          if (m.function != null) 'function': m.function,
        },
      ],
    );
  }

  Future<void> _openCasting(String productionId) => openPage(
    context,
    CastingScreen(controller: _controller, productionId: productionId),
  );

  /// Cast people and directors leave the ensemble only through casting.
  Future<void> _explain(ProductionCast cast, EnsembleMembership m) async {
    final name = _name(m.personId);
    final open = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$name gehört über die Besetzung dazu'),
        content: Text(
          'Grund: ${m.castingReasons.join(', ')}.\n\n'
          'Wer eine Rolle spielt oder Regie führt, gehört automatisch zum '
          'Ensemble und lässt sich hier nicht entfernen. Dafür unter '
          '„Besetzung & Team“ die Rolle anders besetzen oder die Regie '
          'ändern.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Schließen'),
          ),
          FilledButton(
            key: const ValueKey('ensemble-open-casting'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Zur Besetzung'),
          ),
        ],
      ),
    );
    if (open == true && mounted) await _openCasting(cast.id);
  }

  @override
  Widget build(BuildContext context) => AdminPage(
    controller: _controller,
    title: 'Ensembles & Verteiler',
    actions: [
      if (_pending > 0)
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: StageSpace.l),
          child: SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
    ],
    slivers: (context) {
      final view = _currentView();
      return [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            StageSpace.page(context),
            StageSpace.m,
            StageSpace.page(context),
            StageSpace.xxl + MediaQuery.paddingOf(context).bottom,
          ),
          sliver: view == null
              ? const SliverToBoxAdapter(
                  child: EmptyState(
                    icon: Icons.diversity_3_outlined,
                    title: 'Noch keine aktive Produktion',
                    message:
                        'Lege unter „Produktionen & Besetzung“ eine Produktion '
                        'an.',
                  ),
                )
              : SliverMainAxisGroup(slivers: _content(context, view)),
        ),
      ];
    },
  );

  static Widget _box(Widget child) => SliverToBoxAdapter(child: child);

  Widget _note(BuildContext context, String text) => _box(
    Padding(
      padding: const EdgeInsets.only(bottom: StageSpace.s),
      child: Text(
        text,
        style: StageText.note.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ),
  );

  List<Widget> _content(BuildContext context, _View view) {
    final cast = view.cast, byHand = view.byHand, viaCasting = view.viaCasting;
    return [
      if (view.choices.length > 1)
        _box(
          Padding(
            padding: const EdgeInsets.only(bottom: StageSpace.m),
            child: FilterChips(
              options: [
                for (final p in view.choices)
                  FilterOption(
                    p.id,
                    p.label,
                    count: p.people,
                    key: ValueKey('ensemble-production-${p.id}'),
                  ),
              ],
              selected: cast.id,
              onSelected: (id) => setState(() => _selected = id),
            ),
          ),
        ),
      _box(_summary(context, view)),
      _box(SectionHead('Weitere Mitwirkende', count: byHand.length)),
      _note(
        context,
        'Von Hand hinzugefügt, ohne Rolle im Drehbuch – z. B. Technik, '
        'Maske, Souffleuse oder wer bei den Proben dabei sein soll.',
      ),
      if (byHand.isEmpty)
        _box(const EmptyRow('Noch niemand von Hand hinzugefügt.')),
      SliverRowSheet.builder(
        itemCount: byHand.length + 1,
        itemBuilder: (_, i) => i < byHand.length
            ? _byHandRow(cast, byHand[i])
            : SheetRow(
                key: const ValueKey('ensemble-add'),
                icon: Icons.person_add_alt,
                title: 'Person hinzufügen',
                onTap: () => _add(cast),
              ),
      ),
      _box(SectionHead('Über Rollen & Regie', count: viaCasting.length)),
      _note(
        context,
        'Gehören über die Rollenbesetzung oder die Regie automatisch '
        'dazu. Ändern lässt sich das unter „Besetzung & Team“.',
      ),
      if (viaCasting.isEmpty)
        _box(
          const EmptyRow(
            'Noch keine Rolle besetzt und keine Regie eingetragen.',
          ),
        ),
      SliverRowSheet.builder(
        itemCount: viaCasting.length + 1,
        itemBuilder: (_, i) => i < viaCasting.length
            ? _castingRow(context, cast, viaCasting[i])
            : SheetRow(
                key: const ValueKey('ensemble-casting'),
                icon: Icons.theater_comedy_outlined,
                title: 'Besetzung & Team öffnen',
                onTap: () => _openCasting(cast.id),
              ),
      ),
    ];
  }

  Widget _summary(BuildContext context, _View view) {
    final scheme = Theme.of(context).colorScheme;
    return RowSheet(
      key: const ValueKey('ensemble-summary'),
      leading: false,
      children: [
        Padding(
          padding: const EdgeInsets.all(StageSpace.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              WholeText(
                view.cast.title,
                style: StageText.section.copyWith(color: scheme.onSurface),
              ),
              const SizedBox(height: StageSpace.s),
              const Text(
                'Wer hier steht, sieht die Termine, Mitteilungen und '
                'Abstimmungen, die an das Ensemble dieses Stücks gehen.',
              ),
              const SizedBox(height: StageSpace.m),
              Wrap(
                spacing: StageSpace.s,
                runSpacing: StageSpace.s,
                children: [
                  StatePill(
                    Fmt.count(view.cast.ensemble.length, 'Person', 'Personen'),
                    color: scheme.secondary,
                    icon: Icons.groups_outlined,
                  ),
                  StatePill(
                    Fmt.count(
                      view.events,
                      'kommender Termin nur fürs Ensemble',
                      'kommende Termine nur fürs Ensemble',
                    ),
                    color: scheme.tertiary,
                    icon: Icons.event_outlined,
                  ),
                ],
              ),
              const SizedBox(height: StageSpace.m),
              Text(
                'Änderungen werden sofort gespeichert.',
                style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _inactive(int id, String text) =>
      _member(id)?.active == false ? '$text · Inaktiv' : text;

  Widget _byHandRow(ProductionCast cast, EnsembleMembership m) => SheetRow(
    key: ValueKey('ensemble-member-${m.personId}'),
    leading: _avatar(m.personId),
    title: _name(m.personId),
    subtitle: _inactive(
      m.personId,
      [m.function ?? 'Weitere Mitwirkende', ...m.castingReasons].join(' · '),
    ),
    trailing: IconButton(
      key: ValueKey('ensemble-remove-${m.personId}'),
      tooltip: '${_name(m.personId)} entfernen',
      icon: const Icon(Icons.remove_circle_outline),
      onPressed: () => _remove(cast, m),
    ),
  );

  Widget _castingRow(
    BuildContext context,
    ProductionCast cast,
    EnsembleMembership m,
  ) => SheetRow(
    key: ValueKey('ensemble-member-${m.personId}'),
    leading: _avatar(m.personId),
    title: _name(m.personId),
    subtitle: _inactive(m.personId, m.castingReasons.join(' · ')),
    onTap: () => _explain(cast, m),
    // The whole row explains why there is nothing to remove.
    trailing: Padding(
      key: ValueKey('ensemble-locked-${m.personId}'),
      padding: const EdgeInsets.all(StageSpace.m),
      child: Icon(
        Icons.lock_outline,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        semanticLabel: 'Über die Besetzung im Ensemble',
      ),
    ),
  );
}

typedef _View = ({
  ProductionCast cast,
  List<EnsembleMembership> byHand,
  List<EnsembleMembership> viaCasting,

  /// Upcoming events limited to this ensemble.
  int events,
  List<({String id, String label, int people})> choices,
});

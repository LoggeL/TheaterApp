import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/layout/breakpoints.dart';
import '../../../shared/widgets.dart';
import '../domain/casting.dart';

/// Common team functions offered as one-tap choices.
const teamFunctionChoices = [
  'Licht',
  'Ton',
  'Maske',
  'Kostüm',
  'Requisite',
  'Bühnenbau',
  'Souffleuse',
  'Inspizienz',
];

/// "Besetzung & Team": who plays which script role, who directs and who else
/// belongs to a production. Changes are sent one by one (`production.cast`),
/// so a single assignment never overwrites the rest of the production.
class CastingScreen extends StatefulWidget {
  const CastingScreen({
    super.key,
    required this.controller,
    required this.productionId,
  });
  final AppController controller;
  final String productionId;
  @override
  State<CastingScreen> createState() => _CastingScreenState();
}

class _CastingScreenState extends State<CastingScreen> {
  int _pending = 0;
  bool _onlyOpen = false;

  // Kept, because a change can be undone after the page was closed.
  late final AppController _controller = widget.controller;
  late final String _id = widget.productionId;
  late ScaffoldMessengerState _messenger;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.of(context);
  }

  @override
  void initState() {
    super.initState();
    // The script's dialogue sorts the roles by size; without it they stay
    // alphabetical. Loading keeps it offline for the reader as well.
    final record = _record;
    if (record != null &&
        textValue(record['revision']).isNotEmpty &&
        jsonList(record['roles']).isNotEmpty &&
        !_controller.scripts.containsKey(widget.productionId)) {
      // After the first frame: loading notifies the controller, and the page
      // that opened this one may still be building in reaction to it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _controller.loadScript(widget.productionId);
      });
    }
  }

  JsonMap? get _record => _controller.productionRecords
      .where((p) => p['id'] == widget.productionId)
      .firstOrNull;

  /// Sends [changes]; [undo] reverts them from the confirmation SnackBar.
  Future<void> _apply(
    List<JsonMap> changes, {
    String? done,
    List<JsonMap>? undo,
  }) async {
    if (mounted) setState(() => _pending++);
    try {
      await _controller.performAction({
        'action': 'production.cast',
        'id': _id,
        'changes': changes,
      });
      if (mounted && done != null) {
        showDone(
          context,
          done,
          actionLabel: undo == null ? null : 'Rückgängig',
          onAction: undo == null ? null : () => _apply(undo),
        );
      }
    } catch (e) {
      _messenger.showSnackBar(SnackBar(content: Text(userMessage(e))));
    } finally {
      if (mounted) setState(() => _pending--);
    }
  }

  TheaterMember? _member(int? id) =>
      id == null ? null : _controller.memberById(id);

  // What the page shows of the production; the suggestions compare every
  // open role with every person, so they are kept while nothing changed.
  _View? _view;
  (int, ScriptDocument?)? _viewFor;

  _View? _currentView() {
    final record = _record;
    if (record == null) return null;
    final key = (_controller.dataVersion, _controller.scripts[_id]);
    if (_viewFor == key) return _view;
    _viewFor = key;
    final cast = ProductionCast.fromRecord(record);
    final counts = roleLineCounts(key.$2);
    final roles = rolesByImportance(cast.roles, counts);
    return _view = (
      cast: cast,
      counts: counts,
      roles: roles,
      open: [
        for (final r in roles)
          if (!cast.isCast(r.id)) r,
      ],
      suggestions: {
        for (final s in castingSuggestions(cast, _controller.members, [
          for (final p in _controller.productionRecords)
            if (p['id'] != cast.id) ProductionCast.fromRecord(p),
        ], order: roles))
          s.role.id: s,
      },
      ensemble: cast.ensemble.toList()
        ..sort(
          (a, b) => normalizeName(_name(a)).compareTo(normalizeName(_name(b))),
        ),
    );
  }

  String _name(int id) => _member(id)?.name ?? 'Unbekannte Person';

  Widget _avatar(int? id) {
    final member = _member(id);
    return MemberAvatar(
      controller: _controller,
      avatarId: member?.avatarId,
      initials: member?.initials.isNotEmpty == true
          ? member!.initials
          : (member?.name.isNotEmpty == true ? member!.name[0] : '?'),
    );
  }

  Future<void> _castRole(
    ProductionCast cast,
    ScriptRole role,
    CastingSuggestion? suggestion,
  ) async {
    final current = cast.personFor(role.id);
    final person = await _choosePerson(
      cast,
      title: 'Rolle „${role.name}“ besetzen',
      current: current,
      suggestion: suggestion,
    );
    if (person == null || person.id == current) return;
    await _apply([_roleChange(role, person.id, previous: current)]);
  }

  static JsonMap _roleChange(ScriptRole role, int? personId, {int? previous}) =>
      {
        'kind': 'role',
        'roleId': role.id,
        'personId': personId,
        'previous': previous,
      };

  Future<TheaterMember?> _choosePerson(
    ProductionCast cast, {
    required String title,
    int? current,
    CastingSuggestion? suggestion,
    Set<int> exclude = const {},
  }) => pickPerson(
    context,
    _controller,
    title: title,
    people: [
      for (final m in _controller.members)
        if ((m.active || m.id == current) && !exclude.contains(m.id)) m,
    ]..sort((a, b) => normalizeName(a.name).compareTo(normalizeName(b.name))),
    suggested: {?suggestion?.personId},
    detail: (m) => [
      if (m.id == current) 'Bisher besetzt',
      if (m.id == suggestion?.personId) suggestion!.reason,
      if (cast.dutiesOf(m.id).isNotEmpty)
        'Hier: ${cast.dutiesOf(m.id).join(', ')}',
      if (m.roleIds.isNotEmpty) _controller.roleNames(m.roleIds),
      if (!m.active) 'Inaktiv',
    ].join(' · '),
  );

  Future<String?> _editFunction(String name, String current) async {
    final result = await showDialog<String>(
      context: context,
      builder: (context) => _FunctionDialog(name: name, current: current),
    );
    return result?.trim();
  }

  @override
  Widget build(BuildContext context) => AdminScaffold(
    controller: _controller,
    title: 'Besetzung & Team',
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
    body: (context) {
      final view = _currentView();
      return view == null
          ? const Center(child: Text('Die Produktion ist nicht verfügbar.'))
          : _content(context, view);
    },
  );

  Widget _content(BuildContext context, _View view) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= Breakpoints.rail;
      final left = [..._summary(context, view), ..._roles(context, view)];
      final right = [
        ..._directors(context, view.cast, top: wide ? 0 : null),
        ..._team(context, view.cast),
        ..._ensemble(context, view),
      ];
      final side = StageSpace.page(context);
      final maxWidth = wide ? Breakpoints.wideWidth : Breakpoints.readableWidth;
      final margin = (constraints.maxWidth - maxWidth) / 2;
      return RefreshIndicator(
        onRefresh: () => refreshWithFeedback(context, _controller),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                margin > side ? margin : side,
                StageSpace.m,
                margin > side ? margin : side,
                StageSpace.xxl + MediaQuery.paddingOf(context).bottom,
              ),
              sliver: wide
                  ? SliverCrossAxisGroup(
                      slivers: [
                        SliverCrossAxisExpanded(
                          flex: 3,
                          sliver: SliverMainAxisGroup(slivers: left),
                        ),
                        const SliverConstrainedCrossAxis(
                          maxExtent: StageSpace.xl,
                          sliver: SliverToBoxAdapter(),
                        ),
                        SliverCrossAxisExpanded(
                          flex: 2,
                          sliver: SliverMainAxisGroup(slivers: right),
                        ),
                      ],
                    )
                  : SliverMainAxisGroup(slivers: [...left, ...right]),
            ),
          ],
        ),
      );
    },
  );

  static Widget _box(Widget child) => SliverToBoxAdapter(child: child);

  static Widget _rows(int count, Widget Function(int index) row) =>
      SliverRowSheet.builder(itemCount: count, itemBuilder: (_, i) => row(i));

  Widget _note(String text) => _box(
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

  List<Widget> _summary(BuildContext context, _View view) {
    final scheme = Theme.of(context).colorScheme;
    final total = view.roles.length, open = view.open.length;
    return [
      _box(
        RowSheet(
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
                  if (total == 0)
                    Text(
                      '${view.cast.awaitsRoles
                          ? 'Das Drehbuch wird gerade geschrieben. Rollen lassen '
                                'sich besetzen, sobald es zum ersten Mal '
                                'veröffentlicht ist.'
                          : _controller.supports('scriptEditor')
                          ? 'Noch keine Rollen – sie kommen mit dem Drehbuch.'
                          : 'Noch keine Rollen – sie erscheinen nach dem '
                                'Drehbuchimport.'} '
                      'Regie und Team lassen sich schon zuordnen.',
                      key: const ValueKey('casting-no-roles'),
                    )
                  else ...[
                    Text(
                      '${total - open} von $total Rollen besetzt',
                      key: const ValueKey('casting-progress'),
                    ),
                    const SizedBox(height: StageSpace.s),
                    LinearProgressIndicator(
                      value: (total - open) / total,
                      minHeight: 8,
                      borderRadius: StageRadius.controlAll,
                    ),
                  ],
                  const SizedBox(height: StageSpace.m),
                  Wrap(
                    spacing: StageSpace.s,
                    runSpacing: StageSpace.s,
                    children: [
                      if (open > 0)
                        StatePill(
                          '${Fmt.count(open, 'Rolle', 'Rollen')} offen',
                          color: scheme.error,
                          icon: Icons.error_outline,
                        ),
                      StatePill(
                        'Ensemble: ${Fmt.count(view.ensemble.length, 'Person', 'Personen')}',
                        color: scheme.secondary,
                        icon: Icons.groups_outlined,
                      ),
                    ],
                  ),
                  const SizedBox(height: StageSpace.m),
                  Text(
                    'Änderungen werden sofort gespeichert.',
                    style: StageText.note.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ];
  }

  /// Takes over every suggestion at once; the single ones stand in the rows
  /// of their roles.
  Widget _acceptAll(BuildContext context, List<CastingSuggestion> all) {
    final green = StageTheme.greenTone.of(Theme.of(context).brightness);
    return RowSheet(
      key: const ValueKey('casting-suggestions'),
      children: [
        SheetRow(
          icon: Icons.auto_awesome_outlined,
          iconColor: green,
          title: '${all.length} automatische Vorschläge',
          subtitle:
              'Aus dem Drehbuch und früheren Besetzungen. Bitte kurz prüfen, '
              'bevor du sie übernimmst.',
          below: FilledButton.icon(
            key: const ValueKey('casting-accept-all'),
            onPressed: () => _apply([
              for (final s in all) _roleChange(s.role, s.personId),
            ], done: '${all.length} Rollen besetzt.'),
            icon: const Icon(Icons.done_all),
            label: Text('Alle Vorschläge übernehmen (${all.length})'),
          ),
        ),
      ],
    );
  }

  List<Widget> _roles(BuildContext context, _View view) {
    final roles = view.roles;
    if (roles.isEmpty) return const [];
    final shown = _onlyOpen ? view.open : roles;
    final suggestions = view.suggestions.values.toList();
    final sortedByLines = roles.any((r) => linesOf(r, view.counts) > 0);
    return [
      _box(
        SectionHead(
          'Rollen aus dem Drehbuch',
          trailing: FilterChip(
            key: const ValueKey('casting-only-open'),
            label: Text('Nur offene (${view.open.length})'),
            selected: _onlyOpen,
            onSelected: (on) => setState(() => _onlyOpen = on),
          ),
        ),
      ),
      _note(
        sortedByLines
            ? 'Sortiert nach Textmenge. Tippe auf eine Rolle, um sie zu besetzen.'
            : 'Alphabetisch sortiert. Tippe auf eine Rolle, um sie zu besetzen.',
      ),
      if (suggestions.length > 1)
        _box(
          Padding(
            padding: const EdgeInsets.only(bottom: StageSpace.m),
            child: _acceptAll(context, suggestions),
          ),
        ),
      if (shown.isEmpty)
        _box(const EmptyRow('Alle Rollen sind besetzt.'))
      else
        _rows(shown.length, (i) => _roleRow(context, view, shown[i])),
    ];
  }

  Widget _roleRow(BuildContext context, _View view, ScriptRole role) {
    final scheme = Theme.of(context).colorScheme;
    final cast = view.cast, suggestion = view.suggestions[role.id];
    final lines = linesOf(role, view.counts);
    final personId = cast.personFor(role.id);
    final open = personId == null;
    final details = [
      if (lines > 0) lines == 1 ? '1 Textstelle' : '$lines Textstellen',
      if (role.actor.isNotEmpty &&
          normalizeName(role.actor) != normalizeName(_name(personId ?? -1)))
        'Drehbuch: ${role.actor}',
    ];
    final note = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    return SheetRow(
      key: ValueKey('casting-role-${role.id}'),
      leading: open ? const IconBlock(Icons.person_add_alt) : _avatar(personId),
      title: role.name,
      strong: true,
      subtitleWidget: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            open ? 'Noch nicht besetzt' : _name(personId),
            style: open ? note.copyWith(fontWeight: FontWeight.w700) : null,
          ),
          if (details.isNotEmpty) Text(details.join(' · '), style: note),
        ],
      ),
      trailing: open
          ? null
          : IconButton(
              tooltip: '${role.name}: Besetzung entfernen',
              icon: const Icon(Icons.remove_circle_outline),
              onPressed: () => _apply(
                [_roleChange(role, null, previous: personId)],
                done: '${role.name} ist wieder offen.',
                undo: [_roleChange(role, personId)],
              ),
            ),
      below: suggestion == null ? null : _suggestion(context, suggestion),
      onTap: () => _castRole(cast, role, suggestion),
    );
  }

  Widget _suggestion(BuildContext context, CastingSuggestion s) {
    final scheme = Theme.of(context).colorScheme;
    final large = StageText.isLarge(context);
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Vorschlag: ${_name(s.personId)}', style: StageText.chip),
        Text(
          s.reason,
          style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
    final accept = OutlinedButton(
      key: ValueKey('casting-accept-${s.role.id}'),
      onPressed: () => _apply([
        _roleChange(s.role, s.personId),
      ], done: '${s.role.name}: ${_name(s.personId)}'),
      child: const Text('Übernehmen'),
    );
    if (large) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          text,
          const SizedBox(height: StageSpace.s),
          accept,
        ],
      );
    }
    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: SheetRow.leadingSize + StageSpace.m,
      ),
      child: Row(
        children: [
          Expanded(child: text),
          const SizedBox(width: StageSpace.s),
          accept,
        ],
      ),
    );
  }

  Widget _personRow({
    required Key key,
    required int personId,
    required String subtitle,
    required String removeTooltip,
    required VoidCallback onRemove,
    VoidCallback? onTap,
  }) => SheetRow(
    key: key,
    leading: _avatar(personId),
    title: _name(personId),
    subtitle: _member(personId)?.active == false
        ? '$subtitle · Inaktiv'
        : subtitle,
    onTap: onTap,
    trailing: IconButton(
      tooltip: removeTooltip,
      icon: const Icon(Icons.remove_circle_outline),
      onPressed: onRemove,
    ),
  );

  /// The last row of a group: chooses somebody and adds them with [change].
  Widget _addRow({
    required Key key,
    required String label,
    required String title,
    required ProductionCast cast,
    required Iterable<int> exclude,
    required JsonMap Function(int personId) change,
  }) => SheetRow(
    key: key,
    icon: Icons.person_add_alt,
    title: label,
    onTap: () async {
      final person = await _choosePerson(
        cast,
        title: title,
        exclude: exclude.toSet(),
      );
      if (person != null) await _apply([change(person.id)]);
    },
  );

  List<Widget> _directors(
    BuildContext context,
    ProductionCast cast, {
    double? top,
  }) => [
    _box(SectionHead('Regie', top: top ?? StageSpace.xl)),
    _rows(cast.directors.length + 1, (i) {
      if (i == cast.directors.length) {
        return _addRow(
          key: const ValueKey('casting-add-director'),
          label: 'Regie hinzufügen',
          title: 'Regie hinzufügen',
          cast: cast,
          exclude: cast.directors,
          change: (id) => {'kind': 'director', 'personId': id, 'on': true},
        );
      }
      final id = cast.directors[i];
      return _personRow(
        key: ValueKey('casting-director-$id'),
        personId: id,
        subtitle: 'Darf den gemeinsamen Fokus im Drehbuch setzen',
        removeTooltip: '${_name(id)} aus der Regie entfernen',
        onRemove: () => _apply(
          [
            {'kind': 'director', 'personId': id, 'on': false},
          ],
          done: '${_name(id)} ist nicht mehr in der Regie.',
          undo: [
            {'kind': 'director', 'personId': id, 'on': true},
          ],
        ),
      );
    }),
  ];

  List<Widget> _team(BuildContext context, ProductionCast cast) => [
    _box(const SectionHead('Team & Mitwirkende')),
    _note(
      'Technik, Maske, Souffleuse … – Personen ohne Rolle im Drehbuch. '
      'Tippe auf eine Person, um ihre Funktion einzutragen.',
    ),
    _rows(cast.team.length + 1, (i) {
      if (i == cast.team.length) {
        return _addRow(
          key: const ValueKey('casting-add-team'),
          label: 'Person hinzufügen',
          title: 'Person zum Team hinzufügen',
          cast: cast,
          exclude: cast.team,
          change: (id) => {'kind': 'member', 'personId': id, 'on': true},
        );
      }
      final id = cast.team[i];
      return _personRow(
        key: ValueKey('casting-team-$id'),
        personId: id,
        subtitle: cast.functions[id] ?? 'Funktion ergänzen',
        removeTooltip: '${_name(id)} aus dem Team entfernen',
        onRemove: () => _apply(
          [
            {'kind': 'member', 'personId': id, 'on': false},
          ],
          done: '${_name(id)} ist nicht mehr im Team.',
          undo: [
            {
              'kind': 'member',
              'personId': id,
              'on': true,
              // Removing also dropped the function; undo brings it back.
              if (cast.functions[id] != null) 'function': cast.functions[id],
            },
          ],
        ),
        onTap: () async {
          final label = await _editFunction(
            _name(id),
            cast.functions[id] ?? '',
          );
          if (label == null || label == (cast.functions[id] ?? '')) return;
          await _apply([
            {'kind': 'member', 'personId': id, 'function': label},
          ]);
        },
      );
    }),
  ];

  List<Widget> _ensemble(BuildContext context, _View view) {
    final people = view.ensemble;
    return [
      _box(SectionHead('Ensemble (${people.length})')),
      _note(
        'Besetzung, Regie und Team. Das Ensemble lässt sich bei Terminen, '
        'Push und Mitteilungen als Empfänger wählen.',
      ),
      if (people.isEmpty)
        _box(const EmptyRow('Noch niemand zugeordnet.'))
      else
        _rows(
          people.length,
          (i) => SheetRow(
            key: ValueKey('casting-ensemble-${people[i]}'),
            leading: _avatar(people[i]),
            title: _name(people[i]),
            subtitle: view.cast.dutiesOf(people[i]).join(' · '),
          ),
        ),
    ];
  }
}

typedef _View = ({
  ProductionCast cast,

  /// Spoken lines per role, see [linesOf].
  Map<String, int> counts,

  /// All roles in the order of the page, and those nobody plays yet.
  List<ScriptRole> roles,
  List<ScriptRole> open,

  /// By role, in the order of the page.
  Map<String, CastingSuggestion> suggestions,

  /// Everyone involved by name.
  List<int> ensemble,
});

/// Edits a team member's function; owns its text field controller so the
/// closing animation never sees a disposed one.
class _FunctionDialog extends StatefulWidget {
  const _FunctionDialog({required this.name, required this.current});
  final String name, current;
  @override
  State<_FunctionDialog> createState() => _FunctionDialogState();
}

class _FunctionDialogState extends State<_FunctionDialog> {
  late final _text = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Funktion von ${widget.name}'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const ValueKey('casting-function-field'),
            controller: _text,
            autofocus: true,
            maxLength: 60,
            decoration: const InputDecoration(
              labelText: 'Funktion',
              hintText: 'z. B. Licht oder Souffleuse',
            ),
            onSubmitted: (v) => Navigator.pop(context, v),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final choice in teamFunctionChoices)
                ActionChip(
                  label: Text(choice),
                  onPressed: () => Navigator.pop(context, choice),
                ),
            ],
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _text.text),
        child: const Text('Übernehmen'),
      ),
    ],
  );
}

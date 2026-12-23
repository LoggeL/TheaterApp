import 'package:flutter/material.dart';

import '../../app/theme/stage_tokens.dart';
import '../../core/app_controller.dart';
import '../../core/models.dart';
import '../../features/casting/domain/casting.dart' show normalizeName;
import '../format.dart';
import '../layout/breakpoints.dart';
import '../navigation.dart';
import '../widgets/admin_list_page.dart' show SearchField;
import '../widgets/bottom_action_bar.dart';
import '../widgets/empty_state.dart';
import '../widgets/filter_chips.dart';
import '../widgets/member_avatar.dart';
import '../widgets/page_header.dart';
import '../widgets/row_sheet.dart';
import 'recipients.dart';

/// Chooses plays, roles and people in one place; null when cancelled. Covers
/// the screen on phones and is a dialog on wider windows.
Future<Recipients?> pickAudience(
  BuildContext context,
  AppController controller,
  Recipients value, {
  String title = 'Empfänger',
}) => _open(
  context,
  AudiencePickerScreen(controller: controller, value: value, title: title),
);

/// Chooses a single person; null when cancelled. [people] defaults to the
/// active members, [suggested] ones come first, [detail] is the second line
/// (their roles when not set).
Future<TheaterMember?> pickPerson(
  BuildContext context,
  AppController controller, {
  String title = 'Person wählen',
  List<TheaterMember>? people,
  Set<int> suggested = const {},
  String? Function(TheaterMember member)? detail,
}) => _open(
  context,
  PersonPickerScreen(
    controller: controller,
    title: title,
    people: people,
    suggested: suggested,
    detail: detail,
  ),
);

Future<T?> _open<T>(BuildContext context, Widget screen) {
  final size = MediaQuery.sizeOf(context);
  if (size.width < Breakpoints.compact) {
    return openPage<T>(context, screen, fullscreen: true);
  }
  return showDialog<T>(
    context: context,
    builder: (_) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: SizedBox(width: 560, height: size.height * .85, child: screen),
    ),
  );
}

/// The names behind „Erreicht 28 Personen“.
Future<void> showAudienceNames(
  BuildContext context,
  AppController controller,
  List<TheaterMember> people,
) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (context) => ConstrainedBox(
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * .75,
    ),
    child: CustomScrollView(
      shrinkWrap: true,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: StageSpace.l),
          sliver: SliverToBoxAdapter(
            child: SectionHead(
              Fmt.count(people.length, 'Person', 'Personen'),
              top: 0,
            ),
          ),
        ),
        SliverRowSheet.builder(
          padding: const EdgeInsets.fromLTRB(
            StageSpace.l,
            0,
            StageSpace.l,
            StageSpace.xl,
          ),
          itemCount: people.length,
          itemBuilder: (context, i) => _PersonRow(
            controller: controller,
            member: people[i],
            detail: controller.roleNames(people[i].roleIds),
          ),
        ),
      ],
    ),
  ),
);

class _PersonRow extends StatelessWidget {
  const _PersonRow({
    super.key,
    required this.controller,
    required this.member,
    this.detail,
    this.trailing,
    this.checked,
    this.onTap,
  });
  final AppController controller;
  final TheaterMember member;
  final String? detail;
  final Widget? trailing;
  final bool? checked;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => SheetRow(
    leading: ExcludeSemantics(
      child: MemberAvatar(
        controller: controller,
        avatarId: member.avatarId,
        initials: member.initials,
        radius: 20,
      ),
    ),
    title: member.name,
    subtitle: detail == null || detail!.isEmpty ? null : detail,
    trailing: trailing,
    checked: checked,
    onTap: onTap,
  );
}

class _Tick extends StatelessWidget {
  const _Tick(this.on);
  final bool on;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Icon(
      on ? Icons.check_box : Icons.check_box_outline_blank,
      color: on ? scheme.primary : scheme.onSurfaceVariant,
    );
  }
}

/// See [pickAudience].
class AudiencePickerScreen extends StatefulWidget {
  const AudiencePickerScreen({
    super.key,
    required this.controller,
    required this.value,
    required this.title,
  });
  final AppController controller;
  final Recipients value;
  final String title;
  @override
  State<AudiencePickerScreen> createState() => _AudiencePickerScreenState();
}

class _AudiencePickerScreenState extends State<AudiencePickerScreen> {
  final _search = TextEditingController();
  late final _roles = {...widget.value.roleIds};
  late final _people = {...widget.value.personIds};
  late final _plays = {...widget.value.productionIds};

  // The page keeps showing what it was opened with: a sync in the meantime
  // must not move rows below a finger.
  late final List<Production> _allPlays = [
    // Nobody else sees a draft, so it is no audience either.
    ...widget.controller.activeProductions.where((p) => !p.scriptDraft),
    // Archived ones only while they are still selected.
    ...widget.controller.archivedProductions.where(
      (p) => _plays.contains(p.id),
    ),
  ];
  late final List<(String, String, int)> _allRoles = [
    for (final role in widget.controller.personRoles)
      (
        textValue(role['id']),
        textValue(role['name']),
        widget.controller
            .recipientsOf([textValue(role['id'])], const [], const [])
            .length,
      ),
  ];
  late final List<(TheaterMember, String, String)> _allPeople = [
    for (final m in widget.controller.members)
      if (m.active || _people.contains(m.id))
        (
          m,
          widget.controller.roleNames(m.roleIds),
          normalizeName('${m.name} ${widget.controller.roleNames(m.roleIds)}'),
        ),
  ];
  List<String> _words = const [];

  bool _matches(String normalized) => _words.every(normalized.contains);

  Recipients get _value => Recipients(
    everyone: false,
    roleIds: _roles,
    personIds: _people,
    productionIds: _plays,
  );

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toggle<V>(Set<V> set, V value) => setState(() {
    if (!set.remove(value)) set.add(value);
  });

  /// The chosen role or play a person is already part of.
  String? _via(TheaterMember m) {
    for (final (id, name, _) in _allRoles) {
      if (_roles.contains(id) && m.roleIds.contains(id)) return name;
    }
    for (final play in _allPlays) {
      if (_plays.contains(play.id) && play.ensemble.contains(m.id)) {
        return play.title;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final side = StageSpace.pageForWidth(0);
    final inset = EdgeInsets.symmetric(horizontal: side);
    final plays = [
      for (final p in _allPlays)
        if (_matches(normalizeName(p.title))) p,
    ];
    final roles = [
      for (final r in _allRoles)
        if (_matches(normalizeName(r.$2))) r,
    ];
    final people = [
      for (final p in _allPeople)
        if (_matches(p.$3)) p,
    ];
    final reached = _value.members(widget.controller).length;
    Widget head(String title) => SliverPadding(
      padding: inset,
      sliver: SliverToBoxAdapter(child: SectionHead(title, top: 20)),
    );
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Column(
        children: [
          Padding(
            padding: inset,
            child: SearchField(
              controller: _search,
              hint: 'Rolle, Stück oder Person suchen',
              onChanged: (value) => setState(() {
                _words = normalizeName(value).split(' ')
                  ..removeWhere((w) => w.isEmpty);
              }),
            ),
          ),
          Expanded(
            child: CustomScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                if (plays.isNotEmpty) ...[
                  head('Stücke'),
                  SliverRowSheet.builder(
                    padding: inset,
                    itemCount: plays.length,
                    itemBuilder: (context, i) {
                      final play = plays[i];
                      final on = _plays.contains(play.id);
                      return SheetRow(
                        icon: Icons.theater_comedy_outlined,
                        title: play.title,
                        subtitle: play.ensemble.isEmpty
                            ? 'Noch niemand besetzt'
                            : '${Fmt.count(play.ensemble.length, 'Person', 'Personen')}: Besetzung, Regie, Team',
                        trailing: _Tick(on),
                        checked: on,
                        onTap: () => _toggle(_plays, play.id),
                      );
                    },
                  ),
                ],
                if (roles.isNotEmpty) ...[
                  head('Rollen'),
                  SliverPadding(
                    padding: inset,
                    sliver: SliverToBoxAdapter(
                      child: Wrap(
                        spacing: StageSpace.s,
                        runSpacing: FilterChips.runSpacing(context),
                        children: [
                          for (final (id, name, count) in roles)
                            FilterChip(
                              avatar: _roles.contains(id)
                                  ? const Icon(Icons.check, size: 18)
                                  : null,
                              label: Text('$name $count'),
                              backgroundColor: Theme.of(
                                context,
                              ).cardTheme.color,
                              selected: _roles.contains(id),
                              onSelected: (_) => _toggle(_roles, id),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
                if (people.isNotEmpty) ...[
                  head('Personen'),
                  SliverRowSheet.builder(
                    padding: inset,
                    itemCount: people.length,
                    itemBuilder: (context, i) {
                      final (member, roleNames, _) = people[i];
                      final on = _people.contains(member.id);
                      final via = on ? null : _via(member);
                      return _PersonRow(
                        key: ValueKey(member.id),
                        controller: widget.controller,
                        member: member,
                        detail: via == null
                            ? roleNames
                            : 'Schon über „$via“ dabei',
                        trailing: _Tick(on),
                        checked: on,
                        onTap: () => _toggle(_people, member.id),
                      );
                    },
                  ),
                ],
                if (plays.isEmpty && roles.isEmpty && people.isEmpty)
                  SliverToBoxAdapter(
                    child: EmptyState(
                      icon: Icons.search_off,
                      title: 'Niemand gefunden für „${_search.text.trim()}“',
                    ),
                  ),
                const SliverToBoxAdapter(
                  child: SizedBox(height: StageSpace.xl),
                ),
              ],
            ),
          ),
          BottomActionBar(
            message: _value.chosen
                ? Fmt.count(reached, 'Person', 'Personen')
                : 'Noch niemand ausgewählt',
            detail: !_value.chosen
                ? null
                : reached == 0
                ? 'Erreicht zurzeit niemanden.'
                : [
                    if (_plays.isNotEmpty)
                      Fmt.count(_plays.length, 'Stück', 'Stücke'),
                    if (_roles.isNotEmpty)
                      Fmt.count(_roles.length, 'Rolle', 'Rollen'),
                    if (_people.isNotEmpty) '${_people.length} einzeln',
                  ].join(' · '),
            action: FilledButton(
              onPressed: () => Navigator.pop(context, _value),
              child: const Text('Übernehmen'),
            ),
          ),
        ],
      ),
      backgroundColor: scheme.surface,
    );
  }
}

/// See [pickPerson].
class PersonPickerScreen extends StatefulWidget {
  const PersonPickerScreen({
    super.key,
    required this.controller,
    required this.title,
    this.people,
    this.suggested = const {},
    this.detail,
  });
  final AppController controller;
  final String title;
  final List<TheaterMember>? people;
  final Set<int> suggested;
  final String? Function(TheaterMember member)? detail;
  @override
  State<PersonPickerScreen> createState() => _PersonPickerScreenState();
}

class _PersonPickerScreenState extends State<PersonPickerScreen> {
  final _search = TextEditingController();
  late final List<(TheaterMember, String, String)> _all = () {
    final people =
        widget.people ??
        [
          for (final m in widget.controller.members)
            if (m.active) m,
        ];
    return [
      for (final first in [true, false])
        for (final m in people)
          if (widget.suggested.contains(m.id) == first)
            (
              m,
              widget.detail?.call(m) ?? widget.controller.roleNames(m.roleIds),
              normalizeName(
                '${m.name} ${widget.controller.roleNames(m.roleIds)}',
              ),
            ),
    ];
  }();
  List<String> _words = const [];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final inset = EdgeInsets.symmetric(horizontal: StageSpace.pageForWidth(0));
    final people = [
      for (final p in _all)
        if (_words.every(p.$3.contains)) p,
    ];
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Column(
        children: [
          Padding(
            padding: inset,
            child: SearchField(
              controller: _search,
              hint: 'Name oder Rolle suchen',
              onChanged: (value) => setState(() {
                _words = normalizeName(value).split(' ')
                  ..removeWhere((w) => w.isEmpty);
              }),
            ),
          ),
          Expanded(
            child: people.isEmpty
                ? SingleChildScrollView(
                    child: EmptyState(
                      icon: Icons.search_off,
                      title: _words.isEmpty
                          ? 'Niemand zur Auswahl'
                          : 'Niemand gefunden für „${_search.text.trim()}“',
                    ),
                  )
                : CustomScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    slivers: [
                      SliverRowSheet.builder(
                        padding: inset.copyWith(
                          top: StageSpace.l,
                          bottom: StageSpace.xl,
                        ),
                        itemCount: people.length,
                        itemBuilder: (context, i) {
                          final (member, detail, _) = people[i];
                          return _PersonRow(
                            key: ValueKey(member.id),
                            controller: widget.controller,
                            member: member,
                            detail: detail,
                            trailing: widget.suggested.contains(member.id)
                                ? const Text('Vorschlag')
                                : const SizedBox.shrink(),
                            onTap: () => Navigator.pop(context, member),
                          );
                        },
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

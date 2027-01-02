import 'package:flutter/material.dart';

import '../../../core/account_permissions.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/visible_listenable_builder.dart';
import '../../casting/ui/script_roles_screen.dart';
import '../../ensemble/admin/member_editor_screen.dart';
import '../data/accounts_api.dart';
import '../domain/account_roster.dart';
import 'access_actions.dart';
import 'access_filter_sheet.dart';
import 'access_row.dart';
import 'access_widgets.dart';
import 'password_reset_dialog.dart';

/// "Personen & Zugänge": waiting registrations on top, one tap away from
/// their approval, then every person with their status and rights, accounts
/// without a person and the inactive people at the end. A row opens the
/// person editor, which holds the whole app access of that person.
class AccountsAdminScreen extends StatefulWidget {
  const AccountsAdminScreen({
    super.key,
    required this.controller,
    this.initialView = 'access',
    this.initialFilter = 'all',
    this.initialStatus,
    this.initialRight,
    this.initialPersonId,
    this.initialUid,
  });
  final AppController controller;

  /// Kept for older callers: `roles` (with [initialFilter] `unassigned`)
  /// opens the script roles, which now live in "Produktionen & Besetzung";
  /// the former views `people` and `accounts` map their [initialFilter]
  /// onto the status filter.
  final String initialView, initialFilter;

  /// Status and rights filter of the list; see [AccountRoster.hasStatus]
  /// and [AccountRoster.hasRight]. `waiting` shows the whole list, since
  /// waiting registrations always stand on top.
  final String? initialStatus, initialRight;

  /// Scrolls to and highlights this person's row, or without one the row of
  /// the account [initialUid] (e.g. from a registration push).
  final int? initialPersonId;
  final String? initialUid;
  @override
  State<AccountsAdminScreen> createState() => _AccountsAdminScreenState();
}

/// The filters above the list with their labels; the rarer states of an
/// account are in the filter sheet.
const _statusFilters = {
  'all': 'Alle',
  'approved': 'Freigegeben',
  'noAccount': 'Ohne Konto',
  'inactive': 'Inaktiv',
};

class _AccountsAdminScreenState extends State<AccountsAdminScreen> {
  // The last loaded roster stays visible while a reload runs.
  AccountRoster? _roster;
  Object? _loadError;
  bool _loading = false;
  late final String _initialStatus = _statusFromCaller();
  late AccessFilter _filter = (
    status: rareAccessStatuses.containsKey(_initialStatus)
        ? _initialStatus
        : 'all',
    right: widget.initialRight ?? 'all',
    roleId: null,
  );
  final _reconsidering = <String>{};

  /// The highlighted row; it is scrolled into view once after loading.
  final _focusRow = GlobalKey();
  final _scroll = ScrollController();
  late bool _scrollPending =
      widget.initialPersonId != null || widget.initialUid != null;

  bool get _scriptRoles => widget.initialView == 'roles';

  /// Maps the filters of the former "Personen" and "Konten" views; the
  /// former waiting filter is the block on top.
  String _statusFromCaller() =>
      widget.initialStatus ??
      switch ((widget.initialView, widget.initialFilter)) {
        ('accounts', 'approved' || 'suspended' || 'rejected') =>
          widget.initialFilter,
        ('people', 'linked') => 'approved',
        ('people', 'unlinked') => 'noAccount',
        _ => 'all',
      };

  @override
  void initState() {
    super.initState();
    if (_scriptRoles) return;
    _loading = true;
    _fetch();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() {
    setState(() => _loading = true);
    return _fetch();
  }

  /// Loads the roster; a failure keeps the previous data and is reported.
  Future<void> _fetch() async {
    try {
      final roster = await fetchRoster(widget.controller);
      if (!mounted) return;
      setState(() {
        _roster = roster;
        _loadError = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_roster != null) showProblem(context, e);
      setState(() => _loadError = e);
    } finally {
      if (mounted) {
        setState(() => _loading = false);
        if (_scrollPending) _scrollToFocus();
      }
    }
  }

  /// Reloads after [action] changed something.
  Future<void> _run(Future<bool> Function() action) async {
    if (await action() && mounted) await _load();
  }

  Future<void> _refresh() async {
    await _load();
    if (mounted) await refreshWithFeedback(context, widget.controller);
  }

  Future<void> _approve(JsonMap a, AccountRoster roster) => _run(() async {
    await openAccountApproval(context, widget.controller, a, roster);
    return true;
  });

  Future<void> _reconsider(JsonMap a) async {
    final uid = textValue(a['uid']);
    if (_reconsidering.contains(uid)) return;
    setState(() => _reconsidering.add(uid));
    try {
      await widget.controller.performAction({
        'action': 'account.reconsider',
        'uid': a['uid'],
        'version': a['version'],
      });
      if (!mounted) return;
      // The registration waits again and shows in the block on top.
      setState(() => _filter = noAccessFilter);
      if (_scroll.hasClients) _scroll.jumpTo(0);
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Erneute Prüfung vorgemerkt.')),
      );
    } catch (e) {
      if (mounted) showProblem(context, e);
    } finally {
      if (mounted) setState(() => _reconsidering.remove(uid));
    }
  }

  /// Creates or edits a person; the list shows the changes after.
  Future<void> _editPerson(JsonMap? m) async {
    await openPage(
      context,
      MemberEditorScreen(controller: widget.controller, member: m),
    );
    if (mounted) await _load();
  }

  /// Walks down the lazily built list until the row it was opened for
  /// exists, then brings that row into view.
  void _scrollToFocus() {
    _scrollPending = false;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      while (mounted && _focusRow.currentContext == null) {
        if (!_scroll.hasClients) return;
        final position = _scroll.position;
        if (position.pixels >= position.maxScrollExtent) return;
        _scroll.jumpTo(
          (position.pixels + position.viewportDimension).clamp(
            0.0,
            position.maxScrollExtent,
          ),
        );
        await WidgetsBinding.instance.endOfFrame;
      }
      final row = _focusRow.currentContext;
      if (row == null || !row.mounted) return;
      await Scrollable.ensureVisible(
        row,
        alignment: .3,
        duration: const Duration(milliseconds: 250),
      );
    });
  }

  // Derived from the roster once, not with every rebuild of the page.
  ({AccountRoster? roster, int version})? _peopleFor;
  late AccountRoster _people;
  List<AccessEntry> _waiting = const [], _listed = const [];

  /// Per person their script roles: of current plays for the row, of all
  /// plays for the search.
  Map<int, ({String current, String all})> _scriptRolesOf = const {};

  /// Without the account list the people come from the app's own data, e.g.
  /// offline, so they can still be edited.
  void _derive() {
    final key = (roster: _roster, version: widget.controller.dataVersion);
    if (_peopleFor == key) return;
    _peopleFor = key;
    _shownFor = null;
    _people =
        _roster ??
        AccountRoster({
          'members': widget.controller.memberRecords,
          'productions': widget.controller.productionRecords,
        });
    _waiting = [
      for (final e in _people.accessEntries)
        if (accessStatus(e) == 'waiting') e,
    ];
    // In the order of their sections.
    final rest = _people.accessEntries.where(
      (e) => accessStatus(e) != 'waiting',
    );
    _listed = [
      ...rest.where((e) => !e.unassigned && !e.inactive),
      ...rest.where((e) => e.unassigned),
      ...rest.where((e) => e.inactive),
    ];
    final titles = <int, Map<String, List<String>>>{};
    final archived = <String>{};
    for (final p in _people.productions) {
      final id = textValue(p['id']);
      if (p['archived'] == true) archived.add(id);
      final casting = jsonMap(p['casting']);
      for (final role in jsonList(p['roles']).map(jsonMap)) {
        final person = casting[textValue(role['id'])];
        if (person == null) continue;
        ((titles[intValue(person)] ??= {})[id] ??= [
          textValue(p['title']),
        ]).add(textValue(role['name']));
      }
    }
    String line(List<String> play) =>
        '${play.first}: ${play.skip(1).join(', ')}';
    _scriptRolesOf = {
      for (final MapEntry(key: person, value: plays) in titles.entries)
        person: (
          current: [
            for (final MapEntry(:key, :value) in plays.entries)
              if (!archived.contains(key)) line(value),
          ].join(' · '),
          all: plays.values.map(line).join(' '),
        ),
    };
  }

  AccessFilter? _shownFor;
  List<AccessEntry> _shown = const [];

  /// What passes the filter sheet's choices; null while there are none.
  Set<AccessEntry>? _passing;

  /// All rows below the waiting block, as the same object while nothing
  /// changed, so that the page keeps its counts and search index. [filter]
  /// applies through the filters above the list: that way their numbers, the
  /// total and the reset stay right.
  List<AccessEntry> _entries(AccessFilter filter) {
    if (_shownFor == filter) return _shown;
    _shownFor = filter;
    _passing = filter == noAccessFilter
        ? null
        : {
            for (final e in _listed)
              if (_people.entryMatches(
                e,
                '',
                status: filter.status,
                right: filter.right,
                roleId: filter.roleId,
              ))
                e,
          };
    return _shown = List.of(_listed);
  }

  String _searchText(AccessEntry e) {
    final m = e.member, a = e.account;
    return [
      e.name,
      if (m != null) ...[
        textValue(m['roleName']),
        widget.controller.roleNames(
          jsonList(m['roleIds']).map((r) => r.toString()),
        ),
        ?_scriptRolesOf[e.personId]?.all,
      ],
      textValue(a?['email']),
    ].join(' ');
  }

  String _section(AccessEntry e) => e.inactive
      ? 'Inaktiv'
      : e.unassigned
      ? 'Konten ohne Person'
      : 'Personen';

  Widget? _menu(AccessEntry e, AccountRoster roster) {
    final c = widget.controller;
    final unified = c.supports(rolePermissionsFeature);
    final a = e.account, m = e.member, own = isOwnAccess(c, e);
    // The own access is changed by another admin; only the person remains.
    final items = <PopupMenuEntry<String>>[
      if (m != null && accessStatus(e) == 'noAccount')
        PopupMenuItem(
          value: 'link',
          enabled: !e.inactive,
          child: const Text('Konto verknüpfen'),
        ),
      if (!own && a != null && accountPasswordResetAvailable(c, a))
        const PopupMenuItem(
          value: 'passwordReset',
          child: Text('Passwort-Link erzeugen…'),
        ),
      if (!unified && !own && a != null && accountRightsEditable(c, a))
        const PopupMenuItem(value: 'rights', child: Text('Rechte bearbeiten…')),
      if (!own && a?['status'] == 'approved')
        const PopupMenuItem(value: 'suspended', child: Text('Zugang sperren')),
      if (!own && a != null && accountReleasable(a))
        const PopupMenuItem(value: 'approved', child: Text('Wieder freigeben')),
      if (m != null)
        PopupMenuItem(
          key: ValueKey('account-person-edit-${m['id']}'),
          value: 'edit',
          child: Text(
            unified ? 'Person & Rollen bearbeiten' : 'Person bearbeiten',
          ),
        ),
      if (!own && a != null)
        const PopupMenuItem(value: 'delete', child: Text('Konto löschen')),
    ];
    if (items.isEmpty) return null;
    return PopupMenuButton<String>(
      tooltip: 'Zugang verwalten',
      onSelected: (s) => switch (s) {
        'link' => _run(() => linkAccountTo(context, c, m!, roster)),
        'passwordReset' => showPasswordResetLink(context, c, a!),
        'rights' => _run(
          () => showAccountRightsSheet(
            context,
            controller: c,
            account: a!,
            name: e.name,
          ),
        ),
        'suspended' => _run(
          () => suspendAccount(
            context,
            c,
            a!,
            onUndone: () {
              if (mounted) _load();
            },
          ),
        ),
        'approved' => _run(() => releaseAccount(context, c, a!)),
        'edit' => _editPerson(m),
        _ => _run(() => deleteAccount(context, c, a!)),
      },
      itemBuilder: (_) => items,
    );
  }

  Widget _row(AccessEntry e, {required bool accessKnown, String? focus}) {
    final roster = _people;
    final a = e.account, m = e.member, status = accessStatus(e);
    final focused = e.key == focus;
    final row = AccessRow(
      key: ValueKey('access-entry-${e.key}'),
      controller: widget.controller,
      entry: e,
      rights: roster.rights(e),
      scriptRoles: _scriptRolesOf[e.personId]?.current ?? '',
      accessKnown: accessKnown,
      focused: focused,
      action: status == 'rejected'
          ? TextButton.icon(
              onPressed: _reconsidering.contains(e.uid)
                  ? null
                  : () => _reconsider(a!),
              icon: const Icon(Icons.undo, size: 18),
              label: const Text('Erneut prüfen'),
            )
          : null,
      menu: _menu(e, roster),
      onTap: status == 'waiting'
          ? () => _approve(a!, roster)
          : m == null
          ? null
          : () => _editPerson(m),
    );
    return focused ? KeyedSubtree(key: _focusRow, child: row) : row;
  }

  /// Waiting registrations never get lost among the people: they stand on
  /// top, whatever the search and filters below say.
  Widget _waitingBlock(String? focus) => Column(
    key: const ValueKey('access-waiting'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionHead('Wartet auf Zuordnung (${_waiting.length})', top: 0),
      RowSheet(
        children: [
          for (final e in _waiting) _row(e, accessKnown: true, focus: focus),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (_scriptRoles) {
      return ScriptRolesScreen(
        controller: widget.controller,
        initialFilter: widget.initialFilter,
      );
    }
    return VisibleListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        _derive();
        final accessKnown = _roster != null;
        final roles = c.personRoles;
        // The hidden filters cannot apply without the account list.
        final AccessFilter filter = (
          status: accessKnown ? _filter.status : 'all',
          right: accessKnown ? _filter.right : 'all',
          roleId: roles.any((r) => r['id'] == _filter.roleId)
              ? _filter.roleId
              : null,
        );
        final focus = _people
            .entryFor(personId: widget.initialPersonId, uid: widget.initialUid)
            ?.key;
        return PrimaryScrollController(
          controller: _scroll,
          automaticallyInheritForPlatforms: TargetPlatform.values.toSet(),
          child: AdminListPage<AccessEntry>(
            controller: c,
            title: 'Personen & Zugänge',
            items: _roster == null && _loadError == null
                ? null
                : _entries(filter),
            row: (_, e) => _row(e, accessKnown: accessKnown, focus: focus),
            searchText: _searchText,
            searchHint: 'Name, E-Mail oder Rolle suchen',
            filters: [
              for (final MapEntry(:key, :value) in _statusFilters.entries)
                if (accessKnown || key == 'all')
                  ListFilter(
                    value,
                    (e) =>
                        _people.hasStatus(e, key) &&
                        (_passing?.contains(e) ?? true),
                  ),
            ],
            initialFilter: _statusFilters.keys
                .toList()
                .indexOf(_initialStatus)
                .clamp(0, _statusFilters.length),
            moreFilters: !accessKnown && roles.isEmpty
                ? null
                : () => showAccessFilterSheet(
                    context,
                    roster: _people,
                    entries: _listed,
                    roles: roles,
                    accessKnown: accessKnown,
                    value: filter,
                    onChanged: (value) => setState(() => _filter = value),
                  ),
            moreFiltersActive: activeAccessFilters(filter),
            onResetMore: () => setState(() => _filter = noAccessFilter),
            // A heading above nothing but people would say nothing.
            sectionOf: _listed.every((e) => !e.unassigned && !e.inactive)
                ? null
                : _section,
            header: [
              if (!accessKnown && _loadError != null)
                NoticeBar(
                  'Zugänge nicht geladen',
                  key: const ValueKey('access-not-loaded'),
                  detail:
                      '${userMessage(_loadError!)}\n'
                      'Personen lassen sich trotzdem bearbeiten.',
                  icon: Icons.cloud_off_outlined,
                  tone: NoticeTone.neutral,
                  actionLabel: 'Erneut versuchen',
                  onAction: _loading ? null : _load,
                ),
              if (_waiting.isNotEmpty) _waitingBlock(focus),
            ],
            createLabel: 'Person anlegen',
            createIcon: Icons.person_add_outlined,
            onCreate: () => _editPerson(null),
            emptyTitle: 'Noch keine Personen',
            emptyMessage: 'Lege die erste Person an.',
            emptyIcon: Icons.group_add_outlined,
            loading: _loading,
            onRefresh: _refresh,
            actions: [
              IconButton(
                tooltip: 'Aktualisieren',
                onPressed: _loading ? null : _refresh,
                icon: _loading && _roster != null
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh),
              ),
            ],
          ),
        );
      },
    );
  }
}

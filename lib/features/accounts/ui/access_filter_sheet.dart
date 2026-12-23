import 'package:flutter/material.dart';

import '../../../core/account_permissions.dart';
import '../../../core/models.dart';
import '../../../shared/widgets.dart';
import '../domain/account_roster.dart';

/// What the sheet narrows the list to, besides the row of filters above it:
/// a rare account status and a right (keys of [AccountRoster.hasStatus] and
/// [AccountRoster.hasRight]) and a person role.
typedef AccessFilter = ({String status, String right, String? roleId});

const AccessFilter noAccessFilter = (status: 'all', right: 'all', roleId: null);

int activeAccessFilters(AccessFilter filter) => [
  filter.status != 'all',
  filter.right != 'all',
  filter.roleId != null,
].where((active) => active).length;

/// The states of an account that need a look now and then; the usual ones
/// are filters above the list.
const rareAccessStatuses = {
  'unverified': 'Unbestätigt',
  'suspended': 'Gesperrt',
  'rejected': 'Abgelehnt',
  'unassigned': 'Konto ohne Person',
};

/// Opens the further filters of "Personen & Zugänge". Each choice applies at
/// once through [onChanged]. Without [accessKnown] only the roles remain.
Future<void> showAccessFilterSheet(
  BuildContext context, {
  required AccountRoster roster,
  required List<AccessEntry> entries,
  required List<JsonMap> roles,
  required bool accessKnown,
  required AccessFilter value,
  required ValueChanged<AccessFilter> onChanged,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _AccessFilterSheet(
    roster: roster,
    entries: entries,
    roles: roles,
    accessKnown: accessKnown,
    value: value,
    onChanged: onChanged,
  ),
);

class _AccessFilterSheet extends StatefulWidget {
  const _AccessFilterSheet({
    required this.roster,
    required this.entries,
    required this.roles,
    required this.accessKnown,
    required this.value,
    required this.onChanged,
  });
  final AccountRoster roster;
  final List<AccessEntry> entries;
  final List<JsonMap> roles;
  final bool accessKnown;
  final AccessFilter value;
  final ValueChanged<AccessFilter> onChanged;
  @override
  State<_AccessFilterSheet> createState() => _AccessFilterSheetState();
}

class _AccessFilterSheetState extends State<_AccessFilterSheet> {
  late AccessFilter _value = widget.value;

  void _set(AccessFilter value) {
    setState(() => _value = value);
    widget.onChanged(value);
  }

  /// One group of choices with their numbers; empty ones are left out
  /// unless selected.
  List<Widget> _group<T>(
    String title,
    Iterable<(T value, String label, Key key, bool Function(AccessEntry) test)>
    choices, {
    required T selected,
    required void Function(T value) onSelected,
  }) => [
    SectionHead(title, top: StageSpace.l),
    Wrap(
      spacing: StageSpace.s,
      runSpacing: StageSpace.xs,
      children: [
        for (final (value, label, key, test) in choices)
          if (widget.entries.where(test).length case final count
              when count > 0 || value == selected)
            ChoiceChip(
              key: key,
              label: Text(
                value == null || value == 'all' ? label : '$label $count',
              ),
              selected: value == selected,
              onSelected: (_) => onSelected(value),
            ),
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final roster = widget.roster;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          StageSpace.l,
          0,
          StageSpace.l,
          StageSpace.l,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.accessKnown) ...[
              ..._group(
                'Konto',
                [
                  for (final MapEntry(:key, :value) in {
                    'all': 'Alle',
                    ...rareAccessStatuses,
                  }.entries)
                    (
                      key,
                      value,
                      ValueKey('status-$key'),
                      (e) => roster.hasStatus(e, key),
                    ),
                ],
                selected: _value.status,
                onSelected: (status) => _set((
                  status: status,
                  right: _value.right,
                  roleId: _value.roleId,
                )),
              ),
              ..._group(
                'Rechte',
                [
                  for (final MapEntry(:key, :value) in {
                    'all': 'Alle',
                    'admin': 'Admin',
                    for (final p in accountPermissionLabels.entries)
                      p.key: p.value.$1,
                    'director': 'Regie',
                    'member': 'Nur Mitglied',
                  }.entries)
                    (
                      key,
                      value,
                      ValueKey('right-$key'),
                      (e) => roster.hasRight(e, key),
                    ),
                ],
                selected: _value.right,
                onSelected: (right) => _set((
                  status: _value.status,
                  right: right,
                  roleId: _value.roleId,
                )),
              ),
            ],
            if (widget.roles.isNotEmpty)
              ..._group<String?>(
                'Rolle im Ensemble',
                [
                  (null, 'Alle', const ValueKey('role-all'), (_) => true),
                  for (final r in widget.roles)
                    (
                      textValue(r['id']),
                      textValue(r['name']),
                      ValueKey('role-${r['id']}'),
                      (e) => jsonList(
                        e.member?['roleIds'],
                      ).any((id) => id.toString() == textValue(r['id'])),
                    ),
                ],
                selected: _value.roleId,
                onSelected: (id) => _set((
                  status: _value.status,
                  right: _value.right,
                  roleId: id,
                )),
              ),
            const SizedBox(height: StageSpace.xl),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              children: [
                TextButton(
                  onPressed: _value == noAccessFilter
                      ? null
                      : () => _set(noAccessFilter),
                  child: const Text('Filter löschen'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Fertig'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../../core/account_permissions.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../data/api_client.dart';
import '../../../shared/feedback.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/visible_listenable_builder.dart';
import '../../accounts/ui/access_widgets.dart';

/// "Rollen verwalten": the roles of people in the theater, with how many
/// hold each and any attached App-Rechte. A tap edits one.
class RolesAdminScreen extends StatelessWidget {
  const RolesAdminScreen({super.key, required this.controller});
  final AppController controller;

  bool get _unified => controller.supports(rolePermissionsFeature);

  int _holders(JsonMap role) =>
      controller.members.where((m) => m.roleIds.contains(role['id'])).length;

  Future<bool> _confirmRolePermissionChange(
    BuildContext context, {
    required String name,
    required int holders,
    required List<String> before,
    required List<String> after,
  }) {
    final adminBefore = before.contains(adminPermission);
    final adminAfter = after.contains(adminPermission);
    final authorBefore = before.contains(authorPermission);
    final authorAfter = after.contains(authorPermission);
    final adminGained = !adminBefore && adminAfter;
    final adminLost = adminBefore && !adminAfter;
    final authorGained = !authorBefore && authorAfter;
    final authorLost = authorBefore && !authorAfter;

    final scope = holders > 0
        ? 'Die geänderten App-Rechte gelten sofort für '
              '${Fmt.count(holders, 'aktive Person', 'aktive Personen')} '
              '(sowie eventuelle inaktive Personen) mit dieser Rolle.'
        : 'Die geänderten App-Rechte gelten für alle (auch inaktiven) '
              'Personen mit dieser Rolle.';

    final notes = <String>[
      scope,
      if (adminGained)
        'Mit „Admin“ erhalten alle Inhaber vollen Zugriff auf die Verwaltung '
            '(außer fremde Storys).',
      if (adminLost)
        'Ohne „Admin“ verlieren betroffene Personen den Admin-Bereich, sofern '
            'sie keine weitere Admin-Rolle haben.',
      if (authorGained)
        'Mit „Autor“ können Inhaber eigene Storys schreiben, die niemand '
            'sonst sieht, auch kein Admin. Das gilt auch für eigene Entwürfe, '
            'an denen sonst niemand geschrieben hat.',
      if (authorLost)
        'Ohne „Autor“ kommen betroffene Personen nicht mehr an ihre eigenen '
            'Storys (sofern sie keine andere Autor-Rolle haben).',
    ];

    final destructive = adminLost || authorLost;
    return destructive
        ? confirmDestructive(
            context,
            title: 'Rechte von „$name“ ändern?',
            message: notes.join('\n\n'),
            confirmLabel: 'Ändern',
            scrollable: true,
          )
        : confirmAction(
            context,
            title: 'Rechte von „$name“ ändern?',
            message: notes.join('\n\n'),
            confirmLabel: 'Speichern',
            scrollable: true,
          );
  }

  Future<void> _edit(BuildContext context, [JsonMap? role]) async {
    if (!_unified) {
      await _editNameOnly(context, role);
      return;
    }
    final holders = role == null ? 0 : _holders(role);
    final before = role == null ? const <String>[] : rolePermissionsOf(role);
    final result = await showDialog<({String name, List<String> permissions})>(
      context: context,
      builder: (_) => _RoleEditorDialog(
        controller: controller,
        role: role,
        holders: holders,
      ),
    );
    if (result == null || !context.mounted) return;
    final permissionsChanged =
        result.permissions.length != before.length ||
        !result.permissions.indexed.every((e) => before[e.$1] == e.$2);

    // Always confirm permission edits on existing roles (snapshot omits
    // inactive members who may still hold the role).
    if (role != null && permissionsChanged) {
      final confirmed = await _confirmRolePermissionChange(
        context,
        name: result.name,
        holders: holders,
        before: before,
        after: result.permissions,
      );
      if (!confirmed || !context.mounted) return;
    }

    final payload = {
      'action': 'personRole.save',
      'id': role?['id'],
      'version': role?['version'],
      'name': result.name,
      'permissions': result.permissions,
      'known': grantableRolePermissions(controller.supports),
    };
    final needsOnline =
        permissionsChanged || (role == null && result.permissions.isNotEmpty);

    try {
      if (needsOnline) {
        await controller.performActionOnline(payload);
        await controller.refresh(silent: true);
        if (context.mounted) {
          showDone(
            context,
            role == null ? 'Rolle angelegt.' : 'Rolle gespeichert.',
          );
        }
      } else {
        final outcome = await controller.performAction(payload);
        if (context.mounted) {
          showDone(
            context,
            outcomeText(
              outcome,
              done: role == null ? 'Rolle angelegt.' : 'Rolle umbenannt.',
              queued: 'Rolle vorgemerkt – wird bei Verbindung übertragen.',
            ),
          );
        }
      }
    } catch (e) {
      if (needsOnline && e is ApiException && e.retryable) {
        await controller.refresh(silent: true);
        if (context.mounted) {
          showProblem(
            context,
            'Keine Antwort vom Server – ob die Rolle geändert wurde, ist '
            'offen. Der aktuelle Stand wird geladen.',
          );
        }
      } else {
        if (e is ApiException && e.code == 'version_conflict') {
          await controller.refresh(silent: true);
        }
        if (context.mounted) showProblem(context, e);
      }
    }
  }

  Future<void> _editNameOnly(BuildContext context, [JsonMap? role]) async {
    final value = await showDialog<String>(
      context: context,
      builder: (_) => _RoleNameDialog(current: textValue(role?['name'])),
    );
    if (value == null || !context.mounted) return;
    try {
      final outcome = await controller.performAction({
        'action': 'personRole.save',
        'id': role?['id'],
        'version': role?['version'],
        'name': value,
      });
      if (context.mounted) {
        showDone(
          context,
          outcomeText(
            outcome,
            done: role == null ? 'Rolle angelegt.' : 'Rolle umbenannt.',
            queued: 'Rolle vorgemerkt – wird bei Verbindung übertragen.',
          ),
        );
      }
    } catch (e) {
      if (context.mounted) showProblem(context, e);
    }
  }

  Future<void> _delete(BuildContext context, JsonMap role) async {
    final confirmed = await confirmDestructive(
      context,
      title: 'Rolle entfernen?',
      message:
          'Die Rolle „${textValue(role['name'])}“ wird gelöscht. '
          'Das lässt sich nicht rückgängig machen.',
      confirmLabel: 'Entfernen',
    );
    if (!confirmed || !context.mounted) return;
    try {
      await controller.performAction({
        'action': 'personRole.delete',
        'id': role['id'],
        'version': role['version'],
      });
      if (context.mounted) showDone(context, 'Rolle entfernt.');
    } catch (e) {
      if (context.mounted) showProblem(context, e);
    }
  }

  String _searchText(JsonMap role) {
    final name = textValue(role['name']);
    if (!_unified) return name;
    final perms = rolePermissionsOf(role);
    if (perms.isEmpty) return name;
    return '$name ${perms.map((p) => rolePermissionLabels[p]?.$1 ?? p).join(' ')}';
  }

  @override
  Widget build(BuildContext context) => VisibleListenableBuilder(
    listenable: controller,
    builder: (context, _) => AdminListPage<JsonMap>(
      controller: controller,
      title: 'Rollen verwalten',
      items: controller.personRoles,
      row: _row,
      searchText: _searchText,
      searchHint: _unified ? 'Rolle oder Recht suchen' : 'Rolle suchen',
      leadingRows: false,
      createLabel: 'Rolle anlegen',
      onCreate: () => _edit(context),
      emptyTitle: 'Noch keine Rollen',
      emptyMessage: _unified
          ? 'Rollen fassen Personen zusammen und können bei Bedarf App-Rechte '
                'wie Admin, Technik oder Autor vergeben.'
          : 'Rollen wie Technik oder Maske fassen Personen zusammen, '
                'z. B. für Einladungen und Mitteilungen.',
      emptyIcon: Icons.badge_outlined,
    ),
  );

  Widget _row(BuildContext context, JsonMap role) {
    final holders = _holders(role);
    final perms = _unified ? rolePermissionsOf(role) : const <String>[];
    return SheetRow(
      key: ValueKey('person-role-${role['id']}'),
      title: textValue(role['name']),
      subtitle: Fmt.count(holders, 'Person', 'Personen'),
      below: perms.isEmpty
          ? null
          : Wrap(
              spacing: 6,
              runSpacing: 6,
              children: rolePermissionPills(context, perms),
            ),
      onTap: () => _edit(context, role),
      trailing: PopupMenuButton<String>(
        tooltip: 'Rolle verwalten',
        onSelected: (value) =>
            value == 'edit' ? _edit(context, role) : _delete(context, role),
        itemBuilder: (_) => [
          PopupMenuItem(
            value: 'edit',
            child: Text(_unified ? 'Bearbeiten' : 'Umbenennen'),
          ),
          // The server only deletes roles nobody holds any more.
          PopupMenuItem(
            value: 'delete',
            enabled: holders == 0,
            child: Text(
              holders == 0
                  ? 'Entfernen'
                  : 'Entfernen (noch ${Fmt.count(holders, 'Person', 'Personen')})',
            ),
          ),
        ],
      ),
    );
  }
}

/// Dialog for creating or editing a role together with its optional App-Rechte.
class _RoleEditorDialog extends StatefulWidget {
  const _RoleEditorDialog({
    required this.controller,
    required this.role,
    required this.holders,
  });

  final AppController controller;
  final JsonMap? role;
  final int holders;

  @override
  State<_RoleEditorDialog> createState() => _RoleEditorDialogState();
}

class _RoleEditorDialogState extends State<_RoleEditorDialog> {
  late final _name = TextEditingController(
    text: textValue(widget.role?['name']),
  );
  late final List<String> _before = widget.role == null
      ? const []
      : rolePermissionsOf(widget.role!);
  late final Set<String> _selected = {..._before};

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  List<String> get _normalized => normalizeRolePermissions(_selected);

  bool get _permissionsChanged =>
      _normalized.length != _before.length ||
      !_normalized.indexed.every((e) => _before[e.$1] == e.$2);

  bool get _needsOnline =>
      _permissionsChanged || (widget.role == null && _normalized.isNotEmpty);

  bool get _ownAdminLocked => isRoleOwnAdminLocked(
    rolePermissionsSupported: true,
    currentUserRoleIds: widget.controller.user?.roleIds ?? const [],
    role: widget.role,
    personRoles: widget.controller.personRoles,
  );

  bool get _canSave =>
      _name.text.trim().isNotEmpty &&
      (!widget.controller.isOffline || !_needsOnline);

  void _submit() {
    if (_canSave) {
      Navigator.pop(context, (
        name: _name.text.trim(),
        permissions: _normalized,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final grantable = grantableRolePermissions(widget.controller.supports);
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final offlineBlocked = _needsOnline && widget.controller.isOffline;
        return AlertDialog(
          scrollable: true,
          title: Text(
            widget.role == null ? 'Rolle anlegen' : 'Rolle bearbeiten',
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _name,
                  autofocus: widget.role == null,
                  maxLength: 60,
                  decoration: const InputDecoration(labelText: 'Name'),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _submit(),
                ),
                const SectionHead('App-Rechte (optional)', top: StageSpace.m),
                for (final p in grantable)
                  () {
                    final included = roleIncludedNote(p, _selected);
                    final lockedOwnAdmin =
                        p == adminPermission && _ownAdminLocked;
                    final checked = included != null || _selected.contains(p);
                    return CheckboxListTile(
                      key: ValueKey('role-permission-$p'),
                      contentPadding: EdgeInsets.zero,
                      value: checked,
                      onChanged: included != null || lockedOwnAdmin
                          ? null
                          : (v) => setState(() {
                              if (v == true) {
                                _selected.add(p);
                              } else {
                                _selected.remove(p);
                              }
                            }),
                      title: Text(rolePermissionLabels[p]!.$1),
                      subtitle: Text(
                        lockedOwnAdmin
                            ? 'Deine eigene Admin-Rolle kann nur ein anderer '
                                  'Admin ändern.'
                            : included ?? rolePermissionLabels[p]!.$2,
                      ),
                    );
                  }(),
                if (widget.role != null && _permissionsChanged)
                  Padding(
                    padding: const EdgeInsets.only(top: StageSpace.s),
                    child: Text(
                      widget.holders > 0
                          ? 'Gilt sofort für '
                                '${Fmt.count(widget.holders, 'Person', 'Personen')} '
                                'mit dieser Rolle.'
                          : 'Gilt für alle (auch inaktiven) Personen mit '
                                'dieser Rolle.',
                      style: StageText.note.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                if (offlineBlocked)
                  Padding(
                    padding: const EdgeInsets.only(top: StageSpace.s),
                    child: Text(
                      'Nur mit Verbindung: App-Rechte lassen sich offline '
                      'nicht ändern.',
                      key: const ValueKey('role-permissions-offline'),
                      style: TextStyle(color: scheme.error),
                    ),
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
              onPressed: _canSave ? _submit : null,
              child: const Text('Speichern'),
            ),
          ],
        );
      },
    );
  }
}

/// Asks for a role name on legacy servers without `rolePermissions`; owns its
/// text field controller so the closing animation never sees a disposed one.
class _RoleNameDialog extends StatefulWidget {
  const _RoleNameDialog({required this.current});
  final String current;
  @override
  State<_RoleNameDialog> createState() => _RoleNameDialogState();
}

class _RoleNameDialogState extends State<_RoleNameDialog> {
  late final _name = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _valid => _name.text.trim().isNotEmpty;

  void _submit() {
    if (_valid) Navigator.pop(context, _name.text.trim());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.current.isEmpty ? 'Rolle anlegen' : 'Rolle umbenennen'),
    content: TextField(
      controller: _name,
      autofocus: true,
      maxLength: 60,
      decoration: const InputDecoration(labelText: 'Name'),
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      FilledButton(
        onPressed: _valid ? _submit : null,
        child: const Text('Speichern'),
      ),
    ],
  );
}

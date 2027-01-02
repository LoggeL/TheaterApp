import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/account_permissions.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/widgets.dart';
import '../../accounts/ui/access_widgets.dart';

/// How effective App-Rechte derived from roles currently apply to a person.
enum RoleRightsState {
  /// Approved, active member: rights apply right away.
  active,

  /// No linked approved account yet (new person, no account, pending approval):
  /// rights take effect once the account is approved.
  pendingApproval,

  /// Linked account is suspended: rights rest until released again.
  resting,

  /// Person is deactivated: server denies access until reactivated.
  inactive,

  /// Account status not loaded yet (e.g. offline): neutral heading without
  /// claiming rights are active.
  neutral,
}

/// Unified role selector for both "Person bearbeiten" and "Konto freigeben".
///
/// On servers supporting `rolePermissions`, roles carrying App-Rechte show a
/// subtle icon cue, the signed-in admin's own last `Admin` role is locked so
/// they cannot lock themselves out, and a quiet summary below lists the
/// effective App-Rechte granted by the selected roles.
class RoleSelector extends StatelessWidget {
  const RoleSelector({
    super.key,
    required this.controller,
    required this.selectedRoleIds,
    required this.onToggle,
    this.memberId,
    this.enabled = true,
    this.rightsState = RoleRightsState.neutral,
    this.disabledHint,
  });

  final AppController controller;
  final Set<String> selectedRoleIds;
  final void Function(String roleId, bool selected) onToggle;

  /// The person being edited, used for own-Admin lock protection.
  final int? memberId;
  final bool enabled;
  final RoleRightsState rightsState;

  /// Optional hint shown when [enabled] is false (e.g. no person chosen yet).
  final String? disabledHint;

  @override
  Widget build(BuildContext context) {
    final unified = controller.supports(rolePermissionsFeature);
    final roles = controller.personRoles;
    final scheme = Theme.of(context).colorScheme;
    final note = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    var ownAdminLockedShown = false;

    final chips = <Widget>[];
    for (final r in roles) {
      final id = textValue(r['id']);
      final name = textValue(r['name']);
      final selected = selectedRoleIds.contains(id);
      final perms = unified ? rolePermissionsOf(r) : const <String>[];
      final hasAdmin = perms.contains(adminPermission);
      final hasRights = perms.isNotEmpty;
      final locked = isOwnAdminRoleLocked(
        rolePermissionsSupported: unified,
        currentUserPersonId: controller.user?.personId,
        memberId: memberId,
        roleId: id,
        selectedRoleIds: selectedRoleIds,
        personRoles: roles,
      );
      if (locked) ownAdminLockedShown = true;

      final lockedTint = locked
          ? StageTheme.tintedLabel(
              StageTheme.violet,
              Theme.of(context).brightness,
            )
          : null;
      Widget? avatar;
      if (locked) {
        avatar = Icon(
          Icons.lock_outline,
          size: 16,
          color: lockedTint!.foreground,
        );
      } else if (unified && !selected && hasRights) {
        avatar = Icon(
          hasAdmin
              ? Icons.admin_panel_settings_outlined
              : Icons.verified_user_outlined,
          size: 16,
          color: hasAdmin
              ? StageTheme.accentText(
                  StageTheme.violet,
                  Theme.of(context).brightness,
                )
              : scheme.secondary,
        );
      }

      Widget chip = FilterChip(
        key: ValueKey('role-chip-$id'),
        avatar: avatar,
        showCheckmark: !locked,
        label: Text(name),
        labelStyle: locked
            ? TextStyle(
                color: lockedTint!.foreground,
                fontWeight: FontWeight.w600,
              )
            : null,
        color: locked ? WidgetStatePropertyAll(lockedTint!.fill) : null,
        side: locked
            ? BorderSide(color: lockedTint!.foreground.withValues(alpha: .35))
            : null,
        selected: selected,
        onSelected: !enabled || locked ? null : (next) => onToggle(id, next),
      );
      if (locked) {
        chip = Tooltip(
          message: 'Deine eigene Admin-Rolle bleibt geschützt.',
          child: chip,
        );
      }
      chips.add(chip);
    }

    final effective = unified
        ? effectiveRoleRights(selectedRoleIds, roles)
        : (admin: false, permissions: const <String>[]);
    final effectiveList = [
      if (effective.admin) adminPermission,
      ...effective.permissions,
    ];
    final muted =
        rightsState == RoleRightsState.resting ||
        rightsState == RoleRightsState.inactive;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (disabledHint != null && !enabled)
          Padding(
            padding: const EdgeInsets.only(bottom: StageSpace.s),
            child: Text(disabledHint!, style: note),
          ),
        Wrap(
          spacing: StageSpace.s,
          runSpacing: StageSpace.xs,
          children: chips,
        ),
        if (unified) ...[
          const SizedBox(height: StageSpace.s),
          _RightsSummary(
            key: const ValueKey('role-rights-summary'),
            permissions: effectiveList,
            state: rightsState,
            muted: muted,
          ),
          if (ownAdminLockedShown)
            Padding(
              padding: const EdgeInsets.only(top: StageSpace.xs),
              child: Text(
                'Deine eigene Admin-Rolle kann nur ein anderer Admin entfernen.',
                key: const ValueKey('own-admin-locked-note'),
                style: note,
              ),
            ),
        ],
      ],
    );
  }
}

class _RightsSummary extends StatelessWidget {
  const _RightsSummary({
    super.key,
    required this.permissions,
    required this.state,
    required this.muted,
  });

  final List<String> permissions;
  final RoleRightsState state;
  final bool muted;

  String get _heading => switch (state) {
    RoleRightsState.pendingApproval =>
      'App-Rechte durch diese Rollen (gelten ab Freigabe)',
    RoleRightsState.resting => 'App-Rechte durch diese Rollen (ruhen)',
    RoleRightsState.inactive =>
      'App-Rechte durch diese Rollen (ruhen · Person inaktiv)',
    RoleRightsState.active ||
    RoleRightsState.neutral => 'App-Rechte durch diese Rollen',
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final note = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    if (permissions.isEmpty) {
      return Text('Keine besonderen App-Rechte', style: note);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_heading, style: note),
        const SizedBox(height: StageSpace.xs),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: rolePermissionPills(context, permissions, muted: muted),
        ),
      ],
    );
  }
}

/// Asks for explicit confirmation when saving role changes for [name] that
/// grant or revoke `admin` or `author`. Returns true when no confirmation is
/// required or the admin confirmed.
Future<bool> confirmRoleRightsChange(
  BuildContext context, {
  required String name,
  required EffectiveRoleRights before,
  required EffectiveRoleRights after,
}) async {
  final adminGained = !before.admin && after.admin;
  final adminLost = before.admin && !after.admin;
  final authorBefore = before.permissions.contains(authorPermission);
  final authorAfter = after.permissions.contains(authorPermission);
  final authorGained = !authorBefore && authorAfter;
  final authorLost = authorBefore && !authorAfter;

  if (!adminGained && !adminLost && !authorGained && !authorLost) {
    return true;
  }

  const authorGainNote =
      'kann danach Stücke schreiben und eigene Storys anlegen. Niemand '
      'sonst sieht sie, auch kein Admin, bis etwas davon freigegeben ist. '
      'Das gilt dann auch für eigene Entwürfe, an denen sonst niemand '
      'geschrieben hat.';
  const authorLossNote =
      'kommt danach nicht mehr an die eigenen Storys. Sie bleiben '
      'gespeichert und für alle anderen verschlossen.';

  final authorSuffix = authorGained
      ? '\n\n$name $authorGainNote'
      : authorLost
      ? '\n\n$name $authorLossNote'
      : '';

  if (adminGained) {
    return confirmAction(
      context,
      title: 'Admin-Rechte geben?',
      message:
          '$name kann danach Termine, Mitteilungen, Produktionen, '
          'Personen und Konten verwalten und anderen Admin-Rechte geben '
          'oder entziehen. Die Änderung gilt in der App ab der nächsten '
          'Aktualisierung.$authorSuffix',
      confirmLabel: 'Admin-Rechte geben',
      scrollable: true,
    );
  }
  if (adminLost) {
    return confirmDestructive(
      context,
      title: 'Admin-Rechte entziehen?',
      message:
          '$name behält den Zugang als Mitglied und verliert den '
          'Admin-Bereich. Die Änderung gilt in der App ab der nächsten '
          'Aktualisierung.$authorSuffix',
      confirmLabel: 'Entziehen',
      scrollable: true,
    );
  }
  if (authorGained) {
    return confirmAction(
      context,
      title: 'Zum Autor machen?',
      message: '$name $authorGainNote',
      confirmLabel: 'Erlauben',
      scrollable: true,
    );
  }
  return confirmDestructive(
    context,
    title: 'Autor-Recht entziehen?',
    message: '$name $authorLossNote',
    confirmLabel: 'Entziehen',
    scrollable: true,
  );
}

/// Asks for explicit confirmation when approving an account for [name] whose
/// selected roles grant `admin` or `author`.
Future<bool> confirmApprovalRoleRights(
  BuildContext context, {
  required String name,
  required EffectiveRoleRights rights,
}) async {
  final hasAdmin = rights.admin;
  final hasAuthor = rights.permissions.contains(authorPermission);
  if (!hasAdmin && !hasAuthor) return true;

  const authorGainNote =
      'kann danach Stücke schreiben und eigene Storys anlegen. Niemand '
      'sonst sieht sie, auch kein Admin, bis etwas davon freigegeben ist. '
      'Das gilt dann auch für eigene Entwürfe, an denen sonst niemand '
      'geschrieben hat.';

  if (hasAdmin) {
    final extra = hasAuthor ? '\n\n$name $authorGainNote' : '';
    return confirmAction(
      context,
      title: 'Mit Admin-Rechten freigeben?',
      message:
          '$name erhält mit der Freigabe Admin-Rechte und kann Termine, '
          'Mitteilungen, Produktionen, Personen und Konten verwalten.$extra',
      confirmLabel: 'Freigeben',
      scrollable: true,
    );
  }
  return confirmAction(
    context,
    title: 'Als Autor freigeben?',
    message: '$name $authorGainNote',
    confirmLabel: 'Freigeben',
    scrollable: true,
  );
}

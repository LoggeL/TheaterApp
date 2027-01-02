import 'json.dart';

/// Feature flag announced by servers that attach App-Rechte to `personRoles`.
const rolePermissionsFeature = 'rolePermissions';

/// Full administration of the app (everything except other people's private
/// stories). Attached to a role in `personRoles`, e.g. "Admin".
const adminPermission = 'admin';

/// Rights an admin can give single member accounts on top of their role
/// (server: `accountPermissions` in theater.mjs). Admins hold all of them but
/// [authorPermission].
const eventsPermission = 'events', scriptPermission = 'script';

/// For the crew: the cues of published scripts, and nothing else in them.
/// Comes with [scriptPermission].
const cuesPermission = 'cues';

/// Opens a story of one's own, never that of somebody else. The one right
/// admins have only when it is given to them. Includes [scriptPermission].
const authorPermission = 'author';

/// Canonical order of all permissions that can be attached to a role.
const rolePermissionOrder = [
  adminPermission,
  eventsPermission,
  cuesPermission,
  scriptPermission,
  authorPermission,
];

/// What an admin holds of [permissions]: nobody has to give them the others.
Iterable<String> grantedToAdmins(Iterable<String> permissions) =>
    permissions.where((p) => p == authorPermission);

/// The right among [granted] that [permission] comes with, or null.
String? includedWith(String permission, Iterable<String> granted) =>
    switch (permission) {
      cuesPermission => [scriptPermission, authorPermission],
      scriptPermission => [authorPermission],
      _ => const <String>[],
    }.where(granted.contains).firstOrNull;

/// Whether [permission] comes with another one of [granted].
bool isIncluded(String permission, Iterable<String> granted) =>
    includedWith(permission, granted) != null;

/// Whether whoever was [granted] these has [permission], by itself or with
/// another one.
bool isGranted(String permission, Iterable<String> granted) =>
    granted.contains(permission) || isIncluded(permission, granted);

/// The role permission among [granted] that covers [permission], or null.
/// `admin` covers `events`, `cues` and `script`, never `author`.
String? roleIncludedWith(String permission, Iterable<String> granted) =>
    switch (permission) {
      eventsPermission => const [adminPermission],
      cuesPermission => const [
        adminPermission,
        scriptPermission,
        authorPermission,
      ],
      scriptPermission => const [adminPermission, authorPermission],
      _ => const <String>[],
    }.where(granted.contains).firstOrNull;

/// Whether [permission] is already implied by another permission in [granted].
bool isRolePermissionIncluded(String permission, Iterable<String> granted) =>
    roleIncludedWith(permission, granted) != null;

/// Label and description of each non-admin right, for granting and display.
const accountPermissionLabels = <String, (String, String)>{
  eventsPermission: (
    'Termine verwalten',
    'Termine und Serien anlegen, ändern und löschen, Rückmeldungen und Anwesenheit, Terminfinder',
  ),
  cuesPermission: (
    'Technik',
    'Licht, Ton, Technik, Requisiten und Mikrofone im veröffentlichten '
        'Drehbuch eintragen und ändern, den Text nicht',
  ),
  scriptPermission: (
    'Drehbuch bearbeiten',
    'Drehbücher schreiben, Zeilen und Cues ändern',
  ),
  authorPermission: (
    'Autor',
    'Eigene Storys und Stücke schreiben, die niemand sonst sieht, auch kein '
        'Admin, bis etwas freigegeben oder veröffentlicht ist; schließt '
        '„Drehbuch bearbeiten“ ein',
  ),
};

/// Label and description of every role permission in canonical order.
const rolePermissionLabels = <String, (String, String)>{
  adminPermission: (
    'Admin',
    'Alle Rechte außer „Autor“, auch Konten, Mitteilungen, Produktionen und '
        'Termine',
  ),
  ...accountPermissionLabels,
};

/// What to say of a right that comes with another one of [granted], which
/// is no choice of its own then; null for any other.
String? includedNote(String permission, Iterable<String> granted) =>
    switch (includedWith(permission, granted)) {
      final by? => 'In „${accountPermissionLabels[by]!.$1}“ enthalten',
      null => null,
    };

/// Like [includedNote], including coverage by [adminPermission].
String? roleIncludedNote(String permission, Iterable<String> granted) =>
    switch (roleIncludedWith(permission, granted)) {
      final by? => 'In „${rolePermissionLabels[by]!.$1}“ enthalten',
      null => null,
    };

/// The rights that can be granted on a server with these features: an older
/// one refuses a right it does not know.
List<String> grantablePermissions(bool Function(String feature) supports) => [
  if (supports('accountPermissions'))
    for (final p in accountPermissionLabels.keys)
      if (switch (p) {
        cuesPermission => supports('cueEditing'),
        scriptPermission => supports('scriptEditor'),
        authorPermission => supports('storyShares'),
        _ => true,
      })
        p,
];

/// Role permissions selectable on a server with these features.
List<String> grantableRolePermissions(bool Function(String feature) supports) =>
    supports(rolePermissionsFeature) ? rolePermissionOrder : const [];

/// Minimal canonical permission set matching server normalization:
/// drops permissions already covered by another selected permission and
/// sorts in [rolePermissionOrder].
List<String> normalizeRolePermissions(Iterable<String> selected) {
  final valid = {
    for (final p in selected)
      if (rolePermissionLabels.containsKey(p)) p,
  };
  return [
    for (final p in rolePermissionOrder)
      if (valid.contains(p) && !isRolePermissionIncluded(p, valid)) p,
  ];
}

/// Known permissions attached to [role], in canonical order.
List<String> rolePermissionsOf(JsonMap role) => normalizeRolePermissions(
  jsonList(role['permissions']).map((p) => p.toString()),
);

/// Whether [role] grants [adminPermission].
bool roleHasAdmin(JsonMap role) =>
    rolePermissionsOf(role).contains(adminPermission);

/// Effective app rights granted by holding [roleIds] given [personRoles].
/// When [admin] is true, [permissions] holds at most `[authorPermission]`.
typedef EffectiveRoleRights = ({bool admin, List<String> permissions});

EffectiveRoleRights effectiveRoleRights(
  Iterable<String> roleIds,
  List<JsonMap> personRoles,
) {
  final selected = roleIds is Set<String> ? roleIds : roleIds.toSet();
  final union = <String>{};
  for (final role in personRoles) {
    if (selected.contains(textValue(role['id']))) {
      union.addAll(rolePermissionsOf(role));
    }
  }
  final normalized = normalizeRolePermissions(union);
  final admin = normalized.contains(adminPermission);
  return (
    admin: admin,
    permissions: [
      for (final p in normalized)
        if (p != adminPermission) p,
    ],
  );
}

/// Whether two [EffectiveRoleRights] represent the same effective rights.
bool sameEffectiveRights(EffectiveRoleRights a, EffectiveRoleRights b) =>
    a.admin == b.admin &&
    a.permissions.length == b.permissions.length &&
    a.permissions.indexed.every((e) => b.permissions[e.$1] == e.$2);

/// Whether unselecting [roleId] for [memberId] would strip the signed-in
/// admin's own last `admin` role.
bool isOwnAdminRoleLocked({
  required bool rolePermissionsSupported,
  required int? currentUserPersonId,
  required int? memberId,
  required String roleId,
  required Iterable<String> selectedRoleIds,
  required List<JsonMap> personRoles,
}) {
  if (!rolePermissionsSupported ||
      currentUserPersonId == null ||
      memberId == null ||
      memberId != currentUserPersonId) {
    return false;
  }
  final selected = selectedRoleIds is Set<String>
      ? selectedRoleIds
      : selectedRoleIds.toSet();
  if (!selected.contains(roleId)) return false;
  final target = personRoles
      .where((r) => textValue(r['id']) == roleId)
      .firstOrNull;
  if (target == null || !roleHasAdmin(target)) return false;
  final remaining = {...selected}..remove(roleId);
  return !effectiveRoleRights(remaining, personRoles).admin;
}

/// Whether removing `admin` from [role] would strip the signed-in admin's own
/// last `admin` role.
bool isRoleOwnAdminLocked({
  required bool rolePermissionsSupported,
  required Iterable<String> currentUserRoleIds,
  required JsonMap? role,
  required List<JsonMap> personRoles,
}) {
  if (!rolePermissionsSupported || role == null || !roleHasAdmin(role)) {
    return false;
  }
  final roleId = textValue(role['id']);
  final mine = currentUserRoleIds is Set<String>
      ? currentUserRoleIds
      : currentUserRoleIds.toSet();
  if (!mine.contains(roleId)) return false;
  final otherRoles = mine.where((id) => id != roleId);
  return !effectiveRoleRights(otherRoles, personRoles).admin;
}

/// The message shown where a right is missing.
String missingPermissionText(String permission) =>
    'Dafür ist das Recht „${accountPermissionLabels[permission]?.$1 ?? permission}“ nötig.';

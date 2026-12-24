/// Rights an admin can give single member accounts on top of their role
/// (server: `accountPermissions` in theater.mjs). Admins hold all of them but
/// [authorPermission].
const eventsPermission = 'events', scriptPermission = 'script';

/// Opens a story of one's own, never that of somebody else. The one right
/// admins have only when it is given to them. Includes [scriptPermission].
const authorPermission = 'author';

/// What an admin holds of [permissions]: nobody has to give them the others.
Iterable<String> grantedToAdmins(Iterable<String> permissions) =>
    permissions.where((p) => p == authorPermission);

/// Whether [permission] comes with another one of [granted].
bool isIncluded(String permission, Iterable<String> granted) =>
    permission == scriptPermission && granted.contains(authorPermission);

/// Whether whoever was [granted] these has [permission], by itself or with
/// another one.
bool isGranted(String permission, Iterable<String> granted) =>
    granted.contains(permission) || isIncluded(permission, granted);

/// Label and description of each right, for granting and display.
const accountPermissionLabels = <String, (String, String)>{
  eventsPermission: (
    'Termine verwalten',
    'Termine und Serien anlegen, ändern und löschen, Rückmeldungen und Anwesenheit, Terminfinder',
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

/// The rights that can be granted on a server with these features: an older
/// one refuses a right it does not know.
List<String> grantablePermissions(bool Function(String feature) supports) => [
  if (supports('accountPermissions'))
    for (final p in accountPermissionLabels.keys)
      if (switch (p) {
        scriptPermission => supports('scriptEditor'),
        authorPermission => supports('storyShares'),
        _ => true,
      })
        p,
];

/// The message shown where a right is missing.
String missingPermissionText(String permission) =>
    'Dafür ist das Recht „${accountPermissionLabels[permission]?.$1 ?? permission}“ nötig.';

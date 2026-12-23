/// Rights an admin can give single member accounts on top of their role
/// (server: `accountPermissions` in theater.mjs). Admins hold all of them.
const eventsPermission = 'events', scriptPermission = 'script';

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
};

/// The rights that can be granted on a server with these features: an older
/// one refuses a right it does not know.
List<String> grantablePermissions(bool Function(String feature) supports) => [
  if (supports('accountPermissions'))
    for (final p in accountPermissionLabels.keys)
      if (p != scriptPermission || supports('scriptEditor')) p,
];

/// The message shown where a right is missing.
String missingPermissionText(String permission) =>
    'Dafür ist das Recht „${accountPermissionLabels[permission]?.$1 ?? permission}“ nötig.';

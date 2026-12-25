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

/// Label and description of each right, for granting and display.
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

/// What to say of a right that comes with another one of [granted], which
/// is no choice of its own then; null for any other.
String? includedNote(String permission, Iterable<String> granted) =>
    switch (includedWith(permission, granted)) {
      final by? => 'In „${accountPermissionLabels[by]!.$1}“ enthalten',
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

/// The message shown where a right is missing.
String missingPermissionText(String permission) =>
    'Dafür ist das Recht „${accountPermissionLabels[permission]?.$1 ?? permission}“ nötig.';

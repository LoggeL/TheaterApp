import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/account_permissions.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../data/api_client.dart';
import '../../../shared/feedback.dart';
import '../../../shared/format.dart';
import '../../../shared/widgets/state_pill.dart';
import '../domain/account_roster.dart';

/// The access status of a person or account (see [accessStatusLabel]), with
/// the same colour and icon in every admin list.
class AccessStatusPill extends StatelessWidget {
  const AccessStatusPill(this.status, {super.key});
  final String status;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (color, icon) = switch (status) {
      'approved' => (scheme.secondary, Icons.check_circle),
      'inactive' => (scheme.onSurfaceVariant, Icons.pause_circle),
      'waiting' => (scheme.primary, Icons.hourglass_top),
      'unverified' => (scheme.onSurfaceVariant, Icons.mark_email_unread),
      'suspended' => (scheme.error, Icons.block),
      'rejected' => (scheme.error, Icons.cancel),
      'unassigned' => (scheme.primary, Icons.person_off),
      _ => (scheme.onSurfaceVariant, Icons.link_off),
    };
    return StatePill(accessStatusLabel(status), color: color, icon: icon);
  }
}

/// Short text of [rights], e.g. "Admin" or "Termine verwalten · Regie:
/// Sommerstück"; "Mitglied" for a plain account, empty without an account
/// and direction. The account's rights of a suspended account are marked
/// "(ruht)", like the pills.
String rightsSummary(AccessRights rights) {
  String resting(String label) => rights.resting ? '$label (ruht)' : label;
  return [
    if (rights.admin) resting('Admin'),
    for (final p in rights.permissions)
      resting(accountPermissionLabels[p]?.$1 ?? p),
    for (final title in rights.directorOf) 'Regie: $title',
    if (rights.memberOnly) resting('Mitglied'),
  ].join(' · ');
}

const _permissionIcons = {
  adminPermission: Icons.admin_panel_settings_outlined,
  eventsPermission: Icons.edit_calendar_outlined,
  cuesPermission: Icons.tune_rounded,
  scriptPermission: Icons.history_edu_outlined,
  authorPermission: Icons.auto_stories_outlined,
};

/// Pills for a role's attached App-Rechte (`admin`, `events`, `cues`,
/// `script`, `author`), using the same colours and icons as [RightsPills].
List<Widget> rolePermissionPills(
  BuildContext context,
  Iterable<String> permissions, {
  bool muted = false,
}) {
  final mutedColor = Theme.of(context).colorScheme.onSurfaceVariant;
  return [
    for (final p in normalizeRolePermissions(permissions))
      StatePill(
        rolePermissionLabels[p]?.$1 ?? p,
        color: muted
            ? mutedColor
            : p == adminPermission
            ? StageTheme.violet
            : StageTheme.green,
        icon: _permissionIcons[p],
      ),
  ];
}

/// The rights of an entry as pills: "Admin", each granted right, "Regie:
/// Stück" and "Mitglied" when there is nothing else. Rights of a suspended
/// account are muted and marked as resting, since they return when it is
/// released.
class RightsPills extends StatelessWidget {
  const RightsPills(this.rights, {super.key});
  final AccessRights rights;

  /// The single pills, for a row that shows them next to others.
  static List<Widget> of(BuildContext context, AccessRights rights) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    String resting(String label) => rights.resting ? '$label · ruht' : label;
    return [
      if (rights.admin)
        StatePill(
          resting('Admin'),
          color: rights.resting ? muted : StageTheme.violet,
          icon: Icons.admin_panel_settings_outlined,
        ),
      for (final p in rights.permissions)
        StatePill(
          resting(accountPermissionLabels[p]?.$1 ?? p),
          color: rights.resting ? muted : StageTheme.green,
          icon: _permissionIcons[p],
        ),
      for (final title in rights.directorOf)
        StatePill(
          'Regie: $title',
          color: StageTheme.orange,
          icon: Icons.theater_comedy_outlined,
        ),
      if (rights.memberOnly) StatePill(resting('Mitglied'), color: muted),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final pills = of(context, rights);
    if (pills.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: 6, runSpacing: 6, children: pills);
  }
}

/// Opens the rights editor of the linked [account] named [name]. Resolves
/// to true when a change was sent, also when the server refused it, so the
/// caller reloads the current rights.
Future<bool> showAccountRightsSheet(
  BuildContext context, {
  required AppController controller,
  required JsonMap account,
  required String name,
}) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => AccountRightsSheet(
        controller: controller,
        account: account,
        name: name,
      ),
    ) ==
    true;

/// Edits the role and rights of one account in one place: "Admin" holds
/// every right but "Autor", which stays a choice of its own; below it each
/// right of [accountPermissionLabels]. Saving confirms once and then sends
/// `account.role` (with the kept rights when an admin becomes a member) if
/// the role changed, else `account.permissions`. It needs a connection and
/// sends past the outbox: offline, saving is disabled with a note in the
/// sheet.
class AccountRightsSheet extends StatefulWidget {
  const AccountRightsSheet({
    super.key,
    required this.controller,
    required this.account,
    required this.name,
  });
  final AppController controller;
  final JsonMap account;
  final String name;
  @override
  State<AccountRightsSheet> createState() => _AccountRightsSheetState();
}

/// What granting or taking a single right asks and reports: the questions
/// [give] and [take], the others each after the person's name. [still] ends
/// the sentence on what a former admin keeps.
typedef _PermissionTexts = ({
  String give,
  String take,
  String still,
  String gain,
  String loss,
  String gained,
  String lost,
});

const _permissionTexts = <String, _PermissionTexts>{
  eventsPermission: (
    give: 'Termine verwalten erlauben?',
    take: 'Termine verwalten entziehen?',
    still: 'alle Termine verwalten',
    gain:
        'kann danach alle Termine, Serien und Terminfinder verwalten und '
        'Rückmeldungen mit Absagegründen sehen.',
    loss:
        'kann danach keine Termine mehr anlegen oder ändern und sieht keine '
        'Rückmeldungen anderer mehr.',
    gained: 'darf jetzt Termine verwalten.',
    lost: 'verwaltet keine Termine mehr.',
  ),
  cuesPermission: (
    give: 'Technik erlauben?',
    take: 'Technik entziehen?',
    still: 'Cues ändern',
    gain:
        'kann danach in veröffentlichten Drehbüchern Cues für Licht, Ton, '
        'Technik, Requisiten und Mikrofone eintragen, ändern und löschen, den '
        'Text aber nicht.',
    loss: 'kann danach keine Cues mehr eintragen oder ändern.',
    gained: 'darf jetzt Cues eintragen und ändern.',
    lost: 'ändert keine Cues mehr.',
  ),
  scriptPermission: (
    give: 'Drehbuch bearbeiten erlauben?',
    take: 'Drehbuch bearbeiten entziehen?',
    still: 'alle Drehbücher bearbeiten',
    gain:
        'kann danach Drehbücher schreiben und in allen Stücken Zeilen und '
        'Cues ändern.',
    loss: 'kann danach keine Drehbücher mehr schreiben oder ändern.',
    gained: 'darf jetzt Drehbücher bearbeiten.',
    lost: 'bearbeitet keine Drehbücher mehr.',
  ),
  authorPermission: (
    give: 'Zum Autor machen?',
    take: 'Autor-Rolle entziehen?',
    still: 'eigene Storys schreiben',
    gain:
        'kann danach Stücke schreiben und eigene Storys anlegen. Niemand '
        'sonst sieht sie, auch kein Admin, bis etwas davon freigegeben ist. '
        'Das gilt dann auch für eigene Entwürfe, an denen sonst niemand '
        'geschrieben hat.',
    loss:
        'kommt danach nicht mehr an die eigenen Storys. Sie bleiben '
        'gespeichert und für alle anderen verschlossen.',
    gained: 'ist jetzt Autor.',
    lost: 'ist kein Autor mehr.',
  ),
};

class _AccountRightsSheetState extends State<AccountRightsSheet> {
  late final bool _wasAdmin = widget.account['role'] == 'admin';
  late final Set<String> _before = accountPermissionsOf(widget.account).toSet();
  late bool _admin = _wasAdmin;

  /// What is ticked by itself, also while the role covers it.
  late final Set<String> _selected = {..._before};
  bool _busy = false;

  bool get _approved => widget.account['status'] == 'approved';

  /// Admin rights need an approved account and server support.
  bool get _roleEditable =>
      _approved && widget.controller.supports('accountRole');

  /// The rights that can be ticked; none on older servers.
  List<String> get _grantable =>
      grantablePermissions(widget.controller.supports);

  /// The rights that are a choice: for an admin only what the role lacks.
  Iterable<String> get _open =>
      _admin ? grantedToAdmins(_grantable) : _grantable;

  /// The rights to be sent.
  List<String> get _kept => [
    for (final p in _open)
      if (_selected.contains(p)) p,
  ];

  /// What the choice adds and takes, apart from the role: one that another
  /// right includes is neither.
  Set<String> get _gained => {
    for (final p in _kept)
      if (!(_wasAdmin && p != authorPermission) && !isGranted(p, _before)) p,
  };
  Set<String> get _lost => {
    for (final p in _before)
      if (!(_admin && p != authorPermission) && !isGranted(p, _selected)) p,
  };

  bool get _changed =>
      _admin != _wasAdmin || _gained.isNotEmpty || _lost.isNotEmpty;

  /// What goes with the right to be an author, if that was all there was.
  String get _loss =>
      '${widget.name} ${_permissionTexts[_lost.single]!.loss}'
      '${_lost.single == authorPermission && !_admin && !_selected.contains(scriptPermission) ? ' Drehbücher bearbeiten geht dann auch nicht mehr.' : ''}'
      '${_lost.single == scriptPermission && _kept.contains(cuesPermission) ? ' Cues ändern geht weiter.' : ''}';

  Future<bool> _confirm() {
    final name = widget.name;
    final gained = _gained, lost = _lost;
    // The role is one question; whether they are an author goes with it.
    final author = gained.contains(authorPermission)
        ? '\n\n$name ${_permissionTexts[authorPermission]!.gain}'
        : lost.contains(authorPermission)
        ? '\n\n$name ${_permissionTexts[authorPermission]!.loss}'
        : '';
    if (_admin && !_wasAdmin) {
      return confirmAction(
        context,
        title: 'Admin-Rechte geben?',
        message:
            '$name kann danach Termine, Mitteilungen, Produktionen, '
            'Personen und Konten verwalten und anderen Admin-Rechte geben '
            'oder entziehen. Die Änderung gilt in der App ab der nächsten '
            'Aktualisierung.$author',
        confirmLabel: 'Admin-Rechte geben',
        scrollable: true,
      );
    }
    if (!_admin && _wasAdmin) {
      final still = Fmt.listed([
        for (final p in _grantable)
          // Whoever edits scripts changes their cues anyway.
          if (isGranted(p, _kept) &&
              !gained.contains(p) &&
              !(p == cuesPermission && isIncluded(p, _kept)))
            _permissionTexts[p]!.still,
      ]);
      return confirmDestructive(
        context,
        title: 'Admin-Rechte entziehen?',
        message: still.isNotEmpty
            ? '$name behält den Zugang als Mitglied und verliert den '
                  'Admin-Bereich, kann aber weiterhin $still. Die Änderung '
                  'gilt in der App ab der nächsten Aktualisierung.$author'
            : '$name behält den Zugang als Mitglied, kann die Verwaltung '
                  'aber nicht mehr nutzen. Die Änderung gilt in der App ab '
                  'der nächsten Aktualisierung.$author',
        confirmLabel: 'Entziehen',
        scrollable: true,
      );
    }
    if (gained.length == 1 && lost.isEmpty) {
      return confirmAction(
        context,
        title: _permissionTexts[gained.single]!.give,
        message: '$name ${_permissionTexts[gained.single]!.gain}',
        confirmLabel: 'Erlauben',
      );
    }
    if (lost.length == 1 && gained.isEmpty) {
      return confirmDestructive(
        context,
        title: _permissionTexts[lost.single]!.take,
        message: _loss,
        confirmLabel: 'Entziehen',
      );
    }
    String labels(Set<String> ps) =>
        ps.map((p) => '„${accountPermissionLabels[p]?.$1 ?? p}“').join(', ');
    return confirmAction(
      context,
      title: 'Rechte ändern?',
      message: [
        if (gained.isNotEmpty) '$name erhält ${labels(gained)}.',
        if (lost.isNotEmpty) '$name verliert ${labels(lost)}.',
      ].join(' '),
      confirmLabel: 'Speichern',
    );
  }

  String get _doneText {
    final name = widget.name;
    if (_admin != _wasAdmin) {
      return _admin ? '$name ist jetzt Admin.' : '$name ist jetzt Mitglied.';
    }
    final gained = _gained, lost = _lost;
    return switch ((gained.length, lost.length)) {
      (1, 0) => '$name ${_permissionTexts[gained.single]!.gained}',
      (0, 1) => '$name ${_permissionTexts[lost.single]!.lost}',
      _ => 'Rechte von $name gespeichert.',
    };
  }

  Future<void> _save() async {
    if (_busy || !_changed || widget.controller.isOffline) return;
    if (!await _confirm() || !mounted) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final a = widget.account;
    final body = _admin != _wasAdmin
        ? {
            'action': 'account.role',
            'uid': a['uid'],
            'version': a['version'],
            'role': _admin ? 'admin' : 'member',
            // Older servers without rights only know the role.
            if (_grantable.isNotEmpty) ...{
              'permissions': _kept,
              'known': _grantable,
            },
          }
        : {
            'action': 'account.permissions',
            'uid': a['uid'],
            'version': a['version'],
            'permissions': _kept,
            // The server keeps rights this app does not show.
            'known': [..._open],
          };
    String text;
    try {
      // Never through the outbox: a change waiting offline would apply
      // later unseen and carry this version into a second edit.
      await widget.controller.performActionOnline(body);
      text = _doneText;
    } catch (e) {
      text = e is ApiException && e.retryable
          // The request may have arrived before the connection broke.
          ? 'Keine Antwort vom Server – ob die Rechte geändert wurden, ist '
                'offen. Die Liste wurde neu geladen.'
          : userMessage(e);
    }
    // The caller reloads the list in every case, also after a refusal.
    if (mounted) Navigator.pop(context, true);
    messenger.showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final suspended = widget.account['status'] == 'suspended';
    return PopScope(
      canPop: !_busy,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Rechte von ${widget.name}',
                style: theme.textTheme.titleLarge,
              ),
              if (suspended)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Der Zugang ist gesperrt. Die Rechte ruhen und gelten nach '
                    'einer erneuten Freigabe wieder.',
                    style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
              const SizedBox(height: 8),
              SwitchListTile(
                key: const ValueKey('rights-admin'),
                contentPadding: EdgeInsets.zero,
                value: _admin,
                onChanged: _busy || !_roleEditable
                    ? null
                    : (v) => setState(() {
                        _admin = v;
                        // Leaving admin keeps the rights the switch showed;
                        // a former admin keeps them all by default. To be an
                        // author was a choice before and stays one.
                        if (!v) {
                          final kept = _wasAdmin && _grantable.isNotEmpty
                              ? _grantable
                              : _before;
                          _selected
                            ..retainAll(const {authorPermission})
                            ..addAll(kept.where((p) => p != authorPermission));
                        }
                      }),
                title: const Text('Admin'),
                subtitle: Text(
                  !_roleEditable
                      ? 'Admin-Rechte gibt es nur für freigegebene Zugänge'
                      : _grantable.contains(authorPermission)
                      ? 'Alle Rechte außer „Autor“, auch Konten, '
                            'Mitteilungen, Produktionen und Termine'
                      : 'Alle Rechte, auch Konten, Mitteilungen, Produktionen '
                            'und Termine',
                ),
              ),
              for (final p in _grantable)
                CheckboxListTile(
                  key: ValueKey('rights-permission-$p'),
                  contentPadding: EdgeInsets.zero,
                  value: !_open.contains(p) || isGranted(p, _kept),
                  // One that comes with the role or another right is no choice.
                  onChanged:
                      _busy || !_open.contains(p) || isIncluded(p, _selected)
                      ? null
                      : (v) => setState(
                          () => v == true
                              ? _selected.add(p)
                              : _selected.remove(p),
                        ),
                  title: Text(accountPermissionLabels[p]!.$1),
                  subtitle: Text(
                    !_open.contains(p)
                        ? 'Haben Admins immer'
                        : includedNote(p, _selected) ??
                              accountPermissionLabels[p]!.$2,
                  ),
                ),
              // Inside the sheet: a SnackBar would show beneath it.
              ListenableBuilder(
                listenable: widget.controller,
                builder: (context, _) {
                  final offline = widget.controller.isOffline;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (offline)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            'Nur mit Verbindung: Rechte lassen sich offline '
                            'nicht ändern.',
                            key: const ValueKey('rights-offline'),
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                        ),
                      const SizedBox(height: 16),
                      // Below each other when large text needs the width.
                      SizedBox(
                        width: double.infinity,
                        child: OverflowBar(
                          alignment: MainAxisAlignment.end,
                          overflowAlignment: OverflowBarAlignment.end,
                          spacing: 8,
                          overflowSpacing: 8,
                          children: [
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => Navigator.pop(context, false),
                              child: const Text('Abbrechen'),
                            ),
                            FilledButton(
                              onPressed: _busy || !_changed || offline
                                  ? null
                                  : _save,
                              child: const Text('Speichern'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

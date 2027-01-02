import 'package:flutter/material.dart';

import '../../../core/account_permissions.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/widgets.dart';
import '../data/accounts_api.dart';
import '../domain/account_roster.dart';
import 'access_actions.dart';
import 'access_widgets.dart';
import 'password_reset_dialog.dart';

/// "App-Zugang" of the person editor: status, rights and login of the
/// person's account with every access action, or "Konto verknüpfen" when
/// the person has none. Everything here takes effect at once, apart from
/// what the editor saves. Loads the account list itself; admins only.
class PersonAccessSection extends StatefulWidget {
  const PersonAccessSection({
    super.key,
    required this.controller,
    required this.member,
    this.reloadToken = 0,
    this.beforeOpenApproval,
    this.onApprovalClosed,
    this.onEntryLoaded,
  });
  final AppController controller;
  final JsonMap member;

  /// Incrementing this reloads the account roster (e.g. after returning from
  /// "Rollen verwalten" where role permissions and account versions may have
  /// changed).
  final int reloadToken;

  /// Called before opening account linking/approval so the editor can prompt
  /// to save or discard unsaved changes first. Returning false cancels.
  final Future<bool> Function()? beforeOpenApproval;

  /// Called after returning from account linking/approval with the freshly
  /// loaded roster so the editor can sync updated member version and roles.
  final Future<void> Function(AccountRoster? roster)? onApprovalClosed;

  /// Reports the loaded [AccessEntry] for this person (e.g. so role rights
  /// summary knows whether access is approved, pending or suspended).
  final ValueChanged<AccessEntry?>? onEntryLoaded;

  @override
  State<PersonAccessSection> createState() => _PersonAccessSectionState();
}

class _PersonAccessSectionState extends State<PersonAccessSection> {
  /// The last loaded account list; it stays while a reload runs.
  AccountRoster? _roster;
  bool _loading = true;

  int get _personId => intValue(widget.member['id']);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(PersonAccessSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reloadToken != oldWidget.reloadToken) {
      _load();
    }
  }

  Future<AccountRoster?> _load() async {
    if (mounted) setState(() => _loading = true);
    AccountRoster? loaded;
    try {
      final roster = await fetchRoster(widget.controller);
      loaded = roster;
      if (mounted) {
        setState(() => _roster = roster);
        widget.onEntryLoaded?.call(
          AccessEntry(
            member: roster.memberFor(_personId) ?? widget.member,
            account: roster.accountFor(_personId),
          ),
        );
      }
    } catch (_) {
      // Without the list the section offers to try again.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
    return loaded;
  }

  /// Runs [action] and reloads when it changed something.
  Future<void> _run(Future<bool> Function() action) async {
    if (await action() && mounted) await _load();
  }

  /// Opens account linking/approval after letting the parent editor handle
  /// any unsaved form changes, then reloads both roster and editor state.
  Future<void> _openApprovalFlow(Future<bool> Function() open) async {
    if (widget.beforeOpenApproval != null) {
      final ok = await widget.beforeOpenApproval!();
      if (!ok || !mounted) return;
    }
    final opened = await open();
    if (!opened || !mounted) return;
    final roster = await _load();
    if (mounted && widget.onApprovalClosed != null) {
      await widget.onApprovalClosed!(roster);
    }
  }

  /// The account itself on top, its actions as rows below.
  List<Widget> _rows(BuildContext context, AccountRoster roster) {
    final scheme = Theme.of(context).colorScheme;
    final c = widget.controller;
    final unified = c.supports(rolePermissionsFeature);
    final entry = AccessEntry(
      member: roster.memberFor(_personId) ?? widget.member,
      account: roster.accountFor(_personId),
    );
    final a = entry.account, status = accessStatus(entry);
    final own = isOwnAccess(c, entry);
    final login = a == null ? '' : accountLoginLine(a);
    final note = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    Widget action(
      String key,
      IconData icon,
      String title,
      VoidCallback onTap, {
      bool dangerous = false,
    }) => SheetRow(
      key: ValueKey(key),
      icon: icon,
      iconColor: dangerous ? scheme.error : null,
      title: title,
      titleStyle: dangerous ? TextStyle(color: scheme.error) : null,
      trailing: const SizedBox.shrink(),
      onTap: onTap,
    );
    return [
      Padding(
        padding: const EdgeInsets.all(StageSpace.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                AccessStatusPill(status),
                // The server denies an inactive person any access, whatever
                // the account says.
                if (entry.inactive) const AccessStatusPill('inactive'),
                ...RightsPills.of(context, roster.rights(entry)),
              ],
            ),
            const SizedBox(height: StageSpace.s),
            if (a == null)
              Text(
                entry.inactive
                    ? 'Kein App-Konto verknüpft. Aktiviere die Person, um ein '
                          'Konto zu verknüpfen.'
                    : 'Kein App-Konto verknüpft. Sobald sich die Person '
                          'registriert, verknüpfst du ihr Konto hier.',
                style: note,
              )
            else ...[
              SelectableText(textValue(a['email'], 'Keine E-Mail hinterlegt')),
              if (login.isNotEmpty) Text(login, style: note),
            ],
            if (own)
              Text(
                unified
                    ? 'Sperren oder Löschen deines eigenen Kontos ist nur '
                          'über einen anderen Admin möglich.'
                    : 'Deinen eigenen Zugang kann nur ein anderer Admin '
                          'ändern.',
                style: note,
              ),
          ],
        ),
      ),
      if (status == 'noAccount' && !entry.inactive)
        action(
          'access-link',
          Icons.link,
          'Konto verknüpfen',
          () => _openApprovalFlow(
            () => linkAccountTo(context, c, entry.member!, roster),
          ),
        ),
      if (status == 'waiting')
        action(
          'access-approve',
          Icons.how_to_reg_outlined,
          'Prüfen & verknüpfen',
          () => _openApprovalFlow(() async {
            await openAccountApproval(context, c, a!, roster);
            return true;
          }),
        ),
      if (!unified && !own && a != null && accountRightsEditable(c, a))
        action(
          'access-rights',
          Icons.admin_panel_settings_outlined,
          'Rechte bearbeiten…',
          () => _run(
            () => showAccountRightsSheet(
              context,
              controller: c,
              account: a,
              name: entry.name,
            ),
          ),
        ),
      if (!own && a != null && accountPasswordResetAvailable(c, a))
        action(
          'access-password-reset',
          Icons.key_outlined,
          'Passwort-Link erzeugen…',
          () => showPasswordResetLink(context, c, a),
        ),
      if (!own && a?['status'] == 'approved')
        action(
          'access-suspend',
          Icons.block,
          'Zugang sperren',
          () => _run(
            () => suspendAccount(
              context,
              c,
              a!,
              onUndone: () {
                if (mounted) _load();
              },
            ),
          ),
        ),
      if (!own && a != null && accountReleasable(a))
        action(
          'access-release',
          Icons.check_circle_outline,
          'Wieder freigeben',
          () => _run(() => releaseAccount(context, c, a)),
        ),
      if (!own && a != null)
        action(
          'access-delete',
          Icons.delete_outline,
          'Konto löschen',
          () => _run(() => deleteAccount(context, c, a)),
          dangerous: true,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final roster = _roster;
    final unified = widget.controller.supports(rolePermissionsFeature);
    return Column(
      key: const ValueKey('member-editor-account'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHead(
          'App-Zugang',
          trailing: _loading && roster != null
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : null,
        ),
        if (roster != null) ...[
          RowSheet(children: _rows(context, roster)),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              StageSpace.xs,
              StageSpace.s,
              StageSpace.xs,
              0,
            ),
            child: Text(
              unified
                  ? 'Kontostatus, Verknüpfung und Löschen gelten sofort – '
                        'Rollen oben erst mit „Speichern“.'
                  : 'Änderungen am Zugang gelten sofort, auch ohne '
                        '„Speichern“.',
              style: StageText.note.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ] else if (_loading)
          const LoadingRows(count: 2)
        else
          NoticeBar(
            'Der App-Zugang lässt sich gerade nicht laden.',
            icon: Icons.cloud_off_outlined,
            tone: NoticeTone.neutral,
            actionLabel: 'Erneut versuchen',
            onAction: _load,
          ),
      ],
    );
  }
}

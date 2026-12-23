import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../accounts/data/accounts_api.dart';
import '../../accounts/ui/person_access_section.dart';
import '../../casting/domain/casting.dart';
import '../../casting/ui/person_productions.dart';
import 'roles_admin_screen.dart';
import 'website_profile_link.dart';

/// Creates or edits a person. When a new person was saved, the route pops
/// with their id (null while the creation still waits for a connection).
class MemberEditorScreen extends StatefulWidget {
  const MemberEditorScreen({
    super.key,
    required this.controller,
    this.member,
    this.initialName,
  });
  final AppController controller;
  final JsonMap? member;

  /// Prefills the name of a new person, e.g. from a registration.
  final String? initialName;
  @override
  State<MemberEditorScreen> createState() => _MemberEditorScreenState();
}

class _MemberEditorScreenState extends State<MemberEditorScreen> {
  late final TextEditingController _name;
  late bool _active;
  late Set<String> _roles;
  late final String _initialName;
  late final bool _initialActive;
  late final Set<String> _initialRoles;
  final _nameField = GlobalKey();
  final _nameFocus = FocusNode();
  bool _busy = false, _saving = false, _saved = false, _touched = false;

  /// Why the server refused to save; shown in the bar until the next try.
  String? _error;

  /// The person's productions, read once per data version.
  List<ProductionCredit> _credits = const [];
  int? _creditsVersion;
  @override
  void initState() {
    super.initState();
    _initialName = widget.member == null
        ? (widget.initialName ?? '').trim()
        : textValue(widget.member?['name']);
    // Typing builds only the field and the bar again.
    _name = TextEditingController(text: _initialName)
      ..addListener(() => _touched |= _name.text != _initialName);
    _active = _initialActive = widget.member?['active'] != false;
    _initialRoles = jsonList(
      widget.member?['roleIds'],
    ).map((r) => r.toString()).toSet();
    _roles = {..._initialRoles};
  }

  bool get _nameMissing => _name.text.trim().isEmpty;

  bool get _dirty =>
      !_saved &&
      (_name.text.trim() != _initialName.trim() ||
          _active != _initialActive ||
          _roles.length != _initialRoles.length ||
          !_roles.containsAll(_initialRoles));

  @override
  void dispose() {
    _name.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_nameMissing || _busy) return;
    final messenger = ScaffoldMessenger.of(context);
    final known = widget.controller.members.map((m) => m.id).toSet();
    setState(() {
      _busy = _saving = true;
      _error = null;
    });
    try {
      final outcome = await widget.controller.performAction({
        'action': 'member.save',
        'id': widget.member?['id'],
        'version': widget.member?['version'] ?? 1,
        'name': _name.text,
        'active': _active,
        'roleIds': _roles.toList(),
      });
      if (!mounted) return;
      // A new person has an id once the server took it and the list reloaded.
      final created = widget.member != null
          ? null
          : widget.controller.members
                .where(
                  (m) => !known.contains(m.id) && m.name == _name.text.trim(),
                )
                .map((m) => m.id)
                .singleOrNull;
      setState(() => _saved = true);
      Navigator.pop(context, created);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            outcomeText(
              outcome,
              done: 'Person gespeichert.',
              queued:
                  'Person vorgemerkt – wird übertragen, sobald die Verbindung steht.',
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _error = userMessage(e));
    } finally {
      if (mounted) setState(() => _busy = _saving = false);
    }
  }

  /// Everyone but the own person can be deleted.
  bool get _deletable =>
      widget.member != null &&
      intValue(widget.member!['id'], -1) != widget.controller.user?.personId;

  Future<void> _delete() async {
    final member = widget.member!, name = textValue(member['name']).trim();
    final personId = intValue(member['id'], -1);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => _busy = true);
    try {
      // The server only deletes unlinked people: linked logins go first via
      // the account endpoint, which also removes the Firebase identity.
      // Without that list (offline) only deactivating is possible.
      List<JsonMap>? accounts;
      try {
        final roster = await fetchRoster(widget.controller);
        accounts = roster.accounts
            .where((a) => intValue(a['personId'], -1) == personId)
            .toList();
      } catch (_) {
        if (member['active'] == false) rethrow;
      }
      if (!mounted) return;
      final choice = await showDialog<String>(
        context: context,
        builder: (_) => _DeleteMemberDialog(
          name: name,
          active: member['active'] != false,
          accounts: accounts,
        ),
      );
      if (!mounted || choice == null) return;
      if (choice == 'deactivate') {
        setState(() {
          _active = false;
          _busy = false;
        });
        await _save();
        return;
      }
      for (final a in accounts!) {
        await widget.controller.remote(
          '/admin/accounts/${Uri.encodeComponent(textValue(a['uid']))}',
          method: 'DELETE',
          body: {'version': a['version']},
        );
      }
      await widget.controller.performAction({
        'action': 'member.delete',
        'id': personId,
        'version': member['version'] ?? 1,
      });
      final queued = widget.controller.outbox.any(
        (a) => !a.failed && a.payload['action'] == 'member.delete',
      );
      if (!mounted) return;
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            queued
                ? 'Löschen von $name ist vorgemerkt und wird übertragen, sobald die Verbindung steht.'
                : '$name wurde gelöscht.',
          ),
        ),
      );
    } catch (e) {
      if (mounted) showProblem(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _dangerZone(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final inactive = widget.member?['active'] == false;
    final style = inactive
        ? FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          )
        : OutlinedButton.styleFrom(
            foregroundColor: scheme.error,
            side: BorderSide(color: scheme.error),
          );
    const icon = Icon(Icons.delete_forever_outlined);
    const label = Text('Person löschen');
    return RowSheet(
      children: [
        Padding(
          padding: const EdgeInsets.all(StageSpace.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Gefahrenbereich',
                style: StageText.rowStrong.copyWith(color: scheme.error),
              ),
              const SizedBox(height: StageSpace.xs),
              Text(
                inactive
                    ? 'Diese Person ist nicht mehr aktiv. Hat sie das Theater '
                          'dauerhaft verlassen, kannst du sie mit allen ihren '
                          'Daten endgültig löschen.'
                    : 'Wer nur pausiert, wird besser deaktiviert. Löschen '
                          'entfernt die Person mit allen ihren Daten '
                          'endgültig.',
              ),
              const SizedBox(height: StageSpace.m),
              inactive
                  ? FilledButton.icon(
                      style: style,
                      onPressed: _busy ? null : _delete,
                      icon: icon,
                      label: label,
                    )
                  : OutlinedButton.icon(
                      style: style,
                      onPressed: _busy ? null : _delete,
                      icon: icon,
                      label: label,
                    ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller, member = widget.member;
    return EditorPage(
      controller: c,
      title: member == null ? 'Person anlegen' : 'Person bearbeiten',
      listenable: _name,
      status: () => EditorStatus(
        dirty: _dirty && !_busy,
        isNew: member == null,
        saving: _saving,
        missing: _nameMissing
            ? EditorGap('Name', field: _nameField, focus: _nameFocus)
            : null,
        error: _error,
      ),
      saveLabel: 'Speichern',
      onSave: _save,
      children: (context) => [
        ListenableBuilder(
          key: _nameField,
          listenable: _name,
          builder: (context, _) => TextField(
            controller: _name,
            focusNode: _nameFocus,
            decoration: InputDecoration(
              labelText: 'Name',
              errorText: _nameMissing && _touched
                  ? 'Bitte einen Namen eingeben.'
                  : null,
            ),
            textCapitalization: TextCapitalization.words,
          ),
        ),
        SectionHead(
          'Rollen',
          action: 'Rollen anpassen',
          onAction: () => openPage(context, RolesAdminScreen(controller: c)),
        ),
        Wrap(
          spacing: StageSpace.s,
          runSpacing: StageSpace.xs,
          children: [
            for (final r in c.personRoles)
              FilterChip(
                label: Text(textValue(r['name'])),
                selected: _roles.contains(r['id']),
                onSelected: _busy
                    ? null
                    : (selected) => setState(() {
                        if (selected) {
                          _roles.add(textValue(r['id']));
                        } else {
                          _roles.remove(r['id']);
                        }
                      }),
              ),
          ],
        ),
        const SizedBox(height: StageSpace.l),
        RowSheet(
          leading: false,
          children: [
            SwitchListTile(
              value: _active,
              onChanged: (v) => setState(() => _active = v),
              title: const Text('Aktives Mitglied'),
              subtitle: const Text(
                'Wer pausiert, fehlt in Auswahllisten und kommt nicht in die '
                'App.',
              ),
            ),
          ],
        ),
        // Everything about the person's app access in one place.
        if (member != null && c.user?.isAdmin == true)
          PersonAccessSection(controller: c, member: member),
        if (member != null) ...[
          EditorDetails(children: [_productions(intValue(member['id']))]),
          WebsiteProfileLink(controller: c, personId: intValue(member['id'])),
        ],
      ],
      aside: _deletable ? (context) => [_dangerZone(context)] : null,
    );
  }

  EditorDetail _productions(int personId) {
    if (_creditsVersion != widget.controller.dataVersion) {
      _creditsVersion = widget.controller.dataVersion;
      _credits = PersonProductions.creditsIn(widget.controller, personId);
    }
    return EditorDetail(
      icon: Icons.theater_comedy_outlined,
      title: 'Produktionen',
      value: () => PersonProductions.summary(_credits),
      child: PersonProductions(
        controller: widget.controller,
        credits: _credits,
      ),
    );
  }
}

/// Asks for the person's name before deleting; offers deactivation instead.
/// Pops 'delete', 'deactivate' or null.
class _DeleteMemberDialog extends StatefulWidget {
  const _DeleteMemberDialog({
    required this.name,
    required this.active,
    required this.accounts,
  });
  final String name;
  final bool active;

  /// The person's app accounts; null when they could not be loaded, which
  /// leaves only deactivating.
  final List<JsonMap>? accounts;
  @override
  State<_DeleteMemberDialog> createState() => _DeleteMemberDialogState();
}

class _DeleteMemberDialogState extends State<_DeleteMemberDialog> {
  final _confirmation = TextEditingController();

  @override
  void dispose() {
    _confirmation.dispose();
    super.dispose();
  }

  bool get _confirmed =>
      _confirmation.text.trim().toLowerCase() == widget.name.toLowerCase();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final known = widget.accounts;
    if (known == null) return _offline(context);
    final accounts = known
        .map((a) => textValue(a['email'], textValue(a['name'])))
        .join(', ');
    const items = [
      'Rückmeldungen, Absagegründe und Abwesenheiten',
      'Anwesenheiten und Teilnahmeübersicht',
      'Besetzungen, Regie und Mitwirkung in Stücken',
      'Einladungen, gebuchte Zeitfenster und Lesebestätigungen',
      'Kommentare im Drehbuch und namentliche Stimmen; anonyme Stimmen zählen ohne Namen weiter',
      'Der selbst geschriebene „Über mich“-Text; das Website-Profil bleibt ohne Zuordnung bestehen',
      'Termine, Abstimmungen, Terminfinder und Mitteilungen, die nur an diese Person gingen',
    ];
    return AlertDialog(
      title: Text('${widget.name} endgültig löschen?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Die Person wird mit ihren Daten dauerhaft entfernt. '
              'Das lässt sich nicht rückgängig machen. Gelöscht werden:',
            ),
            const SizedBox(height: 8),
            for (final item in [
              ...items,
              known.isEmpty
                  ? 'Es ist kein App-Konto verknüpft.'
                  : 'Verknüpfte App-Konten samt Anmeldung und Geräten: $accounts',
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('• $item'),
              ),
            const SizedBox(height: 12),
            Text(
              widget.active
                  ? 'Sanfter: Person nur deaktivieren. Dann bleibt alles '
                        'erhalten, sie erscheint nicht mehr in Auswahllisten und '
                        'ihr App-Zugang ist gesperrt.'
                  : 'Wenn du die Daten noch brauchst, lass die Person einfach '
                        'deaktiviert.',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _confirmation,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Zur Bestätigung „${widget.name}“ eingeben',
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        if (widget.active)
          TextButton(
            onPressed: () => Navigator.pop(context, 'deactivate'),
            child: const Text('Nur deaktivieren'),
          ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          onPressed: _confirmed ? () => Navigator.pop(context, 'delete') : null,
          child: const Text('Endgültig löschen'),
        ),
      ],
    );
  }

  /// Without a connection the linked accounts are unknown, so the person
  /// cannot be deleted yet; deactivating works offline.
  Widget _offline(BuildContext context) => AlertDialog(
    title: Text('${widget.name} löschen?'),
    content: const Text(
      'Die verknüpften App-Konten konnten gerade nicht geladen werden. '
      'Endgültig löschen geht erst wieder mit Verbindung. Deaktivieren kannst '
      'du die Person schon jetzt: Dann bleibt alles erhalten, sie erscheint '
      'nicht mehr in Auswahllisten und ihr App-Zugang ist gesperrt.',
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, 'deactivate'),
        child: const Text('Nur deaktivieren'),
      ),
    ],
  );
}

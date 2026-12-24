import 'package:flutter/material.dart';

import '../../../core/account_permissions.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/layout/breakpoints.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../auth/ui/sign_in_providers.dart';
import '../../casting/domain/casting.dart';
import '../../ensemble/admin/member_editor_screen.dart';
import '../domain/account_roster.dart';
import 'access_row.dart';
import 'access_widgets.dart';

/// Where an account's name comes from when the person did not supply one,
/// e.g. "Google-Konto"; "Anmeldekonto" for unknown providers and e-mail.
String accountNameSource(Object? provider) {
  final name = provider == 'password' ? null : providerNames[provider];
  return name == null ? 'Anmeldekonto' : '$name-Konto';
}

/// People who may be linked to [account], best name match first: the same
/// name, then a similar one, then everyone else alphabetically.
List<TheaterMember> rankApprovalCandidates(
  String accountName,
  Iterable<TheaterMember> people,
) {
  final scored = [
    for (final m in people)
      (member: m, score: nameMatchScore(accountName, m.name)),
  ];
  scored.sort((a, b) {
    final byScore = b.score.compareTo(a.score);
    return byScore != 0
        ? byScore
        : normalizeName(a.member.name).compareTo(normalizeName(b.member.name));
  });
  return [for (final s in scored) s.member];
}

/// The only person carrying exactly [accountName], if there is one.
TheaterMember? uniqueExactMatch(
  String accountName,
  Iterable<TheaterMember> people,
) {
  final exact = people
      .where((m) => nameMatchScore(accountName, m.name) == 2)
      .toList();
  return exact.length == 1 ? exact.single : null;
}

/// What the bot trap noticed, for the approval notice.
String _botTrapNotice(JsonMap a) =>
    '${a['botTrap'] == 'fast' ? 'Diese Registrierung wurde ungewöhnlich schnell abgeschickt.' : 'Bei dieser Registrierung wurde ein für Menschen unsichtbares Feld ausgefüllt.'} '
    'Das spricht für ein automatisiertes Programm, deshalb kam keine '
    'Push-Nachricht. Bitte prüfe die Anfrage besonders sorgfältig.';

/// Links a registration to a person and lets it in: who it is and what to
/// watch out for first, then the people with a matching name, then the
/// rights. The bar at the bottom says who gets which rights.
class AccountApprovalScreen extends StatefulWidget {
  const AccountApprovalScreen({
    super.key,
    required this.controller,
    required this.account,
    required this.accounts,
    this.initialPersonId,
  });
  final AppController controller;
  final JsonMap account;
  final List<JsonMap> accounts;
  final int? initialPersonId;
  @override
  State<AccountApprovalScreen> createState() => _AccountApprovalScreenState();
}

class _AccountApprovalScreenState extends State<AccountApprovalScreen> {
  int? _person;
  String _role = 'member';

  /// People chosen without a matching name; they stay on offer.
  final _chosen = <int>{};
  bool _showLinked = false;

  /// The rights on offer (none on older servers), and the ones switched on;
  /// admins have all but that of an author anyway.
  List<String> get _grantable {
    final all = grantablePermissions(widget.controller.supports);
    return _role == 'admin' ? grantedToAdmins(all).toList() : all;
  }

  final _permissions = <String>{};
  List<String> get _granted => [
    for (final p in _grantable)
      if (_permissions.contains(p)) p,
  ];
  bool _busy = false;

  /// Set once the member list is current; the suggestion is chosen then.
  bool _suggested = false;
  @override
  void initState() {
    super.initState();
    _person = widget.initialPersonId;
    _suggested = _person != null;
    _choose(_person);
    // Refreshing notifies listeners, which must not happen during build.
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshPeople());
  }

  String get _accountName => textValue(widget.account['name']);

  void _choose(int? id) {
    if (id == null) return;
    _person = id;
    _chosen.add(id);
  }

  Set<int> get _linked => widget.accounts
      .where((x) => x['personId'] != null)
      .map((x) => intValue(x['personId']))
      .toSet();

  /// Loads the current person list, then preselects a unique exact match.
  Future<void> _refreshPeople() async {
    try {
      await widget.controller.refresh();
    } catch (_) {
      // The cached list stays usable; refresh errors show in the banner.
    }
    if (!mounted || _suggested) return;
    final match = _suggestion;
    setState(() {
      _suggested = true;
      _person ??= match?.id;
    });
  }

  TheaterMember? get _suggestion => uniqueExactMatch(
    _accountName,
    widget.controller.members.where((m) => m.active && !_linked.contains(m.id)),
  );

  Future<void> _createPerson() async {
    final id = await openPage<int>(
      context,
      MemberEditorScreen(
        controller: widget.controller,
        initialName: _accountName,
      ),
    );
    if (!mounted) return;
    setState(() => _choose(id));
  }

  /// Everyone who has no account yet, best name match first.
  Future<void> _pickPerson() async {
    final linked = _linked;
    final free = rankApprovalCandidates(
      _accountName,
      widget.controller.members.where(
        (m) => m.active && !linked.contains(m.id),
      ),
    );
    final person = await pickPerson(
      context,
      widget.controller,
      people: free,
      suggested: {
        for (final m in free)
          if (nameMatchScore(_accountName, m.name) > 0) m.id,
      },
    );
    if (!mounted) return;
    setState(() => _choose(person?.id));
  }

  Future<void> _save(bool approve) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (!approve) {
        final confirmed = await confirmDestructive(
          context,
          title: 'Anfrage ablehnen?',
          message:
              'Die Anfrage von ${textValue(widget.account['name'])} '
              '(${textValue(widget.account['email'])}) wird abgelehnt. '
              'Das Konto erhält keinen Zugang. Du kannst es später unter '
              '„Personen & Zugänge“ erneut prüfen.',
          confirmLabel: 'Ablehnen',
          scrollable: true,
        );
        if (!confirmed || !mounted) return;
      }
      // The route pops before the confirmation shows.
      final messenger = ScaffoldMessenger.of(context);
      final outcome = await widget.controller.performAction(
        approve
            ? {
                'action': 'account.approve',
                'uid': widget.account['uid'],
                'version': widget.account['version'],
                'personId': _person,
                'role': _role,
                if (_grantable.isNotEmpty) 'permissions': _granted,
              }
            : {
                'action': 'account.status',
                'uid': widget.account['uid'],
                'version': widget.account['version'],
                'status': 'rejected',
              },
      );
      if (!mounted) return;
      Navigator.pop(context);
      final done = approve
          ? 'Konto von $_accountName freigegeben.'
          : 'Anfrage von $_accountName abgelehnt.';
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            outcomeText(
              outcome,
              done: done,
              queued: '$done Wird bei Verbindung gesendet.',
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) showProblem(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Hint and roles of an assignable person; null when both are empty, so
  /// the tile has no blank second line.
  Widget? _subtitle(TheaterMember m) {
    final text = [
      if (nameMatchScore(_accountName, m.name) == 1) 'Ähnlicher Name',
      widget.controller.roleNames(m.roleIds),
    ].where((s) => s.isNotEmpty).join(' · ');
    return text.isEmpty ? null : Text(text);
  }

  /// What an admin should know before deciding.
  List<String> _warnings(JsonMap a) => [
    if (a['identityReady'] != true)
      'Die E-Mail-Adresse muss zuerst bestätigt werden.',
    if (caughtByBotTrap(a)) _botTrapNotice(a),
    if (withoutBotCheck(a))
      'Bei dieser Registrierung wurde die Botschutz-Frage nicht '
          'beantwortet, etwa mit einer älteren App-Version. Deshalb kam '
          'keine Push-Nachricht. Bitte prüfe die Anfrage besonders '
          'sorgfältig.',
    if (a['nameProvided'] == false)
      'Der Name stammt vom ${accountNameSource(a['provider'])} und '
          'wurde nicht selbst angegeben. Bitte prüfe die Zuordnung '
          'anhand der E-Mail-Adresse.',
  ];

  Widget _header(BuildContext context) {
    final a = widget.account;
    final scheme = Theme.of(context).colorScheme;
    final note = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    return RowSheet(
      children: [
        SheetRow(
          leading: const IconBlock(Icons.person_add_alt),
          title: textValue(a['name']),
          strong: true,
          subtitleWidget: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                a['nameProvided'] == false
                    ? 'Name laut ${accountNameSource(a['provider'])}'
                    : 'Name zur Zuordnung des Kontos',
                style: note,
              ),
              SelectableText(textValue(a['email']), style: note),
            ],
          ),
          below: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              StatePill(
                a['emailVerified'] == true
                    ? 'E-Mail bestätigt'
                    : 'Identität prüfen',
                icon: a['emailVerified'] == true
                    ? Icons.check
                    : Icons.info_outline,
              ),
              AccessStatusPill(accountStatusKey(a)),
              ...suspicionPills(a),
            ],
          ),
        ),
      ],
    );
  }

  Widget _people(BuildContext context) {
    final linked = _linked;
    final suggestion = _suggestion;
    final offered = rankApprovalCandidates(
      _accountName,
      widget.controller.members.where(
        (m) =>
            m.active &&
            !linked.contains(m.id) &&
            (_chosen.contains(m.id) ||
                nameMatchScore(_accountName, m.name) > 0),
      ),
    );
    return RadioGroup<int>(
      groupValue: _person,
      onChanged: (id) {
        if (!_busy) setState(() => _person = id);
      },
      child: RowSheet(
        children: [
          for (final m in offered)
            RadioListTile<int>(
              key: ValueKey('approval-person-${m.id}'),
              value: m.id,
              title: Text(m.name),
              subtitle: _subtitle(m),
              secondary: m.id == suggestion?.id
                  ? const StatePill('Vorschlag', icon: Icons.auto_awesome)
                  : null,
            ),
          SheetRow(
            key: const ValueKey('approval-pick-person'),
            icon: Icons.person_search_outlined,
            title: 'Andere Person wählen …',
            subtitle: offered.isEmpty
                ? 'Niemand ohne Konto heißt ähnlich.'
                : null,
            onTap: _busy ? null : _pickPerson,
          ),
          SheetRow(
            icon: Icons.person_add_outlined,
            title: 'Person anlegen',
            onTap: _busy ? null : _createPerson,
          ),
        ],
      ),
    );
  }

  /// Why somebody is missing above: they have an account already.
  Widget? _linkedPeople() {
    final linked = _linked;
    final names = [
      for (final m in widget.controller.members)
        if (m.active && linked.contains(m.id)) m.name,
    ]..sort((a, b) => normalizeName(a).compareTo(normalizeName(b)));
    if (names.isEmpty) return null;
    return RowSheet(
      children: [
        SheetRow(
          key: const ValueKey('approval-linked-people'),
          icon: Icons.link,
          title: 'Bereits verknüpft (${names.length})',
          trailing: Icon(_showLinked ? Icons.expand_less : Icons.expand_more),
          expanded: _showLinked,
          onTap: () => setState(() => _showLinked = !_showLinked),
          below: _showLinked ? Text(names.join(', ')) : null,
        ),
      ],
    );
  }

  Widget _bar() {
    final ready = widget.account['identityReady'] == true;
    final person = _person == null
        ? null
        : widget.controller.memberById(_person!);
    final rights = [
      _role == 'admin' ? 'Admin' : 'Mitglied',
      for (final p in _granted) accountPermissionLabels[p]!.$1,
    ].join(' · ');
    return BottomActionBar(
      message: _busy
          ? 'Wird gesendet …'
          : !ready
          ? 'E-Mail-Adresse noch nicht bestätigt'
          : _person == null
          ? 'Noch fehlt: Person'
          : person?.name ?? 'Person gewählt',
      detail: _busy || !ready
          ? null
          : _person == null
          ? 'Antippen öffnet die Auswahl'
          : rights,
      onMessageTap: _busy || !ready || _person != null ? null : _pickPerson,
      action: FilledButton(
        onPressed: _busy || _person == null || !ready
            ? null
            : () => _save(true),
        child: const Text('Verknüpfen & freigeben'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AdminScaffold(
    controller: widget.controller,
    title: 'Konto freigeben',
    body: (context) {
      final side = StageSpace.page(context);
      return Column(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: Breakpoints.readablePage,
                ),
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    side,
                    StageSpace.m,
                    side,
                    StageSpace.xxl,
                  ),
                  children: [
                    _header(context),
                    for (final warning in _warnings(widget.account))
                      Padding(
                        padding: const EdgeInsets.only(top: StageSpace.m),
                        child: NoticeBar(
                          warning,
                          icon: Icons.warning_amber_outlined,
                        ),
                      ),
                    const SectionHead('Person zuordnen'),
                    _people(context),
                    if (_linkedPeople() case final linked?) ...[
                      const SizedBox(height: StageSpace.m),
                      linked,
                    ],
                    const SectionHead('Zugriff'),
                    DropdownButtonFormField<String>(
                      initialValue: _role,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Rechte'),
                      items: const [
                        DropdownMenuItem(
                          value: 'member',
                          child: Text('Mitglied'),
                        ),
                        DropdownMenuItem(value: 'admin', child: Text('Admin')),
                      ],
                      onChanged: (s) => setState(() => _role = s!),
                    ),
                    for (final p in _grantable)
                      if (isIncluded(p, _granted) case final included)
                        SwitchListTile(
                          key: ValueKey('approval-permission-$p'),
                          contentPadding: EdgeInsets.zero,
                          value: included || _permissions.contains(p),
                          onChanged: _busy || included
                              ? null
                              : (v) => setState(
                                  () => v
                                      ? _permissions.add(p)
                                      : _permissions.remove(p),
                                ),
                          title: Text(accountPermissionLabels[p]!.$1),
                          subtitle: Text(
                            included
                                ? 'In „Autor“ enthalten'
                                : accountPermissionLabels[p]!.$2,
                          ),
                        ),
                    const SizedBox(height: StageSpace.xl),
                    Center(
                      child: TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: Theme.of(context).colorScheme.error,
                        ),
                        onPressed: _busy ? null : () => _save(false),
                        child: const Text('Anfrage ablehnen'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          _bar(),
        ],
      );
    },
  );
}

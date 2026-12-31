import 'package:flutter/material.dart';

import '../../../app/brand.dart';
import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../core/device_services.dart';
import '../../../core/identity.dart';
import '../../../shared/widgets.dart';
import '../domain/app_user.dart';
import 'auth_scaffold.dart';

class ApprovalPendingScreen extends StatefulWidget {
  const ApprovalPendingScreen({
    super.key,
    required this.controller,
    this.devices,
    this.notice,
  });
  final AppController controller;

  /// Lets a waiting account turn on push, so the approval reaches it.
  final DeviceServices? devices;

  /// What else waits for the approval, with the way back there.
  final Widget? notice;
  @override
  State<ApprovalPendingScreen> createState() => _ApprovalPendingScreenState();
}

enum _Step { blocked, name, verify, waiting }

class _ApprovalPendingScreenState extends State<ApprovalPendingScreen> {
  final _nameForm = GlobalKey<FormState>();
  late final TextEditingController _name;
  bool _busy = false, _editName = false;
  String? _error, _info;
  DateTime? _checkedAt;
  @override
  void initState() {
    super.initState();
    final user = widget.controller.user!;
    _name = TextEditingController(
      text: user.needsRegistrationName ? '' : user.name,
    );
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _saveName() async {
    if (!_nameForm.currentState!.validate()) return;
    await _run(() async {
      await widget.controller.saveRegistrationName(_name.text);
      if (mounted) {
        setState(() {
          _editName = false;
          _info = 'Dein Name zur Zuordnung ist gespeichert.';
        });
      }
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = identityError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _enablePush() => _run(() async {
    final message = await widget.devices!.enablePush();
    if (!mounted) return;
    setState(() {
      if (widget.controller.preferences['pushEnabled'] != true) {
        _info = message;
      }
    });
  });

  /// Offered until push is on; afterwards it confirms that the approval will
  /// arrive as a notification.
  Widget _pushRow() {
    final on = widget.controller.preferences['pushEnabled'] == true;
    return SheetRow(
      icon: on ? Icons.notifications_active_outlined : Icons.notifications_none,
      iconColor: on ? StageTheme.green : null,
      title: on ? 'Benachrichtigungen sind an' : 'Bei Freigabe benachrichtigen',
      subtitle: on
          ? 'Du bekommst eine Nachricht, sobald dein Zugang freigegeben ist, '
                'und danach Erinnerungen zu deinen Terminen.'
          : 'Dann erfährst du sofort, wenn dein Zugang freigegeben ist, und '
                'bekommst danach Erinnerungen zu deinen Terminen.',
      below: on
          ? null
          : OutlinedButton(
              onPressed: _busy ? null : _enablePush,
              child: const Text('Benachrichtigungen aktivieren'),
            ),
    );
  }

  /// Checks the e-mail confirmation and approval again and says when.
  Future<void> _check({bool confirmed = false}) => _run(() async {
    await widget.controller.refreshIdentityAccess();
    if (!mounted) return;
    final user = widget.controller.user;
    setState(() {
      _checkedAt = widget.controller.now;
      if (confirmed && user != null && !user.identityReady) {
        _info =
            'Die Bestätigung ist noch nicht angekommen. Bitte öffne den Link '
            'in der E-Mail und versuche es dann noch einmal.';
      }
    });
  });

  _Step _step(AppUser user) => ['suspended', 'rejected'].contains(user.status)
      ? _Step.blocked
      : user.needsRegistrationName
      ? _Step.name
      : !user.identityReady
      ? _Step.verify
      : _Step.waiting;

  String _time(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  Widget _nameField() => Form(
    key: _nameForm,
    child: TextFormField(
      controller: _name,
      enabled: !_busy,
      maxLength: 120,
      autofillHints: const [AutofillHints.name],
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.done,
      decoration: const InputDecoration(
        labelText: 'Name zur Zuordnung',
        hintText: 'Vor- und Nachname',
        helperText:
            'Nur zur Zuordnung deines Kontos zur richtigen Person im Ensemble.',
        helperMaxLines: 5,
        counterText: '',
      ),
      validator: (value) => value?.trim().isNotEmpty == true
          ? null
          : 'Bitte deinen Namen eingeben.',
      onFieldSubmitted: (_) {
        if (!_busy) _saveName();
      },
    ),
  );

  /// The main action of each step, plus its secondary actions.
  List<Widget> _actions(_Step step, AppController c) => switch (step) {
    _Step.name => [
      _nameField(),
      const SizedBox(height: StageSpace.m),
      FilledButton(
        onPressed: _busy ? null : _saveName,
        child: const Text('Namen speichern'),
      ),
    ],
    _Step.verify => [
      FilledButton.icon(
        onPressed: _busy ? null : () => _check(confirmed: true),
        icon: const Icon(Icons.mark_email_read_outlined),
        label: const Text('Ich habe bestätigt – prüfen'),
      ),
      const SizedBox(height: StageSpace.s),
      TextButton(
        onPressed: _busy
            ? null
            : () => _run(() async {
                await c.identity!.verifyEmail();
                if (mounted) {
                  setState(
                    () => _info =
                        'Die Bestätigungs-E-Mail wurde erneut angefordert.',
                  );
                }
              }),
        child: const Text('E-Mail erneut senden'),
      ),
    ],
    _Step.waiting => [
      FilledButton.icon(
        onPressed: _busy ? null : _check,
        icon: const Icon(Icons.refresh),
        label: const Text('Status aktualisieren'),
      ),
      if (_checkedAt != null)
        Padding(
          padding: const EdgeInsets.only(top: StageSpace.s),
          child: Text(
            'Noch nicht freigegeben · zuletzt geprüft ${_time(_checkedAt!)} Uhr',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      const SizedBox(height: StageSpace.s),
      if (_editName) ...[
        _nameField(),
        const SizedBox(height: StageSpace.m),
        OutlinedButton(
          onPressed: _busy ? null : _saveName,
          child: const Text('Namen speichern'),
        ),
      ] else
        TextButton(
          onPressed: _busy ? null : () => setState(() => _editName = true),
          child: const Text('Namen zur Zuordnung ändern'),
        ),
    ],
    _Step.blocked => [
      OutlinedButton.icon(
        onPressed: _busy ? null : _check,
        icon: const Icon(Icons.refresh),
        label: const Text('Status aktualisieren'),
      ),
    ],
  };

  @override
  Widget build(BuildContext context) {
    final c = widget.controller, user = widget.controller.user!;
    final scheme = Theme.of(context).colorScheme;
    final step = _step(user);
    final title = switch (step) {
      _Step.blocked =>
        user.status == 'suspended' ? 'Zugang gesperrt' : 'Anfrage abgelehnt',
      _Step.name => 'Namen angeben',
      _Step.verify => 'E-Mail bestätigen',
      _Step.waiting => 'Freigabe ausstehend',
    };
    final message = switch (step) {
      _Step.blocked when user.status == 'suspended' =>
        'Die Theaterleitung hat deinen Zugang gesperrt. Wenn das ein '
            'Versehen ist, sprich sie bitte direkt an.',
      _Step.blocked =>
        'Die Theaterleitung hat deine Anfrage nicht freigegeben. Wenn du zum '
            'Ensemble gehörst, sprich sie bitte direkt an – sie kann deine '
            'Anfrage erneut prüfen.',
      _Step.name =>
        'Bitte gib deinen Namen an, damit die Theaterleitung dein Konto der richtigen Person im Ensemble zuordnen kann.',
      _Step.verify =>
        'Öffne den Link in deiner E-Mail und kehre zur App zurück. Die Bestätigung wird automatisch geprüft. Danach kann die Theaterleitung deinen Zugang freigeben.',
      _Step.waiting =>
        'Dein Konto ist erstellt. Die Theaterleitung ordnet dich einer Person zu und gibt deinen Zugang frei.',
    };
    return AuthScaffold(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: IconBlock(
              switch (step) {
                _Step.blocked => Icons.lock_outline,
                _Step.name => Icons.badge_outlined,
                _Step.verify => Icons.mark_email_unread_outlined,
                _Step.waiting => Icons.schedule,
              },
              color: step == _Step.blocked ? scheme.error : null,
              size: 56,
            ),
          ),
          const SizedBox(height: StageSpace.l),
          AuthTitle(title, message),
          if (widget.notice case final notice?)
            Padding(
              padding: const EdgeInsets.only(top: StageSpace.l),
              child: notice,
            ),
          const SizedBox(height: StageSpace.xl),
          RowSheet(
            color: scheme.surface,
            children: [
              SheetRow(
                icon: Icons.person_outline,
                strong: true,
                title: user.needsRegistrationName ? 'Dein Konto' : user.name,
                subtitle: [
                  if (!user.needsRegistrationName && user.status == 'pending')
                    'Name zur Zuordnung',
                  user.email,
                ].join('\n'),
                below: Align(
                  alignment: Alignment.centerLeft,
                  child: StatePill(
                    user.emailVerified
                        ? 'E-Mail bestätigt'
                        : step == _Step.verify
                        ? 'Bestätigung ausstehend'
                        : 'Konto erstellt',
                    icon: user.emailVerified ? Icons.check : Icons.schedule,
                    color: user.emailVerified
                        ? StageTheme.green
                        : scheme.tertiary,
                  ),
                ),
              ),
              if (widget.devices != null &&
                  Brand.pushEnabled &&
                  !c.isDemo &&
                  user.status == 'pending')
                _pushRow(),
            ],
          ),
          if (_error case final error?) AuthNotice(error),
          if (_info case final info?) AuthNotice(info, error: false),
          const SizedBox(height: StageSpace.xl),
          ..._actions(step, c),
          const SizedBox(height: StageSpace.m),
          TextButton(
            onPressed: _busy ? null : () => _run(c.logout),
            child: const Text('Abmelden'),
          ),
          const PrivacyLinks(),
        ],
      ),
    );
  }
}

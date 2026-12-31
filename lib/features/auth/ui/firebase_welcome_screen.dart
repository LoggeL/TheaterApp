import 'package:flutter/material.dart';

import '../../../app/platform/pwa_install_card.dart';
import '../../../core/app_controller.dart';
import '../../../core/identity.dart';
import '../../../data/api_client.dart';
import '../../../shared/feedback.dart';
import '../../../shared/widgets.dart';
import 'auth_scaffold.dart';
import 'bot_trap.dart';
import 'sign_in_providers.dart';

class FirebaseWelcomeScreen extends StatefulWidget {
  const FirebaseWelcomeScreen({
    super.key,
    required this.controller,
    this.notice,
  });
  final AppController controller;

  /// What the sign-in is for, when it is not for the app itself.
  final Widget? notice;
  @override
  State<FirebaseWelcomeScreen> createState() => _FirebaseWelcomeScreenState();
}

class _FirebaseWelcomeScreenState extends State<FirebaseWelcomeScreen>
    with WidgetsBindingObserver {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(),
      _email = TextEditingController(),
      _password = TextEditingController();
  // Times the form from its first showing, also across the mode switch.
  late final _trap = BotTrap(() => widget.controller.now);
  bool _register = false, _hidden = true, _busy = false;
  bool _passkeysAvailable = false,
      _passkeyCheckFailed = false,
      _checkingPasskeys = false;
  String _lastProvider = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lastEmail = widget.controller.lastSignInEmail;
    if (lastEmail.isNotEmpty) _email.text = lastEmail;
    _lastProvider = widget.controller.lastSignInProvider;
    _checkPasskeys();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !_passkeysAvailable &&
        _passkeyCheckFailed) {
      _checkPasskeys();
    }
  }

  Future<void> _checkPasskeys() async {
    if (_checkingPasskeys) return;
    setState(() => _checkingPasskeys = true);
    final available = await widget.controller.checkPasskeysAvailable();
    if (!mounted) return;
    setState(() {
      _checkingPasskeys = false;
      _passkeysAvailable = available == true;
      _passkeyCheckFailed = available == null;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _trap.dispose();
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() operation) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await operation();
    } catch (e) {
      if (mounted && !(e is ApiException && e.code == 'passkey_cancelled')) {
        setState(() => _error = identityError(e));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    final trap = _trap.report();
    await _run(
      () => _register
          ? widget.controller.register(
              _name.text,
              _email.text,
              _password.text,
              trap: trap,
            )
          : widget.controller.login(
              email: _email.text,
              password: _password.text,
              baseUrl: widget.controller.apiBaseUrl,
              trap: trap,
            ),
    );
  }

  Future<void> _reset() async {
    final email = await showDialog<String>(
      context: context,
      builder: (_) => _ResetPasswordDialog(email: _email.text.trim()),
    );
    if (email == null || !mounted) return;
    _email.text = email;
    await _run(() async {
      await widget.controller.identity!.initialize();
      await widget.controller.identity!.resetPassword(email);
      if (mounted) {
        showDone(
          context,
          'Falls es ein Konto mit $email gibt, kommt gleich eine E-Mail zum '
          'Zurücksetzen.',
        );
      }
    });
  }

  Widget _provider(String provider) => Padding(
    padding: const EdgeInsets.only(bottom: StageSpace.m),
    child: OutlinedButton.icon(
      onPressed: _busy
          ? null
          : () => _run(() => widget.controller.loginWithProvider(provider)),
      icon: Icon(
        providerIcon(provider),
        size: provider == 'google.com' ? 30 : 24,
      ),
      label: Text('Mit ${providerNames[provider] ?? provider} fortfahren'),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(double.infinity, 54),
      ),
    ),
  );

  Future<void> _otherProviders(List<String> others) =>
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (sheet) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              StageSpace.l,
              0,
              StageSpace.l,
              StageSpace.l,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionHead('Weitere Anmeldearten', top: 0),
                RowSheet(
                  children: [
                    for (final p in others)
                      SheetRow(
                        icon: providerIcon(p),
                        title: providerNames[p]!,
                        onTap: () {
                          Navigator.pop(sheet);
                          _run(() => widget.controller.loginWithProvider(p));
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final providers = FirebaseConfiguration.providers
        .split(',')
        .where(providerNames.containsKey)
        .toList();
    final others = providers
        .where((p) => !['password', 'google.com', 'apple.com'].contains(p))
        .toList();
    return AuthScaffold(
      child: AutofillGroup(
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AuthTitle(
                _register ? 'Konto erstellen' : 'Willkommen zurück',
                _register
                    ? 'Dein Zugang zum Kolpingtheater Ramsen.'
                    : 'Melde dich an. Dein Ensemble wartet auf dich.',
              ),
              if (widget.notice case final notice?)
                Padding(
                  padding: const EdgeInsets.only(top: StageSpace.l),
                  child: notice,
                ),
              if (!_register &&
                  _lastProvider.isNotEmpty &&
                  providerNames.containsKey(_lastProvider))
                Padding(
                  padding: const EdgeInsets.only(top: StageSpace.s),
                  child: Row(
                    key: const ValueKey('last-sign-in-hint'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        providerIcon(_lastProvider),
                        size: 18,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: StageSpace.s),
                      Expanded(
                        child: Text(
                          'Zuletzt angemeldet mit ${providerNames[_lastProvider]}',
                          style: StageText.chip.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: StageSpace.xl),
              if (!_register && _passkeysAvailable)
                Padding(
                  padding: const EdgeInsets.only(bottom: StageSpace.m),
                  child: FilledButton.tonalIcon(
                    onPressed: _busy
                        ? null
                        : () => _run(widget.controller.loginWithPasskey),
                    icon: const Icon(Icons.key_outlined),
                    label: const Text('Mit Passkey anmelden'),
                  ),
                )
              else if (!_register && _passkeyCheckFailed)
                Padding(
                  padding: const EdgeInsets.only(bottom: StageSpace.m),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const ValueKey('retry-passkey-check'),
                      onPressed: _busy || _checkingPasskeys
                          ? null
                          : _checkPasskeys,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: Text(
                        _checkingPasskeys
                            ? 'Passkey-Anmeldung wird geprüft …'
                            : 'Passkey-Anmeldung erneut prüfen',
                      ),
                    ),
                  ),
                ),
              if (providers.contains('google.com')) _provider('google.com'),
              if (providers.contains('apple.com')) _provider('apple.com'),
              if (others.isNotEmpty)
                TextButton(
                  onPressed: _busy ? null : () => _otherProviders(others),
                  child: const Text('Weitere Anmeldearten'),
                ),
              if (providers.any((p) => p != 'password') ||
                  (!_register && (_passkeysAvailable || _passkeyCheckFailed)))
                const _OrByEmail(),
              if (_register) ...[
                TextFormField(
                  controller: _name,
                  maxLength: 120,
                  autofillHints: const [AutofillHints.name],
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Name zur Zuordnung',
                    prefixIcon: Icon(Icons.person_outline),
                    hintText: 'Vor- und Nachname',
                    helperText:
                        'Nur zur Zuordnung deines Kontos zur richtigen Person im Ensemble.',
                    helperMaxLines: 5,
                    counterText: '',
                  ),
                  validator: (s) => s?.trim().isNotEmpty == true
                      ? null
                      : 'Bitte deinen Namen eingeben.',
                ),
                const SizedBox(height: StageSpace.l),
              ],
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [
                  AutofillHints.username,
                  AutofillHints.email,
                ],
                autocorrect: false,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'E-Mail',
                  prefixIcon: Icon(Icons.mail_outline),
                ),
                validator: (s) => s != null && s.contains('@')
                    ? null
                    : 'Bitte eine gültige E-Mail-Adresse eingeben.',
              ),
              const SizedBox(height: StageSpace.l),
              TextFormField(
                controller: _password,
                obscureText: _hidden,
                textInputAction: TextInputAction.done,
                autofillHints: [
                  _register
                      ? AutofillHints.newPassword
                      : AutofillHints.password,
                ],
                decoration: InputDecoration(
                  labelText: 'Passwort',
                  prefixIcon: const Icon(Icons.lock_outline),
                  helperText: _register ? 'Mindestens 12 Zeichen' : null,
                  suffixIcon: IconButton(
                    tooltip: _hidden
                        ? 'Passwort anzeigen'
                        : 'Passwort verbergen',
                    onPressed: () => setState(() => _hidden = !_hidden),
                    icon: Icon(
                      _hidden
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
                onFieldSubmitted: (_) => _submit(),
                validator: (s) => s == null || s.isEmpty
                    ? 'Bitte dein Passwort eingeben.'
                    : _register && s.length < 12
                    ? 'Bitte mindestens 12 Zeichen verwenden.'
                    : null,
              ),
              BotTrapField(_trap),
              if (!_register)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _busy ? null : _reset,
                    child: const Text('Passwort vergessen?'),
                  ),
                ),
              if (_error != null || widget.controller.error != null)
                AuthNotice(_error ?? widget.controller.error!),
              const SizedBox(height: StageSpace.l),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: BusyLabel(
                  _register ? 'Konto erstellen' : 'Anmelden',
                  busy: _busy,
                ),
              ),
              if (_register)
                Padding(
                  padding: const EdgeInsets.only(top: StageSpace.m),
                  child: Text(
                    'Die Theaterleitung gibt dein Konto anschließend frei.',
                    textAlign: TextAlign.center,
                    style: StageText.note.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              const SizedBox(height: StageSpace.l),
              TextButton(
                onPressed: _busy
                    ? null
                    : () {
                        setState(() {
                          _register = !_register;
                          _error = null;
                          widget.controller.clearError();
                        });
                        if (!_register &&
                            !_passkeysAvailable &&
                            _passkeyCheckFailed) {
                          _checkPasskeys();
                        }
                      },
                child: Text(
                  _register
                      ? 'Schon registriert? Anmelden'
                      : 'Noch kein Konto? Registrieren',
                ),
              ),
              const PrivacyLinks(),
              const PwaInstallCard(),
            ],
          ),
        ),
      ),
    );
  }
}

/// The line between the buttons of the providers and the form.
class _OrByEmail extends StatelessWidget {
  const _OrByEmail();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: StageSpace.l),
    child: LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          const Expanded(child: Divider()),
          // Very large text wraps, so that some line is left on both sides.
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth * .8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: StageSpace.m),
              child: Text(
                'oder per E-Mail',
                textAlign: TextAlign.center,
                style: StageText.note.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          const Expanded(child: Divider()),
        ],
      ),
    ),
  );
}

/// Asks for the address to send the reset link to; owns its controller.
/// Pops the trimmed address or null.
class _ResetPasswordDialog extends StatefulWidget {
  const _ResetPasswordDialog({required this.email});
  final String email;
  @override
  State<_ResetPasswordDialog> createState() => _ResetPasswordDialogState();
}

class _ResetPasswordDialogState extends State<_ResetPasswordDialog> {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.email);

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  void _submit() {
    if (_form.currentState!.validate()) {
      Navigator.pop(context, _email.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    icon: const Icon(Icons.lock_reset_outlined, size: 32),
    title: const Text('Passwort zurücksetzen'),
    content: Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Wir schicken dir einen Link, mit dem du ein neues Passwort '
            'festlegen kannst.',
          ),
          const SizedBox(height: StageSpace.l),
          TextFormField(
            controller: _email,
            autofocus: widget.email.isEmpty,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            autocorrect: false,
            textInputAction: TextInputAction.send,
            decoration: const InputDecoration(
              labelText: 'E-Mail',
              prefixIcon: Icon(Icons.mail_outline),
            ),
            validator: (s) => s != null && s.contains('@')
                ? null
                : 'Bitte eine gültige E-Mail-Adresse eingeben.',
            onFieldSubmitted: (_) => _submit(),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Link senden')),
    ],
  );
}

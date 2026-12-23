import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../core/identity.dart';
import '../../../shared/feedback.dart';
import '../../../shared/layout/breakpoints.dart';
import '../../../shared/layout/content_width.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import 'auth_scaffold.dart';
import 'sign_in_providers.dart';
import 'passkeys_screen.dart';

class AccountProvidersScreen extends StatefulWidget {
  const AccountProvidersScreen({super.key, required this.controller});
  final AppController controller;
  @override
  State<AccountProvidersScreen> createState() => _AccountProvidersScreenState();
}

class _AccountProvidersScreenState extends State<AccountProvidersScreen> {
  bool _busy = false;
  String? _error;
  int? _passkeyCount;

  @override
  void initState() {
    super.initState();
    _loadPasskeyCount();
  }

  Future<void> _loadPasskeyCount() async {
    if (widget.controller.identity is! PasskeyIdentity ||
        widget.controller.isDemo ||
        !widget.controller.hasAccess) {
      return;
    }
    try {
      final keys = await widget.controller.listPasskeys();
      if (mounted) setState(() => _passkeyCount = keys.length);
    } catch (_) {
      // Keep default description when offline or unsupported.
    }
  }

  String get _passkeysSubtitle => switch (_passkeyCount) {
    null => 'Mit Fingerabdruck, Gesicht oder Gerätesperre anmelden',
    0 => 'Noch kein Passkey eingerichtet',
    1 => '1 Passkey eingerichtet',
    final count => '$count Passkeys eingerichtet',
  };

  Future<void> _openPasskeys() async {
    await openPage<void>(
      context,
      PasskeysScreen(controller: widget.controller),
    );
    if (mounted) await _loadPasskeyCount();
  }

  /// Runs [action], reloads the identity and confirms with [done].
  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      await widget.controller.identity!.reload();
      if (mounted) showDone(context, done);
    } catch (e) {
      if (mounted) setState(() => _error = identityError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _name(String provider) => providerNames[provider] ?? provider;

  Future<void> _unlink(String provider) async {
    final identity = widget.controller.identity!;
    final remaining = identity.linkedProviders
        .where((p) => p != provider)
        .map(_name)
        .toList();
    final confirmed = await confirmDestructive(
      context,
      title: '${_name(provider)} entfernen?',
      message: remaining.isEmpty
          ? 'Danach kannst du dich nicht mehr mit ${_name(provider)} anmelden.'
          : 'Du meldest dich danach nur noch mit ${remaining.join(' oder ')} an.',
      confirmLabel: 'Entfernen',
    );
    if (!confirmed || !mounted) return;
    await _run(
      () => identity.unlink(provider),
      '${_name(provider)} wurde entfernt.',
    );
  }

  Future<void> _addPassword() async {
    final chosen = await showDialog<String>(
      context: context,
      builder: (_) => const _AddPasswordDialog(),
    );
    if (chosen == null || !mounted) return;
    await _run(
      () => widget.controller.identity!.addPassword(chosen),
      'Passwort ergänzt. Du kannst dich jetzt auch mit E-Mail und Passwort anmelden.',
    );
  }

  Widget? _action(IdentityService identity, String provider) {
    final linked = identity.linkedProviders.contains(provider);
    final (label, action) = switch (provider) {
      'password' when linked => (null, null),
      'password' => ('Ergänzen', _addPassword),
      _ when linked => ('Entfernen', () => _unlink(provider)),
      _ => (
        'Verbinden',
        () => _run(
          () => identity.social(provider, link: true),
          '${_name(provider)} ist jetzt verknüpft.',
        ),
      ),
    };
    return label == null
        ? null
        : TextButton(onPressed: _busy ? null : action, child: Text(label));
  }

  @override
  Widget build(BuildContext context) {
    final identity = widget.controller.identity!;
    return Scaffold(
      appBar: AppBar(title: const Text('Anmeldearten')),
      body: ContentWidth(
        maxWidth: Breakpoints.readablePage,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            StageSpace.page(context),
            StageSpace.s,
            StageSpace.page(context),
            StageSpace.xl,
          ),
          children: [
            WholeText(
              widget.controller.user!.email,
              style: StageText.row.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: StageSpace.l),
            RowSheet(
              children: [
                if (identity is PasskeyIdentity)
                  SheetRow(
                    icon: Icons.key_outlined,
                    title: 'Passkeys',
                    subtitle: _passkeysSubtitle,
                    onTap: _busy ? null : _openPasskeys,
                  ),
                for (final p in FirebaseConfiguration.providers.split(','))
                  SheetRow(
                    icon: providerIcon(p),
                    title: _name(p),
                    subtitle: identity.linkedProviders.contains(p)
                        ? 'Verknüpft'
                        : 'Noch nicht verknüpft',
                    stackTrailing: true,
                    trailing: _action(identity, p),
                  ),
              ],
            ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(top: StageSpace.l),
                child: LinearProgressIndicator(),
              ),
            if (_error case final error?) AuthNotice(error),
          ],
        ),
      ),
    );
  }
}

/// Asks for a new password twice; owns its controllers so the closing
/// animation never sees disposed ones. Pops the password or null.
class _AddPasswordDialog extends StatefulWidget {
  const _AddPasswordDialog();
  @override
  State<_AddPasswordDialog> createState() => _AddPasswordDialogState();
}

class _AddPasswordDialogState extends State<_AddPasswordDialog> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController(), _repeat = TextEditingController();
  final _repeatFocus = FocusNode();
  bool _hidden = true;

  @override
  void dispose() {
    _password.dispose();
    _repeat.dispose();
    _repeatFocus.dispose();
    super.dispose();
  }

  void _submit() {
    if (_form.currentState!.validate()) Navigator.pop(context, _password.text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Passwort ergänzen'),
    content: AutofillGroup(
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _password,
              obscureText: _hidden,
              autofocus: true,
              autofillHints: const [AutofillHints.newPassword],
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: 'Neues Passwort',
                helperText: 'Mindestens 12 Zeichen',
                suffixIcon: IconButton(
                  tooltip: _hidden ? 'Passwort anzeigen' : 'Passwort verbergen',
                  onPressed: () => setState(() => _hidden = !_hidden),
                  icon: Icon(
                    _hidden
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
              validator: (v) =>
                  (v ?? '').length < 12 ? 'Mindestens 12 Zeichen.' : null,
              onFieldSubmitted: (_) => _repeatFocus.requestFocus(),
            ),
            const SizedBox(height: StageSpace.l),
            TextFormField(
              controller: _repeat,
              focusNode: _repeatFocus,
              obscureText: _hidden,
              autofillHints: const [AutofillHints.newPassword],
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: 'Passwort wiederholen',
              ),
              validator: (v) => v != _password.text
                  ? 'Die Passwörter stimmen nicht überein.'
                  : null,
              onFieldSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Speichern')),
    ],
  );
}

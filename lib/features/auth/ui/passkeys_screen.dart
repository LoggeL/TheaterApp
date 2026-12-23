import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/app_controller.dart';
import '../../../core/identity.dart';
import '../../../data/api_client.dart';
import '../../../shared/feedback.dart';
import '../../../shared/layout/breakpoints.dart';
import '../../../shared/layout/content_width.dart';
import '../../../shared/widgets.dart';
import 'auth_scaffold.dart';
import 'sign_in_providers.dart';

class PasskeysScreen extends StatefulWidget {
  const PasskeysScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<PasskeysScreen> createState() => _PasskeysScreenState();
}

class _PasskeysScreenState extends State<PasskeysScreen> {
  List<Map<String, dynamic>> _keys = [];
  bool _loading = true, _busy = false, _available = false;
  String? _error, _pendingName;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final keys = await widget.controller.listPasskeys();
      final available = await widget.controller.passkeysAvailable();
      if (mounted) {
        setState(() {
          _keys = keys;
          _available = available;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = identityError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<bool> _confirmIdentity() async =>
      await showDialog<bool>(
        context: context,
        builder: (_) => _ConfirmIdentityDialog(controller: widget.controller),
      ) ==
      true;

  bool _needsRecentLogin(Object error) =>
      error is ApiException && error.code == 'recent_login_required';

  Future<void> _run(
    Future<List<Map<String, dynamic>>> Function() action,
    String done, {
    VoidCallback? onSuccess,
  }) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      List<Map<String, dynamic>> keys;
      try {
        keys = await action();
      } catch (e) {
        if (!_needsRecentLogin(e) || !mounted) rethrow;
        setState(() => _busy = false);
        if (!await _confirmIdentity() || !mounted) return;
        setState(() {
          _busy = true;
          _error = null;
        });
        keys = await action();
      }
      if (mounted) {
        onSuccess?.call();
        setState(() => _keys = keys);
        showDone(context, done);
      }
    } catch (e) {
      if (mounted && !(e is ApiException && e.code == 'passkey_cancelled')) {
        setState(() => _error = identityError(e));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _PasskeyNameDialog(initialName: _pendingName),
    );
    if (name == null || !mounted) return;
    _pendingName = name;
    await _run(
      () => widget.controller.addPasskey(name),
      'Passkey hinzugefügt. Du kannst dich jetzt damit anmelden.',
      onSuccess: () => _pendingName = null,
    );
  }

  Future<void> _remove(Map<String, dynamic> key) async {
    final confirmed = await confirmDestructive(
      context,
      title: '${key['name']} entfernen?',
      message:
          'Dieser Passkey kann sich danach nicht mehr anmelden. Bestehende Anmeldungen mit ihm enden. Den Eintrag in deinem Passwortmanager kannst du anschließend dort löschen.',
      confirmLabel: 'Entfernen',
    );
    if (!confirmed || !mounted) return;
    await _run(
      () => widget.controller.removePasskey(key['id'] as String),
      'Passkey entfernt.',
    );
  }

  String _date(Object? value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    return date == null ? '' : DateFormat('dd.MM.yyyy').format(date.toLocal());
  }

  String _subtitle(Map<String, dynamic> key) {
    final dateLine = key['lastUsedAt'] == null
        ? 'Hinzugefügt am ${_date(key['createdAt'])}'
        : 'Zuletzt verwendet am ${_date(key['lastUsedAt'])}';
    final backedUp = key['backedUp'];
    if (backedUp is! bool) return dateLine;
    return '$dateLine · ${backedUp ? 'Synchronisiert' : 'Gerätegebunden'}';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Passkeys')),
    body: ContentWidth(
      maxWidth: Breakpoints.readableWidth,
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          StageSpace.page(context),
          StageSpace.s,
          StageSpace.page(context),
          StageSpace.xl,
        ),
        children: [
          const Text(
            'Mit einem Passkey bestätigst du die Anmeldung per Fingerabdruck, Gesichtserkennung oder Gerätesperre. Dein Passwort bleibt als weitere Anmeldeart erhalten, falls du eines eingerichtet hast.',
          ),
          const SizedBox(height: StageSpace.m),
          Text(
            'Verlierst du den Zugriff auf deinen Passkey, nutze eine andere verknüpfte Anmeldeart. Über "Passwort vergessen" kannst du ein bestehendes Passwort zurücksetzen.',
            style: StageText.note.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: StageSpace.xl),
          if (_loading || _busy)
            const Padding(
              padding: EdgeInsets.only(bottom: StageSpace.m),
              child: LinearProgressIndicator(),
            ),
          if (!_loading && _error == null && _keys.isEmpty)
            const Text('Du hast noch keinen Passkey hinterlegt.'),
          RowSheet(
            children: [
              for (final key in _keys)
                SheetRow(
                  icon: Icons.key_outlined,
                  title: key['name'] as String,
                  subtitle: _subtitle(key),
                  trailing: IconButton(
                    tooltip: '${key['name']} entfernen',
                    onPressed: _busy ? null : () => _remove(key),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ),
            ],
          ),
          if (!_loading && !_available && _error == null)
            const Padding(
              padding: EdgeInsets.only(top: StageSpace.l),
              child: Text(
                'Auf diesem Gerät oder dieser App-Adresse lassen sich derzeit keine Passkeys erstellen. Deine hinterlegten Passkeys kannst du hier weiterhin verwalten.',
              ),
            ),
          if (_error case final error?) AuthNotice(error),
          if (_error != null)
            TextButton(
              onPressed: _busy ? null : _load,
              child: const Text('Erneut laden'),
            ),
          if (!_loading && _available && _keys.length < 10) ...[
            const SizedBox(height: StageSpace.l),
            FilledButton.icon(
              onPressed: _busy ? null : _add,
              icon: const Icon(Icons.add),
              label: const Text('Passkey hinzufügen'),
            ),
          ],
        ],
      ),
    ),
  );
}

class _PasskeyNameDialog extends StatefulWidget {
  const _PasskeyNameDialog({this.initialName});
  final String? initialName;
  @override
  State<_PasskeyNameDialog> createState() => _PasskeyNameDialogState();
}

class _PasskeyNameDialogState extends State<_PasskeyNameDialog> {
  late final _name = TextEditingController(
    text: widget.initialName ?? 'Mein Passkey',
  );
  final _form = GlobalKey<FormState>();
  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    if (_form.currentState!.validate()) {
      Navigator.pop(context, _name.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Passkey benennen'),
    content: Form(
      key: _form,
      child: TextFormField(
        controller: _name,
        autofocus: true,
        maxLength: 60,
        decoration: const InputDecoration(
          labelText: 'Name',
          helperText: 'Zum Beispiel "iPhone" oder "Passwortmanager".',
          helperMaxLines: 3,
        ),
        validator: (value) => value?.trim().isNotEmpty == true
            ? null
            : 'Bitte einen Namen eingeben.',
        onFieldSubmitted: (_) => _submit(),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Weiter')),
    ],
  );
}

class _ConfirmIdentityDialog extends StatefulWidget {
  const _ConfirmIdentityDialog({required this.controller});
  final AppController controller;
  @override
  State<_ConfirmIdentityDialog> createState() => _ConfirmIdentityDialogState();
}

class _ConfirmIdentityDialogState extends State<_ConfirmIdentityDialog> {
  final _password = TextEditingController();
  bool _busy = false, _hidden = true;
  String? _error;
  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _confirm({String? provider}) async {
    if (_busy) return;
    if (provider == null && _password.text.isEmpty) {
      setState(() => _error = 'Bitte dein aktuelles Passwort eingeben.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.controller.confirmPasskeyManagement(
        password: provider == null ? _password.text : null,
        provider: provider,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = identityError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final providers = widget.controller.identity!.linkedProviders;
    return AlertDialog(
      scrollable: true,
      title: const Text('Anmeldung bestätigen'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Bestätige dein Konto, bevor du seine Passkeys änderst.'),
          const SizedBox(height: StageSpace.l),
          if (providers.contains('password')) ...[
            TextField(
              controller: _password,
              obscureText: _hidden,
              enabled: !_busy,
              autofillHints: const [AutofillHints.password],
              decoration: InputDecoration(
                labelText: 'Aktuelles Passwort',
                suffixIcon: IconButton(
                  tooltip: _hidden ? 'Passwort anzeigen' : 'Passwort verbergen',
                  onPressed: _busy
                      ? null
                      : () => setState(() => _hidden = !_hidden),
                  icon: Icon(
                    _hidden
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
              onSubmitted: (_) => _confirm(),
            ),
            const SizedBox(height: StageSpace.m),
            FilledButton(
              onPressed: _busy ? null : () => _confirm(),
              child: const Text('Bestätigen'),
            ),
          ],
          for (final p in providers.where(
            (p) => p != 'password' && providerNames.containsKey(p),
          ))
            Padding(
              padding: const EdgeInsets.only(top: StageSpace.m),
              child: OutlinedButton.icon(
                onPressed: _busy ? null : () => _confirm(provider: p),
                icon: Icon(providerIcon(p)),
                label: Text('Mit ${providerNames[p]} bestätigen'),
              ),
            ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.only(top: StageSpace.l),
              child: LinearProgressIndicator(),
            ),
          if (_error case final error?) AuthNotice(error),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
      ],
    );
  }
}

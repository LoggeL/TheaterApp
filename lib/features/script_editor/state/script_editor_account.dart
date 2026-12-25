part of '../../../core/app_controller.dart';

extension ScriptEditorAccount on AppController {
  /// The signed-in account's own access; null without one and in the demo.
  ScriptBackend? get scriptBackend {
    final account = _account;
    return account == null || _isDemo || _user == null
        ? null
        : _AccountBackend(this, account);
  }

  /// As far as [loadUnsentScripts] has looked it up.
  ValueListenable<UnsentScripts> get unsentScripts => _unsentScripts;

  /// Looks up what the signed-in account has written into scripts on this
  /// device without the server having it; from then on it stays up to date.
  Future<void> loadUnsentScripts() async {
    final account = _account;
    if (scriptBackend == null || account == null) return;
    await _write(() async {
      final space = _AccountBackend.unsentSpace(account);
      await _store.refresh();
      var found = const UnsentScripts();
      for (final key in await _store.keys(space)) {
        found = found.having(key, await _store.read(space, key));
      }
      if (_disposed || _account != account) return;
      _unsentScripts.value = found;
    });
  }

  /// What an author keeps to themselves by now does not stay here, either:
  /// nobody might open the editor again, which would notice. What the member
  /// wrote and did not send is kept.
  Future<void> _forgetClosedScripts(int generation) => _write(() async {
    final account = _account;
    if (account == null || !_current(generation)) return;
    final copies = {
      for (final play in _productions)
        if (play.scriptClosed) ...[
          'script_source:${play.id}',
          'script_log:${play.id}',
        ],
    };
    if (copies.isEmpty) return;
    for (final key in await _store.keys(account)) {
      if (copies.contains(key)) await _store.remove(account, key);
    }
  });

  /// Deletes text from a deleted script for good.
  Future<void> discardLostScript(String productionId) async {
    final backend = scriptBackend;
    for (final key in _unsentScripts.value.lostKeys(productionId)) {
      await backend?.remove(key, unsent: true);
    }
  }
}

class _AccountBackend implements ScriptBackend {
  _AccountBackend(this._controller, this._account);
  final AppController _controller;
  final String _account;

  @override
  bool get active =>
      !_controller._disposed &&
      _controller._account == _account &&
      _controller._user != null;

  @override
  Future<JsonMap> request(
    String path, {
    String method = 'GET',
    JsonMap? body,
  }) async {
    if (!active) throw AppController._accountChanged;
    return _controller.remote(path, method: method, body: body);
  }

  static String unsentSpace(String account) => '$account#unsent';
  String _space(bool unsent) => unsent ? unsentSpace(_account) : _account;

  @override
  Future<JsonMap?> read(String key, {bool unsent = false}) async {
    JsonMap? value;
    await _controller._write(() async {
      if (unsent) await _controller._store.refresh();
      value = await _controller._store.read(_space(unsent), key);
    });
    return value;
  }

  @override
  Future<void> write(String key, JsonMap value, {bool unsent = false}) =>
      _controller._write(() async {
        // Signing out has deleted the rest; it must not come back.
        if (unsent || _controller._account == _account) {
          await _controller._store.write(_space(unsent), key, value);
        }
        if (unsent) _note(key, value);
      });

  @override
  Future<void> remove(String key, {bool unsent = false}) =>
      _controller._write(() async {
        await _controller._store.remove(_space(unsent), key);
        if (unsent) _note(key, null);
      });

  void _note(String key, JsonMap? value) {
    if (!active) return;
    final unsent = _controller._unsentScripts;
    unsent.value = unsent.value.having(key, value);
  }

  @override
  Future<List<String>> unsentKeys() async {
    var keys = const <String>[];
    await _controller._write(() async {
      await _controller._store.refresh();
      keys = await _controller._store.keys(unsentSpace(_account));
    });
    return keys;
  }

  @override
  Future<void Function()?> claim(String key) => claimSession('$_account/$key');
}

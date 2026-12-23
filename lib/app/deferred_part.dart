import 'dart:async';

import 'package:flutter/material.dart';

/// A part of the app that is not needed for the start and loads on first
/// use: on the web from a file of its own (kept offline like the rest by
/// `web/theater-service-worker.js`), elsewhere it is there at once.
///
/// Mostly nothing of this shows. If it takes longer, a quiet dialog says so;
/// if it fails, the dialog offers to try again. Neither names the part.
class DeferredPart {
  DeferredPart(this._loadLibrary, {this.onReady});
  final Future<void> Function() _loadLibrary;

  /// Runs once, before the part is used for the first time.
  final VoidCallback? onReady;

  /// Until then a load stays silent.
  static const patience = Duration(milliseconds: 250);

  Future<void>? _loading;
  bool _ready = false, _waiting = false;

  bool get ready => _ready;

  /// Loads the part ahead of its use, without a word if that fails.
  void prepare() => load().ignore();

  /// Loads the part for work without a page.
  Future<void> load() => _loading ??= () async {
    try {
      await _loadLibrary();
      if (!_ready) onReady?.call();
      _ready = true;
    } catch (_) {
      // The next try asks again.
      _loading = null;
      rethrow;
    }
  }();

  /// Whether the part can be used now and [context] is still there. False
  /// also when the member stopped waiting or a tap before this one waits.
  Future<bool> ensure(BuildContext context) async {
    if (_ready) return true;
    if (_waiting) return false;
    _waiting = true;
    try {
      await load()
          .catchError((Object _) {})
          .timeout(patience, onTimeout: () {});
      if (!context.mounted) return false;
      if (_ready) return true;
      final loaded = await showDialog<bool>(
        context: context,
        builder: (_) => _LoadDialog(this),
      );
      return loaded == true && context.mounted;
    } finally {
      _waiting = false;
    }
  }
}

class _LoadDialog extends StatefulWidget {
  const _LoadDialog(this.part);
  final DeferredPart part;

  @override
  State<_LoadDialog> createState() => _LoadDialogState();
}

class _LoadDialogState extends State<_LoadDialog> {
  late bool _failed = widget.part._loading == null;

  @override
  void initState() {
    super.initState();
    if (!_failed) _wait();
  }

  Future<void> _wait() async {
    try {
      await widget.part.load();
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _retry() {
    setState(() => _failed = false);
    _wait();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    content: Semantics(
      liveRegion: true,
      child: _failed
          ? const Text(
              'Dieser Bereich konnte nicht geladen werden. Prüfe die '
              'Internetverbindung und versuche es erneut. Hilft das nicht, '
              'starte die App neu.',
            )
          : const Row(
              children: [
                SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 3),
                ),
                SizedBox(width: 16),
                Flexible(child: Text('Wird geladen …')),
              ],
            ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(_failed ? 'Schließen' : 'Abbrechen'),
      ),
      if (_failed)
        FilledButton(onPressed: _retry, child: const Text('Erneut versuchen')),
    ],
  );
}

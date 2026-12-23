import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/app_controller.dart';
import '../features/scripts/data/script_writing.dart';

/// Sends what was written into scripts and did not get out, without anybody
/// opening the play: once after the sign-in, when the connection is back and
/// when the app comes to the front. Whether anything waits is looked up on
/// this device; only then [send] loads the editor.
class ScriptDelivery {
  ScriptDelivery(
    this.controller, {
    required this.isStarting,
    required this.send,
  }) {
    _changes.addListener(check);
  }
  final AppController controller;

  /// While the app is still starting, nothing happens here.
  final bool Function() isStarting;

  /// False when something was left to a page that is open.
  final Future<bool> Function(AppController controller) send;

  late final _changes = Listenable.merge([
    controller,
    controller.firstSyncPending,
  ]);
  int? _session;

  /// Whether there is a reason to try, or to try again. A failed attempt is
  /// none.
  bool _due = true;
  bool _running = false, _disposed = false;

  /// One more attempt with the next sync.
  void again() => _due = true;

  void check() {
    final controller = this.controller;
    if (_disposed ||
        isStarting() ||
        controller.isDemo ||
        !controller.hasAccess ||
        controller.user!.mustChangePassword ||
        !controller.canEditScripts) {
      return;
    }
    if (_session != controller.sessionEpoch) {
      _session = controller.sessionEpoch;
      _due = true;
      unawaited(_lookUp());
      return;
    }
    if (controller.isOffline ||
        controller.unsentScripts.value.waiting.isEmpty) {
      _due = true;
      return;
    }
    if (!_due || _running || controller.firstSyncPending.value) return;
    _due = false;
    unawaited(_send());
  }

  Future<void> _lookUp() async {
    try {
      await controller.loadUnsentScripts();
    } catch (_) {
      return; // The next start looks again.
    }
    check();
  }

  Future<void> _send() async {
    final session = _session;
    _running = true;
    try {
      if (!await send(controller)) _due = true;
    } catch (_) {
      // Everything stays stored on this device.
    } finally {
      _running = false;
    }
    if (session != _session) check();
  }

  void dispose() {
    _disposed = true;
    _changes.removeListener(check);
  }
}

import 'package:flutter/foundation.dart';

import '../../../app/platform/oauth_page.dart';
import '../../../core/app_controller.dart';
import '../domain/oauth_request.dart';

/// The way of one [request] through the app: it waits here while somebody
/// signs in, registers or changes the account, until they decide.
class OAuthSignIn extends ChangeNotifier {
  OAuthSignIn({
    required this.controller,
    required this.request,
    required this.page,
    required this.onStay,
  });
  final AppController controller;
  final OAuthRequest request;
  final OAuthPage page;

  /// The member uses the app instead; the request is dropped.
  final VoidCallback onStay;

  /// The site as the server knows it; null until it has answered.
  OAuthQuestion? get question => _question;
  OAuthQuestion? _question;

  /// Why there is no [question], or why the last answer did not get through.
  Object? get error => _error;
  Object? _error;

  /// An answer is on its way; once it has arrived the browser leaves.
  bool get busy => _busy;
  bool _busy = false, _disposed = false;

  /// Asks the server who wants the sign-in, once somebody is signed in.
  Future<void> check() => _run(() async {
    _question ??= await controller.checkOAuth(request);
    return false;
  });

  /// Back to the site, signed in.
  Future<void> confirm() => _run(() async {
    page.leave(await controller.confirmOAuth(request));
    return true;
  });

  /// Back to the site without a sign-in.
  void refuse() {
    if (_question != null) page.leave(request.refusal);
  }

  void stay() {
    page.forget();
    onStay();
  }

  /// [action] returns whether the page is left: then it stays busy.
  Future<void> _run(Future<bool> Function() action) async {
    if (_busy) return;
    _busy = true;
    _error = null;
    _notify();
    var leaves = false;
    try {
      leaves = await action();
    } catch (error) {
      _error = error;
    }
    _busy = leaves;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

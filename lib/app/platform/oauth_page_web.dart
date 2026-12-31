import 'package:web/web.dart' as web;

import 'oauth_page.dart';

OAuthPage createOAuthPage() => const _WebOAuthPage();

class _WebOAuthPage extends OAuthPage {
  const _WebOAuthPage();

  @override
  String get path => web.window.location.pathname;
  @override
  String get query => web.window.location.search;

  @override
  void leave(String address) => web.window.location.replace(address);

  // Flutter keeps its own state in the entry.
  @override
  void forget() =>
      web.window.history.replaceState(web.window.history.state, '', '/');
}

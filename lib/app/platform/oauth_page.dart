import 'oauth_page_stub.dart'
    if (dart.library.js_interop) 'oauth_page_web.dart'
    as platform;

/// The browser page the app started in, for a sign-in at another site.
/// Everywhere but on the web there is none.
class OAuthPage {
  const OAuthPage();
  static OAuthPage create() => platform.createOAuthPage();

  /// Path and query of its address, exactly as the browser has them.
  String get path => '';
  String get query => '';

  /// Opens [address] in place of this page. The browser's way back still leads
  /// to the question, as Flutter keeps an entry of its own; it asks again, and
  /// the other site refuses an answer to a request it has already closed.
  void leave(String address) {}

  /// Stays in the app: loading the page again must not ask again.
  void forget() {}
}

/// A sign-in another site asked for by opening `/oauth/authorize` (see
/// docs/auth-and-approval.md, "Anmeldung für andere Seiten"). Only the
/// server knows which sites may ask and where they are; until it has
/// answered, nothing in here may be opened or shown as a fact.
class OAuthRequest {
  OAuthRequest._(this.fields);

  static const path = '/oauth/authorize';
  static const _names = [
    'response_type',
    'client_id',
    'redirect_uri',
    'scope',
    'state',
    'code_challenge',
    'code_challenge_method',
  ];

  /// Known before anyone has signed in and the server can be asked.
  static const _siteNames = {'theaterblatt': 'TheaterBlatt'};

  /// The request a page at [path] and [query] stands for; null for every
  /// other page of the app.
  ///
  /// Both as the browser has them: [Uri] would also take `/%6Fauth/authorize`
  /// for this page, which the service worker does not keep out of frames.
  static OAuthRequest? fromPage(String path, String query) {
    if (path != OAuthRequest.path) return null;
    Map<String, List<String>> given;
    try {
      given = Uri(
        query: query.startsWith('?') ? query.substring(1) : query,
      ).queryParametersAll;
    } on FormatException {
      given = const {};
    }
    return OAuthRequest._({
      // A repeated field is ambiguous and left out, so the server refuses.
      for (final name in _names)
        if (given[name] case [final value]) name: value,
    });
  }

  /// The fields as they came, for the server to check.
  final Map<String, String> fields;

  /// The name of the asking site, if it is one this version knows.
  String? get siteName => _siteNames[fields['client_id']];

  String get _site => '${fields['redirect_uri']}?';

  /// Whether [address] leads back to where the request came from.
  bool accepts(String address) => address.startsWith(_site);

  /// The way back without a sign-in. Only for a request the server knows.
  String get refusal =>
      '${_site}error=access_denied'
      '&state=${Uri.encodeComponent(fields['state'] ?? '')}';
}

/// What the server says about a request it knows.
class OAuthQuestion {
  const OAuthQuestion({
    required this.name,
    required this.host,
    required this.scopes,
  });

  /// Name and address of the asking site.
  final String name, host;

  /// What it gets: `profile` (name and picture), `runner` (the wardrobe of
  /// the stage runner) or `runner_sync` (ongoing access to figures only).
  final List<String> scopes;
}

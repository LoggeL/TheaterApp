part of '../../../core/app_controller.dart';

/// Signing in at another site with this account.
extension OAuthController on AppController {
  /// Asks the server about [request]; also for accounts still waiting, which
  /// [AppController.remote] keeps out. An unknown site or return address is
  /// an [ApiException] with the code `oauth_client`.
  Future<OAuthQuestion> checkOAuth(OAuthRequest request) async {
    final answer = await _oauth(
      'GET',
      Uri(path: OAuthRequest.path, queryParameters: request.fields).toString(),
    );
    final client = jsonMap(answer['client']);
    return OAuthQuestion(
      name: textValue(client['name']),
      host: textValue(client['host']),
      scopes: [for (final scope in jsonList(answer['scopes'])) '$scope'],
    );
  }

  /// The member said yes: the address that takes them back signed in.
  Future<String> confirmOAuth(OAuthRequest request) async {
    final answer = await _oauth('POST', OAuthRequest.path, request.fields);
    final address = textValue(answer['redirectUri']);
    if (!request.accepts(address)) {
      throw const ApiException(
        'Die Antwort des Servers passt nicht zu dieser Anmeldung. Bitte '
        'starte sie auf der anderen Seite noch einmal.',
        statusCode: 502,
      );
    }
    return address;
  }

  Future<JsonMap> _oauth(String method, String path, [JsonMap? body]) async {
    final generation = _generation;
    final JsonMap answer;
    try {
      answer = await _api.request(
        _apiBaseUrl,
        method,
        path,
        token: _token,
        body: body,
      );
    } on ApiException catch (error) {
      // An expired session signs out, like everywhere.
      if (error.isUnauthorized) await _expire(generation, error);
      rethrow;
    }
    if (!_current(generation)) {
      throw const ApiException('Das Konto hat sich geändert.', statusCode: 401);
    }
    return answer;
  }
}

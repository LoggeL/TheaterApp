import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:theater_app/app/platform/oauth_page.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/device_services.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/api_client.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/auth/auth.dart';
import 'package:theater_app/features/auth/ui/auth_scaffold.dart';
import 'package:theater_app/features/oauth/domain/oauth_request.dart';
import 'package:theater_app/features/oauth/state/oauth_sign_in.dart';
import 'package:theater_app/features/oauth/ui/oauth_consent_screen.dart';
import 'package:theater_app/features/oauth/ui/oauth_notices.dart';
import 'package:theater_app/main.dart';

import 'firebase_access_test.dart' show FakeIdentity;
import 'page_quality.dart';
import 'probentag_fixture.dart' show loadRoboto, setDevice, stageApp;

const _site = 'https://curtainfall.logge.top/';
const _state = 'a b+c&d=%?/ü';

Uri _address([Map<String, String?> changes = const {}]) => Uri(
  scheme: 'https',
  host: 'theater.example.invalid',
  path: '/oauth/authorize',
  queryParameters: {
    for (final MapEntry(:key, :value) in {
      'response_type': 'code',
      'client_id': 'theaterblatt',
      'redirect_uri': _site,
      'scope': 'profile runner',
      'state': _state,
      'code_challenge': 'c' * 43,
      'code_challenge_method': 'S256',
      ...changes,
    }.entries)
      key: ?value,
  },
);

OAuthRequest? _request(Uri address) =>
    OAuthRequest.fromPage(address.path, address.query);

class _Page extends OAuthPage {
  _Page([Uri? address]) : address = address ?? _address();
  final Uri address;
  @override
  String get path => address.path;
  @override
  String get query => '?${address.query}';
  final left = <String>[];
  int forgotten = 0;
  @override
  void leave(String address) => left.add(address);
  @override
  void forget() => forgotten++;
}

/// The part of the server a sign-in at another site needs.
class _Server {
  String status = 'approved', answer = '$_site?code=abc&state=x';
  bool offline = false;
  List<String> scopes = ['profile', 'runner'];
  ({int status, String error, String code})? refuses;
  final asked = <http.Request>[];
  final identity = FakeIdentity();

  late final controller = AppController(
    identity: identity,
    localStore: MemoryLocalStore(),
    credentialStore: MemoryCredentialStore(),
    apiClient: ApiClient(client: MockClient(_reply)),
  );

  JsonMap get _user => {
    'userId': identity.uid,
    'displayName': 'Test Person',
    'email': identity.email,
    'status': status,
    'identityReady': true,
    'emailVerified': true,
    'needsRegistrationName': false,
    'personId': status == 'approved' ? 1 : null,
    'role': 'member',
  };

  Future<http.Response> _reply(http.Request request) async {
    final path = request.url.path.replaceFirst(RegExp(r'/$'), '');
    if (path.endsWith('/auth/session')) return _json({'user': _user});
    if (path.endsWith('/snapshot')) {
      return _json({'apiVersion': 1, 'user': _user, 'events': <Object>[]});
    }
    if (!path.endsWith('/oauth/authorize')) return _json({'ok': true});
    asked.add(request);
    if (offline) throw http.ClientException('offline');
    if (refuses case final refusal?) {
      return _json({
        'error': refusal.error,
        'code': refusal.code,
      }, refusal.status);
    }
    return _json(
      request.method == 'POST'
          ? {'redirectUri': answer}
          : {
              'client': {
                'id': 'theaterblatt',
                'name': 'Curtainfall',
                'host': 'curtainfall.logge.top',
              },
              'scopes': scopes,
            },
    );
  }

  static http.Response _json(JsonMap data, [int status = 200]) => http.Response(
    jsonEncode(data),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  Future<void> signIn([String email = 'person@example.invalid']) =>
      controller.login(
        email: email,
        password: 'A long test password',
        baseUrl: 'https://theater.example.invalid',
      );
}

Future<void> _open(WidgetTester tester, _Server server, _Page page) async {
  await tester.pumpWidget(
    TheaterApp(
      controller: server.controller,
      enableDeviceServices: false,
      oauthPage: page,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _close(WidgetTester tester, _Server server) async {
  await tester.pumpWidget(const SizedBox());
  server.controller.dispose();
}

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text));
  await tester.pumpAndSettle();
  await tester.tap(find.text(text));
  // On the way out the button keeps turning.
  await settlePage(tester);
}

const _refusal =
    '$_site?error=access_denied&state=a%20b%2Bc%26d%3D%25%3F%2F%C3%BC';

void main() {
  setUpAll(loadRoboto);

  group('the address', () {
    test('only the exact path is a request', () {
      for (final path in [
        '',
        '/',
        '/oauth',
        '/oauth/authorize/',
        '/%6Fauth/authorize',
        '/oauth%2Fauthorize',
        '/OAuth/authorize',
      ]) {
        expect(
          OAuthRequest.fromPage(path, '?${_address().query}'),
          isNull,
          reason: path,
        );
      }
      final request = _request(_address())!;
      expect(request.fields, _address().queryParameters);
      expect(request.siteName, 'Curtainfall');
      expect(request.refusal, _refusal);
    });

    test('unknown, repeated and broken fields are left to the server', () {
      final repeated = OAuthRequest.fromPage(
        OAuthRequest.path,
        '?client_id=theaterblatt&client_id=other&state=x&foo=bar',
      )!;
      expect(repeated.fields, {'state': 'x'});
      expect(repeated.siteName, isNull);
      for (final query in ['', '?state=%FF', '?state']) {
        final broken = OAuthRequest.fromPage(OAuthRequest.path, query)!;
        expect(broken.fields.values.join(), isEmpty, reason: query);
      }
    });

    test('an answer has to lead back to the asking address', () {
      final request = _request(_address())!;
      expect(request.accepts('$_site?code=abc&state=x'), isTrue);
      for (final other in [
        '',
        _site,
        'https://blatt.logge.top/?code=abc',
        'https://curtainfall.logge.top.example.invalid/?code=abc',
        'https://curtainfall.logge.top/other?code=abc',
        'http://curtainfall.logge.top/?code=abc',
        'javascript:alert(1)//$_site?',
      ]) {
        expect(request.accepts(other), isFalse, reason: other);
      }
    });

    test('it opens no page of the app through its own ?target=', () {
      final target = {'target': 'theaterapp://app/events/1'};
      expect(AppTarget.fromWebUri(_address(target)), isNull);
      expect(
        AppTarget.fromWebUri(_address(target).replace(path: '/')),
        isNotNull,
      );
    });
  });

  testWidgets('an approved member is asked and goes on only when told to', (
    tester,
  ) async {
    final server = _Server(), page = _Page();
    await server.controller.init();
    await server.signIn();
    await _open(tester, server, page);
    expect(find.text('Weiter zu Curtainfall?'), findsOneWidget);
    expect(find.textContaining('curtainfall.logge.top'), findsOneWidget);
    expect(find.text('Test Person'), findsOneWidget);
    expect(find.text('person@example.invalid'), findsOneWidget);
    expect(find.text('Deine Figuren aus dem Bühnenlauf'), findsOneWidget);
    expect(server.asked.single.method, 'GET');
    expect(
      server.asked.single.url.queryParameters,
      page.address.queryParameters,
    );
    expect(server.asked.single.headers['Authorization'], 'Bearer fresh-token');
    await tester.pump(const Duration(minutes: 2));
    expect(page.left, isEmpty);

    await _tap(tester, 'Weiter zu Curtainfall');
    expect(server.asked.last.method, 'POST');
    expect(jsonDecode(server.asked.last.body), page.address.queryParameters);
    expect(page.left, [server.answer]);
    // The browser is on its way: no second code.
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    expect(page.forgotten, 0);
    await _close(tester, server);
  });

  testWidgets('figure sync asks for continuing access to figures only', (
    tester,
  ) async {
    final server = _Server()..scopes = ['profile', 'runner_sync'];
    await server.controller.init();
    await server.signIn();
    final page = _Page(_address({'scope': 'profile runner_sync'}));
    await _open(tester, server, page);
    expect(find.textContaining('90 Tage'), findsOneWidget);
    expect(find.textContaining('Kulissen'), findsNothing);
    await _tap(tester, 'Weiter zu Curtainfall');
    expect(jsonDecode(server.asked.last.body)['scope'], 'profile runner_sync');
    await _close(tester, server);
  });

  testWidgets('without the runner nothing is said about it', (tester) async {
    final server = _Server()..scopes = ['profile'];
    await server.controller.init();
    await server.signIn();
    await _open(tester, server, _Page(_address({'scope': 'profile'})));
    expect(find.text('Dein Profilbild'), findsOneWidget);
    expect(find.textContaining('Bühnenlauf'), findsNothing);
    await _close(tester, server);
  });

  testWidgets('cancelling leads back with access_denied', (tester) async {
    final server = _Server(), page = _Page();
    await server.controller.init();
    await server.signIn();
    await _open(tester, server, page);
    await _tap(tester, 'Abbrechen');
    expect(page.left, [_refusal]);
    expect(server.asked.where((r) => r.method == 'POST'), isEmpty);
    await _close(tester, server);
  });

  testWidgets('the request waits through the sign-in', (tester) async {
    final server = _Server(), page = _Page();
    await server.controller.init();
    await _open(tester, server, page);
    expect(find.byType(OAuthSignInNotice), findsOneWidget);
    expect(find.text('Damit geht es weiter zu Curtainfall.'), findsOneWidget);
    expect(server.asked, isEmpty);
    await server.signIn();
    await tester.pumpAndSettle();
    expect(find.byType(OAuthConsentScreen), findsOneWidget);
    expect(page.left, isEmpty);
    await _tap(tester, 'Weiter zu Curtainfall');
    expect(page.left, [server.answer]);
    await _close(tester, server);
  });

  testWidgets('another account can be used instead', (tester) async {
    final server = _Server(), page = _Page();
    await server.controller.init();
    await server.signIn();
    await _open(tester, server, page);
    await _tap(tester, 'Anderes Konto verwenden');
    await _tap(tester, 'Abmelden');
    expect(find.byType(FirebaseWelcomeScreen), findsOneWidget);
    expect(find.byType(OAuthSignInNotice), findsOneWidget);
    await server.signIn('other@example.invalid');
    await tester.pumpAndSettle();
    expect(find.text('other@example.invalid'), findsOneWidget);
    expect(page.left, isEmpty);
    await _close(tester, server);
  });

  testWidgets('an account that waits is told so and can go back', (
    tester,
  ) async {
    final server = _Server()..status = 'pending', page = _Page();
    await server.controller.init();
    await server.signIn();
    await _open(tester, server, page);
    expect(find.byType(ApprovalPendingScreen), findsOneWidget);
    expect(find.textContaining('erst mit einem freigegebenen'), findsOneWidget);
    await _tap(tester, 'Zurück zu Curtainfall');
    expect(page.left, [_refusal]);
    expect(server.asked.single.method, 'GET');
    await _close(tester, server);
  });

  testWidgets('once approved, the waiting account is asked', (tester) async {
    final server = _Server()..status = 'pending', page = _Page();
    await server.controller.init();
    await server.signIn();
    await _open(tester, server, page);
    server.status = 'approved';
    await server.controller.refreshAccess();
    await tester.pumpAndSettle();
    expect(find.byType(OAuthConsentScreen), findsOneWidget);
    expect(page.left, isEmpty);
    await _close(tester, server);
  });

  testWidgets('a waiting account gets no way to an unknown address', (
    tester,
  ) async {
    final server = _Server()
      ..status = 'pending'
      ..refuses = (status: 400, error: 'Unbekannt.', code: 'oauth_client');
    final page = _Page(_address({'redirect_uri': 'https://evil.invalid/'}));
    await server.controller.init();
    await server.signIn();
    await _open(tester, server, page);
    expect(find.byType(ApprovalPendingScreen), findsOneWidget);
    expect(find.textContaining('Zurück zu'), findsNothing);
    expect(find.textContaining('evil.invalid'), findsNothing);
    await _close(tester, server);
  });

  testWidgets('a request the server refuses leads nowhere but into the app', (
    tester,
  ) async {
    final server = _Server()
      ..refuses = (
        status: 400,
        error: 'Diese Seite kennt die App nicht.',
        code: 'oauth_client',
      );
    final page = _Page(_address({'redirect_uri': 'https://evil.invalid/'}));
    await server.controller.init();
    await server.signIn();
    await _open(tester, server, page);
    expect(find.text('Diese Seite kennt die App nicht.'), findsOneWidget);
    expect(find.text('Abbrechen'), findsNothing);
    expect(find.text('Erneut versuchen'), findsNothing);
    await _tap(tester, 'Theater-App öffnen');
    expect(page.left, isEmpty);
    expect(page.forgotten, 1);
    expect(find.byType(OAuthConsentScreen), findsNothing);
    expect(server.controller.user, isNotNull);
    await _close(tester, server);
  });

  testWidgets('without a connection it can be tried again', (tester) async {
    final server = _Server()..offline = true, page = _Page();
    await server.controller.init();
    await server.signIn();
    await _open(tester, server, page);
    expect(find.text('Weiter zu Curtainfall'), findsNothing);
    server.offline = false;
    await _tap(tester, 'Erneut versuchen');
    // The same while confirming: the question stays with the reason.
    server.offline = true;
    await _tap(tester, 'Weiter zu Curtainfall');
    expect(page.left, isEmpty);
    expect(find.byType(AuthNotice), findsOneWidget);
    server.offline = false;
    await _tap(tester, 'Weiter zu Curtainfall');
    expect(page.left, [server.answer]);
    await _close(tester, server);
  });

  testWidgets('an answer that leads elsewhere is not followed', (tester) async {
    final server = _Server()..answer = 'https://evil.invalid/?code=abc';
    final page = _Page();
    await server.controller.init();
    await server.signIn();
    await _open(tester, server, page);
    await _tap(tester, 'Weiter zu Curtainfall');
    expect(page.left, isEmpty);
    expect(find.textContaining('passt nicht zu dieser'), findsOneWidget);
    await _close(tester, server);
  });

  testWidgets('an approval withdrawn meanwhile ends without a code', (
    tester,
  ) async {
    final server = _Server(), page = _Page();
    await server.controller.init();
    await server.signIn();
    await _open(tester, server, page);
    server.refuses = (
      status: 403,
      error: 'Dein Zugang ist noch nicht freigegeben.',
      code: 'access',
    );
    await _tap(tester, 'Weiter zu Curtainfall');
    expect(page.left, isEmpty);
    expect(
      find.text('Dein Zugang ist noch nicht freigegeben.'),
      findsOneWidget,
    );
    await _tap(tester, 'Abbrechen');
    expect(page.left, [_refusal]);
    await _close(tester, server);
  });

  testWidgets('an expired session signs in again and comes back', (
    tester,
  ) async {
    final server = _Server(), page = _Page();
    await server.controller.init();
    await server.signIn();
    await _open(tester, server, page);
    server.refuses = (
      status: 401,
      error: 'Bitte neu anmelden.',
      code: 'unauthorized',
    );
    await _tap(tester, 'Weiter zu Curtainfall');
    expect(find.byType(OAuthSignInNotice), findsOneWidget);
    server.refuses = null;
    await server.signIn();
    await tester.pumpAndSettle();
    expect(find.byType(OAuthConsentScreen), findsOneWidget);
    expect(find.byType(AuthNotice), findsNothing);
    await _close(tester, server);
  });

  testWidgets('every other address starts the app as before', (tester) async {
    final server = _Server(), page = _Page(_address().replace(path: '/'));
    await server.controller.init();
    await server.signIn();
    await _open(tester, server, page);
    expect(find.byType(OAuthConsentScreen), findsNothing);
    expect(server.asked, isEmpty);
    await _close(tester, server);
  });

  testWidgets('the keyboard reaches the buttons in reading order', (
    tester,
  ) async {
    setDevice(tester, const Size(1280, 800));
    final server = _Server(), page = _Page();
    await server.controller.init();
    await server.signIn();
    await _open(tester, server, page);
    String focused() {
      final context = primaryFocus!.context!;
      final button = context.findAncestorWidgetOfExactType<TextButton>()?.child;
      final filled = context
          .findAncestorWidgetOfExactType<FilledButton>()
          ?.child;
      return button is Text
          ? button.data!
          : filled is BusyLabel
          ? filled.label
          : '$context';
    }

    final order = <String>[];
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      order.add(focused());
    }
    expect(order, [
      'Anderes Konto verwenden',
      'Weiter zu Curtainfall',
      'Abbrechen',
    ]);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(page.left, [_refusal]);
    await _close(tester, server);
  });

  Future<void Function()> show(
    WidgetTester tester,
    Brightness brightness,
    Widget Function(OAuthSignIn signIn, _Server server) page, {
    String status = 'approved',
    bool signedIn = true,
  }) async {
    final server = _Server()..status = status;
    await server.controller.init();
    if (signedIn) await server.signIn();
    final signIn = OAuthSignIn(
      controller: server.controller,
      request: _request(_address())!,
      page: _Page(),
      onStay: () {},
    );
    await tester.pumpWidget(
      stageApp(page(signIn, server), brightness: brightness),
    );
    return () {
      signIn.dispose();
      server.controller.dispose();
    };
  }

  testPage(
    'the question',
    (tester, brightness) => show(
      tester,
      brightness,
      (signIn, _) => OAuthConsentScreen(signIn: signIn),
    ),
  );
  testPage(
    'the sign-in for another site',
    (tester, brightness) => show(
      tester,
      brightness,
      (signIn, server) => FirebaseWelcomeScreen(
        controller: server.controller,
        notice: OAuthSignInNotice(signIn),
      ),
      signedIn: false,
    ),
  );
  testPage(
    'the wait for another site',
    (tester, brightness) => show(
      tester,
      brightness,
      (signIn, server) => ApprovalPendingScreen(
        controller: server.controller,
        notice: OAuthWaitingNotice(signIn),
      ),
      status: 'pending',
    ),
  );

  for (final size in const [Size(844, 390), Size(375, 667), Size(1280, 800)]) {
    testWidgets('everything can be reached at ${size.width.round()} wide', (
      tester,
    ) async {
      setDevice(tester, size);
      final server = _Server(), page = _Page();
      await server.controller.init();
      await server.signIn();
      await _open(tester, server, page);
      expect(tester.takeException(), isNull);
      await _tap(tester, 'Abbrechen');
      expect(page.left, [_refusal]);
      await _close(tester, server);
    });
  }
}

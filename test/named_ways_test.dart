import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/shell/app_navigation.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/data/api_client.dart';
import 'package:theater_app/data/demo_data.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/main.dart';

import 'app_controller_test.dart' show fixedNow;
import 'firebase_access_test.dart' show FakeIdentity;
import 'probentag_fixture.dart' show setDevice;

/// Every way through the app that the texts outside of it name, such as
/// "Ich → Einstellungen → Benachrichtigungen".
Set<String> _ways() => {
  for (final (path, pattern) in [
    ('web/privacy.html', RegExp('„(Ich → [^“]+)“')),
    ('server/src/email.mjs', RegExp(r'unter (Ich → .+?) ausschalten')),
  ])
    for (final match in pattern.allMatches(File(path).readAsStringSync()))
      match.group(1)!,
};

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  testWidgets('the ways named on the privacy page and in emails exist', (
    tester,
  ) async {
    setDevice(tester, const Size(500, 2600));
    const origin = 'https://theater.example.invalid';
    final identity = FakeIdentity()
      ..uid = 'member'
      ..email = 'member@example.invalid';
    final snapshot = {
      ...DemoData(now: fixedNow).snapshot(),
      'apiVersion': 1,
      'user': {
        'userId': 'member',
        'email': identity.email,
        'displayName': 'Testmitglied',
        'status': 'approved',
        'role': 'member',
        'identityReady': true,
        'emailVerified': true,
        'personId': 1,
      },
      'capabilities': {
        'pushConfigured': true,
        'features': ['feedback', 'feedbackTickets', 'perfTelemetry'],
      },
    };
    final store = MemoryLocalStore();
    await store.write('_device', 'settings', {'baseUrl': origin});
    final controller = AppController(
      identity: identity,
      localStore: store,
      credentialStore: MemoryCredentialStore(),
      clock: () => fixedNow,
      apiClient: ApiClient(
        client: MockClient(
          (request) async => http.Response(
            jsonEncode(snapshot),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          ),
        ),
      ),
    );
    await controller.init();
    await controller.refresh();
    expect(controller.hasAccess, isTrue);
    await tester.pumpWidget(
      TheaterApp(controller: controller, enableDeviceServices: false),
    );
    await tester.pumpAndSettle();

    final ways = _ways();
    expect(ways.length, greaterThan(6));
    for (final way in ways) {
      final steps = way.split(' → ');
      await tester.tap(
        find.descendant(
          of: find.byType(AppNavigationBar),
          matching: find.text(steps.first),
        ),
      );
      await tester.pumpAndSettle();
      for (final step in steps.skip(1)) {
        final entry = find.text(step).hitTestable();
        expect(entry, findsWidgets, reason: '„$step“ in $way');
        await tester.tap(entry.first);
        await tester.pumpAndSettle();
      }
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .popUntil((route) => route.isFirst);
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
}

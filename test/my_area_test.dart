import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/app/platform/pwa_install.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/device_services.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/me/domain/absence_summary.dart';
import 'package:theater_app/features/me/me.dart';
import 'package:theater_app/features/profile/profile.dart';
import 'package:theater_app/features/settings/settings.dart';
import 'package:theater_app/shared/privacy_page.dart';

import 'app_controller_test.dart' show TestServer, fixedNow, signIn;

Future<DeviceServices> _pump(
  WidgetTester tester,
  AppController controller, {
  PwaInstallation? installation,
}) async {
  tester.view.physicalSize = const Size(600, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final devices = DeviceServices(
    controller,
    onTarget: (_) {},
    onForegroundMessage: (_) {},
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.build(Brightness.light),
      home: Scaffold(
        body: AnimatedBuilder(
          animation: controller,
          builder: (context, _) => MyAreaScreen(
            controller: controller,
            devices: devices,
            installation: installation ?? PwaInstallation(),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return devices;
}

Future<void> _pumpSettings(
  WidgetTester tester,
  AppController controller, {
  PwaInstallation? installation,
}) async {
  await _pump(tester, controller, installation: installation);
  await tester.tap(find.text('Einstellungen'));
  await tester.pumpAndSettle();
  expect(find.byType(SettingsScreen), findsOneWidget);
}

class _Installable extends PwaInstallation {
  @override
  bool get available => true;
}

void main() {
  group('absenceSummary', () {
    final now = DateTime(2026, 10, 11, 9);
    Absence absence(DateTime from, DateTime to) =>
        Absence(id: '${from.day}', from: from, to: to);

    test('names the next absence and how many follow', () {
      expect(absenceSummary([], now), 'Keine Abwesenheit geplant');
      expect(
        absenceSummary([
          absence(DateTime(2026, 9, 1), DateTime(2026, 9, 3)),
          absence(DateTime(2026, 11, 2), DateTime(2026, 11, 2)),
          absence(DateTime(2026, 10, 20), DateTime(2026, 10, 24)),
        ], now),
        'Nächste: 20.10.–24.10. · 1 weitere',
      );
      expect(
        absenceSummary([
          absence(DateTime(2026, 11, 2), DateTime(2026, 11, 2)),
        ], now),
        'Nächste: 02.11.',
      );
    });

    test('a running absence shows its last day', () {
      expect(
        absenceSummary([
          absence(DateTime(2026, 10, 9), DateTime(2026, 10, 14)),
        ], now),
        'Abwesend bis 14.10.',
      );
      expect(
        absenceSummary([
          absence(DateTime(2026, 10, 9), DateTime(2026, 10, 11)),
        ], now),
        'Heute abwesend',
      );
    });
  });

  testWidgets('Mein Bereich groups personal entries without duplicates', (
    tester,
  ) async {
    final server = TestServer();
    final controller = server.controller();
    await signIn(controller);
    expect(controller.user!.isAdmin, true);
    await _pump(tester, controller);

    expect(find.text('Ich.'), findsOneWidget);
    for (final title in [
      'Für mich',
      'Ensemble',
      'App',
      'Abwesenheiten',
      'Meine Teilnahme',
      'Unser Ensemble',
      'Galerien',
      'Einstellungen',
      'Über die App',
    ]) {
      expect(find.text(title), findsOneWidget, reason: title);
    }
    // Reachable elsewhere: the Admin section, Mitteilungen and Termine.
    expect(find.text('Administration'), findsOneWidget); // only the role pill
    expect(find.text('Abstimmungen'), findsNothing);
    expect(find.text('Terminfinder'), findsNothing);
    // Sign-in by password without Firebase: no provider management.
    // The account has its home in the settings.
    for (final title in ['Passwort ändern', 'Synchronisierung', 'Abmelden']) {
      expect(find.text(title), findsNothing, reason: title);
    }
    // No web installation on test hosts.
    expect(find.text('App installieren'), findsNothing);
    // News, version and privacy share one entry.
    expect(find.text('Changelog'), findsNothing);
    expect(find.text('Datenschutz'), findsNothing);
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    final order = [
      'Für mich',
      'Abwesenheiten',
      'Meine Teilnahme',
      'Ensemble',
      'Unser Ensemble',
      'Galerien',
      'App',
      'Einstellungen',
      'Über die App',
    ];
    for (final (i, title) in order.indexed.skip(1)) {
      expect(top(title), greaterThan(top(order[i - 1])), reason: title);
    }
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Profil bearbeiten'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfileScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('the settings hold everything about account and device', (
    tester,
  ) async {
    final opened = <Uri>[];
    final browser = privacyPageOpener;
    var hasBrowser = true;
    privacyPageOpener = (uri) async {
      opened.add(uri);
      return hasBrowser;
    };
    addTearDown(() => privacyPageOpener = browser);
    final controller = TestServer().controller();
    await signIn(controller);
    await _pumpSettings(tester, controller, installation: _Installable());

    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    final order = [
      'Benachrichtigungen',
      'Darstellung',
      'Konto',
      'Passwort ändern',
      'Konto und Daten löschen',
      'Abmelden',
      'Dieses Gerät',
      'Synchronisierung',
      'App installieren',
      'Leistungsdaten senden',
    ];
    for (final (i, title) in order.indexed.skip(1)) {
      expect(top(title), greaterThan(top(order[i - 1])), reason: title);
    }
    expect(find.text('Alles übertragen'), findsOneWidget);

    await tester.tap(find.text('Konto und Daten löschen'));
    await tester.pumpAndSettle();
    expect(opened.single.path, '/privacy.html');
    expect(opened.single.fragment, 'konto-loeschen');
    expect(find.byType(AlertDialog), findsNothing);
    // Without a browser the contact is still in reach.
    hasBrowser = false;
    await tester.tap(find.text('Konto und Daten löschen'));
    await tester.pumpAndSettle();
    expect(find.textContaining('kolpingtheaterramsen@gmail'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('the demo hides account entries and offers to leave the demo', (
    tester,
  ) async {
    final controller = AppController(
      localStore: MemoryLocalStore(),
      credentialStore: MemoryCredentialStore(),
      clock: () => fixedNow,
    );
    await controller.startDemo();
    await _pump(tester, controller);
    expect(find.text('Meine Teilnahme'), findsNothing);
    await _pumpSettings(tester, controller);

    expect(find.text('Passwort ändern'), findsNothing);
    expect(find.text('Konto und Daten löschen'), findsNothing);
    expect(find.text('Demo · alles bleibt auf diesem Gerät'), findsOneWidget);
    await tester.tap(find.text('Demo beenden'));
    await tester.pumpAndSettle();
    expect(find.text('Demo beenden?'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Demo beenden'), findsOneWidget);
    await tester.tap(find.text('Hierbleiben'));
    await tester.pumpAndSettle();
    expect(controller.isDemo, true);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('logout warns about unsent changes and signs out on request', (
    tester,
  ) async {
    final server = TestServer();
    final controller = server.controller();
    await signIn(controller);
    server.offline = true;
    await controller.respond('demo-rehearsal', 'yes');
    expect(controller.pendingCount, 1);
    await _pumpSettings(tester, controller);

    await tester.tap(find.text('Abmelden'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Eine Änderung ist noch nicht'), findsOneWidget);
    // Offline a sync cannot help, so it is not offered.
    expect(find.text('Erst synchronisieren'), findsNothing);
    final confirm = find.widgetWithText(FilledButton, 'Trotzdem abmelden');
    expect(confirm, findsOneWidget);
    final style = tester.widget<FilledButton>(confirm).style!;
    final scheme = Theme.of(tester.element(confirm)).colorScheme;
    expect(style.backgroundColor!.resolve({}), scheme.error);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(controller.user, isNull);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
}

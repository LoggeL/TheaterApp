import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/accounts/accounts.dart';
import 'package:theater_app/features/accounts/ui/access_row.dart';
import 'package:theater_app/features/casting/casting.dart';
import 'package:theater_app/features/ensemble/ensemble.dart';
import 'package:theater_app/shared/widgets/state_pill.dart';

import 'account_roster_test.dart' show fixture;
import 'app_controller_test.dart' show TestServer, jsonResponse, signIn;

/// [fixture] as plain JSON plus Sam's approved account (person 2).
JsonMap _withSam({String role = 'member', List<String>? permissions}) {
  final data = jsonMap(jsonDecode(jsonEncode(fixture())));
  (data['accounts'] as List).add({
    'uid': 'sam',
    'name': 'Sam',
    'email': 'sam@example.test',
    'personId': 2,
    'role': role,
    'permissions': ?permissions,
    'status': 'approved',
    'identityReady': true,
    'version': 3,
  });
  return data;
}

void _features(TestServer server, List<String> features) =>
    server.data['capabilities'] = {
      ...jsonMap(server.data['capabilities']),
      'features': features,
    };

Future<AppController> _pump(
  WidgetTester tester,
  TestServer server,
  AccountsAdminScreen Function(AppController) screen, {
  Size size = const Size(1000, 2400),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = server.controller();
  addTearDown(controller.dispose);
  await signIn(controller);
  await tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.build(Brightness.light),
      home: screen(controller),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

/// Opens the "Zugang verwalten" menu of the row [key].
Future<void> _menu(WidgetTester tester, String key) async {
  await tester.tap(
    find.descendant(
      of: find.byKey(ValueKey('access-entry-$key')),
      matching: find.byTooltip('Zugang verwalten'),
    ),
  );
  await tester.pumpAndSettle();
}

/// The rows of the list, without the waiting block on top.
final _rows = find.byWidgetPredicate(
  (w) => w is AccessRow && accessStatus(w.entry) != 'waiting',
);

/// The filter [label] above the list.
Finder _chip(String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(ChoiceChip));

/// Selects the choice [key] in the sheet with the further filters.
Future<void> _filter(WidgetTester tester, String key) async {
  final open = find.byType(ActionChip);
  await tester.ensureVisible(open);
  await tester.tap(open);
  await tester.pumpAndSettle();
  final choice = find.byKey(ValueKey(key));
  await tester.ensureVisible(choice);
  await tester.tap(choice);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Fertig'));
  await tester.pumpAndSettle();
}

/// [fixture] with enough further people for the search to show.
JsonMap _crowd() {
  final data = jsonMap(jsonDecode(jsonEncode(fixture())));
  (data['members'] as List).addAll([
    for (var i = 10; i < 20; i++)
      {'id': i, 'name': 'Person $i', 'active': true},
  ]);
  return data;
}

Finder _inRow(String key, String text) => find.descendant(
  of: find.byKey(ValueKey('access-entry-$key')),
  matching: find.text(text),
);

/// Answers the account list from [data] and applies account changes to it;
/// [conflict] refuses them like a stale version.
void _serve(
  TestServer server,
  JsonMap data,
  List<JsonMap> changes, {
  bool Function()? conflict,
}) {
  server.override = (request) {
    final path = request.url.path.replaceFirst(RegExp(r'/$'), '');
    if (path.endsWith('/admin/accounts')) {
      return Future.value(jsonResponse(data));
    }
    if (path.endsWith('/actions')) {
      if (server.offline) {
        return Future<http.Response>.error(http.ClientException('offline'));
      }
      final body = jsonMap(jsonDecode(request.body));
      changes.add(body);
      if (conflict?.call() == true) {
        return Future.value(
          jsonResponse({
            'error': 'Das Konto hat sich geändert.',
            'code': 'version_conflict',
          }, 409),
        );
      }
      final account = (data['accounts'] as List).cast<JsonMap>().firstWhere(
        (a) => a['uid'] == body['uid'],
      );
      for (final key in ['status', 'role', 'permissions']) {
        if (body.containsKey(key)) account[key] = body[key];
      }
      if (body['action'] == 'account.role' &&
          !body.containsKey('permissions')) {
        account['permissions'] = <String>[];
      }
      account['version'] = intValue(account['version']) + 1;
      return Future.value(jsonResponse({'ok': true}));
    }
    return null;
  };
}

void _clearSnackBars(WidgetTester tester) => ScaffoldMessenger.of(
  tester.element(find.byType(Scaffold).first),
).clearSnackBars();

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  testWidgets('admins generate and copy a password link only on request', (
    tester,
  ) async {
    final server = TestServer()..userId = 'admin';
    _features(server, ['accountPasswordResetLink']);
    _serve(server, _withSam(), []);
    final fallback = server.override!;
    final requests = <http.Request>[];
    const link = 'https://auth.example.test/__/auth/action?oobCode=test-code';
    server.override = (request) {
      if (request.url.path.contains('/password-reset-link')) {
        requests.add(request);
        return Future.value(jsonResponse({'link': link}));
      }
      return fallback(request);
    };
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final controller = await _pump(
      tester,
      server,
      (c) => AccountsAdminScreen(controller: c),
    );
    await _menu(tester, '2');
    await tester.tap(find.text('Passwort-Link erzeugen…'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('sam@example.test'), findsWidgets);
    expect(requests, isEmpty);
    await tester.tap(find.text('Link erzeugen'));
    await tester.pumpAndSettle();
    expect(requests.single.method, 'POST');
    expect(
      requests.single.url.path,
      '/api/mobile/v1/admin/accounts/sam/password-reset-link/',
    );
    expect(jsonDecode(requests.single.body), {'version': 3});
    expect(find.text(link), findsOneWidget);
    await tester.tap(find.text('Link kopieren'));
    await tester.pumpAndSettle();
    expect(copied, link);
    expect(find.text('Kopiert'), findsOneWidget);
    expect(controller.outbox, isEmpty);
    await tester.tap(find.text('Schließen'));
    await tester.pumpAndSettle();
    expect(find.text(link), findsNothing);
    expect(requests, hasLength(1));
    await _menu(tester, '1');
    expect(find.text('Passwort-Link erzeugen…'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the person editor offers the same link dialog on a phone', (
    tester,
  ) async {
    final server = TestServer();
    _features(server, ['accountPasswordResetLink']);
    _serve(server, _withSam(), []);
    final controller = await _pump(
      tester,
      server,
      (c) => AccountsAdminScreen(controller: c, initialPersonId: 2),
      size: const Size(390, 844),
    );
    await tester.tap(_inRow('2', 'Sam'));
    await tester.pumpAndSettle();
    final action = find.byKey(const ValueKey('access-password-reset'));
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.text('Passwort-Link erzeugen'), findsOneWidget);
    expect(find.text('Link erzeugen').hitTestable(), findsOneWidget);
    expect(controller.outbox, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('older servers do not offer password links', (tester) async {
    final server = TestServer();
    _serve(server, _withSam(), []);
    await _pump(tester, server, (c) => AccountsAdminScreen(controller: c));
    await _menu(tester, '2');
    expect(find.text('Passwort-Link erzeugen…'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('password link errors stay in the dialog and can be retried', (
    tester,
  ) async {
    final server = TestServer();
    _features(server, ['accountPasswordResetLink']);
    _serve(server, _withSam(), []);
    final fallback = server.override!;
    var attempts = 0;
    server.override = (request) {
      if (request.url.path.contains('/password-reset-link')) {
        attempts++;
        return Future.value(
          attempts == 1
              ? jsonResponse({
                  'error': 'Firebase gerade nicht erreichbar.',
                }, 503)
              : jsonResponse({'link': 'https://auth.example.test/reset'}),
        );
      }
      return fallback(request);
    };
    final controller = await _pump(
      tester,
      server,
      (c) => AccountsAdminScreen(controller: c),
    );
    await _menu(tester, '2');
    await tester.tap(find.text('Passwort-Link erzeugen…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Link erzeugen'));
    await tester.pumpAndSettle();
    expect(find.text('Firebase gerade nicht erreichbar.'), findsOneWidget);
    expect(find.text('Link kopieren'), findsNothing);
    expect(controller.outbox, isEmpty);
    await tester.tap(find.text('Link erzeugen'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.text('Link kopieren'), findsOneWidget);
    expect(find.text('Firebase gerade nicht erreichbar.'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('password links cannot be queued offline', (tester) async {
    final server = TestServer();
    _features(server, ['accountPasswordResetLink']);
    _serve(server, _withSam(), []);
    final controller = await _pump(
      tester,
      server,
      (c) => AccountsAdminScreen(controller: c),
    );
    await _menu(tester, '2');
    await tester.tap(find.text('Passwort-Link erzeugen…'));
    await tester.pumpAndSettle();
    server.offline = true;
    await controller.refresh();
    await tester.pumpAndSettle();
    expect(
      find.text('Zum Erzeugen des Links brauchst du eine Verbindung.'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Link erzeugen'),
          )
          .onPressed,
      isNull,
    );
    expect(controller.outbox, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('while generating a link the button cannot submit again', (
    tester,
  ) async {
    final server = TestServer();
    _features(server, ['accountPasswordResetLink']);
    _serve(server, _withSam(), []);
    final fallback = server.override!;
    final pending = Completer<http.Response>();
    var attempts = 0;
    server.override = (request) {
      if (request.url.path.contains('/password-reset-link')) {
        attempts++;
        return pending.future;
      }
      return fallback(request);
    };
    await _pump(tester, server, (c) => AccountsAdminScreen(controller: c));
    await _menu(tester, '2');
    await tester.tap(find.text('Passwort-Link erzeugen…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Link erzeugen'));
    await tester.pump();
    final generate = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(FilledButton),
    );
    expect(tester.widget<FilledButton>(generate).onPressed, isNull);
    await tester.tap(generate);
    expect(attempts, 1);
    pending.complete(jsonResponse({'link': 'https://auth.example.test/reset'}));
    await tester.pumpAndSettle();
    expect(find.text('Link kopieren'), findsOneWidget);
    expect(attempts, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('admins delete an account only after confirmation', (
    tester,
  ) async {
    final server = TestServer();
    final deletions = <http.Request>[];
    server.override = (request) {
      if (request.method == 'DELETE' &&
          request.url.path.contains('/admin/accounts/')) {
        deletions.add(request);
        return Future.value(jsonResponse({'ok': true}));
      }
      return request.url.path.contains('/admin/accounts')
          ? Future.value(jsonResponse(fixture()))
          : null;
    };
    // The former "Konten" view with its filter still opens the right rows.
    await _pump(
      tester,
      server,
      (c) => AccountsAdminScreen(
        controller: c,
        initialView: 'accounts',
        initialFilter: 'suspended',
      ),
    );
    expect(_rows, findsOneWidget);
    await _menu(tester, '4');
    await tester.tap(find.text('Konto löschen'));
    await tester.pumpAndSettle();
    expect(find.text('Konto löschen?'), findsOneWidget);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(deletions, isEmpty);
    await _menu(tester, '4');
    await tester.tap(find.text('Konto löschen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(deletions.single.url.path, endsWith('/admin/accounts/kim/'));
    expect(jsonDecode(deletions.single.body), {'version': 2});
    expect(find.text('Konto gelöscht.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('suspending asks first and can be undone from the SnackBar', (
    tester,
  ) async {
    final server = TestServer();
    final data = jsonMap(jsonDecode(jsonEncode(fixture())));
    final statusChanges = <JsonMap>[];
    _serve(server, data, statusChanges);
    await _pump(
      tester,
      server,
      (c) => AccountsAdminScreen(
        controller: c,
        initialView: 'accounts',
        initialFilter: 'approved',
      ),
    );
    expect(_rows, findsOneWidget);
    await _menu(tester, '1');
    await tester.tap(find.text('Zugang sperren'));
    await tester.pumpAndSettle();
    expect(find.text('Zugang sperren?'), findsOneWidget);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(statusChanges, isEmpty);

    await _menu(tester, '1');
    await tester.tap(find.text('Zugang sperren'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sperren'));
    await tester.pumpAndSettle();
    expect(statusChanges.single, {
      'action': 'account.status',
      'uid': 'admin',
      'version': 1,
      'status': 'suspended',
    });
    expect(find.text('Zugang von Alex gesperrt.'), findsOneWidget);
    // The reloaded list keeps the screen; the filter now finds nobody.
    expect(_rows, findsNothing);

    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    expect(statusChanges.last, {
      'action': 'account.status',
      'uid': 'admin',
      'version': 2,
      'status': 'approved',
    });
    expect(_rows, findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the rights sheet gives and takes rights and the admin role', (
    tester,
  ) async {
    final server = TestServer();
    _features(server, ['accountRole', 'accountPermissions']);
    final data = _withSam();
    final changes = <JsonMap>[];
    var conflict = false;
    _serve(server, data, changes, conflict: () => conflict);
    await _pump(tester, server, (c) => AccountsAdminScreen(controller: c));
    expect(_inRow('2', 'Mitglied'), findsOneWidget);
    final admin = find.byKey(const ValueKey('rights-admin'));
    final events = find.byKey(const ValueKey('rights-permission-events'));

    Future<void> openSheet() async {
      await _menu(tester, '2');
      await tester.tap(find.text('Rechte bearbeiten…'));
      await tester.pumpAndSettle();
    }

    Future<void> save(String confirm) async {
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, confirm));
      await tester.pumpAndSettle();
    }

    // Grant "Termine verwalten"; nothing changes before the confirmation.
    await openSheet();
    expect(find.text('Rechte von Sam'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(admin).value, isFalse);
    await tester.tap(events);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Sam kann danach alle Termine, Serien und Terminfinder verwalten '
        'und Rückmeldungen mit Absagegründen sehen.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Abbrechen').last);
    await tester.pumpAndSettle();
    expect(changes, isEmpty);
    await save('Erlauben');
    expect(changes.single, {
      'action': 'account.permissions',
      'uid': 'sam',
      'version': 3,
      'permissions': ['events'],
      'known': ['events'],
    });
    expect(find.text('Sam darf jetzt Termine verwalten.'), findsOneWidget);
    expect(_inRow('2', 'Termine verwalten'), findsOneWidget);
    _clearSnackBars(tester);
    await tester.pumpAndSettle();

    // Admin covers every right; the boxes show it and cannot be changed.
    await openSheet();
    await tester.tap(admin);
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(events).onChanged, isNull);
    expect(find.text('Haben Admins immer'), findsOneWidget);
    await save('Admin-Rechte geben');
    expect(changes.last, {
      'action': 'account.role',
      'uid': 'sam',
      'version': 4,
      'role': 'admin',
      'permissions': <String>[],
      'known': ['events'],
    });
    expect(find.text('Sam ist jetzt Admin.'), findsOneWidget);
    expect(_inRow('2', 'Admin'), findsOneWidget);
    _clearSnackBars(tester);
    await tester.pumpAndSettle();

    // Back to member: managing events stays checked unless taken away.
    await openSheet();
    await tester.tap(admin);
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(events).value, isTrue);
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.textContaining('weiterhin alle Termine'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Entziehen'));
    await tester.pumpAndSettle();
    expect(changes.last, {
      'action': 'account.role',
      'uid': 'sam',
      'version': 5,
      'role': 'member',
      'permissions': ['events'],
      'known': ['events'],
    });
    expect(find.text('Sam ist jetzt Mitglied.'), findsOneWidget);
    expect(_inRow('2', 'Termine verwalten'), findsOneWidget);
    _clearSnackBars(tester);
    await tester.pumpAndSettle();

    // A conflict is reported and the list reloads the current rights.
    conflict = true;
    await openSheet();
    await tester.tap(events);
    await tester.pumpAndSettle();
    await save('Entziehen');
    expect(changes, hasLength(4));
    expect(changes.last['permissions'], <String>[]);
    expect(find.text('Sam verwaltet keine Termine mehr.'), findsNothing);
    expect(find.byType(AccountRightsSheet), findsNothing);
    expect(_inRow('2', 'Termine verwalten'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the right "Drehbuch bearbeiten" is given like the others', (
    tester,
  ) async {
    final server = TestServer();
    _features(server, ['accountRole', 'accountPermissions', 'scriptEditor']);
    final changes = <JsonMap>[];
    _serve(server, _withSam(), changes);
    await _pump(tester, server, (c) => AccountsAdminScreen(controller: c));
    final admin = find.byKey(const ValueKey('rights-admin'));
    final events = find.byKey(const ValueKey('rights-permission-events'));
    final script = find.byKey(const ValueKey('rights-permission-script'));

    /// Opens the sheet, taps [boxes], checks the question and confirms.
    Future<void> change(
      List<Finder> boxes, {
      required String asks,
      required String confirm,
      required String done,
    }) async {
      await _menu(tester, '2');
      await tester.tap(find.text('Rechte bearbeiten…'));
      await tester.pumpAndSettle();
      for (final box in boxes) {
        await tester.tap(box);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(find.textContaining(asks), findsOneWidget);
      // The confirmation lies above the sheet and its own button.
      await tester.tap(find.widgetWithText(FilledButton, confirm).last);
      await tester.pumpAndSettle();
      expect(find.text(done), findsOneWidget);
      _clearSnackBars(tester);
      await tester.pumpAndSettle();
    }

    await change(
      [script],
      asks:
          'Sam kann danach Drehbücher schreiben und in allen Stücken Zeilen '
          'und Cues ändern.',
      confirm: 'Erlauben',
      done: 'Sam darf jetzt Drehbücher bearbeiten.',
    );
    expect(changes.last['permissions'], ['script']);
    expect(changes.last['known'], ['events', 'script']);
    expect(_inRow('2', 'Drehbuch bearbeiten'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(StatePill),
        matching: find.byIcon(Icons.history_edu_outlined),
      ),
      findsOneWidget,
    );

    // Two changes at once: one question that names both.
    await change(
      [script, events],
      asks:
          'Sam erhält „Termine verwalten“. Sam verliert „Drehbuch '
          'bearbeiten“.',
      confirm: 'Speichern',
      done: 'Rechte von Sam gespeichert.',
    );
    expect(changes.last['permissions'], ['events']);

    await change(
      [admin],
      asks: 'andere',
      confirm: 'Admin-Rechte geben',
      done: 'Sam ist jetzt Admin.',
    );
    // A former admin keeps every right that is not taken away.
    await change(
      [admin],
      asks: 'weiterhin alle Termine verwalten und alle Drehbücher bearbeiten',
      confirm: 'Entziehen',
      done: 'Sam ist jetzt Mitglied.',
    );
    expect(changes.last['permissions'], ['events', 'script']);
    expect(_inRow('2', 'Termine verwalten'), findsOneWidget);
    expect(_inRow('2', 'Drehbuch bearbeiten'), findsOneWidget);

    await change(
      [script],
      asks: 'Sam kann danach keine Drehbücher mehr schreiben oder ändern.',
      confirm: 'Entziehen',
      done: 'Sam bearbeitet keine Drehbücher mehr.',
    );
    expect(changes.last['permissions'], ['events']);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the crew gets a right for cues, which editing scripts has', (
    tester,
  ) async {
    final server = TestServer();
    _features(server, [
      'accountRole',
      'accountPermissions',
      'scriptEditor',
      'cueEditing',
    ]);
    final changes = <JsonMap>[];
    _serve(server, _withSam(), changes);
    await _pump(tester, server, (c) => AccountsAdminScreen(controller: c));
    final cues = find.byKey(const ValueKey('rights-permission-cues'));
    final script = find.byKey(const ValueKey('rights-permission-script'));
    CheckboxListTile box(Finder finder) => tester.widget(finder);
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> open() async {
      await _menu(tester, '2');
      await tap(find.text('Rechte bearbeiten…'));
    }

    Future<void> save(String asks, String confirm, String done) async {
      await tap(find.text('Speichern'));
      expect(find.textContaining(asks), findsOneWidget);
      await tap(find.widgetWithText(FilledButton, confirm).last);
      expect(find.text(done), findsOneWidget);
      _clearSnackBars(tester);
      await tester.pumpAndSettle();
    }

    await open();
    expect(find.text('Technik'), findsOneWidget);
    expect(
      find.text(
        'Licht, Ton, Technik, Requisiten und Mikrofone im veröffentlichten '
        'Drehbuch eintragen und ändern, den Text nicht',
      ),
      findsOneWidget,
    );
    await tap(cues);
    await save(
      'eintragen, ändern und löschen, den Text aber nicht.',
      'Erlauben',
      'Sam darf jetzt Cues eintragen und ändern.',
    );
    expect(changes.last, {
      'action': 'account.permissions',
      'uid': 'sam',
      'version': 3,
      'permissions': ['cues'],
      'known': ['events', 'cues', 'script'],
    });
    expect(_inRow('2', 'Technik'), findsOneWidget);
    await _filter(tester, 'right-cues');
    expect(_rows, findsOneWidget);
    await _filter(tester, 'right-all');

    // Whoever edits scripts has it anyway, and keeps it as a right of its own.
    await open();
    await tap(script);
    expect((box(cues).value, box(cues).onChanged), (true, null));
    expect(find.text('In „Drehbuch bearbeiten“ enthalten'), findsOneWidget);
    await save(
      'Sam kann danach Drehbücher schreiben',
      'Erlauben',
      'Sam darf jetzt Drehbücher bearbeiten.',
    );
    await open();
    await tap(script);
    await save(
      'schreiben oder ändern. Cues ändern geht weiter.',
      'Entziehen',
      'Sam bearbeitet keine Drehbücher mehr.',
    );
    expect(changes.last['permissions'], ['cues']);
    await open();
    await tap(cues);
    await save(
      'Sam kann danach keine Cues mehr eintragen oder ändern.',
      'Entziehen',
      'Sam ändert keine Cues mehr.',
    );
    expect(changes.last['permissions'], <String>[]);
    expect(_inRow('2', 'Technik'), findsNothing);

    // Admins have it, too; it needs no words beside the scripts.
    await open();
    await tap(find.byKey(const ValueKey('rights-admin')));
    expect((box(cues).value, box(cues).onChanged), (true, null));
    await save(
      'anderen Admin-Rechte geben',
      'Admin-Rechte geben',
      'Sam ist jetzt Admin.',
    );
    await open();
    await tap(find.byKey(const ValueKey('rights-admin')));
    await save(
      'weiterhin alle Termine verwalten und alle Drehbücher bearbeiten',
      'Entziehen',
      'Sam ist jetzt Mitglied.',
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('to be an author is a choice of its own, also for admins', (
    tester,
  ) async {
    final server = TestServer();
    _features(server, [
      'accountRole',
      'accountPermissions',
      'scriptEditor',
      'storyShares',
    ]);
    final changes = <JsonMap>[];
    _serve(server, _withSam(), changes);
    await _pump(tester, server, (c) => AccountsAdminScreen(controller: c));
    final admin = find.byKey(const ValueKey('rights-admin'));
    final script = find.byKey(const ValueKey('rights-permission-script'));
    final author = find.byKey(const ValueKey('rights-permission-author'));
    CheckboxListTile box(Finder finder) => tester.widget(finder);

    Future<void> open() async {
      await _menu(tester, '2');
      await tester.tap(find.text('Rechte bearbeiten…'));
      await tester.pumpAndSettle();
    }

    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> save({
      required List<String> asks,
      required String confirm,
      required String done,
    }) async {
      await tap(find.text('Speichern'));
      for (final text in asks) {
        expect(find.textContaining(text), findsOneWidget);
      }
      await tap(find.widgetWithText(FilledButton, confirm).last);
      expect(find.text(done), findsOneWidget);
      _clearSnackBars(tester);
      await tester.pumpAndSettle();
    }

    // The right of an author brings the script along.
    await open();
    expect(find.textContaining('Alle Rechte außer „Autor“'), findsOneWidget);
    await tap(author);
    expect(box(script).value, isTrue);
    expect(box(script).onChanged, isNull);
    expect(find.text('In „Autor“ enthalten'), findsOneWidget);
    await save(
      asks: ['Zum Autor machen?', 'auch kein Admin, bis etwas davon'],
      confirm: 'Erlauben',
      done: 'Sam ist jetzt Autor.',
    );
    expect(changes.last, {
      'action': 'account.permissions',
      'uid': 'sam',
      'version': 3,
      'permissions': ['author'],
      'known': ['events', 'script', 'author'],
    });
    expect(_inRow('2', 'Autor'), findsOneWidget);

    // An admin keeps it, but does not get it by the role.
    await open();
    await tap(admin);
    expect(box(author).value, isTrue);
    expect(box(author).onChanged, isNotNull);
    expect(box(script).onChanged, isNull);
    expect(find.text('Haben Admins immer'), findsNWidgets(2));
    await save(
      asks: ['anderen Admin-Rechte geben'],
      confirm: 'Admin-Rechte geben',
      done: 'Sam ist jetzt Admin.',
    );
    expect(changes.last, {
      'action': 'account.role',
      'uid': 'sam',
      'version': 4,
      'role': 'admin',
      'permissions': ['author'],
      'known': ['events', 'script', 'author'],
    });
    expect(_inRow('2', 'Admin'), findsOneWidget);
    expect(_inRow('2', 'Autor'), findsOneWidget);
    await _filter(tester, 'right-author');
    expect(_rows, findsOneWidget);
    expect(_inRow('2', 'Autor'), findsOneWidget);
    await _filter(tester, 'right-all');

    // Taken from an admin, whose other rights are not up for choice.
    await open();
    await tap(author);
    await save(
      asks: ['Autor-Rolle entziehen?', 'für alle anderen verschlossen.'],
      confirm: 'Entziehen',
      done: 'Sam ist kein Autor mehr.',
    );
    expect(changes.last, {
      'action': 'account.permissions',
      'uid': 'sam',
      'version': 5,
      'permissions': <String>[],
      'known': ['author'],
    });
    expect(_inRow('2', 'Autor'), findsNothing);

    // Back to member, every right stays but the one admins do not have.
    await open();
    expect(box(author).value, isFalse);
    await tap(admin);
    expect(box(author).value, isFalse);
    expect(box(script).value, isTrue);
    await save(
      asks: ['weiterhin alle Termine verwalten und alle Drehbücher bearbeiten'],
      confirm: 'Entziehen',
      done: 'Sam ist jetzt Mitglied.',
    );
    expect(changes.last['permissions'], ['events', 'script']);
    expect(changes.last['known'], ['events', 'script', 'author']);

    // Without the script as a right of its own it goes with the author.
    await open();
    await tap(script);
    await tap(author);
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Zum Autor machen?'), findsOneWidget);
    await tap(find.widgetWithText(FilledButton, 'Erlauben'));
    expect(changes.last['permissions'], ['events', 'author']);
    _clearSnackBars(tester);
    await tester.pumpAndSettle();
    await open();
    await tap(author);
    expect(box(script).value, isFalse);
    await save(
      asks: ['Drehbücher bearbeiten geht dann auch nicht mehr.'],
      confirm: 'Entziehen',
      done: 'Sam ist kein Autor mehr.',
    );
    expect(changes.last['permissions'], ['events']);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('deleting an account says what becomes of its stories', (
    tester,
  ) async {
    final server = TestServer();
    final data = _withSam();
    _serve(server, data, []);
    await _pump(tester, server, (c) => AccountsAdminScreen(controller: c));
    Future<void> ask(String key) async {
      await _menu(tester, key);
      await tester.tap(find.text('Konto löschen'));
      await tester.pumpAndSettle();
    }

    await ask('2');
    expect(find.textContaining('Story'), findsNothing);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    for (final (count, text) in [
      (1, 'Dem Konto gehört eine Story. Danach kann sie niemand mehr öffnen'),
      (3, 'Dem Konto gehören 3 Storys. Danach kann sie niemand mehr öffnen'),
    ]) {
      (data['accounts'] as List).cast<JsonMap>().last['stories'] = count;
      await tester.tap(find.byTooltip('Aktualisieren'));
      await tester.pumpAndSettle();
      await ask('2');
      expect(find.textContaining(text), findsOneWidget);
      expect(find.textContaining('ab der letzten Ausgabe'), findsOneWidget);
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a refused password link says why', (tester) async {
    final server = TestServer()..userId = 'admin';
    _features(server, ['accountPasswordResetLink']);
    _serve(server, _withSam(), []);
    final fallback = server.override!;
    server.override = (request) =>
        request.url.path.contains('/password-reset-link')
        ? Future.value(
            jsonResponse({
              'error': 'Dieses Konto hat Zugriff auf eine geschützte Story.',
              'code': 'story_protected',
            }, 409),
          )
        : fallback(request);
    await _pump(tester, server, (c) => AccountsAdminScreen(controller: c));
    await _menu(tester, '2');
    await tester.tap(find.text('Passwort-Link erzeugen…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Link erzeugen'));
    await tester.pumpAndSettle();
    expect(find.textContaining('eine geschützte Story'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a server without the script editor is not offered its right', (
    tester,
  ) async {
    final server = TestServer();
    _features(server, ['accountRole', 'accountPermissions']);
    final changes = <JsonMap>[];
    _serve(server, _withSam(role: 'admin'), changes);
    await _pump(tester, server, (c) => AccountsAdminScreen(controller: c));
    await _menu(tester, '2');
    await tester.tap(find.text('Rechte bearbeiten…'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('rights-permission-script')),
      findsNothing,
    );
    await tester.tap(find.byKey(const ValueKey('rights-admin')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Entziehen'));
    await tester.pumpAndSettle();
    // Such a server refuses the whole change with a right it does not know.
    expect(changes.single['permissions'], ['events']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('without server support the rights stay hidden', (tester) async {
    final server = TestServer();
    _serve(server, _withSam(), []);
    await _pump(tester, server, (c) => AccountsAdminScreen(controller: c));
    await _menu(tester, '2');
    expect(find.text('Zugang sperren'), findsOneWidget);
    expect(find.text('Person bearbeiten'), findsOneWidget);
    expect(find.text('Rechte bearbeiten…'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('servers without account rights only offer the admin role', (
    tester,
  ) async {
    final server = TestServer();
    _features(server, ['accountRole']);
    final changes = <JsonMap>[];
    _serve(server, _withSam(role: 'admin'), changes);
    await _pump(tester, server, (c) => AccountsAdminScreen(controller: c));
    await _menu(tester, '2');
    await tester.tap(find.text('Rechte bearbeiten…'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('rights-permission-events')),
      findsNothing,
    );
    await tester.tap(find.byKey(const ValueKey('rights-admin')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Verwaltung aber nicht mehr'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Entziehen'));
    await tester.pumpAndSettle();
    // Older servers get no rights along with the role.
    expect(changes.single, {
      'action': 'account.role',
      'uid': 'sam',
      'version': 3,
      'role': 'member',
    });
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('rights of a suspended account rest and can still be taken', (
    tester,
  ) async {
    final server = TestServer();
    _features(server, ['accountRole', 'accountPermissions']);
    final data = jsonMap(jsonDecode(jsonEncode(fixture())));
    (data['accounts'] as List)[1]['permissions'] = ['events'];
    final changes = <JsonMap>[];
    _serve(server, data, changes);
    await _pump(tester, server, (c) => AccountsAdminScreen(controller: c));
    expect(_inRow('4', 'Termine verwalten · ruht'), findsOneWidget);
    expect(_inRow('4', 'Person inaktiv'), findsOneWidget);
    await _menu(tester, '4');
    await tester.tap(find.text('Rechte bearbeiten…'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Die Rechte ruhen'), findsOneWidget);
    expect(
      tester
          .widget<SwitchListTile>(find.byKey(const ValueKey('rights-admin')))
          .onChanged,
      isNull,
    );
    await tester.tap(find.byKey(const ValueKey('rights-permission-events')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Entziehen'));
    await tester.pumpAndSettle();
    expect(changes.single, {
      'action': 'account.permissions',
      'uid': 'kim',
      'version': 2,
      'permissions': <String>[],
      'known': ['events'],
    });
    expect(_inRow('4', 'Mitglied · ruht'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('rights changes need a connection and are never queued', (
    tester,
  ) async {
    final server = TestServer();
    _features(server, ['accountRole', 'accountPermissions']);
    final changes = <JsonMap>[];
    _serve(server, _withSam(), changes);
    final controller = await _pump(
      tester,
      server,
      (c) => AccountsAdminScreen(controller: c),
    );
    // The connection breaks while saving: nothing waits in the outbox, and
    // the outcome is reported as open.
    server.offline = true;
    await _menu(tester, '2');
    await tester.tap(find.text('Rechte bearbeiten…'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rights-permission-events')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Erlauben'));
    await tester.pumpAndSettle();
    expect(find.byType(AccountRightsSheet), findsNothing);
    expect(
      find.textContaining('ob die Rechte geändert wurden, ist offen'),
      findsOneWidget,
    );
    expect(controller.outbox, isEmpty);
    expect(changes, isEmpty);
    expect(_inRow('2', 'Mitglied'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('known offline, the rights sheet says so and cannot save', (
    tester,
  ) async {
    final server = TestServer();
    _features(server, ['accountRole', 'accountPermissions']);
    final changes = <JsonMap>[];
    _serve(server, _withSam(), changes);
    final controller = await _pump(
      tester,
      server,
      (c) => AccountsAdminScreen(controller: c),
    );
    await _menu(tester, '2');
    await tester.tap(find.text('Rechte bearbeiten…'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rights-permission-events')));
    await tester.pumpAndSettle();
    server.offline = true;
    await controller.refresh();
    await tester.pumpAndSettle();
    expect(controller.isOffline, isTrue);
    // The note sits in the sheet, where a SnackBar would be covered.
    expect(find.byKey(const ValueKey('rights-offline')), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Speichern'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.byType(AccountRightsSheet), findsOneWidget);
    expect(find.text('Termine verwalten erlauben?'), findsNothing);
    expect(changes, isEmpty);
    expect(controller.outbox, isEmpty);
    // Back online, saving works again.
    server.offline = false;
    await controller.refresh();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('rights-offline')), findsNothing);
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Erlauben'));
    await tester.pumpAndSettle();
    expect(changes.single['permissions'], ['events']);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a suspended registration without a person is not released', (
    tester,
  ) async {
    final server = TestServer();
    final data = jsonMap(jsonDecode(jsonEncode(fixture())));
    (data['accounts'] as List).add({
      'uid': 'blocked',
      'name': 'Block',
      'email': 'block@example.test',
      'personId': null,
      'role': 'member',
      'status': 'suspended',
      'identityReady': true,
      'version': 1,
    });
    _serve(server, data, []);
    await _pump(
      tester,
      server,
      (c) => AccountsAdminScreen(controller: c, initialStatus: 'suspended'),
    );
    expect(_rows, findsNWidgets(2));
    // Kim's linked account can return, with its resting right.
    await _menu(tester, '4');
    expect(find.text('Wieder freigeben'), findsOneWidget);
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();
    expect(_inRow('blocked', 'Konto ohne Person'), findsOneWidget);
    expect(_inRow('blocked', 'Mitglied · ruht'), findsNothing);
    await _menu(tester, 'blocked');
    expect(find.text('Wieder freigeben'), findsNothing);
    expect(find.text('Konto löschen'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a failed reload keeps the last list visible', (tester) async {
    final server = TestServer();
    var fail = false;
    server.override = (request) {
      if (!request.url.path.contains('/admin/accounts')) return null;
      return Future.value(
        fail
            ? jsonResponse({'error': 'Server nicht erreichbar.'}, 503)
            : jsonResponse(fixture()),
      );
    };
    await _pump(tester, server, (c) => AccountsAdminScreen(controller: c));
    expect(find.text('Personen & Zugänge'), findsOneWidget);
    // Four people; the waiting registration stands apart on top.
    expect(_rows, findsNWidgets(4));
    expect(find.text('Wartet auf Zuordnung (1)'), findsOneWidget);
    expect(find.text('Drehbuchrollen (4)'), findsNothing);
    fail = true;
    await tester.tap(find.byTooltip('Aktualisieren'));
    await tester.pumpAndSettle();
    expect(_rows, findsNWidgets(4));
    expect(find.byKey(const ValueKey('access-not-loaded')), findsNothing);
    expect(find.byType(SnackBar), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a person far down the list is scrolled to and highlighted', (
    tester,
  ) async {
    final server = TestServer();
    final data = jsonMap(jsonDecode(jsonEncode(fixture())));
    (data['members'] as List).addAll([
      for (var i = 10; i < 50; i++)
        {'id': i, 'name': 'Person $i', 'active': true},
      {'id': 99, 'name': 'Zora Zuletzt', 'active': true},
    ]);
    _serve(server, data, []);
    await _pump(
      tester,
      server,
      (c) => AccountsAdminScreen(controller: c, initialPersonId: 99),
      size: const Size(400, 900),
    );
    expect(find.text('Zora Zuletzt').hitTestable(), findsOneWidget);
    expect(
      tester
          .widget<AccessRow>(find.byKey(const ValueKey('access-entry-99')))
          .focused,
      isTrue,
    );
    expect(
      tester.widgetList<AccessRow>(_rows).where((r) => r.focused).length,
      1,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a registration push highlights the waiting account', (
    tester,
  ) async {
    final server = TestServer();
    _serve(server, jsonMap(jsonDecode(jsonEncode(fixture()))), []);
    await _pump(
      tester,
      server,
      (c) => AccountsAdminScreen(
        controller: c,
        initialStatus: 'waiting',
        initialUid: 'new',
      ),
    );
    // The former waiting filter shows the whole list; the registration is
    // highlighted in the block on top.
    expect(_rows, findsNWidgets(4));
    expect(tester.widget<ChoiceChip>(_chip('Alle')).selected, isTrue);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('access-waiting')),
        matching: find.byKey(const ValueKey('access-entry-new')),
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<AccessRow>(find.byKey(const ValueKey('access-entry-new')))
          .focused,
      isTrue,
    );
    expect(_inRow('new', 'Prüfen & verknüpfen'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  for (final (view, filter, label, count) in [
    // Waiting registrations always show on top, so no filter is needed.
    ('accounts', 'pending', 'Alle', 4),
    ('accounts', 'approved', 'Freigegeben', 1),
    // The rarer states are in the filter sheet.
    ('accounts', 'suspended', 'Filter (1)', 1),
    ('accounts', 'rejected', 'Filter (1)', 0),
    ('people', 'linked', 'Freigegeben', 1),
    ('people', 'unlinked', 'Ohne Konto', 2),
    ('people', 'all', 'Alle', 4),
  ]) {
    testWidgets('the former view $view/$filter opens the filter "$label"', (
      tester,
    ) async {
      final server = TestServer();
      _serve(server, jsonMap(jsonDecode(jsonEncode(fixture()))), []);
      await _pump(
        tester,
        server,
        (c) => AccountsAdminScreen(
          controller: c,
          initialView: view,
          initialFilter: filter,
        ),
      );
      expect(_rows, findsNWidgets(count));
      if (label.startsWith('Filter')) {
        expect(find.widgetWithText(ActionChip, label), findsOneWidget);
      } else {
        expect(tester.widget<ChoiceChip>(_chip(label)).selected, isTrue);
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('the former roles view opens the script roles', (tester) async {
    final server = TestServer();
    var loads = 0;
    server.override = (request) {
      if (request.url.path.contains('/admin/accounts')) loads++;
      return null;
    };
    await _pump(
      tester,
      server,
      (c) => AccountsAdminScreen(
        controller: c,
        initialView: 'roles',
        initialFilter: 'unassigned',
      ),
    );
    // They live in "Produktionen & Besetzung" now and need no account list.
    expect(find.byType(ScriptRolesScreen), findsOneWidget);
    expect(tester.widget<ChoiceChip>(_chip('Ohne Besetzung')).selected, isTrue);
    expect(loads, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('further filters combine and reset together with the search', (
    tester,
  ) async {
    final server = TestServer();
    server.data['personRoles'] = [
      {'id': 'role-3', 'name': 'Technik'},
    ];
    final data = _crowd();
    for (final m in (data['members'] as List).cast<JsonMap>()) {
      if (intValue(m['id']) != 2) m['roleIds'] = ['role-3'];
    }
    _serve(server, data, []);
    await _pump(tester, server, (c) => AccountsAdminScreen(controller: c));
    expect(_rows, findsNWidgets(14));
    await _filter(tester, 'role-role-3');
    expect(find.text('Filter (1)'), findsOneWidget);
    expect(_rows, findsNWidgets(13));
    await tester.enterText(find.byType(TextField), 'Alex');
    await tester.pumpAndSettle();
    expect(_rows, findsOneWidget);
    // Names of person roles are found as well.
    await tester.enterText(find.byType(TextField), 'technik');
    await tester.pumpAndSettle();
    expect(_rows, findsNWidgets(13));
    await tester.tap(find.text('Zurücksetzen'));
    await tester.pumpAndSettle();
    expect(_rows, findsNWidgets(14));
    expect(find.text('Filter'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '',
    );

    // Filters that find nobody say so and lead back.
    await _filter(tester, 'status-suspended');
    await tester.tap(_chip('Freigegeben'));
    await tester.pumpAndSettle();
    expect(_rows, findsNothing);
    expect(find.text('Nichts gefunden'), findsOneWidget);
    // The waiting registration stays on top, whatever the filters say.
    expect(find.text('Wartet auf Zuordnung (1)'), findsOneWidget);
    await tester.tap(find.text('Zurücksetzen'));
    await tester.pumpAndSettle();
    expect(_rows, findsNWidgets(14));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the own row only links to the person', (tester) async {
    final server = TestServer()..userId = 'admin';
    _features(server, ['accountRole', 'accountPermissions']);
    _serve(server, jsonMap(jsonDecode(jsonEncode(fixture()))), []);
    await _pump(tester, server, (c) => AccountsAdminScreen(controller: c));
    expect(_inRow('1', 'Du'), findsOneWidget);
    await _menu(tester, '1');
    expect(find.byKey(const ValueKey('account-person-edit-1')), findsOneWidget);
    expect(find.text('Rechte bearbeiten…'), findsNothing);
    expect(find.text('Zugang sperren'), findsNothing);
    expect(find.text('Konto löschen'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('waiting registrations stay on top, inactive people at the end', (
    tester,
  ) async {
    final server = TestServer();
    _serve(server, _crowd(), []);
    await _pump(tester, server, (c) => AccountsAdminScreen(controller: c));
    final block = find.byKey(const ValueKey('access-waiting'));
    expect(
      find.descendant(of: block, matching: find.text('Prüfen & verknüpfen')),
      findsOneWidget,
    );
    double top(Finder f) => tester.getTopLeft(f).dy;
    expect(top(block), lessThan(top(find.byType(TextField))));
    // A search narrows the list below, never the block.
    await tester.enterText(find.byType(TextField), 'Alex');
    await tester.pumpAndSettle();
    expect(_rows, findsOneWidget);
    expect(find.byKey(const ValueKey('access-entry-new')), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();

    // Kim is inactive and comes last, under a heading of her own.
    final kim = find.byKey(const ValueKey('access-entry-4'));
    for (final row in tester.widgetList<AccessRow>(_rows)) {
      if (row.entry.personId == 4) continue;
      expect(top(find.byWidget(row)), lessThan(top(kim)));
    }
    // The filter above the list has the same name.
    expect(top(find.text('Inaktiv').last), lessThan(top(kim)));
    expect(
      top(find.text('Inaktiv').last),
      greaterThan(top(find.byType(TextField))),
    );
    await tester.enterText(find.byType(TextField), 'Kim');
    await tester.pumpAndSettle();
    expect(_rows, findsOneWidget);
    expect(kim, findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a waiting registration is one tap away from its approval', (
    tester,
  ) async {
    final server = TestServer();
    _serve(server, _crowd(), []);
    await _pump(
      tester,
      server,
      (c) => AccountsAdminScreen(controller: c),
      size: const Size(390, 844),
    );
    // The whole row, not only the words "Prüfen & verknüpfen".
    await tester.tap(_inRow('new', 'Sam').hitTestable());
    await tester.pumpAndSettle();
    expect(find.byType(AccountApprovalScreen), findsOneWidget);
    expect(
      tester
          .widget<AccountApprovalScreen>(find.byType(AccountApprovalScreen))
          .account['uid'],
      'new',
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    // Its menu still deletes the account, after the same question.
    await _menu(tester, 'new');
    await tester.tap(find.text('Konto löschen'));
    await tester.pumpAndSettle();
    expect(find.text('Konto löschen?'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a row opens the person; the button creates one', (tester) async {
    final server = TestServer();
    _serve(server, jsonMap(jsonDecode(jsonEncode(fixture()))), []);
    await _pump(tester, server, (c) => AccountsAdminScreen(controller: c));
    await tester.tap(_inRow('1', 'Alex'));
    await tester.pumpAndSettle();
    expect(find.text('Person bearbeiten'), findsOneWidget);
    expect(find.byType(PersonAccessSection), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    // Wide screens have the button in the app bar.
    await tester.tap(find.widgetWithText(FilledButton, 'Person anlegen'));
    await tester.pumpAndSettle();
    expect(find.byType(MemberEditorScreen), findsOneWidget);
    expect(
      tester.widget<MemberEditorScreen>(find.byType(MemberEditorScreen)).member,
      isNull,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final size in const [Size(390, 844), Size(320, 568)]) {
    for (final gestureBar in [0.0, 34.0]) {
      testWidgets('the create button covers no row at the end of the list at '
          '${size.width} px with $gestureBar px below', (tester) async {
        tester.view.padding = FakeViewPadding(bottom: gestureBar);
        tester.view.viewPadding = FakeViewPadding(bottom: gestureBar);
        final server = TestServer();
        _serve(server, _crowd(), []);
        await _pump(
          tester,
          server,
          (c) => AccountsAdminScreen(controller: c),
          size: size,
        );
        final position = tester
            .state<ScrollableState>(
              find
                  .descendant(
                    of: find.byType(CustomScrollView),
                    matching: find.byType(Scrollable),
                  )
                  .first,
            )
            .position;
        while (position.pixels < position.maxScrollExtent) {
          position.jumpTo(position.maxScrollExtent);
          await tester.pumpAndSettle();
        }
        final last = tester.getRect(_rows.last);
        final button = tester.getRect(find.byType(FloatingActionButton));
        expect(last.bottom, lessThanOrEqualTo(button.top));
        await _menu(tester, '4');
        expect(find.text('Konto löschen'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }

  testWidgets('without the account list the people stay editable', (
    tester,
  ) async {
    final server = TestServer();
    server.override = (request) => request.url.path.contains('/admin/accounts')
        ? Future.value(jsonResponse({'error': 'Server nicht erreichbar.'}, 503))
        : null;
    final controller = await _pump(
      tester,
      server,
      (c) => AccountsAdminScreen(controller: c),
    );
    expect(find.text('Zugänge nicht geladen'), findsOneWidget);
    // The people come from the app's own data, without access details.
    final person = controller.memberRecords.firstWhere(
      (m) => m['active'] != false,
    );
    final row = find.byKey(ValueKey('access-entry-${person['id']}'));
    expect(row, findsOneWidget);
    // No filters that need the accounts.
    expect(_chip('Alle'), findsOneWidget);
    expect(find.byType(ChoiceChip), findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.text('Kein Konto')),
      findsNothing,
    );
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('Person bearbeiten'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}

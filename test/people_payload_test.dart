import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/accounts/accounts.dart';
import 'package:theater_app/features/casting/casting.dart';
import 'package:theater_app/features/ensemble/ensemble.dart';
import 'package:theater_app/features/productions/productions.dart';

import 'account_roster_test.dart' show accessFixture;
import 'app_controller_test.dart' show TestServer, jsonResponse, signIn;
import 'casting_test.dart' show castingServer, mainId;

// Everything these pages send to the server, literally. The same file passes
// on the screens before their redesign: only the way there changed.

/// Records every changing request as [method, path, body].
List<List<Object?>> _record(TestServer server) {
  final sent = <List<Object?>>[];
  final inner = server.override;
  server.override = (request) {
    final path = request.url.path
        .split('/v1')
        .last
        .replaceFirst(RegExp(r'/$'), '');
    if (request.method != 'GET' &&
        (path == '/actions' || path.startsWith('/admin/'))) {
      sent.add([request.method, path, jsonDecode(request.body)]);
    }
    return inner?.call(request);
  };
  return sent;
}

/// Serves [data] as the account list and accepts every change.
void _serveAccounts(TestServer server, JsonMap data) {
  server.data['capabilities'] = {
    'features': [
      'accountRole',
      'accountPermissions',
      'accountPasswordResetLink',
    ],
  };
  server.override = (request) {
    final path = request.url.path.replaceFirst(RegExp(r'/$'), '');
    if (!path.contains('/admin/accounts')) return null;
    if (path.endsWith('/admin/accounts')) {
      return Future.value(jsonResponse(data));
    }
    return Future.value(
      jsonResponse({'ok': true, 'link': 'https://auth.example.test/reset'}),
    );
  };
}

Future<AppController> _pump(
  WidgetTester tester,
  TestServer server,
  Widget Function(AppController) screen,
) async {
  // A phone, tall enough that lazily built rows all exist.
  tester.view.physicalSize = const Size(430, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = server.controller();
  addTearDown(controller.dispose);
  await signIn(controller);
  await tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.build(Brightness.light),
      home: Navigator(
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => screen(controller)),
              ),
              child: const Text('Öffnen'),
            ),
          ),
        ),
      ),
    ),
  );
  await _tap(tester, find.text('Öffnen'));
  return controller;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _menu(WidgetTester tester, String key, String item) async {
  await _tap(
    tester,
    find.descendant(
      of: find.byKey(ValueKey('access-entry-$key')),
      matching: find.byTooltip('Zugang verwalten'),
    ),
  );
  await _tap(tester, find.text(item));
}

Finder _field(String label) => find.ancestor(
  of: find.textContaining(label),
  matching: find.byType(TextField),
);

JsonMap _member(TestServer server, int id) => jsonList(
  server.data['members'],
).map(jsonMap).firstWhere((m) => m['id'] == id);

JsonMap _production(AppController c, [String id = mainId]) =>
    c.productionRecords.firstWhere((p) => p['id'] == id);

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  testWidgets('saving a person', (tester) async {
    final server = TestServer();
    _serveAccounts(server, {'accounts': <Object>[]});
    final sent = _record(server);
    await _pump(
      tester,
      server,
      (c) => MemberEditorScreen(
        controller: c,
        member: {..._member(server, 4), 'version': 7},
      ),
    );
    await tester.enterText(_field('Name'), 'Kim Neu');
    await _tap(tester, find.widgetWithText(FilterChip, 'Technik'));
    await _tap(tester, find.widgetWithText(FilterChip, 'Regie'));
    await _tap(tester, find.text('Aktives Mitglied'));
    await _tap(tester, find.widgetWithText(FilledButton, 'Speichern'));
    expect(sent, [
      [
        'POST',
        '/actions',
        {
          'action': 'member.save',
          'id': 4,
          'version': 7,
          'name': 'Kim Neu',
          'active': false,
          'roleIds': ['role-3'],
        },
      ],
    ]);
  });

  testWidgets('creating a person', (tester) async {
    final server = TestServer();
    final sent = _record(server);
    await _pump(tester, server, (c) => MemberEditorScreen(controller: c));
    await tester.enterText(_field('Name'), 'Nora');
    await _tap(tester, find.widgetWithText(FilledButton, 'Speichern'));
    expect(sent, [
      [
        'POST',
        '/actions',
        {
          'action': 'member.save',
          'id': null,
          'version': 1,
          'name': 'Nora',
          'active': true,
          'roleIds': <String>[],
        },
      ],
    ]);
  });

  testWidgets('saving, creating and archiving a production', (tester) async {
    final server = TestServer();
    final sent = _record(server);
    await _pump(
      tester,
      server,
      (c) => ProductionEditorScreen(
        controller: c,
        production: {..._production(c), 'version': 3},
      ),
    );
    await tester.enterText(_field('Untertitel'), 'Neu gefasst');
    await _tap(tester, find.widgetWithText(FilledButton, 'Speichern'));
    await tester.pumpWidget(const SizedBox());
    await _pump(
      tester,
      server,
      (c) => ProductionEditorScreen(controller: c, production: _production(c)),
    );
    await _tap(tester, find.text('Ins Archiv verschieben'));
    await _tap(tester, find.widgetWithText(FilledButton, 'Archivieren'));
    await tester.pumpWidget(const SizedBox());
    await _pump(tester, server, (c) => ProductionEditorScreen(controller: c));
    await tester.enterText(
      find.widgetWithText(TextField, 'Titel').first,
      'Sommernacht',
    );
    await tester.pumpAndSettle();
    await _tap(tester, find.widgetWithText(FilledButton, 'Produktion anlegen'));
    expect(sent.map((s) => s[2]), [
      {
        'action': 'production.save',
        'id': mainId,
        'version': 3,
        'title': 'Wenn das Licht angeht',
        'subtitle': 'Neu gefasst',
      },
      {
        'action': 'production.archive',
        'id': mainId,
        'version': 1,
        'archived': true,
      },
      {
        'action': 'production.save',
        'id': null,
        'version': 1,
        'title': 'Sommernacht',
        'subtitle': '',
      },
    ]);
  });

  testWidgets('roles of people', (tester) async {
    final server = TestServer();
    server.data['personRoles'] = [
      {'id': 'role-free', 'name': 'Maske', 'version': 2},
    ];
    final sent = _record(server);
    await _pump(tester, server, (c) => RolesAdminScreen(controller: c));
    await _tap(tester, find.text('Rolle anlegen'));
    await tester.enterText(find.byType(TextField), 'Licht');
    await tester.pumpAndSettle();
    await _tap(tester, find.widgetWithText(FilledButton, 'Speichern'));
    await _tap(tester, find.text('Maske'));
    await tester.enterText(find.byType(TextField), 'Haare');
    await tester.pumpAndSettle();
    await _tap(tester, find.widgetWithText(FilledButton, 'Speichern'));
    await _tap(tester, find.byTooltip('Rolle verwalten'));
    await _tap(tester, find.text('Entfernen'));
    await _tap(tester, find.widgetWithText(FilledButton, 'Entfernen'));
    expect(sent.map((s) => s[2]), [
      {
        'action': 'personRole.save',
        'id': null,
        'version': null,
        'name': 'Licht',
      },
      {
        'action': 'personRole.save',
        'id': 'role-free',
        'version': 2,
        'name': 'Haare',
      },
      {'action': 'personRole.delete', 'id': 'role-free', 'version': 2},
    ]);
  });

  testWidgets('casting, direction and team', (tester) async {
    final server = castingServer();
    final sent = _record(server);
    await _pump(
      tester,
      server,
      (c) => CastingScreen(controller: c, productionId: mainId),
    );
    Finder key(String key) => find.byKey(ValueKey(key));
    await _tap(tester, key('casting-role-OSKAR'));
    await _tap(tester, find.text('Kim Kulisse').last);
    await _tap(tester, key('casting-accept-MIRA'));
    await _tap(tester, key('casting-add-director'));
    await _tap(tester, find.text('Robin Spielmann').last);
    await _tap(
      tester,
      find.byTooltip('Robin Spielmann aus der Regie entfernen'),
    );
    await _tap(tester, key('casting-add-team'));
    await _tap(tester, find.text('Sam Vorhang').last);
    await _tap(tester, key('casting-team-5'));
    await _tap(tester, find.widgetWithText(ActionChip, 'Ton'));
    await _tap(tester, find.byTooltip('Sam Vorhang aus dem Team entfernen'));
    for (final [_, _, body] in sent) {
      expect(jsonMap(body)['action'], 'production.cast');
      expect(jsonMap(body)['id'], mainId);
      expect(jsonMap(body).keys, ['action', 'id', 'changes']);
    }
    expect(sent.map((s) => jsonList(jsonMap(s[2])['changes']).single), [
      {'kind': 'role', 'roleId': 'OSKAR', 'personId': 4, 'previous': null},
      {'kind': 'role', 'roleId': 'MIRA', 'personId': 5, 'previous': null},
      {'kind': 'director', 'personId': 2, 'on': true},
      {'kind': 'director', 'personId': 2, 'on': false},
      {'kind': 'member', 'personId': 5, 'on': true},
      {'kind': 'member', 'personId': 5, 'function': 'Ton'},
      {'kind': 'member', 'personId': 5, 'on': false},
    ]);
  });

  testWidgets('people of an ensemble', (tester) async {
    final server = castingServer();
    final sent = _record(server);
    await _pump(
      tester,
      server,
      (c) => EnsemblesAdminScreen(controller: c, productionId: mainId),
    );
    await _tap(tester, find.byKey(const ValueKey('ensemble-add')));
    await _tap(tester, find.text('Robin Spielmann').last);
    await _tap(tester, find.byKey(const ValueKey('ensemble-remove-3')));
    expect(sent.map((s) => s[2]), [
      {
        'action': 'production.cast',
        'id': mainId,
        'changes': [
          {'kind': 'member', 'personId': 2, 'on': true, 'notify': true},
        ],
      },
      {
        'action': 'production.cast',
        'id': mainId,
        'changes': [
          {'kind': 'member', 'personId': 3, 'on': false},
        ],
      },
    ]);
  });

  testWidgets('approving for a person who was not suggested', (tester) async {
    final server = TestServer();
    _serveAccounts(server, {'accounts': <Object>[]});
    final sent = _record(server);
    final account = {
      'uid': 'new',
      'name': 'Nora Neu',
      'email': 'nora@example.test',
      'status': 'pending',
      'identityReady': true,
      'version': 5,
    };
    await _pump(
      tester,
      server,
      (c) => AccountApprovalScreen(
        controller: c,
        account: account,
        accounts: [account],
      ),
    );
    final other = find.text('Andere Person wählen …');
    if (other.evaluate().isNotEmpty) await _tap(tester, other);
    await _tap(tester, find.text('Kim Kulisse'));
    await _tap(
      tester,
      find.byKey(const ValueKey('approval-permission-events')),
    );
    await _tap(
      tester,
      find.widgetWithText(FilledButton, 'Verknüpfen & freigeben'),
    );
    expect(sent, [
      [
        'POST',
        '/actions',
        {
          'action': 'account.approve',
          'uid': 'new',
          'version': 5,
          'personId': 4,
          'role': 'member',
          'permissions': ['events'],
        },
      ],
    ]);
  });

  testWidgets('access of people and accounts', (tester) async {
    final server = TestServer();
    _serveAccounts(server, accessFixture());
    final sent = _record(server);
    await _pump(tester, server, (c) => AccountsAdminScreen(controller: c));
    await _menu(tester, '5', 'Passwort-Link erzeugen…');
    await _tap(tester, find.text('Link erzeugen'));
    await _tap(tester, find.text('Schließen'));
    await _menu(tester, '5', 'Rechte bearbeiten…');
    await _tap(tester, find.byKey(const ValueKey('rights-admin')));
    await _tap(tester, find.widgetWithText(FilledButton, 'Speichern'));
    await _tap(tester, find.widgetWithText(FilledButton, 'Admin-Rechte geben'));
    await _menu(tester, '5', 'Zugang sperren');
    await _tap(tester, find.widgetWithText(FilledButton, 'Sperren'));
    await _menu(tester, '5', 'Konto löschen');
    await _tap(tester, find.widgetWithText(FilledButton, 'Löschen'));
    expect(sent, [
      [
        'POST',
        '/admin/accounts/dana/password-reset-link',
        {'version': 4},
      ],
      [
        'POST',
        '/actions',
        {
          'action': 'account.role',
          'uid': 'dana',
          'version': 4,
          'role': 'admin',
          // An admin has every right by role; `known` tells the server which
          // ones the app has decided about.
          'permissions': <Object>[],
          'known': ['events'],
        },
      ],
      [
        'POST',
        '/actions',
        {
          'action': 'account.status',
          'uid': 'dana',
          'version': 4,
          'status': 'suspended',
        },
      ],
      [
        'DELETE',
        '/admin/accounts/dana',
        {'version': 4},
      ],
    ]);
  });
}

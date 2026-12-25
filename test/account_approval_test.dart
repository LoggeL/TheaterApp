import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/accounts/accounts.dart';
import 'package:theater_app/features/ensemble/ensemble.dart';
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show TestServer, jsonResponse, signIn;

const _people = [
  TheaterMember(id: 1, name: 'Alex Bühnenfreund'),
  TheaterMember(id: 2, name: 'Sam Vorhang'),
  TheaterMember(id: 3, name: 'Sam Vorang'),
  TheaterMember(id: 4, name: 'Kim Kulisse'),
];

JsonMap _account(String name) => {
  'uid': 'new',
  'name': name,
  'email': 'neu@example.test',
  'status': 'pending',
  'identityReady': true,
  'emailVerified': true,
  'version': 1,
};

Future<void> _pumpApproval(
  WidgetTester tester,
  TestServer server,
  JsonMap account, {
  List<JsonMap> accounts = const [],
}) async {
  tester.view.physicalSize = const Size(900, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = server.controller();
  addTearDown(controller.dispose);
  await signIn(controller);
  await tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.build(Brightness.light),
      home: AccountApprovalScreen(
        controller: controller,
        account: account,
        accounts: [...accounts, account],
      ),
    ),
  );
  await tester.pumpAndSettle();
}

int? _selected(WidgetTester tester) =>
    tester.widget<RadioGroup<int>>(find.byType(RadioGroup<int>)).groupValue;

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  test('candidates are ranked by name similarity', () {
    expect(rankApprovalCandidates('Sam Vorhang', _people).map((m) => m.id), [
      2,
      3,
      1,
      4,
    ]);
    // Accents and case do not matter; a typo still ranks as similar.
    expect(rankApprovalCandidates('alex buehnenfreund', _people).first.id, 1);
    expect(rankApprovalCandidates('Kim Kulise', _people).first.id, 4);
    expect(uniqueExactMatch('Sam Vorhang', _people)?.id, 2);
    expect(uniqueExactMatch('Vorhang', _people), isNull);
    expect(
      uniqueExactMatch('Sam Vorhang', [
        ..._people,
        const TheaterMember(id: 9, name: 'Sam Vorhang'),
      ]),
      isNull,
    );
  });

  testWidgets('a unique exact match is preselected as suggestion and '
      'linked people are collapsed', (tester) async {
    final server = TestServer();
    await _pumpApproval(
      tester,
      server,
      _account('Sam Vorhang'),
      accounts: [
        {'uid': 'alex', 'personId': 1, 'status': 'approved'},
      ],
    );
    expect(_selected(tester), 5);
    expect(find.text('Vorschlag'), findsOneWidget);
    // The suggestion is listed first.
    final first = find.byType(RadioListTile<int>).first;
    expect(
      find.descendant(of: first, matching: find.text('Sam Vorhang')),
      findsOneWidget,
    );
    // The subtitle shows hint and roles only, never the member number, and
    // is left out instead of rendering an empty line.
    expect(find.textContaining('Mitglied Nr.'), findsNothing);
    for (final tile in tester.widgetList<RadioListTile<int>>(
      find.byType(RadioListTile<int>),
    )) {
      final subtitle = (tile.subtitle as Text?)?.data;
      if (subtitle == null) continue;
      expect(subtitle.trim(), isNotEmpty);
      expect(subtitle, isNot(startsWith('·')));
      expect(subtitle, isNot(endsWith('·')));
    }
    expect(find.text('Bereits verknüpft (1)'), findsOneWidget);
    expect(find.text('Alex Bühnenfreund'), findsNothing);
    await tester.tap(find.text('Bereits verknüpft (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Alex Bühnenfreund'), findsOneWidget);

    // Everyone without an account and a similar name is in the picker.
    expect(find.text('Kim Kulisse'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('approval-pick-person')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('Alex Bühnenfreund'),
      ),
      findsNothing,
    );
    await tester.tap(find.text('Kim Kulisse'));
    await tester.pumpAndSettle();
    expect(_selected(tester), 4);
    // The bar names who gets linked, with which rights.
    expect(
      find.descendant(
        of: find.byType(BottomActionBar),
        matching: find.text('Kim Kulisse'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a new person is prefilled with the account name and selected', (
    tester,
  ) async {
    final server = TestServer();
    server.override = (request) {
      if (!request.url.path.contains('/actions')) return null;
      final body = jsonMap(jsonDecode(request.body));
      server.actionBodies.add(body);
      if (body['action'] == 'member.save') {
        (server.data['members'] as List).add({
          'id': 42,
          'name': body['name'],
          'active': true,
        });
        return Future.value(jsonResponse({'ok': true, 'id': 42}));
      }
      return Future.value(jsonResponse({'ok': true}));
    };
    await _pumpApproval(tester, server, _account('Nora Neu'));
    expect(_selected(tester), isNull);
    expect(find.text('Vorschlag'), findsNothing);
    await tester.ensureVisible(find.text('Person anlegen'));
    await tester.tap(find.text('Person anlegen'));
    await tester.pumpAndSettle();
    expect(find.byType(MemberEditorScreen), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Nora Neu'), findsOneWidget);
    await tester.ensureVisible(find.text('Speichern'));
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(server.actionBodies.last['name'], 'Nora Neu');
    expect(find.byType(MemberEditorScreen), findsNothing);
    expect(_selected(tester), 42);
    expect(find.text('Person gespeichert.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('accounts without a supplied name can be linked after review', (
    tester,
  ) async {
    final server = TestServer();
    await _pumpApproval(tester, server, {
      ..._account('Sam Vorhang'),
      'nameProvided': false,
      'provider': 'google.com',
    });
    expect(find.text('Name laut Google-Konto'), findsOneWidget);
    expect(find.text('Name zur Zuordnung des Kontos'), findsNothing);
    expect(
      find.text(
        'Der Name stammt vom Google-Konto und wurde nicht selbst angegeben. '
        'Bitte prüfe die Zuordnung anhand der E-Mail-Adresse.',
      ),
      findsOneWidget,
    );
    expect(
      find.text('Diese Person muss noch einen Namen zur Zuordnung angeben.'),
      findsNothing,
    );
    final button = find.widgetWithText(FilledButton, 'Verknüpfen & freigeben');
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(server.actionBodies.last, {
      'action': 'account.approve',
      'uid': 'new',
      'version': 1,
      'personId': 5,
      'role': 'member',
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('a self-supplied name keeps the usual caption', (tester) async {
    await _pumpApproval(tester, TestServer(), _account('Nora Neu'));
    expect(find.text('Name zur Zuordnung des Kontos'), findsOneWidget);
    expect(find.textContaining('nicht selbst angegeben'), findsNothing);
  });

  test('the name source follows the sign-in provider', () {
    expect(accountNameSource('google.com'), 'Google-Konto');
    expect(accountNameSource('apple.com'), 'Apple-Konto');
    expect(accountNameSource('password'), 'Anmeldekonto');
    expect(accountNameSource(null), 'Anmeldekonto');
    expect(accountNameSource('example.org'), 'Anmeldekonto');
  });

  testWidgets('registrations without bot check are marked for admins', (
    tester,
  ) async {
    await _pumpApproval(tester, TestServer(), {
      ..._account('Neu Ohne'),
      'botCheck': 'missing',
    });
    expect(find.text('Ohne Botschutz'), findsOneWidget);
    expect(find.textContaining('Botschutz-Frage nicht'), findsOneWidget);
    for (final check in ['passed', null]) {
      await _pumpApproval(tester, TestServer(), {
        ..._account('Neu Mit'),
        'botCheck': check,
      });
      expect(find.text('Ohne Botschutz'), findsNothing);
      expect(find.text('Verdacht: Bot-Falle'), findsNothing);
    }
  });

  testWidgets('registrations caught by the bot trap are marked for admins', (
    tester,
  ) async {
    for (final (reason, notice) in [
      ('honeypot', 'unsichtbares Feld ausgefüllt'),
      ('fast', 'ungewöhnlich schnell abgeschickt'),
    ]) {
      await _pumpApproval(tester, TestServer(), {
        ..._account('Neu Bot'),
        'botCheck': 'trap',
        'botTrap': reason,
      });
      expect(find.text('Verdacht: Bot-Falle'), findsOneWidget);
      expect(find.text('Ohne Botschutz'), findsNothing);
      expect(find.textContaining(notice), findsOneWidget);
      expect(find.textContaining('keine Push-Nachricht'), findsOneWidget);
      // The approval itself stays as usual: people are never locked out.
      expect(
        find.widgetWithText(FilledButton, 'Verknüpfen & freigeben'),
        findsOneWidget,
      );
    }
  });

  testWidgets('the right "Termine verwalten" can be given with the approval', (
    tester,
  ) async {
    final server = TestServer();
    server.data['capabilities'] = {
      'features': ['accountPermissions'],
    };
    await _pumpApproval(tester, server, _account('Sam Vorhang'));
    final toggle = find.byKey(const ValueKey('approval-permission-events'));
    expect(toggle, findsOneWidget);
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    final button = find.widgetWithText(FilledButton, 'Verknüpfen & freigeben');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(server.actionBodies.last, {
      'action': 'account.approve',
      'uid': 'new',
      'version': 1,
      'personId': 5,
      'role': 'member',
      'permissions': ['events'],
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('"Drehbuch bearbeiten" is on offer where the server knows it', (
    tester,
  ) async {
    final script = find.byKey(const ValueKey('approval-permission-script'));
    final old = TestServer();
    old.data['capabilities'] = {
      'features': ['accountPermissions'],
    };
    await _pumpApproval(tester, old, _account('Sam Vorhang'));
    expect(script, findsNothing);

    final server = TestServer();
    server.data['capabilities'] = {
      'features': ['accountPermissions', 'scriptEditor'],
    };
    await tester.pumpWidget(const SizedBox());
    await _pumpApproval(tester, server, _account('Sam Vorhang'));
    expect(
      find.text('Drehbücher schreiben, Zeilen und Cues ändern'),
      findsOneWidget,
    );
    for (final right in [
      script,
      find.byKey(const ValueKey('approval-permission-events')),
    ]) {
      await tester.ensureVisible(right);
      await tester.tap(right);
      await tester.pumpAndSettle();
    }
    // The bar repeats what is about to be granted.
    expect(
      find.descendant(
        of: find.byType(BottomActionBar),
        matching: find.text(
          'Mitglied · Termine verwalten · Drehbuch bearbeiten',
        ),
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.widgetWithText(FilledButton, 'Verknüpfen & freigeben'),
    );
    await tester.pumpAndSettle();
    expect(server.actionBodies.last['permissions'], ['events', 'script']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('"Technik" is given with the approval, unless it is included', (
    tester,
  ) async {
    final server = TestServer();
    server.data['capabilities'] = {
      'features': ['accountPermissions', 'scriptEditor', 'cueEditing'],
    };
    await _pumpApproval(tester, server, _account('Sam Vorhang'));
    final cues = find.byKey(const ValueKey('approval-permission-cues'));
    final script = find.byKey(const ValueKey('approval-permission-script'));
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(script);
    expect(find.text('In „Drehbuch bearbeiten“ enthalten'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(cues).onChanged, isNull);
    await tap(script);
    await tap(cues);
    expect(find.text('Mitglied · Technik'), findsOneWidget);
    await tap(find.widgetWithText(FilledButton, 'Verknüpfen & freigeben'));
    expect(server.actionBodies.last['permissions'], ['cues']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('"Autor" is given with the approval, also to an admin', (
    tester,
  ) async {
    final server = TestServer();
    server.data['capabilities'] = {
      'features': ['accountPermissions', 'scriptEditor', 'storyShares'],
    };
    await _pumpApproval(tester, server, _account('Sam Vorhang'));
    final author = find.byKey(const ValueKey('approval-permission-author'));
    final script = find.byKey(const ValueKey('approval-permission-script'));
    await tester.ensureVisible(author);
    await tester.tap(author);
    await tester.pumpAndSettle();
    // It brings the script along.
    expect(tester.widget<SwitchListTile>(script).value, isTrue);
    expect(tester.widget<SwitchListTile>(script).onChanged, isNull);
    final role = find.byType(DropdownButtonFormField<String>);
    await tester.ensureVisible(role);
    await tester.tap(role);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Admin').last);
    await tester.pumpAndSettle();
    expect(script, findsNothing);
    expect(tester.widget<SwitchListTile>(author).value, isTrue);
    expect(find.text('Admin · Autor'), findsOneWidget);
    await tester.tap(
      find.widgetWithText(FilledButton, 'Verknüpfen & freigeben'),
    );
    await tester.pumpAndSettle();
    expect(server.actionBodies.last['role'], 'admin');
    expect(server.actionBodies.last['permissions'], ['author']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the access level is called "Rechte" next to the status', (
    tester,
  ) async {
    await _pumpApproval(tester, TestServer(), _account('Sam Vorhang'));
    expect(
      find.widgetWithText(DropdownButtonFormField<String>, 'Rechte'),
      findsOneWidget,
    );
    expect(find.text('Berechtigung'), findsNothing);
    expect(find.text('Wartet auf Freigabe'), findsOneWidget);
    expect(find.text('Ausstehend'), findsNothing);
  });

  testWidgets('admins and older servers get no rights switch', (tester) async {
    await _pumpApproval(tester, TestServer(), _account('Sam Vorhang'));
    expect(
      find.byKey(const ValueKey('approval-permission-events')),
      findsNothing,
    );
  });

  testWidgets('choosing Admin hides the rights switch and sends no rights', (
    tester,
  ) async {
    final server = TestServer();
    server.data['capabilities'] = {
      'features': ['accountPermissions'],
    };
    await _pumpApproval(tester, server, _account('Sam Vorhang'));
    final toggle = find.byKey(const ValueKey('approval-permission-events'));
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    final role = find.byType(DropdownButtonFormField<String>);
    await tester.ensureVisible(role);
    await tester.tap(role);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Admin').last);
    await tester.pumpAndSettle();
    expect(toggle, findsNothing);
    final button = find.widgetWithText(FilledButton, 'Verknüpfen & freigeben');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(server.actionBodies.last, {
      'action': 'account.approve',
      'uid': 'new',
      'version': 1,
      'personId': 5,
      'role': 'admin',
    });
    expect(tester.takeException(), isNull);
  });
}

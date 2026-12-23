import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/features/accounts/accounts.dart';
import 'package:theater_app/features/ensemble/ensemble.dart';

import 'app_controller_test.dart' show TestServer, signIn;

void main() {
  testWidgets(
    'members list says when nobody matches and links admins to management',
    (tester) async {
      final server = TestServer();
      server.data['members'] = [
        {'id': 1, 'name': 'Alex', 'active': true},
        {'id': 2, 'name': 'Kim', 'active': false},
      ];
      final controller = server.controller();
      await signIn(controller);
      await tester.pumpWidget(
        MaterialApp(
          theme: StageTheme.build(Brightness.light),
          home: MembersScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Niemand gefunden'), findsNothing);
      await tester.enterText(find.byType(TextField), 'Zoe');
      await tester.pumpAndSettle();
      expect(find.text('Niemand gefunden'), findsOneWidget);
      expect(find.textContaining('„Zoe“'), findsOneWidget);
      expect(find.textContaining('Inaktiv'), findsNothing);
      await tester.enterText(find.byType(TextField), 'ki');
      await tester.pumpAndSettle();
      expect(find.text('Niemand gefunden'), findsOneWidget);
      expect(find.textContaining('Inaktiv'), findsNothing);
      expect(find.text('Kim'), findsNothing);

      await tester.tap(find.byTooltip('Personen & Zugänge'));
      await tester.pumpAndSettle();
      expect(find.byType(AccountsAdminScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets('the list filters by task, together with the search', (
    tester,
  ) async {
    final server = TestServer();
    server.data['personRoles'] = [
      {'id': 'play', 'name': 'Schauspiel'},
      {'id': 'tech', 'name': 'Technik'},
      {'id': 'direct', 'name': 'Regie'},
    ];
    server.data['members'] = [
      {
        'id': 1,
        'name': 'Alex',
        'active': true,
        'roleIds': ['play', 'tech'],
      },
      {
        'id': 2,
        'name': 'Bo',
        'active': true,
        'roleIds': ['play'],
      },
      {'id': 3, 'name': 'Cem', 'active': true},
      {
        'id': 4,
        'name': 'Kim',
        'active': false,
        'roleIds': ['direct'],
      },
    ];
    final controller = server.controller();
    await signIn(controller);
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.light),
        home: MembersScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();
    Finder chip(String label) => find.widgetWithText(ChoiceChip, label);
    // Only tasks that somebody active has.
    expect(chip('Alle'), findsOneWidget);
    expect(chip('Regie'), findsNothing);
    await tester.tap(chip('Technik'));
    await tester.pumpAndSettle();
    expect(find.text('Alex'), findsOneWidget);
    expect(find.text('Bo'), findsNothing);
    expect(find.text('Cem'), findsNothing);

    await tester.enterText(find.byType(TextField), 'Bo');
    await tester.pumpAndSettle();
    expect(find.text('Niemand gefunden'), findsOneWidget);
    await tester.tap(find.byTooltip('Suche löschen'));
    await tester.tap(chip('Alle'));
    await tester.pumpAndSettle();
    expect(find.text('Cem'), findsOneWidget);

    // The filter gives way when the last person with that task leaves.
    await tester.tap(chip('Technik'));
    await tester.pumpAndSettle();
    (server.data['members'] as List).removeAt(0);
    await controller.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Bo'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
}

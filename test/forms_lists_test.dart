import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/forms/ui/form_editor_screen.dart';
import 'package:theater_app/features/forms/ui/form_submissions_screen.dart';
import 'package:theater_app/features/forms/ui/forms_admin_screen.dart';
import 'package:theater_app/shared/widgets.dart' show EmptyState;

import 'app_controller_test.dart' show TestServer, jsonResponse;
import 'editor_requests_test.dart' show openEditor;

JsonMap _template(String id, String title, {bool archived = false}) => {
  'id': id,
  'version': 3,
  'title': title,
  'description': '',
  'fields': [
    {'id': 'n', 'type': 'text', 'label': 'Name', 'required': true},
  ],
  'signatureRequired': id == 'a',
  'confirmationText': 'Alles stimmt.',
  'deleteAfter': null,
  'archived': archived,
};

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  TestServer server(Map<String, JsonMap> Function() lists) {
    final server = TestServer()
      ..data['capabilities'] = {
        'features': ['forms'],
      };
    server.override = (http.Request request) {
      for (final MapEntry(:key, :value) in lists().entries) {
        if (request.url.path.contains(key)) {
          return Future.value(jsonResponse(value));
        }
      }
      return null;
    };
    return server;
  }

  final templates = [
    _template('a', 'Probenfreizeit'),
    _template('b', 'Sommerfest', archived: true),
  ];

  Future<void> finish(WidgetTester tester, AppController controller) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  }

  testWidgets('forms are filtered by archive and archived from their menu', (
    tester,
  ) async {
    final backend = server(
      () => {
        '/forms/templates': {'templates': templates},
      },
    );
    final controller = await openEditor(
      tester,
      backend,
      (c) => FormsAdminScreen(controller: c),
    );
    await tester.pumpAndSettle();
    expect(find.text('Probenfreizeit'), findsOneWidget);
    expect(find.text('1 Feld · mit Unterschrift'), findsOneWidget);
    expect(find.text('Sommerfest'), findsNothing);
    await tester.tap(find.byTooltip('Formular verwalten'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archivieren'));
    await tester.pumpAndSettle();
    expect(find.text('Formular archivieren?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Archivieren'));
    await tester.pumpAndSettle();
    expect(backend.actionBodies.single, {
      'action': 'form.archive',
      'id': 'a',
      'version': 3,
      'archived': true,
    });

    await tester.tap(find.widgetWithText(ChoiceChip, 'Archiviert'));
    await tester.pumpAndSettle();
    expect(find.text('Probenfreizeit'), findsNothing);
    expect(find.text('1 Feld · Archiviert'), findsOneWidget);
    await tester.tap(find.byTooltip('Formular verwalten'));
    await tester.pumpAndSettle();
    expect(find.text('Wieder verwenden'), findsOneWidget);
    await tester.tap(find.text('Bearbeiten'));
    await tester.pumpAndSettle();
    expect(find.byType(FormEditorScreen), findsOneWidget);
    await finish(tester, controller);
  });

  testWidgets('choosing a form offers those in use and hands it over', (
    tester,
  ) async {
    JsonMap? chosen;
    final controller = await openEditor(
      tester,
      server(
        () => {
          '/forms/templates': {'templates': templates},
        },
      ),
      (c) => Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => chosen = await Navigator.of(context).push(
              MaterialPageRoute<JsonMap>(
                builder: (_) =>
                    FormsAdminScreen(controller: c, selectMode: true),
              ),
            ),
            child: const Text('Wählen'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Wählen'));
    await tester.pumpAndSettle();
    expect(find.text('Formular auswählen'), findsOneWidget);
    expect(find.text('Sommerfest'), findsNothing);
    expect(find.byType(ChoiceChip), findsNothing);
    await tester.tap(find.text('Probenfreizeit'));
    await tester.pumpAndSettle();
    expect(chosen?['id'], 'a');
    await finish(tester, controller);
  });

  testWidgets('a new form starts empty or from the rehearsal weekend', (
    tester,
  ) async {
    final controller = await openEditor(
      tester,
      server(
        () => {
          '/forms/templates': {'templates': <Object>[]},
        },
      ),
      (c) => FormsAdminScreen(controller: c),
    );
    await tester.pumpAndSettle();
    expect(find.text('Noch keine Formulare'), findsOneWidget);
    await tester.tap(find.text('Formular erstellen').first);
    await tester.pumpAndSettle();
    expect(find.text('Probenfreizeit'), findsOneWidget);
    await tester.tap(find.text('Leeres Formular'));
    await tester.pumpAndSettle();
    expect(find.byType(FormEditorScreen), findsOneWidget);
    await finish(tester, controller);
  });

  testWidgets('forms that did not load can be loaded again', (tester) async {
    var fail = true;
    final backend = TestServer();
    backend.override = (request) =>
        !request.url.path.contains('/forms/templates')
        ? null
        : fail
        ? Future.value(http.Response(jsonEncode({'error': 'x'}), 500))
        : Future.value(jsonResponse({'templates': templates}));
    final controller = await openEditor(
      tester,
      backend,
      (c) => FormsAdminScreen(controller: c),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('brauchst du eine Verbindung'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('Erneut versuchen'));
    await tester.pumpAndSettle();
    expect(find.text('Probenfreizeit'), findsOneWidget);
    await finish(tester, controller);
  });

  final submissions = {
    '/submissions': {
      'submissions': [
        for (final (i, name) in [
          'Ada',
          'Björn',
          'Clara',
          'Dora',
          'Emil',
          'Fritz',
          'Greta',
          'Hanna',
          'Ida',
          'Jonas',
        ].indexed)
          {
            'id': 's$i',
            'personId': 100 + i,
            'personName': name,
            'submittedAt': '2026-10-2${i % 9}T12:00:00',
          },
      ],
    },
  };

  testWidgets('submissions can be searched by name', (tester) async {
    final controller = await openEditor(
      tester,
      server(() => submissions),
      (c) => FormSubmissionsScreen(controller: c, messageId: 'm'),
    );
    await tester.pumpAndSettle();
    expect(find.text('10 abgegeben'), findsOneWidget);
    expect(find.text('20.10.2026, 12:00'), findsNWidgets(2));
    await tester.enterText(find.byType(TextField), 'bjo');
    await tester.pumpAndSettle();
    expect(find.text('Björn'), findsOneWidget);
    expect(find.text('Clara'), findsNothing);
    await finish(tester, controller);
  });

  testWidgets('both lists fit 320px at text size 2', (tester) async {
    for (final page in <Widget Function(AppController)>[
      (c) => FormsAdminScreen(controller: c),
      (c) => FormSubmissionsScreen(controller: c, messageId: 'm'),
    ]) {
      final controller = await openEditor(
        tester,
        server(
          () => {
            '/forms/templates': {'templates': templates},
            ...submissions,
          },
        ),
        page,
        size: const Size(320, 700),
        scale: 2,
      );
      await tester.pumpAndSettle();
      expect(find.byType(EmptyState), findsNothing);
      await finish(tester, controller);
    }
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/forms/domain/form_presets.dart';
import 'package:theater_app/features/forms/ui/form_editor_screen.dart';
import 'package:theater_app/features/forms/ui/widgets/form_field_list.dart';

import 'app_controller_test.dart' show TestServer;
import 'editor_requests_test.dart'
    show canSave, detailValue, enterField, openDetail, openEditor;

JsonMap _template([Map<String, dynamic> extra = const {}]) => {
  'id': 'f',
  'version': 2,
  'title': 'Anmeldung',
  'description': '',
  'fields': [
    {'id': 'n', 'type': 'text', 'label': 'Name', 'required': true},
    {
      'id': 'z',
      'type': 'choice',
      'label': 'Zimmer',
      'required': false,
      'options': ['Einzel', 'Doppel'],
    },
    {'id': 'd', 'type': 'date', 'label': 'Anreise', 'required': true},
  ],
  'signatureRequired': false,
  'confirmationText': 'Alles stimmt.',
  'deleteAfter': null,
  ...extra,
};

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  Future<(TestServer, AppController)> open(
    WidgetTester tester, {
    JsonMap? template,
    JsonMap? preset,
    Size size = const Size(1000, 6000),
    double scale = 1,
  }) async {
    final server = TestServer()
      ..data['capabilities'] = {
        'features': ['forms'],
      };
    final controller = await openEditor(
      tester,
      server,
      (c) => FormEditorScreen(
        controller: c,
        template: template,
        initialDefinition: preset,
        requireDescription: preset != null,
        requireDeleteAfter: preset != null,
      ),
      size: size,
      scale: scale,
    );
    return (server, controller);
  }

  Future<void> close(WidgetTester tester, AppController controller) async {
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  }

  List<String> labels(WidgetTester tester) => [
    for (final field
        in tester.widget<FormFieldList>(find.byType(FormFieldList)).fields)
      textValue(field['label']),
  ];

  Future<void> menu(WidgetTester tester, int field, String action) async {
    await tester.tap(find.byTooltip('Feld $field verschieben oder entfernen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(action));
    await tester.pumpAndSettle();
  }

  testWidgets('a new form names what is missing until it can be saved', (
    tester,
  ) async {
    final (_, controller) = await open(tester);
    expect(find.text('Noch fehlt: Formularname'), findsOneWidget);
    await enterField(tester, 'Formularname', 'Umfrage');
    expect(find.text('Noch fehlt: ein Feld'), findsOneWidget);
    await tester.tap(find.text('Feld hinzufügen'));
    await tester.pumpAndSettle();
    await enterField(tester, 'Frage oder Beschriftung', 'Name');
    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();
    expect(find.text('Felder (1)'), findsOneWidget);
    expect(find.text('Kurzer Text · Pflichtfeld'), findsOneWidget);
    expect(canSave(tester, 'Formular speichern'), isTrue);
    await enterField(tester, 'Bestätigung bei der Abgabe', ' ');
    expect(find.text('Noch fehlt: Bestätigung'), findsOneWidget);
    expect(canSave(tester, 'Formular speichern'), isFalse);
    await close(tester, controller);
  });

  testWidgets('fields are moved, removed and brought back', (tester) async {
    final (server, controller) = await open(tester, template: _template());
    expect(find.text('Keine Änderungen'), findsOneWidget);
    expect(find.text('Auswahl · Optional · Einzel / Doppel'), findsOneWidget);
    await menu(tester, 1, 'Nach unten');
    expect(labels(tester), ['Zimmer', 'Name', 'Anreise']);
    await menu(tester, 2, 'Nach oben');
    expect(labels(tester), ['Name', 'Zimmer', 'Anreise']);
    // Back where it was, so nothing changed.
    expect(find.text('Keine Änderungen'), findsOneWidget);

    await menu(tester, 2, 'Entfernen');
    expect(labels(tester), ['Name', 'Anreise']);
    expect(find.text('Entfernt: Zimmer'), findsOneWidget);
    // Nothing covers the save bar meanwhile.
    expect(find.byType(SnackBar), findsNothing);
    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    expect(labels(tester), ['Name', 'Zimmer', 'Anreise']);
    expect(find.text('Entfernt: Zimmer'), findsNothing);
    expect(find.text('Keine Änderungen'), findsOneWidget);

    // Dragged by the handle.
    final handle = tester.getCenter(find.byIcon(Icons.drag_indicator).last);
    final drag = await tester.startGesture(handle);
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 8; i++) {
      await drag.moveBy(const Offset(0, -30));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await drag.up();
    await tester.pumpAndSettle();
    expect(labels(tester).first, 'Anreise');

    server.actionStatus = 409;
    await tester.tap(find.text('Formular speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Termin inzwischen gesperrt'), findsOneWidget);
    expect(find.byType(FormEditorScreen), findsOneWidget);
    await close(tester, controller);
  });

  testWidgets('unusual settings are open from the start', (tester) async {
    final (_, controller) = await open(
      tester,
      template: _template({
        'signatureRequired': true,
        'deleteAfter': '2027-03-01',
      }),
    );
    expect(detailValue(tester, 'Beschreibung'), 'Keine');
    expect(detailValue(tester, 'Unterschrift'), 'Erforderlich');
    expect(find.text('Unterschrift erforderlich'), findsOneWidget);
    expect(detailValue(tester, 'Antworten löschen am'), '01.03.2027');
    await tester.tap(find.text('Löschdatum entfernen'));
    await tester.pumpAndSettle();
    expect(
      detailValue(tester, 'Antworten löschen am'),
      'Spätestens nach einem Jahr',
    );
    await close(tester, controller);
  });

  for (final (size, scale) in [
    (const Size(320, 700), 2.0),
    (const Size(1280, 800), 1.0),
  ]) {
    testWidgets('fits ${size.width.toInt()}px at text size $scale', (
      tester,
    ) async {
      final (_, controller) = await open(
        tester,
        preset: rehearsalWeekendPreset(),
        size: size,
        scale: scale,
      );
      await openDetail(tester, 'Unterschrift');
      await openDetail(tester, 'Antworten löschen am');
      expect(tester.takeException(), isNull);
      await close(tester, controller);
    });
  }
}

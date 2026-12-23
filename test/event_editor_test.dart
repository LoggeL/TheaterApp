import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/events/events.dart';
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show TestServer, signIn;
import 'editor_requests_test.dart' show chooseAudience, detailValue, openDetail;

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  /// Opens the editor as a route above a start page, so it can be left.
  Future<(TestServer, AppController)> open(
    WidgetTester tester, {
    TheaterEvent? Function(AppController)? event,
    void Function(TestServer)? prepare,
    Size size = const Size(1000, 2400),
    double scale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = TestServer();
    prepare?.call(server);
    final controller = server.controller();
    await signIn(controller);
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.light),
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          minScaleFactor: scale,
          maxScaleFactor: scale,
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => EventEditorScreen(
                      controller: controller,
                      event: event?.call(controller),
                    ),
                  ),
                ),
                child: const Text('öffnen'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('öffnen'));
    await tester.pumpAndSettle();
    return (server, controller);
  }

  FilledButton saveButton(WidgetTester tester) => tester.widget(
    find.ancestor(
      of: find.text('Termin speichern'),
      matching: find.byType(FilledButton),
    ),
  );

  testWidgets('event editor saves description and additional event type', (
    tester,
  ) async {
    final server = TestServer(), c = server.controller();
    await signIn(c);
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.light),
        home: EventEditorScreen(controller: c),
      ),
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Titel'),
      'Werkstatt',
    );
    // The type follows the title; the description comes after the invitees.
    final kind = find.byKey(const ValueKey('event-kind'));
    await tester.scrollUntilVisible(
      kind,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(kind);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Aufbau').last);
    await tester.tap(find.text('Aufbau').last);
    await tester.pumpAndSettle();
    await openDetail(tester, 'Beschreibung');
    await tester.enterText(
      find.widgetWithText(TextField, 'Beschreibung'),
      'Schraubendreher mitbringen',
    );
    await tester.pump();
    await tester.tap(find.text('Termin speichern'));
    await tester.pumpAndSettle();
    expect(server.actionBodies.last['type'], 'setup');
    expect(
      server.actionBodies.last['description'],
      'Schraubendreher mitbringen',
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('a title is required before saving', (tester) async {
    final (_, controller) = await open(tester);
    expect(saveButton(tester).onPressed, isNull);
    expect(find.text('Noch fehlt: Titel'), findsOneWidget);
    // No error before the field was touched.
    expect(find.text('Bitte einen Titel eingeben.'), findsNothing);
    final title = find.widgetWithText(TextField, 'Titel');
    await tester.enterText(title, 'Leseprobe');
    await tester.pump();
    expect(saveButton(tester).onPressed, isNotNull);
    expect(find.text('Noch fehlt: Titel'), findsNothing);
    await tester.enterText(title, '  ');
    await tester.pump();
    expect(find.text('Bitte einen Titel eingeben.'), findsOneWidget);
    expect(saveButton(tester).onPressed, isNull);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('unsaved input asks before it is thrown away', (tester) async {
    final (_, controller) = await open(tester);
    // An untouched form closes right away.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(EventEditorScreen), findsNothing);
    await tester.tap(find.text('öffnen'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Titel'), 'Fotos');
    await tester.pump();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Änderungen verwerfen?'), findsOneWidget);
    await tester.tap(find.text('Weiter bearbeiten'));
    await tester.pumpAndSettle();
    expect(find.byType(EventEditorScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Verwerfen'));
    await tester.pumpAndSettle();
    expect(find.byType(EventEditorScreen), findsNothing);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('saving confirms with a message and closes the editor', (
    tester,
  ) async {
    final (server, controller) = await open(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Titel'), 'Fotos');
    final save = find.text('Termin speichern');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(server.actionBodies.last['title'], 'Fotos');
    expect(find.byType(EventEditorScreen), findsNothing);
    expect(find.text('Termin gespeichert'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('offline saves say they are queued', (tester) async {
    final (server, controller) = await open(tester);
    server.offline = true;
    await tester.enterText(find.widgetWithText(TextField, 'Titel'), 'Fotos');
    final save = find.text('Termin speichern');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(
      find.text('Termin vorgemerkt – wird bei Verbindung übertragen.'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('a series occurrence says changes stay with it', (tester) async {
    late String id;
    final (_, controller) = await open(
      tester,
      event: (c) => c.events.firstWhere((e) => e.id == id),
      prepare: (server) {
        final event = (server.data['events'] as List)
            .cast<JsonMap>()
            .firstWhere((e) => e['slotPoolId'] == null);
        event['seriesId'] = 'series-1';
        id = event['id'] as String;
      },
    );
    expect(
      find.text('Teil einer Serie – Änderungen gelten nur für diesen Termin.'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  for (final flagged in [true, false]) {
    testWidgets(
      'a series occurrence ${flagged ? 'offers' : 'does not offer'} the '
      'whole series',
      (tester) async {
        late String id;
        final (server, controller) = await open(
          tester,
          event: (c) => c.events.firstWhere((e) => e.id == id),
          prepare: (server) {
            final event = (server.data['events'] as List)
                .cast<JsonMap>()
                .firstWhere((e) => e['slotPoolId'] == null);
            event['seriesId'] = 'series-1';
            id = event['id'] as String;
            if (flagged) {
              server.data['capabilities'] = {
                'features': ['seriesEdit', 'seriesManage'],
              };
            }
          },
        );
        final scope = find.byKey(const ValueKey('event-series-scope'));
        expect(scope, flagged ? findsOneWidget : findsNothing);
        // "Nur dieser Termin" is the default; saving asks nothing more.
        expect(
          find.text(
            'Teil einer Serie – Änderungen gelten nur für diesen Termin.',
          ),
          findsOneWidget,
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Titel'),
          'Neuer Titel',
        );
        final save = find.text('Termin speichern');
        await tester.ensureVisible(save);
        await tester.pumpAndSettle();
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(server.actionBodies.last.containsKey('series'), isFalse);
        expect(server.actionBodies.last['title'], 'Neuer Titel');
        expect(find.byType(EventEditorScreen), findsNothing);
        await tester.pumpWidget(const SizedBox());
        controller.dispose();
      },
    );
  }

  testWidgets('a selection without anybody is missing and never saved', (
    tester,
  ) async {
    final (server, controller) = await open(
      tester,
      prepare: (server) =>
          server.data['capabilities'] = {'pushConfigured': true},
    );
    await tester.enterText(find.widgetWithText(TextField, 'Titel'), 'Fotos');
    await tester.pump();
    expect(saveButton(tester).onPressed, isNotNull);
    await tester.tap(find.text('Auswahl'));
    await tester.pumpAndSettle();
    // Three empty lists would invite everyone.
    expect(find.text('Noch fehlt: Eingeladene'), findsOneWidget);
    expect(find.text('Noch niemand ausgewählt.'), findsOneWidget);
    expect(detailValue(tester, 'Push'), 'An');
    expect(saveButton(tester).onPressed, isNull);
    await tester.tap(find.text('Termin speichern'));
    await tester.pumpAndSettle();
    expect(server.actionBodies, isEmpty);

    await chooseAudience(tester, ['Technik']);
    expect(find.text('Noch fehlt: Eingeladene'), findsNothing);
    // Taking the last one away again must not mean everyone either.
    await tester.tap(find.byTooltip('Technik entfernen'));
    await tester.pumpAndSettle();
    expect(find.text('Noch fehlt: Eingeladene'), findsOneWidget);
    expect(saveButton(tester).onPressed, isNull);

    await chooseAudience(tester, ['Technik']);
    await tester.tap(find.text('Termin speichern'));
    await tester.pumpAndSettle();
    expect(server.actionBodies.single['roleIds'], ['role-3']);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('an event for everyone says so and stays for everyone', (
    tester,
  ) async {
    final (server, controller) = await open(
      tester,
      event: (c) => c.events.first,
      prepare: (server) {
        final event = (server.data['events'] as List).first as JsonMap;
        event.addAll({
          'roleIds': <String>[],
          'personIds': <int>[],
          'productionIds': <String>[],
        });
      },
    );
    final everyone = find.descendant(
      of: find.byType(AudienceField),
      matching: find.byType(SegmentedButton<bool>),
    );
    expect(tester.widget<SegmentedButton<bool>>(everyone).selected, {true});
    expect(find.textContaining('Erreicht 5 Personen'), findsOneWidget);
    // Looking at the selection and going back changes nothing.
    await tester.tap(find.text('Auswahl'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alle (5)'));
    await tester.pumpAndSettle();
    expect(find.text('Keine Änderungen'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Titel'), 'Neu');
    await tester.pump();
    await tester.tap(find.text('Termin speichern'));
    await tester.pumpAndSettle();
    final body = server.actionBodies.single;
    expect(
      [body['roleIds'], body['personIds'], body['productionIds']],
      [isEmpty, isEmpty, isEmpty],
    );
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('day and times are picked apart; the end may be another day', (
    tester,
  ) async {
    final (server, controller) = await open(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Titel'), 'Feier');
    Future<void> pickTime(String key, String hour, String minute) async {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.keyboard_outlined));
      await tester.pumpAndSettle();
      final fields = find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.at(0), hour);
      await tester.enterText(fields.at(1), minute);
      if (find.text('AM').evaluate().isNotEmpty) {
        await tester.tap(find.text(int.parse(hour) < 12 ? 'AM' : 'PM'));
      }
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    }

    // Another day keeps the times.
    await tester.tap(find.byKey(const ValueKey('event-date')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('26'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Samstag, 26. September 2026'), findsOneWidget);
    // One o'clock is before the begin, until it is the next day's.
    await pickTime('event-end', '1', '00');
    expect(saveButton(tester).onPressed, isNull);
    expect(
      find.text('Das Ende muss nach dem Beginn liegen.'),
      findsNWidgets(2),
    );
    await tester.tap(find.text('Endet am nächsten Tag'));
    await tester.pumpAndSettle();
    expect(find.text('01:00 · So 27.09.'), findsOneWidget);
    expect(
      detailValue(tester, 'Mehrere Tage'),
      'Endet am Sonntag, 27. September 2026',
    );
    // Any later day works as well.
    await openDetail(tester, 'Mehrere Tage');
    await tester.tap(find.byKey(const ValueKey('event-end-day')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('28'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Termin speichern'));
    await tester.pumpAndSettle();
    final body = server.actionBodies.single;
    expect(
      [body['startsAt'], body['endsAt']],
      [
        DateTime(2026, 9, 26, 19).toUtc().toIso8601String(),
        DateTime(2026, 9, 28, 1).toUtc().toIso8601String(),
      ],
    );
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('a refused save says why and keeps the input', (tester) async {
    final (server, controller) = await open(
      tester,
      event: (c) => c.events.first,
    );
    server.actionStatus = 409;
    final title = find.widgetWithText(TextField, 'Titel');
    await tester.enterText(title, 'Neuer Titel');
    await tester.pump();
    await tester.tap(find.text('Termin speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Termin inzwischen gesperrt'), findsOneWidget);
    expect(find.text('Erneut versuchen'), findsOneWidget);
    expect(tester.widget<TextField>(title).controller!.text, 'Neuer Titel');
    // It belongs to what was sent, not to further changes.
    await tester.enterText(title, 'Anderer Titel');
    await tester.pump();
    expect(find.text('Ungespeicherte Änderungen'), findsOneWidget);
    server.actionStatus = 200;
    await tester.tap(find.text('Termin speichern'));
    await tester.pumpAndSettle();
    expect(find.byType(EventEditorScreen), findsNothing);
    expect(server.actionBodies.last['title'], 'Anderer Titel');
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('settings that differ from the usual are open from the start', (
    tester,
  ) async {
    final (_, controller) = await open(
      tester,
      event: (c) => c.events.first,
      prepare: (server) {
        final event = (server.data['events'] as List).first as JsonMap;
        event.addAll({'locked': true, 'description': 'Bitte Schuhe mitnehmen'});
      },
    );
    expect(detailValue(tester, 'Rückmeldungen'), 'Geschlossen');
    expect(find.text('Rückmeldungen geschlossen'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Beschreibung'), findsOneWidget);
    // The usual stays collapsed.
    expect(detailValue(tester, 'Mehrere Tage'), 'Nein, endet am selben Tag');
    expect(find.byKey(const ValueKey('event-end-day')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  for (final (size, scale) in [
    (const Size(320, 700), 2.0),
    (const Size(1400, 900), 1.0),
  ]) {
    testWidgets('fits ${size.width.toInt()}px at text size $scale', (
      tester,
    ) async {
      final (_, controller) = await open(
        tester,
        event: (c) => c.events.first,
        size: size,
        scale: scale,
        prepare: (server) => server.data['capabilities'] = {
          'pushConfigured': true,
          'features': ['autoAccept', 'eventCancel'],
        },
      );
      for (final row in [
        'Beschreibung',
        'Mehrere Tage',
        'Rückmeldungen',
        'Push',
      ]) {
        await openDetail(tester, row);
      }
      expect(tester.takeException(), isNull);
      final delete = find.text('Termin löschen');
      await tester.ensureVisible(delete);
      // Beside the fields on a wide window, below them on a phone.
      final fields = tester.getRect(find.byType(EditorDetails));
      final danger = tester.getRect(delete);
      expect(danger.left > fields.right, size.width > 1000);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    });
  }
}

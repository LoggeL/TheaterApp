import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/features/slots/slots.dart';
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show tapTwice, TestServer;
import 'editor_requests_test.dart'
    show
        canSave,
        chooseAudience,
        detailValue,
        enterField,
        openDetail,
        openEditor;
import 'slots_test.dart' show SlotServer, pool, slot;

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  Future<void> close(WidgetTester tester, ChangeNotifier controller) async {
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  }

  TestServer server([Map<String, dynamic>? existing]) =>
      SlotServer(role: 'admin')
        ..data['capabilities'] = {'pushConfigured': true}
        ..data['slotPools'] = [?existing];

  testWidgets('a selection without anybody is missing and never saved', (
    tester,
  ) async {
    final s = server();
    final c = await openEditor(
      tester,
      s,
      (c) => SlotPoolEditorScreen(controller: c),
    );
    // What is missing is named instead of a message after pressing save.
    expect(find.text('Noch fehlt: Titel'), findsOneWidget);
    await enterField(tester, 'Titel', 'Fototermin');
    expect(find.text('Noch fehlt: Zeitfenster'), findsOneWidget);
    await tester.tap(find.text('Zeitfenster hinzufügen'));
    await tester.pumpAndSettle();
    expect(canSave(tester, 'Speichern'), isTrue);

    await tester.tap(find.text('Auswahl'));
    await tester.pumpAndSettle();
    // Three empty lists would invite, and notify, everyone.
    expect(find.text('Noch fehlt: Eingeladene'), findsOneWidget);
    expect(canSave(tester, 'Speichern'), isFalse);
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(s.actionBodies, isEmpty);

    await chooseAudience(tester, ['Technik']);
    await tapTwice(tester, find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(s.actionBodies.single['roleIds'], ['role-3']);
    await close(tester, c);
  });

  testWidgets('a pool for everyone says so and stays for everyone', (
    tester,
  ) async {
    final s = server(pool());
    final c = await openEditor(
      tester,
      s,
      (c) => SlotPoolEditorScreen(controller: c, pool: c.slotPools.single),
    );
    final scope = find.descendant(
      of: find.byType(AudienceField),
      matching: find.byType(SegmentedButton<bool>),
    );
    expect(tester.widget<SegmentedButton<bool>>(scope).selected, {true});
    // Only a new pool notifies the people invited.
    expect(find.textContaining('bekommt beim Speichern'), findsNothing);
    await chooseAudience(tester, ['Technik']);
    await tester.tap(find.text('Alle (5)'));
    await tester.pumpAndSettle();
    expect(find.text('Keine Änderungen'), findsOneWidget);
    await enterField(tester, 'Titel', 'Porträts');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    final body = s.actionBodies.single;
    expect(
      [body['roleIds'], body['personIds'], body['productionIds']],
      [isEmpty, isEmpty, isEmpty],
    );
    await close(tester, c);
  });

  testWidgets('saving is confirmed; offline it is said to be pending', (
    tester,
  ) async {
    for (final offline in [false, true]) {
      final s = server(pool());
      final c = await openEditor(
        tester,
        s,
        (c) => SlotPoolEditorScreen(controller: c, pool: c.slotPools.single),
      );
      await enterField(tester, 'Titel', 'Porträts');
      s.offline = offline;
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(find.byType(SlotPoolEditorScreen), findsNothing);
      expect(
        find.text(
          offline
              ? 'Terminfinder vorgemerkt – wird bei Verbindung gesendet'
              : 'Terminfinder gespeichert',
        ),
        findsOneWidget,
      );
      expect(c.outbox, hasLength(offline ? 1 : 0));
      await close(tester, c);
    }
  });

  testWidgets('a refused save says why and keeps the input', (tester) async {
    final s = server(pool());
    final c = await openEditor(
      tester,
      s,
      (c) => SlotPoolEditorScreen(controller: c, pool: c.slotPools.single),
    );
    s.actionStatus = 409;
    await enterField(tester, 'Titel', 'Porträts');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Termin inzwischen gesperrt'), findsOneWidget);
    expect(find.text('Terminfinder gespeichert'), findsNothing);
    expect(find.widgetWithText(TextField, 'Porträts'), findsOneWidget);
    s.actionStatus = 200;
    await tester.tap(find.text('Erneut versuchen'));
    await tester.pumpAndSettle();
    expect(find.text('Terminfinder gespeichert'), findsOneWidget);
    await close(tester, c);
  });

  testWidgets('slots are listed one day at a time', (tester) async {
    final c = await openEditor(
      tester,
      server({
        ...pool(),
        'slots': [
          slot('a', '2026-09-19T08:00:00Z', '2026-09-19T08:15:00Z'),
          slot('b', '2026-09-19T08:15:00Z', '2026-09-19T08:30:00Z'),
          slot(
            'c',
            '2026-09-20T08:00:00Z',
            '2026-09-20T08:15:00Z',
            people: [(3, 'Toni Lichtblick')],
          ),
        ],
      }),
      (c) => SlotPoolEditorScreen(controller: c, pool: c.slotPools.single),
    );
    expect(find.text('Zeitfenster (3)'), findsOneWidget);
    expect(find.textContaining('2 Zeitfenster'), findsOneWidget);
    expect(find.textContaining('1 Zeitfenster · 1 gebucht'), findsOneWidget);
    expect(find.byTooltip('Zeitfenster entfernen'), findsNothing);
    await tester.tap(find.text('Samstag, 19. September'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Zeitfenster entfernen'), findsNWidgets(2));
    await tester.tap(find.text('Sonntag, 20. September'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Zeitfenster entfernen'), findsNothing);
    expect(
      find.byTooltip('Gebuchte Zeitfenster bleiben erhalten'),
      findsOneWidget,
    );
    // The form for more of them waits until it is needed.
    expect(find.text('Zeitfenster hinzufügen'), findsNothing);
    await openDetail(tester, 'Weitere Zeitfenster');
    expect(find.text('Montag, 21. September 2026'), findsOneWidget);
    await tester.tap(find.text('Zeitfenster hinzufügen'));
    await tester.pumpAndSettle();
    expect(find.text('Zeitfenster (11)'), findsOneWidget);
    // No message covers the save bar; the form itself says so.
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Diese Zeitfenster sind schon angelegt.'), findsOneWidget);
    await tester.tap(find.text('Montag, 21. September'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Zeitfenster entfernen'), findsNWidgets(8));
    expect(detailValue(tester, 'Beschreibung'), isNot('Keine'));
    await close(tester, c);
  });

  for (final (size, scale) in [
    (const Size(320, 700), 2.0),
    (const Size(1280, 800), 1.0),
  ]) {
    testWidgets('fits ${size.width.toInt()}px at text size $scale', (
      tester,
    ) async {
      final c = await openEditor(
        tester,
        server(),
        (c) => SlotPoolEditorScreen(controller: c),
        size: size,
        scale: scale,
      );
      final add = find.text('Zeitfenster hinzufügen');
      await tester.ensureVisible(add);
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pumpAndSettle();
      for (final row in ['Beschreibung', 'Ort', 'Art des Termins']) {
        await openDetail(tester, row);
      }
      expect(tester.takeException(), isNull);
      await close(tester, c);
    });
  }
}

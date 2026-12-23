import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/device_services.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/events/events.dart';
import 'package:theater_app/features/slots/slots.dart';
import 'package:theater_app/shared/widgets/bottom_action_bar.dart';

import 'app_controller_test.dart' show signIn, tapTwice, TestServer;

/// Local wall-clock time of a UTC instant, so expectations hold in any time
/// zone (CI runs in UTC, the theatre in Europe/Berlin).
String hm(String utc) =>
    DateFormat('HH:mm').format(DateTime.parse(utc).toLocal());
final firstSlot =
    'Sa 19.9., ${hm('2026-09-19T08:00:00Z')}–${hm('2026-09-19T08:15:00Z')}';

/// Signed in as member 1 (Alex), optionally with admin rights.
class SlotServer extends TestServer {
  SlotServer({this.role = 'member'});
  final String role;
  @override
  JsonMap get user => {...super.user, 'role': role, 'personId': 1};
}

JsonMap slot(
  String id,
  String start,
  String end, {
  int capacity = 2,
  List<(int, String)> people = const [],
}) => {
  'id': id,
  'startsAt': start,
  'endsAt': end,
  'capacity': capacity,
  'booked': people.length,
  'people': [
    for (final (id, name) in people) {'personId': id, 'name': name},
  ],
};

JsonMap pool({
  String? myBooking,
  bool closed = false,
  List<int> personIds = const [],
  bool alexInFirst = false,
}) => {
  'id': 'pool-1',
  'title': 'Fototermin',
  'description': 'Porträts fürs Programmheft.',
  'place': 'Kolpingheim',
  'type': 'other',
  'roleIds': <String>[],
  'personIds': personIds,
  'closed': closed,
  'createdAt': '2026-09-01T10:00:00Z',
  'version': 3,
  'myBooking': myBooking,
  'slots': [
    slot(
      's1',
      '2026-09-19T08:00:00Z',
      '2026-09-19T08:15:00Z',
      people: [
        (3, 'Toni Lichtblick'),
        if (alexInFirst) (1, 'Alex Bühnenfreund'),
      ],
    ),
    slot(
      's2',
      '2026-09-19T08:15:00Z',
      '2026-09-19T08:30:00Z',
      capacity: 1,
      people: [(5, 'Sam Vorhang')],
    ),
    slot('s3', '2026-09-19T08:30:00Z', '2026-09-19T08:45:00Z'),
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('de'));

  Future<void> surface(WidgetTester tester, Size size) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }

  Widget screen(Widget child, {double textScale = 1}) => MaterialApp(
    theme: StageTheme.build(Brightness.light),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: child,
  );

  Future<AppController> start(TestServer server) async {
    final controller = server.controller();
    await signIn(controller);
    return controller;
  }

  Future<void> finish(WidgetTester tester, AppController controller) async {
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  }

  testWidgets('an invited member books a free slot; full slots offer none', (
    tester,
  ) async {
    await surface(tester, const Size(360, 1600));
    final server = SlotServer()..data['slotPools'] = [pool()];
    final controller = await start(server);
    await tester.pumpWidget(
      screen(SlotPoolScreen(controller: controller, poolId: 'pool-1')),
    );
    expect(find.text('Noch kein Zeitfenster gewählt'), findsOneWidget);
    expect(find.text('Eingeladen: Alle'), findsOneWidget);
    expect(find.text('Samstag, 19. September'), findsOneWidget);
    expect(find.text('1 frei'), findsOneWidget);
    expect(find.text('2 frei'), findsOneWidget);
    expect(find.text('voll'), findsOneWidget);
    expect(find.byType(BottomActionBar), findsNothing);
    // The full s2 tells who has it, but cannot be booked.
    FilledButton button() =>
        tester.widget<FilledButton>(find.byType(FilledButton));
    await tester.tap(find.text('voll'));
    await tester.pumpAndSettle();
    expect(find.text('voll · mit Sam Vorhang'), findsOneWidget);
    expect(button().onPressed, isNull);
    await tester.tap(find.text('1 frei'));
    await tester.pumpAndSettle();
    expect(find.text(firstSlot), findsOneWidget);
    expect(find.text('1 frei · mit Toni Lichtblick'), findsOneWidget);
    expect(find.text('Person zuweisen'), findsNothing);
    await tapTwice(
      tester,
      find.text('${hm('2026-09-19T08:00:00Z')} Uhr buchen'),
    );
    await tester.pumpAndSettle();
    expect(server.actionBodies.single, {
      'action': 'slot.book',
      'poolId': 'pool-1',
      'slotId': 's1',
    });
    expect(find.textContaining('Gebucht: '), findsOneWidget);
    expect(tester.takeException(), isNull);
    await finish(tester, controller);
  });

  testWidgets('offline nothing is called done, only noted', (tester) async {
    await surface(tester, const Size(360, 1600));
    final server = SlotServer(role: 'admin')..data['slotPools'] = [pool()];
    final controller = await start(server);
    server.offline = true;
    await tester.pumpWidget(
      screen(SlotPoolScreen(controller: controller, poolId: 'pool-1')),
    );
    await tester.tap(find.byTooltip('Terminfinder verwalten'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buchung schließen'));
    await tester.pumpAndSettle();
    expect(
      find.text('Schließen vorgemerkt – wird bei Verbindung gesendet.'),
      findsOneWidget,
    );
    expect(find.text('Buchung geschlossen.'), findsNothing);
    await finish(tester, controller);

    final member = SlotServer()..data['slotPools'] = [pool()];
    final own = await start(member);
    member.offline = true;
    await tester.pumpWidget(
      screen(SlotPoolScreen(controller: own, poolId: 'pool-1')),
    );
    await tester.tap(find.text('1 frei'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('${hm('2026-09-19T08:00:00Z')} Uhr buchen'));
    await tester.pumpAndSettle();
    expect(
      find.text('Buchung vorgemerkt – wird bei Verbindung gesendet.'),
      findsOneWidget,
    );
    expect(find.textContaining('Gebucht:'), findsNothing);
    expect(tester.takeException(), isNull);
    await finish(tester, own);
  });

  testWidgets('the own slot is highlighted and can be released', (
    tester,
  ) async {
    await surface(tester, const Size(360, 1600));
    final server = SlotServer()
      ..data['slotPools'] = [pool(myBooking: 's1', alexInFirst: true)];
    final controller = await start(server);
    await tester.pumpWidget(
      screen(SlotPoolScreen(controller: controller, poolId: 'pool-1')),
    );
    expect(find.text('deine'), findsOneWidget);
    expect(find.textContaining('Dein Zeitfenster: $firstSlot'), findsOne);
    expect(find.text('Freigeben'), findsOneWidget);
    // Another time with room can be taken instead; a second tap on it goes
    // back to the own one.
    await tester.tap(find.text('2 frei'));
    await tester.pumpAndSettle();
    expect(find.text('Freigeben'), findsNothing);
    expect(
      find.text('Auf ${hm('2026-09-19T08:30:00Z')} Uhr umbuchen'),
      findsOneWidget,
    );
    await tester.tap(find.text('2 frei').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Freigeben'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Freigeben'),
      ),
    );
    await tester.pumpAndSettle();
    expect(server.actionBodies.last, {
      'action': 'slot.cancel',
      'poolId': 'pool-1',
    });
    await finish(tester, controller);
  });

  testWidgets('closed pools and uninvited admins offer no booking', (
    tester,
  ) async {
    await surface(tester, const Size(360, 1800));
    final server = SlotServer(role: 'admin')
      ..data['slotPools'] = [
        pool(personIds: [4]),
      ];
    final controller = await start(server);
    await tester.pumpWidget(
      screen(SlotPoolScreen(controller: controller, poolId: 'pool-1')),
    );
    expect(find.text('Du bist nicht eingeladen'), findsOneWidget);
    expect(find.byType(BottomActionBar), findsNothing);
    expect(find.text('1 von 1 Eingeladenen haben gebucht'), findsNothing);
    // Who comes when, without opening each time.
    expect(
      find.text(
        '${hm('2026-09-19T08:00:00Z')} · Toni Lichtblick\n'
        '${hm('2026-09-19T08:15:00Z')} · Sam Vorhang',
      ),
      findsOneWidget,
    );
    // Admins assign people to slots with room and may remove bookings, both
    // in the sheet of a time.
    await tester.tap(find.text('1 frei'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Toni Lichtblick entfernen'), findsOneWidget);
    expect(find.text('Selbst buchen'), findsNothing);
    await tester.tap(find.text('Person zuweisen'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'kim');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kim Kulisse'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Kim Kulisse eingetragen: '), findsOneWidget);
    expect(server.actionBodies.last, {
      'action': 'slot.assign',
      'poolId': 'pool-1',
      'personId': 4,
      'slotId': 's1',
    });
    await tester.tap(find.text('voll'));
    await tester.pumpAndSettle();
    expect(find.text('Person zuweisen'), findsNothing);
    await tester.tap(find.byTooltip('Sam Vorhang entfernen'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Entfernen'));
    await tester.pumpAndSettle();
    // Said even when the server sends no push.
    expect(find.text('Sam Vorhang entfernt'), findsOneWidget);
    expect(server.actionBodies.last, {
      'action': 'slot.assign',
      'poolId': 'pool-1',
      'personId': 5,
      'slotId': null,
    });

    server.data['slotPools'] = [pool(closed: true)];
    await controller.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Geschlossen'), findsOneWidget);
    expect(find.text('Buchung geschlossen'), findsOneWidget);
    await tester.tap(find.text('2 frei'));
    await tester.pumpAndSettle();
    expect(find.text('Selbst buchen'), findsNothing);
    await finish(tester, controller);
  });

  testWidgets('admins close and delete a pool from the menu', (tester) async {
    await surface(tester, const Size(360, 1600));
    final server = SlotServer(role: 'admin')..data['slotPools'] = [pool()];
    final controller = await start(server);
    await tester.pumpWidget(
      screen(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => openSlotPool(context, controller, 'pool-1'),
              child: const Text('öffnen'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('öffnen'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Terminfinder verwalten'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buchung schließen'));
    await tester.pumpAndSettle();
    expect(server.actionBodies.last, {
      'action': 'slotPool.close',
      'id': 'pool-1',
      'version': 3,
      'closed': true,
    });
    await tester.tap(find.byTooltip('Terminfinder verwalten'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(find.text('Terminfinder löschen?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Löschen'));
    await tester.pumpAndSettle();
    expect(server.actionBodies.last, {
      'action': 'slotPool.delete',
      'id': 'pool-1',
      'version': 3,
    });
    expect(find.text('öffnen'), findsOneWidget);
    await finish(tester, controller);
  });

  testWidgets('the editor generates gapless slots and sends them', (
    tester,
  ) async {
    await surface(tester, const Size(800, 3000));
    final server = SlotServer(role: 'admin');
    final controller = await start(server);
    await tester.pumpWidget(
      screen(SlotPoolEditorScreen(controller: controller)),
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Titel'),
      'Fototermin',
    );
    expect(find.textContaining('Erreicht 5 Personen'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('slot-to')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.keyboard_outlined));
    await tester.pumpAndSettle();
    final fields = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), '10');
    await tester.enterText(fields.at(1), '45');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('10:45 Uhr'), findsOneWidget);
    expect(
      find.text('Ergibt 3 Zeitfenster von 10:00 bis 10:45 Uhr.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Zeitfenster hinzufügen'));
    await tester.pumpAndSettle();
    expect(find.text('Zeitfenster (3)'), findsOneWidget);
    await tester.tap(find.text('Sonntag, 13. September'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Zeitfenster entfernen'), findsNWidgets(3));
    // Adding the same day again does not duplicate windows.
    expect(find.text('Diese Zeitfenster sind schon angelegt.'), findsOneWidget);
    await tester.tap(find.text('Zeitfenster hinzufügen'));
    await tester.pumpAndSettle();
    expect(find.text('Zeitfenster (3)'), findsOneWidget);
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    final body = server.actionBodies.last;
    expect(body['action'], 'slotPool.save');
    expect(body['title'], 'Fototermin');
    expect(body['type'], 'other');
    expect(body['roleIds'], isEmpty);
    expect(body['personIds'], isEmpty);
    final day = fixedDay();
    expect(body['slots'], [
      for (final minute in [0, 15, 30])
        {
          'startsAt': day
              .add(Duration(minutes: minute))
              .toUtc()
              .toIso8601String(),
          'endsAt': day
              .add(Duration(minutes: minute + 15))
              .toUtc()
              .toIso8601String(),
          'capacity': 1,
        },
    ]);
    await finish(tester, controller);
  });

  testWidgets('editing keeps slot ids and protects booked slots', (
    tester,
  ) async {
    await surface(tester, const Size(800, 3000));
    final server = SlotServer(role: 'admin')..data['slotPools'] = [pool()];
    final controller = await start(server);
    await tester.pumpWidget(
      screen(
        SlotPoolEditorScreen(
          controller: controller,
          pool: controller.slotPools.single,
        ),
      ),
    );
    expect(find.text('Zeitfenster (3)'), findsOneWidget);
    expect(find.text('1 von 2 gebucht'), findsOneWidget);
    expect(find.text('1 von 1 gebucht'), findsOneWidget);
    // Only the unbooked s3 can be removed.
    expect(find.byTooltip('Zeitfenster entfernen'), findsOneWidget);
    await tester.tap(find.byTooltip('Zeitfenster entfernen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    final body = server.actionBodies.last;
    expect(body['id'], 'pool-1');
    expect(body['version'], 3);
    expect([for (final s in body['slots'] as List) s['id']], ['s1', 's2']);
    await finish(tester, controller);
  });

  testWidgets('slot pool events show no RSVP but a way to the pool', (
    tester,
  ) async {
    await surface(tester, const Size(360, 1600));
    final server = SlotServer()
      ..data['slotPools'] = [pool(myBooking: 's1', alexInFirst: true)]
      ..data['events'] = [
        {
          'id': 'slot-pool-1-s1',
          'title': 'Fototermin',
          'startsAt': '2026-09-19T08:00:00Z',
          'endsAt': '2026-09-19T08:15:00Z',
          'personIds': [1, 3],
          'slotPoolId': 'pool-1',
        },
      ]
      ..data['attendanceByEvent'] = {'slot-pool-1-s1': 'yes'};
    final controller = await start(server);
    final event = controller.events.single;
    expect(event.slotPoolId, 'pool-1');
    expect(event.needsResponse, isFalse);
    expect(controller.canRespondTo(event), isFalse);
    await tester.pumpWidget(
      screen(EventDetailScreen(controller: controller, eventId: event.id)),
    );
    expect(find.text('Bin dabei'), findsNothing);
    expect(find.text('Kann nicht'), findsNothing);
    expect(find.textContaining('Rückmeldungen sind geschlossen'), findsNothing);
    expect(find.text('Über den Terminfinder gebucht'), findsOneWidget);
    await tester.tap(find.text('Terminfinder öffnen'));
    await tester.pumpAndSettle();
    expect(find.byType(SlotPoolScreen), findsOneWidget);
    expect(find.text('Freigeben'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      screen(
        Scaffold(
          body: EventCard(event: event, controller: controller),
        ),
      ),
    );
    final badge = tester.widget<RsvpStatusBadge>(find.byType(RsvpStatusBadge));
    expect(badge.status, 'yes');
    expect(badge.locked, isFalse);
    expect(tester.takeException(), isNull);
    await finish(tester, controller);
  });

  testWidgets('overview marks open choices and fits phones at large text', (
    tester,
  ) async {
    await surface(tester, const Size(360, 1400));
    final server = SlotServer(role: 'admin')
      ..data['slotPools'] = [
        pool(),
        {
          ...pool(myBooking: 's1', alexInFirst: true, closed: true),
          'id': 'pool-2',
          'title':
              'Kostümanprobe mit einem sehr langen Titel für kleine Bildschirme',
        },
      ];
    final controller = await start(server);
    expect(slotPoolsAwaitingChoice(controller), 1);
    for (final scale in [1.0, 2.0]) {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        screen(SlotPoolsScreen(controller: controller), textScale: scale),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'overview at $scale');
      expect(find.text('Fototermin'), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(screen(SlotPoolsScreen(controller: controller)));
    expect(find.text('Noch kein Zeitfenster gewählt'), findsOneWidget);
    expect(find.text('Dein Zeitfenster: $firstSlot'), findsOneWidget);
    expect(find.text('Geschlossen'), findsOneWidget);
    expect(
      find.widgetWithText(FloatingActionButton, 'Terminfinder anlegen'),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'Sa 19.9., ${hm('2026-09-19T08:00:00Z')}–${hm('2026-09-19T08:45:00Z')}',
      ),
      findsNWidgets(2),
    );

    for (final (page, title) in [
      (SlotPoolScreen(controller: controller, poolId: 'pool-1'), 'Fototermin'),
      (
        SlotPoolScreen(controller: controller, poolId: 'pool-2'),
        'Kostümanprobe',
      ),
      (
        SlotPoolEditorScreen(
          controller: controller,
          pool: controller.slotPools.first,
        ),
        'Terminfinder bearbeiten',
      ),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(screen(page, textScale: 2));
      await tester.pumpAndSettle();
      expect(find.textContaining(title), findsWidgets);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$page at 2x');
    }
    await finish(tester, controller);
  });

  test('push data and links open a slot pool', () {
    final data = AppTarget.fromData({'slotPoolId': 'pool-1'});
    expect((data?.kind, data?.id), ('slots', 'pool-1'));
    final link = AppTarget.fromUri(Uri.parse('theaterapp://app/slots/pool-1'));
    expect((link?.kind, link?.id), ('slots', 'pool-1'));
    expect(
      slotWindows(
        DateTime(2026, 1, 1, 10),
        DateTime(2026, 1, 1, 10, 50),
        15,
      ).length,
      3,
    );
  });
}

/// 10:00 on the day after the fixed test clock, the editor's default day.
DateTime fixedDay() => DateTime(2026, 9, 13, 10);

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/rehearsal/rehearsal.dart';
import 'package:theater_app/features/rehearsal/ui/responses_view.dart';

import 'app_controller_test.dart'
    show TestServer, signIn, fixedNow, jsonResponse;
import 'probentag_fixture.dart';

class _MemberServer extends TestServer {
  @override
  JsonMap get user => {...super.user, 'role': 'member'};
}

const _arrival = '2026-09-13T17:45:00Z';

void _seed(TestServer server) {
  server.data['events'] = [
    {
      'id': 'rehearsal',
      'title': 'Szenenprobe',
      'startsAt': '2026-09-13T17:00:00Z',
      'endsAt': '2026-09-13T19:00:00Z',
    },
  ];
  // Alex dabei, Robin später, Toni nicht dabei, Kim explizit offen, Sam ohne Antwort.
  server.data['memberAttendanceByEvent'] = {
    'rehearsal': {'1': 'yes', '2': 'late', '3': 'no', '4': 'open'},
  };
  server.data['arrivalsByEvent'] = {
    'rehearsal': {'2': _arrival},
  };
  server.data['capabilities'] = {'pushConfigured': true};
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('de'));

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

  Future<void> surface(WidgetTester tester, Size size) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }

  testWidgets('overview counts, groups, filters and reminds open people', (
    tester,
  ) async {
    await surface(tester, const Size(1000, 2400));
    final server = TestServer();
    _seed(server);
    final controller = server.controller();
    await signIn(controller);
    await tester.pumpWidget(
      screen(
        ResponsesAdminScreen(
          controller: controller,
          event: controller.events.single,
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder chip(String label) => find.widgetWithText(ChoiceChip, label);
    for (final (label, count) in [
      ('Alle', '5'),
      ('Zugesagt', '1'),
      ('Später', '1'),
      ('Abgesagt', '1'),
      ('Offen', '2'),
    ]) {
      expect(
        find.descendant(of: chip(label), matching: find.text(' $count')),
        findsOneWidget,
        reason: label,
      );
    }
    expect(find.text('3 von 5 haben sich zurückgemeldet'), findsOneWidget);
    expect(find.text('Noch keine Rückmeldung'), findsOneWidget);
    for (final name in [
      'Alex Bühnenfreund',
      'Robin Spielmann',
      'Toni Lichtblick',
      'Kim Kulisse',
      'Sam Vorhang',
    ]) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    final local = DateFormat.Hm(
      'de',
    ).format(DateTime.parse(_arrival).toLocal());
    expect(find.text('ab $local Uhr'), findsOneWidget);

    // A chip filters the list down to its group, "Alle" shows everyone.
    await tester.tap(chip('Abgesagt'));
    await tester.pumpAndSettle();
    expect(find.text('Toni Lichtblick'), findsOneWidget);
    expect(find.text('Kim Kulisse'), findsNothing);
    expect(find.text('Noch keine Rückmeldung'), findsNothing);
    await tester.tap(chip('Alle'));
    await tester.pumpAndSettle();
    expect(find.text('Kim Kulisse'), findsOneWidget);

    // Sections collapse.
    await tester.tap(find.text('Noch keine Rückmeldung'));
    await tester.pumpAndSettle();
    expect(find.text('Kim Kulisse'), findsNothing);
    expect(find.text('Sam Vorhang'), findsNothing);
    await tester.tap(find.text('Noch keine Rückmeldung'));
    await tester.pumpAndSettle();
    expect(find.text('Sam Vorhang'), findsOneWidget);

    // The reminder names its recipients and waits for confirmation.
    final sent = server.actionBodies.length;
    await tester.tap(find.text('Alle 2 erinnern'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        '2 Personen bekommen eine Push-Erinnerung an diesen Termin: '
        'Kim Kulisse, Sam Vorhang.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(server.actionBodies, hasLength(sent));
    await tester.tap(find.text('Alle 2 erinnern'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Erinnerung senden'));
    await tester.pumpAndSettle();
    expect(server.actionBodies.last['action'], 'event.remindOpen');
    expect(server.actionBodies.last['eventId'], 'rehearsal');
    expect(find.text('Erinnerung an 2 Personen gesendet.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('no reminder without push and no overview for members', (
    tester,
  ) async {
    final server = TestServer();
    _seed(server);
    server.data['capabilities'] = {'pushConfigured': false};
    final controller = server.controller();
    await signIn(controller);
    await tester.pumpWidget(
      screen(
        ResponsesAdminScreen(
          controller: controller,
          event: controller.events.single,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('responses-remind')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();

    final member = _MemberServer();
    _seed(member);
    final memberController = member.controller();
    await signIn(memberController);
    expect(memberController.user?.isAdmin, isFalse);
    await tester.pumpWidget(
      screen(
        ResponsesAdminScreen(
          controller: memberController,
          event: memberController.events.single,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(memberController.user?.canManageEvents, isFalse);
    expect(
      find.text('Dafür ist das Recht „Termine verwalten“ nötig.'),
      findsOneWidget,
    );
    expect(find.text('Kim Kulisse'), findsNothing);
    expect(find.text('Noch keine Rückmeldung'), findsNothing);
    expect(find.byKey(const ValueKey('responses-remind')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    memberController.dispose();
  });

  for (final width in [320.0, 412.0]) {
    testWidgets('overview fits ${width.toInt()} px with large text', (
      tester,
    ) async {
      await surface(tester, Size(width, 4000));
      final server = TestServer();
      _seed(server);
      final controller = server.controller();
      await signIn(controller);
      await tester.pumpWidget(
        screen(
          ResponsesAdminScreen(
            controller: controller,
            event: controller.events.single,
          ),
          textScale: 2,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('responses-remind')), findsOneWidget);
      expect(find.text('Sam Vorhang'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    });
  }

  testWidgets('details show decline reasons, absences and the last reminder', (
    tester,
  ) async {
    await surface(tester, const Size(1000, 2400));
    final server = TestServer();
    _seed(server);
    server.data['capabilities'] = {
      'pushConfigured': true,
      'features': ['eventDetailsV2', 'nudges'],
    };
    server.override = (request) {
      if (!request.url.path.contains('/admin/events/rehearsal')) return null;
      return Future.value(
        jsonResponse({
          'responses': [
            {'personId': 1, 'status': 'yes', 'reason': ''},
            {'personId': 2, 'status': 'late', 'reason': ''},
            {'personId': 3, 'status': 'no', 'reason': 'Krank'},
          ],
          'checkins': [],
          'absences': [
            {
              'id': 'a1',
              'personId': 3,
              'from': '2026-09-13',
              'to': '2026-09-14',
            },
          ],
          // Sam is no longer invited; the server knows best.
          'invitedIds': [1, 2, 3, 4],
          'openIds': [4],
          'absentIds': [3],
          'lastRemindedAt': fixedNow
              .subtract(const Duration(minutes: 5))
              .toUtc()
              .toIso8601String(),
          'remindCount': 2,
        }),
      );
    };
    final controller = server.controller();
    await signIn(controller);
    await tester.pumpWidget(
      screen(
        ResponsesAdminScreen(
          controller: controller,
          event: controller.events.single,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Grund: Krank'), findsOneWidget);
    expect(find.text('Abwesend gemeldet'), findsOneWidget);
    expect(find.text('Sam Vorhang'), findsNothing);
    expect(find.text('3 von 4 haben sich zurückgemeldet'), findsOneWidget);
    expect(find.text('Zuletzt erinnert: heute, 11:55 (2×)'), findsOneWidget);
    // Within the server's cooldown the button waits.
    final remind = tester.widget<ButtonStyleButton>(
      find.byKey(const ValueKey('responses-remind')),
    );
    expect(remind.onPressed, isNull);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('answers come from the snapshot, not from older details', (
    tester,
  ) async {
    await surface(tester, const Size(1000, 2400));
    final server = TestServer();
    _seed(server);
    server.override = (request) {
      if (!request.url.path.contains('/admin/events/rehearsal')) return null;
      // Loaded before Kim reopened the decline; the snapshot is newer.
      return Future.value(
        jsonResponse({
          'responses': [
            {'personId': 3, 'status': 'no', 'reason': 'Krank'},
            {'personId': 4, 'status': 'no', 'reason': 'Alt'},
          ],
          'checkins': [],
          'absences': [],
        }),
      );
    };
    final controller = server.controller();
    await signIn(controller);
    await tester.pumpWidget(
      screen(
        ResponsesAdminScreen(
          controller: controller,
          event: controller.events.single,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('3 von 5 haben sich zurückgemeldet'), findsOneWidget);
    expect(find.text('Grund: Krank'), findsOneWidget);
    expect(find.text('Grund: Alt'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('a failing details request keeps the snapshot view', (
    tester,
  ) async {
    await surface(tester, const Size(1000, 2400));
    final server = TestServer();
    _seed(server);
    server.override = (request) => request.url.path.contains('/admin/events/')
        ? Future.value(jsonResponse({'error': 'kaputt'}, 500))
        : null;
    final controller = server.controller();
    await signIn(controller);
    await tester.pumpWidget(
      screen(
        ResponsesAdminScreen(
          controller: controller,
          event: controller.events.single,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('3 von 5 haben sich zurückgemeldet'), findsOneWidget);
    expect(find.textContaining('Grund:'), findsNothing);
    expect(find.byKey(const ValueKey('responses-remind')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  group('a whole ensemble', () {
    Future<void> show(
      WidgetTester tester,
      TestServer server, {
      Size size = const Size(390, 844),
      String? filter,
    }) async {
      setDevice(tester, size);
      final controller = server.controller();
      addTearDown(controller.dispose);
      await signIn(controller);
      await tester.pumpWidget(
        stageApp(
          ResponsesAdminScreen(
            controller: controller,
            event: controller.eventById('naechste')!,
            initialFilter: filter,
          ),
        ),
      );
      await tester.pumpAndSettle();
      addTearDown(() => tester.pumpWidget(const SizedBox()));
    }

    List<String> names(WidgetTester tester) => [
      for (final row in tester.widgetList<ResponsePersonRow>(
        find.byType(ResponsePersonRow),
      ))
        row.member.name,
    ];

    testWidgets('who still has to answer comes first, with the reminder '
        'right below', (tester) async {
      await show(tester, ensembleServer(), size: const Size(390, 6000));
      final heads = [
        for (final title in [
          'Noch keine Rückmeldung',
          'Abgesagt',
          'Später',
          'Zugesagt',
        ])
          tester.getTopLeft(find.text(title).last).dy,
      ];
      expect(heads, [...heads]..sort());
      final remind = tester.getTopLeft(find.text('Alle 4 erinnern')).dy;
      expect(remind, inExclusiveRange(heads[0], heads[1]));
      expect(names(tester), hasLength(40));
    });

    testWidgets('people are built as they scroll into view', (tester) async {
      await show(tester, ensembleServer());
      expect(names(tester).length, lessThan(20));
    });

    testWidgets('opens on the asked response and searches names and roles', (
      tester,
    ) async {
      await show(tester, ensembleServer(), filter: 'late');
      expect(names(tester), [
        for (final id in [3, 13, 23, 33]) personName(id),
      ]);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Alle'));
      await tester.pumpAndSettle();
      // Umlauts may be spelled out; the search covers every group.
      await tester.enterText(find.byType(TextField), 'koehler');
      await tester.pumpAndSettle();
      expect(names(tester), isNotEmpty);
      expect(names(tester), everyElement(contains('Köhler')));
      await tester.enterText(find.byType(TextField), 'niemand');
      await tester.pumpAndSettle();
      expect(find.text('Keine Treffer für „niemand“.'), findsOneWidget);
    });

    testWidgets('wide screens show the four groups side by side', (
      tester,
    ) async {
      await show(tester, ensembleServer(), size: const Size(1280, 800));
      final heads = [
        for (final title in [
          'Noch keine Rückmeldung',
          'Zugesagt',
          'Später',
          'Abgesagt',
        ])
          tester.getTopLeft(find.text(title).last),
      ];
      final lefts = [for (final head in heads) head.dx];
      expect(lefts, [...lefts]..sort());
      expect(lefts.toSet(), hasLength(4));
      expect(tester.takeException(), isNull);
    });

    testWidgets('everyone answered: says so and offers no reminder', (
      tester,
    ) async {
      final server = ensembleServer(people: 12);
      server.data['memberAttendanceByEvent'] = {
        'naechste': {for (var id = 1; id <= 12; id++) '$id': 'yes'},
      };
      await show(tester, server);
      expect(find.text('Alle haben sich zurückgemeldet.'), findsOneWidget);
      expect(find.byKey(const ValueKey('responses-remind')), findsNothing);
    });

    for (final (what, more, notice) in [
      (
        'called off',
        {'cancelledAt': '2026-09-12T08:00:00Z'},
        'Dieser Termin ist abgesagt.',
      ),
      ('closed', {'locked': true}, 'Rückmeldungen sind geschlossen.'),
    ]) {
      testWidgets('an event that is $what says so and reminds nobody', (
        tester,
      ) async {
        final server = ensembleServer();
        server.data['events'] = [
          eventJson(
            'naechste',
            'Szenenprobe',
            const Duration(hours: 31),
            more: more,
          ),
        ];
        await show(tester, server, size: const Size(390, 6000));
        expect(find.text(notice), findsOneWidget);
        expect(find.byKey(const ValueKey('responses-remind')), findsNothing);
        // Nobody attends an event that is called off.
        expect(
          find.text('Anwesenheit erfassen'),
          what == 'closed' ? findsOneWidget : findsNothing,
        );
      });
    }
  });
}

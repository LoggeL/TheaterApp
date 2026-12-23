import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/events/events.dart';

import 'app_controller_test.dart' show TestServer, fixedNow, signIn;
import 'editor_requests_test.dart' show chooseAudience;

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  testWidgets('event management offers a calendar that creates on the day', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = TestServer().controller();
    await signIn(controller);
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.light),
        home: EventsAdminScreen(controller: controller),
      ),
    );
    expect(find.byType(RehearsalCalendar), findsNothing);
    await tester.tap(find.text('Kalender'));
    await tester.pumpAndSettle();
    expect(find.byType(RehearsalCalendar), findsOneWidget);
    // The calendar starts at the controller's today.
    final today = DateUtils.dateOnly(fixedNow);
    final planned = controller.events.where((e) => eventOnDay(e, today));
    expect(find.byTooltip('Termin bearbeiten'), findsNWidgets(planned.length));
    final create = find.text(
      'Termin am ${DateFormat('d. MMMM', 'de').format(today)} anlegen',
    );
    await tester.ensureVisible(create);
    await tester.pumpAndSettle();
    await tester.tap(create);
    await tester.pumpAndSettle();
    expect(find.byType(EventEditorScreen), findsOneWidget);
    expect(
      find.text(
        DateFormat(
          'EEEE, d. MMMM yyyy',
          'de',
        ).format(today.add(const Duration(hours: 19))),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  test('members are invited by role or by name', () {
    const sam = TheaterMember(id: 2, name: 'Sam', roleIds: ['role-3']);
    expect(sam.inAudience(const []), isTrue);
    expect(sam.inAudience(const ['role-3']), isTrue);
    expect(sam.inAudience(const [], const [2]), isTrue);
    expect(sam.inAudience(const [], const [5]), isFalse);
    expect(sam.inAudience(const ['role-1'], const [5]), isFalse);
    expect(sam.inAudience(const ['role-1'], const [2]), isTrue);
  });

  testWidgets('the event editor invites single people besides roles', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = TestServer(), controller = server.controller();
    await signIn(controller);
    final person = controller.members.first;
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.light),
        home: EventEditorScreen(controller: controller),
      ),
    );
    await tester.enterText(find.widgetWithText(TextField, 'Titel'), 'Fotos');
    expect(find.textContaining('Erreicht 5 Personen'), findsOneWidget);
    await chooseAudience(tester, [person.name]);
    expect(find.widgetWithText(InputChip, person.name), findsOneWidget);
    expect(find.textContaining('Erreicht 1 Person'), findsOneWidget);
    final save = find.text('Termin speichern');
    await tester.tap(save);
    await tester.pumpAndSettle();
    final body = server.actionBodies.lastWhere(
      (b) => b['action'] == 'event.save',
    );
    expect(body['personIds'], [person.id]);
    expect(body['roleIds'], isEmpty);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('calendar marks show the own response status', (tester) async {
    final day = DateTime(2027, 1, 12);
    TheaterEvent event(String id, String response) => TheaterEvent(
      id: id,
      title: id,
      startsAt: day.add(const Duration(hours: 18)),
      endsAt: day.add(const Duration(hours: 20)),
      response: response,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.light),
        home: Scaffold(
          body: SingleChildScrollView(
            child: RehearsalCalendar(
              selected: DateTime(2027, 1, 5),
              onSelected: (_) {},
              events: [event('a', 'yes'), event('b', 'no'), event('c', 'open')],
            ),
          ),
        ),
      ),
    );
    // The legend waits behind its button.
    expect(find.text('Zugesagt'), findsNothing);
    await tester.tap(find.text('Zeichen erklären'));
    await tester.pump();
    final marks = tester
        .widgetList<Container>(find.byType(Container))
        .map((c) => c.decoration)
        .whereType<BoxDecoration>()
        .where((d) => d.shape == BoxShape.circle)
        .toList();
    // Three marks on the day plus four in the legend.
    expect(marks.where((d) => d.color == responseColor('yes')), hasLength(2));
    expect(marks.where((d) => d.color == responseColor('no')), hasLength(2));
    expect(
      marks.where((d) => d.color == null && d.border != null),
      hasLength(2),
    );
    for (final label in ['Zugesagt', 'Später', 'Abgesagt', 'Offen']) {
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets(
    'event management starts with what is ahead and filters the rest',
    (tester) async {
      tester.view.physicalSize = const Size(800, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final server = TestServer();
      String at(int days) =>
          fixedNow.add(Duration(days: days)).toUtc().toIso8601String();
      server.data['events'] = [
        for (final (title, days) in [
          ('Premiere', 40),
          ('Altprobe', -60),
          ('Leseprobe', 3),
          ('Abbau', -5),
          ('Abgesagte Probe', 9),
          for (var i = 0; i < 8; i++) ('Frühere Probe $i', -100 - i * 7),
        ])
          {
            'id': title,
            'title': title,
            'place': title == 'Leseprobe' ? 'Pfarrsaal' : 'Kolpingheim',
            'type': title == 'Premiere' ? 'performance' : 'rehearsal',
            if (title == 'Abgesagte Probe') 'cancelledAt': at(-1),
            'startsAt': at(days),
            'endsAt': fixedNow
                .add(Duration(days: days, hours: 2))
                .toUtc()
                .toIso8601String(),
          },
      ];
      final controller = server.controller();
      await signIn(controller);
      await tester.pumpWidget(
        MaterialApp(
          theme: StageTheme.build(Brightness.light),
          home: EventsAdminScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();
      double y(String title) => tester.getTopLeft(find.text(title)).dy;
      Finder chip(String label) => find.widgetWithText(ChoiceChip, label);
      Finder count(String label, int count) =>
          find.descendant(of: chip(label), matching: find.text(' $count'));
      Future<void> choose(String label) async {
        await tester.ensureVisible(chip(label));
        await tester.pumpAndSettle();
        await tester.tap(chip(label));
        await tester.pumpAndSettle();
      }

      // Opens at what is ahead, month by month; the past has its own filter.
      expect(count('Kommend', 3), findsOneWidget);
      expect(count('Vergangen', 10), findsOneWidget);
      expect(y('September 2026'), lessThan(y('Leseprobe')));
      expect(y('Leseprobe'), lessThan(y('Abgesagte Probe')));
      expect(y('Abgesagte Probe'), lessThan(y('Oktober 2026')));
      expect(y('Oktober 2026'), lessThan(y('Premiere')));
      expect(find.text('Abbau'), findsNothing);
      expect(find.byType(FloatingActionButton), findsOneWidget);
      expect(find.byTooltip('Termin anlegen'), findsNothing);
      expect(find.byTooltip('Termin bearbeiten'), findsNWidgets(3));

      await choose('Proben');
      expect(find.text('Leseprobe'), findsOneWidget);
      expect(find.text('Premiere'), findsNothing);
      await choose('Aufführungen');
      expect(find.text('Premiere'), findsOneWidget);
      expect(find.text('Leseprobe'), findsNothing);
      await choose('Abgesagt');
      expect(find.text('Abgesagte Probe'), findsOneWidget);
      expect(find.textContaining('Kolpingheim · Abgesagt'), findsOneWidget);

      await choose('Vergangen');
      // The most recent past events come first.
      expect(y('Abbau'), lessThan(y('Altprobe')));
      expect(find.text('Juli 2026'), findsOneWidget);
      expect(find.text('Leseprobe'), findsNothing);
      await tester.tap(find.text('Zurücksetzen'));
      await tester.pumpAndSettle();
      expect(find.text('Abbau'), findsNothing);

      // The search looks through title and place.
      await tester.enterText(find.byType(TextField), 'pfarr');
      await tester.pumpAndSettle();
      expect(find.text('Leseprobe'), findsOneWidget);
      expect(find.text('Premiere'), findsNothing);

      // Going to the calendar leaves search and filter behind.
      await tester.tap(find.text('Kalender'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.textContaining('ist nichts geplant.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets('a series is one row, what differs from it keeps its own', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = TestServer();
    server.data['events'] = [
      for (var week = -1; week < 6; week++)
        {
          'id': 'series-$week',
          'title': week == 4 ? 'Generalprobe' : 'Dienstagsprobe',
          'type': 'rehearsal',
          'place': week == 2 ? 'Pfarrsaal' : 'Kolpingheim',
          'seriesId': 'series',
          if (week == 1) 'cancelledAt': '2026-09-01T10:00:00Z',
          'startsAt': fixedNow
              .add(Duration(days: 3 + 7 * week))
              .toUtc()
              .toIso8601String(),
          'endsAt': fixedNow
              .add(Duration(days: 3 + 7 * week, hours: 2))
              .toUtc()
              .toIso8601String(),
        },
    ];
    final controller = server.controller();
    await signIn(controller);
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.light),
        home: EventsAdminScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();
    // Weeks 0, 2, 3 and 5 in one row; the cancelled and the renamed one stay.
    final row = find.textContaining('4 Termine bis ');
    expect(row, findsOneWidget);
    expect(find.text('Dienstagsprobe'), findsNWidgets(2));
    expect(find.textContaining('Kolpingheim · Abgesagt'), findsOneWidget);
    expect(find.text('Generalprobe'), findsOneWidget);
    expect(find.textContaining('Pfarrsaal'), findsNothing);
    expect(find.byTooltip('Termin bearbeiten'), findsNWidgets(2));
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.textContaining('Pfarrsaal'), findsOneWidget);
    expect(find.byTooltip('Termin bearbeiten'), findsNWidgets(6));
    // Every event of it opens from there.
    await tester.tap(find.textContaining('Pfarrsaal'));
    await tester.pumpAndSettle();
    expect(find.byType(EventDetailScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('the event editor invites the ensemble of a production', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = TestServer();
    server.data['productions'] = [
      {
        'id': 'winter',
        'title': 'Winterstück',
        'ensemble': [1, 3],
      },
    ];
    final controller = server.controller();
    await signIn(controller);
    expect(controller.ensemblesOf(['winter']), [
      [1, 3],
    ]);
    expect(
      controller.audienceLabel(const [], const [], const ['winter']),
      'Ensemble Winterstück',
    );
    const crew = TheaterMember(id: 3, name: 'Toni');
    const other = TheaterMember(id: 2, name: 'Sam');
    final ensembles = controller.ensemblesOf(['winter']);
    expect(crew.inAudience(const [], const [], ensembles), isTrue);
    expect(other.inAudience(const [], const [], ensembles), isFalse);

    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.light),
        home: EventEditorScreen(controller: controller),
      ),
    );
    await tester.enterText(find.widgetWithText(TextField, 'Titel'), 'Lesung');
    await chooseAudience(tester, ['Winterstück']);
    expect(find.widgetWithText(InputChip, 'Winterstück'), findsOneWidget);
    expect(find.textContaining('Erreicht 2 Personen'), findsOneWidget);
    final save = find.text('Termin speichern');
    await tester.tap(save);
    await tester.pumpAndSettle();
    final body = server.actionBodies.lastWhere(
      (b) => b['action'] == 'event.save',
    );
    expect(body['productionIds'], ['winter']);
    // The ensemble also links the play; there is no second production field.
    expect(body['productionId'], 'winter');
    expect(find.text('Keine Zuordnung'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
}

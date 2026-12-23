import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/events/events.dart';

import 'app_controller_test.dart' show TestServer, fixedNow, signIn;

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
          'EEEE, d. MMMM yyyy · HH:mm',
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
    expect(find.text('Eingeladen: Alle'), findsOneWidget);
    await tester.tap(find.text('Person hinzufügen'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, person.name));
    await tester.pump();
    await tester.tap(find.text('1 übernehmen'));
    await tester.pumpAndSettle();
    expect(find.text('Eingeladen: ${person.name}'), findsOneWidget);
    expect(find.widgetWithText(FilterChip, 'Alle'), findsNothing);
    final save = find.text('Termin speichern');
    await tester.dragUntilVisible(
      save,
      find.byType(ListView).first,
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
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

  testWidgets('event management lists upcoming first and the past collapsed', (
    tester,
  ) async {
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
        for (var i = 0; i < 8; i++) ('Frühere Probe $i', -100 - i * 7),
      ])
        {
          'id': title,
          'title': title,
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
    // Opens at the upcoming events; the past waits collapsed below them.
    expect(find.text('Kommend (2)'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Kommend (2)')).dy,
      lessThan(tester.getTopLeft(find.text('Leseprobe')).dy),
    );
    expect(find.text('Leseprobe').hitTestable(), findsOneWidget);
    double y(String title) =>
        tester.getTopLeft(find.text(title, skipOffstage: false)).dy;
    expect(y('Leseprobe'), lessThan(y('Premiere')));
    expect(find.text('OKTOBER 2026', skipOffstage: false), findsOneWidget);
    expect(y('Premiere'), lessThan(y('Vergangen (10)')));
    expect(find.text('Abbau', skipOffstage: false), findsNothing);
    expect(find.byType(FloatingActionButton), findsOneWidget);
    expect(find.byTooltip('Termin anlegen'), findsNothing);
    await tester.ensureVisible(find.text('Einblenden', skipOffstage: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Einblenden'));
    await tester.pumpAndSettle();
    // The most recent past events come first.
    expect(y('Abbau'), lessThan(y('Altprobe')));
    expect(y('Vergangen (10)'), lessThan(y('Abbau')));
    expect(find.text('JUNI 2026', skipOffstage: false), findsOneWidget);
    await tester.ensureVisible(find.text('Ausblenden', skipOffstage: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ausblenden'));
    await tester.pumpAndSettle();
    expect(find.text('Abbau'), findsNothing);
    expect(find.text('Einblenden'), findsOneWidget);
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
    await tester.tap(find.widgetWithText(FilterChip, 'Winterstück · 2'));
    await tester.pumpAndSettle();
    expect(find.text('Eingeladen: Ensemble Winterstück'), findsOneWidget);
    expect(find.widgetWithText(FilterChip, 'Alle'), findsNothing);
    final save = find.text('Termin speichern');
    await tester.dragUntilVisible(
      save,
      find.byType(ListView).first,
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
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

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/api_client.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/absences/absences.dart';
import 'package:theater_app/features/events/events.dart';
import 'package:theater_app/features/events/ui/schedule_plan.dart';

import 'app_controller_test.dart' show TestServer, fixedNow, signIn;

class _Server extends TestServer {
  _Server(List<JsonMap> events, {this.role = 'member'}) {
    data['events'] = events;
    data['attendanceByEvent'] = <String, Object?>{};
  }
  final String role;
  DateTime now = fixedNow;
  @override
  JsonMap get user => {...super.user, 'role': role};
  @override
  AppController controller({
    MemoryLocalStore? store,
    MemoryCredentialStore? credentials,
    DateTime Function()? clock,
  }) => AppController(
    apiClient: ApiClient(client: MockClient(handle)),
    localStore: store ?? MemoryLocalStore(),
    credentialStore: credentials ?? MemoryCredentialStore(),
    clock: clock ?? () => now,
  );
}

/// [fixedNow] is Saturday, 12 September 2026, at noon.
String _at(Duration offset) => fixedNow.add(offset).toUtc().toIso8601String();

JsonMap _event(String title, Duration start, {JsonMap extra = const {}}) => {
  'id': title,
  'title': title,
  'startsAt': _at(start),
  'endsAt': _at(start + const Duration(hours: 2)),
  'place': 'Probensaal',
  ...extra,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('de'));

  Future<AppController> pump(
    WidgetTester tester,
    TestServer server, {
    Size size = const Size(390, 1400),
    double textScale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = server.controller();
    await signIn(controller);
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(brightness),
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(textScale),
          ),
          child: Scaffold(body: ScheduleScreen(controller: controller)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  Future<void> finish(WidgetTester tester, AppController controller) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  }

  Future<void> filter(WidgetTester tester, ScheduleFilter filter) async {
    await tester.tap(find.widgetWithText(ChoiceChip, filter.label));
    await tester.pumpAndSettle();
  }

  double y(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dy;

  final rows = find.byType(EventRow);

  /// The title of the only row that shows its answers.
  String answering(WidgetTester tester) => tester
      .widgetList<EventRow>(find.byType(EventRow))
      .singleWhere((row) => row.answering)
      .event
      .title;

  testWidgets('groups by this week, next week, months and open dates', (
    tester,
  ) async {
    final server = _Server([
      _event('Vorbei', const Duration(days: -3)),
      _event('Laeuft', const Duration(hours: -1)),
      _event('Morgen', const Duration(days: 1)),
      _event('Montag', const Duration(days: 2)),
      _event('Monatsende', const Duration(days: 14)),
      _event('Januar', const Duration(days: 120)),
      {'id': 'x', 'title': 'Irgendwann', 'place': ''},
    ]);
    server.data['absences'] = [
      {'id': 'a1', 'from': '2026-09-15', 'to': '2026-09-20', 'reason': ''},
      {'id': 'a0', 'from': '2026-08-01', 'to': '2026-08-20', 'reason': ''},
    ];
    final controller = await pump(tester, server);
    final order = [
      'Diese Woche',
      'Laeuft',
      'Morgen',
      'Nächste Woche',
      'Montag',
      'Abwesend 15.09.–20.09.',
      'September 2026',
      'Monatsende',
      'Januar 2027',
      'Januar',
      'Datum offen',
      'Irgendwann',
    ];
    for (var i = 1; i < order.length; i++) {
      expect(
        y(tester, order[i - 1]),
        lessThan(y(tester, order[i])),
        reason: '${order[i - 1]} before ${order[i]}',
      );
    }
    // Past absences and events stay out; the past has only months.
    expect(find.textContaining('Abwesend'), findsOneWidget);
    expect(find.text('Vorbei'), findsNothing);
    expect(find.textContaining('Läuft gerade · '), findsOneWidget);
    await filter(tester, ScheduleFilter.past);
    expect(find.text('September 2026'), findsOneWidget);
    expect(find.text('Vorbei'), findsOneWidget);
    expect(find.textContaining('Abwesend'), findsNothing);
    await filter(tester, ScheduleFilter.upcoming);
    await tester.tap(find.text('Abwesend 15.09.–20.09.'));
    await tester.pumpAndSettle();
    expect(find.byType(AbsencesScreen), findsOneWidget);
    await finish(tester, controller);
  });

  testWidgets('the filter for open responses opens one row after the other', (
    tester,
  ) async {
    final controller = await pump(
      tester,
      _Server([
        for (final (i, title) in ['Eins', 'Zwei', 'Drei', 'Vier'].indexed)
          _event(title, Duration(days: i + 1)),
        _event('Zu', const Duration(days: 6), extra: {'locked': true}),
      ]),
    );
    // In the plan nothing is open until asked for, then at most one row.
    expect(find.byType(RsvpBar), findsNothing);
    await tester.tap(find.text('Antworten').at(1));
    await tester.pumpAndSettle();
    expect(answering(tester), 'Zwei');
    await tester.tap(find.text('Antworten').first);
    await tester.pumpAndSettle();
    expect(answering(tester), 'Eins');
    expect(find.byType(RsvpBar), findsOneWidget);

    expect(
      find.descendant(
        of: find.widgetWithText(ChoiceChip, 'Offen'),
        matching: find.text(' 4'),
      ),
      findsOneWidget,
    );
    await filter(tester, ScheduleFilter.open);
    expect(find.text('Zu'), findsNothing);
    expect(answering(tester), 'Eins');
    await tester.tap(find.text('Antworten').at(1));
    await tester.pumpAndSettle();
    expect(answering(tester), 'Drei');

    // The next one takes over where the answered row was, but not the
    // second tap of a double tap.
    final yes = tester.getCenter(find.text('Bin dabei'));
    await tester.tapAt(yes);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(controller.eventById('Drei')!.response, 'yes');
    expect(answering(tester), 'Vier');
    await tester.tap(find.text('Bin dabei'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(controller.eventById('Vier')!.response, 'open');
    await tester.tap(find.text('Bin dabei'));
    await tester.pumpAndSettle();
    expect(controller.eventById('Vier')!.response, 'yes');
    // None left behind it: back to the first.
    expect(answering(tester), 'Eins');
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('Bin dabei'));
      await tester.pumpAndSettle();
    }
    expect(find.text('Keine offenen Rückmeldungen.'), findsOneWidget);
    await finish(tester, controller);
  });

  testWidgets('an offline answer moves on as well and stays queued', (
    tester,
  ) async {
    final server = _Server([
      _event('Eins', const Duration(days: 1)),
      _event('Zwei', const Duration(days: 2)),
    ]);
    final controller = await pump(tester, server);
    server.offline = true;
    await filter(tester, ScheduleFilter.open);
    await tester.tap(find.text('Bin dabei'));
    await tester.pumpAndSettle();
    expect(controller.responsePending('Eins'), isTrue);
    expect(answering(tester), 'Zwei');
    await filter(tester, ScheduleFilter.attending);
    expect(find.text('Eins'), findsOneWidget);
    await finish(tester, controller);
  });

  testWidgets('on wide screens answers are given beside the list', (
    tester,
  ) async {
    final controller = await pump(
      tester,
      _Server([
        _event('Eins', const Duration(days: 1)),
        _event('Zwei', const Duration(days: 2)),
      ]),
      size: const Size(1280, 800),
    );
    await filter(tester, ScheduleFilter.open);
    await tester.tap(find.text('Antworten').last);
    await tester.pumpAndSettle();
    expect(find.byType(RsvpBar), findsNothing);
    expect(find.byType(RsvpPanel), findsOneWidget);
    EventDetailContent detail() =>
        tester.widget<EventDetailContent>(find.byType(EventDetailContent));
    expect(detail().event.title, 'Zwei');
    await tester.tap(find.text('Bin dabei'));
    await tester.pumpAndSettle();
    // Answered and gone from the list, but still there to see.
    expect(find.widgetWithText(EventRow, 'Zwei'), findsNothing);
    expect(detail().event.title, 'Zwei');
    expect(find.text('Rückmeldung gespeichert'), findsOneWidget);
    await finish(tester, controller);
  });

  testWidgets('the time alone moves events on', (tester) async {
    final server = _Server([
      _event('Gleich', const Duration(minutes: 30)),
      _event('Morgen', const Duration(days: 1)),
    ]);
    final controller = await pump(tester, server);
    expect(find.textContaining('Heute · '), findsOneWidget);
    server.now = fixedNow.add(const Duration(hours: 1));
    await controller.setPreference('test.change', 1);
    await tester.pumpAndSettle();
    expect(find.textContaining('Läuft gerade · '), findsOneWidget);
    server.now = fixedNow.add(const Duration(hours: 3));
    await controller.setPreference('test.change', 2);
    await tester.pumpAndSettle();
    expect(find.text('Gleich'), findsNothing);
    await finish(tester, controller);
  });

  for (final brightness in Brightness.values) {
    testWidgets('long titles fit at twice the text size, ${brightness.name}', (
      tester,
    ) async {
      final controller = await pump(
        tester,
        _Server([
          _event(
            'Hauptprobe in Kostüm und Maske mit Licht, Ton und Umbauten',
            const Duration(days: 1),
            extra: {
              'place':
                  'Kolpinghaus Ramsen, Großer Saal, Musterstraße 12, 67305 '
                  'Ramsen, Eingang über den Hof',
            },
          ),
          _event(
            'Sprechprobe',
            const Duration(days: 2),
            extra: {
              'cancelledAt': _at(Duration.zero),
              'cancelReason': 'Heizung im Saal ist ausgefallen',
            },
          ),
        ], role: 'admin'),
        size: const Size(320, 1600),
        textScale: 2,
        brightness: brightness,
      );
      await filter(tester, ScheduleFilter.open);
      expect(find.byType(RsvpBar), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Kalender'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Zeichen erklären'));
      await tester.tap(find.text('Zeichen erklären'));
      await tester.pumpAndSettle();
      expect(find.text('Zugesagt'), findsOneWidget);
      await finish(tester, controller);
    });
  }

  testWidgets('rows are kept while nothing they show has changed', (
    tester,
  ) async {
    final event = _event('Eins', const Duration(days: 1));
    final server = _Server([
      event,
      // The next one as soon as the first is not.
      _event('Zwei', const Duration(days: 2)),
      _event('Drei', const Duration(days: 3)),
    ]);
    final controller = await pump(tester, server);
    EventRow row(String title) =>
        tester.widget(find.ancestor(of: find.text(title), matching: rows));

    /// Everything the rows show, in words and signs.
    List<String> shown() => [
      for (final widget in tester.widgetList(
        find.descendant(
          of: rows,
          matching: find.byWidgetPredicate((w) => w is RichText || w is Icon),
        ),
      ))
        widget is RichText
            ? '${widget.text.toPlainText()} ${widget.text.style?.color}'
            : '${(widget as Icon).icon} ${widget.color}',
    ];
    final attendance = server.data['attendanceByEvent'] as JsonMap;
    for (final change in <JsonMap>[
      {'place': 'Aula'},
      {'startsAt': _at(const Duration(days: 1, hours: 1))},
      {'endsAt': _at(const Duration(days: 1, hours: 5))},
      {'time': 'nach Absprache'},
      {'type': 'performance'},
      {'autoAccept': true},
      {'autoAccept': false},
      {'locked': true},
      {'locked': false},
      {'addressedToMe': false},
      {'addressedToMe': true},
      {'cancelledAt': _at(Duration.zero)},
      {'cancelReason': 'Saal belegt'},
      {'cancelledAt': null},
      {'response': 'yes'},
      {'response': 'no'},
    ]) {
      final before = shown(), other = row('Drei');
      if (change['response'] case final String response) {
        attendance['Eins'] = response;
      } else {
        event.addAll(change);
      }
      await controller.refresh();
      await tester.pumpAndSettle();
      final after = shown();
      expect(after, isNot(before), reason: '$change shows');
      expect(row('Drei'), same(other), reason: '$change leaves other rows');
      // Built from scratch the list looks the same.
      await tester.tap(find.byTooltip('Kalender'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Liste'));
      await tester.pumpAndSettle();
      expect(shown(), after, reason: '$change shows completely');
    }
    await finish(tester, controller);
  });

  testWidgets('rows out of sight follow the data as well', (tester) async {
    final events = [
      for (var i = 0; i < 40; i++) _event('Probe $i', Duration(days: 1 + i)),
    ];
    final server = _Server(events);
    final controller = await pump(tester, server);
    final list = Scrollable.of(tester.element(rows.first)).position;
    expect(find.text('Probe 1'), findsOneWidget);
    list.jumpTo(2000);
    await tester.pumpAndSettle();
    expect(find.text('Probe 0'), findsNothing);
    // Kept, although out of sight.
    expect(find.text('Probe 0', skipOffstage: false), findsOneWidget);

    events[0]['title'] = 'Leseprobe';
    events.removeAt(1);
    await controller.refresh();
    await tester.pumpAndSettle();
    list.jumpTo(0);
    await tester.pumpAndSettle();
    expect(find.text('Leseprobe'), findsOneWidget);
    expect(find.text('Probe 0', skipOffstage: false), findsNothing);
    expect(find.text('Probe 1', skipOffstage: false), findsNothing);
    expect(y(tester, 'Leseprobe'), lessThan(y(tester, 'Probe 2')));
    await finish(tester, controller);
  });

  testWidgets('the calendar shows only the weeks of its month', (tester) async {
    final controller = await pump(
      tester,
      _Server([_event('Eins', const Duration(days: 1))]),
    );
    await tester.tap(find.byTooltip('Kalender'));
    await tester.pumpAndSettle();
    int days() => tester
        .widgetList(
          find.descendant(
            of: find.byType(RehearsalCalendar),
            matching: find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.selected != null,
            ),
          ),
        )
        .length;
    // September 2026 begins on a Tuesday and touches five weeks.
    expect(days(), 35);
    for (var i = 0; i < 5; i++) {
      await tester.tap(find.byTooltip('Nächster Monat'));
      await tester.pumpAndSettle();
    }
    // February 2027 is four whole weeks.
    expect(find.text('Februar 2027'), findsOneWidget);
    expect(days(), 28);
    await finish(tester, controller);
  });
}

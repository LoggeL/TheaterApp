import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/json.dart';
import 'package:theater_app/data/api_client.dart';
import 'package:theater_app/features/events/domain/event_format.dart';
import 'package:theater_app/features/events/ui/rsvp/rsvp_actions.dart';
import 'package:theater_app/features/events/ui/rsvp/rsvp_bar.dart';
import 'package:theater_app/features/today/today.dart';

import 'app_controller_test.dart' show TestServer, fixedNow, signIn;

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  for (final answered in [false, true]) {
    testWidgets(
      answered
          ? 'an answered event says so in one line and can be changed'
          : 'open events can be answered on the start page',
      (tester) async {
        tester.view.physicalSize = const Size(390, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final start = fixedNow.add(const Duration(days: 2));
        final server = TestServer();
        server.data['events'] = [
          {
            'id': 'next',
            'title': 'Szenenprobe',
            'startsAt': start.toUtc().toIso8601String(),
            'endsAt': start
                .add(const Duration(hours: 2))
                .toUtc()
                .toIso8601String(),
            'place': 'Kolpingheim',
          },
        ];
        server.data['attendanceByEvent'] = answered ? {'next': 'yes'} : {};
        final controller = server.controller();
        await signIn(controller);
        await tester.pumpWidget(
          MaterialApp(
            theme: StageTheme.build(Brightness.light),
            home: Scaffold(
              // The app shell rebuilds the start page on controller changes.
              body: ListenableBuilder(
                listenable: controller,
                builder: (_, _) => TodayScreen(
                  controller: controller,
                  onPlan: () {},
                  onScripts: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final compact = find.byKey(const ValueKey('today-next-compact'));
        if (answered) {
          expect(find.text('Bin dabei'), findsNothing);
          expect(compact, findsOneWidget);
          expect(find.text('Du bist dabei'), findsOneWidget);
          // The three answers come back to change it, without leaving.
          await tester.tap(find.text('Ändern'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Kann nicht'));
          await tester.pumpAndSettle();
          await tester.tap(find.widgetWithText(FilledButton, 'Absagen'));
          await tester.pumpAndSettle();
          expect(controller.events.single.response, 'no');
        } else {
          expect(compact, findsNothing);
          await tester.tap(find.text('Kann nicht'));
          await tester.pumpAndSettle();
          expect(find.text('Teilnahme absagen?'), findsOneWidget);
          await tester.tapAt(const Offset(20, 20));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Bin dabei'));
          await tester.pumpAndSettle();
          final body = server.actionBodies.last;
          expect(
            [body['action'], body['eventId'], body['status']],
            ['attendance', 'next', 'yes'],
          );
          expect(find.text('Bin dabei'), findsNothing);
          expect(compact, findsOneWidget);
          expect(find.text('Du bist dabei'), findsOneWidget);
          expect(find.byType(SnackBar), findsNothing);
          expect(find.text('Rückgängig'), findsNothing);
          // Open the answered event, check which occurrence the sheet names,
          // then cancel without touching the stored commitment.
          await tester.tap(find.text('Szenenprobe'));
          await tester.pumpAndSettle();
          expect(find.text('Rückmeldung zurücknehmen'), findsNothing);
          await tester.tap(find.text('Kann nicht'));
          await tester.pumpAndSettle();
          final sheet = find.byType(BottomSheet);
          final event = controller.events.single;
          expect(
            find.descendant(of: sheet, matching: find.text(event.title)),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: sheet,
              matching: find.text('${eventDate(event)} · ${eventTime(event)}'),
            ),
            findsOneWidget,
          );
          await tester.tap(find.text('Abbrechen'));
          await tester.pumpAndSettle();
          expect(controller.events.single.response, 'yes');
          expect(server.actionBodies.map((a) => a['status']), ['yes']);
          await tester.tap(find.text('Kann nicht'));
          await tester.pumpAndSettle();
          await tester.tap(find.widgetWithText(FilledButton, 'Absagen'));
          await tester.pumpAndSettle();
          expect(controller.events.single.response, 'no');
          expect(server.actionBodies.map((a) => a['status']), ['yes', 'no']);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        controller.dispose();
      },
    );
  }

  testWidgets('an event where everyone counts as attending asks nothing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final start = fixedNow.add(const Duration(days: 2));
    final server = TestServer();
    server.data['events'] = [
      {
        'id': 'next',
        'title': 'Bühnenbau',
        'startsAt': start.toUtc().toIso8601String(),
        'endsAt': start.add(const Duration(hours: 2)).toUtc().toIso8601String(),
        'place': 'Kolpingheim',
        'autoAccept': true,
        'implicitYes': true,
      },
    ];
    server.data['attendanceByEvent'] = <String, dynamic>{};
    final controller = server.controller();
    await signIn(controller);
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.light),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: controller,
            builder: (_, _) => TodayScreen(
              controller: controller,
              onPlan: () {},
              onScripts: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bin dabei'), findsNothing);
    expect(find.byKey(const ValueKey('today-next-compact')), findsOneWidget);
    expect(find.text('Du bist eingeplant'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('offline commitments are marked locally and cannot be undone', (
    tester,
  ) async {
    final start = fixedNow.add(const Duration(days: 2));
    final server = _serverWith(
      start: start,
      end: start.add(const Duration(hours: 2)),
    );
    final controller = server.controller();
    await signIn(controller);
    server.offline = true;
    await _pumpToday(tester, controller);
    await tester.tap(find.text('Bin dabei'));
    await tester.pumpAndSettle();
    expect(find.text('Auf diesem Gerät vorgemerkt'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    await expectLater(
      controller.respond('next', 'open'),
      throwsA(isA<ApiException>()),
    );
    expect(controller.outbox.single.payload['status'], 'yes');
    server.offline = false;
    await controller.refresh();
    await tester.pumpAndSettle();
    expect(controller.outbox, isEmpty);
    expect(find.text('Du bist dabei'), findsOneWidget);
    expect(find.text('Auf diesem Gerät vorgemerkt'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('a rejected commitment still reports the error', (tester) async {
    final start = fixedNow.add(const Duration(days: 2));
    final server = _serverWith(
      start: start,
      end: start.add(const Duration(hours: 2)),
    );
    final controller = server.controller();
    await signIn(controller);
    server.actionStatus = 409;
    await _pumpToday(tester, controller);
    await tester.tap(find.text('Bin dabei'));
    await tester.pumpAndSettle();
    expect(controller.events.single.response, 'open');
    expect(find.textContaining('Termin inzwischen gesperrt'), findsOneWidget);
    expect(find.text('Rückgängig'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('late without an end time is saved with the time open', (
    tester,
  ) async {
    final server = _serverWith(
      start: fixedNow.add(const Duration(days: 2)),
      end: null,
    );
    final controller = server.controller();
    await signIn(controller);
    await _pumpToday(tester, controller);
    await tester.tap(find.text('Komme später'));
    await tester.pumpAndSettle();
    // No time picker: there is no window to pick a time in.
    expect(find.byType(TimePickerDialog), findsNothing);
    final body = server.actionBodies.last;
    expect(
      [body['action'], body['status'], body['expectedArrivalAt']],
      ['attendance', 'late', null],
    );
    expect(controller.events.single.response, 'late');
    expect(find.text('Du kommst später'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    await tester.tap(find.text('Szenenprobe'));
    await tester.pumpAndSettle();
    expect(find.text('Rückmeldung zurücknehmen'), findsNothing);
    expect(find.text('Kann nicht'), findsOneWidget);
    await expectLater(
      controller.respond('next', 'open'),
      throwsA(isA<ApiException>()),
    );
    expect(controller.events.single.response, 'late');
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('an arrival outside the event is not sent', (tester) async {
    final start = fixedNow.add(const Duration(days: 2));
    final server = _serverWith(
      start: start,
      end: start.add(const Duration(hours: 2)),
    );
    final controller = server.controller();
    await signIn(controller);
    final sent = server.actionBodies.length;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: StageTheme.ink,
          body: RsvpBar(
            event: controller.events.single,
            controller: controller,
            onDark: true,
            pickArrival: (_, event) async => LateArrival(
              event.startsAt!.subtract(const Duration(minutes: 30)),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Komme später'));
    await tester.pumpAndSettle();
    expect(server.actionBodies.length, sent);
    expect(controller.events.single.response, 'open');
    final event = controller.events.single;
    final hm = DateFormat.Hm('de');
    expect(
      find.text(
        'Die Ankunft muss zwischen ${hm.format(event.startsAt!)} und '
        '${hm.format(event.endsAt!)} Uhr liegen.',
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('shortly before the start declining points to the direction', (
    tester,
  ) async {
    final start = fixedNow.add(const Duration(minutes: 30));
    final server = _serverWith(
      start: start,
      end: start.add(const Duration(hours: 2)),
    );
    final controller = server.controller();
    await signIn(controller);
    await _pumpToday(tester, controller);
    expect(
      find.text(
        'Absage nicht mehr möglich – bitte melde dich direkt bei der '
        'Probenleitung.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Kann nicht'));
    await tester.pumpAndSettle();
    expect(find.text('Teilnahme absagen?'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  for (final calm in [false, true]) {
    testWidgets(
      'a double tap answers one item only${calm ? ', without motion too' : ''}',
      (tester) async {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            FakeAccessibilityFeatures(disableAnimations: calm);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        String at(int days, [int hours = 0]) => fixedNow
            .add(Duration(days: days, hours: hours))
            .toUtc()
            .toIso8601String();
        final server = TestServer();
        server.data['events'] = [
          for (final (i, id) in ['next', 'a', 'b', 'c'].indexed)
            {
              'id': id,
              'title': 'Probe $id',
              'startsAt': at(i + 1),
              'endsAt': at(i + 1, 2),
              'place': 'Kolpingheim',
            },
        ];
        server.data['attendanceByEvent'] = {'next': 'yes'};
        server.data['polls'] = [
          for (final id in ['p', 'q'])
            {
              'id': id,
              'title': 'Umfrage $id',
              'options': [
                {'id': 'x', 'label': 'Pizza', 'votes': 0},
              ],
            },
        ];
        server.override = (request) {
          if (!request.url.path.contains('/actions')) return null;
          final id = jsonMap(jsonDecode(request.body))['pollId'];
          for (final poll in server.data['polls'] as List<JsonMap>) {
            if (poll['id'] == id) poll['choice'] = 'x';
          }
          return null;
        };
        final controller = server.controller();
        await signIn(controller);
        await _pumpToday(tester, controller);
        List<Object?> sent() => [
          for (final b in server.actionBodies) b['eventId'] ?? b['pollId'],
        ];
        // Each second tap finds the next item where the first one was. The
        // first item of all takes a tap at once, the others after a moment.
        for (final (i, (id, answer, wait)) in [
          ('today-open-a', 'Bin dabei', 16),
          ('today-open-b', 'Bin dabei', 150),
          ('today-open-c', 'Bin dabei', 350),
          ('today-poll-p', 'Pizza', 150),
          ('today-poll-q', 'Pizza', 16),
        ].indexed) {
          final button = find.descendant(
            of: find.byKey(ValueKey(id)),
            matching: find.text(answer),
          );
          await tester.ensureVisible(button);
          await tester.pump();
          final place = tester.getCenter(button);
          await tester.tapAt(place);
          await tester.pump();
          await tester.pump(Duration(milliseconds: wait));
          await tester.tapAt(place);
          await tester.pump();
          expect(sent(), hasLength(i + 1), reason: 'after $id');
          await tester.pump(const Duration(milliseconds: 450));
          await tester.pump();
        }
        expect(sent(), ['a', 'b', 'c', 'p', 'q']);

        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
        controller.dispose();
      },
    );
  }
}

TestServer _serverWith({required DateTime start, required DateTime? end}) =>
    TestServer()
      ..data['events'] = [
        {
          'id': 'next',
          'title': 'Szenenprobe',
          'startsAt': start.toUtc().toIso8601String(),
          'endsAt': end?.toUtc().toIso8601String(),
          'place': 'Kolpingheim',
        },
      ]
      ..data['attendanceByEvent'] = {};

Future<void> _pumpToday(WidgetTester tester, AppController controller) async {
  tester.view.physicalSize = const Size(390, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.build(Brightness.light),
      home: Scaffold(
        body: ListenableBuilder(
          listenable: controller,
          builder: (_, _) => TodayScreen(
            controller: controller,
            onPlan: () {},
            onScripts: () {},
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

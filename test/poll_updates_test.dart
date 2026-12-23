import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/features/messages/messages.dart';
import 'package:theater_app/features/polls/polls.dart';

import 'app_controller_test.dart'
    show TestServer, fixedNow, runningClock, signIn;
import 'communication_test.dart' show poll;

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  const title = 'Wer kommt zum Sommerfest?';
  // Each page, and what it says once the deadline has passed.
  for (final (name, page, after) in [
    ('the Post tab', (c) => CommunicationScreen(controller: c), null),
    ('the list of polls', (c) => PollsScreen(controller: c), 'Beendet'),
    (
      'a poll',
      (c) => PollDetailScreen(controller: c, pollId: 'p'),
      'Abgeschlossen',
    ),
  ]) {
    testWidgets('$name waits calmly for a deadline a month ahead', (
      tester,
    ) async {
      final server = TestServer();
      server.data['polls'] = [
        poll(
          'p',
          title,
          closesAt: fixedNow
              .add(const Duration(days: 30))
              .toUtc()
              .toIso8601String(),
        ),
      ];
      final c = server.controller(clock: runningClock(tester));
      await signIn(c);
      // A browser keeps the lower 32 bits of a timer's milliseconds.
      var planned = 0, overflows = 0, timers = 0;
      await runZoned(
        () async {
          await tester.pumpWidget(
            MaterialApp(
              theme: StageTheme.build(Brightness.light),
              home: page(c),
            ),
          );
          await tester.pump();
          planned = 0;
          for (var i = 0; i < 60; i++) {
            await tester.pump(const Duration(milliseconds: 16));
          }
          expect(overflows, 0);
          expect(planned, 0, reason: 'nothing changed in that second');
          expect(find.text(title), findsOneWidget);

          for (var day = 0; day < 31; day++) {
            await tester.pump(const Duration(days: 1));
          }
          await tester.pump();
        },
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, duration, callback) {
            final ms = duration.inMilliseconds, kept = ms.toSigned(32);
            // A loop ends here instead of filling the memory.
            if (++timers > 500) throw StateError('Timers without end');
            planned++;
            if (kept != ms) overflows++;
            return parent.createTimer(
              zone,
              kept == ms ? duration : const Duration(milliseconds: 4),
              callback,
            );
          },
        ),
      );
      expect(overflows, 0);
      // The deadline itself is not missed.
      if (after == null) {
        expect(find.text(title), findsNothing);
      } else {
        expect(find.textContaining(after), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });
  }
}

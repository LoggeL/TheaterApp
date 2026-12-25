import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/features/events/events.dart';

import 'app_controller_test.dart' show TestServer, fixedNow, signIn;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('de'));

  TestServer server() {
    // The schedule follows the controller clock.
    final now = fixedNow;
    String at(Duration offset) => now.add(offset).toUtc().toIso8601String();
    final result = TestServer();
    result.data['events'] = [
      {
        'id': 'running',
        'title': 'Laufende Probe',
        'kind': 'rehearsal',
        'startsAt': at(const Duration(minutes: -30)),
        'endsAt': at(const Duration(minutes: 90)),
      },
      {
        'id': 'premiere',
        'title': 'Premiere',
        'kind': 'performance',
        'startsAt': at(const Duration(days: 2)),
        'endsAt': at(const Duration(days: 2, hours: 3)),
      },
      {
        'id': 'past',
        'title': 'Alte Probe',
        'kind': 'rehearsal',
        'startsAt': at(const Duration(days: -3)),
        'endsAt': at(const Duration(days: -3, hours: 2)),
      },
    ];
    result.data['attendanceByEvent'] = {'running': 'yes'};
    return result;
  }

  for (final brightness in Brightness.values) {
    testWidgets('agenda highlights running, prominent and open events '
        'in ${brightness.name} mode', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final controller = server().controller();
      await signIn(controller);
      await tester.pumpWidget(
        MaterialApp(
          theme: StageTheme.build(brightness),
          home: Scaffold(body: ScheduleScreen(controller: controller)),
        ),
      );
      await tester.pumpAndSettle();
      // The running event is also the earliest one still ahead.
      expect(find.textContaining('Läuft gerade · '), findsOneWidget);
      expect(find.textContaining('Als Nächstes'), findsNothing);
      // A performance stands out by its filled date and is named in words.
      Color dateFill(String title) =>
          ((tester
                      .widget<Container>(
                        find.descendant(
                          of: find.descendant(
                            of: find.widgetWithText(EventRow, title),
                            matching: find.byType(EventDateBlock),
                          ),
                          matching: find.byType(Container),
                        ),
                      )
                      .decoration!
                  as BoxDecoration)
              .color)!;
      expect(dateFill('Premiere'), StageTheme.orangeDeep);
      expect(dateFill('Laufende Probe').a, lessThan(1));
      expect(
        find.descendant(
          of: find.widgetWithText(EventRow, 'Premiere'),
          matching: find.bySemanticsLabel(RegExp('Aufführung')),
        ),
        findsOneWidget,
      );
      final badges = tester
          .widgetList<RsvpStatusBadge>(find.byType(RsvpStatusBadge))
          .toList();
      expect(badges.every((badge) => badge.emphasizeOpen), isTrue);
      expect(badges.map((badge) => badge.status), containsAll(['yes', 'open']));
      expect(
        find.descendant(
          of: find.byType(EventRow),
          matching: find.byType(Opacity),
        ),
        findsNothing,
      );

      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Vergangen'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Vergangen'));
      await tester.pumpAndSettle();
      // The past steps back in colour, without a translucent layer.
      expect(
        tester.widget<Text>(find.text('Alte Probe')).style!.color,
        StageTheme.build(brightness).colorScheme.onSurfaceVariant,
      );
      expect(
        find.descendant(
          of: find.byType(EventRow),
          matching: find.byType(Opacity),
        ),
        findsNothing,
      );
      expect(
        tester
            .widget<RsvpStatusBadge>(find.byType(RsvpStatusBadge))
            .emphasizeOpen,
        isFalse,
      );

      await tester.tap(find.byTooltip('Kalender'));
      await tester.pumpAndSettle();
      expect(find.byType(RehearsalCalendar), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    });
  }

  testWidgets('desktop agenda marks the next event once it is not running', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1360, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final backend = server();
    backend.data['events'] = [
      for (final event in backend.data['events'] as List)
        if ((event as Map)['id'] != 'running') event,
    ];
    final controller = backend.controller();
    await signIn(controller);
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.dark),
        home: Scaffold(body: ScheduleScreen(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    final tile = find.byKey(const ValueKey('schedule-event-premiere'));
    expect(
      find.descendant(
        of: tile,
        matching: find.textContaining('Als Nächstes · '),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tile, matching: find.byType(RsvpStatusBadge)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(EventDetailContent),
        matching: find.byType(EventKindPill),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
}

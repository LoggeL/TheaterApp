import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/today/today.dart';
import 'package:theater_app/shared/widgets.dart';
import 'package:theater_app/shared/widgets/visible_listenable_builder.dart';

import 'app_controller_test.dart' show TestServer, fixedNow, signIn;

JsonMap _event(String id, int days) {
  final start = fixedNow.add(Duration(days: days));
  return {
    'id': id,
    'title': 'Probe $id',
    'startsAt': start.toUtc().toIso8601String(),
    'endsAt': start.add(const Duration(hours: 2)).toUtc().toIso8601String(),
    'place': 'Kolpingheim',
    'type': 'rehearsal',
    'people': 4,
  };
}

/// A full start page: an open next event, three more open ones, answered ones
/// for "Demnächst", unread messages, a poll and a slot pool.
TestServer _busyServer() => TestServer()
  ..data['events'] = [
    for (final (i, id) in ['next', 'a', 'b', 'c', 'x', 'y', 'z'].indexed)
      _event(id, i + 1),
  ]
  ..data['attendanceByEvent'] = <String, dynamic>{
    'x': 'yes',
    'y': 'yes',
    'z': 'yes',
  }
  ..data['messages'] = [
    for (final id in ['m1', 'm2'])
      {'id': id, 'title': 'Mitteilung $id', 'body': 'Text', 'read': false},
  ]
  ..data['polls'] = [
    {
      'id': 'p',
      'title': 'Welche Bühne?',
      'options': [
        {'id': 'a', 'label': 'Saal', 'votes': 2},
        {'id': 'b', 'label': 'Foyer', 'votes': 1},
      ],
    },
  ];

/// The page as the shell shows it: it hands down every change.
Future<void> _pump(WidgetTester tester, AppController controller) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.build(Brightness.light),
      home: Scaffold(
        body: VisibleListenableBuilder(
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

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  testWidgets('everything the page shows follows the data', (tester) async {
    tester.view.physicalSize = const Size(390, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = _busyServer();
    final controller = server.controller();
    await signIn(controller);
    await _pump(tester, controller);

    /// Changes one field on the server; the page shows [after] then.
    Future<void> changes(
      JsonMap item,
      String field,
      Object? to,
      String after,
    ) async {
      expect(find.textContaining(after), findsNothing, reason: after);
      item[field] = to;
      await controller.refresh(silent: true);
      await tester.pumpAndSettle();
      expect(find.textContaining(after), findsWidgets, reason: '$field: $to');
    }

    JsonMap item(String list, int i) =>
        (server.data[list] as List)[i] as JsonMap;
    await changes(item('events', 0), 'title', 'Neuer Titel', 'Neuer Titel');
    await changes(item('events', 0), 'place', 'Turnhalle', 'Turnhalle');
    await changes(item('events', 0), 'type', 'dress', 'Generalprobe');
    await changes(item('events', 1), 'title', 'Sprechprobe', 'Sprechprobe');
    await changes(item('events', 5), 'place', 'Klosterhof', 'Klosterhof');
    await changes(item('messages', 0), 'title', 'Neu betitelt', 'Neu betitelt');
    await changes(item('polls', 0), 'title', 'Welcher Saal?', 'Welcher Saal?');
    await tester.tap(find.text('Welcher Saal?'));
    await tester.pumpAndSettle();
    final option = (item('polls', 0)['options'] as List).first as JsonMap;
    await changes(option, 'label', 'Aula', 'Aula');
    await changes(option, 'votes', 41, '41');
    await changes(
      item('events', 5),
      'cancelledAt',
      fixedNow.toUtc().toIso8601String(),
      'Abgesagt',
    );
    await changes(
      server.data['attendanceByEvent'] as JsonMap,
      'next',
      'yes',
      'Du bist dabei',
    );
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('a change rebuilds only what it concerns', (tester) async {
    tester.view.physicalSize = const Size(390, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = _busyServer();
    final controller = server.controller();
    await signIn(controller);
    await _pump(tester, controller);
    addTearDown(() => debugOnRebuildDirtyWidget = null);

    Future<int> built(Future<void> Function() change) async {
      var count = 0;
      debugOnRebuildDirtyWidget = (element, _) {
        if (element.findAncestorWidgetOfExactType<TodayScreen>() != null) {
          count++;
        }
      };
      await change();
      await tester.pumpAndSettle();
      debugOnRebuildDirtyWidget = null;
      return count;
    }

    // Before the sections were kept, each of the first three rebuilt all 977
    // widgets of this page, the answer 870.
    expect(await built(() => controller.setPreference('x', 1)), 0);
    expect(await built(() => controller.refresh()), 0);
    expect(
      await built(() {
        (server.data['events'] as List).first['people'] = 5;
        return controller.refresh(silent: true);
      }),
      0,
    );
    final card = tester.widget(find.byType(SpotlightCard));
    expect(await built(() => controller.respond('b', 'yes')), lessThan(450));
    expect(tester.widget(find.byType(SpotlightCard)), same(card));
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
}

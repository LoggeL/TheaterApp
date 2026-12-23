import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/events/events.dart';
import 'package:theater_app/main.dart';
import 'package:theater_app/shared/navigation.dart';

import 'app_controller_test.dart' show TestServer, fixedNow, signIn;

/// Prints the numbers: `flutter test --dart-define=MEASURE=true <this file>`.
const _measure = bool.fromEnvironment('MEASURE');

/// 40 people and 150 events, most of them still ahead, as in a full season.
class BigServer extends TestServer {
  BigServer({this.manager = false}) {
    data['members'] = [
      for (var i = 1; i <= 40; i++)
        {
          'id': i,
          'name': 'Person Nummer $i',
          'roleIds': [i.isEven ? 'role-2' : 'role-3'],
          'active': true,
        },
    ];
    data['events'] = [for (var i = 0; i < 150; i++) _event(i)];
    data['attendanceByEvent'] = {
      for (var i = 0; i < 150; i++)
        if (i % 3 == 0) 'e$i': i.isEven ? 'yes' : 'no',
    };
    data['memberAttendanceByEvent'] = {
      for (var i = 0; i < 150; i++)
        'e$i': {
          for (var p = 1; p <= 40; p++)
            if (p % 4 != 0) '$p': const ['yes', 'late', 'no'][p % 3],
        },
    };
  }
  final bool manager;

  @override
  JsonMap get user => {
    ...super.user,
    'role': manager ? 'admin' : 'member',
    'personId': 1,
  };

  static JsonMap _event(int i) {
    final start = fixedNow.add(Duration(days: i * 2 - 60, hours: 7));
    return {
      'id': 'e$i',
      'title': i % 7 == 0
          ? 'Hauptprobe in Kostüm und Maske mit Licht und Ton $i'
          : 'Szenenprobe $i',
      'startsAt': start.toUtc().toIso8601String(),
      'endsAt': start.add(const Duration(hours: 2)).toUtc().toIso8601String(),
      'place': 'Kolpingheim · Großer Saal',
      'type': const ['rehearsal', 'dress', 'performance', 'meeting'][i % 4],
      'description':
          'Bitte um 17:30 Uhr in der Maske sein. Kostüme hängen beschriftet '
          'an der Stange hinter der Bühne.',
      'personIds': i % 5 == 0 ? [for (var p = 1; p <= 40; p++) p] : const [],
      'productionId': 'demo-midnight',
      'sceneIds': ['1', '2'],
      'version': 1,
    };
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('de'));
  tearDown(() => debugOnRebuildDirtyWidget = null);

  Future<AppController> start(
    WidgetTester tester, {
    bool manager = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final controller = BigServer(manager: manager).controller();
    await signIn(controller);
    await tester.pumpWidget(
      TheaterApp(controller: controller, enableDeviceServices: false),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  /// What was built while [action] ran and everything settled: [own] are the
  /// widgets of the list and the detail page, [built] includes the shell and
  /// the page transition of the test platform.
  Future<_Cost> count(
    WidgetTester tester,
    Future<void> Function() action,
  ) async {
    final cost = _Cost();
    final frame = Stopwatch();
    debugOnRebuildDirtyWidget = (element, _) {
      cost.built++;
      element.visitAncestorElements((ancestor) {
        final own =
            ancestor.widget is ScheduleScreen ||
            ancestor.widget is EventDetailScreen;
        if (own) cost.own++;
        return !own;
      });
    };
    await action();
    do {
      frame
        ..reset()
        ..start();
      await tester.pump(const Duration(milliseconds: 16));
      final ms = frame.elapsedMicroseconds / 1000;
      cost.frames++;
      cost.ms += ms;
      if (ms > cost.longest) cost.longest = ms;
    } while (tester.binding.hasScheduledFrame && cost.frames < 200);
    debugOnRebuildDirtyWidget = null;
    return cost;
  }

  Future<void> openDetail(
    WidgetTester tester,
    AppController c,
    String id,
  ) async {
    // Completes only when the page is left again.
    unawaited(
      openPage(
        tester.element(find.byType(ScheduleScreen)),
        EventDetailScreen(controller: c, eventId: id),
      ),
    );
  }

  Future<void> closeDetail(WidgetTester tester) async =>
      Navigator.of(tester.element(find.byType(EventDetailScreen))).pop();

  testWidgets('a notification without new data builds nothing again', (
    tester,
  ) async {
    final c = await start(tester, manager: true);
    await tester.tap(find.text('Termine'));
    await tester.pumpAndSettle();
    final list = await count(tester, () => c.setPreference('test.change', 1));
    // The listening widgets themselves, but no row and no filter.
    expect(list.own, lessThan(10));

    await openDetail(tester, c, 'e40');
    await tester.pumpAndSettle();
    final detail = await count(tester, () => c.setPreference('test.change', 2));
    expect(detail.own, lessThan(20));

    // An answer reaches the page and, once it shows again, the list.
    unawaited(c.respond('e40', 'yes'));
    await tester.pumpAndSettle();
    expect(find.text('Rückmeldung gespeichert'), findsOneWidget);
    await closeDetail(tester);
    await tester.pumpAndSettle();
    expect(c.eventById('e40')!.response, 'yes');
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('scrolling builds a row once and with few widgets', (
    tester,
  ) async {
    final c = await start(tester);
    await tester.tap(find.text('Termine'));
    await tester.pumpAndSettle();
    final list = Scrollable.of(
      tester.element(find.byType(EventRow).first),
    ).position;
    int rows() => find.byType(EventRow, skipOffstage: false).evaluate().length;
    // As a finger does it: many small steps, and the rows come one by one.
    Future<_Cost> scroll(double step) async {
      final cost = _Cost();
      for (var i = 0; i < 60; i++) {
        final part = await count(
          tester,
          () async => list.jumpTo(list.pixels + step),
        );
        cost
          ..own += part.own
          ..frames += part.frames;
      }
      return cost;
    }

    final before = rows();
    final down = await scroll(50);
    final fresh = rows() - before;
    expect(fresh, greaterThan(30));
    // 60 at the time of writing, heading and frame of the section included.
    expect(down.own / fresh, lessThan(66));

    // The rows on the way back are still there.
    final kept = rows();
    final up = await scroll(-50);
    expect(list.pixels, 0);
    expect(rows(), kept);
    expect(up.own, lessThan(1));
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  for (final manager in [false, true]) {
    testWidgets('measures the ${manager ? 'manager' : 'member'}', (
      tester,
    ) async {
      final c = await start(tester, manager: manager);
      final rows = <String, List<_Cost>>{};
      Future<void> add(String name, Future<void> Function() action) async =>
          (rows[name] ??= []).add(await count(tester, action));
      var n = 0;
      Future<void> notify() async =>
          unawaited(c.setPreference('test.change', n++));
      Future<void> filter(String label) =>
          tester.tap(find.widgetWithText(ChoiceChip, label));

      await add('Termine öffnen', () => tester.tap(find.text('Termine')));
      for (var round = 0; round < 12; round++) {
        await add('Liste: Meldung ohne Änderung', notify);
        await add('Liste: Filter Offen', () => filter('Offen'));
        await add('Liste: Filter Kommend', () => filter('Kommend'));
        await add(
          'Liste: 3000 Punkte scrollen',
          () => tester.fling(
            find.byType(CustomScrollView).last,
            const Offset(0, -700),
            6000,
          ),
        );
        await tester.pumpAndSettle();
        Scrollable.of(
          tester.element(
            find
                    .descendant(
                      of: find.byType(ScheduleScreen),
                      matching: find.byType(ChoiceChip, skipOffstage: false),
                    )
                    .evaluate()
                    .isEmpty
                ? find.byType(EventRow).first
                : find.byType(ChoiceChip, skipOffstage: false).first,
          ),
        ).position.jumpTo(0);
        await tester.pumpAndSettle();
        final id = 'e${40 + round}';
        await add('Detail öffnen', () => openDetail(tester, c, id));
        await add('Detail: Meldung ohne Änderung', notify);
        await add('Detail schließen', () => closeDetail(tester));
        await openDetail(tester, c, id);
        await tester.pumpAndSettle();
        await add(
          'Detail: Antwort',
          () async => unawaited(c.respond(id, 'yes')),
        );
        await add('Detail schließen nach Antwort', () => closeDetail(tester));
      }
      double median(Iterable<double> values) {
        final sorted = values.toList()..sort();
        return sorted[sorted.length ~/ 2];
      }

      debugPrint('== ${manager ? 'Leitung' : 'Mitglied'}');
      for (final MapEntry(:key, :value) in rows.entries) {
        final costs = value.length > 2 ? value.skip(2) : value;
        String m(double Function(_Cost) of, [int digits = 0]) =>
            median(costs.map(of)).toStringAsFixed(digits);
        debugPrint(
          '$key | eigene ${m((c) => c.own.toDouble())} | '
          'gebaut ${m((c) => c.built.toDouble())} | ms ${m((c) => c.ms, 1)} | '
          'längstes Bild ${m((c) => c.longest, 1)} | '
          'Bilder ${m((c) => c.frames.toDouble())}',
        );
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    }, skip: !_measure);
  }
}

class _Cost {
  int own = 0, built = 0, frames = 0;
  double ms = 0, longest = 0;
}

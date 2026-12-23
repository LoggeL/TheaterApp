import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/shell/app_navigation.dart';
import 'package:theater_app/app/shell/section_stack.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/events/events.dart';
import 'package:theater_app/features/me/me.dart';
import 'package:theater_app/features/messages/messages.dart';
import 'package:theater_app/features/scripts/scripts.dart';
import 'package:theater_app/features/today/today.dart';
import 'package:theater_app/main.dart';
import 'package:theater_app/shared/navigation.dart';

import 'app_controller_test.dart' show TestServer, signIn;

/// A member with a season's worth of data, so that a section rebuilt by
/// mistake shows in the numbers.
TestServer _seasonServer() {
  final server = TestServer();
  final events = (server.data['events'] as List).cast<JsonMap>();
  final start = DateTime.parse('${events.first['startsAt']}');
  server.data['events'] = [
    ...events,
    for (var i = 0; i < 120; i++)
      {
        ...events.first,
        'id': 'season-$i',
        'title': 'Probe $i',
        'startsAt': start.add(Duration(days: i + 1)).toIso8601String(),
        'endsAt': start.add(Duration(days: i + 1, hours: 2)).toIso8601String(),
      },
  ];
  server.data['messages'] = [
    for (var i = 0; i < 40; i++)
      {
        'id': 'm$i',
        'title': 'Mitteilung $i',
        'body': 'Wir treffen uns vor der Probe am Bühneneingang.',
        'authorId': 4,
        'authorName': 'Kim Kulisse',
        'createdAt': start.subtract(Duration(days: i)).toIso8601String(),
        'read': i > 2,
      },
  ];
  return server;
}

/// Widgets built while [body] runs, by type.
Future<Map<String, int>> _built(
  WidgetTester tester,
  Future<void> Function() body,
) async {
  final counts = <String, int>{};
  debugOnRebuildDirtyWidget = (element, _) => counts.update(
    '${element.widget.runtimeType}',
    (n) => n + 1,
    ifAbsent: () => 1,
  );
  try {
    await body();
    await tester.pumpAndSettle();
  } finally {
    debugOnRebuildDirtyWidget = null;
  }
  return counts;
}

int _sum(Map<String, int> counts) => counts.values.fold(0, (a, b) => a + b);

const _screens = [
  TodayScreen,
  ScheduleScreen,
  ProductionsScreen,
  CommunicationScreen,
  MyAreaScreen,
];
const _labels = ['Heute', 'Termine', 'Drehbuch', 'Post', 'Ich'];

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  Future<AppController> pumpVisited(WidgetTester tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 844)
      ..padding = const FakeViewPadding(top: 47, bottom: 34)
      ..viewPadding = const FakeViewPadding(top: 47, bottom: 34);
    addTearDown(tester.view.reset);
    final c = _seasonServer().controller();
    await signIn(c);
    await tester.pumpWidget(
      TheaterApp(controller: c, enableDeviceServices: false),
    );
    await tester.pumpAndSettle();
    return c;
  }

  Future<void> tab(WidgetTester tester, int index) =>
      tester.tap(find.byType(AppNavigationBarItem).at(index));

  testWidgets('a section switch builds the two tabs and nothing hidden', (
    tester,
  ) async {
    final c = await pumpVisited(tester);
    for (final i in [1, 2, 3, 4, 0]) {
      await tab(tester, i);
      await tester.pumpAndSettle();
    }
    var previous = 0;
    for (final i in [1, 2, 3, 4, 0]) {
      final counts = await _built(tester, () => tab(tester, i));
      debugPrint('Tab ${_labels[i]}: ${_sum(counts)}');
      expect(counts['AppNavigationBar'], 1);
      expect(counts['AppNavigationBarItem'], 2);
      expect(counts['AppShell'], isNull);
      expect(counts['StageHeaderScope'], isNull);
      for (final (index, screen) in _screens.indexed) {
        if (index == i || index == previous) continue;
        expect(counts['$screen'], isNull, reason: '$screen is hidden');
      }
      expect(_sum(counts), lessThan(450), reason: _labels[i]);
      previous = i;
    }
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('a page above leaves the shell alone', (tester) async {
    final c = await pumpVisited(tester);
    for (final i in [1, 2, 3, 4, 0]) {
      await tab(tester, i);
      await tester.pumpAndSettle();
    }
    final shell = tester.element(find.byType(AppShell));
    final opened = await _built(tester, () async {
      openPage(shell, const Scaffold(body: Text('leer')));
    });
    final closed = await _built(tester, () async => Navigator.pop(shell));
    debugPrint('Seite öffnen ${_sum(opened)}, schließen ${_sum(closed)}');
    for (final counts in [opened, closed]) {
      expect(counts['AppShell'], isNull);
      expect(counts['AppNavigationBarItem'], isNull);
      // "Heute", which is on top, looks itself whether it shows and then
      // returns the content it has.
      for (final screen in _screens.skip(1)) {
        expect(counts['$screen'], isNull, reason: '$screen');
      }
      expect(counts['StageHeader'], isNull);
      expect(_sum(counts), lessThan(400));
    }
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('the keyboard builds no section anew', (tester) async {
    final c = await pumpVisited(tester);
    for (final i in [1, 2, 3, 4, 0]) {
      await tab(tester, i);
      await tester.pumpAndSettle();
    }
    Future<void> keyboard(bool open) async {
      for (var step = 1; step <= 5; step++) {
        final height = open ? step * 60.0 : 300 - step * 60.0;
        tester.view
          ..viewInsets = FakeViewPadding(bottom: height)
          ..padding = FakeViewPadding(
            top: 47,
            bottom: (34 - height).clamp(0, 34).toDouble(),
          );
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    void nothingBuilt(String where, Map<String, int> counts) {
      debugPrint('Tastatur, $where: ${_sum(counts)}');
      expect(counts['AppNavigationBarItem'], isNull, reason: where);
      for (final screen in _screens) {
        expect(counts['$screen'], isNull, reason: '$screen, $where');
      }
      // Five steps of the scaffold that has the keyboard, no page content.
      expect(_sum(counts), lessThan(200), reason: where);
    }

    for (var i = 0; i < _labels.length; i++) {
      await tab(tester, i);
      await tester.pumpAndSettle();
      nothingBuilt(
        '${_labels[i]} auf',
        await _built(tester, () => keyboard(true)),
      );
      nothingBuilt(
        '${_labels[i]} zu',
        await _built(tester, () => keyboard(false)),
      );
    }
    // Below a page with a field the shell does not even take part.
    openPage(
      tester.element(find.byType(AppShell)),
      const Scaffold(body: TextField()),
    );
    await tester.pumpAndSettle();
    for (final open in [true, false]) {
      final counts = await _built(tester, () => keyboard(open));
      nothingBuilt('Seite ${open ? 'auf' : 'zu'}', counts);
    }
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('a section makes room for the keyboard of its own field only', (
    tester,
  ) async {
    final c = await pumpVisited(tester);
    double height() => tester.getSize(find.byType(SectionStack)).height;
    final full = height();
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(height(), full);

    // Anything focused within the section stands for a field.
    final focused = Focus.of(
      tester.element(
        find
            .descendant(
              of: find.descendant(
                of: find.byType(SectionStack),
                matching: find.byType(InkWell),
              ),
              matching: find.byType(Text),
            )
            .first,
      ),
    );
    expect(focused.canRequestFocus, isTrue);
    focused.requestFocus();
    await tester.pumpAndSettle();
    expect(height(), 844 - 300);
    focused.unfocus();
    await tester.pumpAndSettle();
    expect(height(), full);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
}

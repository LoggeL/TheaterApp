import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/shell/app_shell.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/data/demo_data.dart';
import 'package:theater_app/features/rehearsal/rehearsal.dart';

import 'app_controller_test.dart' show signIn;
import 'probentag_fixture.dart';

/// The largest text size on the smallest phone: German titles, names and
/// buttons are long, still no word may run over into the next line.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('de');
    // Widths have to be those of the app, not of the square test font.
    await loadRoboto();
  });

  final pages = <String, Widget Function(AppController c)>{
    'the hub': (c) => AdminSectionPage(controller: c),
    'the responses': (c) =>
        ResponsesAdminScreen(controller: c, event: c.eventById('naechste')!),
    'the attendance': (c) =>
        AttendanceEditorScreen(controller: c, event: c.eventById('naechste')!),
    'the scenes': (c) =>
        ScenePlannerScreen(controller: c, event: c.eventById('naechste')!),
  };

  testWidgets('the check itself finds a broken word', (tester) async {
    setDevice(tester, const Size(320, 700), textScale: 2);
    await tester.pumpWidget(
      stageApp(
        const Scaffold(
          body: Text('Kostümanprobe', style: TextStyle(fontSize: 40)),
        ),
      ),
    );
    expect(brokenWords(tester), ['Kostümanprobe']);
  });

  for (final MapEntry(key: name, value: page) in pages.entries) {
    for (final (width, scale) in [(320.0, 2.0), (390.0, 2.0), (320.0, 1.3)]) {
      testWidgets('$name keeps words whole at ${width.toInt()} px and text '
          'scale $scale', (tester) async {
        // Tall enough to build every row.
        setDevice(tester, Size(width, 24000), textScale: scale);
        for (final title in [
          'Szenenprobe · Der Brief',
          'Kostümhauptprobe mit Maskenbildnerei',
        ]) {
          // During the event the card offers the attendance first.
          for (final next in const [Duration(hours: 31), Duration(hours: -1)]) {
            final server = ensembleServer(next: next);
            (server.data['events'] as List)[1]['title'] = title;
            final controller = server.controller();
            await signIn(controller);
            await controller.loadScript(DemoData.mainProductionId);
            await tester.pumpWidget(stageApp(page(controller)));
            await tester.pumpAndSettle();
            expect(brokenWords(tester), isEmpty, reason: '$title, $next');
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox());
            controller.dispose();
          }
        }
      });
    }
  }
}

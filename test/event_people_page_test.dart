import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/features/events/admin/event_editor_screen.dart';
import 'package:theater_app/features/rehearsal/rehearsal.dart';
import 'package:theater_app/features/rehearsal/ui/attendance_view.dart';
import 'package:theater_app/features/rehearsal/ui/responses_view.dart';
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show TestServer, signIn;
import 'probentag_fixture.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('de');
    // Real widths: in the square test font the save bar wraps and resizes
    // the page with the first mark.
    await loadRoboto();
  });

  Future<AppController> show(
    WidgetTester tester,
    TestServer server, {
    bool attendance = false,
  }) async {
    setDevice(tester, const Size(390, 844));
    final controller = server.controller();
    addTearDown(controller.dispose);
    await signIn(controller);
    final event = controller.eventById('naechste')!;
    await tester.pumpWidget(
      stageApp(
        attendance
            ? AttendanceEditorScreen(controller: controller, event: event)
            : ResponsesAdminScreen(controller: controller, event: event),
      ),
    );
    await tester.pumpAndSettle();
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    return controller;
  }

  Finder tab(String label) =>
      find.descendant(of: find.byType(TabBar), matching: find.text(label));
  Future<void> open(WidgetTester tester, String label) async {
    await tester.tap(tab(label));
    await tester.pumpAndSettle();
  }

  final bar = find.byKey(const ValueKey('attendance-save-bar'));
  final dot = find.descendant(
    of: find.byType(TabBar),
    matching: find.byIcon(Icons.circle),
  );
  Finder button(int id, String label) => find.descendant(
    of: find.byKey(ValueKey('attendance-$id')),
    matching: find.widgetWithText(MarkButton, label),
  );
  PopScope guard(WidgetTester tester) => tester.widget(
    find
        .ancestor(
          of: find.byType(TabBar),
          matching: find.byWidgetPredicate((w) => w is PopScope),
        )
        .first,
  );

  testWidgets('each entry opens its tab; the other waits to be asked for', (
    tester,
  ) async {
    await show(tester, ensembleServer());
    expect(find.text('Szenenprobe · Der Brief'), findsOneWidget);
    expect(find.byType(ResponsesView), findsOneWidget);
    expect(find.byType(AttendanceView, skipOffstage: false), findsNothing);
    expect(bar, findsNothing);
    await open(tester, 'Anwesenheit');
    expect(find.byType(AttendanceView), findsOneWidget);
    expect(find.byType(ResponsesView), findsNothing);
    expect(bar, findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await show(tester, ensembleServer(), attendance: true);
    expect(find.byType(AttendanceView), findsOneWidget);
    expect(find.byType(ResponsesView, skipOffstage: false), findsNothing);
    expect(bar, findsOneWidget);
  });

  testWidgets('unsaved marks survive a look at the answers and are guarded '
      'there, too', (tester) async {
    final server = ensembleServer();
    final controller = await show(tester, server, attendance: true);
    expect(dot, findsNothing);
    await tester.tap(button(1, 'Da'));
    await tester.pumpAndSettle();
    expect(dot, findsOneWidget);
    await open(tester, 'Rückmeldungen');
    expect(bar, findsNothing);
    expect(dot, findsOneWidget);
    expect(guard(tester).canPop, isFalse);
    // New data while the list is hidden changes nothing about the mark.
    await controller.refresh();
    await tester.pumpAndSettle();
    await open(tester, 'Anwesenheit');
    expect(tester.widget<MarkButton>(button(1, 'Da')).selected, isTrue);
    await tester.tap(find.widgetWithText(FilledButton, 'Speichern'));
    await tester.pumpAndSettle();
    expect(server.actionBodies.single['action'], 'checkin.save');
    expect(dot, findsNothing);
    expect(guard(tester).canPop, isTrue);
  });

  testWidgets('a tab keeps its filter and its place', (tester) async {
    await show(tester, ensembleServer());
    final chip = find.widgetWithText(ChoiceChip, 'Zugesagt');
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ResponsesView), const Offset(0, -900));
    await tester.pumpAndSettle();
    List<String> names() => [
      for (final row in tester.widgetList<ResponsePersonRow>(
        find.byType(ResponsePersonRow),
      ))
        row.member.name,
    ];
    final before = names();
    await open(tester, 'Anwesenheit');
    await open(tester, 'Rückmeldungen');
    expect(names(), before);
  });

  testWidgets('marking leaves the hidden answers alone', (tester) async {
    await show(tester, ensembleServer());
    await open(tester, 'Anwesenheit');
    final rebuilt = <Type>[];
    debugOnRebuildDirtyWidget = (element, _) {
      final widget = element.widget;
      if (widget is ResponsesView ||
          widget is ResponsePersonRow ||
          widget is AttendanceView ||
          widget is AttendanceRow ||
          widget is AdminScaffold) {
        rebuilt.add(widget.runtimeType);
      }
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    await tester.tap(button(1, 'Da'));
    await tester.pump();
    debugOnRebuildDirtyWidget = null;
    expect(rebuilt, isEmpty);
    await tester.pumpAndSettle();
  });

  testWidgets('called off: the attendance can be read, not recorded', (
    tester,
  ) async {
    final server = ensembleServer();
    (server.data['events'] as List)[1]['cancelledAt'] = '2026-09-12T08:00:00Z';
    await show(tester, server, attendance: true);
    expect(
      find.text('Für abgesagte Termine wird keine Anwesenheit erfasst.'),
      findsOneWidget,
    );
    expect(bar, findsNothing);
    expect(find.byKey(const ValueKey('attendance-committed')), findsNothing);
    await tester.tap(button(1, 'Da'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(tester.widget<MarkButton>(button(1, 'Da')).selected, isFalse);
    expect(dot, findsNothing);
    expect(server.actionBodies, isEmpty);
  });

  testWidgets('a title too long for the bar is shown in full on both tabs', (
    tester,
  ) async {
    const title = 'Kostümhauptprobe mit Maskenbildnerei und Durchlauf';
    final server = ensembleServer();
    (server.data['events'] as List)[1]['title'] = title;
    await show(tester, server);
    expect(find.text(title), findsOneWidget);
    expect(find.text('Termin'), findsOneWidget);
    await open(tester, 'Anwesenheit');
    expect(find.text(title), findsOneWidget);
  });

  testWidgets('the event can be edited from here', (tester) async {
    await show(tester, ensembleServer());
    await tester.tap(find.byTooltip('Termin bearbeiten'));
    await tester.pumpAndSettle();
    expect(find.byType(EventEditorScreen), findsOneWidget);
  });
}

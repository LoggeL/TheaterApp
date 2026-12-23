import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/rehearsal/rehearsal.dart';
import 'package:theater_app/features/rehearsal/ui/attendance_draft.dart';
import 'package:theater_app/features/rehearsal/ui/attendance_view.dart';
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show TestServer, jsonResponse, signIn;
import 'probentag_fixture.dart';

const _event = 'naechste';

/// Keeps attendance like the real server: every entry has a version, and a
/// save based on an older one is refused as a whole.
class _CheckinServer {
  _CheckinServer(this.server) {
    server.data['checkinsByEvent'] = {_event: <String, dynamic>{}};
    server.data['checkinVersions'] = <String, dynamic>{};
    server.override = (request) {
      final path = request.url.path.replaceFirst(RegExp(r'/$'), '');
      if (!path.endsWith('/actions') || server.offline) return null;
      final body = jsonMap(jsonDecode(request.body));
      if (body['action'] != 'checkin.save') return null;
      saves.add(body);
      final reply = _save(body);
      return gate == null
          ? Future.value(reply)
          : gate!.future.then((_) => reply);
    };
  }
  final TestServer server;
  final saves = <JsonMap>[];

  /// Holds the replies back while set.
  Completer<void>? gate;

  Map<String, dynamic> get checkins =>
      (server.data['checkinsByEvent'] as Map)[_event] as Map<String, dynamic>;
  Map<String, dynamic> get versions =>
      server.data['checkinVersions'] as Map<String, dynamic>;

  void record(int id, bool? present) {
    checkins['$id'] = present;
    versions['$_event:$id'] = intValue(versions['$_event:$id']) + 1;
  }

  http.Response _save(JsonMap body) {
    final members = jsonList(body['members']).map(jsonMap).toList();
    for (final m in members) {
      if (intValue(versions['$_event:${m['id']}']) != m['version']) {
        return jsonResponse({
          'error': 'Ein Anwesenheitseintrag wurde gleichzeitig geändert.',
          'code': 'version_conflict',
        }, 409);
      }
    }
    for (final m in members) {
      record(m['id'] as int, m['present'] as bool?);
    }
    return jsonResponse({'ok': true});
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('de'));

  Future<(_CheckinServer, AppController, AttendanceDraft)> open({
    void Function(_CheckinServer server)? seed,
  }) async {
    final server = _CheckinServer(ensembleServer(people: 12));
    seed?.call(server);
    final controller = server.server.controller();
    addTearDown(controller.dispose);
    await signIn(controller);
    final draft = AttendanceDraft(controller, controller.eventById(_event)!);
    addTearDown(draft.dispose);
    return (server, controller, draft);
  }

  AttendanceMark mark(AttendanceDraft draft, int id) => draft.markOf(id).value;

  group('recording', () {
    test('quick taps one after the other all count', () async {
      final (server, _, draft) = await open();
      for (var id = 1; id <= 12; id++) {
        draft.mark(id, id.isEven);
      }
      // Changed their mind at once: the last tap wins, a second one clears.
      draft
        ..mark(1, true)
        ..mark(2, null);
      expect(draft.totals.value.here, 6);
      expect(draft.totals.value.away, 5);
      expect(draft.totals.value.unsaved, 11);
      await draft.save();
      expect(server.checkins, {
        '1': true,
        for (var id = 3; id <= 12; id++) '$id': id.isEven,
      });
      expect(draft.totals.value.unsaved, 0);
      expect(draft.dirty.value, isFalse);
    });

    test('marks set while a save is on its way are kept and saved on top '
        'of it', () async {
      final (server, _, draft) = await open();
      draft
        ..mark(1, true)
        ..mark(2, true);
      server.gate = Completer();
      final saving = draft.save();
      await pumpEventQueue();
      expect(draft.totals.value.saving, isTrue);
      // On its way the marks are safe: closing the page loses nothing.
      expect(draft.dirty.value, isFalse);
      // A second tap on "Speichern" sends nothing twice.
      expect(await draft.save(), isNull);
      draft
        ..mark(2, false)
        ..mark(3, true)
        ..mark(1, null)
        ..mark(1, true);
      expect(draft.dirty.value, isTrue);
      expect(mark(draft, 2).present, isFalse);
      server.gate!.complete();
      await saving;
      server.gate = null;
      expect(server.checkins, {'1': true, '2': true});
      expect(mark(draft, 1).unsaved, isFalse);
      expect(mark(draft, 2).present, isFalse);
      expect(draft.totals.value.unsaved, 2);
      await draft.save();
      expect(server.saves, hasLength(2));
      expect(server.checkins, {'1': true, '2': false, '3': true});
      expect(draft.totals.value.unsaved, 0);
    });

    test('saved twice without a connection, both arrive in order', () async {
      final (server, controller, draft) = await open();
      server.server.offline = true;
      draft
        ..mark(1, true)
        ..mark(2, true);
      expect(await draft.save(), ActionOutcome.queued);
      expect(draft.totals.value.unsaved, 0);
      expect(draft.totals.value.queued, isTrue);
      expect(mark(draft, 1).present, isTrue);
      draft
        ..mark(1, false)
        ..mark(3, true);
      expect(await draft.save(), ActionOutcome.queued);
      expect(draft.totals.value.here, 2);
      expect(draft.totals.value.away, 1);
      expect(controller.pendingCount, 2);

      server.server.offline = false;
      await controller.refresh();
      expect(controller.pendingCount, 0);
      expect(controller.failedCount, 0);
      expect(server.checkins, {'1': false, '2': true, '3': true});
      expect(draft.totals.value.queued, isFalse);
      expect(mark(draft, 1).present, isFalse);
      expect(draft.totals.value.unsaved, 0);
    });

    test('a conflict keeps the marks, names the other record and can be '
        'saved again', () async {
      final (server, controller, draft) = await open();
      draft
        ..mark(1, true)
        ..mark(2, true);
      server.record(1, false);
      await expectLater(draft.save(), throwsA(isA<Exception>()));
      expect(mark(draft, 1).present, isTrue);
      expect(mark(draft, 1).unsaved, isTrue);
      expect(mark(draft, 1).note, contains('inzwischen als „Fehlt“ erfasst'));
      expect(mark(draft, 2).note, isNot(contains('inzwischen')));
      expect(draft.totals.value.unsaved, 2);
      expect(await draft.save(), ActionOutcome.synced);
      expect(server.checkins, {'1': true, '2': true});
      // The refused attempt does not linger among the failed changes.
      expect(controller.failedCount, 0);
      expect(draft.totals.value.unsaved, 0);
      expect(mark(draft, 1).note, isNot(contains('inzwischen')));
    });

    test('marks refused after waiting offline come back as unsaved', () async {
      final (server, controller, draft) = await open();
      server.server.offline = true;
      draft
        ..mark(1, true)
        ..mark(2, true);
      await draft.save();
      server.record(1, false);
      server.server.offline = false;
      await controller.refresh();
      expect(controller.failedCount, 1);
      expect(mark(draft, 1).present, isTrue);
      expect(mark(draft, 1).unsaved, isTrue);
      expect(mark(draft, 1).note, contains('inzwischen als „Fehlt“ erfasst'));
      expect(mark(draft, 2).unsaved, isTrue);
      expect(draft.dirty.value, isTrue);
      await draft.save();
      expect(server.checkins, {'1': true, '2': true});
      expect(controller.failedCount, 0);
    });

    test('a refresh keeps the marks and the order of the page', () async {
      final (server, controller, draft) = await open(
        seed: (server) => server.record(1, true),
      );
      final order = [for (final m in draft.people.value) m.id];
      // Recorded people stand last at opening.
      expect(order.last, 1);
      draft.mark(5, true);
      server.record(6, true);
      await controller.refresh();
      expect(mark(draft, 5).unsaved, isTrue);
      expect(mark(draft, 6).present, isTrue);
      expect([for (final m in draft.people.value) m.id], order);
      // Someone else recorded the same: nothing left to save.
      server.record(5, true);
      await controller.refresh();
      expect(draft.totals.value.unsaved, 0);
    });

    test('marking everyone who said yes can be taken back', () async {
      final (_, _, draft) = await open(
        seed: (server) => server.record(4, false),
      );
      // Of 12: 1, 2, 5, 6, 8, 9, 11, 12 said yes and are not recorded yet.
      expect(draft.totals.value.toMark, 8);
      draft
        ..mark(1, false)
        ..markCommitted();
      expect(draft.totals.value.here, 7);
      expect(mark(draft, 1).present, isFalse, reason: 'set by hand');
      expect(mark(draft, 4).present, isFalse, reason: 'saved as missing');
      expect(mark(draft, 3).present, isNull, reason: 'comes later');
      draft
        ..mark(2, false)
        ..undoCommitted();
      expect(draft.totals.value.here, 0);
      expect(mark(draft, 1).present, isFalse);
      expect(mark(draft, 2).present, isFalse, reason: 'corrected by hand');
      expect(draft.totals.value.unsaved, 2);
    });
  });

  group('the page', () {
    void stop() => debugOnRebuildDirtyWidget = null;

    Future<AppController> show(WidgetTester tester, TestServer server) async {
      setDevice(tester, const Size(390, 844));
      final controller = server.controller();
      await signIn(controller);
      await tester.pumpWidget(
        stageApp(
          AttendanceEditorScreen(
            controller: controller,
            event: controller.eventById(_event)!,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return controller;
    }

    Future<void> close(WidgetTester tester, AppController controller) async {
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    }

    Finder button(int id, String label) => find.descendant(
      of: find.byKey(ValueKey('attendance-$id')),
      matching: find.widgetWithText(MarkButton, label),
    );

    testWidgets('40 people are built as they scroll into view', (tester) async {
      final controller = await show(tester, ensembleServer());
      expect(controller.members, hasLength(40));
      final built = tester.widgetList(find.byType(AttendanceRow)).length;
      expect(built, greaterThan(3));
      expect(built, lessThan(20));
      await close(tester, controller);
    });

    testWidgets('a tap rebuilds one row and the sums', (tester) async {
      final controller = await show(tester, ensembleServer());
      final avatars = <Element>{};
      final builders = <String>[];
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        final widget = element.widget;
        if (widget is MemberAvatar) avatars.add(element);
        if (widget is AttendanceView ||
            widget is AttendanceRow ||
            widget is SliverRowSheet ||
            widget is AdminScaffold) {
          builders.add('${widget.runtimeType}');
        }
      };
      addTearDown(stop);
      await tester.tap(button(1, 'Da'));
      await tester.pump();
      stop();
      // One person's content, neither the page, the list nor other rows.
      expect(avatars.length, lessThanOrEqualTo(1));
      expect(builders, isEmpty);
      expect(tester.widget<MarkButton>(button(1, 'Da')).selected, isTrue);
      expect(find.text('1 da · 0 fehlen · 39 nicht erfasst'), findsOneWidget);
      await tester.pumpAndSettle();
      await close(tester, controller);
    });

    testWidgets('rows stay in place while marking under "Nicht erfasst"', (
      tester,
    ) async {
      final controller = await show(tester, ensembleServer());
      final chip = find.widgetWithText(ChoiceChip, 'Nicht erfasst');
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await tester.pumpAndSettle();
      // Three taps at once, faster than a frame: each hits its person.
      final order = [
        for (final row in tester.widgetList<AttendanceRow>(
          find.byType(AttendanceRow),
        ))
          row.member.id,
      ];
      final spots = [
        for (final id in order.take(3)) tester.getCenter(button(id, 'Da')),
      ];
      for (final spot in spots) {
        await tester.tapAt(spot);
      }
      await tester.pump();
      for (final (i, id) in order.take(3).indexed) {
        expect(tester.widget<MarkButton>(button(id, 'Da')).selected, isTrue);
        expect(tester.getCenter(button(id, 'Da')), spots[i]);
      }
      await tester.pumpAndSettle();
      // Choosing the filter again leaves out who is recorded by now.
      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(button(order.first, 'Da'), findsNothing);
      await close(tester, controller);
    });

    PopScope guard(WidgetTester tester) => tester.widget(
      find
          .ancestor(
            of: find.byType(AttendanceView),
            matching: find.byWidgetPredicate((w) => w is PopScope),
          )
          .first,
    );

    testWidgets('leaving with unsaved marks asks first', (tester) async {
      final server = ensembleServer();
      final controller = await show(tester, server);
      await tester.tap(button(1, 'Fehlt'));
      await tester.pump();
      expect(guard(tester).canPop, isFalse);
      await tester.tap(button(1, 'Fehlt'));
      await tester.pump();
      expect(guard(tester).canPop, isTrue);
      await close(tester, controller);
    });

    testWidgets('a cancelled event cannot be recorded', (tester) async {
      final server = ensembleServer();
      final events = jsonList(server.data['events']).map(jsonMap).toList();
      events[1]['cancelledAt'] = '2026-09-12T08:00:00Z';
      server.data['events'] = events;
      final controller = await show(tester, server);
      expect(find.text('Dieser Termin ist abgesagt.'), findsOneWidget);
      expect(find.byKey(const ValueKey('attendance-committed')), findsNothing);
      await tester.tap(button(1, 'Da'));
      await tester.pump();
      expect(tester.widget<MarkButton>(button(1, 'Da')).selected, isFalse);
      await close(tester, controller);
    });
  });
}

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/app/shell/app_shell.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/demo_data.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/accounts/accounts.dart';
import 'package:theater_app/features/admin/admin.dart';
import 'package:theater_app/features/rehearsal/rehearsal.dart';

import 'app_controller_test.dart' show TestServer, fixedNow, signIn;
import 'probentag_fixture.dart'
    show ensembleServer, loadRoboto, setDevice, stageApp;

JsonMap _event(
  String id,
  String title,
  Duration fromNow, {
  String kind = 'meeting',
  String? productionId,
  String? slotPoolId,
  bool withEnd = true,
}) {
  final start = fixedNow.add(fromNow);
  return {
    'id': id,
    'title': title,
    'type': kind,
    'startsAt': start.toUtc().toIso8601String(),
    if (withEnd)
      'endsAt': start.add(const Duration(hours: 2)).toUtc().toIso8601String(),
    'productionId': ?productionId,
    'slotPoolId': ?slotPoolId,
  };
}

Future<void> _pumpHub(WidgetTester tester, TestServer server) async {
  tester.view.physicalSize = const Size(1000, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = server.controller();
  addTearDown(controller.dispose);
  await signIn(controller);
  await tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.build(Brightness.light),
      home: ManagementScreen(controller: controller),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  testWidgets('the hub shows the next event in time order and plans scenes '
      'for the next rehearsal', (tester) async {
    final server = TestServer();
    // Listed out of order: the snapshot order must not decide.
    server.data['events'] = [
      _event(
        'rehearsal',
        'Szenenprobe',
        const Duration(days: 3),
        kind: 'rehearsal',
        productionId: DemoData.mainProductionId,
      ),
      _event('meeting', 'Ensembletreffen', const Duration(days: 1)),
      // Booked slots and events without an end count as well.
      _event(
        'slot',
        'Fototermin',
        const Duration(hours: 2),
        slotPoolId: 'pool',
      ),
      _event(
        'open-end',
        'Aufbau ohne Ende',
        const Duration(hours: 5),
        kind: 'setup',
        withEnd: false,
      ),
    ];
    await _pumpHub(tester, server);
    expect(find.text('Nächster Termin'), findsOneWidget);
    expect(find.text('Aufbau ohne Ende'), findsOneWidget);
    expect(find.text('Fototermin'), findsNothing);
    expect(find.text('Szenen planen'), findsOneWidget);
    expect(find.textContaining('Für Szenenprobe'), findsOneWidget);
    // Duplicates of member entries keep the member label.
    expect(find.text('Galerien'), findsOneWidget);
    expect(find.text('Galerien verwalten'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the card tells automatic yeses from answers', (tester) async {
    final server = ensembleServer();
    final next = (server.data['events'] as List)[1] as JsonMap;
    await _pumpHub(tester, server);
    expect(find.textContaining('automatisch'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    next['autoAccept'] = true;
    server.data['implicitAttendanceByEvent'] = {
      'naechste': [7, 17, 27],
    };
    await _pumpHub(tester, server);
    expect(find.text('davon 3 automatisch dabei'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final waiting in [0, 1]) {
    testWidgets('the access tile with $waiting waiting registrations', (
      tester,
    ) async {
      final server = TestServer();
      server.data['pendingAccounts'] = [
        if (waiting > 0)
          {'uid': 'new', 'status': 'pending', 'identityReady': true},
        // Unconfirmed registrations cannot be approved and do not count.
        {'uid': 'unverified', 'status': 'pending', 'identityReady': false},
      ];
      await _pumpHub(tester, server);
      // One tile for people and their access.
      expect(find.text('Personen & Zugänge'), findsOneWidget);
      for (final gone in [
        'Zugänge & Rechte',
        'Ensemble verwalten',
        'Konten & Verknüpfungen',
      ]) {
        expect(find.text(gone), findsNothing, reason: gone);
      }
      for (final kept in [
        'Rollen verwalten',
        'Ensembles & Verteiler',
        'Teilnahme im Ensemble',
      ]) {
        expect(find.text(kept), findsOneWidget, reason: kept);
      }
      final subtitle = waiting == 0
          ? '5 aktive Personen'
          : '1 neue Registrierung wartet auf Zuordnung';
      expect(find.text(subtitle), findsOneWidget);
      await tester.tap(find.text('Personen & Zugänge'));
      await tester.pumpAndSettle();
      final screen = tester.widget<AccountsAdminScreen>(
        find.byType(AccountsAdminScreen),
      );
      // Waiting registrations stand on top of the list, so it opens whole.
      expect(screen.initialStatus, isNull);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('scene planning is hidden without an upcoming rehearsal', (
    tester,
  ) async {
    final server = TestServer();
    server.data['events'] = [
      _event('meeting', 'Ensembletreffen', const Duration(days: 1)),
      // A rehearsal without a production has no scenes to plan.
      _event(
        'loose',
        'Freie Probe',
        const Duration(days: 2),
        kind: 'rehearsal',
      ),
    ];
    await _pumpHub(tester, server);
    expect(find.text('Ensembletreffen'), findsOneWidget);
    expect(find.text('Szenen planen'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('the scene planning target skips meetings and unlinked rehearsals', () {
    final events = [
      TheaterEvent.fromJson(
        _event('a', 'Treffen', const Duration(hours: 1), productionId: 'p'),
      ),
      TheaterEvent.fromJson(
        _event('b', 'Probe', const Duration(hours: 2), kind: 'rehearsal'),
      ),
      TheaterEvent.fromJson(
        _event(
          'c',
          'Generalprobe',
          const Duration(hours: 3),
          kind: 'dress',
          productionId: 'p',
        ),
      ),
    ];
    expect(nextScenePlanningEvent(events)?.id, 'c');
    expect(nextScenePlanningEvent(events.take(2)), isNull);
  });

  group('the entries', () {
    const always = {
      'Termine verwalten',
      'Terminfinder',
      'Teilnahme im Ensemble',
      'Mitteilung schreiben',
      'Abstimmungen',
      'Push senden',
      'Produktionen & Besetzung',
      'Ensembles & Verteiler',
      'Personen & Zugänge',
      'Rollen verwalten',
      'Galerien',
    };
    const sometimes = {'Szenen planen', 'Formulare', 'Feedback'};

    Future<void> expectEntries(
      WidgetTester tester,
      AppController controller,
      Set<String> also,
    ) async {
      setDevice(tester, const Size(500, 5000));
      await tester.pumpWidget(
        stageApp(ManagementScreen(controller: controller)),
      );
      await tester.pumpAndSettle();
      for (final entry in {...always, ...also}) {
        expect(find.text(entry), findsOneWidget, reason: entry);
      }
      for (final entry in sometimes.difference(also)) {
        expect(find.text(entry), findsNothing, reason: entry);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }

    for (final (what, features, also) in [
      ('an older server', <String>[], <String>{}),
      ('forms', ['forms'], {'Formulare'}),
      ('feedback', ['feedback'], {'Feedback'}),
      ('everything', ['forms', 'feedback'], {'Formulare', 'Feedback'}),
    ]) {
      testWidgets('with $what', (tester) async {
        final server = TestServer();
        server.data['events'] = [
          _event('m', 'Ensembletreffen', const Duration(days: 1)),
        ];
        server.data['capabilities'] = {'features': features};
        final controller = server.controller();
        addTearDown(controller.dispose);
        await signIn(controller);
        await expectEntries(tester, controller, also);
      });
    }

    testWidgets('in the demo, without forms and feedback', (tester) async {
      final controller = AppController(
        localStore: MemoryLocalStore(),
        credentialStore: MemoryCredentialStore(),
      );
      addTearDown(controller.dispose);
      await controller.init();
      await controller.startDemo();
      setDevice(tester, const Size(500, 5000));
      await tester.pumpWidget(
        stageApp(ManagementScreen(controller: controller)),
      );
      await tester.pumpAndSettle();
      for (final entry in always) {
        expect(find.text(entry), findsOneWidget, reason: entry);
      }
      expect(find.text('Formulare'), findsNothing);
      expect(find.text('Feedback'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('are hidden from members, also from those who manage events', (
      tester,
    ) async {
      for (final permissions in [
        <String>[],
        ['events'],
      ]) {
        final controller = _MemberServer(permissions).controller();
        addTearDown(controller.dispose);
        await signIn(controller);
        expect(controller.user!.canManageEvents, permissions.isNotEmpty);
        await tester.pumpWidget(
          stageApp(ManagementScreen(controller: controller)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Admin-Zugang erforderlich.'), findsOneWidget);
        for (final entry in {...always, 'Neu anlegen', 'Zu erledigen'}) {
          expect(find.text(entry), findsNothing, reason: entry);
        }
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('the event card', () {
    Future<AppController> show(WidgetTester tester, TestServer server) async {
      setDevice(tester, const Size(390, 844));
      final controller = server.controller();
      addTearDown(controller.dispose);
      await signIn(controller);
      await tester.pumpWidget(
        stageApp(AdminSectionPage(controller: controller)),
      );
      await tester.pumpAndSettle();
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      return controller;
    }

    testWidgets('leads to the answers days ahead, a number to its people', (
      tester,
    ) async {
      await show(tester, ensembleServer());
      expect(find.text('Nächster Termin'), findsOneWidget);
      expect(find.text('Anwesenheit erfassen'), findsNothing);
      await tester.tap(find.text('Abgesagt'));
      await tester.pumpAndSettle();
      final screen = tester.widget<ResponsesAdminScreen>(
        find.byType(ResponsesAdminScreen),
      );
      expect(screen.initialFilter, 'no');
      expect(screen.event.id, 'naechste');
    });

    for (final (hours, head) in [(2, 'Heute'), (-1, 'Läuft gerade')]) {
      testWidgets('offers the attendance first $hours h from the start', (
        tester,
      ) async {
        await show(tester, ensembleServer(next: Duration(hours: hours)));
        expect(find.text(head), findsOneWidget);
        expect(find.text('Rückmeldungen'), findsOneWidget);
        await tester.tap(find.text('Anwesenheit erfassen'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<AttendanceEditorScreen>(
                find.byType(AttendanceEditorScreen),
              )
              .event
              .id,
          'naechste',
        );
      });
    }

    testWidgets('skips an event that is called off', (tester) async {
      final server = ensembleServer();
      (server.data['events'] as List)[1]['cancelledAt'] =
          '2026-09-12T08:00:00Z';
      await show(tester, server);
      expect(find.text('Ensembletreffen'), findsOneWidget);
      expect(find.text('Szenenprobe · Der Brief'), findsNothing);
    });

    testWidgets('offers a new event when nothing is planned', (tester) async {
      final server = ensembleServer();
      server.data['events'] = <dynamic>[];
      await show(tester, server);
      expect(find.text('Kein Termin geplant'), findsOneWidget);
      expect(find.text('Termin anlegen'), findsOneWidget);
    });
  });

  group('what is waiting', () {
    Future<AppController> show(WidgetTester tester, TestServer server) async {
      setDevice(tester, const Size(390, 2400));
      final controller = server.controller();
      addTearDown(controller.dispose);
      await signIn(controller);
      await tester.pumpWidget(
        stageApp(ManagementScreen(controller: controller)),
      );
      await tester.pumpAndSettle();
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      return controller;
    }

    testWidgets('shows five lines at first and the rest on demand', (
      tester,
    ) async {
      await show(tester, ensembleServer());
      expect(find.text('2 Registrierungen warten'), findsOneWidget);
      expect(find.text('Anwesenheit fehlt noch'), findsOneWidget);
      expect(find.text('Abstimmung endet morgen'), findsNothing);
      await tester.tap(find.text('Alle 8 zeigen'));
      await tester.pumpAndSettle();
      expect(find.text('Abstimmung endet morgen'), findsOneWidget);
      await tester.tap(find.text('Weniger zeigen'));
      await tester.pumpAndSettle();
      expect(find.text('Abstimmung endet morgen'), findsNothing);
    });

    testWidgets('keeps day and time of an event on one line', (tester) async {
      await loadRoboto(); // real letter widths
      final server = ensembleServer();
      server.data['capabilities'] = {'pushConfigured': false};
      final start = fixedNow.add(const Duration(days: 3));
      (server.data['events'] as List).add({
        'id': 'foto',
        'title': 'Fototermin fürs Programmheft',
        'type': 'rehearsal',
        'startsAt': start.toUtc().toIso8601String(),
        'endsAt': start.add(const Duration(hours: 2)).toUtc().toIso8601String(),
      });
      await show(tester, server);
      final line = find.textContaining('Fototermin fürs Programmheft · ');
      await tester.scrollUntilVisible(line, 200);
      final text = tester.renderObject<RenderParagraph>(
        find.descendant(of: line, matching: find.byType(RichText)),
      );
      final shown = text.text.toPlainText();
      final boxes = text.getBoxesForSelection(
        TextSelection(
          baseOffset: shown.indexOf(' · ') + 3,
          extentOffset: shown.length,
        ),
      );
      expect({for (final box in boxes) box.top}, hasLength(1), reason: shown);
      // The row is narrow enough to need the second line.
      expect(text.size.height, greaterThan(boxes.first.toRect().height * 1.5));
    });

    testWidgets('reminds from the line, after asking and naming the people', (
      tester,
    ) async {
      final server = ensembleServer();
      final controller = await show(tester, server);
      final remind = find.byKey(const ValueKey('admin-remind-naechste'));
      await tester.tap(remind);
      await tester.pumpAndSettle();
      expect(find.textContaining('4 Personen bekommen'), findsOneWidget);
      expect(server.actionBodies, isEmpty);
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(server.actionBodies, isEmpty);
      await tester.tap(remind);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Erinnerung senden'));
      await tester.pumpAndSettle();
      expect(server.actionBodies.single, {
        'action': 'event.remindOpen',
        'eventId': 'naechste',
      });
      // Within the server's cooldown the line only says so.
      (server.data['events'] as List)[1]['lastRemindedAt'] = fixedNow
          .toUtc()
          .toIso8601String();
      await controller.refresh();
      await tester.pumpAndSettle();
      expect(remind, findsNothing);
      expect(find.text('Eben erinnert'), findsOneWidget);
      server.offline = true;
      await controller.refresh();
      await tester.pumpAndSettle();
      expect(find.text('Offline'), findsNWidgets(2));
    });

    testWidgets('offers no reminder without push', (tester) async {
      final server = ensembleServer();
      server.data['capabilities'] = {'pushConfigured': false};
      await show(tester, server);
      expect(find.text('4 Rückmeldungen offen'), findsOneWidget);
      expect(find.text('Erinnern'), findsNothing);
    });

    testWidgets('is one calm line when everything is done', (tester) async {
      final server = TestServer();
      server.data['events'] = <dynamic>[];
      server.data['slotPools'] = <dynamic>[];
      server.data['productions'] = <dynamic>[];
      await show(tester, server);
      expect(find.text('Nichts zu erledigen.'), findsOneWidget);
      expect(find.textContaining('Zu erledigen'), findsNothing);
    });
  });
}

/// A member with single [permissions] on top.
class _MemberServer extends TestServer {
  _MemberServer(this.permissions);
  final List<String> permissions;
  @override
  JsonMap get user => {
    ...super.user,
    'role': 'member',
    'permissions': permissions,
  };
}

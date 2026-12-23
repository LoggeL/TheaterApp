import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/demo_data.dart';
import 'package:theater_app/features/events/events.dart';
import 'package:theater_app/features/scripts/scripts.dart';

import 'app_controller_test.dart' show TestServer, fixedNow, signIn;

class _MemberServer extends TestServer {
  @override
  JsonMap get user => {...super.user, 'role': 'member'};
}

String _at(Duration offset) => fixedNow.add(offset).toUtc().toIso8601String();

JsonMap _event(String id, {JsonMap extra = const {}}) => {
  'id': id,
  'title': 'Probe $id',
  'startsAt': _at(const Duration(days: 3)),
  'endsAt': _at(const Duration(days: 3, hours: 2)),
  'place': 'Probensaal',
  ...extra,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('de'));

  /// Opens the detail of [id] as a route above a start page.
  Future<AppController> open(
    WidgetTester tester,
    TestServer server,
    String id,
  ) async {
    await tester.binding.setSurfaceSize(const Size(500, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = server.controller();
    await signIn(controller);
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        EventDetailScreen(controller: controller, eventId: id),
                  ),
                ),
                child: const Text('Start'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    return controller;
  }

  Future<void> finish(WidgetTester tester, AppController controller) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  }

  testWidgets('admins edit an event from its page', (tester) async {
    final server = TestServer()..data['events'] = [_event('a')];
    final controller = await open(tester, server, 'a');
    await tester.tap(find.byTooltip('Termin bearbeiten'));
    await tester.pumpAndSettle();
    expect(find.byType(EventEditorScreen), findsOneWidget);
    expect(
      tester
          .widget<EventEditorScreen>(find.byType(EventEditorScreen))
          .event
          ?.id,
      'a',
    );
    await finish(tester, controller);
  });

  testWidgets('members see no edit action', (tester) async {
    final server = _MemberServer()..data['events'] = [_event('a')];
    final controller = await open(tester, server, 'a');
    expect(find.byTooltip('Termin bearbeiten'), findsNothing);
    expect(find.text('Probenleitung'), findsNothing);
    await finish(tester, controller);
  });

  testWidgets('deleting from the editor also leaves the event page', (
    tester,
  ) async {
    final server = TestServer()..data['events'] = [_event('a')];
    final controller = await open(tester, server, 'a');
    await tester.tap(find.byTooltip('Termin bearbeiten'));
    await tester.pumpAndSettle();
    final delete = find.text('Termin löschen');
    await tester.ensureVisible(delete);
    await tester.pumpAndSettle();
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(find.text('Termin löschen?'), findsOneWidget);
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(server.actionBodies.last['action'], 'event.delete');
    expect(server.actionBodies.last.containsKey('series'), isFalse);
    expect(find.byType(EventEditorScreen), findsNothing);
    expect(find.byType(EventDetailScreen), findsNothing);
    expect(find.text('Termin gelöscht'), findsOneWidget);
    await finish(tester, controller);
  });

  testWidgets('the audience row also names production ensembles', (
    tester,
  ) async {
    final server = TestServer()
      ..data['events'] = [
        _event(
          'a',
          extra: {
            'productionIds': [DemoData.mainProductionId],
          },
        ),
        _event('b', extra: {'description': 'Bitte Textbuch mitbringen.'}),
      ];
    var controller = await open(tester, server, 'a');
    final ensemble = controller.audienceLabel(const [], const [], const [
      DemoData.mainProductionId,
    ]);
    expect(ensemble, startsWith('Ensemble '));
    expect(find.text('Für $ensemble'), findsOneWidget);
    await finish(tester, controller);

    controller = await open(tester, server, 'b');
    expect(find.text('Für alle'), findsOneWidget);
    // Date and time stand once, in one line.
    expect(
      find.text('Dienstag, 15. September · 12:00–14:00\u00a0Uhr'),
      findsOneWidget,
    );
    expect(find.textContaining('15. September'), findsOneWidget);
    // The description follows the response.
    expect(find.text('Beschreibung'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Bist du dabei?')).dy,
      lessThan(tester.getTopLeft(find.text('Beschreibung')).dy),
    );
    // On the route the export sits in the app bar only.
    expect(find.byTooltip('In Kalender übernehmen'), findsOneWidget);
    expect(find.text('In Kalender übernehmen'), findsNothing);
    await finish(tester, controller);
  });

  testWidgets('queued changes are not repeated on the event page', (
    tester,
  ) async {
    final server = TestServer()..data['events'] = [_event('a')];
    final controller = await open(tester, server, 'a');
    server.offline = true;
    await tester.tap(find.text('Bin dabei'));
    await tester.pumpAndSettle();
    expect(controller.pendingCount, 1);
    expect(find.text('Auf diesem Gerät vorgemerkt'), findsOneWidget);
    expect(find.textContaining('warten auf Übertragung'), findsNothing);
    await finish(tester, controller);
  });

  testWidgets('the own reason for declining stays readable', (tester) async {
    const declined = {'response': 'no', 'declineReason': 'Bin im Urlaub'};
    final server = _MemberServer()
      ..data['events'] = [
        _event('a', extra: declined),
        // Also once the event was called off.
        _event(
          'b',
          extra: {...declined, 'cancelledAt': _at(const Duration(hours: -1))},
        ),
      ];
    for (final id in ['a', 'b']) {
      final controller = await open(tester, server, id);
      expect(find.text('Dein Absagegrund: Bin im Urlaub'), findsOneWidget);
      await finish(tester, controller);
    }
  });

  testWidgets('a missing event keeps the page title', (tester) async {
    final server = TestServer()..data['events'] = [_event('a')];
    final controller = await open(tester, server, 'weg');
    expect(find.text('Termin nicht verfügbar'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('Termin')),
      findsOneWidget,
    );
    await finish(tester, controller);
  });

  testWidgets('the inline desktop detail offers editing and export', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1360, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final server = TestServer()..data['events'] = [_event('a')];
    final controller = server.controller();
    await signIn(controller);
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.light),
        home: Scaffold(body: ScheduleScreen(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    // Beside the title, as in the app bar of the page.
    final detail = find.byType(EventDetailContent);
    final edit = find.descendant(
      of: detail,
      matching: find.byTooltip('Termin bearbeiten'),
    );
    expect(edit, findsOneWidget);
    expect(
      find.descendant(
        of: detail,
        matching: find.byTooltip('In Kalender übernehmen'),
      ),
      findsOneWidget,
    );
    expect(find.text('Probenleitung'), findsOneWidget);
    await tester.ensureVisible(edit);
    await tester.pumpAndSettle();
    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(find.byType(EventEditorScreen), findsOneWidget);
    await finish(tester, controller);
  });

  testWidgets('response choices are announced as one exclusive group', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final server = TestServer()..data['events'] = [_event('a')];
    final controller = await open(tester, server, 'a');
    await tester.tap(find.text('Bin dabei'));
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.text('Bin dabei')),
      isSemantics(
        label: 'Bin dabei',
        isInMutuallyExclusiveGroup: true,
        hasCheckedState: true,
        isChecked: true,
      ),
    );
    expect(
      tester.getSemantics(find.text('Kann nicht')),
      isSemantics(
        isInMutuallyExclusiveGroup: true,
        hasCheckedState: true,
        isChecked: false,
      ),
    );
    semantics.dispose();
    await finish(tester, controller);
  });

  testWidgets('admins see that they are not invited instead of the RSVP', (
    tester,
  ) async {
    final server = TestServer()
      ..data['events'] = [
        _event(
          'technik',
          extra: {
            'roleIds': ['role-3'],
            'addressedToMe': false,
          },
        ),
      ];
    final controller = await open(tester, server, 'technik');
    expect(find.text('Du bist nicht eingeladen'), findsOneWidget);
    expect(find.text('Nicht eingeladen'), findsOneWidget);
    expect(find.byType(RsvpPanel), findsNothing);
    await finish(tester, controller);
  });

  testWidgets('the Probenleitung sees the numbers behind its rows', (
    tester,
  ) async {
    final server = TestServer()
      ..data['events'] = [
        _event('a', extra: {'cancelledAt': null}),
        _event('b'),
      ]
      ..data['members'] = [
        for (var i = 1; i <= 6; i++)
          {'id': i, 'name': 'Person $i', 'active': i != 6},
      ]
      ..data['memberAttendanceByEvent'] = {
        // Person 6 is no longer active and does not count.
        'a': {'1': 'yes', '2': 'yes', '3': 'late', '4': 'no', '6': 'yes'},
      }
      ..data['checkinsByEvent'] = {
        'a': {'1': true, '2': true, '3': false},
      };
    var controller = await open(tester, server, 'a');
    expect(
      find.text('2 dabei · 1 später · 1 abgesagt · 1 offen'),
      findsOneWidget,
    );
    expect(find.text('2 da · 1 gefehlt · 2 offen'), findsOneWidget);
    expect(find.text('Noch keine Szenen'), findsOneWidget);
    await finish(tester, controller);

    controller = await open(tester, server, 'b');
    expect(find.text('0 dabei · 5 offen'), findsOneWidget);
    expect(find.text('Noch nicht erfasst'), findsOneWidget);
    await finish(tester, controller);
  });

  testWidgets('the page names the scenes that are rehearsed', (tester) async {
    JsonMap rehearsal(String id, List<String> scenes) => _event(
      id,
      extra: {'productionId': DemoData.mainProductionId, 'sceneIds': scenes},
    );
    final server = _MemberServer()
      ..data['events'] = [
        // In the order they were ticked, with a gap.
        rehearsal('gap', ['4', '1', '3']),
        rehearsal('one', ['2']),
        rehearsal('all', ['1', '2', '3', '4']),
        rehearsal('none', []),
      ];
    for (final (id, line) in [
      ('gap', 'Szenen 1, 3, 4 · Wenn das Licht angeht'),
      ('one', 'Szene 2 · Wenn das Licht angeht'),
      ('all', 'Szenen 1–4 · Wenn das Licht angeht'),
      ('none', 'Wenn das Licht angeht'),
    ]) {
      final controller = await open(tester, server, id);
      expect(find.text(line), findsOneWidget, reason: id);
      if (id == 'gap') {
        // The script opens where the rehearsal begins, not at the first tick.
        await tester.tap(find.text('Zum Drehbuch'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(
          tester
              .widget<ScriptReaderScreen>(find.byType(ScriptReaderScreen))
              .initialSceneId,
          '1',
        );
      }
      if (id == 'one') {
        await controller.loadScript(DemoData.mainProductionId);
        await tester.pump();
        expect(
          find.text('Szene 2 „Hinter dem Vorhang“ · Wenn das Licht angeht'),
          findsOneWidget,
        );
      }
      await finish(tester, controller);
    }
  });

  testWidgets('scenes of a play written in the app have their numbers', (
    tester,
  ) async {
    final server = _MemberServer()
      ..data['events'] = [
        _event(
          'one',
          extra: {
            'productionId': DemoData.mainProductionId,
            'sceneIds': ['5f0c'],
          },
        ),
        _event(
          'two',
          extra: {
            'productionId': DemoData.mainProductionId,
            'sceneIds': ['5f0c', 'a1b2'],
          },
        ),
      ];
    server.data['productions'] = [
      for (final p in jsonList(server.data['productions']).map(jsonMap))
        if (p['id'] == DemoData.mainProductionId)
          {
            ...p,
            'scriptSource': 'app',
            'scriptEdition': 1,
            'sceneNumbers': {'5f0c': '3', 'a1b2': '1'},
          }
        else
          p,
    ];
    var controller = await open(tester, server, 'one');
    expect(controller.scripts, isEmpty);
    expect(find.text('Szene 3 · Wenn das Licht angeht'), findsOneWidget);
    await finish(tester, controller);
    controller = await open(tester, server, 'two');
    expect(find.text('Szenen 1, 3 · Wenn das Licht angeht'), findsOneWidget);
    await tester.tap(find.text('Zum Drehbuch'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      tester
          .widget<ScriptReaderScreen>(find.byType(ScriptReaderScreen))
          .initialSceneId,
      'a1b2',
    );
    await finish(tester, controller);
  });

  testWidgets('long texts fit at twice the text size', (tester) async {
    final server = TestServer()
      ..data['events'] = [
        _event(
          'mit einem ziemlich langen Titel für Hauptprobe und Generalprobe',
          extra: {
            'place':
                'Kolpinghaus Ramsen, Großer Saal, Musterstraße 12, 67305 '
                'Ramsen, Eingang über den Hof',
            'productionId': DemoData.mainProductionId,
            'sceneIds': ['1', '2'],
          },
        ),
      ];
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final controller = await open(
      tester,
      server,
      'mit einem ziemlich langen Titel für Hauptprobe und Generalprobe',
    );
    await tester.binding.setSurfaceSize(const Size(320, 4000));
    await tester.pumpAndSettle();
    expect(find.text('Zum Drehbuch'), findsOneWidget);
    expect(find.text('Rückmeldungen'), findsOneWidget);
    await finish(tester, controller);
  });
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/api_client.dart';
import 'package:theater_app/data/demo_data.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/events/events.dart';
import 'package:theater_app/features/scripts/scripts.dart';
import 'package:theater_app/features/today/today.dart';
import 'package:theater_app/shared/widgets.dart';
import 'package:theater_app/shared/widgets/visible_listenable_builder.dart';

import 'app_controller_test.dart' show TestServer, fixedNow, signIn;

JsonMap _event(String id, String title, DateTime start, {JsonMap? more}) => {
  'id': id,
  'title': title,
  'startsAt': start.toUtc().toIso8601String(),
  'endsAt': start.add(const Duration(hours: 2)).toUtc().toIso8601String(),
  'place': 'Kolpingheim',
  'type': 'rehearsal',
  ...?more,
};

/// A server without anything waiting besides [events].
TestServer _server(List<JsonMap> events, {JsonMap answers = const {}}) =>
    TestServer()
      ..data['events'] = events
      ..data['attendanceByEvent'] = {...answers}
      ..data['messages'] = <dynamic>[]
      ..data['polls'] = <dynamic>[]
      ..data['slotPools'] = <dynamic>[];

/// The time the app sees; tests move it on.
class _Clock {
  DateTime now = fixedNow;
}

AppController _controller(TestServer server, _Clock clock) => AppController(
  apiClient: ApiClient(client: MockClient(server.handle)),
  localStore: MemoryLocalStore(),
  credentialStore: MemoryCredentialStore(),
  clock: () => clock.now,
);

Future<void> _pump(
  WidgetTester tester,
  AppController controller, {
  Size size = const Size(390, 1600),
  double scale = 1,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.build(brightness),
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
  await tester.pump();
  expect(tester.takeException(), isNull);
}

Future<void> _close(WidgetTester tester, AppController controller) async {
  await tester.pumpWidget(const SizedBox());
  controller.dispose();
}

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  testWidgets('the first sync shows waiting rows, a failed one the way out', (
    tester,
  ) async {
    final server = _server([
      _event('next', 'Szenenprobe', fixedNow.add(const Duration(days: 1))),
    ]);
    Completer<http.Response>? answer = Completer();
    server.override = (request) =>
        request.url.path.contains('/snapshot') ? answer?.future : null;
    final controller = _controller(server, _Clock());
    unawaited(signIn(controller));
    for (var i = 0; i < 50 && !controller.isRefreshing; i++) {
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(controller.user, isNotNull);
    await _pump(tester, controller);
    expect(find.byType(LoadingRows), findsOneWidget);
    // Neither an empty plan nor "Alles erledigt" before anything is known.
    expect(find.text('Kein Termin geplant.'), findsNothing);
    expect(find.text('Alles erledigt. Vorhang auf.'), findsNothing);

    answer.completeError(http.ClientException('offline'));
    await tester.pumpAndSettle();
    expect(find.byType(LoadingRows), findsNothing);
    expect(find.byType(LoadError), findsOneWidget);

    answer = null;
    await tester.tap(find.text('Erneut versuchen'));
    await tester.pumpAndSettle();
    expect(find.byType(LoadError), findsNothing);
    expect(find.text('Szenenprobe'), findsOneWidget);
    await _close(tester, controller);
  });

  testWidgets('the way into the script names all scenes of the rehearsal', (
    tester,
  ) async {
    final server = _server([
      _event(
        'next',
        'Szenenprobe',
        fixedNow.add(const Duration(days: 1)),
        more: {
          'productionId': DemoData.mainProductionId,
          'sceneIds': ['4', '1', '3'],
        },
      ),
    ]);
    final controller = _controller(server, _Clock());
    await signIn(controller);
    await _pump(tester, controller);
    expect(find.text('Drehbuch · Szenen 1, 3, 4'), findsOneWidget);
    await tester.tap(find.text('Drehbuch · Szenen 1, 3, 4'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      tester
          .widget<ScriptReaderScreen>(find.byType(ScriptReaderScreen))
          .initialSceneId,
      '1',
    );
    await _close(tester, controller);
  });

  testWidgets('offline the last known state stays and can be answered', (
    tester,
  ) async {
    final server = _server([
      _event('next', 'Szenenprobe', fixedNow.add(const Duration(days: 1))),
    ]);
    final controller = _controller(server, _Clock());
    await signIn(controller);
    server.offline = true;
    await controller.refresh();
    await _pump(tester, controller);
    expect(controller.isOffline, isTrue);
    expect(find.byType(LoadError), findsNothing);
    await tester.tap(find.text('Bin dabei'));
    await tester.pumpAndSettle();
    expect(find.text('Du bist dabei'), findsOneWidget);
    expect(find.text('Auf diesem Gerät vorgemerkt'), findsOneWidget);
    await _close(tester, controller);
  });

  testWidgets('the card turns with the day and the event', (tester) async {
    final clock = _Clock();
    final server = _server(
      [
        _event('next', 'Szenenprobe', DateTime(2026, 9, 13, 19)),
        _event('then', 'Durchlaufprobe', DateTime(2026, 9, 20, 19)),
      ],
      answers: {'next': 'yes', 'then': 'yes'},
    );
    final controller = _controller(server, clock);
    await signIn(controller);
    await _pump(tester, controller);
    expect(find.text('Morgen, 19:00–21:00'), findsOneWidget);
    expect(find.text('Samstag, 12. September'), findsOneWidget);

    // Nothing but the time changes: no sync, no tap.
    Future<void> at(DateTime time) async {
      final left = time.difference(clock.now);
      clock.now = time;
      await tester.pump(left);
      await tester.pump();
    }

    await at(DateTime(2026, 9, 13, 0, 0, 2));
    expect(find.text('Heute, 19:00–21:00'), findsOneWidget);
    expect(find.text('Sonntag, 13. September'), findsOneWidget);
    await at(DateTime(2026, 9, 13, 18, 0, 2));
    await at(DateTime(2026, 9, 13, 19, 0, 4));
    expect(find.text('Läuft gerade · bis 21:00'), findsOneWidget);
    await at(DateTime(2026, 9, 13, 21, 0, 6));
    expect(find.text('Szenenprobe'), findsNothing);
    expect(find.text('So. 20. Sept., 19:00–21:00'), findsOneWidget);
    await _close(tester, controller);
  });

  testWidgets('waking up after the day changed catches up', (tester) async {
    final clock = _Clock();
    final server = _server([
      _event('next', 'Szenenprobe', DateTime(2026, 9, 13, 19)),
    ]);
    final controller = _controller(server, clock);
    await signIn(controller);
    await _pump(tester, controller);
    expect(find.text('Morgen, 19:00–21:00'), findsOneWidget);
    // The timers of a sleeping device stood still.
    clock.now = DateTime(2026, 9, 13, 8);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    expect(find.text('Heute, 19:00–21:00'), findsOneWidget);
    await _close(tester, controller);
  });

  testWidgets('an event called off for today or tomorrow stands on top', (
    tester,
  ) async {
    final off = {
      'cancelledAt': fixedNow.toUtc().toIso8601String(),
      'cancelReason': 'Saal gesperrt',
    };
    final server = _server(
      [
        _event('off', 'Sprechprobe', DateTime(2026, 9, 12, 18), more: off),
        _event('next', 'Szenenprobe', DateTime(2026, 9, 14, 19)),
        _event('far', 'Tanzprobe', DateTime(2026, 9, 16, 19), more: off),
      ],
      answers: {'next': 'yes'},
    );
    final controller = _controller(server, _Clock());
    await signIn(controller);
    await _pump(tester, controller);
    final notice = find.byType(NoticeBar);
    expect(notice, findsOneWidget);
    expect(find.text('Heute fällt aus: Sprechprobe'), findsOneWidget);
    expect(find.text('Saal gesperrt'), findsOneWidget);
    // The next event is the one that takes place.
    expect(
      find.descendant(
        of: find.byType(SpotlightCard),
        matching: find.text('Szenenprobe'),
      ),
      findsOneWidget,
    );
    await tester.tap(notice);
    await tester.pumpAndSettle();
    expect(find.byType(EventDetailScreen), findsOneWidget);
    await _close(tester, controller);
  });

  testWidgets('an unread message with an open form is listed once', (
    tester,
  ) async {
    final server = _server([])
      ..data['messages'] = [
        {
          'id': 'f',
          'title': 'Kostüme',
          'body': 'Bitte ausfüllen.',
          'audience': 'all',
          'read': false,
          'form': {'title': 'Größen angeben'},
        },
      ];
    final controller = _controller(server, _Clock());
    await signIn(controller);
    await _pump(tester, controller);
    expect(find.text('Zu erledigen 1', findRichText: true), findsOneWidget);
    expect(find.byKey(const ValueKey('today-form-f')), findsOneWidget);
    expect(find.byKey(const ValueKey('today-unread-f')), findsNothing);
    await _close(tester, controller);
  });

  testWidgets('several messages, forms and slot pools take one row each', (
    tester,
  ) async {
    JsonMap message(String id, {bool form = false}) => {
      'id': id,
      'title': 'Titel $id',
      'body': 'Text',
      'audience': 'all',
      'read': form,
      if (form) 'form': {'title': 'Formular $id'},
    };
    final server = _server([])
      ..data['messages'] = [
        message('a'),
        message('b'),
        message('c', form: true),
        message('d', form: true),
      ];
    final controller = _controller(server, _Clock());
    await signIn(controller);
    await _pump(tester, controller);
    expect(find.text('Zu erledigen 4', findRichText: true), findsOneWidget);
    expect(find.text('2 ungelesene Mitteilungen'), findsOneWidget);
    expect(find.text('Titel a · Titel b'), findsOneWidget);
    // It leads to the forms, not to the whole list.
    await tester.tap(find.text('2 offene Formulare'));
    await tester.pumpAndSettle();
    expect(find.text('Formular c'), findsOneWidget);
    expect(find.text('Titel a'), findsNothing);
    await _close(tester, controller);
  });

  testWidgets('long titles, large text and dark fit a small phone', (
    tester,
  ) async {
    const long =
        'Durchlaufprobe des zweiten Akts mit Kostüm, Maske, Orchester und '
        'allen Umbauten';
    final server = TestServer()
      ..data['events'] = [
        for (var i = 0; i < 8; i++)
          _event('e$i', long, fixedNow.add(Duration(days: i + 1))),
      ]
      ..data['attendanceByEvent'] = {'e6': 'late', 'e7': 'yes'}
      ..data['polls'] = [
        {
          'id': 'p',
          'title': long,
          'options': [
            for (var i = 0; i < 5; i++) {'id': '$i', 'label': long, 'votes': i},
          ],
        },
      ];
    final controller = _controller(server, _Clock());
    await signIn(controller);
    for (final brightness in Brightness.values) {
      for (final scale in [1.0, 1.3, 2.0]) {
        await _pump(
          tester,
          controller,
          size: const Size(320, 9000),
          scale: scale,
          brightness: brightness,
        );
        expect(find.text('Demnächst'), findsOneWidget);
      }
    }
    final poll = find.byKey(const ValueKey('today-poll-p'));
    await tester.tap(find.descendant(of: poll, matching: find.text(long)));
    await tester.pumpAndSettle();
    expect(find.text('+ 2 weitere Antworten'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _close(tester, controller);
  });

  testWidgets('the way into the script follows the place in it', (
    tester,
  ) async {
    const id = DemoData.mainProductionId;
    final server = _server([
      _event('next', 'Bühnenbau', fixedNow.add(const Duration(days: 1))),
    ]);
    final controller = _controller(server, _Clock());
    await signIn(controller);
    await _pump(tester, controller);
    expect(find.textContaining('Drehbuch öffnen · '), findsOneWidget);
    await controller.loadScript(id);
    final cue = controller.scripts[id]!.cues.last;
    // As the reader does it while another page covers this one.
    unawaited(
      Navigator.of(
        tester.element(find.byType(TodayScreen)),
      ).push(MaterialPageRoute<void>(builder: (_) => const Scaffold())),
    );
    await tester.pumpAndSettle();
    await controller.setPreference(
      ReaderPreferences.key(id, 'lastCueId'),
      cue.id,
      notify: false,
    );
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    final script = controller.scripts[id]!;
    expect(
      find.textContaining('Weiterlesen · ${sceneName(script, cue.sceneId)} · '),
      findsOneWidget,
    );
    await _close(tester, controller);
  });
}

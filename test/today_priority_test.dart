import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/accounts/accounts.dart';
import 'package:theater_app/features/messages/messages.dart';
import 'package:theater_app/features/today/today.dart';

import 'app_controller_test.dart' show TestServer, fixedNow, signIn;

JsonMap _event(String id, String title, int days) {
  final start = fixedNow.add(Duration(days: days));
  return {
    'id': id,
    'title': title,
    'startsAt': start.toUtc().toIso8601String(),
    'endsAt': start.add(const Duration(hours: 2)).toUtc().toIso8601String(),
    'place': 'Kolpingheim',
  };
}

JsonMap _message(String id, String title, {required bool read}) => {
  'id': id,
  'title': title,
  'body': 'Bitte lesen.',
  'authorName': 'Regie',
  'createdAt': fixedNow
      .subtract(const Duration(hours: 1))
      .toUtc()
      .toIso8601String(),
  'read': read,
};

JsonMap _poll({String? choice}) => {
  'id': 'poll',
  'title': 'Welche Bühne?',
  'anonymous': true,
  'choice': choice,
  'options': [
    {'id': 'a', 'label': 'Großer Saal', 'votes': 2},
    {'id': 'b', 'label': 'Kleine Bühne', 'votes': 1},
  ],
};

/// A start page with answered events, one unread and one read message and
/// an already voted poll.
TestServer _handledServer() => TestServer()
  ..data['events'] = [
    _event('next', 'Szenenprobe', 2),
    _event('later', 'Durchlaufprobe', 5),
  ]
  ..data['attendanceByEvent'] = {'next': 'yes', 'later': 'yes'}
  ..data['messages'] = [
    _message('new', 'Probenraum geändert', read: false),
    _message('old', 'Willkommen', read: true),
  ]
  ..data['polls'] = [_poll(choice: 'a')];

Future<void> _pump(
  WidgetTester tester,
  AppController controller, {
  double width = 390,
  double scale = 1,
  VoidCallback? onPlan,
}) async {
  tester.view.physicalSize = Size(width, 2600);
  tester.view.devicePixelRatio = 1;
  await tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.build(Brightness.light),
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(
            size: Size(width, 2600),
            textScaler: TextScaler.linear(scale),
          ),
          child: ListenableBuilder(
            listenable: controller,
            builder: (_, _) => TodayScreen(
              controller: controller,
              onPlan: onPlan ?? () {},
              onScripts: () {},
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

double _top(WidgetTester tester, Finder finder) => tester.getTopLeft(finder).dy;

const _allDone = 'Alles erledigt. Vorhang auf.';

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  testWidgets('the next event leads, below it only what still waits', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    final server = _handledServer();
    final controller = server.controller();
    await signIn(controller);
    await _pump(tester, controller);
    final unread = find.byKey(const ValueKey('today-unread-new'));
    final next = find.byKey(const ValueKey('today-next-compact'));
    // Answered: one line instead of the three buttons, the card stays.
    expect(find.text('Bin dabei'), findsNothing);
    expect(find.text('Du bist dabei'), findsOneWidget);
    // Handled items are gone: the read message and the voted poll.
    expect(find.text('Willkommen'), findsNothing);
    expect(find.text('Welche Bühne?'), findsNothing);
    expect(find.text('Zu erledigen 1', findRichText: true), findsOneWidget);
    final order = [
      next,
      unread,
      find.text('Demnächst'),
      find.text('Durchlaufprobe'),
    ];
    for (var i = 1; i < order.length; i++) {
      expect(_top(tester, order[i - 1]), lessThan(_top(tester, order[i])));
    }
    // The script is one tap away on the card of the next event.
    expect(
      find.descendant(
        of: next,
        matching: find.textContaining('Drehbuch öffnen'),
      ),
      findsOneWidget,
    );
    expect(find.text(_allDone), findsNothing);

    // Once it is read, one quiet line replaces the open items.
    await tester.tap(unread);
    await tester.pumpAndSettle();
    expect(find.byType(MessageDetailScreen), findsOneWidget);
    expect(server.actionBodies.last['action'], 'message.read');
    server.data['messages'] = [
      _message('new', 'Probenraum geändert', read: true),
      _message('old', 'Willkommen', read: true),
    ];
    await controller.refresh();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.textContaining('Zu erledigen'), findsNothing);
    final done = find.text(_allDone);
    expect(done, findsOneWidget);
    expect(_top(tester, next), lessThan(_top(tester, done)));
    expect(_top(tester, done), lessThan(_top(tester, find.text('Demnächst'))));
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('open items follow each other, the first can be answered', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    final server = TestServer()
      ..data['events'] = [
        _event('next', 'Szenenprobe', 2),
        _event('later', 'Durchlaufprobe', 5),
        _event('far', 'Premiere', 20),
      ]
      ..data['attendanceByEvent'] = {}
      ..data['messages'] = [_message('new', 'Probenraum geändert', read: false)]
      ..data['polls'] = [_poll()];
    final controller = server.controller();
    await signIn(controller);
    await _pump(tester, controller);
    expect(find.byKey(const ValueKey('today-next-compact')), findsNothing);
    final poll = find.byKey(const ValueKey('today-poll-poll'));
    final order = [
      find.byKey(const ValueKey('today-next-open')),
      find.byKey(const ValueKey('today-open-later')),
      find.byKey(const ValueKey('today-unread-new')),
      poll,
      find.text('Demnächst'),
    ];
    // The open event is answerable above, so the preview only shows 'far'.
    expect(find.text('Durchlaufprobe'), findsOneWidget);
    expect(find.text('Premiere'), findsOneWidget);
    for (var i = 1; i < order.length; i++) {
      expect(_top(tester, order[i - 1]), lessThan(_top(tester, order[i])));
    }
    // One item at a time is open: the poll waits for a tap.
    expect(find.text('Bin dabei'), findsNWidgets(2));
    expect(find.text('Großer Saal'), findsNothing);
    await tester.tap(find.text('Welche Bühne?'));
    await tester.pumpAndSettle();
    expect(find.text('Bin dabei'), findsOneWidget);
    // One tap votes, so each answer row is a full-size target.
    final answer = find.ancestor(
      of: find.text('Großer Saal'),
      matching: find.byType(InkWell),
    );
    expect(tester.getSize(answer.first).height, greaterThanOrEqualTo(48));
    // The open row also fits a small phone with large text.
    await _pump(tester, controller, width: 320, scale: 2);
    await tester.scrollUntilVisible(find.text('Abstimmung öffnen'), 300);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('sections fit small phones, large text and desktop', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    final controller = _handledServer().controller();
    await signIn(controller);
    for (final (width, scale) in [(320.0, 2.0), (412.0, 1.0), (1360.0, 1.0)]) {
      await _pump(tester, controller, width: width, scale: scale);
      for (final key in ['today-next-compact', 'today-later-later']) {
        await tester.scrollUntilVisible(find.byKey(ValueKey(key)), 300);
      }
      expect(tester.takeException(), isNull);
    }
    // On wide windows the events stay left, open items are the right column.
    for (final (column, item) in [
      ('today-primary-column', 'today-next-compact'),
      ('today-primary-column', 'today-later-later'),
      ('today-secondary-column', 'today-unread-new'),
    ]) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey(column)),
          matching: find.byKey(ValueKey(item)),
        ),
        findsOneWidget,
      );
    }
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('a slot pool still waiting for a choice is listed on top', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    final controller = AppController(
      localStore: MemoryLocalStore(),
      credentialStore: MemoryCredentialStore(),
    );
    await controller.init();
    await controller.startDemo();
    await _pump(tester, controller);
    expect(find.textContaining('Zeitfenster wählen · '), findsOneWidget);
    expect(
      _top(tester, find.text('Fotos fürs Programmheft')),
      lessThan(_top(tester, find.text('Demnächst'))),
    );
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('further open events can be answered right on the start page', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    final server = TestServer()
      ..data['events'] = [
        _event('next', 'Szenenprobe', 2),
        _event('second', 'Kostümprobe', 3),
        _event('third', 'Durchlaufprobe', 4),
        _event('fourth', 'Technikprobe', 6),
        _event('fifth', 'Generalprobe', 8),
      ]
      ..data['attendanceByEvent'] = {}
      ..data['messages'] = <dynamic>[];
    final controller = server.controller();
    await signIn(controller);
    var plans = 0;
    await _pump(tester, controller, onPlan: () => plans++);
    final second = find.byKey(const ValueKey('today-open-second'));
    final third = find.byKey(const ValueKey('today-open-third'));
    final fourth = find.byKey(const ValueKey('today-open-fourth'));
    Finder inside(Finder row, String text) =>
        find.descendant(of: row, matching: find.text(text));
    expect(find.byKey(const ValueKey('today-open-fifth')), findsNothing);
    // The fifth event still shows below, also with its answer.
    final fifth = find.byKey(const ValueKey('today-later-fifth'));
    expect(inside(fifth, 'Antworten'), findsOneWidget);
    await tester.tap(find.text('1 weitere Rückmeldung'));
    expect(plans, 1);

    // Another event than the first one can be opened to answer it.
    expect(inside(second, 'Bin dabei'), findsOneWidget);
    await tester.tap(inside(fourth, 'Antworten'));
    await tester.pumpAndSettle();
    expect(inside(second, 'Bin dabei'), findsNothing);
    expect(inside(fourth, 'Bin dabei'), findsOneWidget);
    await tester.tap(inside(second, 'Antworten'));
    await tester.pumpAndSettle();

    await tester.tap(inside(second, 'Bin dabei'));
    await tester.pumpAndSettle();
    expect(
      [server.actionBodies.last['eventId'], server.actionBodies.last['status']],
      ['second', 'yes'],
    );
    expect(find.byType(SnackBar), findsNothing);
    expect(second, findsNothing);

    // The next one opens by itself.
    await tester.tap(inside(third, 'Kann nicht'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Absagen'));
    await tester.pumpAndSettle();
    expect(
      [server.actionBodies.last['eventId'], server.actionBodies.last['status']],
      ['third', 'no'],
    );
    expect(find.byType(SnackBar), findsNothing);
    expect(controller.eventById('second')?.response, 'yes');
    expect(controller.eventById('third')?.response, 'no');
    expect(server.actionBodies.map((a) => a['status']), ['yes', 'no']);
    expect(third, findsNothing);
    // The next event itself is still waiting on its large card.
    expect(find.byKey(const ValueKey('today-next-open')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('an open poll can be voted in from its row', (tester) async {
    addTearDown(tester.view.reset);
    final server = TestServer()
      ..data['events'] = <dynamic>[]
      ..data['polls'] = [
        _poll(),
        {..._poll(), 'id': 'second', 'title': 'Welches Datum?'},
      ];
    // Keep the vote on the fake server, which only records actions.
    server.override = (request) {
      if (request.url.path.contains('/actions') &&
          request.body.contains('poll.vote')) {
        (server.data['polls'] as List).first['choice'] = 'b';
      }
      return null;
    };
    final controller = server.controller();
    await signIn(controller);
    await _pump(tester, controller);
    // Nothing else to answer here: the poll is open right away.
    expect(find.text('2 offene Abstimmungen'), findsOneWidget);
    expect(find.text('Alle Abstimmungen'), findsOneWidget);
    await tester.tap(find.text('Kleine Bühne'));
    await tester.pumpAndSettle();
    final body = server.actionBodies.last;
    expect(
      [body['action'], body['pollId'], body['optionId']],
      ['poll.vote', 'poll', 'b'],
    );
    expect(find.text('Stimme gespeichert'), findsOneWidget);
    // The second poll now leads, without a further hint.
    expect(find.text('Welches Datum?'), findsOneWidget);
    expect(find.text('Alle Abstimmungen'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('a poll voted in on its own page leaves the start page', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    final server = TestServer()
      ..data['events'] = <dynamic>[]
      ..data['polls'] = [
        {..._poll(), 'allowMultiple': true, 'totalVotes': 3},
      ];
    final controller = server.controller();
    await signIn(controller);
    server.offline = true;
    await _pump(tester, controller);
    expect(find.text('Kleine Bühne'), findsOneWidget);
    expect(find.byIcon(Icons.check_box_outline_blank), findsNWidgets(2));
    await tester.tap(find.text('Abstimmung öffnen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Großer Saal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kleine Bühne'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_box), findsNWidgets(2));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Welche Bühne?'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets(
    'multiple-choice poll can be ticked inline on Today without disappearing',
    (tester) async {
      addTearDown(tester.view.reset);
      final server = TestServer()
        ..data['events'] = <dynamic>[]
        ..data['polls'] = [
          {..._poll(), 'allowMultiple': true, 'totalVotes': 3},
        ];
      final controller = server.controller();
      await signIn(controller);
      server.offline = true;
      await _pump(tester, controller);
      expect(find.byIcon(Icons.check_box_outline_blank), findsNWidgets(2));
      // Full-size targets on inline multi-select rows too.
      final answer = find.ancestor(
        of: find.text('Großer Saal'),
        matching: find.byType(InkWell),
      );
      expect(tester.getSize(answer.first).height, greaterThanOrEqualTo(48));

      await tester.tap(find.text('Großer Saal'));
      await tester.pumpAndSettle();
      // Stays in place so further options can be ticked immediately.
      final row = find.byKey(const ValueKey('today-poll-poll'));
      expect(row, findsOneWidget);
      expect(find.byIcon(Icons.check_box), findsOneWidget);
      expect(find.byIcon(Icons.check_box_outline_blank), findsOneWidget);
      expect(controller.polls.single.selectedOptionIds, ['a']);
      expect(find.textContaining('wird synchronisiert'), findsOneWidget);

      await tester.tap(find.text('Kleine Bühne'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_box), findsNWidgets(2));
      expect(controller.polls.single.selectedOptionIds, ['a', 'b']);

      // Fits small phones with large text too.
      await _pump(tester, controller, width: 320, scale: 2);
      expect(tester.takeException(), isNull);

      // Done with it, the row goes.
      await tester.tap(find.text('Fertig'));
      await tester.pumpAndSettle();
      expect(row, findsNothing);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets('admins see new registrations among the open items', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    final server = TestServer()
      ..data['pendingAccounts'] = [
        {'uid': 'new', 'status': 'pending', 'identityReady': true},
        {'uid': 'other', 'status': 'pending', 'identityReady': true},
      ];
    final controller = server.controller();
    await signIn(controller);
    await _pump(tester, controller);
    final tile = find.byKey(const ValueKey('today-registrations'));
    expect(
      find.descendant(of: tile, matching: find.text('2 neue Registrierungen')),
      findsOneWidget,
    );
    await tester.tap(tile);
    await tester.pumpAndSettle();
    final screen = tester.widget<AccountsAdminScreen>(
      find.byType(AccountsAdminScreen),
    );
    // The waiting registrations stand on top of the whole list.
    expect(screen.initialStatus, isNull);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('cards show weekday, date and place', (tester) async {
    addTearDown(tester.view.reset);
    final server = TestServer()
      ..data['events'] = [
        _event('next', 'Szenenprobe', 2),
        _event('later', 'Durchlaufprobe', 5),
      ]
      ..data['attendanceByEvent'] = {};
    final controller = server.controller();
    await signIn(controller);
    await _pump(tester, controller);
    final next = controller.events.firstWhere((e) => e.id == 'next');
    final day = DateFormat('EEE d. MMM', 'de').format(next.startsAt!);
    expect(find.textContaining(day), findsOneWidget);
    // Answering keeps the card on top.
    await tester.tap(find.text('Bin dabei').first);
    await tester.pumpAndSettle();
    final compact = find.byKey(const ValueKey('today-next-compact'));
    expect(
      find.descendant(
        of: compact,
        matching: find.textContaining('Kolpingheim'),
      ),
      findsOneWidget,
    );
    expect(
      _top(tester, compact),
      lessThan(_top(tester, find.byKey(const ValueKey('today-open-later')))),
    );
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/api_client.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/admin/domain/admin_digest.dart';
import 'package:http/testing.dart';

import 'app_controller_test.dart' show TestServer, fixedNow, signIn;
import 'probentag_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('de'));

  late DateTime now;
  setUp(() => now = fixedNow);

  Future<AppController> open(TestServer server) async {
    final controller = AppController(
      apiClient: ApiClient(client: MockClient(server.handle)),
      localStore: MemoryLocalStore(),
      credentialStore: MemoryCredentialStore(),
      clock: () => now,
    );
    addTearDown(controller.dispose);
    await signIn(controller);
    return controller;
  }

  /// A server on which nothing at all is waiting.
  TestServer quiet() {
    final server = ensembleServer(people: 10);
    server.data['events'] = <dynamic>[];
    server.data['memberAttendanceByEvent'] = <String, dynamic>{};
    server.data['pendingAccounts'] = <dynamic>[];
    server.data['polls'] = <dynamic>[];
    server.data['slotPools'] = <dynamic>[];
    server.data['productions'] = [
      for (final p in jsonList(server.data['productions']).map(jsonMap))
        {
          ...p,
          'casting': {
            for (final role in jsonList(p['roles'])) jsonMap(role)['id']: 1,
          },
        },
    ];
    return server;
  }

  List<AdminTaskKind> kinds(AppController c) => [
    for (final task in AdminDigest.of(c).tasks) task.kind,
  ];

  test('lists what is waiting by urgency, one line per event', () async {
    final controller = await open(ensembleServer());
    final digest = AdminDigest.of(controller);
    expect(kinds(controller), [
      AdminTaskKind.registrations,
      AdminTaskKind.attendance,
      AdminTaskKind.responses,
      AdminTaskKind.responses,
      AdminTaskKind.slots,
      AdminTaskKind.poll,
      AdminTaskKind.casting,
      AdminTaskKind.casting,
    ]);
    expect(digest.tasks[0].count, 2);
    expect(digest.tasks[1].event!.id, 'gestern');
    expect(digest.tasks[2].event!.id, 'naechste');
    expect(digest.tasks[2].count, 4);
    // The card counts the same people as the responses page.
    expect(digest.groups!.count('open'), 4);
    expect(digest.groups!.count('yes'), 28);
    expect(digest.tasks[4].count, 37);
    expect(digest.tasks[5].count, 9);
    expect(digest.upcomingCount, 2);
    expect(digest.activePeople, 40);
  });

  test('nothing waiting: no tasks and no event', () async {
    final controller = await open(quiet());
    final digest = AdminDigest.of(controller);
    expect(digest.tasks, isEmpty);
    expect(digest.next, isNull);
    expect(digest.rehearsal, isNull);
  });

  test('is computed once until the data or the time changes it', () async {
    final server = ensembleServer();
    final controller = await open(server);
    final first = AdminDigest.of(controller);
    expect(identical(AdminDigest.of(controller), first), isTrue);
    now = fixedNow.add(const Duration(minutes: 1));
    expect(identical(AdminDigest.of(controller), first), isTrue);
    server.data['pendingAccounts'] = <dynamic>[];
    await controller.refresh();
    expect(kinds(controller), isNot(contains(AdminTaskKind.registrations)));
  });

  test('the card turns to recording three hours before the start and moves '
      'on at the end', () async {
    final server = quiet();
    server.data['events'] = [
      eventJson('a', 'Szenenprobe', const Duration(hours: 5)),
      eventJson('b', 'Durchlauf', const Duration(days: 2)),
    ];
    final controller = await open(server);
    (String?, EventPhase) card() {
      final digest = AdminDigest.of(controller);
      return (digest.next?.id, digest.phase);
    }

    DateTime at(int hours, [int minutes = 0]) =>
        fixedNow.add(Duration(hours: hours, minutes: minutes));
    expect(card(), ('a', EventPhase.ahead));
    now = at(1, 59);
    expect(card(), ('a', EventPhase.ahead));
    now = at(2);
    expect(card(), ('a', EventPhase.today));
    now = at(5);
    expect(card(), ('a', EventPhase.running));
    now = at(6, 59);
    expect(card(), ('a', EventPhase.running));
    now = at(7);
    expect(card(), ('b', EventPhase.ahead));
    expect(
      kinds(controller),
      contains(AdminTaskKind.attendance),
      reason: 'over and nobody recorded',
    );
    // A day after the end the server takes over the commitments.
    now = at(31);
    expect(kinds(controller), isNot(contains(AdminTaskKind.attendance)));
  });

  test('missing attendance skips what the server skips', () async {
    const ago = Duration(hours: -5);
    for (final (what, event, checkins) in [
      ('recorded', eventJson('e', 'Probe', ago), {'1': true}),
      ('social', eventJson('e', 'Feier', ago, kind: 'social'), null),
      (
        'called off',
        eventJson(
          'e',
          'Probe',
          ago,
          more: {'cancelledAt': '2026-09-11T08:00:00Z'},
        ),
        null,
      ),
      (
        'a booked slot',
        eventJson('e', 'Foto', ago, more: {'slotPoolId': 'pool'}),
        null,
      ),
    ]) {
      final server = quiet();
      server.data['events'] = [event];
      server.data['checkinsByEvent'] = {'e': ?checkins};
      expect(kinds(await open(server)), isEmpty, reason: what);
    }
    // A record taken back again is none.
    final server = quiet();
    server.data['events'] = [eventJson('e', 'Probe', ago)];
    server.data['checkinsByEvent'] = {
      'e': {'1': null},
    };
    expect(kinds(await open(server)), [AdminTaskKind.attendance]);
  });

  test('open answers are named within a week, where one is owed', () async {
    const soon = Duration(days: 2);
    for (final (what, event) in [
      ('later', eventJson('e', 'Probe', const Duration(days: 8), play: false)),
      (
        'auto-accepted',
        eventJson('e', 'Probe', soon, play: false, more: {'autoAccept': true}),
      ),
      (
        'closed',
        eventJson('e', 'Probe', soon, play: false, more: {'locked': true}),
      ),
      (
        'called off',
        eventJson(
          'e',
          'Probe',
          soon,
          play: false,
          more: {'cancelledAt': '2026-09-11T08:00:00Z'},
        ),
      ),
    ]) {
      final server = quiet();
      server.data['events'] = [event];
      expect(kinds(await open(server)), isEmpty, reason: what);
    }
  });

  test('unplanned scenes join the open answers of the same event', () async {
    final server = quiet();
    server.data['events'] = [
      eventJson('e', 'Szenenprobe', const Duration(days: 2)),
    ];
    var digest = AdminDigest.of(await open(server));
    expect(digest.tasks.single.kind, AdminTaskKind.responses);
    expect(digest.tasks.single.scenesMissing, isTrue);

    server.data['memberAttendanceByEvent'] = {
      'e': {for (var id = 1; id <= 10; id++) '$id': 'yes'},
    };
    digest = AdminDigest.of(await open(server));
    expect(digest.tasks.single.kind, AdminTaskKind.scenes);

    server.data['events'] = [
      eventJson(
        'e',
        'Szenenprobe',
        const Duration(days: 2),
        more: {
          'sceneIds': ['1'],
        },
      ),
    ];
    expect(AdminDigest.of(await open(server)).tasks, isEmpty);
  });

  test(
    'a poll is named in its last two days while votes are missing',
    () async {
      final server = quiet();
      JsonMap poll({
        int hours = 30,
        int? eligible = 10,
        int? votes = 4,
        bool closed = false,
      }) => {
        'id': 'p',
        'title': 'Wann?',
        'options': <dynamic>[],
        'closed': closed,
        'closesAt': fixedNow
            .add(Duration(hours: hours))
            .toUtc()
            .toIso8601String(),
        'eligibleCount': eligible,
        'eligibleVotes': votes,
      };
      for (final (what, value, named) in [
        ('ending soon', poll(), true),
        ('ending later', poll(hours: 60), false),
        ('all voted', poll(votes: 10), false),
        ('closed', poll(closed: true), false),
        ('an older server', poll(eligible: null, votes: null), false),
      ]) {
        server.data['polls'] = [value];
        final digest = AdminDigest.of(await open(server));
        expect(digest.tasks.length, named ? 1 : 0, reason: what);
        if (named) expect(digest.tasks.single.count, 6);
      }
    },
  );
}

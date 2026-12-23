import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/api_client.dart';
import 'package:theater_app/data/demo_data.dart';
import 'package:theater_app/data/local_store.dart';

final fixedNow = DateTime(2026, 9, 12, 12);

http.Response jsonResponse(JsonMap value, [int status = 200]) => http.Response(
  jsonEncode(value),
  status,
  headers: {'content-type': 'application/json'},
);

class TestServer {
  TestServer() {
    data = DemoData(now: fixedNow).snapshot();
    data['user'] = user;
  }
  late JsonMap data;
  bool offline = false, passwordRequired = false, failDeviceDeletion = false;
  int actionStatus = 200, logoutCalls = 0;
  String userId = 'member-a', token = 'test-token';
  final List<String> actionKeys = [];
  final List<JsonMap> actionBodies = [];
  Future<http.Response>? Function(http.Request)? override;
  JsonMap get user => {
    'userId': userId,
    'displayName': 'Testmitglied',
    'email': 'test@example.invalid',
    'role': 'admin',
    'mustChangePassword': passwordRequired,
  };

  Future<http.Response> handle(http.Request request) async {
    final special = override?.call(request);
    if (special != null) return special;
    final path = request.url.path.replaceFirst(RegExp(r'/$'), '');
    if (path.endsWith('/auth/login')) {
      return jsonResponse({
        'token': token,
        'expiresAt': '2027-01-01T00:00:00Z',
        'user': user,
      });
    }
    if (path.endsWith('/auth/logout')) {
      logoutCalls++;
      return jsonResponse({'ok': true});
    }
    if (path.endsWith('/auth/password')) {
      token = 'rotated-test-token';
      passwordRequired = false;
      return jsonResponse({
        'token': token,
        'expiresAt': '2027-01-01T00:00:00Z',
        'user': user,
      });
    }
    if (path.endsWith('/devices')) {
      if (request.method == 'DELETE' && failDeviceDeletion) {
        return jsonResponse({'error': 'device unavailable'}, 503);
      }
      return jsonResponse({'ok': true, 'pushEnabled': true});
    }
    if (path.endsWith('/snapshot')) {
      if (offline) throw http.ClientException('test offline');
      if (passwordRequired) {
        return jsonResponse({'error': 'Passwort ändern'}, 403);
      }
      data['user'] = user;
      return jsonResponse(data);
    }
    if (path.endsWith('/actions')) {
      actionKeys.add(request.headers['Idempotency-Key']!);
      final body = jsonMap(jsonDecode(request.body));
      actionBodies.add(body);
      if (offline) throw http.ClientException('test offline');
      if (actionStatus != 200) {
        return jsonResponse({
          'error': 'Termin inzwischen gesperrt',
        }, actionStatus);
      }
      if (body['action'] == 'attendance') {
        (data['attendanceByEvent'] as Map)[body['eventId']] = body['status'];
      }
      return jsonResponse({'ok': true, 'id': 'server-created-absence'});
    }
    if (path.endsWith('/script')) {
      if (offline) throw http.ClientException('test offline');
      return jsonResponse(
        DemoData(now: fixedNow).script(DemoData.mainProductionId).toJson(),
      );
    }
    return jsonResponse({'error': 'not found'}, 404);
  }

  AppController controller({
    MemoryLocalStore? store,
    MemoryCredentialStore? credentials,
    DateTime Function()? clock,
  }) => AppController(
    apiClient: ApiClient(client: MockClient(handle)),
    localStore: store ?? MemoryLocalStore(),
    credentialStore: credentials ?? MemoryCredentialStore(),
    clock: clock ?? () => fixedNow,
  );
}

/// Starts at [fixedNow] and runs with the timers of a widget test.
DateTime Function() runningClock(WidgetTester tester) {
  final start = tester.binding.clock.now();
  return () => fixedNow.add(tester.binding.clock.now().difference(start));
}

/// Taps twice before anything else can happen, as a double tap on a busy
/// phone does: the button is still there although the first tap has begun to
/// send.
Future<void> tapTwice(WidgetTester tester, Finder finder) async {
  final place = tester.getCenter(finder);
  for (final pointer in [TestPointer(901), TestPointer(902)]) {
    tester.binding.handlePointerEvent(pointer.down(place));
    tester.binding.handlePointerEvent(pointer.up());
  }
}

Future<void> signIn(
  AppController controller, {
  String origin = 'https://theater.example.invalid',
}) async {
  await controller.init();
  await controller.login(
    email: 'test@example.invalid',
    password: 'secret-long-password',
    baseUrl: origin,
  );
}

/// Counts what is written, and fails from [failFrom] on.
class RecordingStore extends MemoryLocalStore {
  int writes = 0;
  int? failFrom;
  JsonMap? state;

  @override
  Future<void> write(String account, String key, JsonMap value) async {
    if (key != 'state') return super.write(account, key, value);
    if (writes >= (failFrom ?? 1 << 30)) throw StateError('disk full');
    writes++;
    state = cloneJson(value);
    await super.write(account, key, value);
  }

  List<Object?> get outbox => [
    for (final e in jsonList(state?['outbox'])) jsonMap(e)['id'],
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group(
    'a confirmed change is shown and stored with the snapshot after it',
    () {
      late TestServer server;
      late RecordingStore store;
      late AppController c;

      /// What the listeners saw: the answer and the number of waiting changes.
      late List<(String, int)> shown;

      /// Holds the snapshots after the sign-in.
      Completer<http.Response>? gate;

      Future<void> start() async {
        server = TestServer();
        store = RecordingStore();
        gate = null;
        c = server.controller(store: store);
        addTearDown(c.dispose);
        await signIn(c);
        server.override = (request) =>
            request.url.path.contains('/snapshot') ? gate?.future : null;
        store.writes = 0;
        shown = [];
        c.addListener(
          () => shown.add((
            c.events.firstWhere((e) => e.id == 'demo-rehearsal').response,
            c.pendingCount,
          )),
        );
      }

      test('one answer is shown as waiting, then as sent', () async {
        await start();
        final version = c.dataVersion;
        // The server's own fields change with it, too.
        server.data['members'] = [
          ...jsonList(server.data['members']),
          {'id': 77, 'name': 'Neu'},
        ];
        await c.respond('demo-rehearsal', 'yes');
        expect(shown, [('yes', 1), ('yes', 0)]);
        expect(store.writes, 2);
        expect(c.dataVersion - version, 2);
        expect(store.outbox, isEmpty);
        expect(c.members.map((m) => m.id), contains(77));
      });

      testWidgets('a slow snapshot does not hold up "sent"', (tester) async {
        await start();
        gate = Completer();
        final change = c.respond('demo-rehearsal', 'yes');
        await tester.pump(const Duration(milliseconds: 500));
        expect(shown, [('yes', 1)]);
        expect(store.outbox, hasLength(1));
        await tester.pump(const Duration(milliseconds: 200));
        expect(shown, [('yes', 1), ('yes', 0)]);
        expect(store.outbox, isEmpty);
        gate!.complete(jsonResponse(server.data));
        expect(await change, ActionOutcome.synced);
        expect(c.pendingCount, 0);
      });

      test('stopped before that, the same key is sent again', () async {
        await start();
        gate = Completer();
        unawaited(c.respond('demo-rehearsal', 'yes'));
        while (server.actionKeys.isEmpty || c.pendingCount > 0) {
          await Future<void>.delayed(Duration.zero);
        }
        expect(store.outbox, server.actionKeys);
        final restarted = server.controller(store: store);
        addTearDown(restarted.dispose);
        gate = null;
        await signIn(restarted);
        await restarted.refresh();
        expect(restarted.pendingCount, 0);
        expect(server.actionKeys, hasLength(2));
        expect(server.actionKeys.toSet(), hasLength(1));
      });

      test('without the snapshot the change still counts as sent', () async {
        await start();
        server.override = (request) => request.url.path.contains('/snapshot')
            ? Future.value(jsonResponse({'error': 'kaputt'}, 500))
            : null;
        expect(await c.respond('demo-rehearsal', 'yes'), ActionOutcome.synced);
        expect(shown.last, ('yes', 0));
        expect(store.outbox, isEmpty);
        expect(
          jsonMap(
            jsonMap(store.state!['snapshot'])['attendanceByEvent'],
          )['demo-rehearsal'],
          'yes',
        );
        expect(c.isOffline, isTrue);
      });

      test('changes that waited offline are confirmed in one go', () async {
        await start();
        server.offline = true;
        await c.respond('demo-rehearsal', 'yes');
        await c.addAbsence(fixedNow, fixedNow, 'A');
        await c.respond('demo-rehearsal', 'no', reason: 'Krank');
        expect(c.pendingCount, 3);
        server.offline = false;
        shown.clear();
        store.writes = 0;
        await c.refresh(silent: true);
        // The error of the failed attempts goes first.
        expect(shown, [('no', 3), ('no', 0)]);
        expect(store.writes, 1);
        expect(server.actionKeys.toSet(), hasLength(3));
      });

      test('what cannot be stored stays waiting with its key', () async {
        await start();
        store.failFrom = 1;
        expect(await c.respond('demo-rehearsal', 'yes'), ActionOutcome.queued);
        expect(c.pendingCount, 1);
        expect(c.outbox.single.id, server.actionKeys.single);
        expect(c.error, contains('Serverbestätigung'));
        expect(shown.last, ('yes', 1));
        expect(store.outbox, server.actionKeys);
        store.failFrom = null;
        await c.refresh();
        expect(c.pendingCount, 0);
        expect(c.error, isNull);
        expect(server.actionKeys, hasLength(2));
        expect(server.actionKeys.toSet(), hasLength(1));
        expect(store.outbox, isEmpty);
      });

      test('an absence is known by the server\'s id once it is sent', () async {
        await start();
        server.override = (request) {
          if (request.url.path.contains('/actions')) {
            server.data['absences'] = [
              {
                'id': 'server-created-absence',
                'from': '2026-09-13',
                'to': '2026-09-13',
              },
            ];
          }
          return null;
        };
        await c.addAbsence(DateTime(2026, 9, 13), DateTime(2026, 9, 13), 'Weg');
        expect(c.absences.single.id, 'server-created-absence');
      });
    },
  );

  test(
    'offline change survives restart and keeps one idempotency key until acknowledged',
    () async {
      final server = TestServer(),
          store = MemoryLocalStore(),
          credentials = MemoryCredentialStore();
      final first = server.controller(store: store, credentials: credentials);
      await signIn(first);
      server.offline = true;
      await first.respond('demo-rehearsal', 'yes');
      expect(first.pendingCount, 1);
      expect(first.events.first.response, 'yes');
      expect(first.isOffline, isTrue);
      final key = first.outbox.single.id;
      expect(
        jsonEncode(credentials.value),
        isNot(contains('secret-long-password')),
      );
      first.dispose();

      final second = server.controller(store: store, credentials: credentials);
      await second.init();
      expect(second.pendingCount, 1);
      expect(second.events.first.response, 'yes');
      expect(second.outbox.single.id, key);
      server.offline = false;
      await second.refresh();
      expect(second.pendingCount, 0);
      expect(second.events.first.response, 'yes');
      expect(server.actionKeys.toSet(), {key});
      second.dispose();
    },
  );

  test(
    'permanent conflict rolls back optimism and explicit retry uses a fresh key',
    () async {
      final server = TestServer();
      final subject = server.controller();
      await signIn(subject);
      server.actionStatus = 409;
      await expectLater(
        subject.respond('demo-rehearsal', 'yes'),
        throwsA(isA<ApiException>()),
      );
      expect(subject.failedCount, 1);
      expect(subject.pendingCount, 0);
      expect(subject.events.first.response, 'open');
      expect(subject.outbox.single.lastError, 'Termin inzwischen gesperrt');
      final oldId = subject.outbox.single.id;
      server.actionStatus = 200;
      await subject.retryFailed(oldId);
      expect(subject.failedCount, 0);
      expect(subject.events.first.response, 'yes');
      expect(server.actionKeys.last, isNot(oldId));
      subject.dispose();
    },
  );

  test('late login response cannot restore credentials after logout', () async {
    final gate = Completer<http.Response>(), requested = Completer<void>();
    final server = TestServer(), credentials = MemoryCredentialStore();
    server.override = (request) {
      if (request.url.path
          .replaceFirst(RegExp(r'/$'), '')
          .endsWith('/auth/login')) {
        requested.complete();
        return gate.future;
      }
      return null;
    };
    final controller = server.controller(credentials: credentials);
    await controller.init();
    final login = controller.login(
      email: 'test@example.invalid',
      password: 'secret-long-password',
      baseUrl: 'https://theater.example.invalid',
    );
    await requested.future;
    await controller.logout();
    gate.complete(jsonResponse({'token': 'late-token', 'user': server.user}));
    await login;
    expect(controller.user, isNull);
    expect(credentials.value, isNull);
    expect(controller.events, isEmpty);
    controller.dispose();
  });

  test(
    'logout fences an in-flight mutation and removes account cache',
    () async {
      final gate = Completer<http.Response>(), requested = Completer<void>();
      final server = TestServer(),
          store = MemoryLocalStore(),
          credentials = MemoryCredentialStore();
      final controller = server.controller(
        store: store,
        credentials: credentials,
      );
      await signIn(controller);
      server.override = (request) {
        if (request.url.path
            .replaceFirst(RegExp(r'/$'), '')
            .endsWith('/actions')) {
          requested.complete();
          return gate.future;
        }
        return null;
      };
      final change = controller.respond('demo-rehearsal', 'yes');
      await requested.future;
      await controller.logout();
      gate.complete(jsonResponse({'ok': true}));
      await change;
      expect(controller.user, isNull);
      expect(controller.pendingCount, 0);
      expect(credentials.value, isNull);
      server.override = null;
      server.offline = true;
      await controller.login(
        email: 'test@example.invalid',
        password: 'secret-long-password',
        baseUrl: 'https://theater.example.invalid',
      );
      expect(controller.events, isEmpty);
      controller.dispose();
    },
  );

  test(
    'cache and preferences are isolated by server origin and account',
    () async {
      final server = TestServer();
      final subject = server.controller();
      await signIn(subject);
      await subject.setPreference('reader.role', 'PRIVATE-A');
      server.offline = true;
      await subject.login(
        email: 'test@example.invalid',
        password: 'secret-long-password',
        baseUrl: 'https://other.example.invalid',
      );
      expect(subject.preferences, isEmpty);
      expect(subject.events, isEmpty);
      expect(subject.isDemo, isFalse);
      server.userId = 'member-b';
      await subject.login(
        email: 'other@example.invalid',
        password: 'secret-long-password',
        baseUrl: 'https://theater.example.invalid',
      );
      expect(subject.preferences, isEmpty);
      expect(subject.events, isEmpty);
      subject.dispose();
    },
  );

  test(
    'fresh mandatory-password flag wins over a stale cached user profile',
    () async {
      final server = TestServer();
      final controller = server.controller();
      await signIn(controller);
      expect(controller.user!.mustChangePassword, isFalse);
      server.passwordRequired = true;
      await controller.login(
        email: 'test@example.invalid',
        password: 'temporary-password',
        baseUrl: 'https://theater.example.invalid',
      );
      expect(controller.user!.mustChangePassword, isTrue);
      await expectLater(
        controller.respond('demo-rehearsal', 'yes'),
        throwsA(isA<ApiException>()),
      );
      controller.dispose();
    },
  );

  test(
    'older snapshot cannot erase an action committed while it was in flight',
    () async {
      final server = TestServer();
      final subject = server.controller();
      await signIn(subject);
      final oldSnapshot = cloneJson(server.data),
          gate = Completer<http.Response>(),
          requested = Completer<void>();
      var heldOnce = false;
      server.override = (request) {
        if (request.url.path
                .replaceFirst(RegExp(r'/$'), '')
                .endsWith('/snapshot') &&
            !heldOnce) {
          heldOnce = true;
          requested.complete();
          return gate.future;
        }
        return null;
      };
      final refresh = subject.refresh();
      await requested.future;
      final change = subject.respond('demo-rehearsal', 'yes');
      while (server.actionKeys.isEmpty) {
        await Future<void>.delayed(Duration.zero);
      }
      // Let the acknowledged action update the baseline before releasing the old snapshot.
      while (subject.pendingCount != 0) {
        await Future<void>.delayed(Duration.zero);
      }
      gate.complete(jsonResponse(oldSnapshot));
      await Future.wait([refresh, change]);
      expect(subject.events.first.response, 'yes');
      subject.dispose();
    },
  );

  test(
    'password rotation fences unauthorized responses using the previous token',
    () async {
      final server = TestServer();
      final subject = server.controller();
      await signIn(subject);
      final gate = Completer<http.Response>(), requested = Completer<void>();
      server.override = (request) {
        if (request.url.path
                .replaceFirst(RegExp(r'/$'), '')
                .endsWith('/snapshot') &&
            request.headers['Authorization'] == 'Bearer test-token') {
          requested.complete();
          return gate.future;
        }
        return null;
      };
      final epoch = subject.sessionEpoch;
      final oldRefresh = subject.refresh();
      await requested.future;
      await subject.changePassword('secret-long-password', 'new-long-password');
      gate.complete(jsonResponse({'error': 'old token expired'}, 401));
      await oldRefresh;
      expect(subject.user, isNotNull);
      expect(subject.sessionEpoch, greaterThan(epoch));
      expect(subject.error, isNull);
      subject.dispose();
    },
  );

  test('check-in excludes inactive members from the server payload', () async {
    final server = TestServer();
    jsonList(
      server.data['members'],
    ).add({'id': 99, 'name': 'Inactive', 'active': false});
    final controller = server.controller();
    await signIn(controller);
    await controller.checkIn('demo-rehearsal', [1, 99]);
    expect(
      jsonList(
        server.actionBodies.last['members'],
      ).map((e) => jsonMap(e)['id']),
      isNot(contains(99)),
    );
    controller.dispose();
  });

  test(
    'absence overlay uses authoritative German date near UTC midnight',
    () async {
      final server = TestServer();
      server.data['events'] = [
        {
          'id': 'midnight',
          'title': 'Night rehearsal',
          // UTC date is still the 12th; the German calendar date is the 13th.
          'startsAt': '2026-09-12T23:30:00Z',
          'endsAt': '2026-09-13T01:30:00Z',
          'eventDate': '2026-09-13',
        },
      ];
      final controller = server.controller();
      await signIn(controller);
      server.offline = true;
      await controller.addAbsence(
        DateTime(2026, 9, 13),
        DateTime(2026, 9, 13),
        'Away',
      );
      expect(controller.events.single.response, 'no');
      await controller.deleteAbsence(controller.absences.single.id);
      expect(controller.events.single.response, 'open');
      expect(controller.pendingCount, 0);
      controller.dispose();
    },
  );

  test(
    'script-service outage preserves previously loaded production metadata',
    () async {
      final server = TestServer();
      final subject = server.controller();
      await signIn(subject);
      await subject.loadScript(DemoData.mainProductionId);
      server.data['productions'] = [];
      server.data['scriptService'] = {'available': false};
      await subject.refresh();
      expect(subject.productions, isNotEmpty);
      expect(subject.scripts[DemoData.mainProductionId]?.cues, isNotEmpty);
      server.data['scriptService'] = {'available': true};
      await subject.refresh();
      expect(subject.productions, isEmpty);
      subject.dispose();
    },
  );

  test('device deletion failure never prevents session logout', () async {
    final server = TestServer();
    final controller = server.controller();
    await signIn(controller);
    await controller.registerDevice('fake-token', 'android');
    server.failDeviceDeletion = true;
    await controller.logout();
    expect(server.logoutCalls, 1);
    controller.dispose();
  });

  test(
    'unconfirmed successful HTTP response keeps its durable action pending',
    () async {
      final server = TestServer();
      final controller = server.controller();
      await signIn(controller);
      server.override = (request) => request.url.path.endsWith('/actions/')
          ? Future.value(jsonResponse({'unexpected': true}))
          : null;
      await controller.respond('demo-rehearsal', 'yes');
      expect(controller.pendingCount, 1);
      expect(
        controller.outbox.single.lastError,
        contains('nicht eindeutig bestätigt'),
      );
      controller.dispose();
    },
  );

  test(
    'native rehearsal-script assignment is reversible and persisted in demo',
    () async {
      final controller = AppController(
        localStore: MemoryLocalStore(),
        credentialStore: MemoryCredentialStore(),
        clock: () => fixedNow,
      );
      await controller.init();
      await controller.startDemo();
      await controller.linkEventScript(
        'demo-rehearsal',
        DemoData.secondProductionId,
        ['1'],
      );
      expect(controller.events.first.productionId, DemoData.secondProductionId);
      expect(controller.events.first.sceneIds, ['1']);
      await controller.linkEventScript('demo-rehearsal', null, []);
      expect(controller.events.first.productionId, isNull);
      expect(controller.events.first.sceneIds, isEmpty);
      controller.dispose();
    },
  );

  test(
    'demo is explicit, mutable and contains only fictional fixtures',
    () async {
      final controller = AppController(
        localStore: MemoryLocalStore(),
        credentialStore: MemoryCredentialStore(),
        clock: () => fixedNow,
      );
      await controller.init();
      expect(controller.isDemo, isFalse);
      expect(controller.user, isNull);
      await controller.startDemo();
      expect(controller.isDemo, isTrue);
      expect(controller.events.first.startsAt, DateTime(2026, 9, 13, 19));
      await controller.respond('demo-rehearsal', 'no', reason: 'Test');
      expect(controller.events.first.declineReason, 'Test');
      expect(controller.polls, isEmpty);
      await controller.respond(
        'demo-rehearsal',
        'late',
        expectedArrivalAt: DateTime(2026, 9, 13, 19, 30),
      );
      expect(controller.events.first.response, 'late');
      expect(
        controller.events.first.expectedArrivalAt,
        DateTime(2026, 9, 13, 19, 30),
      );
      await controller.addAbsence(
        DateTime(2026, 9, 15),
        DateTime(2026, 9, 16),
        'Demo',
      );
      expect(controller.absences, hasLength(1));
      expect(controller.pendingCount, 0);
      controller.dispose();
    },
  );

  test('the inboxes are asked at most every 15 minutes', () async {
    final server = TestServer();
    var now = fixedNow, offline = false;
    final asked = <String>[];
    server.override = (request) {
      final path = request.url.path
          .replaceFirst(ApiClient.pathPrefix, '')
          .replaceFirst(RegExp(r'/$'), '');
      if (!path.startsWith('/notices') && !path.startsWith('/games')) {
        return null;
      }
      asked.add(path);
      if (offline) throw http.ClientException('offline');
      return Future.value(
        jsonResponse({
          'notices': [
            {'id': 'n${asked.length}'},
          ],
          if (path.endsWith('/results'))
            'nextCheckAt': fixedNow
                .add(const Duration(minutes: 40))
                .toUtc()
                .toIso8601String(),
        }),
      );
    };
    final c = server.controller(clock: () => now);
    addTearDown(c.dispose);
    await signIn(c);
    Future<Object?> notice([String path = '/notices']) async =>
        jsonMap(jsonList((await c.remote(path))['notices']).single)['id'];

    expect(await notice(), 'n1');
    now = now.add(const Duration(minutes: 14, seconds: 59));
    expect(await notice(), 'n1');
    now = now.add(const Duration(seconds: 1));
    expect(await notice(), 'n2');
    // Something confirmed: the answer from before no longer counts.
    await c.remote('/notices/seen', method: 'PUT', body: {'id': 'n2'});
    expect(await notice(), 'n4');
    // A failure is not kept, and nothing else is.
    offline = true;
    now = now.add(AppController.inboxInterval);
    await expectLater(c.remote('/notices'), throwsA(isA<ApiException>()));
    offline = false;
    expect(await notice(), 'n6');
    await c.remote('/games/runner/weekly');
    await c.remote('/games/runner/weekly');
    expect(asked, hasLength(8));

    // The week ends at the time the answer names.
    asked.clear();
    now = fixedNow.add(const Duration(minutes: 38));
    const results = '/games/runner/weekly/results';
    await notice(results);
    now = fixedNow.add(const Duration(minutes: 39, seconds: 59));
    await notice(results);
    expect(asked, hasLength(1));
    now = fixedNow.add(const Duration(minutes: 40));
    await notice(results);
    expect(asked, hasLength(2));

    // Another account starts from nothing.
    now = fixedNow;
    asked.clear();
    await notice();
    server.userId = 'member-b';
    await c.login(
      email: 'other@example.invalid',
      password: 'secret-long-password',
      baseUrl: 'https://theater.example.invalid',
    );
    await notice();
    expect(asked, hasLength(2));
  });

  test('API rejects credential-bearing or insecure origins', () {
    expect(
      () => ApiClient.normalizeBaseUrl('https://name:secret@example.invalid'),
      throwsA(isA<ApiException>()),
    );
    expect(
      () => ApiClient.normalizeBaseUrl('http://example.invalid'),
      throwsA(isA<ApiException>()),
    );
    expect(
      () => ApiClient.normalizeBaseUrl('https://example.invalid/api'),
      throwsA(isA<ApiException>()),
    );
    expect(
      ApiClient.normalizeBaseUrl('https://example.invalid/'),
      'https://example.invalid',
    );
  });
}

import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/deep_links.dart';
import 'package:theater_app/app/shell/app_navigation.dart';
import 'package:theater_app/app/shell/app_section.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/device_services.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/api_client.dart';
import 'package:theater_app/data/demo_data.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/auth/auth.dart';
import 'package:theater_app/features/events/ui/event_detail_screen.dart';
import 'package:theater_app/features/polls/ui/poll_detail_screen.dart';
import 'package:theater_app/features/rehearsal/ui/attendance_screen.dart';
import 'package:theater_app/features/slots/ui/slot_pool_screen.dart';
import 'package:theater_app/main.dart';
import 'package:theater_app/shared/widgets/load_state.dart';

import 'app_controller_test.dart' show fixedNow, jsonResponse;
import 'firebase_access_test.dart' show FakeIdentity;

bool isPath(http.Request request, String path) =>
    request.url.path.replaceFirst(RegExp(r'/$'), '').endsWith(path);

/// Like Firebase: no uid until the sign-in is restored, which [gate] holds.
class GatedIdentity extends FakeIdentity {
  GatedIdentity(this.restoredUid);
  String? restoredUid;
  Completer<void>? gate = Completer<void>();
  bool ready = false;
  int signOuts = 0;

  /// Thrown by [token] instead of handing one out, like Firebase failing to
  /// refresh the ID token; with [signOutOnTokenError] Firebase has also
  /// dropped the sign-in by then.
  Object? tokenError;
  bool signOutOnTokenError = false;

  @override
  String? get uid => ready ? restoredUid : null;
  @override
  set uid(String? value) => restoredUid = value;

  @override
  Future<String> token(String expectedUid) async {
    final error = tokenError;
    if (error != null) {
      if (signOutOnTokenError) restoredUid = null;
      throw error;
    }
    return super.token(expectedUid);
  }

  @override
  Future<void> initialize() async {
    await gate?.future;
    ready = true;
  }

  void release() {
    if (!gate!.isCompleted) gate!.complete();
  }

  @override
  Future<void> signOut() async {
    signOuts++;
    restoredUid = null;
  }
}

/// A Firebase server: `/auth/session`, `/snapshot`, `/actions`, `/devices`.
class FirebaseServer {
  String status = 'approved', role = 'member';
  List<String> features = ['addressedToMe'];
  final requests = <String>[];
  Future<http.Response>? Function(http.Request)? override;

  /// Names its snapshots like a current server and repeats none the app
  /// still has. [answers] lists what the app named and the status.
  bool tagged = false;
  final answers = <(String?, int)>[];

  http.Response answer(http.Request request, String uid) {
    final data = snapshot(uid);
    if (!tagged) return jsonResponse(data);
    final tag = '"${jsonEncode({...data, 'serverTime': null}).hashCode}"';
    final known = request.headers['If-None-Match'];
    answers.add((known, known == tag ? 304 : 200));
    return known == tag
        ? http.Response('', 304, headers: {'etag': tag})
        : http.Response(
            jsonEncode(data),
            200,
            headers: {'content-type': 'application/json', 'etag': tag},
          );
  }

  int count(String method, String path) =>
      requests.where((r) => r == '$method $path').length;

  JsonMap user(String uid) => {
    'userId': uid,
    'displayName': 'Testmitglied',
    'email': uid,
    'role': role,
    'status': status,
    'personId': status == 'approved' ? 1 : null,
    'identityReady': true,
    'emailVerified': true,
    // The app does not keep `provider`; it used to break the comparison.
    'provider': 'password',
    'permissions': <String>[],
  };

  JsonMap snapshot(String uid) => {
    ...DemoData(now: fixedNow).snapshot(),
    'user': user(uid),
    'capabilities': {'pushConfigured': true, 'features': features},
    'serverTime': DateTime.now().toIso8601String(),
  };

  MockClient client(String? Function() uid) => MockClient((request) async {
    final path = request.url.path
        .replaceFirst(ApiClient.pathPrefix, '')
        .replaceFirst(RegExp(r'/$'), '');
    requests.add('${request.method} $path');
    final special = override?.call(request);
    if (special != null) return special;
    final who = uid() ?? '';
    return switch (path) {
      '/auth/session' => jsonResponse({'user': user(who)}),
      '/snapshot' when status != 'approved' => jsonResponse({
        'error': 'Dein Theaterzugang ist noch nicht freigegeben.',
        'code': 'access',
      }, 403),
      '/snapshot' => answer(request, who),
      '/devices' => jsonResponse({'ok': true, 'pushEnabled': true}),
      '/actions' => jsonResponse({'ok': true, 'id': 'server-id'}),
      _ => jsonResponse({'ok': true}),
    };
  });
}

/// Counts push restores and holds each until [release].
class RecordingDevices extends DeviceServices {
  RecordingDevices(super.controller)
    : super(onTarget: (_) {}, onForegroundMessage: (_) {});
  final runs = <int>[];
  final _gates = <Completer<void>>[];

  @override
  Future<void> runPushRestore() {
    runs.add(controller.sessionEpoch);
    final gate = Completer<void>();
    _gates.add(gate);
    return gate.future;
  }

  void release() {
    for (final gate in _gates) {
      if (!gate.isCompleted) gate.complete();
    }
  }
}

class Session {
  Session(this.server, {this.uid = 'a@example.invalid'});
  final FirebaseServer server;
  final String uid;
  final store = MemoryLocalStore();
  final credentials = MemoryCredentialStore();
  var now = fixedNow;

  AppController controller(FakeIdentity identity) => AppController(
    identity: identity,
    localStore: store,
    credentialStore: credentials,
    apiClient: ApiClient(client: server.client(() => identity.uid)),
    clock: () => now,
  );

  /// Signs in once and syncs, so the next start finds stored data.
  Future<void> signInOnce() async {
    final identity = FakeIdentity();
    final c = controller(identity);
    await c.init();
    await c.login(
      email: uid,
      password: 'Long password!2026',
      baseUrl: 'https://theater.example.invalid',
    );
    expect(c.hasAccess, server.status == 'approved');
    c.dispose();
    server.requests.clear();
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  group('silent sync', () {
    test('an unchanged sync notifies no listener', () async {
      final session = Session(FirebaseServer());
      await session.signInOnce();
      final c = session.controller(GatedIdentity(session.uid)..release());
      addTearDown(c.dispose);
      await c.init();
      await c.refresh(silent: true);
      var notified = 0;
      c.addListener(() => notified++);
      // Within the access interval only the snapshot is asked.
      await c.refresh(silent: true);
      expect(notified, 0);
      expect(session.server.count('GET', '/auth/session'), 1);
      // With a due access check as well.
      session.now = session.now.add(AppController.accessCheckInterval);
      await c.refresh(silent: true);
      expect(notified, 0);
      expect(session.server.count('GET', '/auth/session'), 2);
      expect(session.server.count('GET', '/snapshot'), 3);
    });

    test(
      'an unchanged sync redraws for a new day or a started event',
      () async {
        final session = Session(FirebaseServer());
        await session.signInOnce();
        final c = session.controller(GatedIdentity(session.uid)..release());
        addTearDown(c.dispose);
        await c.init();
        await c.refresh(silent: true);
        var notified = 0;
        c.addListener(() => notified++);
        final start = c.events
            .map((e) => e.startsAt!)
            .firstWhere((at) => at.isAfter(session.now));
        session.now = start.subtract(const Duration(seconds: 1));
        await c.refresh(silent: true);
        expect(notified, 1, reason: 'the day changed');
        await c.refresh(silent: true);
        expect(notified, 1);
        session.now = start;
        await c.refresh(silent: true);
        expect(notified, 2, reason: 'the event began');
        await c.refresh(silent: true);
        expect(notified, 2);
      },
    );

    test('a changed user still redraws once', () async {
      final session = Session(FirebaseServer());
      await session.signInOnce();
      final c = session.controller(GatedIdentity(session.uid)..release());
      addTearDown(c.dispose);
      await c.init();
      await c.refresh(silent: true);
      var notified = 0;
      c.addListener(() => notified++);
      session.server.override = (request) => isPath(request, '/snapshot')
          ? Future.value(
              jsonResponse({
                ...session.server.snapshot(session.uid),
                'user': {
                  ...session.server.user(session.uid),
                  'displayName': 'Neuer Name',
                },
              }),
            )
          : null;
      await c.refresh(silent: true);
      expect(notified, 1);
      expect(c.user!.name, 'Neuer Name');
    });

    test('a clean send refreshes without showing progress', () async {
      final session = Session(FirebaseServer());
      await session.signInOnce();
      final c = session.controller(GatedIdentity(session.uid)..release());
      addTearDown(c.dispose);
      await c.init();
      await c.refresh(silent: true);
      final busy = <bool>[];
      c.addListener(() => busy.add(c.busy));
      final event = c.events.first;
      await c.respond(event.id, 'yes');
      expect(busy, isNot(contains(true)));
      expect(session.server.count('POST', '/actions'), 1);
      expect(session.server.count('GET', '/snapshot'), 2);
      expect(c.pendingCount, 0);
    });
  });

  group('a snapshot the app still has is not sent again', () {
    late Session session;
    late FirebaseServer server;
    setUp(() async {
      server = FirebaseServer()..tagged = true;
      session = Session(server);
      await session.signInOnce();
      expect(server.answers, [(null, 200)]);
      server.answers.clear();
    });
    Future<AppController> start({String? uid}) async {
      final c = session.controller(
        GatedIdentity(uid ?? session.uid)..release(),
      );
      addTearDown(c.dispose);
      await c.init();
      await c.refresh(silent: true);
      return c;
    }

    List<int> statuses() => [for (final (_, status) in server.answers) status];

    test('neither at a start nor afterwards', () async {
      session.now = session.now.add(const Duration(minutes: 2));
      final c = await start();
      expect(c.lastSync, session.now);
      var notified = 0;
      c.addListener(() => notified++);
      final version = c.dataVersion, events = c.events;
      await c.refresh(silent: true);
      expect(statuses(), [304, 304]);
      expect(notified, 0);
      expect(c.dataVersion, version);
      expect(c.events, same(events));
      expect(c.isOffline, isFalse);
      // Asked for by hand, it still says when it last asked.
      session.now = session.now.add(const Duration(minutes: 2));
      await c.refresh();
      expect(statuses(), [304, 304, 304]);
      expect(c.lastSync, session.now);
      expect(c.busy, isFalse);
      expect(c.events, hasLength(events.length));
    });

    test('but a change is, and is known from then on', () async {
      final c = await start();
      server.features = ['addressedToMe', 'feedback'];
      await c.refresh(silent: true);
      expect(c.supports('feedback'), isTrue);
      await c.refresh(silent: true);
      expect(statuses(), [304, 200, 304]);
      server.answers.clear();
      final next = await start();
      expect(statuses(), [304]);
      expect(next.supports('feedback'), isTrue);
    });

    test('an own change makes the app ask for all of it', () async {
      final c = await start();
      server.answers.clear();
      await c.respond(c.events.first.id, 'yes');
      expect(server.answers, [(null, 200)]);
    });

    test('a role reported by the session does as well', () async {
      final c = await start();
      server.answers.clear();
      session.now = session.now.add(AppController.accessCheckInterval);
      // The snapshot asked for alongside is answered before the change, the
      // session after it.
      server.override = (request) => isPath(request, '/auth/session')
          ? Future(() {
              expect(statuses(), [304]);
              server.role = 'admin';
              server.features = ['addressedToMe', 'adminOnly'];
              return jsonResponse({'user': server.user(session.uid)});
            })
          : null;
      await c.refresh(silent: true);
      expect(statuses(), [304, 200]);
      expect(server.answers.last.$1, isNull);
      expect(c.user!.role, 'admin');
      expect(c.supports('adminOnly'), isTrue);
    });

    test('another account never names it', () async {
      final c = await start(uid: 'b@example.invalid');
      expect(c.user!.id, 'b@example.invalid');
      expect(server.answers.map((a) => a.$1), everyElement(isNull));
      expect(statuses(), everyElement(200));
      await c.logout();
      server.answers.clear();
      final again = await start(uid: session.uid);
      expect(again.user!.id, session.uid);
      expect(again.events, isNotEmpty);
    });

    test('an older server without names is asked as before', () async {
      final c = await start();
      server.tagged = false;
      String? named;
      server.override = (request) {
        if (isPath(request, '/snapshot')) {
          named = request.headers['If-None-Match'];
        }
        return null;
      };
      await c.refresh(silent: true);
      expect(named, isNotNull);
      await c.refresh(silent: true);
      expect(named, isNull);
      expect(c.events, isNotEmpty);
    });

    test('data stored by an older app gets its name once', () async {
      final account = base64Url.encode(
        utf8.encode('https://theater.example.invalid\n${session.uid}'),
      );
      final state = (await session.store.read(account, 'state'))!;
      expect(state.remove('snapshotTag'), isNotNull);
      await session.store.write(account, 'state', state);
      await start();
      await start();
      expect(statuses(), [200, 304]);
    });

    test('and ends being offline', () async {
      final c = await start();
      server.override = (_) => throw http.ClientException('offline');
      await c.refresh(silent: true);
      expect(c.isOffline, isTrue);
      server.override = null;
      server.answers.clear();
      await c.refresh(silent: true);
      expect(statuses(), [304]);
      expect(c.isOffline, isFalse);
      expect(c.error, isNull);
    });
  });

  group('cache-first start', () {
    test(
      'shows stored data before Firebase answers and needs no network',
      () async {
        final session = Session(FirebaseServer());
        await session.signInOnce();
        final identity = GatedIdentity(session.uid);
        final c = session.controller(identity);
        addTearDown(c.dispose);
        await c.init();
        expect(c.initialized, isTrue);
        expect(c.hasAccess, isTrue);
        expect(c.user!.id, session.uid);
        expect(c.events, isNotEmpty);
        expect(c.error, isNull);
        expect(c.isOffline, isFalse);
        expect(session.server.requests, isEmpty);
        // A refresh started meanwhile joins the start's own sync.
        final joined = c.refresh(silent: true);
        await Future<void>.delayed(Duration.zero);
        expect(session.server.requests, isEmpty);
        identity.release();
        await joined;
        expect(session.server.requests, ['GET /auth/session', 'GET /snapshot']);
        expect(c.hasAccess, isTrue);
      },
    );

    test('a start makes exactly one GET /auth/session', () async {
      for (final cacheFirst in [true, false]) {
        final server = FirebaseServer();
        if (!cacheFirst) server.features = ['noCacheFirstStart'];
        final session = Session(server);
        await session.signInOnce();
        final identity = GatedIdentity(session.uid)..release();
        final c = session.controller(identity);
        await c.init();
        // Joins the background sync; without cache-first `init` waited.
        if (cacheFirst) await c.refresh(silent: true);
        expect(server.count('GET', '/auth/session'), 1, reason: '$cacheFirst');
        expect(server.count('GET', '/snapshot'), 1, reason: '$cacheFirst');
        c.dispose();
      }
    });

    test('the server can switch it off', () async {
      final server = FirebaseServer()..features = ['noCacheFirstStart'];
      final session = Session(server);
      await session.signInOnce();
      final identity = GatedIdentity(session.uid);
      final c = session.controller(identity);
      addTearDown(c.dispose);
      var done = false;
      final start = c.init().then((_) => done = true);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(done, isFalse);
      expect(c.initialized, isFalse);
      identity.release();
      await start;
      expect(c.hasAccess, isTrue);
      expect(server.count('GET', '/auth/session'), 1);
    });

    test('another Firebase account drops the shown data', () async {
      final session = Session(FirebaseServer());
      await session.signInOnce();
      session.server.status = 'pending';
      final identity = GatedIdentity('b@example.invalid');
      final c = session.controller(identity);
      addTearDown(c.dispose);
      await c.init();
      expect(c.user!.id, session.uid);
      final epoch = c.sessionEpoch;
      identity.release();
      await c.refresh();
      await pumpEventQueue();
      expect(c.sessionEpoch, greaterThan(epoch));
      expect(c.user!.id, 'b@example.invalid');
      expect(c.hasAccess, isFalse);
      expect(c.events, isEmpty);
      expect(c.preferences, isEmpty);
      expect(session.credentials.value!['token'], 'firebase:b@example.invalid');
      expect(session.server.requests, ['GET /auth/session']);
    });

    test('a Firebase sign-out drops the shown data and credentials', () async {
      final session = Session(FirebaseServer());
      await session.signInOnce();
      final identity = GatedIdentity(null);
      final c = session.controller(identity);
      addTearDown(c.dispose);
      await c.init();
      expect(c.hasAccess, isTrue);
      identity.release();
      await c.refresh();
      await pumpEventQueue();
      expect(c.user, isNull);
      expect(c.events, isEmpty);
      expect(session.credentials.value, isNull);
      expect(session.server.requests, isEmpty);
      // Logging in to the same account later continues with its own data.
      final again = session.controller(FakeIdentity());
      addTearDown(again.dispose);
      await again.init();
      await again.login(
        email: session.uid,
        password: 'Long password!2026',
        baseUrl: 'https://theater.example.invalid',
      );
      expect(again.hasAccess, isTrue);
    });

    test('a request made before Firebase answers waits for it', () async {
      final session = Session(FirebaseServer());
      await session.signInOnce();
      final identity = GatedIdentity(session.uid);
      final c = session.controller(identity);
      addTearDown(c.dispose);
      await c.init();
      final answer = c.respond(c.events.first.id, 'yes');
      await Future<void>.delayed(Duration.zero);
      expect(session.server.requests, isEmpty);
      identity.release();
      expect(await answer, ActionOutcome.synced);
      expect(session.server.count('POST', '/actions'), 1);
      expect(session.server.count('GET', '/auth/session'), 1);
    });

    group('the snapshot is asked for alongside the session', () {
      const secret = 'Nur mit Zugang sichtbar';

      /// Stored data of an earlier session, a new start, and a server whose
      /// answers the test hands out: [access] and the first [snapshot], which
      /// carries an event named [secret].
      late Session session;
      late AppController c;
      late Completer<http.Response> access, snapshot;
      late int snapshots;
      JsonMap secretSnapshot(String uid) {
        final data = session.server.snapshot(uid);
        return {
          ...data,
          'events': [
            {...jsonMap(jsonList(data['events']).first), 'title': secret},
          ],
        };
      }

      Future<JsonMap?> stored(String uid) => session.store.read(
        base64Url.encode(utf8.encode('https://theater.example.invalid\n$uid')),
        'state',
      );
      bool shown() => c.events.any((e) => e.title == secret);

      setUp(() async {
        session = Session(FirebaseServer());
        await session.signInOnce();
        access = Completer();
        snapshot = Completer();
        snapshots = 0;
        session.server.override = (request) =>
            isPath(request, '/auth/session') && !access.isCompleted
            ? access.future
            : isPath(request, '/snapshot') && ++snapshots == 1
            ? snapshot.future
            : null;
        final identity = GatedIdentity(session.uid)..release();
        c = session.controller(identity);
        await c.init();
        await pumpEventQueue();
      });

      http.Response approved() =>
          jsonResponse({'user': session.server.user(session.uid)});

      test('and used once the access is confirmed', () async {
        addTearDown(c.dispose);
        expect(session.server.requests, ['GET /auth/session', 'GET /snapshot']);
        snapshot.complete(jsonResponse(secretSnapshot(session.uid)));
        await pumpEventQueue();
        expect(shown(), isFalse, reason: 'the access is still open');
        expect(c.firstSyncPending.value, isTrue);
        access.complete(approved());
        await pumpEventQueue();
        expect(shown(), isTrue);
        expect(c.firstSyncPending.value, isFalse);
        expect(session.server.requests, hasLength(2));
      });

      for (final status in ['suspended', 'pending']) {
        test('and dropped for an account that is $status by now', () async {
          addTearDown(c.dispose);
          snapshot.complete(jsonResponse(secretSnapshot(session.uid)));
          await pumpEventQueue();
          session.server.status = status;
          access.complete(approved());
          await pumpEventQueue();
          expect(c.hasAccess, isFalse);
          expect(c.user!.status, status);
          expect(c.events, isEmpty);
          expect(c.firstSyncPending.value, isFalse);
          expect(await stored(session.uid), isNull);
        });
      }

      test('and dropped when the session has ended', () async {
        addTearDown(c.dispose);
        snapshot.complete(jsonResponse(secretSnapshot(session.uid)));
        access.complete(jsonResponse({'error': 'expired'}, 401));
        await pumpEventQueue();
        expect(c.user, isNull);
        expect(c.events, isEmpty);
        expect(session.credentials.value, isNull);
        expect(jsonEncode(await stored(session.uid)), isNot(contains(secret)));
      });

      test('and dropped after a logout, also when it comes late', () async {
        addTearDown(c.dispose);
        final logout = c.logout();
        access.complete(approved());
        await logout;
        snapshot.complete(jsonResponse(secretSnapshot(session.uid)));
        await pumpEventQueue();
        expect(c.user, isNull);
        expect(c.events, isEmpty);
        expect(await stored(session.uid), isNull);
      });

      test('and never reaches another account of this device', () async {
        addTearDown(c.dispose);
        await c.logout();
        const other = 'b@example.invalid';
        access.complete(approved());
        await c.login(
          email: other,
          password: 'Long password!2026',
          baseUrl: 'https://theater.example.invalid',
        );
        snapshot.complete(jsonResponse(secretSnapshot(session.uid)));
        await pumpEventQueue();
        expect(c.user!.id, other);
        expect(c.events, isNotEmpty);
        expect(shown(), isFalse);
        expect(await stored(session.uid), isNull);
        expect(jsonEncode(await stored(other)), isNot(contains(secret)));
      });

      test('and not used while the access cannot be checked', () async {
        addTearDown(c.dispose);
        snapshot.complete(jsonResponse(secretSnapshot(session.uid)));
        access.completeError(http.ClientException('offline'));
        await pumpEventQueue();
        expect(c.isOffline, isTrue);
        expect(c.events, isNotEmpty, reason: 'the stored data stays');
        expect(shown(), isFalse);
      });

      test('and may fail on its own', () async {
        addTearDown(c.dispose);
        snapshot.completeError(http.ClientException('offline'));
        await pumpEventQueue();
        access.complete(approved());
        await pumpEventQueue();
        expect(c.hasAccess, isTrue);
        expect(c.isOffline, isTrue);
        expect(c.events, isNotEmpty);
        expect(c.firstSyncPending.value, isFalse);
      });

      test('and asked again after a change sent meanwhile', () async {
        addTearDown(c.dispose);
        final answer = c.respond(c.events.first.id, 'yes');
        await pumpEventQueue();
        expect(session.server.count('POST', '/actions'), 1);
        snapshot.complete(jsonResponse(secretSnapshot(session.uid)));
        access.complete(approved());
        expect(await answer, ActionOutcome.synced);
        await pumpEventQueue();
        expect(shown(), isFalse, reason: 'it lacks the change');
        expect(session.server.count('GET', '/snapshot'), 2);
      });

      test('and asked again after an online change meanwhile', () async {
        addTearDown(c.dispose);
        await c.performActionOnline({'action': 'account.save'});
        snapshot.complete(jsonResponse(secretSnapshot(session.uid)));
        access.complete(approved());
        await pumpEventQueue();
        expect(shown(), isFalse);
        expect(session.server.count('GET', '/snapshot'), 2);
      });

      test('and asked again when the session reports other rights', () async {
        addTearDown(c.dispose);
        session.server.role = 'admin';
        snapshot.complete(jsonResponse(secretSnapshot(session.uid)));
        session.server.role = 'member';
        access.complete(approved());
        await pumpEventQueue();
        expect(shown(), isFalse, reason: 'it was made for an admin');
        expect(c.user!.role, 'member');
        expect(session.server.count('GET', '/snapshot'), 2);
        expect(jsonEncode(await stored(session.uid)), isNot(contains(secret)));
      });

      test('but not before queued changes are sent', () async {
        session.server.override = (_) =>
            Future.error(http.ClientException('offline'));
        await c.respond(c.events.first.id, 'yes');
        expect(c.pendingCount, 1);
        c.dispose();
        session.server
          ..override = null
          ..requests.clear();
        final next = session.controller(GatedIdentity(session.uid)..release());
        addTearDown(next.dispose);
        await next.init();
        await pumpEventQueue();
        expect(next.pendingCount, 0);
        expect(session.server.requests, [
          'GET /auth/session',
          'POST /actions',
          'GET /snapshot',
        ]);
      });
    });

    test('a due access check also asks for the snapshot at once', () async {
      final session = Session(FirebaseServer());
      await session.signInOnce();
      final c = session.controller(GatedIdentity(session.uid)..release());
      addTearDown(c.dispose);
      await c.init();
      await c.refresh(silent: true);
      session.now = session.now.add(AppController.accessCheckInterval);
      final access = Completer<http.Response>();
      session.server
        ..requests.clear()
        ..override = (request) =>
            isPath(request, '/auth/session') ? access.future : null;
      final refresh = c.refresh(silent: true);
      await pumpEventQueue();
      expect(session.server.requests, ['GET /auth/session', 'GET /snapshot']);
      session.server.status = 'suspended';
      access.complete(jsonResponse({'user': session.server.user(session.uid)}));
      await refresh;
      expect(c.hasAccess, isFalse);
      expect(c.events, isEmpty);
    });

    test('a logout before Firebase answers stays logged out', () async {
      final session = Session(FirebaseServer());
      await session.signInOnce();
      final identity = GatedIdentity(session.uid);
      final c = session.controller(identity);
      addTearDown(c.dispose);
      await c.init();
      final logout = c.logout();
      await Future<void>.delayed(Duration.zero);
      expect(c.user, isNull);
      expect(identity.signOuts, 0);
      identity.release();
      await logout;
      await pumpEventQueue();
      expect(identity.signOuts, 1);
      expect(c.user, isNull);
      expect(c.events, isEmpty);
      expect(session.credentials.value, isNull);
      expect(session.server.count('GET', '/auth/session'), 0);
      expect(session.server.count('GET', '/snapshot'), 0);
    });

    test('a first login on the device starts like before', () async {
      final server = FirebaseServer();
      final session = Session(server);
      final identity = GatedIdentity(null);
      final c = session.controller(identity);
      addTearDown(c.dispose);
      var done = false;
      final start = c.init().then((_) => done = true);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(done, isFalse);
      identity.release();
      await start;
      expect(c.user, isNull);
      expect(c.needsBotCheck, isTrue);
      await c.login(
        email: session.uid,
        password: 'Long password!2026',
        baseUrl: 'https://theater.example.invalid',
      );
      expect(c.hasAccess, isTrue);
      expect(c.events, isNotEmpty);
      expect(server.count('GET', '/auth/session'), 1);
      expect(server.count('GET', '/snapshot'), 1);
    });

    test('a waiting account is not shown from the cache', () async {
      final session = Session(FirebaseServer()..status = 'pending');
      await session.signInOnce();
      final identity = GatedIdentity(session.uid);
      final c = session.controller(identity);
      addTearDown(c.dispose);
      var done = false;
      final start = c.init().then((_) => done = true);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(done, isFalse);
      identity.release();
      await start;
      expect(c.user!.status, 'pending');
    });

    test('offline keeps the stored data and reports it', () async {
      final session = Session(FirebaseServer());
      await session.signInOnce();
      session.server.override = (_) =>
          Future<http.Response>.error(http.ClientException('offline'));
      final identity = GatedIdentity(session.uid)..release();
      final c = session.controller(identity);
      addTearDown(c.dispose);
      await c.init();
      await c.refresh(silent: true);
      expect(c.hasAccess, isTrue);
      expect(c.events, isNotEmpty);
      expect(c.isOffline, isTrue);
      expect(c.error, isNotNull);
    });

    test('an expired Firebase session signs out', () async {
      final session = Session(FirebaseServer());
      await session.signInOnce();
      session.server.override = (request) => isPath(request, '/auth/session')
          ? Future.value(jsonResponse({'error': 'expired'}, 401))
          : null;
      final identity = GatedIdentity(session.uid)..release();
      final c = session.controller(identity);
      addTearDown(c.dispose);
      await c.init();
      await c.refresh(silent: true);
      await pumpEventQueue();
      expect(c.user, isNull);
      expect(c.events, isEmpty);
      expect(session.credentials.value, isNull);
    });

    for (final code in [
      'user-disabled',
      'user-not-found',
      'user-token-expired',
      'invalid-user-token',
    ]) {
      test('a Firebase account ended by $code signs out', () async {
        final session = Session(FirebaseServer());
        await session.signInOnce();
        final identity = GatedIdentity(session.uid)
          ..tokenError = FirebaseAuthException(code: code);
        final c = session.controller(identity);
        addTearDown(c.dispose);
        await c.init();
        expect(c.hasAccess, isTrue);
        identity.release();
        await c.refresh(silent: true);
        await pumpEventQueue();
        expect(c.user, isNull);
        expect(c.hasAccess, isFalse);
        expect(c.events, isEmpty);
        expect(session.credentials.value, isNull);
        expect(session.server.requests, isEmpty);
        if (code == 'user-disabled') {
          expect(c.error, 'Dieses Konto wurde gesperrt.');
        }
      });
    }

    test(
      'a Firebase account ended while opening a script keeps its message',
      () async {
        final session = Session(FirebaseServer());
        await session.signInOnce();
        final identity = GatedIdentity(session.uid)..release();
        final c = session.controller(identity);
        addTearDown(c.dispose);
        await c.init();
        await c.refresh(silent: true);
        identity.tokenError = FirebaseAuthException(code: 'user-disabled');
        await c.loadScript(DemoData.mainProductionId);
        expect(c.user, isNull);
        expect(c.error, 'Dieses Konto wurde gesperrt.');
      },
    );

    test('a Firebase sign-in without network stays offline', () async {
      final session = Session(FirebaseServer());
      await session.signInOnce();
      final identity = GatedIdentity(session.uid)
        ..tokenError = FirebaseAuthException(code: 'network-request-failed');
      final c = session.controller(identity);
      addTearDown(c.dispose);
      await c.init();
      identity.release();
      await c.refresh(silent: true);
      expect(c.hasAccess, isTrue);
      expect(c.events, isNotEmpty);
      expect(c.isOffline, isTrue);
      expect(c.error, 'Keine Verbindung zum Anmeldedienst.');
      expect(session.credentials.value, isNotNull);
    });

    test('another error with the sign-in gone signs out', () async {
      final session = Session(FirebaseServer());
      await session.signInOnce();
      final identity = GatedIdentity(session.uid)
        ..tokenError = StateError('signed out meanwhile')
        ..signOutOnTokenError = true;
      final c = session.controller(identity);
      addTearDown(c.dispose);
      await c.init();
      identity.release();
      await c.refresh(silent: true);
      await pumpEventQueue();
      expect(c.user, isNull);
      expect(c.events, isEmpty);
      expect(session.credentials.value, isNull);
    });

    test('a role from a snapshot shows at the next start', () async {
      final session = Session(FirebaseServer());
      await session.signInOnce();
      final first = session.controller(GatedIdentity(session.uid)..release());
      await first.init();
      await first.refresh(silent: true);
      // Promoted between two access checks: only the snapshot says so.
      session.server.role = 'admin';
      await first.refresh(silent: true);
      expect(first.user!.role, 'admin');
      expect(session.server.count('GET', '/auth/session'), 1);
      expect(jsonMap(session.credentials.value!['user'])['role'], 'admin');
      first.dispose();
      final identity = GatedIdentity(session.uid);
      final c = session.controller(identity);
      addTearDown(c.dispose);
      await c.init();
      expect(c.user!.role, 'admin');
      final epoch = c.sessionEpoch;
      var notified = 0;
      c.addListener(() => notified++);
      identity.release();
      await c.refresh(silent: true);
      // The start's access check confirms it without a change.
      expect(c.sessionEpoch, epoch);
      expect(c.user!.role, 'admin');
      expect(notified, 0);
    });
  });

  group('access check', () {
    test('a snapshot without access asks the session at once', () async {
      final session = Session(FirebaseServer());
      await session.signInOnce();
      final c = session.controller(GatedIdentity(session.uid)..release());
      addTearDown(c.dispose);
      await c.init();
      await c.refresh(silent: true);
      await c.setPreference('private-note', 'Privat');
      session.server.status = 'suspended';
      final epoch = c.sessionEpoch;
      await c.refresh(silent: true);
      expect(session.server.count('GET', '/auth/session'), 2);
      expect(c.sessionEpoch, greaterThan(epoch));
      expect(c.hasAccess, isFalse);
      expect(c.user!.status, 'suspended');
      expect(c.events, isEmpty);
      expect(c.preferences, isEmpty);
    });

    test(
      'a snapshot without access but approved session keeps the error',
      () async {
        final session = Session(FirebaseServer());
        await session.signInOnce();
        final c = session.controller(GatedIdentity(session.uid)..release());
        addTearDown(c.dispose);
        await c.init();
        await c.refresh(silent: true);
        session.server.override = (request) => isPath(request, '/snapshot')
            ? Future.value(
                jsonResponse({'error': 'Gesperrt', 'code': 'access'}, 403),
              )
            : null;
        await c.refresh(silent: true);
        expect(session.server.count('GET', '/auth/session'), 2);
        expect(c.hasAccess, isTrue);
        expect(c.error, 'Gesperrt');
        expect(c.isOffline, isFalse);
      },
    );
  });

  group('device registration', () {
    test('restoring push sends an unchanged token once a day', () async {
      final session = Session(FirebaseServer());
      await session.signInOnce();
      final c = session.controller(GatedIdentity(session.uid)..release());
      await c.init();
      await c.refresh(silent: true);
      int posts() => session.server.count('POST', '/devices');
      await Future.wait([
        c.registerDevice('token-1', 'web', ifStale: true),
        c.registerDevice('token-1', 'web', ifStale: true),
      ]);
      expect(posts(), 1);
      await c.registerDevice('token-1', 'web', ifStale: true);
      expect(posts(), 1);
      c.dispose();
      // Also after a restart.
      final next = session.controller(GatedIdentity(session.uid)..release());
      addTearDown(next.dispose);
      await next.init();
      await next.refresh(silent: true);
      var notified = 0;
      next.addListener(() => notified++);
      await next.registerDevice('token-1', 'web', ifStale: true);
      expect(posts(), 1);
      expect(notified, 0);
      // A new token, a day later or an explicit enable send it again.
      await next.registerDevice('token-2', 'web', ifStale: true);
      expect(posts(), 2);
      session.now = session.now.add(AppController.deviceRegistrationInterval);
      await next.registerDevice('token-2', 'web', ifStale: true);
      expect(posts(), 3);
      await next.registerDevice('token-2', 'web');
      expect(posts(), 4);
    });

    test('a new sign-in sends an unchanged token again', () async {
      // Two expired sessions on one phone: the server's row of the token may
      // belong to the other account by now.
      final session = Session(FirebaseServer());
      await session.signInOnce();
      final identity = GatedIdentity(session.uid)..release();
      final c = session.controller(identity);
      await c.init();
      await c.refresh(silent: true);
      int posts() => session.server.count('POST', '/devices');
      await c.registerDevice('token-1', 'web', ifStale: true);
      expect(posts(), 1);
      session.server.override = (request) => isPath(request, '/snapshot')
          ? Future.value(jsonResponse({'error': 'abgelaufen'}, 401))
          : null;
      await c.refresh(silent: true);
      expect(c.user, isNull);
      session.server.override = null;

      await c.login(
        email: session.uid,
        password: 'Long password!2026',
        baseUrl: 'https://theater.example.invalid',
      );
      expect(c.hasAccess, isTrue);
      c.dispose();
      // Also when the app ends before the restore gets to run.
      final restarted = session.controller(
        GatedIdentity(session.uid)..release(),
      );
      addTearDown(restarted.dispose);
      await restarted.init();
      await restarted.refresh(silent: true);
      await restarted.registerDevice('token-1', 'web', ifStale: true);
      expect(posts(), 2);
      await restarted.registerDevice('token-1', 'web', ifStale: true);
      expect(posts(), 2);
    });
  });

  group('first sync of a cache-first start', () {
    Future<http.Response> holdSnapshot(
      Session session,
      Completer<void> gate,
    ) async {
      await gate.future;
      return jsonResponse(session.server.snapshot(session.uid));
    }

    test('stays pending until the snapshot is there', () async {
      final session = Session(FirebaseServer());
      await session.signInOnce();
      final snapshot = Completer<void>();
      session.server.override = (request) =>
          isPath(request, '/snapshot') ? holdSnapshot(session, snapshot) : null;
      final identity = GatedIdentity(session.uid);
      final c = session.controller(identity);
      addTearDown(c.dispose);
      await c.init();
      expect(c.firstSyncPending.value, isTrue);
      var redraws = 0;
      c.addListener(() => redraws++);
      identity.release();
      await pumpEventQueue();
      // The access check is done, the data is not.
      expect(session.server.count('GET', '/auth/session'), 1);
      expect(c.firstSyncPending.value, isTrue);
      snapshot.complete();
      await pumpEventQueue();
      expect(c.firstSyncPending.value, isFalse);
      // An unchanged start redraws nothing.
      expect(redraws, 0);
    });

    test('ends with a failed sync and with the session', () async {
      final session = Session(FirebaseServer());
      await session.signInOnce();
      session.server.override = (request) => isPath(request, '/snapshot')
          ? Future<http.Response>.error(http.ClientException('offline'))
          : null;
      final identity = GatedIdentity(session.uid);
      final failed = session.controller(identity);
      addTearDown(failed.dispose);
      await failed.init();
      identity.release();
      await pumpEventQueue();
      expect(failed.firstSyncPending.value, isFalse);
      expect(failed.isOffline, isTrue);

      session.server.override = null;
      final other = GatedIdentity(null);
      final gone = session.controller(other);
      addTearDown(gone.dispose);
      await gone.init();
      expect(gone.firstSyncPending.value, isTrue);
      other.release();
      await pumpEventQueue();
      expect(gone.user, isNull);
      expect(gone.firstSyncPending.value, isFalse);
    });

    for (final (name, page, empty)
        in <(String, Widget Function(AppController), String)>[
          (
            'event',
            (c) => EventDetailScreen(controller: c, eventId: 'new'),
            'Termin nicht verfügbar',
          ),
          (
            'poll',
            (c) => PollDetailScreen(controller: c, pollId: 'new'),
            'Abstimmung nicht verfügbar',
          ),
          (
            'slot pool',
            (c) => SlotPoolScreen(controller: c, poolId: 'new'),
            'Terminfinder nicht verfügbar',
          ),
        ]) {
      testWidgets('a $name target waits instead of calling it removed', (
        tester,
      ) async {
        late final Session session;
        late final GatedIdentity identity;
        late final AppController c;
        await tester.runAsync(() async {
          session = Session(FirebaseServer());
          await session.signInOnce();
          identity = GatedIdentity(session.uid);
          c = session.controller(identity);
          await c.init();
        });
        await tester.pumpWidget(MaterialApp(home: page(c)));
        expect(find.byType(LoadingRows), findsOneWidget);
        expect(find.text(empty), findsNothing);
        await tester.runAsync(() async {
          identity.release();
          await pumpEventQueue();
        });
        await tester.pump();
        expect(c.firstSyncPending.value, isFalse);
        expect(find.byType(LoadingRows), findsNothing);
        expect(find.text(empty), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        c.dispose();
      });
    }

    testWidgets('a check-in reminder for a new event opens after the sync', (
      tester,
    ) async {
      final server = FirebaseServer()..role = 'admin';
      final session = Session(server);
      final identity = GatedIdentity(session.uid);
      late final AppController c;
      await tester.runAsync(() async {
        await session.signInOnce();
        c = session.controller(identity);
        await c.init();
      });
      // The stored data lacks the event, the first sync brings it.
      server.override = (request) {
        if (!isPath(request, '/snapshot')) return null;
        final snapshot = server.snapshot(session.uid);
        final events = snapshot['events'] as List;
        return Future.value(
          jsonResponse({
            ...snapshot,
            'events': [
              ...events,
              {...(events.first as Map), 'id': 'new'},
            ],
          }),
        );
      };
      final navigator = GlobalKey<NavigatorState>();
      final messenger = GlobalKey<ScaffoldMessengerState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          scaffoldMessengerKey: messenger,
          home: const SizedBox(),
        ),
      );
      final router = DeepLinkRouter(
        controller: c,
        navigator: navigator,
        messenger: messenger,
        isMounted: () => true,
      );
      router.handle(AppTarget('events', 'new', intent: 'checkin'));
      expect(router.hasPending, isTrue);
      await tester.pump();
      expect(find.byType(EventDetailScreen), findsNothing);

      await tester.runAsync(() async {
        identity.release();
        await pumpEventQueue();
      });
      expect(c.firstSyncPending.value, isFalse);
      expect(router.hasPending, isFalse);
      await tester.pump();
      await tester.runAsync(pumpEventQueue);
      await tester.pump();
      expect(find.byType(AttendanceEditorScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });
  });

  group('push restore', () {
    test('calls for one session share a run', () async {
      final c = AppController(
        localStore: MemoryLocalStore(),
        credentialStore: MemoryCredentialStore(),
      );
      addTearDown(c.dispose);
      await c.init();
      final devices = RecordingDevices(c);
      final first = devices.restorePush();
      final second = devices.restorePush();
      expect(devices.runs, [c.sessionEpoch]);
      devices.release();
      await Future.wait([first, second]);
      // A finished run does not hold back the next one.
      final third = devices.restorePush();
      expect(devices.runs, hasLength(2));
      devices.release();
      await third;
    });

    test('a new session starts its own run', () async {
      final c = AppController(
        localStore: MemoryLocalStore(),
        credentialStore: MemoryCredentialStore(),
      );
      addTearDown(c.dispose);
      await c.init();
      final devices = RecordingDevices(c);
      final old = devices.restorePush();
      final epoch = c.sessionEpoch;
      await c.startDemo();
      expect(c.sessionEpoch, greaterThan(epoch));
      final next = devices.restorePush();
      expect(devices.runs, [epoch, c.sessionEpoch]);
      // Calls for the new session join its run, not the old one.
      final joined = devices.restorePush();
      expect(devices.runs, hasLength(2));
      devices.release();
      await Future.wait([old, next, joined]);
    });
  });

  group('app start', () {
    testWidgets('the shell shows before Firebase answers and keeps the tab', (
      tester,
    ) async {
      final session = Session(FirebaseServer());
      await tester.runAsync(session.signInOnce);
      final identity = GatedIdentity(session.uid);
      final c = session.controller(identity);
      addTearDown(c.dispose);
      await tester.pumpWidget(
        TheaterApp(controller: c, enableDeviceServices: false),
      );
      await tester.pump();
      await tester.pump();
      expect(find.byType(AppShell), findsOneWidget);
      expect(session.server.requests, isEmpty);
      final shell = tester.element(find.byType(AppShell));
      selectSection(shell, AppSection.schedule);
      await tester.pump();
      identity.release();
      await tester.runAsync(() => c.refresh(silent: true));
      await tester.pumpAndSettle();
      expect(session.server.count('GET', '/auth/session'), 1);
      expect(
        shell
            .getInheritedWidgetOfExactType<AppNavigationScope>()!
            .notifier!
            .value,
        AppSection.schedule.index,
      );
      expect(find.byType(AppShell), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a Firebase sign-out falls back to the welcome screen', (
      tester,
    ) async {
      final session = Session(FirebaseServer());
      await tester.runAsync(session.signInOnce);
      final identity = GatedIdentity(null);
      final c = session.controller(identity);
      addTearDown(c.dispose);
      await tester.pumpWidget(
        TheaterApp(controller: c, enableDeviceServices: false),
      );
      await tester.pump();
      await tester.pump();
      expect(find.byType(AppShell), findsOneWidget);
      identity.release();
      await tester.runAsync(() => c.refresh());
      await tester.pumpAndSettle();
      expect(find.byType(AppShell), findsNothing);
      expect(find.byType(FirebaseWelcomeScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('another Firebase account replaces the shown one', (
      tester,
    ) async {
      final session = Session(FirebaseServer());
      await tester.runAsync(session.signInOnce);
      session.server.status = 'pending';
      final identity = GatedIdentity('b@example.invalid');
      final c = session.controller(identity);
      addTearDown(c.dispose);
      await tester.pumpWidget(
        TheaterApp(controller: c, enableDeviceServices: false),
      );
      await tester.pump();
      await tester.pump();
      expect(find.byType(AppShell), findsOneWidget);
      expect(c.user!.id, session.uid);
      identity.release();
      await tester.runAsync(() async {
        await c.refresh();
        await pumpEventQueue();
      });
      await tester.pumpAndSettle();
      expect(c.user!.id, 'b@example.invalid');
      expect(find.byType(AppShell), findsNothing);
      expect(find.byType(ApprovalPendingScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}

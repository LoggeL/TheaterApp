import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/api_client.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/games/data/stage_calendar_api.dart';
import 'package:theater_app/features/games/data/wardrobe_api.dart';

import 'app_controller_test.dart' show TestServer, jsonResponse, signIn;

const _features = [
  'stageRunner',
  'runnerUnlocks',
  'runnerDupes',
  'runnerMissions',
  'runnerRoleFigures',
  'runnerCalendar',
];

String _path(http.Request request) =>
    request.url.path.replaceFirst(RegExp(r'/$'), '');

JsonMap _calendarJson({
  Object? serverNow = '2026-12-03T10:00:00.000Z',
  bool todayCollected = false,
  String title = 'Adventskalender',
}) => {
  'year': 2026,
  'month': 12,
  'title': title,
  'eyebrow': 'Dezember 2026',
  'subtitle': 'Jeden Tag ein Türchen',
  'heading': 'Dezember 2026',
  'firstDate': '2026-12-01',
  'lastDate': '2026-12-24',
  'generalDate': '2026-12-25',
  'todayDate': '2026-12-03',
  'todayDay': 3,
  'serverNow': ?serverNow,
  'active': true,
  'ended': false,
  'visibleInMenu': true,
  'totalDays': 2,
  'openedCount': 2,
  'collectedCount': todayCollected ? 2 : 1,
  'missedCount': 0,
  'todayStatus': todayCollected ? 'today_collected' : 'today_earnable',
  'doors': [
    {
      'day': 1,
      'date': '2026-12-01',
      'dateLabel': '1. Dezember',
      'label': 'Türchen 1',
      'status': 'collected',
      'collected': true,
      'statusLabel': 'Gesammelt',
      'detailTitle': 'Yunus',
      'detailBody': 'Gesammelt.',
      'canOpenFigure': true,
      'itemId': 'character.day1',
      'itemName': 'Yunus',
    },
    if (todayCollected)
      {
        'day': 3,
        'date': '2026-12-03',
        'dateLabel': '3. Dezember',
        'label': 'Türchen 3',
        'status': 'today_collected',
        'isToday': true,
        'collected': true,
        'statusLabel': 'Heute gesammelt',
        'detailTitle': 'Sophie',
        'detailBody': 'Heute gesammelt.',
        'canOpenFigure': true,
        'itemId': 'character.day3',
        'itemName': 'Sophie',
      }
    else
      {
        'day': 3,
        'date': '2026-12-03',
        'dateLabel': '3. Dezember',
        'label': 'Türchen 3',
        'status': 'today_earnable',
        'isToday': true,
        'collected': false,
        'statusLabel': 'Heute freischaltbar',
        'detailTitle': 'Türchen 3',
        'detailBody': 'Heute freischaltbar.',
        'canOpenMissions': true,
      },
  ],
};

JsonMap _wardrobeJson({
  JsonMap? calendar,
  List<String> owned = const ['c0', 'b0', 'o0', 'f0', 'character.day1'],
  JsonMap? nextDrop,
  Object? now,
  Object? serverNow,
  int gageBalance = 100,
}) => {
  'roleFigures': true,
  'progress': {
    'meters': 500,
    'earned': 0,
    'opened': 0,
    'crates': 0,
    'previousAt': 0,
    'nextAt': 3000,
    'poolSize': 2,
    'complete': false,
    'dupes': true,
    'missionCrates': 0,
    'unit': 'points',
  },
  'gage': {'balance': gageBalance, 'earned': gageBalance},
  'catalog': {
    'kinds': ['character', 'backdrop', 'obstacles', 'fx'],
    'rarities': [
      {'id': 'hellblau', 'name': 'Hellblau', 'color': '#5E98D9', 'weight': 55},
      {'id': 'pink', 'name': 'Pink', 'color': '#D32CE6', 'weight': 12},
      {'id': 'gold', 'name': 'Gold', 'color': '#E4AE39', 'weight': 2},
    ],
    'departments': [],
    'items': [
      {
        'id': 'c0',
        'kind': 'character',
        'name': 'Engel Logge',
        'rarity': 'hellblau',
        'default': true,
      },
      {
        'id': 'b0',
        'kind': 'backdrop',
        'name': 'Bühne',
        'rarity': 'hellblau',
        'default': true,
      },
      {
        'id': 'o0',
        'kind': 'obstacles',
        'name': 'Lager',
        'rarity': 'hellblau',
        'default': true,
      },
      {
        'id': 'f0',
        'kind': 'fx',
        'name': 'Ohne',
        'rarity': 'hellblau',
        'default': true,
      },
      {
        'id': 'character.day1',
        'kind': 'character',
        'name': 'Yunus',
        'rarity': 'pink',
      },
      {
        'id': 'character.day3',
        'kind': 'character',
        'name': 'Sophie',
        'rarity': 'gold',
      },
    ],
  },
  'owned': owned,
  'selected': {
    'character': 'c0',
    'backdrop': 'b0',
    'obstacles': 'o0',
    'fx': 'f0',
  },
  'stats': {'rounds': 3, 'best': 300, 'meters': 200},
  'stageCalendar': ?calendar,
  'nextDrop': ?nextDrop,
  'now': ?now,
  'serverNow': ?serverNow,
};

JsonMap _crateOpeningJson(JsonMap wardrobe) => {
  'item': {
    'id': 'character.day3',
    'kind': 'character',
    'name': 'Sophie',
    'rarity': 'gold',
  },
  'reel': ['character.day1', 'character.day3'],
  'winnerIndex': 1,
  'outcome': {'type': 'new'},
  'wardrobe': wardrobe,
};

class _EpochStubController extends AppController {
  _EpochStubController({this.onRemote})
    : super(
        localStore: MemoryLocalStore(),
        credentialStore: MemoryCredentialStore(),
      );

  final Future<JsonMap> Function(String path, String method, JsonMap? body)?
  onRemote;

  int _stubEpoch = 1;
  int activeListeners = 0;

  @override
  int get sessionEpoch => _stubEpoch;

  @override
  bool get isDemo => false;

  @override
  bool supports(String feature) => _features.contains(feature);

  void bumpEpoch({bool notify = true}) {
    _stubEpoch++;
    if (notify) notifyListeners();
  }

  @override
  void addListener(VoidCallback listener) {
    activeListeners++;
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    if (activeListeners > 0) activeListeners--;
    super.removeListener(listener);
  }

  @override
  Future<JsonMap> remote(
    String path, {
    String method = 'GET',
    JsonMap? body,
    String? idempotencyKey,
  }) {
    final handler = onRemote;
    if (handler == null) {
      throw StateError('No remote handler configured for $method $path');
    }
    return handler(path, method, body);
  }
}

Future<({TestServer server, AppController controller})> _createSignedIn({
  Future<http.Response>? Function(http.Request)? handle,
  List<String> features = _features,
}) async {
  final server = TestServer();
  server.data['capabilities'] = {'features': features};
  server.override = handle;
  final controller = server.controller();
  addTearDown(controller.dispose);
  await signIn(controller);
  return (server: server, controller: controller);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Session isolation across account switches (sessionEpoch)', () {
    test(
      'logout and login as another account clear calendar & wardrobe caches, retire old listeners, and reset serverNow tracking',
      () async {
        late TestServer server;
        final ctx = await _createSignedIn(
          handle: (request) {
            final path = _path(request);
            if (path.endsWith('/wardrobe')) {
              if (server.userId == 'member-a') {
                return Future.value(
                  jsonResponse(
                    _wardrobeJson(
                      owned: const [
                        'c0',
                        'b0',
                        'o0',
                        'f0',
                        'character.day1',
                        'character.day3',
                      ],
                      gageBalance: 900,
                      calendar: _calendarJson(
                        serverNow: '2026-12-03T12:00:00.000Z',
                        todayCollected: true,
                        title: 'Konto A',
                      ),
                    ),
                  ),
                );
              }
              // Account B intentionally carries an earlier serverNow than
              // Account A to prove timestamp tracking resets on epoch change.
              return Future.value(
                jsonResponse(
                  _wardrobeJson(
                    owned: const ['c0', 'b0', 'o0', 'f0'],
                    gageBalance: 25,
                    calendar: _calendarJson(
                      serverNow: '2026-12-01T08:00:00.000Z',
                      todayCollected: false,
                      title: 'Konto B',
                    ),
                  ),
                ),
              );
            }
            return null;
          },
        );
        server = ctx.server;
        final controller = ctx.controller;

        final oldCalendarNotifier = stageCalendarNotifier(controller);
        final oldWardrobeNotifier = wardrobeNotifier(controller);
        final oldCalendarEvents = <String?>[];
        final oldWardrobeEvents = <int?>[];
        void oldCalendarListener() =>
            oldCalendarEvents.add(oldCalendarNotifier.value?.title);
        void oldWardrobeListener() =>
            oldWardrobeEvents.add(oldWardrobeNotifier.value?.gage);
        oldCalendarNotifier.addListener(oldCalendarListener);
        oldWardrobeNotifier.addListener(oldWardrobeListener);

        final wardrobeA = await loadWardrobe(controller);
        expect(wardrobeA.gage, 900);
        expect(oldWardrobeNotifier.value, same(wardrobeA));
        expect(oldCalendarNotifier.value?.title, 'Konto A');
        expect(oldCalendarNotifier.value?.collectedCount, 2);
        expect(oldCalendarEvents, ['Konto A']);
        expect(oldWardrobeEvents, [900]);

        final epochBeforeLogout = controller.sessionEpoch;
        await controller.logout();
        expect(controller.sessionEpoch, greaterThan(epochBeforeLogout));

        // Retired notifiers immediately drop Account A's snapshots and detach
        // old listeners without leaking or crashing when old widgets dispose.
        expect(oldCalendarNotifier.value, isNull);
        expect(oldWardrobeNotifier.value, isNull);
        expect(oldCalendarEvents, ['Konto A']);
        expect(oldWardrobeEvents, [900]);
        expect(
          () => oldCalendarNotifier.removeListener(oldCalendarListener),
          returnsNormally,
        );
        expect(
          () => oldWardrobeNotifier.removeListener(oldWardrobeListener),
          returnsNormally,
        );

        // Sign in as Account B on the exact same AppController instance.
        server
          ..userId = 'member-b'
          ..token = 'token-b';
        await controller.login(
          email: 'b@example.invalid',
          password: 'secret-long-password',
          baseUrl: 'https://theater.example.invalid',
        );

        final newCalendarNotifier = stageCalendarNotifier(controller);
        final newWardrobeNotifier = wardrobeNotifier(controller);
        expect(newCalendarNotifier, isNot(same(oldCalendarNotifier)));
        expect(newWardrobeNotifier, isNot(same(oldWardrobeNotifier)));
        expect(newCalendarNotifier.value, isNull);
        expect(newWardrobeNotifier.value, isNull);

        final newCalendarEvents = <String?>[];
        final newWardrobeEvents = <int?>[];
        newCalendarNotifier.addListener(
          () => newCalendarEvents.add(newCalendarNotifier.value?.title),
        );
        newWardrobeNotifier.addListener(
          () => newWardrobeEvents.add(newWardrobeNotifier.value?.gage),
        );

        final wardrobeB = await loadWardrobe(controller);
        expect(wardrobeB.gage, 25);
        expect(newWardrobeNotifier.value, same(wardrobeB));
        expect(newCalendarNotifier.value?.title, 'Konto B');
        expect(newCalendarNotifier.value?.collectedCount, 1);
        expect(newWardrobeEvents, [25]);
        expect(newCalendarEvents, ['Konto B']);

        // Old listeners from Account A never observe Account B's snapshots,
        // and writing to the retired notifier references is a safe no-op.
        expect(oldCalendarEvents, ['Konto A']);
        expect(oldWardrobeEvents, [900]);
        oldCalendarNotifier.value = wardrobeB.stageCalendar;
        oldWardrobeNotifier.value = wardrobeB;
        expect(oldCalendarNotifier.value, isNull);
        expect(oldWardrobeNotifier.value, isNull);
        expect(oldCalendarEvents, ['Konto A']);
        expect(oldWardrobeEvents, [900]);
      },
    );

    test(
      'direct account switch without logout and startDemo isolate caches and listeners',
      () async {
        final ctx = await _createSignedIn();
        final controller = ctx.controller;

        final nCal1 = stageCalendarNotifier(controller);
        final nWard1 = wardrobeNotifier(controller);
        var oldCalCalls = 0;
        var oldWardCalls = 0;
        nCal1.addListener(() => oldCalCalls++);
        nWard1.addListener(() => oldWardCalls++);

        final w1 = Wardrobe.fromJson(
          _wardrobeJson(
            calendar: _calendarJson(serverNow: '2026-12-03T10:00:00.000Z'),
          ),
        );
        recordWardrobeSnapshot(controller, w1);
        expect(oldCalCalls, 1);
        expect(oldWardCalls, 1);

        // Switching directly into demo mode bumps sessionEpoch without logout().
        await controller.startDemo();
        expect(nCal1.value, isNull);
        expect(nWard1.value, isNull);
        expect(stageCalendarNotifier(controller).value, isNull);
        expect(wardrobeNotifier(controller).value, isNull);
        expect(stageCalendarNotifier(controller), isNot(same(nCal1)));
        expect(wardrobeNotifier(controller), isNot(same(nWard1)));

        final w2 = Wardrobe.fromJson(
          _wardrobeJson(
            calendar: _calendarJson(serverNow: '2026-12-02T09:00:00.000Z'),
          ),
        );
        recordWardrobeSnapshot(controller, w2);
        expect(wardrobeNotifier(controller).value, same(w2));
        expect(stageCalendarNotifier(controller).value, same(w2.stageCalendar));
        expect(oldCalCalls, 1);
        expect(oldWardCalls, 1);
      },
    );

    test(
      'in-flight loadStageCalendar and loadWardrobe responses from an old sessionEpoch cannot pollute the new session',
      () async {
        final pendingWardrobeA = Completer<http.Response>();
        final pendingCalendarA = Completer<http.Response>();
        late TestServer server;
        final ctx = await _createSignedIn(
          handle: (request) {
            final path = _path(request);
            if (path.endsWith('/wardrobe') && server.userId == 'member-a') {
              return pendingWardrobeA.future;
            }
            if (path.endsWith('/calendar') && server.userId == 'member-a') {
              return pendingCalendarA.future;
            }
            return null;
          },
        );
        server = ctx.server;
        final controller = ctx.controller;

        final wardrobeFuture = loadWardrobe(controller);
        final calendarFuture = loadStageCalendar(controller);
        // Let both requests reach the mock HTTP client before logging out.
        await Future<void>.delayed(Duration.zero);

        await controller.logout();
        server
          ..userId = 'member-b'
          ..token = 'token-b';
        await controller.login(
          email: 'b@example.invalid',
          password: 'secret-long-password',
          baseUrl: 'https://theater.example.invalid',
        );

        final wardrobeB = Wardrobe.fromJson(
          _wardrobeJson(
            gageBalance: 42,
            calendar: _calendarJson(
              serverNow: '2026-12-01T07:00:00.000Z',
              title: 'Konto B',
            ),
          ),
        );
        recordWardrobeSnapshot(controller, wardrobeB);

        // Complete Account A's delayed responses with newer timestamps.
        pendingWardrobeA.complete(
          jsonResponse(
            _wardrobeJson(
              gageBalance: 999,
              calendar: _calendarJson(
                serverNow: '2026-12-03T15:00:00.000Z',
                title: 'Konto A verspätet',
              ),
            ),
          ),
        );
        pendingCalendarA.complete(
          jsonResponse({
            'calendar': _calendarJson(
              serverNow: '2026-12-03T15:00:00.000Z',
              title: 'Konto A verspätet',
            ),
            'now': '2026-12-03T15:00:00.000Z',
          }),
        );

        await expectLater(wardrobeFuture, throwsA(isA<ApiException>()));
        await expectLater(calendarFuture, throwsA(isA<ApiException>()));

        expect(wardrobeNotifier(controller).value, same(wardrobeB));
        expect(stageCalendarNotifier(controller).value?.title, 'Konto B');
      },
    );

    test(
      'API helpers guard against epoch changes even if remote() resolves after a silent sessionEpoch change, and evict lazily without listener leaks',
      () async {
        final completers = <String, Completer<JsonMap>>{};
        final controller = _EpochStubController(
          onRemote: (path, method, body) {
            final key = '$method $path';
            return (completers[key] = Completer<JsonMap>()).future;
          },
        );
        addTearDown(controller.dispose);

        // Populate epoch 1 and attach listeners.
        final oldCalNotifier = stageCalendarNotifier(controller);
        final oldWardNotifier = wardrobeNotifier(controller);
        var oldCalHits = 0;
        var oldWardHits = 0;
        oldCalNotifier.addListener(() => oldCalHits++);
        oldWardNotifier.addListener(() => oldWardHits++);

        final initial = Wardrobe.fromJson(
          _wardrobeJson(
            calendar: _calendarJson(serverNow: '2026-12-03T10:00:00.000Z'),
          ),
        );
        recordWardrobeSnapshot(controller, initial);
        expect(oldCalHits, 1);
        expect(oldWardHits, 1);

        // Start in-flight calls across calendar and wardrobe helpers in epoch 1.
        final calReq = loadStageCalendar(controller);
        final wardReq = loadWardrobe(controller);
        final crateReq = openCrate(controller);
        final wearReq = wearItem(
          controller,
          initial.catalog.item('character.day1')!,
        );

        // Change sessionEpoch WITHOUT notifyListeners() to exercise lazy eviction
        // and the post-await epoch guard inside each API helper.
        controller.bumpEpoch(notify: false);

        final staleWardrobeJson = _wardrobeJson(
          gageBalance: 777,
          calendar: _calendarJson(
            serverNow: '2026-12-04T12:00:00.000Z',
            title: 'Veraltete Epoche',
          ),
        );
        completers['GET /games/runner/calendar']!.complete({
          'calendar': _calendarJson(
            serverNow: '2026-12-04T12:00:00.000Z',
            title: 'Veraltete Epoche',
          ),
          'now': '2026-12-04T12:00:00.000Z',
        });
        completers['GET /games/runner/wardrobe?roles=1']!.complete(
          staleWardrobeJson,
        );
        completers['POST /games/runner/crates']!.complete(
          _crateOpeningJson(staleWardrobeJson),
        );
        completers['PUT /games/runner/outfit']!.complete(staleWardrobeJson);

        expect(await calReq, isNull);
        await wardReq;
        await crateReq;
        await wearReq;

        expect(oldCalNotifier.value, isNull);
        expect(oldWardNotifier.value, isNull);
        expect(stageCalendarNotifier(controller).value, isNull);
        expect(wardrobeNotifier(controller).value, isNull);
        expect(oldCalHits, 1);
        expect(oldWardHits, 1);

        // Repeated epoch switches must not accumulate controller listeners.
        for (var i = 0; i < 10; i++) {
          recordWardrobeSnapshot(controller, initial);
          expect(controller.activeListeners, 2);
          controller.bumpEpoch(notify: true);
          expect(controller.activeListeners, 0);
        }
      },
    );

    test(
      're-entrant epoch change inside a notifier listener retires cleanly without throwing or leaking calendar into the new epoch',
      () async {
        final ctx = await _createSignedIn();
        final controller = ctx.controller;

        final oldWardrobeNotifier = wardrobeNotifier(controller);
        oldWardrobeNotifier.addListener(() {
          if (controller.sessionEpoch == 1) {
            unawaited(controller.startDemo());
          }
        });

        final w = Wardrobe.fromJson(
          _wardrobeJson(
            calendar: _calendarJson(
              serverNow: '2026-12-03T10:00:00.000Z',
              title: 'Darf nicht leaken',
            ),
          ),
        );

        expect(() => recordWardrobeSnapshot(controller, w), returnsNormally);
        expect(oldWardrobeNotifier.value, isNull);
        expect(wardrobeNotifier(controller).value, isNull);
        expect(stageCalendarNotifier(controller).value, isNull);
      },
    );
  });

  group('Stale snapshot protection via serverNow', () {
    test(
      'recordStageCalendar rejects strictly older serverNow, accepts equal or newer instants across timezone offsets',
      () async {
        final ctx = await _createSignedIn();
        final controller = ctx.controller;

        final notifier = stageCalendarNotifier(controller);
        var notifications = 0;
        notifier.addListener(() => notifications++);

        final at1005 = StageCalendar.fromJson(
          _calendarJson(
            serverNow: '2026-12-03T10:05:00.000Z',
            todayCollected: true,
            title: 'Stand 10:05',
          ),
        )!;
        final at1004Ms = StageCalendar.fromJson(
          _calendarJson(
            serverNow: '2026-12-03T10:04:59.999Z',
            todayCollected: false,
            title: 'Stand 10:04:59.999',
          ),
        )!;
        final olderOffset = StageCalendar.fromJson(
          _calendarJson(
            serverNow: '2026-12-03T11:04:00.000+01:00',
            todayCollected: false,
            title: 'Offset älter',
          ),
        )!;
        final equalOffset = StageCalendar.fromJson(
          _calendarJson(
            serverNow: '2026-12-03T11:05:00.000+01:00',
            todayCollected: true,
            title: 'Offset gleich',
          ),
        )!;
        final newerOffset = StageCalendar.fromJson(
          _calendarJson(
            serverNow: '2026-12-03T11:06:00.000+01:00',
            todayCollected: true,
            title: 'Offset neuer',
          ),
        )!;

        recordStageCalendar(controller, at1005);
        expect(notifier.value, same(at1005));
        expect(notifications, 1);

        // Strictly older UTC and offset timestamps are ignored.
        recordStageCalendar(controller, at1004Ms);
        recordStageCalendar(controller, olderOffset);
        expect(notifier.value, same(at1005));
        expect(notifications, 1);

        // Equal instant (e.g. same-millisecond mutation / fixed test clock) is accepted.
        recordStageCalendar(controller, equalOffset);
        expect(notifier.value, same(equalOffset));
        expect(notifications, 2);

        // Newer instant is accepted.
        recordStageCalendar(controller, newerOffset);
        expect(notifier.value, same(newerOffset));
        expect(notifications, 3);
      },
    );

    test(
      'out-of-order loadStageCalendar responses keep the newer snapshot and ignore stale null clears',
      () async {
        final requests = <Completer<http.Response>>[];
        final ctx = await _createSignedIn(
          handle: (request) {
            if (_path(request).endsWith('/calendar')) {
              final c = Completer<http.Response>();
              requests.add(c);
              return c.future;
            }
            return null;
          },
        );
        final controller = ctx.controller;

        final slowOlder = loadStageCalendar(controller);
        final fastNewer = loadStageCalendar(controller);
        await Future<void>.delayed(Duration.zero);
        expect(requests.length, 2);

        // Newer response arrives first.
        requests[1].complete(
          jsonResponse({
            'calendar': _calendarJson(
              serverNow: '2026-12-03T10:05:00.000Z',
              todayCollected: true,
              title: 'Neu',
            ),
            'now': '2026-12-03T10:05:00.000Z',
          }),
        );
        final newerResult = await fastNewer;
        expect(newerResult?.title, 'Neu');
        expect(stageCalendarNotifier(controller).value?.title, 'Neu');

        // Delayed older response arrives second: must not overwrite.
        requests[0].complete(
          jsonResponse({
            'calendar': _calendarJson(
              serverNow: '2026-12-03T10:00:00.000Z',
              todayCollected: false,
              title: 'Alt',
            ),
            'now': '2026-12-03T10:00:00.000Z',
          }),
        );
        final olderResult = await slowOlder;
        expect(olderResult?.title, 'Neu');
        expect(stageCalendarNotifier(controller).value?.title, 'Neu');

        // Stale pre-midnight null clear with older top-level `now` must not wipe cache.
        final staleClear = loadStageCalendar(controller);
        await Future<void>.delayed(Duration.zero);
        requests[2].complete(
          jsonResponse({
            'calendar': null,
            'now': '2026-11-30T23:59:59.000Z',
          }),
        );
        expect((await staleClear)?.title, 'Neu');
        expect(stageCalendarNotifier(controller).value?.title, 'Neu');

        // Newer null clear with newer `now` clears the cache and blocks stale resurrection.
        final freshClear = loadStageCalendar(controller);
        await Future<void>.delayed(Duration.zero);
        requests[3].complete(
          jsonResponse({
            'calendar': null,
            'now': '2026-12-26T00:00:05.000Z',
          }),
        );
        expect(await freshClear, isNull);
        expect(stageCalendarNotifier(controller).value, isNull);

        final staleResurrection = StageCalendar.fromJson(
          _calendarJson(serverNow: '2026-12-25T23:59:59.000Z', title: 'Geist'),
        )!;
        recordStageCalendar(controller, staleResurrection);
        expect(stageCalendarNotifier(controller).value, isNull);
      },
    );

    test(
      'out-of-order loadWardrobe and recordWardrobeSnapshot reject stale snapshots via stageCalendar.serverNow and nextDrop.serverNow',
      () async {
        final requests = <Completer<http.Response>>[];
        final ctx = await _createSignedIn(
          handle: (request) {
            if (_path(request).endsWith('/wardrobe')) {
              final c = Completer<http.Response>();
              requests.add(c);
              return c.future;
            }
            return null;
          },
        );
        final controller = ctx.controller;

        var wardrobeNotifications = 0;
        var calendarNotifications = 0;
        wardrobeNotifier(
          controller,
        ).addListener(() => wardrobeNotifications++);
        stageCalendarNotifier(
          controller,
        ).addListener(() => calendarNotifications++);

        final slowOlder = loadWardrobe(controller);
        final fastNewer = loadWardrobe(controller);
        await Future<void>.delayed(Duration.zero);
        expect(requests.length, 2);

        requests[1].complete(
          jsonResponse(
            _wardrobeJson(
              owned: const [
                'c0',
                'b0',
                'o0',
                'f0',
                'character.day1',
                'character.day3',
              ],
              gageBalance: 500,
              calendar: _calendarJson(
                serverNow: '2026-12-03T10:05:00.000Z',
                todayCollected: true,
                title: 'Garderobe Neu',
              ),
            ),
          ),
        );
        final newer = await fastNewer;
        expect(newer.gage, 500);
        expect(wardrobeNotifier(controller).value, same(newer));
        expect(stageCalendarNotifier(controller).value?.title, 'Garderobe Neu');
        expect(wardrobeNotifications, 1);
        expect(calendarNotifications, 1);

        // Delayed older wardrobe response arrives second and is ignored.
        requests[0].complete(
          jsonResponse(
            _wardrobeJson(
              owned: const ['c0', 'b0', 'o0', 'f0', 'character.day1'],
              gageBalance: 100,
              calendar: _calendarJson(
                serverNow: '2026-12-03T10:00:00.000Z',
                todayCollected: false,
                title: 'Garderobe Alt',
              ),
            ),
          ),
        );
        final resolvedOlder = await slowOlder;
        expect(resolvedOlder, same(newer));
        expect(wardrobeNotifier(controller).value, same(newer));
        expect(stageCalendarNotifier(controller).value?.title, 'Garderobe Neu');
        expect(wardrobeNotifications, 1);
        expect(calendarNotifications, 1);

        // NextDrop serverNow without stageCalendar also prevents stale overwrites.
        final dropNewer = Wardrobe.fromJson(
          _wardrobeJson(
            gageBalance: 600,
            nextDrop: {
              'id': 'drop-1',
              'name': 'Winter',
              'startsAt': '2026-12-04T00:00:00.000Z',
            },
            now: '2026-12-03T10:10:00.000Z',
          ),
        );
        final dropOlder = Wardrobe.fromJson(
          _wardrobeJson(
            gageBalance: 550,
            nextDrop: {
              'id': 'drop-1',
              'name': 'Winter',
              'startsAt': '2026-12-04T00:00:00.000Z',
            },
            now: '2026-12-03T10:08:00.000Z',
          ),
        );
        recordWardrobeSnapshot(controller, dropNewer);
        expect(wardrobeNotifier(controller).value, same(dropNewer));
        recordWardrobeSnapshot(controller, dropOlder);
        expect(wardrobeNotifier(controller).value, same(dropNewer));
      },
    );

    test(
      'newer wardrobe does not overwrite an even newer stageCalendar or wipe it with a stale null',
      () async {
        final ctx = await _createSignedIn();
        final controller = ctx.controller;

        final newestCalendar = StageCalendar.fromJson(
          _calendarJson(
            serverNow: '2026-12-03T10:10:00.000Z',
            todayCollected: true,
            title: 'Neuester Kalender',
          ),
        )!;
        recordStageCalendar(controller, newestCalendar);

        // Wardrobe arrives with an older embedded calendar while wardrobe cache was empty.
        final midWardrobe = Wardrobe.fromJson(
          _wardrobeJson(
            gageBalance: 250,
            calendar: _calendarJson(
              serverNow: '2026-12-03T10:05:00.000Z',
              todayCollected: false,
              title: 'Älterer Kalender',
            ),
          ),
        );
        recordWardrobeSnapshot(controller, midWardrobe);
        expect(wardrobeNotifier(controller).value, same(midWardrobe));
        expect(stageCalendarNotifier(controller).value, same(newestCalendar));

        // Wardrobe with no stageCalendar and an older nextDrop serverNow must not clear newestCalendar.
        final preMidnightWardrobe = Wardrobe.fromJson(
          _wardrobeJson(
            gageBalance: 300,
            nextDrop: {
              'id': 'drop-1',
              'name': 'Winter',
              'startsAt': '2026-12-04T00:00:00.000Z',
            },
            now: '2026-12-03T10:07:00.000Z',
          ),
        );
        recordWardrobeSnapshot(controller, preMidnightWardrobe);
        expect(wardrobeNotifier(controller).value, same(preMidnightWardrobe));
        expect(stageCalendarNotifier(controller).value, same(newestCalendar));
      },
    );

    test(
      'edge cases: missing/invalid serverNow, allowClear default, and unchanged public signatures',
      () async {
        // Compile-time check that existing public API signatures are unchanged.
        final ValueNotifier<StageCalendar?> Function(AppController) calFeedFn =
            stageCalendarNotifier;
        final void Function(AppController, StageCalendar?, {bool allowClear})
        recordCalFn = recordStageCalendar;
        final Future<StageCalendar?> Function(AppController) loadCalFn =
            loadStageCalendar;
        final ValueNotifier<Wardrobe?> Function(AppController) wardFeedFn =
            wardrobeNotifier;
        final Wardrobe Function(AppController, Wardrobe) recordWardFn =
            recordWardrobeSnapshot;
        final Future<Wardrobe> Function(AppController) loadWardFn =
            loadWardrobe;
        expect(
          [
            calFeedFn,
            recordCalFn,
            loadCalFn,
            wardFeedFn,
            recordWardFn,
            loadWardFn,
          ],
          hasLength(6),
        );

        var wardrobeCall = 0;
        final ctx = await _createSignedIn(
          handle: (request) {
            if (_path(request).endsWith('/wardrobe')) {
              wardrobeCall++;
              if (wardrobeCall == 1) {
                // nextDrop with invalid `now`: must NOT poison serverNow with device DateTime.now().
                return Future.value(
                  jsonResponse(
                    _wardrobeJson(
                      gageBalance: 111,
                      nextDrop: {
                        'id': 'drop-1',
                        'name': 'Winter',
                        'startsAt': '2026-12-04T00:00:00.000Z',
                      },
                      now: 'not-a-valid-timestamp',
                    ),
                  ),
                );
              }
              return Future.value(
                jsonResponse(
                  _wardrobeJson(
                    gageBalance: 222,
                    calendar: _calendarJson(
                      serverNow: '2020-12-01T10:00:00.000Z',
                      title: 'Historischer Teststand',
                    ),
                  ),
                ),
              );
            }
            return null;
          },
        );
        final controller = ctx.controller;

        // Invalid/missing serverNow on StageCalendar parses cleanly to null and is accepted.
        final missingServerNow = StageCalendar.fromJson(
          _calendarJson(serverNow: null, title: 'Ohne serverNow'),
        )!;
        final invalidServerNow = StageCalendar.fromJson(
          _calendarJson(serverNow: 'ungültig', title: 'Ungültiges serverNow'),
        )!;
        expect(missingServerNow.serverNow, isNull);
        expect(invalidServerNow.serverNow, isNull);

        final validNewer = StageCalendar.fromJson(
          _calendarJson(
            serverNow: '2026-12-03T10:05:00.000Z',
            title: 'Gültig 10:05',
          ),
        )!;
        final validOlder = StageCalendar.fromJson(
          _calendarJson(
            serverNow: '2026-12-03T10:00:00.000Z',
            title: 'Gültig 10:00',
          ),
        )!;

        recordStageCalendar(controller, validNewer);
        expect(stageCalendarNotifier(controller).value, same(validNewer));

        // Null without allowClear keeps existing calendar.
        recordStageCalendar(controller, null);
        expect(stageCalendarNotifier(controller).value, same(validNewer));

        // Missing or invalid serverNow cannot be proven older -> accepted safely.
        recordStageCalendar(controller, missingServerNow);
        expect(stageCalendarNotifier(controller).value, same(missingServerNow));
        recordStageCalendar(controller, invalidServerNow);
        expect(stageCalendarNotifier(controller).value, same(invalidServerNow));

        // Still rejects a clearly older timestamp against the session's known 10:05 high-water mark.
        recordStageCalendar(controller, validOlder);
        expect(stageCalendarNotifier(controller).value, same(invalidServerNow));

        // Wardrobe without any serverNow is null-safe and accepted.
        final plainWardrobe = Wardrobe.fromJson(_wardrobeJson(gageBalance: 77));
        recordWardrobeSnapshot(controller, plainWardrobe);
        expect(wardrobeNotifier(controller).value, same(plainWardrobe));

        // Invalid `now` in a nextDrop response must not block a subsequent valid serverNow response.
        final w1 = await loadWardrobe(controller);
        expect(w1.gage, 111);
        final w2 = await loadWardrobe(controller);
        expect(w2.gage, 222);
        expect(wardrobeNotifier(controller).value, same(w2));
      },
    );
  });
}

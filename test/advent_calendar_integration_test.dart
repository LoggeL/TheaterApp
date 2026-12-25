import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:theater_app/app/shell/server_notices.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/games/data/leaderboard_api.dart';
import 'package:theater_app/features/games/data/missions_api.dart';
import 'package:theater_app/features/games/data/stage_calendar_api.dart';
import 'package:theater_app/features/games/data/wardrobe_api.dart';
import 'package:theater_app/features/games/ui/figure_detail.dart';
import 'package:theater_app/features/games/ui/missions_card.dart';
import 'package:theater_app/features/games/ui/stage_calendar_card.dart';
import 'package:theater_app/features/games/ui/stage_calendar_screen.dart';
import 'package:theater_app/features/games/ui/stage_runner_screen.dart'
    show StageRunnerScreen;
import 'package:theater_app/features/games/ui/stage_runner_sound.dart';
import 'package:theater_app/features/games/ui/wardrobe_screen.dart';

import 'app_controller_test.dart' show TestServer, jsonResponse, signIn;

class _Sound implements RunnerSound {
  final _enabled = ValueNotifier(true);
  @override
  ValueListenable<bool> get enabled => _enabled;
  @override
  void setEnabled(bool on) => _enabled.value = on;
  @override
  void prepare() {}
  @override
  void play(RunnerSfx sfx) {}
  @override
  void startMusic() {}
  @override
  void stopMusic() {}
  @override
  void dispose() => _enabled.dispose();
}

const _features = [
  'stageRunner',
  'runnerUnlocks',
  'runnerDupes',
  'runnerMissions',
  'runnerRoleFigures',
  'runnerCalendar',
  'serverNotices',
];

String _path(http.Request request) =>
    request.url.path.replaceFirst(RegExp(r'/$'), '');

Future<AppController> _signedIn(
  Future<http.Response>? Function(http.Request) handle, {
  List<String> features = _features,
}) async {
  final server = TestServer();
  server.data['capabilities'] = {'features': features};
  server.override = handle;
  final controller = server.controller();
  addTearDown(controller.dispose);
  await signIn(controller);
  return controller;
}

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(theme: StageTheme.build(Brightness.light), home: home),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 150));
}

JsonMap _sampleCalendarJson({
  bool todayCollected = false,
  bool ended = false,
  bool visibleInMenu = true,
  int missionsDone = 1,
}) => {
  'year': 2026,
  'month': 12,
  'title': 'Adventskalender',
  'eyebrow': 'Dezember 2026',
  'subtitle': 'Jeden Tag ein Türchen über die Tagesmissionen',
  'heading': 'Dezember 2026',
  'firstDate': '2026-12-01',
  'lastDate': '2026-12-24',
  'generalDate': '2026-12-25',
  'todayDate': ended ? '2026-12-25' : '2026-12-03',
  'todayDay': ended ? null : 3,
  'serverNow': ended ? '2026-12-25T10:00:00.000Z' : '2026-12-03T10:00:00.000Z',
  'active': !ended,
  'ended': ended,
  'visibleInMenu': visibleInMenu,
  'totalDays': 4,
  'openedCount': ended ? 4 : 3,
  'collectedCount': todayCollected ? 2 : 1,
  'missedCount': ended ? 2 : 1,
  'todayStatus': ended
      ? null
      : (todayCollected ? 'today_collected' : 'today_earnable'),
  'todayMissions': ended
      ? null
      : {
          'done': todayCollected ? 3 : missionsDone,
          'total': 3,
          'allDone': todayCollected,
        },
  'notice': ended
      ? null
      : {
          'id': 'adventskalender-2026-regeln',
          'title': 'Der Adventskalender ist offen!',
          'points': [
            'Vom 1. bis 24. Dezember öffnet sich jeden Tag um Mitternacht ein neues Türchen.',
            'Alle drei Tagesmissionen schalten das Kostüm des Tages frei.',
          ],
          'button': 'Los geht’s',
        },
  'copy': {
    'doorPrefix': 'Türchen',
    'progressSummary': todayCollected
        ? '2 von 4 gesammelt'
        : '1 von 4 gesammelt',
    'progressShort': todayCollected ? '2/4' : '1/4',
    'todayBadge': 'Heute',
    'statusCollected': 'Gesammelt',
    'statusTodayCollected': 'Heute gesammelt',
    'statusTodayEarnable': 'Heute freischaltbar',
    'statusMissed': 'Verpasst',
    'statusFutureLocked': 'Noch verschlossen',
    'entryTitle': 'Adventskalender',
    'entrySubtitle': todayCollected
        ? 'Türchen 3 heute schon gesammelt'
        : 'Türchen 3 heute über Tagesmissionen',
    'entryCta': 'Kalender öffnen',
    'missionsCta': 'Zu den Tagesmissionen',
    'figureDetailCta': 'Figur ansehen',
    'rulesCta': 'Regeln ansehen',
    'todayHint': 'Schaffe heute alle drei Tagesmissionen für Türchen 3.',
    'todayCollectedHint': 'Türchen 3 ist heute schon in deiner Garderobe.',
    'todayMissionsSummary': todayCollected
        ? '3/3 Tagesmissionen geschafft'
        : '$missionsDone/3 Tagesmissionen geschafft',
    'missedDetail': 'Ab dem 25. Dezember in der Zufallskiste oder mit Gage.',
    'futureLockedTitle': 'Noch verschlossen',
    'futureLockedDetail': 'Dieses Türchen öffnet erst an seinem Tag.',
    'endedBanner': 'Alle Skins sind jetzt über die Zufallskiste erhältlich.',
  },
  'doors': [
    {
      'day': 1,
      'date': '2026-12-01',
      'dateLabel': '1. Dezember',
      'opensAt': '2026-11-30T23:00:00.000Z',
      'label': 'Türchen 1',
      'status': 'collected',
      'isToday': false,
      'collected': true,
      'statusLabel': 'Gesammelt',
      'hint': 'In deiner Garderobe',
      'detailTitle': 'Yunus als Adrian · Explosion',
      'detailBody': 'Am 1. Dezember über die Tagesmissionen gesammelt.',
      'canOpenMissions': false,
      'canOpenFigure': true,
      'canOpenRules': false,
      'itemId': 'character.day1',
      'itemName': 'Yunus',
      'roleLine': 'als Adrian · Creepshow 2026',
      'playLine': 'Creepshow 2026',
      'displayName': 'Yunus als Adrian · Explosion',
      'rarity': 'pink',
      'portrait': '/games/runner/skins/day1-portrait.webp',
      'thumb': '/games/runner/skins/day1-thumb.webp',
    },
    {
      'day': 2,
      'date': '2026-12-02',
      'dateLabel': '2. Dezember',
      'opensAt': '2026-12-01T23:00:00.000Z',
      'label': 'Türchen 2',
      'status': 'missed',
      'isToday': false,
      'collected': false,
      'statusLabel': 'Verpasst',
      'hint': ended
          ? 'Jetzt über die Zufallskiste'
          : 'Ab 25.12. in der Zufallskiste',
      'detailTitle': 'Türchen 2 verpasst',
      'detailBody': ended
          ? 'Dieses Kostüm ist jetzt in der Zufallskiste erhältlich.'
          : 'Ab dem 25. Dezember gibt es dieses Kostüm über die Zufallskiste.',
      'canOpenMissions': false,
      'canOpenFigure': ended,
      'canOpenRules': !ended,
      if (ended) 'itemId': 'character.day2',
    },
    if (todayCollected)
      {
        'day': 3,
        'date': '2026-12-03',
        'dateLabel': '3. Dezember',
        'opensAt': '2026-12-02T23:00:00.000Z',
        'label': 'Türchen 3',
        'status': ended ? 'collected' : 'today_collected',
        'isToday': !ended,
        'collected': true,
        'statusLabel': ended ? 'Gesammelt' : 'Heute gesammelt',
        'hint': 'In deiner Garderobe',
        'detailTitle': 'Sophie als Mia',
        'detailBody': 'Heute über die Tagesmissionen freigeschaltet.',
        'canOpenMissions': false,
        'canOpenFigure': true,
        'canOpenRules': false,
        'itemId': 'character.day3',
        'itemName': 'Sophie',
        'roleLine': 'als Mia · Waisenhaus 2026',
        'playLine': 'Waisenhaus 2026',
        'displayName': 'Sophie als Mia',
        'rarity': 'gold',
        'portrait': '/games/runner/skins/day3-portrait.webp',
        'thumb': '/games/runner/skins/day3-thumb.webp',
      }
    else
      {
        'day': 3,
        'date': '2026-12-03',
        'dateLabel': '3. Dezember',
        'opensAt': '2026-12-02T23:00:00.000Z',
        'label': 'Türchen 3',
        'status': ended ? 'missed' : 'today_earnable',
        'isToday': !ended,
        'collected': false,
        'statusLabel': ended ? 'Verpasst' : 'Heute freischaltbar',
        'hint': 'Schaffe heute alle drei Tagesmissionen',
        'detailTitle': 'Türchen 3 · Heute',
        'detailBody':
            'Schaffe heute alle drei Tagesmissionen für dieses Kostüm.',
        'canOpenMissions': !ended,
        'canOpenFigure': ended,
        'canOpenRules': !ended,
        if (ended) 'itemId': 'character.day3',
      },
    {
      'day': 4,
      'date': '2026-12-04',
      'dateLabel': '4. Dezember',
      'opensAt': '2026-12-03T23:00:00.000Z',
      'label': 'Türchen 4',
      'status': ended ? 'missed' : 'future_locked',
      'isToday': false,
      'collected': false,
      'statusLabel': ended ? 'Verpasst' : 'Noch verschlossen',
      'hint': 'Öffnet am 4. Dezember',
      'detailTitle': 'Noch verschlossen',
      'detailBody': 'Dieses Türchen öffnet erst am 4. Dezember um 00:00 Uhr.',
      'canOpenMissions': false,
      'canOpenFigure': ended,
      'canOpenRules': false,
      if (ended) 'itemId': 'character.day4',
    },
  ],
};

JsonMap _sampleWardrobeJson({
  JsonMap? calendar,
  List<String> owned = const ['c0', 'b0', 'o0', 'f0', 'character.day1'],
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
  'gage': {'balance': 100, 'earned': 100},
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
        'role': 'Adrian · Explosion',
        'play': 'Creepshow',
        'year': 2026,
        'rarity': 'pink',
        'personId': 2,
        'portrait': '/games/runner/skins/day1-portrait.webp',
        'thumb': '/games/runner/skins/day1-thumb.webp',
      },
      {
        'id': 'character.day3',
        'kind': 'character',
        'name': 'Sophie',
        'role': 'Mia',
        'play': 'Waisenhaus',
        'year': 2026,
        'rarity': 'gold',
        'personId': 9,
        'portrait': '/games/runner/skins/day3-portrait.webp',
        'thumb': '/games/runner/skins/day3-thumb.webp',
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
};

JsonMap _sampleMissionsJson({JsonMap? calendar, bool allDone = false}) => {
  'day': '2026-12-03',
  'rerollAvailable': !allDone,
  'allDone': allDone,
  'crate': {'earned': false, 'shinyChance': 0.05},
  'dailyReward': {
    'kind': 'item',
    'earned': allDone,
    'itemId': 'character.day3',
    'summary':
        'Alle drei an einem Tag: heute schaltest du das Tageskostüm frei.',
    if (allDone) 'name': 'Sophie',
    if (allDone)
      'earnedSummary':
          'Alle drei geschafft – „Sophie als Mia“ ist jetzt in deiner Garderobe.',
  },
  'missions': [
    {
      'slot': 'easy',
      'type': 'distance',
      'text': 'Lauf 100 m in einem Durchgang',
      'unit': 'm',
      'target': 100,
      'progress': allDone ? 100 : 100,
      'done': true,
      'reward': 450,
      'rewardUnit': 'points',
    },
    {
      'slot': 'medium',
      'type': 'points',
      'text': 'Hol 200 Punkte in einem Lauf',
      'unit': 'Punkte',
      'target': 200,
      'progress': allDone ? 200 : 50,
      'done': allDone,
      'justDone': allDone,
      'reward': 900,
      'rewardUnit': 'points',
    },
    {
      'slot': 'hard',
      'type': 'runs',
      'text': 'Schaff heute 2 Läufe mit je mindestens 80 m',
      'unit': 'Läufe',
      'target': 2,
      'min': 80,
      'progress': allDone ? 2 : 0,
      'done': allDone,
      'justDone': allDone,
      'reward': 1500,
      'rewardUnit': 'points',
    },
  ],
  'stageCalendar': ?calendar,
};

void main() {
  setUpAll(() => initializeDateFormatting('de'));
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('StageCalendar model parsing & backwards compatibility', () {
    test(
      'Wardrobe and DailyMissions default to null stageCalendar on older servers',
      () {
        final w = Wardrobe.fromJson(_sampleWardrobeJson());
        final m = DailyMissions.fromJson(_sampleMissionsJson());
        expect(w.stageCalendar, isNull);
        expect(m.stageCalendar, isNull);
        expect(StageCalendar.fromJson(null), isNull);
        expect(StageCalendar.fromJson({'doors': []}), isNull);
      },
    );

    test(
      'parses complete StageCalendar payload with server-driven copy and notice',
      () {
        final cal = StageCalendar.fromJson(_sampleCalendarJson())!;
        expect(cal.year, 2026);
        expect(cal.month, 12);
        expect(cal.title, 'Adventskalender');
        expect(cal.active, isTrue);
        expect(cal.ended, isFalse);
        expect(cal.visibleInMenu, isTrue);
        expect(cal.totalDays, 4);
        expect(cal.collectedCount, 1);
        expect(cal.missedCount, 1);
        expect(cal.todayDay, 3);
        expect(cal.todayStatus, StageCalendarDoorStatus.todayEarnable);
        expect(cal.todayMissions?.done, 1);
        expect(cal.todayMissions?.total, 3);
        expect(cal.todayMissions?.allDone, isFalse);
        expect(cal.todayDoor?.day, 3);
        expect(cal.hasRules, isTrue);
        expect(cal.notice?.id, 'adventskalender-2026-regeln');
        expect(cal.notice?.points.length, 2);
        expect(cal.copy.doorPrefix, 'Türchen');
        expect(cal.copy.missionsCta, 'Zu den Tagesmissionen');
        expect(cal.doors.length, 4);

        final day1 = cal.doors[0];
        expect(day1.status, StageCalendarDoorStatus.collected);
        expect(day1.isCollected, isTrue);
        expect(day1.itemId, 'character.day1');
        expect(day1.previewImage, '/games/runner/skins/day1-thumb.webp');
        expect(day1.canOpenFigure, isTrue);
        expect(day1.canOpenMissions, isFalse);

        final day2 = cal.doors[1];
        expect(day2.status, StageCalendarDoorStatus.missed);
        expect(day2.itemId, isNull);
        expect(day2.canOpenFigure, isFalse);
        expect(day2.canOpenRules, isTrue);

        final day3 = cal.doors[2];
        expect(day3.status, StageCalendarDoorStatus.todayEarnable);
        expect(day3.isToday, isTrue);
        expect(day3.itemId, isNull);
        expect(day3.canOpenMissions, isTrue);
        expect(day3.canOpenFigure, isFalse);

        final day4 = cal.doors[3];
        expect(day4.status, StageCalendarDoorStatus.futureLocked);
        expect(day4.isFutureLocked, isTrue);
        expect(day4.itemId, isNull);
        expect(day4.canOpenMissions, isFalse);
        expect(day4.canOpenFigure, isFalse);
      },
    );

    test(
      'client parser enforces strict spoiler boundaries on locked, earnable, and missed doors',
      () {
        final leakyPayload = {
          'year': 2026,
          'month': 12,
          'doors': [
            {
              'day': 10,
              'date': '2026-12-10',
              'status': 'future_locked',
              'collected': true,
              'canOpenFigure': true,
              'canOpenMissions': true,
              'itemId': 'character.secret',
              'itemName': 'Geheim',
              'roleLine': 'als Spoiler',
              'playLine': 'Geheimstück',
              'displayName': 'Geheim als Spoiler',
              'rarity': 'gold',
              'portrait': '/games/runner/skins/secret-portrait.webp',
              'thumb': '/games/runner/skins/secret-thumb.webp',
            },
            {
              'day': 11,
              'date': '2026-12-11',
              'status': 'today_earnable',
              'collected': true,
              'canOpenFigure': true,
              'itemId': 'character.today',
              'itemName': 'Heutespoiler',
              'portrait': '/games/runner/skins/today.webp',
            },
            {
              'day': 12,
              'date': '2026-12-12',
              'status': 'missed',
              'canOpenFigure': false,
              'itemId': 'character.missed-active',
              'itemName': 'Verpasstspoiler',
              'portrait': '/games/runner/skins/missed.webp',
            },
            {
              'day': 13,
              'date': '2026-12-13',
              'status': 'missed',
              'canOpenFigure': true,
              'itemId': 'character.missed-ended',
              'itemName': 'PostEndSpoiler',
              'portrait': '/games/runner/skins/post-end.webp',
            },
            {
              'day': 14,
              'date': '2026-12-14',
              'status': 'unknown_future_status',
              'itemId': 'character.unknown',
              'itemName': 'UnknownSpoiler',
            },
          ],
        };

        final cal = StageCalendar.fromJson(leakyPayload)!;
        final locked = cal.doors[0];
        expect(locked.status, StageCalendarDoorStatus.futureLocked);
        expect(locked.collected, isFalse);
        expect(locked.canOpenFigure, isFalse);
        expect(locked.canOpenMissions, isFalse);
        expect(locked.itemId, isNull);
        expect(locked.itemName, isNull);
        expect(locked.roleLine, isNull);
        expect(locked.playLine, isNull);
        expect(locked.displayName, isNull);
        expect(locked.rarity, isNull);
        expect(locked.portrait, isNull);
        expect(locked.thumb, isNull);
        expect(locked.previewImage, isNull);

        final earnable = cal.doors[1];
        expect(earnable.status, StageCalendarDoorStatus.todayEarnable);
        expect(earnable.collected, isFalse);
        expect(earnable.canOpenFigure, isFalse);
        expect(earnable.itemId, isNull);
        expect(earnable.itemName, isNull);
        expect(earnable.portrait, isNull);

        final missedActive = cal.doors[2];
        expect(missedActive.status, StageCalendarDoorStatus.missed);
        expect(missedActive.itemId, isNull);
        expect(missedActive.itemName, isNull);
        expect(missedActive.portrait, isNull);
        expect(missedActive.canOpenFigure, isFalse);

        final missedEnded = cal.doors[3];
        expect(missedEnded.status, StageCalendarDoorStatus.missed);
        expect(missedEnded.itemId, 'character.missed-ended');
        expect(missedEnded.canOpenFigure, isTrue);
        expect(missedEnded.itemName, isNull);
        expect(missedEnded.portrait, isNull);

        final unknown = cal.doors[4];
        expect(unknown.status, StageCalendarDoorStatus.futureLocked);
        expect(unknown.itemId, isNull);
        expect(unknown.itemName, isNull);
      },
    );
  });

  group('API integration & live notifier refresh', () {
    test(
      'loadWardrobe, loadMissions, submitRound, and loadStageCalendar update live state',
      () async {
        var unlocked = false;
        var calendarCalls = 0;
        final controller = await _signedIn((request) {
          final path = _path(request);
          if (path.endsWith('/wardrobe')) {
            return Future.value(
              jsonResponse(
                _sampleWardrobeJson(
                  calendar: _sampleCalendarJson(todayCollected: unlocked),
                  owned: unlocked
                      ? const [
                          'c0',
                          'b0',
                          'o0',
                          'f0',
                          'character.day1',
                          'character.day3',
                        ]
                      : const ['c0', 'b0', 'o0', 'f0', 'character.day1'],
                ),
              ),
            );
          }
          if (path.endsWith('/missions')) {
            return Future.value(
              jsonResponse(
                _sampleMissionsJson(
                  calendar: _sampleCalendarJson(todayCollected: unlocked),
                  allDone: unlocked,
                ),
              ),
            );
          }
          if (path.endsWith('/scores')) {
            unlocked = true;
            final body = jsonMap(jsonDecode(request.body));
            return Future.value(
              jsonResponse({
                'score': body['score'],
                'improved': false,
                'leaderboard': {'players': 1, 'top': [], 'own': null},
                'progress': {
                  'meters': 650,
                  'earned': 0,
                  'opened': 0,
                  'crates': 0,
                  'previousAt': 0,
                  'nextAt': 3000,
                  'gained': 150,
                  'unit': 'points',
                  'missions': _sampleMissionsJson(
                    calendar: _sampleCalendarJson(todayCollected: true),
                    allDone: true,
                  ),
                },
              }),
            );
          }
          if (path.endsWith('/calendar')) {
            calendarCalls++;
            return Future.value(
              jsonResponse({
                'calendar': _sampleCalendarJson(todayCollected: unlocked),
                'now': '2026-12-03T10:05:00.000Z',
              }),
            );
          }
          return null;
        });

        final wBefore = await loadWardrobe(controller);
        expect(wBefore.stageCalendar?.collectedCount, 1);
        expect(wardrobeNotifier(controller).value, same(wBefore));
        expect(
          stageCalendarNotifier(controller).value?.todayStatus,
          StageCalendarDoorStatus.todayEarnable,
        );

        await loadMissions(controller);
        expect(stageCalendarNotifier(controller).value?.collectedCount, 1);

        // Completing the unlocking run immediately pushes fresh calendar state.
        await submitRound(controller, roundId: 'r1', score: 250, meters: 150);
        expect(stageCalendarNotifier(controller).value?.collectedCount, 2);
        expect(
          stageCalendarNotifier(controller).value?.todayStatus,
          StageCalendarDoorStatus.todayCollected,
        );
        expect(
          stageCalendarNotifier(controller).value?.todayDoor?.itemId,
          'character.day3',
        );

        final direct = await loadStageCalendar(controller);
        expect(calendarCalls, 1);
        expect(direct?.collectedCount, 2);
      },
    );

    test(
      'loadStageCalendar skips network call on older servers without runnerCalendar',
      () async {
        var calendarCalls = 0;
        final controller = await _signedIn((request) {
          if (_path(request).endsWith('/calendar')) {
            calendarCalls++;
            return Future.value(jsonResponse({'error': 'not found'}, 404));
          }
          return null;
        }, features: const ['stageRunner', 'runnerUnlocks', 'runnerMissions']);

        expect(stageCalendarAvailable(controller), isFalse);
        expect(await loadStageCalendar(controller), isNull);
        expect(calendarCalls, 0);
      },
    );
  });

  group('Read-only rules notice dialog', () {
    testWidgets(
      'showServerNoticeReadOnly renders server notice text and closes cleanly',
      (tester) async {
        const notice = ServerNotice(
          id: 'adventskalender-2026-regeln',
          title: 'Der Adventskalender ist offen!',
          points: ['Erste Regel.', 'Zweite Regel.'],
          button: 'Los geht’s',
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: StageTheme.build(Brightness.light),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showServerNoticeReadOnly(context, notice),
                  child: const Text('Regeln'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Regeln'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('server-notice-readonly')),
          findsOneWidget,
        );
        expect(find.text('Der Adventskalender ist offen!'), findsOneWidget);
        expect(find.text('Erste Regel.'), findsOneWidget);
        expect(find.text('Zweite Regel.'), findsOneWidget);
        expect(find.text('Los geht’s'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('server-notice-readonly-close')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('server-notice-readonly')),
          findsNothing,
        );
      },
    );
  });

  group('WardrobeScreen calendar entry point, navigation & live refresh', () {
    testWidgets(
      'WardrobeScreen exposes entry card & appbar action, opens calendar, figure detail, rules popup, and daily missions without fake claim',
      (tester) async {
        var unlocked = false;
        var noticeSeenPuts = 0;
        var wearPuts = 0;
        var selectedCharacter = 'c0';

        final controller = await _signedIn((request) {
          final path = _path(request);
          if (path.endsWith('/wardrobe')) {
            final json = _sampleWardrobeJson(
              calendar: _sampleCalendarJson(todayCollected: unlocked),
              owned: unlocked
                  ? const [
                      'c0',
                      'b0',
                      'o0',
                      'f0',
                      'character.day1',
                      'character.day3',
                    ]
                  : const ['c0', 'b0', 'o0', 'f0', 'character.day1'],
            );
            (json['selected'] as Map<String, Object?>)['character'] =
                selectedCharacter;
            return Future.value(jsonResponse(json));
          }
          if (path.endsWith('/outfit')) {
            wearPuts++;
            final body = jsonMap(jsonDecode(request.body));
            selectedCharacter = textValue(body['itemId'], selectedCharacter);
            final json = _sampleWardrobeJson(
              calendar: _sampleCalendarJson(todayCollected: unlocked),
              owned: unlocked
                  ? const [
                      'c0',
                      'b0',
                      'o0',
                      'f0',
                      'character.day1',
                      'character.day3',
                    ]
                  : const ['c0', 'b0', 'o0', 'f0', 'character.day1'],
            );
            (json['selected'] as Map<String, Object?>)['character'] =
                selectedCharacter;
            return Future.value(jsonResponse(json));
          }
          if (path.endsWith('/missions')) {
            return Future.value(
              jsonResponse(
                _sampleMissionsJson(
                  calendar: _sampleCalendarJson(todayCollected: unlocked),
                  allDone: unlocked,
                ),
              ),
            );
          }
          if (path.endsWith('/notices/seen')) {
            noticeSeenPuts++;
            return Future.value(jsonResponse({'notices': []}));
          }
          return null;
        });

        await _pump(
          tester,
          WardrobeScreen(controller: controller, sound: _Sound()),
          size: const Size(420, 900),
        );
        await tester.pumpAndSettle();

        // The way there is the app-bar icon alone.
        expect(
          find.byKey(const ValueKey('wardrobe-calendar-entry')),
          findsNothing,
        );

        // Open visual calendar from the header.
        await tester.tap(
          find.byKey(const ValueKey('wardrobe-calendar-action')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(StageCalendarScreen), findsOneWidget);

        // 1. Collected door -> opens real FigureDetailPage and allows wearing.
        await tester.tap(find.byKey(const ValueKey('calendar-door-1')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('calendar-detail-sheet-1')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey('calendar-detail-figure-cta')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(FigureDetailPage), findsOneWidget);
        expect(find.text('Yunus'), findsWidgets);
        await tester.ensureVisible(find.byKey(const ValueKey('figure-wear')));
        await tester.tap(find.byKey(const ValueKey('figure-wear')));
        await tester.pumpAndSettle();
        expect(wearPuts, 1);
        expect(find.byType(StageCalendarScreen), findsOneWidget);

        // 2. Missed past door -> opens server-driven rules popup without calling /notices/seen.
        await tester.tap(find.byKey(const ValueKey('calendar-door-2')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('calendar-detail-sheet-2')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey('calendar-detail-rules-cta')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('server-notice-readonly')),
          findsOneWidget,
        );
        expect(find.text('Der Adventskalender ist offen!'), findsOneWidget);
        expect(noticeSeenPuts, 0);
        await tester.tap(
          find.byKey(const ValueKey('server-notice-readonly-close')),
        );
        await tester.pumpAndSettle();

        // 3. Future locked door -> zero spoilers, no claim or missions CTA.
        await tester.tap(find.byKey(const ValueKey('calendar-door-4')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('calendar-detail-sheet-4')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('calendar-detail-missions-cta')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('calendar-detail-figure-cta')),
          findsNothing,
        );
        await tester.tap(find.byKey(const ValueKey('calendar-detail-close')));
        await tester.pumpAndSettle();

        // 4. Refresh after server-side unlock updates open calendar live.
        unlocked = true;
        await tester.tap(find.byKey(const ValueKey('stage-calendar-refresh')));
        await tester.pumpAndSettle();
        expect(find.text('2 von 4 gesammelt'), findsOneWidget);

        // Re-test Today earnable -> daily missions navigation on fresh instance.
        unlocked = false;
        await tester.tap(find.byKey(const ValueKey('stage-calendar-refresh')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('calendar-door-3')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('calendar-detail-sheet-3')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey('calendar-detail-missions-cta')),
        );
        await tester.pumpAndSettle();

        // Calendar popped, Wardrobe switched to Tab 1 and expanded Tagesmissionen.
        expect(find.byType(StageCalendarScreen), findsNothing);
        expect(find.byKey(const ValueKey('runner-missions')), findsOneWidget);
        // No duplicate calendar entry inside the expanded missions tile in WardrobeScreen.
        expect(
          find.byKey(const ValueKey('runner-calendar-entry')),
          findsNothing,
        );
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'WardrobeScreen hides calendar entry when server sends no stageCalendar',
      (tester) async {
        final controller = await _signedIn((request) {
          if (_path(request).endsWith('/wardrobe')) {
            return Future.value(jsonResponse(_sampleWardrobeJson()));
          }
          return null;
        });

        await _pump(
          tester,
          WardrobeScreen(controller: controller, sound: _Sound()),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('wardrobe-calendar-entry')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('wardrobe-calendar-action')),
          findsNothing,
        );
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'Post-end calendar hides menu card when visibleInMenu is false, keeps appbar shortcut, and opens wardrobe item sheet for missed door',
      (tester) async {
        final rawWardrobe = _sampleWardrobeJson(
          calendar: _sampleCalendarJson(ended: true, visibleInMenu: false),
        );
        (rawWardrobe['catalog'] as Map<String, Object?>)['items'] = [
          ...(rawWardrobe['catalog'] as Map<String, Object?>)['items'] as List,
          {
            'id': 'character.day2',
            'kind': 'character',
            'name': 'Nele',
            'role': 'Iset · Mumie',
            'play': 'Creepshow',
            'year': 2026,
            'rarity': 'pink',
            'personId': 4,
            'generalCrateOnly': true,
          },
        ];

        final controller = await _signedIn((request) {
          if (_path(request).endsWith('/wardrobe')) {
            return Future.value(jsonResponse(rawWardrobe));
          }
          return null;
        });

        await _pump(
          tester,
          WardrobeScreen(controller: controller, sound: _Sound()),
          size: const Size(420, 900),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('wardrobe-calendar-entry')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('wardrobe-calendar-action')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey('wardrobe-calendar-action')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(StageCalendarScreen), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('calendar-door-2')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('calendar-detail-figure-cta')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey('calendar-detail-figure-cta')),
        );
        await tester.pumpAndSettle();

        // Returned to WardrobeScreen and opened the unowned item detail sheet (no spoiler name, no fake claim).
        expect(find.byType(StageCalendarScreen), findsNothing);
        expect(find.text('Noch nicht gefunden'), findsOneWidget);
        expect(find.text('Nele'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      },
    );
  });

  group('StageRunnerScreen hub entry point & live post-unlock refresh', () {
    testWidgets(
      'StageRunnerScreen shows the calendar card, navigates to calendar & missions, and refreshes live after unlocking run',
      (tester) async {
        var unlocked = false;
        final controller = await _signedIn((request) {
          final path = _path(request);
          if (path.endsWith('/leaderboard')) {
            return Future.value(
              jsonResponse({'players': 0, 'top': [], 'own': null}),
            );
          }
          if (path.endsWith('/wardrobe')) {
            return Future.value(
              jsonResponse(
                _sampleWardrobeJson(
                  calendar: _sampleCalendarJson(todayCollected: unlocked),
                  owned: unlocked
                      ? const [
                          'c0',
                          'b0',
                          'o0',
                          'f0',
                          'character.day1',
                          'character.day3',
                        ]
                      : const ['c0', 'b0', 'o0', 'f0', 'character.day1'],
                ),
              ),
            );
          }
          if (path.endsWith('/missions')) {
            return Future.value(
              jsonResponse(
                _sampleMissionsJson(
                  calendar: _sampleCalendarJson(todayCollected: unlocked),
                  allDone: unlocked,
                ),
              ),
            );
          }
          if (path.endsWith('/rounds')) {
            return Future.value(jsonResponse({'roundId': 'r-cal-1'}));
          }
          if (path.endsWith('/scores')) {
            unlocked = true;
            final body = jsonMap(jsonDecode(request.body));
            return Future.value(
              jsonResponse({
                'score': body['score'],
                'improved': false,
                'leaderboard': {'players': 0, 'top': [], 'own': null},
                'progress': {
                  'meters': 520,
                  'earned': 0,
                  'opened': 0,
                  'crates': 0,
                  'previousAt': 0,
                  'nextAt': 3000,
                  'gained': 20,
                  'missionBonus': 900,
                  'missionCrates': 0,
                  'newCrates': 0,
                  'unit': 'points',
                  'missions': _sampleMissionsJson(
                    calendar: _sampleCalendarJson(todayCollected: true),
                    allDone: true,
                  ),
                },
              }),
            );
          }
          return null;
        });

        await _pump(
          tester,
          StageRunnerScreen(
            controller: controller,
            random: Random(3),
            sound: _Sound(),
          ),
          size: const Size(900, 1400),
        );
        await tester.pumpAndSettle();

        // Entry card is clearly visible right on the normal Bühnenlauf hub,
        // before the missions.
        final entryFinder = find.byKey(const ValueKey('runner-calendar-entry'));
        final missionsFinder = find.byKey(const ValueKey('runner-missions'));
        expect(entryFinder, findsOneWidget);
        expect(
          tester.getBottomLeft(entryFinder).dy,
          lessThanOrEqualTo(tester.getTopLeft(missionsFinder).dy),
        );
        expect(find.text('1 von 4 gesammelt'), findsOneWidget);

        // Tap entry card -> opens StageCalendarScreen -> tap Today door -> back to missions.
        await tester.ensureVisible(entryFinder);
        await tester.tap(entryFinder);
        await tester.pumpAndSettle();
        expect(find.byType(StageCalendarScreen), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('calendar-door-3')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('calendar-detail-missions-cta')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(StageCalendarScreen), findsNothing);
        expect(missionsFinder, findsOneWidget);

        // Play a run that unlocks today's skin via the 3rd daily mission.
        await tester.tap(find.text('Vorhang auf'));
        for (
          var i = 0;
          i < 60 * 20 && find.text('Nochmal').evaluate().isEmpty;
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester.pump(const Duration(milliseconds: 700));

        // Calendar entry on the runner menu refreshed live to 2/4 collected!
        expect(find.text('2 von 4 gesammelt'), findsOneWidget);
        // After a run it comes behind what the run changed.
        expect(
          tester.getTopLeft(entryFinder).dy,
          greaterThanOrEqualTo(tester.getBottomLeft(missionsFinder).dy),
        );

        // Opening the calendar now immediately displays Today as collected with Figure CTA.
        await tester.ensureVisible(entryFinder);
        await tester.tap(entryFinder);
        await tester.pumpAndSettle();
        expect(find.byType(StageCalendarScreen), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('calendar-door-3')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('calendar-detail-figure-cta')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('calendar-detail-missions-cta')),
          findsNothing,
        );
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'the calendar card follows live when a reroll completes all 3 missions',
      (tester) async {
        final controller = await _signedIn((request) {
          final path = _path(request);
          if (path.endsWith('/missions/reroll')) {
            return Future.value(
              jsonResponse(
                _sampleMissionsJson(
                  calendar: _sampleCalendarJson(todayCollected: true),
                  allDone: true,
                ),
              ),
            );
          }
          if (path.endsWith('/wardrobe')) {
            return Future.value(
              jsonResponse(
                _sampleWardrobeJson(
                  calendar: _sampleCalendarJson(todayCollected: true),
                  owned: const [
                    'c0',
                    'b0',
                    'o0',
                    'f0',
                    'character.day1',
                    'character.day3',
                  ],
                ),
              ),
            );
          }
          return null;
        });

        final initialMissions = DailyMissions.fromJson(
          _sampleMissionsJson(
            calendar: _sampleCalendarJson(todayCollected: false),
          ),
        );
        recordStageCalendar(controller, initialMissions.stageCalendar);

        await _pump(
          tester,
          Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  StageCalendarCard(controller: controller),
                  DailyMissionsCard(
                    controller: controller,
                    missions: initialMissions,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('1 von 4 gesammelt'), findsOneWidget);

        // Reroll medium mission -> server completes all 3 & awards today's skin.
        await tester.tap(find.byKey(const ValueKey('mission-reroll-medium')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('mission-reroll-confirm-ok')),
        );
        await tester.pumpAndSettle();

        expect(find.text('2 von 4 gesammelt'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      },
    );
  });
}

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/games/data/stage_calendar_api.dart';
import 'package:theater_app/features/games/data/wardrobe_api.dart';
import 'package:theater_app/features/games/ui/stage_calendar_card.dart';
import 'package:theater_app/features/games/ui/stage_calendar_detail_sheet.dart';
import 'package:theater_app/features/games/ui/stage_calendar_door_tile.dart';
import 'package:theater_app/features/games/ui/stage_calendar_screen.dart';
import 'package:theater_app/features/games/ui/stage_runner_look.dart';
import 'package:theater_app/features/games/ui/wardrobe_cards.dart';

import 'app_controller_test.dart' show TestServer, signIn;
import 'page_quality.dart';
import 'probentag_fixture.dart' show loadRoboto, stageApp;

Future<AppController> _signedInController() async {
  final server = TestServer();
  server.data['capabilities'] = {
    'features': [
      'stageRunner',
      'runnerUnlocks',
      'runnerMissions',
      'runnerCalendar',
    ],
  };
  final controller = server.controller();
  addTearDown(controller.dispose);
  await signIn(controller);
  return controller;
}

Wardrobe _sampleWardrobe({
  List<String> owned = const [
    'c0',
    'b0',
    'o0',
    'f0',
    'char.elena-winter',
    'char.yunus-gold',
    'char.theo-gala',
  ],
  List<String> shiny = const ['char.yunus-gold'],
}) => Wardrobe.fromJson({
  'roleFigures': true,
  'progress': {
    'meters': 500,
    'earned': 0,
    'opened': 0,
    'crates': 0,
    'previousAt': 0,
    'nextAt': 3000,
    'poolSize': 4,
    'complete': false,
    'dupes': true,
    'unit': 'points',
  },
  'catalog': {
    'kinds': ['character', 'backdrop', 'obstacles', 'fx'],
    'rarities': [
      {'id': 'hellblau', 'name': 'Hellblau', 'color': '#5E98D9', 'weight': 55},
      {'id': 'pink', 'name': 'Pink', 'color': '#D32CE6', 'weight': 12},
      {'id': 'gold', 'name': 'Gold', 'color': '#E4AE39', 'weight': 1.5},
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
        'id': 'char.elena-winter',
        'kind': 'character',
        'name': 'Elena',
        'role': 'Johanna · Ritterin',
        'play': 'Anno 1146',
        'year': 2025,
        'rarity': 'pink',
        'personId': 6,
      },
      {
        'id': 'char.yunus-gold',
        'kind': 'character',
        'name': 'Yunus',
        'role': 'Dr. Düsterwald',
        'play': 'Creepshow',
        'year': 2026,
        'rarity': 'gold',
        'personId': 2,
      },
      {
        'id': 'char.theo-gala',
        'kind': 'character',
        'name': 'Theo',
        'role': 'Wächter der Bühne',
        'play': 'Nexus',
        'year': 2026,
        'rarity': 'hellblau',
        'personId': 48,
      },
    ],
  },
  'owned': owned,
  'shiny': shiny,
  'selected': {
    'character': 'c0',
    'backdrop': 'b0',
    'obstacles': 'o0',
    'fx': 'f0',
  },
  'stats': {'rounds': 4, 'best': 650, 'meters': 1200},
});

JsonMap _sampleCalendarJson({
  int totalDays = 24,
  int todayDay = 6,
  bool todayCollected = false,
  bool ended = false,
  int missionsDone = 1,
}) {
  final doors = <JsonMap>[];
  var collectedCount = 0;
  var missedCount = 0;
  var openedCount = 0;

  for (var day = 1; day <= totalDays; day++) {
    final date = '2026-12-${day.toString().padLeft(2, '0')}';
    final dateLabel = '$day. Dezember';
    final label = 'Türchen $day';

    if (!ended && day > todayDay) {
      doors.add({
        'day': day,
        'date': date,
        'dateLabel': dateLabel,
        'opensAt': '2026-12-${day.toString().padLeft(2, '0')}T00:00:00Z',
        'label': label,
        'status': 'future_locked',
        'isToday': false,
        'collected': false,
        'statusLabel': 'Noch zu',
        'hint': 'Öffnet am $day.12.',
        'detailTitle': '$label · $dateLabel',
        'detailBody':
            'Dieses Türchen öffnet sich am $dateLabel um 00:00 Uhr (Berliner Zeit). Bis dahin bleibt der Skin ein Geheimnis.',
        'canOpenMissions': false,
        'canOpenFigure': false,
        'canOpenRules': true,
        // Even if an unexpected field were ever injected, the model strips it.
        'itemName': 'SPOILER_SECRET_NAME',
      });
      continue;
    }

    openedCount++;
    final isToday = !ended && day == todayDay;
    final isPastCollected = day == 1 || day == 3 || day == 4;

    if ((isToday && todayCollected) || (!isToday && isPastCollected)) {
      collectedCount++;
      final itemId = switch (day) {
        1 => 'char.elena-winter',
        3 => 'char.yunus-gold',
        _ => 'char.theo-gala',
      };
      final itemName = switch (day) {
        1 => 'Elena',
        3 => 'Yunus',
        _ => 'Theo',
      };
      final roleLine = switch (day) {
        1 => 'Johanna · Ritterin',
        3 => 'Dr. Düsterwald',
        _ => 'Wächter der Bühne',
      };
      final rarity = switch (day) {
        1 => 'pink',
        3 => 'gold',
        _ => 'hellblau',
      };
      doors.add({
        'day': day,
        'date': date,
        'dateLabel': dateLabel,
        'label': label,
        'status': isToday ? 'today_collected' : 'collected',
        'isToday': isToday,
        'collected': true,
        'statusLabel': isToday ? 'Heute geschafft' : 'Gesammelt',
        'hint': isToday ? 'Heute freigeschaltet' : 'In deiner Garderobe',
        'detailTitle': isToday
            ? '$label · Heute geschafft'
            : '$label · $dateLabel',
        'detailBody': isToday
            ? 'Stark! Du hast heute alle drei Tagesmissionen geschafft – der Skin ist jetzt in deiner Garderobe.'
            : 'Du hast diesen Skin im Adventskalender freigeschaltet. Er wartet in deiner Garderobe auf seinen Auftritt.',
        'canOpenMissions': false,
        'canOpenFigure': true,
        'canOpenRules': false,
        'itemId': itemId,
        'itemName': itemName,
        'roleLine': roleLine,
        'playLine': 'Creepshow · 2026',
        'displayName': '$itemName als $roleLine',
        'rarity': rarity,
      });
    } else if (isToday) {
      doors.add({
        'day': day,
        'date': date,
        'dateLabel': dateLabel,
        'label': label,
        'status': 'today_earnable',
        'isToday': true,
        'collected': false,
        'statusLabel': 'Heute erspielbar',
        'hint': 'Heute über Tagesmissionen',
        'detailTitle': '$label · Heute',
        'detailBody':
            'Schaff heute alle drei Tagesmissionen, um diesen Skin freizuschalten – statt der Missionskiste.',
        'canOpenMissions': true,
        'canOpenFigure': false,
        'canOpenRules': true,
      });
    } else {
      missedCount++;
      doors.add({
        'day': day,
        'date': date,
        'dateLabel': dateLabel,
        'label': label,
        'status': 'missed',
        'isToday': false,
        'collected': false,
        'statusLabel': 'Verpasst',
        'hint': ended
            ? 'Jetzt in Kiste oder mit Gage'
            : 'Ab 25.12. in der Zufallskiste',
        'detailTitle': '$label · $dateLabel',
        'detailBody': ended
            ? 'Diesen Skin gab es am $dateLabel über die Tagesmissionen. Jetzt ist er über die Zufallskiste oder mit Gage erhältlich.'
            : 'Diesen Skin gab es am $dateLabel über die Tagesmissionen. Ab dem 25. Dezember ist er über die Zufallskiste oder mit Gage erhältlich.',
        'canOpenMissions': false,
        'canOpenFigure': ended,
        'canOpenRules': !ended,
        if (ended) 'itemId': 'char.theo-gala',
      });
    }
  }

  final active = !ended;
  final todayStatus = active
      ? (todayCollected ? 'today_collected' : 'today_earnable')
      : null;

  return {
    'year': 2026,
    'month': 12,
    'title': 'Adventskalender',
    'eyebrow': 'Bühnenlauf · Dezember 2026',
    'subtitle': active
        ? 'Jeden Tag ein neues Türchen über alle drei Tagesmissionen.'
        : 'Der Adventskalender 2026 ist beendet – fehlende Skins gibt es jetzt im Fundus.',
    'heading': 'Dezember 2026',
    'firstDate': '2026-12-01',
    'lastDate': '2026-12-${totalDays.toString().padLeft(2, '0')}',
    'generalDate': '2026-12-25',
    'todayDate': ended
        ? '2026-12-26'
        : '2026-12-${todayDay.toString().padLeft(2, '0')}',
    'todayDay': active ? todayDay : null,
    'serverNow': '2026-12-06T12:00:00Z',
    'active': active,
    'ended': ended,
    'visibleInMenu': true,
    'totalDays': totalDays,
    'openedCount': openedCount,
    'collectedCount': collectedCount,
    'missedCount': missedCount,
    'todayStatus': todayStatus,
    if (active)
      'todayMissions': {
        'done': todayCollected ? 3 : missionsDone,
        'total': 3,
        'allDone': todayCollected,
      },
    if (active)
      'notice': {
        'id': 'winter-calendar-2026',
        'title': 'So funktioniert der Adventskalender',
        'points': [
          'Jeden Tag öffnet ein neues Türchen um 00:00 Uhr.',
          'Schaffe alle drei Tagesmissionen, um den Skin direkt zu erhalten.',
        ],
        'button': 'Verstanden',
      },
    'copy': {
      'doorPrefix': 'Türchen',
      'progressSummary': '$collectedCount von $totalDays Türchen gesammelt',
      'progressShort': '$collectedCount / $totalDays',
      'todayBadge': 'HEUTE',
      'statusCollected': 'Gesammelt',
      'statusTodayCollected': 'Heute geschafft',
      'statusTodayEarnable': 'Heute erspielbar',
      'statusMissed': 'Verpasst',
      'statusFutureLocked': 'Noch zu',
      'entryTitle': 'Adventskalender',
      'entrySubtitle': active
          ? (todayCollected
                ? 'Türchen $todayDay heute geschafft · $collectedCount von $totalDays gesammelt'
                : 'Türchen $todayDay · $missionsDone von 3 Tagesmissionen geschafft')
          : 'Beendet · $collectedCount von $totalDays Türchen gesammelt',
      'entryCta': 'Kalender öffnen',
      'missionsCta': 'Zu den Tagesmissionen',
      'figureDetailCta': 'Figur ansehen',
      'rulesCta': 'Regeln ansehen',
      'todayHint':
          'Schaff heute alle drei Tagesmissionen, um das heutige Türchen freizuschalten.',
      'todayCollectedHint':
          'Alle drei Tagesmissionen geschafft – das heutige Türchen gehört dir!',
      'todayMissionsSummary': todayCollected
          ? 'Alle 3 Tagesmissionen geschafft'
          : '$missionsDone von 3 Tagesmissionen heute geschafft',
      'missedDetail':
          'Diesen Skin gab es an seinem Tag über die Tagesmissionen.',
      'futureLockedTitle': 'Noch verschlossen',
      'futureLockedDetail': 'Dieses Türchen öffnet sich erst an seinem Tag.',
      'endedBanner':
          'Der Adventskalender 2026 ist beendet. Fehlende Skins sind jetzt über die Zufallskiste erhältlich.',
    },
    'doors': doors,
  };
}

Future<void> _pumpFramed(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(390, 844),
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.build(brightness),
      builder: (context, inner) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: inner!,
      ),
      home: child,
    ),
  );
  await tester.pump();
  await tester.pump();
}

/// The card of the menu that opens [calendar], which the controller knows as
/// from any answer of the server.
Widget _entry(AppController controller, StageCalendar calendar) {
  recordStageCalendar(controller, calendar);
  return Scaffold(
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: StageCalendarCard(controller: controller),
    ),
  );
}

final _entryCard = find.byKey(const ValueKey('stage-calendar-card'));
Finder _inCard(Finder what) => find.descendant(of: _entryCard, matching: what);

void main() {
  setUpAll(() => initializeDateFormatting('de'));
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    WardrobePictures.clear();
  });

  group('StageCalendarScreen states, portraits, non-color markers & taps', () {
    testWidgets(
      'renders all states cleanly with real WardrobeItemArt, non-color markers, and zero spoilers',
      (tester) async {
        final controller = await _signedInController();
        final wardrobe = _sampleWardrobe();
        final calendar = StageCalendar.fromJson(
          _sampleCalendarJson(totalDays: 12, todayDay: 6),
        )!;

        await _pumpFramed(
          tester,
          StageCalendarScreen(
            calendar: calendar,
            controller: controller,
            wardrobe: wardrobe,
            onOpenMissions: () {},
            onOpenFigure: (_) {},
            onOpenRules: () {},
          ),
          size: const Size(390, 844),
        );

        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey('stage-calendar-screen')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('stage-calendar-progress-summary')),
          findsOneWidget,
        );
        expect(find.text('3 von 12 Türchen gesammelt'), findsOneWidget);

        // Real WardrobeItemArt used for collected doors (days 1, 3, 4).
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('calendar-door-1')),
            matching: find.byType(WardrobeItemArt),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('calendar-door-1')),
            matching: find.byIcon(Icons.check_circle_rounded),
          ),
          findsOneWidget,
        );

        // Missed door (day 2): dashed frame + distinct missed icon, NO portrait.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('calendar-door-2')),
            matching: find.byIcon(Icons.event_busy_outlined),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('calendar-door-2')),
            matching: find.byType(WardrobeItemArt),
          ),
          findsNothing,
        );

        // Today earnable door (day 6): prominent HEUTE badge + flag/play CTA, NO portrait.
        final todayTile = find.byKey(const ValueKey('calendar-door-6'));
        await tester.ensureVisible(todayTile);
        await tester.pump();
        expect(
          find.descendant(of: todayTile, matching: find.text('HEUTE')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: todayTile,
            matching: find.byIcon(Icons.flag_rounded),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: todayTile, matching: find.text('1/3')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: todayTile,
            matching: find.byType(WardrobeItemArt),
          ),
          findsNothing,
        );

        // Future locked door (day 7): padlock emblem + zero spoilers.
        final lockedTile = find.byKey(const ValueKey('calendar-door-7'));
        await tester.ensureVisible(lockedTile);
        await tester.pump();
        expect(
          find.descendant(
            of: lockedTile,
            matching: find.byIcon(Icons.lock_rounded),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('SPOILER_SECRET_NAME'), findsNothing);

        // Rich semantics label on doors (non-color accessibility).
        final handle = tester.ensureSemantics();
        final todaySemantics = tester.getSemantics(
          find.byKey(const ValueKey('calendar-door-semantics-6')),
        );
        expect(todaySemantics.label, contains('Türchen 6'));
        expect(todaySemantics.label, contains('HEUTE'));
        expect(todaySemantics.label, contains('Heute erspielbar'));
        handle.dispose();
      },
    );

    testWidgets(
      'tapping each door state opens the appropriate detail sheet and callbacks (no fake direct claim)',
      (tester) async {
        final controller = await _signedInController();
        final wardrobe = _sampleWardrobe();
        final calendar = StageCalendar.fromJson(
          _sampleCalendarJson(totalDays: 9, todayDay: 6),
        )!;
        var missionsOpened = 0;
        var rulesOpened = 0;
        StageCalendarDoor? openedFigure;

        await _pumpFramed(
          tester,
          StageCalendarScreen(
            calendar: calendar,
            controller: controller,
            wardrobe: wardrobe,
            onOpenMissions: () => missionsOpened++,
            onOpenFigure: (door) => openedFigure = door,
            onOpenRules: () => rulesOpened++,
          ),
          size: const Size(390, 900),
        );

        // 1. Collected door (day 1) -> portrait, figure info, and Figure Detail CTA.
        await tester.tap(find.byKey(const ValueKey('calendar-door-1')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('calendar-detail-sheet-1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('calendar-detail-portrait-stage')),
          findsOneWidget,
        );
        expect(find.text('Elena als Johanna · Ritterin'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('calendar-detail-missions-cta')),
          findsNothing,
        );
        await tester.tap(
          find.byKey(const ValueKey('calendar-detail-figure-cta')),
        );
        await tester.pumpAndSettle();
        expect(openedFigure?.day, 1);
        expect(openedFigure?.itemId, 'char.elena-winter');

        // 2. Today earnable door (day 6) -> mission hint, progress, and missions CTA.
        await tester.ensureVisible(
          find.byKey(const ValueKey('calendar-door-6')),
        );
        await tester.tap(find.byKey(const ValueKey('calendar-door-6')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('calendar-detail-sheet-6')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('calendar-detail-missions-progress')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('calendar-detail-figure-cta')),
          findsNothing,
        );
        await tester.tap(
          find.byKey(const ValueKey('calendar-detail-missions-cta')),
        );
        await tester.pumpAndSettle();
        expect(missionsOpened, 1);

        // 3. Past missed door (day 2) -> honest explanation & rules CTA.
        await tester.ensureVisible(
          find.byKey(const ValueKey('calendar-door-2')),
        );
        await tester.tap(find.byKey(const ValueKey('calendar-door-2')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('calendar-detail-missed-stage')),
          findsOneWidget,
        );
        expect(find.textContaining('25. Dezember'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey('calendar-detail-rules-cta')),
        );
        await tester.pumpAndSettle();
        expect(rulesOpened, 1);

        // 4. Future locked door (day 8) -> locked stage, spoiler-free date/wait info.
        await tester.ensureVisible(
          find.byKey(const ValueKey('calendar-door-8')),
        );
        await tester.tap(find.byKey(const ValueKey('calendar-door-8')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('calendar-detail-locked-stage')),
          findsOneWidget,
        );
        expect(find.textContaining('8. Dezember'), findsWidgets);
        expect(find.textContaining('SPOILER_SECRET_NAME'), findsNothing);
        expect(
          find.byKey(const ValueKey('calendar-detail-missions-cta')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('calendar-detail-figure-cta')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'today collected state highlights portrait in both header panel and tile, and updates live from notifier',
      (tester) async {
        final controller = await _signedInController();
        final wardrobe = _sampleWardrobe();
        final before = StageCalendar.fromJson(
          _sampleCalendarJson(totalDays: 8, todayDay: 6, todayCollected: false),
        )!;
        final after = StageCalendar.fromJson(
          _sampleCalendarJson(totalDays: 8, todayDay: 6, todayCollected: true),
        )!;

        await _pumpFramed(
          tester,
          StageCalendarScreen(
            calendar: before,
            controller: controller,
            wardrobe: wardrobe,
            onOpenMissions: () {},
            onOpenFigure: (_) {},
          ),
          size: const Size(390, 900),
        );

        expect(
          find.byKey(const ValueKey('stage-calendar-today-missions-cta')),
          findsOneWidget,
        );

        // Simulate post-unlock live refresh through shared notifier.
        recordStageCalendar(controller, after);
        await tester.pump();
        await tester.pump();

        expect(
          find.byKey(const ValueKey('stage-calendar-today-figure-cta')),
          findsOneWidget,
        );
        final todayTile = find.byKey(const ValueKey('calendar-door-6'));
        expect(
          find.descendant(
            of: todayTile,
            matching: find.byType(WardrobeItemArt),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: todayTile,
            matching: find.byIcon(Icons.stars_rounded),
          ),
          findsWidgets,
        );
      },
    );

    testWidgets(
      'direct portrait fallback renders real decoded image via WardrobePictures even when wardrobe is null',
      (tester) async {
        final controller = await _signedInController();
        await tester.runAsync(() async {
          final recorder = ui.PictureRecorder();
          final canvas = Canvas(recorder);
          canvas.drawRect(
            const Rect.fromLTWH(0, 0, 16, 16),
            Paint()..color = const Color(0xFFE96131),
          );
          final image = await recorder.endRecording().toImage(16, 16);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          WardrobePictures.keepFileForTest(
            '/mock/thumb.webp',
            data!.buffer.asUint8List(),
          );
          await WardrobePictures.load(controller, '/mock/thumb.webp');
        });

        final door = StageCalendarDoor.fromJson({
          'day': 1,
          'date': '2026-12-01',
          'dateLabel': '1. Dezember',
          'label': 'Türchen 1',
          'status': 'collected',
          'collected': true,
          'statusLabel': 'Gesammelt',
          'detailTitle': 'Türchen 1 · 1. Dezember',
          'detailBody': 'Freigeschaltet.',
          'canOpenFigure': true,
          'itemId': 'char.missing-from-wardrobe',
          'itemName': 'Elena',
          'thumb': '/mock/thumb.webp',
        })!;

        await _pumpFramed(
          tester,
          Scaffold(
            body: SizedBox(
              width: 120,
              height: 156,
              child: StageCalendarDoorTile(
                door: door,
                copy: const StageCalendarCopy(),
                controller: controller,
                onTap: () {},
              ),
            ),
          ),
        );

        expect(
          find.byKey(const ValueKey('calendar-portrait-raw-1')),
          findsOneWidget,
        );
      },
    );
  });

  group('Responsive layouts, text scaling, dark mode & entry card', () {
    testWidgets(
      'overflow-free on small 360px phone at 1.45x text scale in light and dark mode',
      (tester) async {
        final controller = await _signedInController();
        final wardrobe = _sampleWardrobe();
        final calendar = StageCalendar.fromJson(
          _sampleCalendarJson(totalDays: 24, todayDay: 6),
        )!;

        for (final brightness in Brightness.values) {
          await _pumpFramed(
            tester,
            StageCalendarScreen(
              calendar: calendar,
              controller: controller,
              wardrobe: wardrobe,
              onOpenMissions: () {},
              onOpenFigure: (_) {},
              onOpenRules: () {},
            ),
            size: const Size(360, 780),
            brightness: brightness,
            textScale: 1.45,
          );
          expect(tester.takeException(), isNull);
          await tester.drag(
            find.byKey(const ValueKey('stage-calendar-scroll')),
            const Offset(0, -500),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'wide desktop 1200px layout renders balanced 6-column grid and side-by-side header without overflow',
      (tester) async {
        final controller = await _signedInController();
        final wardrobe = _sampleWardrobe();
        final calendar = StageCalendar.fromJson(
          _sampleCalendarJson(totalDays: 24, todayDay: 6),
        )!;

        await _pumpFramed(
          tester,
          StageCalendarScreen(
            calendar: calendar,
            controller: controller,
            wardrobe: wardrobe,
            onOpenMissions: () {},
            onOpenFigure: (_) {},
            onOpenRules: () {},
          ),
          size: const Size(1200, 900),
        );

        expect(tester.takeException(), isNull);
        // Verify 6 columns: doors 1..6 share the same vertical top coordinate.
        final y1 = tester
            .getTopLeft(find.byKey(const ValueKey('calendar-door-1')))
            .dy;
        final y6 = tester
            .getTopLeft(find.byKey(const ValueKey('calendar-door-6')))
            .dy;
        final y7 = tester
            .getTopLeft(find.byKey(const ValueKey('calendar-door-7')))
            .dy;
        expect(y6, closeTo(y1, 1.0));
        expect(y7, greaterThan(y1 + 100));

        // Verify wide content stays balanced (centered <= 1080px).
        final first = tester.getRect(
          find.byKey(const ValueKey('calendar-door-1')),
        );
        final last = tester.getRect(
          find.byKey(const ValueKey('calendar-door-6')),
        );
        expect(last.right - first.left, lessThanOrEqualTo(1080));
        expect(first.left, closeTo(1200 - last.right, 1.0));
      },
    );

    testWidgets('only the doors near the screen are built', (tester) async {
      final controller = await _signedInController();
      await _pumpFramed(
        tester,
        StageCalendarScreen(
          calendar: StageCalendar.fromJson(_sampleCalendarJson())!,
          controller: controller,
          wardrobe: _sampleWardrobe(),
        ),
        size: const Size(390, 600),
      );
      expect(find.byKey(const ValueKey('calendar-door-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('calendar-door-24')), findsNothing);
      await tester.dragUntilVisible(
        find.byKey(const ValueKey('calendar-door-24')),
        find.byKey(const ValueKey('stage-calendar-scroll')),
        const Offset(0, -300),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('calendar-door-24')), findsOneWidget);
      expect(find.byKey(const ValueKey('calendar-door-1')), findsNothing);
    });

    testWidgets(
      'the card of the menu shows progress, today cue (earnable, collected, ended) and opens cleanly',
      (tester) async {
        final semantics = tester.ensureSemantics();
        for (final (todayCollected, ended) in const [
          (false, false),
          (true, false),
          (false, true),
        ]) {
          final controller = await _signedInController();
          final calendar = StageCalendar.fromJson(
            _sampleCalendarJson(
              totalDays: 24,
              todayDay: 6,
              todayCollected: todayCollected,
              ended: ended,
            ),
          )!;
          await _pumpFramed(
            tester,
            _entry(controller, calendar),
            size: const Size(360, 780),
            textScale: 1.3,
          );
          expect(tester.takeException(), isNull);
          expect(_entryCard, findsOneWidget);
          expect(
            find.textContaining(calendar.copy.progressSummary),
            findsOneWidget,
          );
          // The state of today is written, not only shown by its colour.
          for (final (label, said) in [
            ('Heute geschafft', todayCollected),
            ('Heute erspielbar', !todayCollected && !ended),
          ]) {
            expect(
              _inCard(find.text(label)),
              said ? findsOneWidget : findsNothing,
              reason: label,
            );
          }
          // One button that says all of it.
          final said = tester.getSemantics(_entryCard);
          expect(said, isSemantics(isButton: true, hasTapAction: true));
          expect(
            said.label,
            allOf(
              startsWith('Adventskalender'),
              contains(calendar.copy.progressSummary),
              todayCollected
                  ? contains('Heute geschafft')
                  : ended
                  ? contains('Beendet')
                  : contains('Heute erspielbar'),
            ),
          );
          expect(said.childrenCount, 0);
          await tester.tap(_entryCard);
          await tester.pumpAndSettle();
          expect(find.byType(StageCalendarScreen), findsOneWidget);
          await tester.pumpWidget(const SizedBox());
        }
        semantics.dispose();
      },
    );

    testWidgets('the card never tells whose figure waits behind the door', (
      tester,
    ) async {
      final json = _sampleCalendarJson(todayDay: 6);
      (json['doors'] as List)[5] = {
        ...(json['doors'] as List)[5] as JsonMap,
        'itemId': 'char.yunus-gold',
        'itemName': 'Yunus',
        'displayName': 'Yunus als Dr. Düsterwald',
      };
      final controller = await _signedInController();
      wardrobeNotifier(controller).value = _sampleWardrobe();
      await _pumpFramed(
        tester,
        _entry(controller, StageCalendar.fromJson(json)!),
      );
      expect(_inCard(find.text('Heute erspielbar')), findsOneWidget);
      expect(_inCard(find.text('6')), findsOneWidget);
      expect(find.textContaining('Yunus'), findsNothing);
      expect(find.byType(StageCalendarPortrait), findsNothing);

      // Once it is collected, the card shows it at once.
      recordStageCalendar(
        controller,
        StageCalendar.fromJson(_sampleCalendarJson(todayCollected: true)),
      );
      await tester.pump();
      expect(_inCard(find.text('Theo als Wächter der Bühne')), findsOneWidget);
      expect(_inCard(find.byType(StageCalendarPortrait)), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('without a calendar for the menu there is no card', (
      tester,
    ) async {
      final hidden = StageCalendar.fromJson({
        ..._sampleCalendarJson(),
        'visibleInMenu': false,
      })!;
      final controller = await _signedInController();
      Widget card() => Scaffold(
        body: Column(
          children: [
            StageCalendarCard(
              controller: controller,
              margin: const EdgeInsets.only(bottom: 12),
            ),
          ],
        ),
      );
      await _pumpFramed(tester, card());
      expect(tester.getSize(find.byType(StageCalendarCard)).height, 0);
      recordStageCalendar(controller, hidden);
      await tester.pump();
      expect(_entryCard, findsNothing);
      expect(tester.getSize(find.byType(StageCalendarCard)).height, 0);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Compact theater header geometry, copy deduplication & large text', () {
    testWidgets(
      '390x844 @ 1.0x keeps compact header band (~250..300) and fits doors 1..9 with numbers and portraits for both today earnable and today collected',
      (tester) async {
        final controller = await _signedInController();
        final wardrobe = _sampleWardrobe();

        for (final todayCollected in const [false, true]) {
          final calendar = StageCalendar.fromJson(
            _sampleCalendarJson(
              totalDays: 24,
              todayDay: 9,
              todayCollected: todayCollected,
            ),
          )!;

          await _pumpFramed(
            tester,
            StageCalendarScreen(
              calendar: calendar,
              controller: controller,
              wardrobe: wardrobe,
              onOpenMissions: () {},
              onOpenFigure: (_) {},
              onOpenRules: () {},
            ),
            size: const Size(390, 844),
            textScale: 1.0,
          );

          expect(tester.takeException(), isNull);

          final door1Rect = tester.getRect(
            find.byKey(const ValueKey('calendar-door-1')),
          );
          final door9Rect = tester.getRect(
            find.byKey(const ValueKey('calendar-door-9')),
          );

          expect(
            door1Rect.top,
            inInclusiveRange(250.0, 300.0),
            reason:
                'todayCollected=$todayCollected: door-1 top=${door1Rect.top}',
          );
          expect(
            door9Rect.bottom,
            lessThanOrEqualTo(844.0),
            reason:
                'todayCollected=$todayCollected: door-9 bottom=${door9Rect.bottom}',
          );

          for (var day = 1; day <= 9; day++) {
            final doorFinder = find.byKey(ValueKey('calendar-door-$day'));
            expect(doorFinder, findsOneWidget);
            final rect = tester.getRect(doorFinder);
            expect(rect.top, greaterThanOrEqualTo(0.0));
            expect(rect.bottom, lessThanOrEqualTo(844.0));
            expect(
              find.descendant(of: doorFinder, matching: find.text('$day')),
              findsOneWidget,
            );
          }

          // Collected doors (1, 3, 4) render real portraits; day 9 renders
          // portrait in both tile and header when today is collected.
          for (final day in const [1, 3, 4]) {
            expect(
              find.descendant(
                of: find.byKey(ValueKey('calendar-door-$day')),
                matching: find.byType(WardrobeItemArt),
              ),
              findsOneWidget,
            );
          }
          expect(
            find.descendant(
              of: find.byKey(const ValueKey('calendar-door-9')),
              matching: find.byType(WardrobeItemArt),
            ),
            todayCollected ? findsOneWidget : findsNothing,
          );
          expect(
            find.descendant(
              of: find.byKey(const ValueKey('stage-calendar-today-panel')),
              matching: find.byType(WardrobeItemArt),
            ),
            todayCollected ? findsOneWidget : findsNothing,
          );
        }
      },
    );

    testWidgets(
      'deduplicates title, progress, HEUTE badges, and mission counts across header, entry card, and detail sheet',
      (tester) async {
        final controller = await _signedInController();
        final wardrobe = _sampleWardrobe();

        // 1. Header checks: earnable, collected, and ended.
        for (final (todayCollected, ended) in const [
          (false, false),
          (true, false),
          (false, true),
        ]) {
          final calendar = StageCalendar.fromJson(
            _sampleCalendarJson(
              totalDays: 24,
              todayDay: 6,
              todayCollected: todayCollected,
              ended: ended,
            ),
          )!;

          await _pumpFramed(
            tester,
            StageCalendarScreen(
              calendar: calendar,
              controller: controller,
              wardrobe: wardrobe,
              onOpenMissions: () {},
              onOpenFigure: (_) {},
              onOpenRules: () {},
            ),
            size: const Size(390, 844),
          );
          expect(tester.takeException(), isNull);

          final header = find.byKey(const ValueKey('stage-calendar-header'));
          expect(header, findsOneWidget);
          // Title appears once on screen (in the AppBar) and not inside header.
          expect(find.text(calendar.title), findsOneWidget);
          expect(
            find.descendant(of: header, matching: find.text(calendar.title)),
            findsNothing,
          );
          // Single progress summary + single bar; no duplicate progressShort.
          expect(
            find.descendant(
              of: header,
              matching: find.byKey(
                const ValueKey('stage-calendar-progress-summary'),
              ),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: header,
              matching: find.byKey(
                const ValueKey('stage-calendar-progress-bar'),
              ),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: header,
              matching: find.text(calendar.copy.progressShort),
            ),
            findsNothing,
          );
          // No HEUTE badge alongside status label in the header.
          expect(
            find.descendant(of: header, matching: find.textContaining('HEUTE')),
            findsNothing,
          );
          if (ended) {
            expect(
              find.byKey(const ValueKey('stage-calendar-ended-banner')),
              findsOneWidget,
            );
            expect(
              find.byKey(const ValueKey('stage-calendar-today-panel')),
              findsNothing,
            );
          } else {
            expect(
              find.byKey(const ValueKey('stage-calendar-today-panel')),
              findsOneWidget,
            );
            final expectedStatus = todayCollected
                ? 'Heute geschafft'
                : 'Heute erspielbar';
            expect(
              find.descendant(
                of: find.byKey(const ValueKey('stage-calendar-today-panel')),
                matching: find.text(expectedStatus),
              ),
              findsOneWidget,
            );
          }
        }

        // 2. The card of the menu: the count once, neither HEUTE nor the short
        // progress, nor what the door is called on a day it is collected.
        for (final (todayCollected, ended) in const [
          (false, false),
          (true, false),
          (false, true),
        ]) {
          final calendar = StageCalendar.fromJson(
            _sampleCalendarJson(
              totalDays: 24,
              todayDay: 6,
              todayCollected: todayCollected,
              ended: ended,
            ),
          )!;
          final own = await _signedInController();
          await _pumpFramed(tester, _entry(own, calendar));
          expect(tester.takeException(), isNull);
          expect(_inCard(find.textContaining('HEUTE')), findsNothing);
          expect(_inCard(find.text(calendar.copy.progressShort)), findsNothing);
          expect(
            _inCard(find.text(calendar.copy.entrySubtitle)),
            todayCollected ? findsNothing : findsOneWidget,
          );
          expect(
            _inCard(
              find.textContaining(
                '${calendar.collectedCount} von ${calendar.totalDays}',
              ),
            ),
            findsOneWidget,
          );
          await tester.pumpWidget(const SizedBox());
        }

        // 3. Detail sheet checks: today earnable, today collected, missed,
        // future locked, and collected with detailTitle == displayName.
        final earnableCalendar = StageCalendar.fromJson(
          _sampleCalendarJson(
            totalDays: 10,
            todayDay: 6,
            todayCollected: false,
          ),
        )!;
        final todayEarnableDoor = earnableCalendar.doors[5];
        await _pumpFramed(
          tester,
          Scaffold(
            body: StageCalendarDetailSheet(
              calendar: earnableCalendar,
              door: todayEarnableDoor,
              controller: controller,
              wardrobe: wardrobe,
              onOpenMissions: () {},
              onOpenRules: () {},
            ),
          ),
          size: const Size(390, 844),
        );
        expect(tester.takeException(), isNull);
        expect(find.textContaining('HEUTE'), findsNothing);
        expect(find.text('Heute erspielbar'), findsOneWidget);
        final missionsBox = find.byKey(
          const ValueKey('calendar-detail-missions-progress'),
        );
        expect(
          find.descendant(
            of: missionsBox,
            matching: find.text('1 von 3 Tagesmissionen heute geschafft'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: missionsBox, matching: find.text('1/3')),
          findsNothing,
        );
        expect(
          find.descendant(of: missionsBox, matching: find.text('1 / 3')),
          findsNothing,
        );
        // Visual showcase doesn't repeat door.label, and hint isn't duplicated
        // below non-empty detailBody.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('calendar-detail-today-stage')),
            matching: find.text(todayEarnableDoor.label),
          ),
          findsNothing,
        );
        expect(find.text(todayEarnableDoor.hint!), findsNothing);

        // Today collected sheet: no HEUTE chip alongside Heute geschafft.
        final collectedCalendar = StageCalendar.fromJson(
          _sampleCalendarJson(totalDays: 10, todayDay: 6, todayCollected: true),
        )!;
        final todayCollectedDoor = collectedCalendar.doors[5];
        await _pumpFramed(
          tester,
          Scaffold(
            body: StageCalendarDetailSheet(
              calendar: collectedCalendar,
              door: todayCollectedDoor,
              controller: controller,
              wardrobe: wardrobe,
              onOpenFigure: (_) {},
            ),
          ),
          size: const Size(390, 844),
        );
        expect(tester.takeException(), isNull);
        expect(find.textContaining('HEUTE'), findsNothing);
        expect(find.text('Heute geschafft'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('calendar-detail-figure-name')),
          findsOneWidget,
        );

        // Collected door whose detailTitle equals displayName does not duplicate
        // the figure headline in metadata.
        final matchingTitleJson = _sampleCalendarJson(
          totalDays: 4,
          todayDay: 3,
        );
        final matchingDoors = (matchingTitleJson['doors'] as List)
            .cast<Map<String, Object?>>();
        matchingDoors[0]['detailTitle'] = 'Elena als Johanna · Ritterin';
        final matchingCalendar = StageCalendar.fromJson(matchingTitleJson)!;
        await _pumpFramed(
          tester,
          Scaffold(
            body: StageCalendarDetailSheet(
              calendar: matchingCalendar,
              door: matchingCalendar.doors[0],
              controller: controller,
              wardrobe: wardrobe,
              onOpenFigure: (_) {},
            ),
          ),
          size: const Size(390, 844),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('Elena als Johanna · Ritterin'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('calendar-detail-figure-name')),
          findsNothing,
        );

        // Missed & future locked sheets: no repeated label/status in showcase,
        // and no duplicated hint beneath non-empty detailBody.
        for (final (doorIndex, stageKey) in const [
          (1, 'calendar-detail-missed-stage'),
          (7, 'calendar-detail-locked-stage'),
        ]) {
          final door = earnableCalendar.doors[doorIndex];
          await _pumpFramed(
            tester,
            Scaffold(
              body: StageCalendarDetailSheet(
                calendar: earnableCalendar,
                door: door,
                controller: controller,
                wardrobe: wardrobe,
                onOpenRules: () {},
              ),
            ),
            size: const Size(390, 844),
          );
          expect(tester.takeException(), isNull);
          expect(
            find.descendant(
              of: find.byKey(ValueKey(stageKey)),
              matching: find.textContaining(door.label),
            ),
            findsNothing,
          );
          expect(find.text(door.hint!), findsNothing);
        }
      },
    );

    testWidgets(
      'large text scales (1.45x and 1.8x) render overflow-free on 390x844 and 360x780 across screen, entry card, and detail sheet',
      (tester) async {
        final controller = await _signedInController();
        final wardrobe = _sampleWardrobe();
        final earnableCalendar = StageCalendar.fromJson(
          _sampleCalendarJson(
            totalDays: 12,
            todayDay: 6,
            todayCollected: false,
          ),
        )!;
        final collectedCalendar = StageCalendar.fromJson(
          _sampleCalendarJson(totalDays: 12, todayDay: 6, todayCollected: true),
        )!;
        final endedCalendar = StageCalendar.fromJson(
          _sampleCalendarJson(totalDays: 12, todayDay: 6, ended: true),
        )!;

        for (final size in const [Size(390, 844), Size(360, 780)]) {
          for (final textScale in const [1.45, 1.8]) {
            for (final calendar in [
              earnableCalendar,
              collectedCalendar,
              endedCalendar,
            ]) {
              // Full calendar screen + scroll check.
              await _pumpFramed(
                tester,
                StageCalendarScreen(
                  calendar: calendar,
                  controller: controller,
                  wardrobe: wardrobe,
                  onOpenMissions: () {},
                  onOpenFigure: (_) {},
                  onOpenRules: () {},
                ),
                size: size,
                brightness: textScale == 1.8
                    ? Brightness.dark
                    : Brightness.light,
                textScale: textScale,
              );
              expect(tester.takeException(), isNull);
              await tester.drag(
                find.byKey(const ValueKey('stage-calendar-scroll')),
                const Offset(0, -400),
              );
              await tester.pump();
              expect(tester.takeException(), isNull);

              // The card of the menu, light and dark.
              for (final brightness in Brightness.values) {
                final own = await _signedInController();
                await _pumpFramed(
                  tester,
                  _entry(own, calendar),
                  size: size,
                  brightness: brightness,
                  textScale: textScale,
                );
                expect(_entryCard, findsOneWidget);
                expect(tester.takeException(), isNull);
                await tester.pumpWidget(const SizedBox());
              }
            }

            // Detail sheet across all 5 door states.
            for (final (calendar, door) in [
              (earnableCalendar, earnableCalendar.doors[0]), // collected
              (earnableCalendar, earnableCalendar.doors[1]), // missed
              (earnableCalendar, earnableCalendar.doors[5]), // today_earnable
              (earnableCalendar, earnableCalendar.doors[7]), // future_locked
              (
                collectedCalendar,
                collectedCalendar.doors[5],
              ), // today_collected
            ]) {
              await _pumpFramed(
                tester,
                Scaffold(
                  body: StageCalendarDetailSheet(
                    calendar: calendar,
                    door: door,
                    controller: controller,
                    wardrobe: wardrobe,
                    onOpenMissions: () {},
                    onOpenFigure: (_) {},
                    onOpenRules: () {},
                  ),
                ),
                size: size,
                brightness: textScale == 1.8
                    ? Brightness.dark
                    : Brightness.light,
                textScale: textScale,
              );
              expect(tester.takeException(), isNull);
            }
          }
        }
      },
    );
  });

  group('measured', () {
    setUpAll(loadRoboto);

    for (final (state, todayCollected, ended) in const [
      ('open', false, false),
      ('collected', true, false),
      ('ended', false, true),
    ]) {
      testPage('the card of the $state calendar', (tester, brightness) async {
        final controller = await _signedInController();
        await tester.pumpWidget(
          stageApp(
            _entry(
              controller,
              StageCalendar.fromJson(
                _sampleCalendarJson(
                  todayCollected: todayCollected,
                  ended: ended,
                ),
              )!,
            ),
            brightness: brightness,
          ),
        );
        // The missions below it still start on the first screen.
        if (tester.view.physicalSize.width == 390) {
          expect(tester.getSize(_entryCard).height, lessThanOrEqualTo(150));
        }
        return () {};
      });
    }

    for (final ended in [false, true]) {
      testPage('the ${ended ? 'ended' : 'running'} calendar', (
        tester,
        brightness,
      ) async {
        final controller = await _signedInController();
        await tester.pumpWidget(
          stageApp(
            StageCalendarScreen(
              calendar: StageCalendar.fromJson(
                _sampleCalendarJson(ended: ended),
              )!,
              controller: controller,
              wardrobe: _sampleWardrobe(),
              onOpenMissions: () {},
              onOpenFigure: (_) {},
              onOpenRules: () {},
            ),
            brightness: brightness,
          ),
        );
        return () {};
      });
    }
  });
}

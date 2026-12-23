import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/games/data/wardrobe_api.dart';
import 'package:theater_app/features/games/domain/crate_reel.dart';
import 'package:theater_app/features/games/domain/stage_runner.dart';
import 'package:theater_app/features/games/ui/crate_opening.dart';
import 'package:theater_app/features/games/ui/figure_detail.dart';
import 'package:theater_app/features/games/ui/runner_menu.dart' show RunnerBar;
import 'package:theater_app/features/games/ui/stage_runner_art.dart';
import 'package:theater_app/features/games/ui/stage_runner_look.dart';
import 'package:theater_app/features/games/ui/stage_runner_screen.dart'
    show StageRunnerScreen;
import 'package:theater_app/features/games/ui/stage_runner_sound.dart';
import 'package:theater_app/features/games/ui/wardrobe_cards.dart';
import 'package:theater_app/features/games/ui/wardrobe_screen.dart';

import 'app_controller_test.dart'
    show TestServer, fixedNow, jsonResponse, signIn;
import 'until.dart';
import 'wardrobe_tester.dart';

/// Records what would sound.
class _Sound implements RunnerSound {
  final played = <RunnerSfx>[];
  final _enabled = ValueNotifier(true);
  @override
  ValueListenable<bool> get enabled => _enabled;
  @override
  void setEnabled(bool on) => _enabled.value = on;
  @override
  void prepare() {}
  @override
  void play(RunnerSfx sfx) => played.add(sfx);
  @override
  void startMusic() {}
  @override
  void stopMusic() {}
  @override
  void dispose() => _enabled.dispose();
}

JsonMap _item(
  String id,
  String kind,
  String name,
  Object rarity, {
  bool isDefault = false,
  JsonMap extra = const {},
}) => {
  'id': id,
  'kind': kind,
  'name': name,
  'rarity': rarity is List ? rarity.first : rarity,
  'rarities': rarity is List ? rarity : [rarity],
  if (isDefault) 'default': true,
  ...extra,
};

/// A wardrobe as the server sends it.
JsonMap _wardrobeJson({
  List<String> owned = const [],
  JsonMap selected = const {},
  int meters = 2900,
  int crates = 1,
  List<String> locked = const ['legacy'],
  JsonMap? stats,
  JsonMap progress = const {},
}) => {
  'progress': {
    'meters': meters,
    'earned': 1,
    'opened': 1 - crates,
    'crates': crates,
    'previousAt': 2000,
    'nextAt': 4100,
    'poolSize': 4,
    'complete': false,
    ...progress,
  },
  'catalog': {
    'kinds': ['character', 'backdrop', 'obstacles', 'fx'],
    'rarities': [
      {'id': 'hellblau', 'name': 'Hellblau', 'color': '#5E98D9', 'weight': 45},
      {'id': 'technik', 'name': 'Technik', 'color': '#2FBF71', 'weight': 14},
      {
        'id': 'legacy',
        'name': 'Legacy',
        'color': '#A47A4B',
        'weight': 8,
        'style': 'antique',
        'hint': 'Sammle alle hellblauen Figuren',
      },
      {'id': 'gold', 'name': 'Gold', 'color': '#E4AE39', 'weight': 1.5},
    ],
    'departments': [
      {'id': 'buehne', 'name': 'Bühne', 'icon': 'stage'},
    ],
    'items': [
      _item('c0', 'character', 'Engel Logge', 'hellblau', isDefault: true),
      _item('b0', 'backdrop', 'Bühnenwand', 'hellblau', isDefault: true),
      _item('o0', 'obstacles', 'Requisitenlager', 'hellblau', isDefault: true),
      _item('f0', 'fx', 'Ohne Effekt', 'hellblau', isDefault: true),
      _item(
        'maren',
        'character',
        'Maren',
        ['technik', 'hellblau'],
        extra: {
          'label': 'Bühnentechnik · Ensemble',
          'departments': ['buehne'],
          'placeholder': true,
          'tint': {'hue': 120},
        },
      ),
      _item(
        'elena',
        'character',
        'Elena',
        'gold',
        extra: {'rarityReason': '152 Textstellen', 'placeholder': true},
      ),
      _item('anton', 'character', 'Anton', 'legacy'),
      _item(
        'funken',
        'fx',
        'Funkenflug',
        'hellblau',
        extra: {
          'effect': {
            'trail': 'sparkle',
            'colors': ['#FFD86B'],
          },
        },
      ),
    ],
  },
  'lockedRarities': locked,
  'owned': ['c0', 'b0', 'o0', 'f0', ...owned],
  'selected': {
    'character': 'c0',
    'backdrop': 'b0',
    'obstacles': 'o0',
    'fx': 'f0',
    ...selected,
  },
  'stats':
      stats ??
      {
        'rounds': 12,
        'best': 830,
        'meters': meters,
        'creditedMeters': 300,
        'deaths': [
          {'kind': 'lamp', 'count': 2},
          {'kind': 'crate', 'count': 5},
        ],
        'unknown': 1,
        'untracked': 4,
      },
};

String _path(http.Request request) =>
    request.url.path.replaceFirst(RegExp(r'/$'), '');

Future<AppController> _signedIn(
  WidgetTester tester,
  Future<http.Response>? Function(http.Request) handle, {
  List<String> features = const ['stageRunner', 'runnerUnlocks'],
}) async {
  final server = TestServer();
  server.data['capabilities'] = {'features': features};
  server.override = handle;
  final controller = server.controller();
  addTearDown(controller.dispose);
  await signIn(controller);
  return controller;
}

Future<void> _pump(WidgetTester tester, Widget home) async {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(theme: StageTheme.build(Brightness.light), home: home),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  setUpAll(() => initializeDateFormatting('de'));
  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUp(WardrobePictures.clear);

  group('ready crates', () {
    const features = [
      'stageRunner',
      'runnerUnlocks',
      'runnerDupes',
      'runnerMissions',
      'runnerEnsemble',
      'runnerEventCrates',
      'runnerPackGoals',
    ];
    JsonMap rewards({bool available = true}) =>
        _wardrobeJson(
          crates: available ? 1 : 0,
          progress: {
            'missionCrates': available ? 2 : 0,
            'ensembleCrates': available ? 1 : 0,
          },
        )..addAll({
          'ensemble': {
            'meters': 12000,
            'next': {'km': 20, 'name': 'Nächstes Ziel'},
            'crates': available ? 1 : 0,
          },
          'eventCrates': [
            if (available) {'eventId': 'probe', 'title': 'Probe Akt 2'},
          ],
          'packGoals': [
            {
              'releaseId': 'freiheit',
              'name': 'Traum von Freiheit',
              'reached': true,
              'crates': available ? 3 : 0,
            },
          ],
        });

    Future<List<JsonMap>> open(
      WidgetTester tester, {
      bool available = true,
      bool complete = false,
      List<String> supported = features,
    }) async {
      final bodies = <JsonMap>[];
      final json = rewards(available: available);
      if (complete) (json['progress'] as Map)['complete'] = true;
      final controller = await _signedIn(tester, (request) {
        final path = _path(request);
        if (path.endsWith('/wardrobe')) {
          return Future.value(jsonResponse(json));
        }
        if (path.endsWith('/crates')) {
          bodies.add(jsonMap(jsonDecode(request.body)));
          return Future.value(
            jsonResponse({'error': 'Test der Kistenart'}, 409),
          );
        }
        return null;
      }, features: supported);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: StageTheme.build(Brightness.light),
          home: WardrobeScreen(controller: controller, sound: _Sound()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('wardrobe-tab-crates')));
      await tester.pumpAndSettle();
      return bodies;
    }

    testWidgets('missions and ensemble rewards are visible above all details', (
      tester,
    ) async {
      await open(tester);
      final ready = find.byKey(const ValueKey('wardrobe-ready-crates'));
      expect(ready, findsOneWidget);
      for (final id in [
        'mission',
        'ensemble',
        'own',
        'event-probe',
        'pack-freiheit',
      ]) {
        expect(
          find.byKey(ValueKey('wardrobe-ready-$id')).hitTestable(),
          findsOneWidget,
        );
      }
      expect(find.text('Missionskiste öffnen (2)'), findsOneWidget);
      expect(
        find.text('Set-Kiste öffnen: Traum von Freiheit (3)'),
        findsOneWidget,
      );
      // No mission or ensemble section has to be unfolded to reach a crate.
      expect(find.byKey(const ValueKey('runner-missions')), findsNothing);
      expect(find.byKey(const ValueKey('ensemble-card')), findsNothing);
      expect(tester.getTopLeft(ready).dy, lessThan(170));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    for (final (id, body) in <(String, JsonMap)>[
      ('mission', {'dupes': true, 'crate': 'mission'}),
      ('ensemble', {'dupes': true, 'crate': 'ensemble'}),
      ('own', {'dupes': true}),
      ('event-probe', {'dupes': true, 'crate': 'event', 'eventId': 'probe'}),
      ('pack-freiheit', {'dupes': true, 'crate': 'pack', 'packId': 'freiheit'}),
    ]) {
      testWidgets('the visible $id action opens the correct crate', (
        tester,
      ) async {
        final bodies = await open(tester);
        await tester.tap(find.byKey(ValueKey('wardrobe-ready-$id')));
        await tester.pumpAndSettle();
        expect(bodies, [body]);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }

    testWidgets('without available crates there is no empty rewards block', (
      tester,
    ) async {
      await open(tester, available: false);
      expect(find.byKey(const ValueKey('wardrobe-ready-crates')), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a complete collection without duplicates: its own crates '
        'stay shut and are not counted as waiting', (tester) async {
      await open(
        tester,
        complete: true,
        supported: const ['stageRunner', 'runnerUnlocks', 'runnerMissions'],
      );
      final ready = find.byKey(const ValueKey('wardrobe-ready-crates'));
      expect(find.byKey(const ValueKey('wardrobe-ready-own')), findsNothing);
      // The two mission crates, as many as the buttons open.
      expect(
        find.byKey(const ValueKey('wardrobe-ready-mission')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: ready, matching: find.text('Bereit zum Öffnen 2')),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp('^Kisten, 2 wartend')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());

      // Only own crates: nothing waits, nothing leads there.
      await open(
        tester,
        complete: true,
        supported: const ['stageRunner', 'runnerUnlocks'],
      );
      expect(ready, findsNothing);
      expect(
        find.bySemanticsLabel(RegExp('^Kisten, 0 wartend')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('wardrobe-tab-collection')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('wardrobe-summary-crates')),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('unsupported rewards stay hidden', (tester) async {
      await open(tester, supported: const ['stageRunner', 'runnerUnlocks']);
      expect(find.byKey(const ValueKey('wardrobe-ready-own')), findsOneWidget);
      for (final id in [
        'mission',
        'ensemble',
        'event-probe',
        'pack-freiheit',
      ]) {
        expect(find.byKey(ValueKey('wardrobe-ready-$id')), findsNothing);
      }
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('reel', () {
    test('starts fast, brakes long, slides past and settles on the card', () {
      final reel = CrateReel(winner: 48, landing: .3);
      expect(reel.position(0), 0);
      // Most of the way is covered early, the rest takes long.
      expect(reel.position(1), greaterThan(48 * .5));
      expect(reel.position(reel.duration * .5), greaterThan(45));
      var last = 0.0, peak = 0.0;
      for (
        var t = 0.0;
        t <= reel.duration * (1 - CrateReel.settleShare);
        t += .01
      ) {
        final p = reel.position(t);
        expect(p, greaterThanOrEqualTo(last - 1e-9));
        last = p;
        peak = max(peak, p);
      }
      // Past the stop, by a little …
      expect(peak, closeTo(reel.stop + CrateReel.overshoot, .01));
      // … and back to rest on the won card.
      expect(reel.position(reel.duration), reel.stop);
      expect(reel.cardAt(reel.duration), 48);
      expect(reel.done(reel.duration), isTrue);
    });

    test('lands somewhere on the won card, never on a neighbour', () {
      final random = Random(1);
      for (var i = 0; i < 200; i++) {
        final reel = CrateReel(winner: 10, random: random);
        expect(reel.landing.abs(), lessThanOrEqualTo(.35));
        expect(reel.cardAt(reel.duration), 10);
      }
    });
  });

  group('wardrobe data', () {
    test(
      'hybrids, labels, locks, counter and chances come from the server',
      () {
        final w = Wardrobe.fromJson(_wardrobeJson(owned: ['maren']));
        final maren = w.catalog.item('maren')!;
        expect(w.catalog.raritiesOf(maren).map((r) => r.name), [
          'Technik',
          'Hellblau',
        ]);
        expect(w.catalog.labelOf(maren), 'Bühnentechnik · Ensemble');
        expect(w.collected, 1);
        expect(w.collectible, 4);
        expect(
          w.lockHint(w.catalog.item('anton')!),
          'Sammle alle hellblauen Figuren',
        );
        expect(w.lockHint(w.catalog.item('elena')!), isNull);
        expect(w.progress.remaining, 1200);
        expect(w.progress.fraction, closeTo(900 / 2100, 1e-9));
        final gold = w.catalog.rarities.last;
        // Locked legacy does not count: 1.5 of 45 + 14 + 1.5.
        expect(
          w.catalog.chance(gold, w.lockedRarities),
          closeTo(1.5 / 60.5, 1e-9),
        );
        expect(w.stats.deaths.first, (ObstacleKind.crate, 5));
        expect(
          nextCrateText(w.progress),
          'noch 1.200 m bis zur nächsten Kiste',
        );
        expect(metersText(12345), '12.345 m');
      },
    );

    test('a hue of zero changes nothing; a turn keeps grey grey', () {
      expect(tintFilter(const WardrobeTint()), isNull);
      final m = tintMatrix(const WardrobeTint(hue: 120));
      // Each row sums to one: grey stays grey.
      for (var r = 0; r < 3; r++) {
        expect(m[r * 5] + m[r * 5 + 1] + m[r * 5 + 2], closeTo(1, 1e-9));
      }
      final dark = tintMatrix(const WardrobeTint(brightness: .5));
      expect(dark[0], closeTo(.5, 1e-9));
    });
  });

  group('costumes in the game', () {
    test('only the poses come from the character, pickups stay', () async {
      final atlas = await createTestImage(width: 1124, height: 577);
      final other = await createTestImage(width: 1124, height: 577);
      final backdrop = await createTestImage(width: 64, height: 32);
      final base = RunnerArt.test(atlas, backdrop);
      final dressed = base.dressed(
        runner: other,
        harness: {RunnerSprite.fly: const ui.Offset(1, 2)},
      );
      expect(dressed.imageOf(RunnerSprite.cheer), other);
      expect(dressed.imageOf(RunnerSprite.crate), atlas);
      expect(dressed.imageOf(RunnerSprite.rose), atlas);
      expect(dressed.harnessOf(RunnerSprite.fly), const ui.Offset(1, 2));
      expect(dressed.harnessOf(RunnerSprite.cheer), RunnerSprite.cheer.harness);
      // Without its own atlas a costume keeps the default wire points.
      expect(
        base
            .dressed(harness: {RunnerSprite.fly: const ui.Offset(1, 2)})
            .harnessOf(RunnerSprite.fly),
        RunnerSprite.fly.harness,
      );
    });

    test('a missing picture falls back to the tinted default art', () async {
      WardrobePictures.retryDelay = Duration.zero;
      addTearDown(
        () => WardrobePictures.retryDelay = const Duration(seconds: 1),
      );
      var asked = 0;
      final server = TestServer();
      server.data['capabilities'] = {
        'features': ['stageRunner', 'runnerUnlocks'],
      };
      server.override = (request) {
        if (!_path(request).contains('/games/runner/skins/')) return null;
        asked++;
        return Future.value(http.Response('', 404));
      };
      final controller = server.controller();
      addTearDown(controller.dispose);
      await signIn(controller);
      {
        final atlas = await createTestImage(width: 1124, height: 577);
        final backdrop = await createTestImage(width: 64, height: 32);
        final base = RunnerArt.test(atlas, backdrop);
        final json = _wardrobeJson(
          owned: ['maren', 'funken'],
          selected: {'character': 'maren', 'fx': 'funken'},
        );
        // Maren gets a picture that the server does not have.
        final items = jsonList(jsonMap(json['catalog'])['items']);
        (items[4] as Map)['image'] = '/games/runner/skins/character-maren.webp';
        final dressed = await dressArt(
          base,
          Wardrobe.fromJson(json),
          controller,
        );
        expect(dressed.imageOf(RunnerSprite.cheer), atlas);
        expect(asked, 2, reason: 'asked once more before falling back');
        expect(dressed.runnerPaint.colorFilter, isNotNull);
        expect(dressed.obstaclePaint.colorFilter, isNull);
        expect(dressed.effect?.trail, 'sparkle');
      }
    });

    test('a worn atlas is fetched once and replaces the poses', () async {
      final own = await createTestImage(width: 1124, height: 577);
      final png = (await own.toByteData(format: ui.ImageByteFormat.png))!;
      var fetched = 0;
      final server = TestServer();
      server.data['capabilities'] = {
        'features': ['stageRunner', 'runnerUnlocks'],
      };
      server.override = (request) {
        if (!_path(request).contains('/games/runner/skins/')) return null;
        fetched++;
        return Future.value(
          http.Response.bytes(
            png.buffer.asUint8List(),
            200,
            headers: {'content-type': 'image/png'},
          ),
        );
      };
      final controller = server.controller();
      addTearDown(controller.dispose);
      await signIn(controller);
      final atlas = await createTestImage(width: 1124, height: 577);
      final backdrop = await createTestImage(width: 64, height: 32);
      final json = _wardrobeJson(
        owned: ['maren'],
        selected: {'character': 'maren'},
      );
      final items = jsonList(jsonMap(json['catalog'])['items']);
      (items[4] as Map)['image'] =
          '/games/runner/skins/character-maren.webp?v=1';
      (items[4] as Map)['harness'] = {
        'fly': [100, 40],
      };
      final w = Wardrobe.fromJson(json);
      final base = RunnerArt.test(atlas, backdrop);
      final both = await Future.wait([
        dressArt(base, w, controller),
        dressArt(base, w, controller),
      ]);
      expect(fetched, 1);
      final runner = both.first.imageOf(RunnerSprite.cheer);
      expect(runner, isNot(atlas));
      expect(runner.width, 1124);
      expect(both.first.imageOf(RunnerSprite.crate), atlas);
      expect(both.first.harnessOf(RunnerSprite.fly), const ui.Offset(100, 40));
      await dressArt(base, w, controller);
      expect(fetched, 1, reason: 'kept for the session');
    });

    test('a role whose atlas fails once is asked again, not Logge', () async {
      WardrobePictures.retryDelay = Duration.zero;
      addTearDown(
        () => WardrobePictures.retryDelay = const Duration(seconds: 1),
      );
      final own = await createTestImage(width: 1124, height: 577);
      final png = (await own.toByteData(format: ui.ImageByteFormat.png))!;
      final asked = <String>[];
      final server = TestServer();
      server.data['capabilities'] = {
        'features': ['stageRunner', 'runnerUnlocks'],
      };
      server.override = (request) {
        if (!_path(request).contains('/games/runner/skins/')) return null;
        asked.add(_path(request));
        // A dropped connection the first time, the picture the second.
        return Future.value(
          asked.length == 1
              ? http.Response('', 503)
              : http.Response.bytes(
                  png.buffer.asUint8List(),
                  200,
                  headers: {'content-type': 'image/png'},
                ),
        );
      };
      final controller = server.controller();
      addTearDown(controller.dispose);
      await signIn(controller);
      final atlas = await createTestImage(width: 1124, height: 577);
      final backdrop = await createTestImage(width: 64, height: 32);
      final json = _wardrobeJson(
        owned: ['elena'],
        selected: {'character': 'elena'},
      );
      // Elena as Johanna: the role's atlas, not her own.
      final items = jsonList(jsonMap(json['catalog'])['items']);
      (items[5] as Map)
        ..['image'] = '/games/runner/skins/character-elena.webp?v=1'
        ..['variants'] = [
          {
            'id': 'elena--anno',
            'role': 'Johanna',
            'play': 'Anno 1146',
            'year': 2025,
            'image': '/games/runner/skins/character-elena--anno.webp?v=2',
            'harness': {
              'fly': [106, 42],
            },
          },
        ];
      json['variants'] = ['elena--anno'];
      json['selectedVariants'] = {'elena': 'elena--anno'};
      final dressed = await dressArt(
        RunnerArt.test(atlas, backdrop),
        Wardrobe.fromJson(json),
        controller,
      );
      expect(asked, [
        '/api/mobile/v1/games/runner/skins/character-elena--anno.webp',
        '/api/mobile/v1/games/runner/skins/character-elena--anno.webp',
      ]);
      expect(dressed.imageOf(RunnerSprite.cheer), isNot(atlas));
      expect(dressed.harnessOf(RunnerSprite.fly), const ui.Offset(106, 42));
    });

    testWidgets('a card shows the pictures of the role chosen on it', (
      tester,
    ) async {
      final asked = <String>[];
      final controller = await _signedIn(tester, (request) {
        if (!_path(request).contains('/games/runner/skins/')) return null;
        asked.add(_path(request).split('/').last);
        return Future.value(http.Response('', 404));
      });
      const role = WardrobeVariant(
        id: 'elena--anno',
        name: 'Johanna (Anno 1146, 2025)',
        image: '/games/runner/skins/character-elena--anno.webp',
        portrait: '/games/runner/skins/character-elena--anno-portrait.webp',
      );
      const elena = WardrobeItem(
        id: 'elena',
        kind: WardrobeKind.character,
        name: 'Elena',
        rarity: 'gold',
        image: '/games/runner/skins/character-elena.webp',
        portrait: '/games/runner/skins/character-elena-portrait.webp',
        variants: [role],
      );
      Widget card(WardrobeVariant? variant) => Directionality(
        textDirection: TextDirection.ltr,
        child: WardrobeItemArt(
          item: elena.inRole(variant),
          controller: controller,
        ),
      );
      await tester.pumpWidget(card(null));
      await tester.pump();
      await tester.pump();
      expect(asked, contains('character-elena-portrait.webp'));
      // Same figure, other role: its own pictures are fetched.
      await tester.pumpWidget(card(role));
      await tester.pump();
      await tester.pump();
      expect(asked, contains('character-elena--anno-portrait.webp'));
    });

    test('the picture cache keeps by bytes, drops the least used first and '
        'the game decodes a dropped atlas again from its kept file', () async {
      final maxBytes = WardrobePictures.maxBytes;
      addTearDown(() => WardrobePictures.maxBytes = maxBytes);
      final own = await createTestImage(width: 1124, height: 577);
      final png = (await own.toByteData(format: ui.ImageByteFormat.png))!;
      const size = 1124 * 577 * 4;
      // Room for two atlases.
      WardrobePictures.maxBytes = 2 * size + 1000;
      final asked = <String>[];
      final server = TestServer();
      server.data['capabilities'] = {
        'features': ['stageRunner', 'runnerUnlocks'],
      };
      server.override = (request) {
        if (!_path(request).contains('/games/runner/skins/')) return null;
        asked.add(_path(request).split('/').last);
        return Future.value(
          http.Response.bytes(
            png.buffer.asUint8List(),
            200,
            headers: {'content-type': 'image/png'},
          ),
        );
      };
      final controller = server.controller();
      addTearDown(controller.dispose);
      await signIn(controller);
      const a = '/games/runner/skins/a.webp', b = '/games/runner/skins/b.webp';
      const c = '/games/runner/skins/c.webp';
      await WardrobePictures.load(controller, a);
      await WardrobePictures.load(controller, b);
      // Used again: b is now the least used one.
      expect(WardrobePictures.cached(a), isNotNull);
      await WardrobePictures.load(controller, c);
      expect(WardrobePictures.cached(b), isNull);
      expect(WardrobePictures.cached(a), isNotNull);
      expect(WardrobePictures.cached(c), isNotNull);
      expect(WardrobePictures.bytes, 2 * size);

      // Maren's atlas was dropped: the game decodes it again instead of
      // dressing her as Engel Logge, from the file kept from before.
      final atlas = await createTestImage(width: 1124, height: 577);
      final backdrop = await createTestImage(width: 64, height: 32);
      final json = _wardrobeJson(
        owned: ['maren'],
        selected: {'character': 'maren'},
      );
      final items = jsonList(jsonMap(json['catalog'])['items']);
      (items[4] as Map)['image'] = b;
      final dressed = await dressArt(
        RunnerArt.test(atlas, backdrop),
        Wardrobe.fromJson(json),
        controller,
      );
      expect(asked, ['a.webp', 'b.webp', 'c.webp']);
      expect(dressed.imageOf(RunnerSprite.cheer), isNot(atlas));
      expect(dressed.runnerPaint.colorFilter, isNotNull, reason: 'her tint');
      expect(WardrobePictures.cached(b), isNotNull);
    });

    test('dropped pictures come back without the server while their files '
        'fit; a failed one is not asked for on every rebuild', () async {
      final (maxBytes, maxFiles) = (
        WardrobePictures.maxBytes,
        WardrobePictures.maxFileBytes,
      );
      final pause = WardrobePictures.failurePause;
      addTearDown(() {
        WardrobePictures.maxBytes = maxBytes;
        WardrobePictures.maxFileBytes = maxFiles;
        WardrobePictures.failurePause = pause;
      });
      final portrait = await createTestImage(width: 64, height: 64);
      final png = (await portrait.toByteData(
        format: ui.ImageByteFormat.png,
      ))!.buffer.asUint8List();
      // A long wardrobe: decoded, only one portrait fits; as files, two.
      WardrobePictures.maxBytes = 64 * 64 * 4;
      WardrobePictures.maxFileBytes = 2 * png.length;
      final asked = <String>[];
      final server = TestServer();
      server.data['capabilities'] = {
        'features': ['stageRunner', 'runnerUnlocks'],
      };
      server.override = (request) {
        if (!_path(request).contains('/games/runner/skins/')) return null;
        final name = _path(request).split('/').last;
        asked.add(name);
        return Future.value(
          name == 'gone.webp'
              ? http.Response('', 404)
              : http.Response.bytes(
                  png,
                  200,
                  headers: {'content-type': 'image/png'},
                ),
        );
      };
      final controller = server.controller();
      addTearDown(controller.dispose);
      await signIn(controller);
      const a = '/games/runner/skins/a.webp', b = '/games/runner/skins/b.webp';
      const c = '/games/runner/skins/c.webp';
      // Scrolled down and up again: a and b are decoded anew, not fetched.
      for (final path in [a, b, a, b, a]) {
        expect(await WardrobePictures.load(controller, path), isNotNull);
      }
      expect(asked, ['a.webp', 'b.webp']);
      expect(WardrobePictures.fileBytes, 2 * png.length);
      // A third file drops the least used one (b); only that is asked
      // for again.
      await WardrobePictures.load(controller, c);
      await WardrobePictures.load(controller, a);
      await WardrobePictures.load(controller, b);
      expect(asked, ['a.webp', 'b.webp', 'c.webp', 'b.webp']);
      expect(WardrobePictures.fileBytes, 2 * png.length);

      // A missing picture: a card rebuilding without it does not ask again
      // and again; after the pause it is tried anew.
      const gone = '/games/runner/skins/gone.webp';
      asked.clear();
      for (var i = 0; i < 5; i++) {
        expect(await WardrobePictures.load(controller, gone), isNull);
      }
      expect(asked, ['gone.webp']);
      WardrobePictures.failurePause = Duration.zero;
      expect(await WardrobePictures.load(controller, gone), isNull);
      expect(asked, ['gone.webp', 'gone.webp']);
    });

    test(
      'a card waits on a neutral placeholder, never on Engel Logge',
      () async {
        final atlas = await createTestImage(width: 1124, height: 577);
        final backdrop = await createTestImage(width: 64, height: 32);
        final base = RunnerArt.test(atlas, backdrop);
        const elena = WardrobeItem(
          id: 'elena',
          kind: WardrobeKind.character,
          name: 'Elena',
          rarity: 'gold',
          image: '/games/runner/skins/character-elena.webp',
          portrait: '/games/runner/skins/character-elena-portrait.webp',
        );
        const rect = Rect.fromLTWH(0, 0, 120, 150);
        // Her pictures are not there (yet, or dropped): a placeholder.
        final waiting = _DrawnImages();
        paintItemArt(waiting, rect, elena, base);
        expect(waiting.images, isEmpty);
        expect(waiting.rrects, hasLength(1));
        // Once held, her portrait.
        final portrait = await createTestImage(width: 512, height: 512);
        final shown = _DrawnImages();
        paintItemArt(shown, rect, elena, base, portrait: portrait);
        expect(shown.images, [portrait]);
        // A stand-in without pictures keeps the default art in its tint.
        final standIn = _DrawnImages();
        paintItemArt(
          standIn,
          rect,
          const WardrobeItem(
            id: 'maren',
            kind: WardrobeKind.character,
            name: 'Maren',
            rarity: 'technik',
            placeholder: true,
          ),
          base,
        );
        expect(standIn.images, [atlas]);
      },
    );

    testWidgets('a card keeps its picture when the cache drops it', (
      tester,
    ) async {
      final png = (await tester.runAsync(() async {
        final image = await createTestImage(width: 512, height: 512);
        return image.toByteData(format: ui.ImageByteFormat.png);
      }))!;
      var fetched = 0;
      final controller = await _signedIn(tester, (request) {
        if (!_path(request).contains('/games/runner/skins/')) return null;
        fetched++;
        return Future.value(
          http.Response.bytes(
            png.buffer.asUint8List(),
            200,
            headers: {'content-type': 'image/png'},
          ),
        );
      });
      const elena = WardrobeItem(
        id: 'elena',
        kind: WardrobeKind.character,
        name: 'Elena',
        rarity: 'gold',
        portrait: '/games/runner/skins/character-elena-portrait.webp',
      );
      final portrait = await tester.runAsync(
        () => WardrobePictures.load(controller, elena.portrait),
      );
      expect(portrait, isNotNull);
      Widget card() => Directionality(
        textDirection: TextDirection.ltr,
        child: WardrobeItemArt(item: elena, controller: controller),
      );
      ui.Image? drawn() {
        final paint = tester.widget<CustomPaint>(
          find.descendant(
            of: find.byType(WardrobeItemArt),
            matching: find.byType(CustomPaint),
          ),
        );
        final canvas = _DrawnImages();
        paint.painter!.paint(canvas, const Size(120, 150));
        return canvas.images.firstOrNull;
      }

      await tester.pumpWidget(card());
      expect(drawn(), portrait);
      // Many other pictures later the cache has dropped hers; a rebuild
      // still shows her.
      WardrobePictures.clear();
      await tester.pumpWidget(card());
      expect(drawn(), portrait);
      expect(fetched, 1);
    });

    Future<RunnerArt> loadStage(String id) async {
      const source = 'server/src/wardrobe';
      final catalog = jsonDecode(
        File('$source/catalog.json').readAsStringSync(),
      );
      final stage = Map<String, dynamic>.from(
        catalog['items'].firstWhere((e) => e['id'] == id),
      );
      for (final key in ['image', 'obstacles', 'collectibles']) {
        final name = stage[key];
        final path = '/games/runner/skins/$name';
        WardrobePictures.keepFileForTest(
          path,
          File('$source/images/$name').readAsBytesSync(),
        );
        stage[key] = path;
      }
      final controller = TestServer().controller();
      addTearDown(controller.dispose);
      final atlas = await createTestImage(width: 1124, height: 577);
      final wall = await createTestImage(width: 64, height: 32);
      addTearDown(atlas.dispose);
      addTearDown(wall.dispose);
      final art = await loadRunnerLook(
        RunnerArt.test(atlas, wall),
        controller,
        backdrop: WardrobeItem.fromJson(stage),
      );
      expect(art.backdrop, isNot(wall));
      expect(art.ownScenery, isTrue);
      expect(art.ownTruss, isTrue);
      expect(art.pickupAtlas, isNot(atlas));
      return art;
    }

    test(
      'Traum von Freiheit loads the harbour, sail and pirate loot',
      () async {
        final art = await loadStage('backdrop.freiheit');
        expect(art.pickupNames, {
          PickupKind.rose: 'Rumflasche',
          PickupKind.mask: 'Goldmünze',
          PickupKind.star: 'Piratentotenkopf',
        });
        final lines = art.crashLines(tall: false);
        expect(lines[ObstacleKind.crate], contains('Bühnenkanone'));
        expect(lines[ObstacleKind.pile], contains('Truhen'));
        expect(lines[ObstacleKind.drum], contains('Steuerrad'));
        expect(lines[ObstacleKind.lamp], contains('Schiffslaterne'));
        expect(lines[ObstacleKind.truss], contains('Rah'));
        expect(lines[ObstacleKind.drop], contains('Piratenflagge'));
        expect(
          art.crashLines(tall: true)[ObstacleKind.crate],
          contains('Palmen'),
        );
      },
    );

    test(
      'Falkenstein loads the bar passage, bench and theatre pickups',
      () async {
        final art = await loadStage('backdrop.falkenstein');
        expect(art.pickupNames, {
          PickupKind.rose: 'Stift',
          PickupKind.mask: 'Drehbuch',
          PickupKind.star: 'Theaterlogo',
        });
        final gap = art.crashLines(tall: false, gap: true);
        expect(gap[ObstacleKind.flat], contains('Theke'));
        expect(gap[ObstacleKind.border], gap[ObstacleKind.flat]);
        expect(
          art.crashLines(tall: true)[ObstacleKind.crate],
          contains('Bett'),
        );
      },
    );

    test(
      'a backdrop brings its obstacles and the colour of its border',
      () async {
        final own = await createTestImage(width: 1124, height: 577);
        final png = (await own.toByteData(format: ui.ImageByteFormat.png))!;
        final asked = <String>[];
        final server = TestServer();
        server.data['capabilities'] = {
          'features': ['stageRunner', 'runnerUnlocks'],
        };
        server.override = (request) {
          if (!_path(request).contains('/games/runner/skins/')) return null;
          asked.add(_path(request));
          return Future.value(
            http.Response.bytes(
              png.buffer.asUint8List(),
              200,
              headers: {'content-type': 'image/png'},
            ),
          );
        };
        final controller = server.controller();
        addTearDown(controller.dispose);
        await signIn(controller);
        final atlas = await createTestImage(width: 1124, height: 577);
        final backdrop = await createTestImage(width: 64, height: 32);
        final base = RunnerArt.test(atlas, backdrop);
        JsonMap wearing(String? stage) {
          final json = _wardrobeJson(
            owned: ['gruft'],
            selected: {'backdrop': ?stage},
          );
          jsonList(jsonMap(json['catalog'])['items']).add(
            _item(
              'gruft',
              'backdrop',
              'Gruft',
              'hellblau',
              extra: {
                'image': '/games/runner/skins/backdrop-gruft.webp?v=1',
                'obstacles': '/games/runner/skins/obstacles-gruft.webp?v=1',
                'obstacleCrashLines': {
                  'sandbag': 'Der Kronleuchter hatte Vorfahrt.',
                },
                'borderColor': '#3E2A5C',
                'collectibles':
                    '/games/runner/skins/collectibles-gruft.webp?v=1',
                'collectibleNames': {'rose': 'Bonbon', 'star': 'Vollmond'},
              },
            ),
          );
          return json;
        }

        final item = Wardrobe.fromJson(wearing('gruft')).catalog.items.last;
        expect(item.obstacles, '/games/runner/skins/obstacles-gruft.webp?v=1');
        expect(item.borderColor, const Color(0xFF3E2A5C));
        final dressed = await dressArt(
          base,
          Wardrobe.fromJson(wearing('gruft')),
          controller,
        );
        expect(asked, contains(contains('obstacles-gruft.webp')));
        expect(dressed.imageOf(RunnerSprite.crate), isNot(atlas));
        expect(dressed.imageOf(RunnerSprite.cheer), atlas);
        expect(dressed.border, const Color(0xFF3E2A5C));
        expect(dressed.obstacleCrashLines, {
          ObstacleKind.sandbag: 'Der Kronleuchter hatte Vorfahrt.',
        });
        // Its collectibles replace rose, mask and star, with their names.
        expect(asked, contains(contains('collectibles-gruft.webp')));
        expect(dressed.imageOf(RunnerSprite.star), isNot(atlas));
        expect(dressed.pickupNames, {
          PickupKind.rose: 'Bonbon',
          PickupKind.star: 'Vollmond',
        });
        // The default stage keeps the game's own obstacles and red border.
        final plain = await dressArt(
          base,
          Wardrobe.fromJson(wearing(null)),
          controller,
        );
        expect(plain.imageOf(RunnerSprite.crate), atlas);
        expect(plain.border, isNull);
        expect(plain.imageOf(RunnerSprite.rose), atlas);
        expect(plain.pickupNames, isEmpty);
        expect(plain.obstacleCrashLines, isEmpty);
        // A failed or wrongly sized obstacle atlas also loses its lines.
        final wrongSize = await createTestImage(width: 64, height: 32);
        final fallback = await dressArt(
          RunnerArt.test(wrongSize, backdrop),
          Wardrobe.fromJson(wearing('gruft')),
          controller,
        );
        expect(fallback.imageOf(RunnerSprite.sandbag), wrongSize);
        expect(fallback.obstacleCrashLines, isEmpty);
        // Older servers send neither; a broken colour is no colour.
        final old = WardrobeItem.fromJson({
          ..._item('b1', 'backdrop', 'Alt', 'hellblau'),
          'borderColor': 'red',
        })!;
        expect(old.obstacles, isNull);
        expect(old.obstacleCrashLines, isEmpty);
        expect(old.borderColor, isNull);
      },
    );

    test('the trail follows a worn effect and stays behind', () {
      final game = StageRunner(random: Random(1))..update(.016);
      final trail = RunnerTrail(random: Random(2));
      for (var i = 0; i < 30; i++) {
        trail.update(1 / 60, game, null);
      }
      expect(trail.life.every((l) => l <= 0), isTrue);
      const style = RunnerEffectStyle('confetti', [Color(0xFFFF0000)]);
      for (var i = 0; i < 30; i++) {
        trail.update(1 / 60, game, style);
      }
      final alive = [
        for (var i = 0; i < RunnerTrail.size; i++)
          if (trail.life[i] > 0) trail.x[i],
      ];
      expect(alive, isNotEmpty);
      expect(alive.every((x) => x < StageRunner.runnerX), isTrue);
    });
  });

  group('screens', () {
    testWidgets('the wardrobe shows crates, the collection and statistics', (
      tester,
    ) async {
      final calls = <String>[];
      final controller = await _signedIn(tester, (request) {
        final path = _path(request);
        if (!path.contains('/games/runner/')) return null;
        calls.add('${request.method} ${path.split('/games/runner/').last}');
        if (path.endsWith('/outfit')) {
          final body = jsonMap(jsonDecode(request.body));
          return Future.value(
            jsonResponse(
              _wardrobeJson(
                owned: ['maren'],
                selected: {'character': body['itemId']},
              ),
            ),
          );
        }
        return Future.value(jsonResponse(_wardrobeJson(owned: ['maren'])));
      });
      await _pump(
        tester,
        WardrobeScreen(controller: controller, sound: _Sound()),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await groupByRarity(tester);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('wardrobe-group-legacy')),
          matching: find.text('Sammle alle hellblauen Figuren'),
        ),
        findsOneWidget,
      );
      // Kinds with nothing to collect but their default stay hidden.
      expect(
        find.byKey(const ValueKey('wardrobe-kind-character')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('wardrobe-kind-fx')), findsOneWidget);
      expect(find.text('Bühnenbilder'), findsNothing);
      expect(find.text('Hindernisse'), findsNothing);
      expect(find.byKey(const ValueKey('wardrobe-o0')), findsNothing);
      expect(find.byKey(const ValueKey('wardrobe-funken')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('wardrobe-kind-fx')));
      await tester.pump();
      expect(find.byKey(const ValueKey('wardrobe-funken')), findsOneWidget);
      expect(find.byKey(const ValueKey('wardrobe-maren')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('wardrobe-kind-character')));
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('wardrobe-tab-crates')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Nächste Kostümkiste'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('wardrobe-ready-own')),
          matching: find.text('Kostümkiste öffnen'),
        ),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const PageStorageKey('wardrobe-crate-details')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        find.text('2.900 m gelaufen · noch 1.200 m bis zur nächsten Kiste'),
        findsOneWidget,
      );
      expect(find.text('Gold: 2,5\u00A0%'), findsOneWidget);
      expect(find.text('Legacy: gesperrt'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('wardrobe-tab-collection')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      await tester.tap(find.byKey(const ValueKey('wardrobe-maren')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Charakter · Technik · Hellblau'), findsNothing);
      expect(find.text('Figur · Technik · Hellblau'), findsOneWidget);
      // An owned figure has a page of its own; wearing it goes back.
      expect(find.byType(FigureDetailPage), findsOneWidget);
      await tester.tap(find.text('Anlegen'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(calls, contains('PUT outfit'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(FigureDetailPage), findsNothing);

      await tester.tap(find.text('Fortschritt'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('1 von 4'), findsOneWidget);
      await scrollProgressTo(tester, find.text('Requisitenkiste'));
      expect(find.text('12'), findsOneWidget);
      expect(find.text('Bestwert'), findsOneWidget);
      expect(find.text('4 frühere Läufe ohne Aufschlüsselung'), findsOneWidget);
      expect(find.text('Unbekannt (ältere App)'), findsOneWidget);
      // Most often first.
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('death-crate'))).dy,
        lessThan(
          tester.getTopLeft(find.byKey(const ValueKey('death-lamp'))).dy,
        ),
      );
      expect(find.text('Requisitenkiste'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a crate rolls, ticks, stops on the won item and dresses', (
      tester,
    ) async {
      final controller = await _signedIn(tester, (_) => null);
      final w = Wardrobe.fromJson(_wardrobeJson());
      final won = w.catalog.item('elena')!;
      final opening = CrateOpening(
        item: won,
        reel: [
          for (var i = 0; i < 56; i++)
            i == 48 ? won : w.catalog.item(i.isEven ? 'maren' : 'funken')!,
        ],
        winnerIndex: 48,
        wardrobe: Wardrobe.fromJson(_wardrobeJson(owned: ['elena'], crates: 0)),
      );
      final sound = _Sound();
      await _pump(
        tester,
        CrateOpeningPage(
          controller: controller,
          wardrobe: w,
          sound: sound,
          open: () async => opening,
          random: Random(4),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const ValueKey('crate-reel')), findsOneWidget);
      for (var i = 0; i < 70; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final ticks = sound.played.where((s) => s == RunnerSfx.tick).length;
      expect(ticks, greaterThan(20));
      expect(ticks, lessThanOrEqualTo(49));
      // Gold is the rarest: the big reveal.
      expect(sound.played.last, RunnerSfx.jackpot);
      expect(find.text('GOLD!'), findsOneWidget);
      expect(find.text('Elena'), findsWidgets);
      expect(find.text('152 Textstellen'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a tap skips to the result without ticking on', (tester) async {
      final controller = await _signedIn(tester, (_) => null);
      final w = Wardrobe.fromJson(_wardrobeJson());
      final won = w.catalog.item('funken')!;
      final sound = _Sound();
      await _pump(
        tester,
        CrateOpeningPage(
          controller: controller,
          wardrobe: w,
          sound: sound,
          open: () async => CrateOpening(
            item: won,
            reel: List.filled(56, won),
            winnerIndex: 48,
            wardrobe: Wardrobe.fromJson(_wardrobeJson(owned: ['funken'])),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      final before = sound.played.length;
      await tester.tapAt(const Offset(400, 200));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(sound.played.length - before, 1);
      expect(sound.played.last, RunnerSfx.reveal);
      expect(find.text('Anlegen'), findsOneWidget);
      expect(find.text('Nächste Kiste (1)'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the previous reveal stops while the next crate opens', (
      tester,
    ) async {
      final controller = await _signedIn(tester, (_) => null);
      final w = Wardrobe.fromJson(_wardrobeJson());
      final won = w.catalog.item('funken')!;
      final opening = CrateOpening(
        item: won,
        reel: List.filled(56, won),
        winnerIndex: 48,
        wardrobe: w,
      );
      final next = Completer<CrateOpening>();
      var requests = 0;
      final sound = _Sound();
      await _pump(
        tester,
        CrateOpeningPage(
          controller: controller,
          wardrobe: w,
          sound: sound,
          open: () => ++requests == 2 ? next.future : Future.value(opening),
          random: Random(4),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tapAt(const Offset(400, 200));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(sound.played.last, RunnerSfx.reveal);

      // Leave before the reveal's pop animation has finished as well.
      await tester.tap(find.text('Nächste Kiste (1)'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(requests, 2);
      // Only the closed crate's wobble still needs frames while loading.
      expect(tester.binding.transientCallbackCount, 1);

      next.completeError(StateError('offline'));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text('Erneut versuchen'), findsOneWidget);
      expect(tester.binding.transientCallbackCount, 0);

      // Retrying must still spin, reveal the same item and restart its glow.
      await tester.tap(find.text('Erneut versuchen'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const ValueKey('crate-reel')), findsOneWidget);
      expect(tester.binding.transientCallbackCount, 1);
      await tester.tapAt(const Offset(400, 200));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(sound.played.where((s) => s == RunnerSfx.reveal), hasLength(2));
      expect(find.text('Anlegen'), findsOneWidget);
      expect(tester.binding.transientCallbackCount, 1);
      await tester.pumpWidget(const SizedBox());
      sound.dispose();
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('after a run the way to the next crate shows', (tester) async {
      JsonMap? submitted;
      final controller = await _signedIn(tester, (request) {
        final path = _path(request);
        if (path.endsWith('/leaderboard')) {
          return Future.value(
            jsonResponse({'players': 0, 'top': [], 'own': null}),
          );
        }
        if (path.endsWith('/wardrobe')) {
          return Future.value(jsonResponse(_wardrobeJson(crates: 0)));
        }
        if (path.endsWith('/rounds')) {
          return Future.value(jsonResponse({'roundId': 'r-1'}));
        }
        if (path.endsWith('/scores')) {
          submitted = jsonMap(jsonDecode(request.body));
          return Future.value(
            jsonResponse({
              'score': submitted!['score'],
              'improved': false,
              'leaderboard': {'players': 0, 'top': [], 'own': null},
              'progress': {
                'meters': 4150,
                'earned': 2,
                'opened': 1,
                'crates': 1,
                'previousAt': 4100,
                'nextAt': 6300,
                'poolSize': 3,
                'complete': false,
                'gained': 250,
                'newCrates': 1,
              },
            }),
          );
        }
        return null;
      });
      final sound = _Sound();
      await _pump(
        tester,
        StageRunnerScreen(
          controller: controller,
          random: Random(3),
          sound: sound,
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const ValueKey('runner-wardrobe')), findsOneWidget);
      await tester.tap(find.text('Vorhang auf'));
      for (
        var i = 0;
        i < 60 * 20 && find.text('Nochmal').evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(const Duration(milliseconds: 100));
      expect(submitted!['meters'], isA<int>());
      expect(submitted!['hitBy'], isA<String>());
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('runner-result-gained')),
          matching: find.text('+250 m'),
        ),
        findsOneWidget,
      );
      expect(find.text('Nächste Kiste: noch 2.150 m'), findsOneWidget);
      expect(find.text('Neue Kostümkiste'), findsOneWidget);
      expect(sound.played, contains(RunnerSfx.reveal));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the intro names the worn character', (tester) async {
      final controller = await _signedIn(tester, (request) {
        final path = _path(request);
        if (path.endsWith('/leaderboard')) {
          return Future.value(
            jsonResponse({'players': 0, 'top': [], 'own': null}),
          );
        }
        if (path.endsWith('/wardrobe')) {
          return Future.value(
            jsonResponse(
              // The story is told until the first run.
              _wardrobeJson(owned: ['maren'], selected: {'character': 'maren'})
                ..['stats'] = {'rounds': 0, 'best': 0, 'meters': 0},
            ),
          );
        }
        return null;
      });
      await _pump(
        tester,
        StageRunnerScreen(controller: controller, sound: _Sound()),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        find.textContaining('Maren hängt zum ersten Mal am Flugseil'),
        findsOneWidget,
      );
      expect(find.textContaining('Engel Logge hängt'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    group('Tagesbonus', () {
      // What a server with the bonus sends, whether or not it announces it.
      final bonusWardrobe = _wardrobeJson(
        crates: 0,
        progress: {'runMeters': 2488, 'bonusMeters': 412, 'bonusOpen': true},
        stats: {'rounds': 5, 'best': 900, 'meters': 2488, 'bonusMeters': 412},
      );
      final runReply = {
        'meters': 4524,
        'earned': 2,
        'opened': 1,
        'crates': 1,
        'previousAt': 4100,
        'nextAt': 6300,
        'poolSize': 3,
        'complete': false,
        'runMeters': 3300,
        'bonusMeters': 1224,
        'bonusOpen': false,
        'gained': 812,
        'bonus': 812,
        'newCrates': 1,
      };
      Future<AppController> server(
        WidgetTester tester,
        List<String> features,
      ) => _signedIn(tester, (request) {
        final path = _path(request);
        if (path.endsWith('/leaderboard')) {
          return Future.value(
            jsonResponse({'players': 0, 'top': [], 'own': null}),
          );
        }
        if (path.endsWith('/wardrobe')) {
          return Future.value(jsonResponse(bonusWardrobe));
        }
        if (path.endsWith('/rounds')) {
          return Future.value(jsonResponse({'roundId': 'r-1'}));
        }
        if (path.endsWith('/scores')) {
          return Future.value(
            jsonResponse({
              'score': 10,
              'improved': false,
              'leaderboard': {'players': 0, 'top': [], 'own': null},
              'progress': runReply,
            }),
          );
        }
        return null;
      }, features: features);

      Future<void> run(WidgetTester tester) async {
        await tester.tap(find.text('Vorhang auf'));
        for (
          var i = 0;
          i < 60 * 20 && find.text('Nochmal').evaluate().isEmpty;
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester.pump(const Duration(milliseconds: 100));
      }

      test('reads the bonus; older servers leave it out', () {
        final p = RunnerProgress.fromJson(runReply);
        expect(
          [p.meters, p.runMeters, p.bonusMeters, p.bonus],
          [4524, 3300, 1224, 812],
        );
        expect(p.bonusOpen, isFalse);
        expect(p.fraction, closeTo(424 / 2200, 1e-9));
        final old = RunnerProgress.fromJson({'meters': 2900, 'gained': 250});
        expect([old.runMeters, old.bonusMeters, old.bonus], [2900, 0, 0]);
        expect(old.bonusOpen, isFalse);
      });

      testWidgets('with the feature: a hint before the run, the bonus after', (
        tester,
      ) async {
        final controller = await server(tester, const [
          'stageRunner',
          'runnerUnlocks',
          'runnerDailyBonus',
        ]);
        await _pump(
          tester,
          StageRunnerScreen(
            controller: controller,
            random: Random(3),
            sound: _Sound(),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));
        final hint = find.byKey(const ValueKey('runner-daily-bonus'));
        expect(hint, findsOneWidget);
        expect(find.bySemanticsLabel(RegExp(dailyBonusHint)), findsOneWidget);
        await run(tester);
        expect(
          find.text('Strecke für die Kisten, erster Lauf doppelt'),
          findsOneWidget,
        );
        expect(find.text('+1.624 m'), findsOneWidget);
        expect(find.text('Nächste Kiste: noch 1.776 m'), findsOneWidget);
        final bar = tester.widget<RunnerBar>(
          find.descendant(
            of: find.byKey(const ValueKey('runner-progress')),
            matching: find.byType(RunnerBar),
          ),
        );
        expect(bar.value, closeTo(424 / 2200, 1e-9));
        // Used up: no more hint after the run.
        expect(hint, findsNothing);
        expect(find.textContaining('zählt noch doppelt'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      });

      testWidgets('without the feature nothing of it shows', (tester) async {
        final controller = await server(tester, const [
          'stageRunner',
          'runnerUnlocks',
        ]);
        await _pump(
          tester,
          StageRunnerScreen(
            controller: controller,
            random: Random(3),
            sound: _Sound(),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));
        final hint = find.byKey(const ValueKey('runner-daily-bonus'));
        expect(hint, findsNothing);
        await run(tester);
        expect(find.text('Strecke für die Kisten'), findsOneWidget);
        expect(find.text('+812 m'), findsOneWidget);
        expect(find.text('Nächste Kiste: noch 1.776 m'), findsOneWidget);
        expect(find.textContaining('doppelt'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      });

      for (final supported in [true, false]) {
        testWidgets(
          'the wardrobe lists the bonus only with the feature ($supported)',
          (tester) async {
            final controller = await server(tester, [
              'stageRunner',
              'runnerUnlocks',
              if (supported) 'runnerDailyBonus',
            ]);
            await _pump(
              tester,
              WardrobeScreen(controller: controller, sound: _Sound()),
            );
            await tester.pump(const Duration(milliseconds: 100));
            await tester.tap(find.byKey(const ValueKey('wardrobe-tab-crates')));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 400));
            await tester.tap(
              find.byKey(const PageStorageKey('wardrobe-crate-details')),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 400));
            expect(
              find.text(
                supported
                    ? '2.488 m gelaufen + 412 m Tagesbonus · noch 1.200 m bis zur nächsten Kiste'
                    : '2.900 m gelaufen · noch 1.200 m bis zur nächsten Kiste',
              ),
              findsOneWidget,
            );
            expect(
              find.byKey(const ValueKey('wardrobe-daily-bonus')),
              supported ? findsOneWidget : findsNothing,
            );
            await tester.tap(find.text('Fortschritt'));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 400));
            // The Gesamtstrecke stays the real metres.
            expect(find.text('2.488 m'), findsOneWidget);
            expect(
              find.text(
                'Tagesbonus gesamt: 412 m · zählt nur für die Kisten (Kistenstrecke 2.900 m).',
              ),
              supported ? findsOneWidget : findsNothing,
            );
            await tester.pumpWidget(const SizedBox());
          },
        );
      }
    });

    testWidgets('without the feature or in the demo there is no wardrobe', (
      tester,
    ) async {
      final controller = await _signedIn(
        tester,
        (_) => null,
        features: const ['stageRunner'],
      );
      expect(wardrobeAvailable(controller), isFalse);
      final demo = AppController(
        localStore: MemoryLocalStore(),
        credentialStore: MemoryCredentialStore(),
        clock: () => fixedNow,
      );
      addTearDown(demo.dispose);
      await demo.startDemo();
      expect(wardrobeAvailable(demo), isFalse);
      await _pump(tester, StageRunnerScreen(controller: demo, sound: _Sound()));
      expect(find.byKey(const ValueKey('runner-wardrobe')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('pictures take turns in the browser', () {
    final webp = File(
      'server/src/wardrobe/images/character-elena-thumb.webp',
    ).readAsBytesSync();

    String path(int i) => '/games/runner/skins/p$i.webp';

    Future<(AppController, ui.Image)> paced(WidgetTester tester) async {
      final image = (await tester.runAsync(
        () => createTestImage(width: 8, height: 8),
      ))!;
      final codec = WardrobePictures.openCodec;
      WardrobePictures.paced = true;
      addTearDown(() {
        WardrobePictures.paced = false;
        WardrobePictures.openCodec = codec;
        WardrobePictures.clear();
      });
      WardrobePictures.openCodec = (_, {width, height}) async => _Codec(image);
      // Kept files: the media cache takes real time, frames do not wait.
      for (var i = 0; i < 5; i++) {
        WardrobePictures.keepFileForTest(path(i), webp);
      }
      return (await _signedIn(tester, (_) => null), image);
    }

    Future<void> settle(WidgetTester tester) async {
      // Without a frame: frames are what hands the pictures out.
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.idle();
      }
    }

    testWidgets('a WebP is decoded once, with the size from its header', (
      tester,
    ) async {
      final (controller, image) = await paced(tester);
      final opened = <(int?, int?)>[];
      WardrobePictures.openCodec = (_, {width, height}) async {
        opened.add((width, height));
        return _Codec(image);
      };
      final load = WardrobePictures.load(controller, path(0));
      final small = WardrobePictures.load(controller, path(1), maxPixels: 100);
      // A little below the file's size: not worth a draw on a canvas.
      final near = WardrobePictures.load(controller, path(2), maxPixels: 300);
      await settle(tester);
      for (var i = 0; i < 3; i++) {
        await tester.pump();
        await settle(tester);
      }
      expect(await Future.wait([load, small, near]), everyElement(isNotNull));
      expect(opened, unorderedEquals([(null, null), (100, 100), (null, null)]));
    });

    testWidgets('at most two decode at the same time', (tester) async {
      final (controller, image) = await paced(tester);
      var running = 0, peak = 0;
      final gates = <Completer<void>>[];
      WardrobePictures.openCodec = (_, {width, height}) async {
        peak = max(peak, ++running);
        final gate = Completer<void>();
        gates.add(gate);
        await gate.future;
        running--;
        return _Codec(image);
      };
      final loads = [
        for (var i = 0; i < 5; i++) WardrobePictures.load(controller, path(i)),
      ];
      await settle(tester);
      expect(gates, hasLength(2));
      for (var opened = 2; opened <= 5; opened++) {
        gates.firstWhere((gate) => !gate.isCompleted).complete();
        await settle(tester);
        expect(gates, hasLength(min(opened + 1, 5)));
      }
      gates.last.complete();
      await settle(tester);
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      expect(await Future.wait(loads), everyElement(isNotNull));
      expect(peak, WardrobePictures.maxDecoding);
    });

    testWidgets('one picture per frame reaches the holders', (tester) async {
      final (controller, _) = await paced(tester);
      var arrived = 0;
      for (var i = 0; i < 4; i++) {
        WardrobePictures.load(controller, path(i)).then((_) => arrived++);
      }
      await settle(tester);
      expect(arrived, 0);
      expect(WardrobePictures.cached(path(0)), isNull, reason: 'held back');
      for (var frame = 1; frame <= 4; frame++) {
        await tester.pump();
        expect(arrived, frame);
      }
      expect(WardrobePictures.cached(path(0)), isNotNull);
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('a slow frame holds the next one back, but not for long', (
      tester,
    ) async {
      final (controller, _) = await paced(tester);
      var arrived = 0;
      for (var i = 0; i < 3; i++) {
        WardrobePictures.load(controller, path(i)).then((_) => arrived++);
      }
      await settle(tester);
      // The distance between the frames tells, at once.
      await tester.pump();
      expect(arrived, 1, reason: 'nothing to measure on the first frame');
      await tester.pump(const Duration(milliseconds: 16));
      expect(arrived, 2);
      await tester.pump(const Duration(milliseconds: 40));
      expect(arrived, 2);
      await tester.pump(const Duration(milliseconds: 16));
      expect(arrived, 3);
    });

    testWidgets('frames getting quicker hold the pictures, but not for long', (
      tester,
    ) async {
      final (controller, _) = await paced(tester);
      var arrived = 0;
      for (var i = 0; i < 3; i++) {
        WardrobePictures.load(controller, path(i)).then((_) => arrived++);
      }
      await settle(tester);
      await tester.pump();
      expect(arrived, 1);
      const held = [100, 70, 45];
      expect(held, hasLength(WardrobePictures.maxHeldFrames));
      for (final ms in held) {
        await tester.pump(Duration(milliseconds: ms));
        expect(arrived, 1);
      }
      await tester.pump(const Duration(milliseconds: 30));
      expect(arrived, 2, reason: 'even if every frame is slow');
    });

    testWidgets('a display at 30 Hz does not wait out every frame', (
      tester,
    ) async {
      final (controller, _) = await paced(tester);
      var arrived = 0;
      for (var i = 0; i < 3; i++) {
        WardrobePictures.load(controller, path(i)).then((_) => arrived++);
      }
      await settle(tester);
      await tester.pump();
      expect(arrived, 1);
      const frame = Duration(milliseconds: 33);
      await tester.pump(frame);
      expect(arrived, 1);
      await tester.pump(frame);
      expect(arrived, 2, reason: 'no quicker without a picture');
    });

    testWidgets('a pause between two bursts is not a slow frame', (
      tester,
    ) async {
      final (controller, _) = await paced(tester);
      var arrived = 0;
      WardrobePictures.load(controller, path(0)).then((_) => arrived++);
      await settle(tester);
      await tester.pump();
      expect(arrived, 1);
      await tester.pump(const Duration(seconds: 5));
      WardrobePictures.load(controller, path(1)).then((_) => arrived++);
      await settle(tester);
      await tester.pump(const Duration(seconds: 5));
      expect(arrived, 2);
    });

    testWidgets('cards still on screen go first', (tester) async {
      final (controller, _) = await paced(tester);
      final order = <int>[];
      var onScreen = true;
      WardrobePictures.load(
        controller,
        path(0),
        shown: () => onScreen,
      ).then((_) => order.add(0));
      WardrobePictures.load(controller, path(1)).then((_) => order.add(1));
      await settle(tester);
      onScreen = false;
      await tester.pump();
      await tester.pump();
      expect(order, [1, 0]);
    });

    testWidgets('a broken file leaves its place to the next one', (
      tester,
    ) async {
      final (controller, _) = await paced(tester);
      WardrobePictures.openCodec = (_, {width, height}) =>
          Future.error(Exception('kaputt'));
      final failed = [
        for (var i = 0; i < 3; i++) WardrobePictures.load(controller, path(i)),
      ];
      await settle(tester);
      expect(await Future.wait(failed), [null, null, null]);
    });
  });

  group('reading a WebP header', () {
    Uint8List file(String name) =>
        File('server/src/wardrobe/images/$name').readAsBytesSync();

    test('lossy, extended and lossless files', () {
      // A backdrop has no alpha: plain lossy (VP8).
      final lossy = file('backdrop-anno.webp');
      expect(String.fromCharCodes(lossy, 12, 16), 'VP8 ');
      expect(webpSize(lossy), (1024, 603));
      // A portrait has one: extended (VP8X).
      final extended = file('character-elena-portrait.webp');
      expect(String.fromCharCodes(extended, 12, 16), 'VP8X');
      expect(webpSize(extended), (512, 512));
      expect(webpSize(file('character-elena-thumb.webp')), (384, 384));
      // Lossless (VP8L): 14 bits each, minus one: 1124 by 577.
      const w = 1124 - 1, h = 577 - 1;
      final lossless = Uint8List(30)
        ..setAll(0, 'RIFF'.codeUnits)
        ..setAll(8, 'WEBPVP8L'.codeUnits)
        ..[20] = 0x2f
        ..[21] = w & 0xff
        ..[22] = (w >> 8) | ((h & 3) << 6)
        ..[23] = h >> 2
        ..[24] = h >> 10;
      expect(webpSize(lossless), (1124, 577));
    });

    test('anything else is no WebP', () async {
      final image = await createTestImage(width: 4, height: 4);
      final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      expect(webpSize(png.buffer.asUint8List()), isNull);
      expect(webpSize(Uint8List(0)), isNull);
      expect(webpSize(file('backdrop-anno.webp').sublist(0, 20)), isNull);
      final other = file('backdrop-anno.webp')..[12] = 0x41;
      expect(webpSize(other), isNull, reason: 'unknown chunk');
      final broken = file('backdrop-anno.webp')..[23] = 0;
      expect(webpSize(broken), isNull, reason: 'no start code');
    });

    test('smaller only from below three quarters of the size on', () {
      expect(WardrobePictures.decodeSize(512, 512, null), isNull);
      expect(WardrobePictures.decodeSize(512, 512, 600), isNull);
      expect(WardrobePictures.decodeSize(512, 512, 400), isNull);
      expect(WardrobePictures.decodeSize(512, 512, 200), (200, 200));
      expect(WardrobePictures.decodeSize(512, 256, 200), (200, 100));
    });
  });

  group('the costume stays dressed', () {
    Wardrobe wearing(String character, {int meters = 2900}) {
      final json = _wardrobeJson(
        owned: ['maren', 'elena'],
        selected: {'character': character},
        meters: meters,
      );
      final items = jsonList(jsonMap(json['catalog'])['items']);
      (items[4] as Map)['image'] = '/games/runner/skins/maren.webp?v=1';
      (items[5] as Map)['image'] = '/games/runner/skins/elena.webp?v=1';
      return Wardrobe.fromJson(json);
    }

    test('only what is worn makes a costume another one', () {
      expect(outfitOf(wearing('maren')), outfitOf(wearing('maren', meters: 9)));
      expect(outfitOf(wearing('maren')), isNot(outfitOf(wearing('elena'))));
      expect(dressedOutfit(wearing('maren')), isNull, reason: 'not loaded');
    });

    test('the worn atlas stays when cards push the others out', () async {
      final maxBytes = WardrobePictures.maxBytes;
      addTearDown(() => WardrobePictures.maxBytes = maxBytes);
      final picture = await createTestImage(width: 64, height: 64);
      final png = (await picture.toByteData(
        format: ui.ImageByteFormat.png,
      ))!.buffer.asUint8List();
      WardrobePictures.maxBytes = 64 * 64 * 4;
      final server = TestServer();
      server.data['capabilities'] = {
        'features': ['stageRunner', 'runnerUnlocks'],
      };
      server.override = (request) =>
          !_path(request).contains('/games/runner/skins/')
          ? null
          : Future.value(
              http.Response.bytes(
                png,
                200,
                headers: {'content-type': 'image/png'},
              ),
            );
      final controller = server.controller();
      addTearDown(controller.dispose);
      await signIn(controller);
      final atlas = await createTestImage(width: 1124, height: 577);
      final backdrop = await createTestImage(width: 64, height: 32);
      final w = wearing('maren');
      await dressArt(RunnerArt.test(atlas, backdrop), w, controller);
      final worn = w.worn(WardrobeKind.character)!.image!;
      expect(WardrobePictures.isWorn(worn), isTrue);
      expect(dressedOutfit(w), outfitOf(w));
      await WardrobePictures.load(controller, '/games/runner/skins/a.webp');
      await WardrobePictures.load(controller, '/games/runner/skins/b.webp');
      expect(WardrobePictures.cached(worn), isNotNull);
      // Not the one just loaded either: a card waits for it.
      expect(WardrobePictures.cached('/games/runner/skins/a.webp'), isNull);
      expect(WardrobePictures.cached('/games/runner/skins/b.webp'), isNotNull);
    });

    test('the optional cells are read once per picture, even anew', () async {
      RunnerArt.forgetCells();
      Future<ui.Image> decode() async {
        final codec = await ui.instantiateImageCodec(
          File(
            'server/src/wardrobe/images/obstacles-creepshow.webp',
          ).readAsBytesSync(),
        );
        return (await codec.getNextFrame()).image;
      }

      final image = await decode();
      const path = '/games/runner/skins/obstacles-a.webp?v=1';
      final found = await Future.wait([
        RunnerArt.draws(image, RunnerSprite.pile, path: path),
        RunnerArt.draws(image, RunnerSprite.tallCrate, path: path),
      ]);
      expect(found, [true, true]);
      expect(RunnerArt.pixelReads, 1);
      // Dropped from the cache and decoded again: the same file.
      final again = await decode();
      await RunnerArt.draws(again, RunnerSprite.pile, path: path);
      await RunnerArt.draws(again, RunnerSprite.tallCrate, path: path);
      expect(RunnerArt.pixelReads, 1);
      // Without a path, per picture as before.
      await RunnerArt.draws(image, RunnerSprite.pile);
      await RunnerArt.draws(image, RunnerSprite.tallCrate);
      expect(RunnerArt.pixelReads, 2);
    });

    test('the optional cells of a file are read once per device', () async {
      SharedPreferences.setMockInitialValues({});
      Future<ui.Image> decode(String set) async {
        final codec = await ui.instantiateImageCodec(
          File(
            'server/src/wardrobe/images/obstacles-$set.webp',
          ).readAsBytesSync(),
        );
        return (await codec.getNextFrame()).image;
      }

      final image = await decode('creepshow'), other = await decode('freiheit');
      const path = '/games/runner/skins/obstacles-c.webp?v=1';
      const cells = [
        RunnerSprite.pile,
        RunnerSprite.trussAssembly,
        RunnerSprite.tallCrate,
        RunnerSprite.threeCrates,
      ];
      Future<List<bool>> ask(ui.Image image, String path) => Future.wait([
        for (final cell in cells) RunnerArt.draws(image, cell, path: path),
      ]);
      RunnerArt.forgetCells();
      final found = await ask(image, path);
      final foundOther = await ask(other, '$path.b');
      expect(found, [true, false, true, true]);
      expect(foundOther, everyElement(isTrue));
      expect(RunnerArt.pixelReads, 2);
      // The app starts anew.
      RunnerArt.forgetCells();
      expect(await ask(image, path), found);
      expect(await ask(other, '$path.b'), foundOther);
      expect(RunnerArt.pixelReads, 0);
      // Another version of the file is another file.
      await ask(image, '/games/runner/skins/obstacles-c.webp?v=2');
      expect(RunnerArt.pixelReads, 1);
      // Something else under its name does no harm.
      SharedPreferences.setMockInitialValues({
        RunnerArt.cellsKey: ['', 'x', '1 $path', '1111$path'],
      });
      RunnerArt.forgetCells();
      expect(await ask(image, path), found);
      expect(RunnerArt.pixelReads, 1);
    });

    test('a failed read is not kept: the next one tries again', () async {
      RunnerArt.forgetCells();
      for (final fail in [
        () => throw StateError('read back failed'),
        () => Future<ByteData?>.error(StateError('read back failed')),
        () => Future<ByteData?>.value(),
      ]) {
        final image = _Unreadable(fail);
        const path = '/games/runner/skins/obstacles-b.webp?v=1';
        for (final at in [path, null]) {
          for (var round = 1; round <= 2; round++) {
            image.reads = 0;
            final found = await Future.wait([
              RunnerArt.draws(image, RunnerSprite.pile, path: at),
              RunnerArt.draws(image, RunnerSprite.tallCrate, path: at),
            ]);
            expect(found, [false, false]);
            expect(image.reads, 1, reason: 'shared, and tried anew each time');
          }
        }
      }
    });

    testWidgets('opening the wardrobe waits for its entrance and does not '
        'dress an unchanged costume', (tester) async {
      final art = (await tester.runAsync(
        () async => RunnerArt.test(
          await createTestImage(width: 1124, height: 577),
          await createTestImage(width: 64, height: 32),
        ),
      ))!;
      RunnerArt.useForTest(art);
      addTearDown(() => RunnerArt.useForTest(null));
      final w = Wardrobe.fromJson(_wardrobeJson());
      var fetched = 0;
      final changed = <Wardrobe>[];
      final controller = await _signedIn(tester, (request) {
        if (!_path(request).endsWith('/games/runner/wardrobe')) return null;
        fetched++;
        return Future.value(jsonResponse(_wardrobeJson()));
      });
      final sound = _Sound();
      final key = GlobalKey();
      await _pump(tester, SizedBox(key: key));
      Future<void> open({RunnerArt? dressed}) async {
        unawaited(
          openWardrobe(
            key.currentContext!,
            controller,
            wardrobe: w,
            dressed: dressed,
            sound: sound,
            onChanged: changed.add,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(fetched, 0, reason: 'nothing during the entrance');
        expect(find.byType(WardrobeScreen), findsOneWidget);
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        await tester.pump();
        await tester.pump();
      }

      dressCount = 0;
      await open(dressed: art);
      expect(fetched, 1);
      expect(changed, hasLength(1));
      expect(dressCount, 0, reason: 'the game dressed it already');
      Navigator.of(key.currentContext!).pop();
      await tester.pumpAndSettle();
      expect(find.byType(WardrobeScreen), findsNothing);
      fetched = 0;
      await open();
      expect(fetched, 1);
      expect(dressCount, 1, reason: 'without the game\'s art it is dressed');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the game keeps its costume through the wardrobe', (
      tester,
    ) async {
      final art = (await tester.runAsync(
        () async => RunnerArt.test(
          await createTestImage(width: 1124, height: 577),
          await createTestImage(width: 64, height: 32),
        ),
      ))!;
      RunnerArt.useForTest(art);
      addTearDown(() => RunnerArt.useForTest(null));
      var fetched = 0;
      final controller = await _signedIn(tester, (request) {
        final path = _path(request);
        if (path.endsWith('/leaderboard') || path.endsWith('/month')) {
          return Future.value(
            jsonResponse({'players': 0, 'top': [], 'own': null}),
          );
        }
        if (!path.endsWith('/games/runner/wardrobe')) return null;
        fetched++;
        return Future.value(jsonResponse(_wardrobeJson(crates: 0)));
      });
      dressCount = 0;
      await _pump(
        tester,
        StageRunnerScreen(
          controller: controller,
          random: Random(3),
          sound: _Sound(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(fetched, 1);
      expect(dressCount, 1);
      await tester.tap(find.byKey(const ValueKey('runner-wardrobe')));
      await tester.pumpAndSettle();
      expect(find.byType(WardrobeScreen), findsOneWidget);
      expect(fetched, 2, reason: 'refreshed after it came in');
      expect(dressCount, 1, reason: 'the same costume is not dressed again');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('leaving before the entrance ended asks for nothing', (
      tester,
    ) async {
      var fetched = 0;
      final controller = await _signedIn(tester, (request) {
        if (!_path(request).endsWith('/games/runner/wardrobe')) return null;
        fetched++;
        return Future.value(jsonResponse(_wardrobeJson()));
      });
      final key = GlobalKey();
      await _pump(tester, SizedBox(key: key));
      unawaited(
        openWardrobe(
          key.currentContext!,
          controller,
          wardrobe: Wardrobe.fromJson(_wardrobeJson()),
          sound: _Sound(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      Navigator.of(key.currentContext!).pop();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(fetched, 0);
    });
  });

  group('cards load the picture of their size', () {
    Widget card(WardrobeItem item, AppController c, {bool small = false}) =>
        SizedBox(
          width: 100,
          height: 100,
          child: WardrobeItemArt(item: item, controller: c, small: small),
        );

    const elena = WardrobeItem(
      id: 'elena',
      kind: WardrobeKind.character,
      name: 'Elena',
      rarity: 'gold',
      image: '/games/runner/skins/character-elena.webp',
      portrait: '/games/runner/skins/character-elena-portrait.webp',
      thumb: '/games/runner/skins/character-elena-thumb.webp',
    );
    const stage = WardrobeItem(
      id: 'anno',
      kind: WardrobeKind.backdrop,
      name: 'Anno 1146',
      rarity: 'rot',
      image: '/games/runner/skins/backdrop-anno.webp',
      portrait: '/games/runner/skins/backdrop-anno-portrait.webp',
    );

    var requests = <String>[];

    Future<(AppController, List<String>)> asking(WidgetTester tester) async {
      final picture = (await tester.runAsync(
        () => createTestImage(width: 8, height: 8),
      ))!;
      final png = (await tester.runAsync(
        () => picture.toByteData(format: ui.ImageByteFormat.png),
      ))!.buffer.asUint8List();
      final asked = requests = <String>[];
      final controller = await _signedIn(tester, (request) {
        if (!_path(request).contains('/games/runner/skins/')) return null;
        asked.add(_path(request).split('/').last);
        return Future.value(
          http.Response.bytes(png, 200, headers: {'content-type': 'image/png'}),
        );
      });
      return (controller, asked);
    }

    Future<void> show(WidgetTester tester, Widget card) async {
      await _pump(tester, card);
      // Until the picture itself is there: a second request, sent along with
      // the first or once that is answered, would have come by then. And no
      // decoding is left over for the next test, which begins without any.
      await pumpUntil(
        tester,
        () =>
            requests.isNotEmpty &&
            requests.every(
              (name) =>
                  WardrobePictures.cached('/games/runner/skins/$name') != null,
            ),
        'das Bild der Karte',
      );
      await tester.pump();
    }

    testWidgets('the grid takes the thumbnail', (tester) async {
      final (controller, asked) = await asking(tester);
      await show(tester, card(elena, controller, small: true));
      expect(asked, ['character-elena-thumb.webp']);
    });

    testWidgets('a silhouette takes the thumbnail as well', (tester) async {
      final (controller, asked) = await asking(tester);
      await show(
        tester,
        WardrobeItemArt(item: elena, controller: controller, hidden: true),
      );
      expect(asked, ['character-elena-thumb.webp']);
    });

    testWidgets('a large card takes the portrait', (tester) async {
      final (controller, asked) = await asking(tester);
      await show(tester, card(elena, controller));
      expect(asked, ['character-elena-portrait.webp']);
    });

    testWidgets('a role has its own portrait, not the thumbnail', (
      tester,
    ) async {
      final (controller, asked) = await asking(tester);
      final role = elena.inRole(
        const WardrobeVariant(
          id: 'elena--anno',
          name: 'Johanna',
          image: '/games/runner/skins/character-elena--anno.webp',
          portrait: '/games/runner/skins/character-elena--anno-portrait.webp',
        ),
      );
      expect(role.thumb, isNull);
      await show(tester, card(role, controller, small: true));
      expect(asked, ['character-elena--anno-portrait.webp']);
    });

    testWidgets('a stage takes its portrait when small, itself when large', (
      tester,
    ) async {
      final (controller, asked) = await asking(tester);
      await show(tester, card(stage, controller, small: true));
      expect(asked, ['backdrop-anno-portrait.webp']);
      asked.clear();
      await tester.pumpWidget(const SizedBox());
      await show(tester, card(stage, controller));
      expect(asked, ['backdrop-anno.webp']);
    });

    testWidgets('the crate waits only for the cards around the winner', (
      tester,
    ) async {
      final picture = (await tester.runAsync(
        () => createTestImage(width: 8, height: 8),
      ))!;
      final png = (await tester.runAsync(
        () => picture.toByteData(format: ui.ImageByteFormat.png),
      ))!.buffer.asUint8List();
      final asked = <String>[];
      final never = Completer<http.Response>();
      final controller = await _signedIn(tester, (request) {
        if (!_path(request).contains('/games/runner/skins/')) return null;
        final name = _path(request).split('/').last;
        asked.add(name);
        final card = int.tryParse(RegExp(r'\d+').stringMatch(name) ?? '');
        // Far cards hang, as on a slow connection.
        if (card != null && (card - 48).abs() > 4) return never.future;
        return Future.value(
          http.Response.bytes(png, 200, headers: {'content-type': 'image/png'}),
        );
      });
      final reel = [
        for (var i = 0; i < 56; i++)
          WardrobeItem(
            id: 'card$i',
            kind: WardrobeKind.character,
            name: 'Karte $i',
            rarity: 'hellblau',
            portrait: '/games/runner/skins/card$i-portrait.webp',
            thumb: '/games/runner/skins/card$i-thumb.webp',
          ),
      ];
      await _pump(
        tester,
        CrateOpeningPage(
          controller: controller,
          wardrobe: Wardrobe.fromJson(_wardrobeJson()),
          sound: _Sound(),
          open: () async => CrateOpening(
            item: reel[48],
            reel: reel,
            winnerIndex: 48,
            wardrobe: Wardrobe.fromJson(_wardrobeJson()),
          ),
          random: Random(4),
        ),
      );
      // Well within the 1.5 s the crate waits at most: no time passes here.
      final spinning = find.byKey(const ValueKey('crate-reel'));
      await pumpUntil(
        tester,
        () =>
            spinning.evaluate().isNotEmpty &&
            asked.contains('card0-thumb.webp'),
        'die laufende Walze und die Bilder der fernen Karten',
      );
      expect(spinning, findsOneWidget);
      expect(asked.take(9).toSet(), {
        for (var i = 44; i <= 52; i++) 'card$i-thumb.webp',
      }, reason: 'the cards around the winner go first');
      expect(asked, contains('card48-portrait.webp'));
      expect(asked, contains('card0-thumb.webp'));
      expect(asked, isNot(contains('card0-portrait.webp')));
      await tester.pumpWidget(const SizedBox());
      never.complete(http.Response('', 404));
      await tester.pump(const Duration(seconds: 40));
    });
  });
}

/// A picture whose pixels cannot be read back.
class _Unreadable extends Fake implements ui.Image {
  _Unreadable(this.fail);
  final Future<ByteData?> Function() fail;
  int reads = 0;
  @override
  int get width => 1124;
  @override
  int get height => 577;
  @override
  Future<ByteData?> toByteData({
    ui.ImageByteFormat format = ui.ImageByteFormat.rawRgba,
  }) {
    reads++;
    return fail();
  }
}

/// A codec that gives [image] without decoding anything.
class _Codec implements ui.Codec {
  _Codec(this.image);
  final ui.Image image;
  @override
  int get frameCount => 1;
  @override
  int get repetitionCount => 0;
  @override
  Future<ui.FrameInfo> getNextFrame() async => _Frame(image);
  @override
  void dispose() {}
}

class _Frame implements ui.FrameInfo {
  _Frame(this.image);
  @override
  final ui.Image image;
  @override
  Duration get duration => Duration.zero;
}

/// Records the pictures and rounded boxes drawn; everything else is ignored.
class _DrawnImages implements Canvas {
  final images = <ui.Image>[];
  final rrects = <RRect>[];

  @override
  void drawImageRect(ui.Image image, Rect src, Rect dst, Paint paint) =>
      images.add(image);

  @override
  void drawRRect(RRect rrect, Paint paint) => rrects.add(rrect);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

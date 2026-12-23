import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/games/data/wardrobe_api.dart';
import 'package:theater_app/features/games/ui/ensemble_card.dart';
import 'package:theater_app/features/games/ui/gala.dart';
import 'package:theater_app/features/games/ui/unique_figures.dart';

import 'app_controller_test.dart' show TestServer, signIn;

JsonMap _item(String id, String kind, String name) => {
  'id': id,
  'kind': kind,
  'name': name,
  'rarity': 'hellblau',
  'rarities': ['hellblau'],
};

/// A wardrobe where [goals] milestones each unlocked a backdrop.
Wardrobe _wardrobe({int goals = 5, int crates = 5, JsonMap? gala}) =>
    Wardrobe.fromJson({
      'progress': {'meters': 0, 'nextAt': 1000},
      'catalog': {
        'kinds': ['character', 'backdrop', 'obstacles', 'fx'],
        'rarities': [
          {'id': 'hellblau', 'name': 'Hellblau', 'color': '#5E98D9'},
        ],
        'departments': <Object?>[],
        'items': [
          for (var i = 1; i <= goals; i++)
            _item('b$i', 'backdrop', 'Eine sehr lange Bühne Nummer $i'),
        ],
      },
      'owned': [for (var i = 1; i <= goals; i++) 'b$i'],
      'selected': <String, Object?>{},
      'ensemble': {
        'meters': goals * 100000,
        'previousKm': goals * 100,
        'next': {'km': 9000, 'name': 'Ensemble-Kiste'},
        'milestones': [
          for (var i = 1; i <= goals; i++)
            {
              'km': i * 100,
              'name': 'Ziel $i',
              'reward': {'itemId': 'b$i', 'kind': 'backdrop', 'ready': true},
              'reached': true,
            },
        ],
        'crates': crates,
      },
      'gala': ?gala,
    });

Future<AppController> _controller() async {
  final controller = TestServer().controller();
  addTearDown(controller.dispose);
  await signIn(controller);
  return controller;
}

/// Opens [dialog] on a screen of [size]; what it pops goes to [popped].
Future<void> _show(
  WidgetTester tester,
  Widget dialog, {
  required Size size,
  double text = 1,
  required ValueChanged<bool?> popped,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.build(Brightness.light),
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(text)),
        child: app!,
      ),
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => popped(
            await showDialog<bool>(context: context, builder: (_) => dialog),
          ),
          child: const Text('Los'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Los'));
  await tester.pumpAndSettle();
}

/// Whether the button of [key] can be seen and hit without scrolling.
void _expectReachable(WidgetTester tester, String key) {
  final button = find.byKey(ValueKey(key));
  final screen = Offset.zero & tester.view.physicalSize;
  final rect = tester.getRect(button);
  expect(screen.contains(rect.topLeft), isTrue, reason: '$key $rect');
  expect(screen.contains(rect.bottomRight), isTrue, reason: '$key $rect');
  expect(button.hitTestable(), findsOneWidget);
}

const _screens = [
  (Size(390, 844), 1.0),
  (Size(320, 568), 1.0),
  (Size(320, 568), 2.0),
  (Size(844, 390), 1.0),
];

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  group('the celebration of unique figures', () {
    for (final (size, text) in _screens) {
      testWidgets('keeps its buttons in view at $size × $text', (tester) async {
        final controller = await _controller();
        final w = _wardrobe(goals: 3);
        bool? result;
        await _show(
          tester,
          UniqueCelebration(
            items: w.catalog.items,
            wardrobe: w,
            controller: controller,
          ),
          size: size,
          text: text,
          popped: (wear) => result = wear,
        );
        expect(tester.takeException(), isNull);
        _expectReachable(tester, 'celebration-close');
        _expectReachable(tester, 'unique-wear');
        await tester.tap(find.byKey(const ValueKey('unique-wear')));
        await tester.pumpAndSettle();
        expect(result, isTrue);
      });
    }
  });

  group('the Ensemble celebration', () {
    for (final (size, text) in _screens) {
      testWidgets('keeps its buttons in view at $size × $text', (tester) async {
        final controller = await _controller();
        final w = _wardrobe();
        bool? result;
        await _show(
          tester,
          EnsembleCelebration(
            reached: w.ensemble!.milestones,
            wardrobe: w,
            controller: controller,
          ),
          size: size,
          text: text,
          popped: (open) => result = open,
        );
        // One curtain after the other.
        for (var i = 1; i < 5; i++) {
          expect(
            find.byKey(ValueKey('ensemble-unlocked-${i * 100}')),
            findsOneWidget,
          );
          expect(find.text('Weiter ($i von 5)'), findsOneWidget);
          _expectReachable(tester, 'celebration-skip');
          _expectReachable(tester, 'celebration-next');
          await tester.tap(find.byKey(const ValueKey('celebration-next')));
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey('ensemble-unlocked-500')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('celebration-skip')), findsNothing);
        expect(find.text('Für dich warten 5 Ensemble-Kisten.'), findsOneWidget);
        _expectReachable(tester, 'celebration-close');
        _expectReachable(tester, 'celebration-open');
        await tester.tap(find.byKey(const ValueKey('celebration-open')));
        await tester.pumpAndSettle();
        expect(result, isTrue);
      });
    }

    testWidgets('can be skipped as a whole', (tester) async {
      final controller = await _controller();
      final w = _wardrobe();
      bool? result;
      await _show(
        tester,
        EnsembleCelebration(
          reached: w.ensemble!.milestones,
          wardrobe: w,
          controller: controller,
        ),
        size: const Size(390, 844),
        popped: (open) => result = open,
      );
      await tester.tap(find.byKey(const ValueKey('celebration-skip')));
      await tester.pumpAndSettle();
      expect(result, isFalse);
      expect(find.byKey(const ValueKey('ensemble-celebration')), findsNothing);
    });

    testWidgets('a single goal has nothing to skip, nor crates to name', (
      tester,
    ) async {
      final controller = await _controller();
      final w = _wardrobe(goals: 1, crates: 0);
      bool? result;
      await _show(
        tester,
        EnsembleCelebration(
          reached: w.ensemble!.milestones,
          wardrobe: w,
          controller: controller,
        ),
        size: const Size(390, 844),
        popped: (open) => result = open,
      );
      expect(find.text('Gemeinsam 100 km gelaufen'), findsOneWidget);
      expect(find.byKey(const ValueKey('celebration-open')), findsNothing);
      expect(find.textContaining('Ensemble-Kiste'), findsNothing);
      await tester.tap(find.text('Weiter'));
      await tester.pumpAndSettle();
      expect(result, isFalse);
    });
  });

  group('the Monatsgala', () {
    for (final (size, text) in _screens) {
      testWidgets('keeps its buttons in view at $size × $text', (tester) async {
        final controller = await _controller();
        final w = _wardrobe(
          gala: {'crates': 3, 'unseen': '2026-10', 'trophies': <Object?>[]},
        );
        bool? result;
        await _show(
          tester,
          GalaCelebration(
            gala: MonthlyGala.fromJson({
              'month': '2026-10',
              'monthName': 'Oktober',
              'podium': [
                for (final (i, trophy) in ['gold', 'silver', 'bronze'].indexed)
                  {
                    'rank': i + 1,
                    'name': 'Eine Person mit langem Namen',
                    'score': 1400 - i,
                    'trophy': trophy,
                    'me': i == 0,
                  },
              ],
              'own': {
                'rank': 1,
                'score': 1400,
                'prize': 'podium',
                'trophy': 'gold',
                'crates': 3,
              },
            }),
            state: w.gala,
            controller: controller,
          ),
          size: size,
          text: text,
          popped: (open) => result = open,
        );
        expect(tester.takeException(), isNull);
        _expectReachable(tester, 'gala-celebration-open');
        _expectReachable(tester, 'gala-celebration-close');
        await tester.tap(find.byKey(const ValueKey('gala-celebration-close')));
        await tester.pumpAndSettle();
        expect(result, isFalse);
      });
    }
  });
}

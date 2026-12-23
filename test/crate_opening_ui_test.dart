import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/games/data/wardrobe_api.dart';
import 'package:theater_app/features/games/ui/crate_choice.dart';
import 'package:theater_app/features/games/ui/crate_opening.dart';
import 'package:theater_app/features/games/ui/crate_painters.dart';
import 'package:theater_app/features/games/ui/wardrobe_pictures.dart';
import 'package:theater_app/features/games/ui/stage_runner_sound.dart';

import 'app_controller_test.dart' show TestServer, signIn;
import 'page_quality.dart';
import 'probentag_fixture.dart' show loadRoboto, stageApp;

// How a crate opens: nothing about the content before the reel has stopped,
// a light that comes to rest, and the ways on in a bar that is always there.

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

JsonMap _item(
  String id,
  String kind,
  String name, [
  JsonMap extra = const {},
]) => {
  'id': id,
  'kind': kind,
  'name': name,
  'rarity': 'hellblau',
  'rarities': ['hellblau'],
  ...extra,
};

JsonMap _target(int i) => {
  'id': i == 0 ? 'random' : 'play:stueck-$i',
  'kind': i == 0 ? 'random' : 'play',
  'name': i == 0 ? 'Zufallskiste' : 'Ein längerer Stücktitel Nummer $i',
  'play': i == 0 ? null : 'Ein längerer Stücktitel Nummer $i',
  'animation': 'burst',
  'owned': 1,
  'total': 6,
  'locked': 0,
  'complete': false,
  'available': i != 3,
  'shinyChance': .05,
  'odds': i == 3
      ? []
      : [
          {'rarity': 'hellblau', 'chance': .6},
          {'rarity': 'gold', 'chance': .4},
        ],
};

Wardrobe _wardrobe({int crates = 2, int targets = 1}) => Wardrobe.fromJson({
  'progress': {
    'meters': 7400,
    'earned': 4,
    'opened': 4 - crates,
    'crates': crates,
    'nextAt': 9720,
    'poolSize': 3,
    'complete': false,
    'dupes': true,
  },
  'catalog': {
    'kinds': ['character', 'backdrop', 'obstacles', 'fx'],
    'rarities': [
      {'id': 'hellblau', 'name': 'Hellblau', 'color': '#5E98D9', 'weight': 45},
      {'id': 'gold', 'name': 'Gold', 'color': '#E4AE39', 'weight': 1.5},
    ],
    'departments': [],
    'items': [
      _item('c0', 'character', 'Engel Logge', {'default': true}),
      _item('b0', 'backdrop', 'Bühnenwand', {'default': true}),
      _item('o0', 'obstacles', 'Requisitenlager', {'default': true}),
      _item('f0', 'fx', 'Ohne Effekt', {'default': true}),
      _item('lucy', 'character', 'Elena Beispielname', {
        'role': 'Lucy, die Hüterin des Vorhangs',
        'play': 'Creepshow',
        'year': 2026,
        'placeholder': true,
        'rarityReason': 'Eine tragende Rolle, die in jeder Szene vorkommt.',
      }),
    ],
  },
  'owned': ['c0', 'b0', 'o0', 'f0'],
  'selected': {
    'character': 'c0',
    'backdrop': 'b0',
    'obstacles': 'o0',
    'fx': 'f0',
  },
  'crateTargets': [for (var i = 0; i < targets; i++) _target(i)],
});

CrateOpening _opening({int crates = 2, bool shiny = false}) {
  final wardrobe = _wardrobe(crates: crates);
  final won = wardrobe.catalog.items.firstWhere((i) => i.id == 'lucy');
  return CrateOpening(
    item: won,
    reel: List.filled(56, won),
    winnerIndex: 48,
    wardrobe: wardrobe,
    outcome: CrateOutcome.fromJson({
      'type': shiny ? 'shine' : 'new',
      'duplicate': shiny,
      'shiny': shiny,
      'rarity': 'hellblau',
    }),
  );
}

Future<AppController> _signedIn() async {
  final server = TestServer();
  server.data['capabilities'] = {
    'features': [
      'stageRunner',
      'runnerUnlocks',
      'runnerDupes',
      'runnerCratePoints',
      'runnerCrateTargets',
    ],
  };
  final controller = server.controller();
  addTearDown(controller.dispose);
  await signIn(controller);
  return controller;
}

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  Size size = const Size(390, 844),
  double textScale = 1,
  bool reduced = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.build(Brightness.light),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: reduced,
        ),
        child: child!,
      ),
      home: home,
    ),
  );
  await tester.pump();
}

/// Everything a screen reader could read on the page.
String _spoken(WidgetTester tester) {
  final words = StringBuffer();
  void visit(SemanticsNode node) {
    final data = node.getSemanticsData();
    words.writeln('${data.label} ${data.value} ${data.hint} ${data.tooltip}');
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  visit(
    tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!,
  );
  return words.toString();
}

void main() {
  setUp(WardrobePictures.clear);

  testWidgets('nothing tells the content before the reel has stopped', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final controller = await _signedIn();
    final reply = Completer<CrateOpening>();
    await _pump(
      tester,
      CrateOpeningPage(
        controller: controller,
        wardrobe: _wardrobe(),
        sound: _Sound(),
        target: _wardrobe().crateTargets.first,
        open: () => reply.future,
        random: Random(4),
      ),
    );
    void secret(String when) {
      expect(find.textContaining('Elena'), findsNothing, reason: when);
      expect(find.byKey(const ValueKey('crate-won')), findsNothing);
      final spoken = _spoken(tester);
      for (final word in ['Elena', 'Lucy', 'Creepshow', 'Hellblau']) {
        expect(spoken, isNot(contains(word)), reason: '$word $when');
      }
    }

    await tester.pump(const Duration(milliseconds: 300));
    secret('while the server draws');
    reply.complete(_opening());
    await tester.pump();
    var unboxing = 0, spinning = 0;
    for (var i = 0; i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (find.byKey(const ValueKey('crate-won')).evaluate().isNotEmpty) break;
      final reel = find.byKey(const ValueKey('crate-reel')).evaluate();
      reel.isEmpty ? unboxing++ : spinning++;
      secret('in frame $i');
    }
    expect(unboxing, greaterThan(5));
    expect(spinning, greaterThan(50));
    // Now it is told, and read out without a touch.
    expect(find.text('Elena Beispielname'), findsWidgets);
    expect(_spoken(tester), contains('Lucy'));
    expect(
      tester.getSemantics(find.text('Elena Beispielname').last),
      matchesSemantics(
        label: tester.getSemantics(find.text('Elena Beispielname').last).label,
        isLiveRegion: true,
        textDirection: TextDirection.ltr,
      ),
    );
    await tester.pumpWidget(const SizedBox());
    semantics.dispose();
  });

  testWidgets('the light goes round once and then needs no more frames', (
    tester,
  ) async {
    final controller = await _signedIn();
    await _pump(
      tester,
      CrateOpeningPage(
        controller: controller,
        wardrobe: _wardrobe(),
        sound: _Sound(),
        open: () async => _opening(),
        random: Random(4),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tapAt(const Offset(200, 60));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(seconds: 2));
    expect(find.byKey(const ValueKey('crate-won')), findsOneWidget);
    CrateGlowPainter light() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<CrateGlowPainter>()
        .single;
    expect(light().turn.isAnimating, isTrue);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(light().turn.isAnimating, isFalse);
    expect(light().pop.value, 1);
    await tester.pumpWidget(const SizedBox());
  });

  test('the light runs out instead of stopping dead', () {
    const curve = CrateGlowPainter.turnCurve;
    expect(curve.transform(0), 0);
    expect(curve.transform(1), 1);
    double pace(double t) => curve.transform(t + .005) - curve.transform(t);
    expect(pace(.58), closeTo(pace(.61), .0005));
    expect(pace(.99), lessThan(pace(.3) * .1));
  });

  testWidgets('with reduced motion the light stands still at once', (
    tester,
  ) async {
    final controller = await _signedIn();
    await _pump(
      tester,
      CrateOpeningPage(
        controller: controller,
        wardrobe: _wardrobe(),
        sound: _Sound(),
        open: () async => _opening(),
        random: Random(4),
      ),
      reduced: true,
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tapAt(const Offset(200, 60));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    final light = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<CrateGlowPainter>()
        .single;
    expect(light.turn.isAnimating, isFalse);
    expect(light.pop.value, 1);
    await tester.pumpWidget(const SizedBox());
  });

  for (final (name, size, scale) in [
    ('on a phone', const Size(390, 844), 1.0),
    ('on a small phone with text twice as large', const Size(320, 568), 2.0),
    ('lying down', const Size(844, 390), 1.0),
    ('lying down with text twice as large', const Size(844, 390), 2.0),
    ('on a desktop', const Size(1280, 800), 1.0),
  ]) {
    testWidgets('the ways on stand in a bar $name', (tester) async {
      final controller = await _signedIn();
      for (final (crates, shiny) in [(2, false), (2, true), (0, false)]) {
        await _pump(
          tester,
          CrateOpeningPage(
            key: UniqueKey(),
            controller: controller,
            wardrobe: _wardrobe(),
            sound: _Sound(),
            target: _wardrobe().crateTargets.first,
            chooseTarget: (_) async => null,
            open: () async => _opening(crates: crates, shiny: shiny),
            random: Random(4),
          ),
          size: size,
          textScale: scale,
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull, reason: 'unboxing');
        expect(
          tester
              .getCenter(find.byKey(const ValueKey('crate-unboxing-random')))
              .dx,
          closeTo(size.width / 2, 1),
        );
        await tester.pump(const Duration(milliseconds: 1600));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byKey(const ValueKey('crate-reel')), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'the reel');
        await tester.tapAt(Offset(size.width / 2, 30));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'the result');
        final screen = Offset.zero & size;
        void reachable(Finder button) {
          expect(button, findsOneWidget);
          final rect = tester.getRect(button);
          expect(screen.contains(rect.topLeft), isTrue, reason: '$rect');
          expect(screen.contains(rect.bottomRight), isTrue, reason: '$rect');
          expect(rect.height, greaterThanOrEqualTo(44));
        }

        // Without scrolling: wearing it, and the next crate or the way out.
        reachable(
          find.ancestor(
            of: find.text('Rolle anlegen').evaluate().isEmpty
                ? find.text('Anlegen')
                : find.text('Rolle anlegen'),
            matching: find.bySubtype<ButtonStyleButton>(),
          ),
        );
        if (crates > 0) {
          reachable(find.byKey(const ValueKey('crate-next-choose')));
          expect(find.byKey(const ValueKey('crate-next-same')), findsOneWidget);
        } else {
          expect(find.byKey(const ValueKey('crate-next-same')), findsNothing);
          reachable(find.widgetWithText(OutlinedButton, 'Fertig'));
        }
        expect(find.text('Fertig'), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('the choice builds only the crates near the screen', (
    tester,
  ) async {
    final controller = await _signedIn();
    Widget sheet(int targets) => Scaffold(
      body: Align(
        alignment: Alignment.bottomCenter,
        child: CrateChoiceSheet(
          controller: controller,
          wardrobe: _wardrobe(targets: targets),
        ),
      ),
    );
    await _pump(tester, sheet(24), size: const Size(390, 700));
    expect(find.byKey(const ValueKey('crate-target-random')), findsOneWidget);
    expect(
      find.byType(CrateTargetCard).evaluate().length,
      lessThanOrEqualTo(10),
    );
    final last = find.byKey(const ValueKey('crate-target-play:stueck-23'));
    expect(last, findsNothing);
    await tester.dragUntilVisible(
      last,
      find.byType(CustomScrollView),
      const Offset(0, -300),
    );
    expect(last, findsOneWidget);
    // The cards of a row are equally high.
    expect(
      tester.getSize(last).height,
      tester
          .getSize(find.byKey(const ValueKey('crate-target-play:stueck-22')))
          .height,
    );
    expect(tester.takeException(), isNull);
    // Few crates leave the sheet as high as they are.
    await _pump(tester, sheet(2), size: const Size(390, 844));
    expect(
      tester.getSize(find.byType(CustomScrollView)).height,
      lessThan(844 * .8),
    );
  });

  for (final (size, scale) in [
    (const Size(320, 640), 2.0),
    (const Size(844, 390), 1.0),
    (const Size(1280, 800), 1.0),
  ]) {
    testWidgets('the choice fits $size at text scale $scale', (tester) async {
      final controller = await _signedIn();
      await _pump(
        tester,
        Scaffold(
          body: CrateChoiceSheet(
            controller: controller,
            wardrobe: _wardrobe(targets: 6),
          ),
        ),
        size: size,
        textScale: scale,
      );
      for (var i = 0; i < 12; i++) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -250));
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
    });
  }

  group('measured', () {
    setUpAll(loadRoboto);
    Widget page(AppController controller, bool shiny) => CrateOpeningPage(
      controller: controller,
      wardrobe: _wardrobe(),
      sound: _Sound(),
      target: _wardrobe().crateTargets.first,
      open: () async => _opening(shiny: shiny),
      random: Random(4),
    );
    // Until the reel has stopped and the prize is on stage.
    Future<void> opened(WidgetTester tester) async {
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    for (final shiny in [false, true]) {
      testPage(
        'the crate with ${shiny ? 'a shine' : 'something new'}',
        (tester, brightness) async {
          final controller = await _signedIn();
          await tester.pumpWidget(
            stageApp(page(controller, shiny), brightness: brightness),
          );
          return () {};
        },
        settle: opened,
        // The rays have too many colours for it: see the next test.
        contrast: false,
      );

      testWidgets('the texts stand out from the light of '
          '${shiny ? 'a shine' : 'something new'}', (tester) async {
        final controller = await _signedIn();
        await _pump(tester, page(controller, shiny));
        await opened(tester);
        final light = find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is CrateGlowPainter,
        );
        final area = tester.getRect(light);
        final painter = tester.widget<CustomPaint>(light).painter!;
        final width = area.width.toInt();
        final card = tester
            .getRect(find.byKey(const ValueKey('crate-won')))
            .shift(-area.topLeft);
        late ByteData pixels;
        await tester.runAsync(() async {
          final recorder = ui.PictureRecorder();
          final canvas = Canvas(recorder)
            ..drawColor(crateStage, BlendMode.src)
            ..clipRect(Offset.zero & area.size);
          painter.paint(canvas, area.size);
          final image = await recorder.endRecording().toImage(
            width,
            area.height.toInt(),
          );
          pixels = (await image.toByteData())!;
          image.dispose();
        });
        var checked = 0;
        final weak = <String>[];
        for (final text in tester.renderObjectList<RenderParagraph>(
          find.descendant(
            of: find.byType(SingleChildScrollView),
            matching: find.byType(RichText),
          ),
        )) {
          final color = text.text.style?.color;
          final rect = (text.localToGlobal(Offset.zero) & text.size)
              .intersect(area)
              .shift(-area.topLeft);
          // The card has a ground of its own.
          if (color == null || rect.isEmpty || card.overlaps(rect)) continue;
          final large = (text.text.style!.fontSize ?? 14) >= 24;
          var worst = double.infinity;
          for (var y = rect.top.ceil(); y < rect.bottom.floor(); y += 2) {
            for (var x = rect.left.ceil(); x < rect.right.floor(); x += 2) {
              final at = 4 * (y * width + x);
              final ground = Color.fromARGB(
                255,
                pixels.getUint8(at),
                pixels.getUint8(at + 1),
                pixels.getUint8(at + 2),
              );
              final a = Color.alphaBlend(color, ground).computeLuminance();
              final b = ground.computeLuminance();
              worst = min(worst, (max(a, b) + .05) / (min(a, b) + .05));
            }
          }
          checked++;
          if (worst < (large ? 3 : 4.5)) {
            weak.add('${text.text.toPlainText()} ${worst.toStringAsFixed(1)}');
          }
        }
        expect(weak, isEmpty);
        expect(checked, greaterThan(4));
        await tester.pumpWidget(const SizedBox());
      });
    }
    testPage('the choice of a crate', (tester, brightness) async {
      final controller = await _signedIn();
      final wardrobe = _wardrobe(targets: 6);
      await tester.pumpWidget(
        stageApp(
          Scaffold(
            body: CrateChoiceSheet(controller: controller, wardrobe: wardrobe),
          ),
          brightness: brightness,
        ),
      );
      return () {};
    });
  });
}

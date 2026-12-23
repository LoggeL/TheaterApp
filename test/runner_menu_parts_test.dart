import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/features/games/data/wardrobe_api.dart';
import 'package:theater_app/features/games/ui/runner_menu.dart';

import 'page_quality.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double width = 390,
  double height = 844,
  double text = 1,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.build(brightness),
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(text)),
        child: app!,
      ),
      home: Scaffold(body: child),
    ),
  );
}

RunnerActionBar _bar({int count = 0}) => RunnerActionBar(
  primary: RunnerBarAction(
    key: const ValueKey('start'),
    icon: Icons.play_arrow,
    label: 'Vorhang auf',
    onPressed: () {},
  ),
  secondary: RunnerBarAction(
    key: const ValueKey('wardrobe'),
    icon: Icons.checkroom,
    label: 'Garderobe',
    count: count,
    countLabel: '$count Kisten bereit',
    onPressed: () {},
  ),
);

/// Fails on anything a card of the menu must not paint: every new kind of
/// shape makes WebKit translate a shader, and the page stands still for it.
void expectFlat(RenderObject root) {
  void check(BoxDecoration d, RenderObject at) {
    expect(d.gradient, isNull, reason: 'a gradient in $at');
    expect(d.boxShadow ?? const [], isEmpty, reason: 'a shadow in $at');
  }

  void visit(RenderObject r) {
    if (r is RenderDecoratedBox && r.decoration is BoxDecoration) {
      check(r.decoration as BoxDecoration, r);
    }
    if (r is RenderPhysicalShape) expect(r.elevation, 0, reason: '$r');
    if (r is RenderPhysicalModel) expect(r.elevation, 0, reason: '$r');
    expect(r, isNot(isA<RenderShaderMask>()));
    expect(r, isNot(isA<RenderBackdropFilter>()));
    expect(r, isNot(isA<RenderClipRRect>()));
    expect(r, isNot(isA<RenderClipPath>()));
    if (r is RenderOpacity) expect(r.opacity, anyOf(0, 1));
    if (r is RenderParagraph) {
      // Arrows, ticks and shapes are not in Roboto; the web engine would
      // fetch another font for them and show an empty box until then.
      expect(
        RegExp(r'[\u2190-\u2bff]').hasMatch(r.text.toPlainText()),
        isFalse,
        reason: r.text.toPlainText(),
      );
    }
    r.visitChildren(visit);
  }

  visit(root);
}

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  testWidgets('a head that leads somewhere is a button, not a heading', (
    tester,
  ) async {
    await _pump(
      tester,
      Column(
        children: [
          MenuBlock(icon: Icons.emoji_events, title: 'Rangliste', onTap: () {}),
          const MenuBlock(icon: Icons.flag, title: 'Heute'),
        ],
      ),
    );
    expect(await pageProblems(tester, targets: false), isEmpty);
    final handle = tester.ensureSemantics();
    expect(
      tester.getSemantics(find.text('Rangliste')),
      isSemantics(
        label: 'Rangliste',
        isButton: true,
        isHeader: false,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(find.text('Heute')),
      isSemantics(label: 'Heute', isHeader: true, isButton: false),
    );
    handle.dispose();
  });

  group('the action bar', () {
    for (final brightness in Brightness.values) {
      testWidgets('the start is readable (${brightness.name})', (tester) async {
        await _pump(tester, _bar(), brightness: brightness);
        final button = tester.widget<FilledButton>(
          find.byKey(const ValueKey('start')),
        );
        final fill = button.style!.backgroundColor!.resolve({})!;
        final label = button.style!.foregroundColor!.resolve({})!;
        expect(StageTheme.contrast(label, fill), greaterThanOrEqualTo(4.5));
        // What is painted, not only what the style says.
        expect(
          tester
              .widget<Material>(
                find.descendant(
                  of: find.byKey(const ValueKey('start')),
                  matching: find.byType(Material),
                ),
              )
              .color,
          fill,
        );
        final text = tester.renderObject<RenderParagraph>(
          find.text('Vorhang auf'),
        );
        expect(text.text.style!.color, label);
      });
    }

    for (final (width, text) in [
      (390.0, 1.0),
      (360.0, 1.3),
      (320.0, 1.0),
      (320.0, 2.0),
    ]) {
      testWidgets('three digits of crates cover nothing at $width × $text', (
        tester,
      ) async {
        await _pump(tester, _bar(count: 128), width: width, text: text);
        expect(tester.takeException(), isNull);
        final count = tester.getRect(find.text('128'));
        final button = tester.getRect(find.byKey(const ValueKey('wardrobe')));
        expect(button.contains(count.topLeft), isTrue);
        expect(button.contains(count.bottomRight), isTrue);
        for (final other in [
          find.descendant(
            of: find.byKey(const ValueKey('wardrobe')),
            matching: find.byType(Icon),
          ),
          find.text('Garderobe'),
        ]) {
          if (other.evaluate().isEmpty) continue;
          expect(count.overlaps(tester.getRect(other)), isFalse);
        }
        expect(
          button.overlaps(tester.getRect(find.byKey(const ValueKey('start')))),
          isFalse,
        );
      });
    }

    testWidgets('it says how many crates wait', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, _bar(count: 12));
      expect(
        find.bySemanticsLabel(RegExp('Garderobe[^]*12 Kisten bereit')),
        findsOneWidget,
      );
      semantics.dispose();
    });
  });

  testWidgets('a row keeps its words whole at large text', (tester) async {
    const title = 'Sammle heute insgesamt 20 Theaterschminkkoffer';
    const note = '8 Theaterschminkkoffer bereit';
    await _pump(
      tester,
      width: 320,
      text: 2,
      MenuRow(
        icon: Icons.flag_outlined,
        title: title,
        note: note,
        value: '0/20',
        onTap: () {},
      ),
    );
    expect(tester.takeException(), isNull);
    for (final text in [title, note]) {
      const word = 'Theaterschminkkoffer';
      final at = text.indexOf(word);
      final boxes = tester
          .renderObject<RenderParagraph>(find.text(text))
          .getBoxesForSelection(
            TextSelection(baseOffset: at, extentOffset: at + word.length),
          );
      expect({for (final box in boxes) box.top}, hasLength(1), reason: text);
    }
  });

  group('what the menu paints', () {
    final progress = RunnerProgress.fromJson(const {
      'meters': 6400,
      'earned': 14,
      'opened': 2,
      'crates': 12,
      'previousAt': 5000,
      'nextAt': 7400,
      'poolSize': 140,
      'complete': false,
      'dupes': true,
    });

    testWidgets('hero, collection and week are flat and stand still', (
      tester,
    ) async {
      await _pump(
        tester,
        height: 1200,
        ListView(
          children: [
            const RunnerHero(
              figure: SizedBox(),
              name: 'Elena',
              role: 'als Lucy',
              best: 'Bestwert 830',
              nextCrate: 'Nächste Kiste: noch 1.000 m',
              nextCrateFraction: .4,
              bonusOpen: true,
            ),
            RunnerCollectionCard(
              gage: 1250,
              crates: 12,
              collected: 4,
              collectible: 6,
              onWardrobe: () {},
              onCrates: () {},
            ),
            RunnerWeeklyCard(
              onOpen: () {},
              week: '2026-W37',
              endsAt: DateTime.utc(2026, 9, 13, 22),
              used: 1,
              max: 3,
              now: () => DateTime.utc(2026, 9, 10),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
      for (final type in [RunnerHero, RunnerCollectionCard, RunnerWeeklyCard]) {
        expectFlat(tester.renderObject(find.byType(type)));
      }
    });

    testWidgets('the result is flat, also while the answer is on its way', (
      tester,
    ) async {
      for (final p in [null, progress]) {
        await _pump(
          tester,
          SingleChildScrollView(
            child: RunnerResultCard(
              figure: const SizedBox(),
              score: 4260,
              meters: 3480,
              collected: 26,
              line: 'Das war so nicht geprobt!',
              status: p == null
                  ? null
                  : RunnerResultStatus(newBestText(4260, 4180)),
              earnings: RunnerEarnings(progress: p),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.binding.hasScheduledFrame, isFalse);
        expectFlat(tester.renderObject(find.byType(RunnerResultCard)));
      }
      expect(find.text('Neuer Bestwert · 80 mehr als bisher'), findsOneWidget);
    });

    testWidgets('the status takes its room before it is there', (tester) async {
      Widget card(RunnerResultStatus? status) => SingleChildScrollView(
        child: RunnerResultCard(
          figure: const SizedBox(),
          score: 12,
          meters: 12,
          collected: 0,
          line: 'Das war so nicht geprobt!',
          status: status,
        ),
      );
      await _pump(tester, card(null));
      final before = tester.getSize(find.byType(RunnerResultCard));
      await _pump(tester, card(const RunnerResultStatus('Neuer Bestwert!')));
      expect(tester.getSize(find.byType(RunnerResultCard)), before);
    });
  });

  for (final brightness in Brightness.values) {
    testWidgets('places are readable, medals too (${brightness.name})', (
      tester,
    ) async {
      await _pump(
        tester,
        width: 320,
        text: 2,
        Column(
          children: [
            for (var i = 1; i <= 4; i++)
              RunnerRankRow(
                rank: i,
                name: 'Testmitglied',
                own: i == 4,
                trailing: '9.300',
              ),
          ],
        ),
        brightness: brightness,
      );
      expect(tester.takeException(), isNull);
      for (final medal in tester.widgetList<CircleAvatar>(
        find.byType(CircleAvatar),
      )) {
        final label = (medal.child! as Text).style!.color!;
        expect(
          StageTheme.contrast(label, medal.backgroundColor!),
          greaterThanOrEqualTo(4.5),
        );
      }
      final own = tester.renderObject<RenderParagraph>(find.text('4.'));
      expect(
        StageTheme.contrast(
          own.text.style!.color!,
          StageTheme.selectedTint(brightness),
        ),
        greaterThanOrEqualTo(4.5),
      );
    });
  }

  testWidgets('a part is built again only for what it shows', (tester) async {
    var builds = 0;
    late StateSetter update;
    var mine = 0;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return MenuPart(
              inputs: [mine],
              builder: (context) {
                builds++;
                return Text('$mine');
              },
            );
          },
        ),
      ),
    );
    expect(builds, 1);
    update(() {});
    await tester.pump();
    expect(builds, 1, reason: 'another card got its answer');
    update(() => mine = 1);
    await tester.pump();
    expect(builds, 2);
    expect(find.text('1'), findsOneWidget);
  });
}

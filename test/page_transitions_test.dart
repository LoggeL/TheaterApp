import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/app/page_transitions.dart';
import 'package:theater_app/app/theme/stage_theme.dart';

void main() {
  /// Shows a page of rows above a start page and counts the rows built.
  Future<({NavigatorState navigator, int Function() built})> open(
    WidgetTester tester, {
    required double width,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = Size(width, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: withStagePageTransitions(StageTheme.build(Brightness.light)),
        home: const Scaffold(body: Text('Start')),
      ),
    );
    var built = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget is ListTile) built++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator))
      ..push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            body: ListView(
              children: [
                for (var i = 0; i < 5; i++) ListTile(title: Text('Zeile $i')),
              ],
            ),
          ),
        ),
      );
    await tester.pump();
    return (navigator: navigator, built: () => built);
  }

  Iterable<double> opacities(WidgetTester tester) => [
    for (final fade in tester.widgetList<FadeTransition>(
      find.byType(FadeTransition),
    ))
      fade.opacity.value,
  ].where((value) => value < 1);

  testWidgets('phones slide the page in and build it once', (tester) async {
    final page = await open(tester, width: 390);
    expect(page.built(), 5);
    await tester.pump(const Duration(milliseconds: 60));
    final left = tester.getTopLeft(find.text('Zeile 0')).dx;
    expect(left, inExclusiveRange(20, 390));
    expect(opacities(tester), isEmpty);
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.getTopLeft(find.text('Zeile 0')).dx, lessThan(20));
    expect(find.text('Start'), findsNothing);

    page.navigator.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getTopLeft(find.text('Zeile 0')).dx, greaterThan(20));
    expect(opacities(tester), isEmpty);
    await tester.pumpAndSettle();
    expect(find.text('Zeile 0'), findsNothing);
    // Neither the end of the way in nor the way back built it again.
    expect(page.built(), 5);
    debugOnRebuildDirtyWidget = null;
  });

  testWidgets('wide windows show and leave the page at once', (tester) async {
    final page = await open(tester, width: 1280);
    // Flutter lays the page out unseen for one frame, to look for heroes.
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.getTopLeft(find.text('Zeile 0')).dx, lessThan(20));
    expect(opacities(tester), isEmpty);
    await tester.pumpAndSettle();

    page.navigator.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.text('Zeile 0'), findsNothing);
    expect(find.text('Start'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(page.built(), 5);
    debugOnRebuildDirtyWidget = null;
  });

  testWidgets(
    'the iOS app keeps the swipe back from the edge',
    (tester) async {
      final page = await open(tester, width: 390);
      await tester.pumpAndSettle();
      await tester.dragFrom(const Offset(2, 400), const Offset(300, 0));
      await tester.pumpAndSettle();
      expect(find.text('Zeile 0'), findsNothing);
      expect(page.navigator.canPop(), isFalse);
      debugOnRebuildDirtyWidget = null;
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );
}

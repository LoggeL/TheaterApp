import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/shared/widgets/visible_listenable_builder.dart';

void main() {
  testWidgets('hiding and showing rebuilds only after a missed change', (
    tester,
  ) async {
    final value = ValueNotifier(0);
    addTearDown(value.dispose);
    var builds = 0;
    final child = VisibleListenableBuilder(
      listenable: value,
      builder: (_, _) {
        builds++;
        return Text('${value.value}', textDirection: TextDirection.ltr);
      },
    );
    Future<void> show(bool on) =>
        tester.pumpWidget(TickerMode(enabled: on, child: child));
    await show(true);
    expect(builds, 1);
    await show(false);
    await show(true);
    expect(builds, 1, reason: 'nothing changed meanwhile');
    await show(false);
    value.value = 1;
    value.value = 2;
    await tester.pump();
    expect(builds, 1, reason: 'hidden');
    await show(true);
    expect(builds, 2, reason: 'one rebuild for both changes');
    expect(find.text('2'), findsOneWidget);
    value.value = 3;
    await tester.pump();
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('a page opened and closed leaves the page below as it is', (
    tester,
  ) async {
    final value = ValueNotifier(0);
    addTearDown(value.dispose);
    var builds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: VisibleListenableBuilder(
          listenable: value,
          builder: (_, _) {
            builds++;
            return const SizedBox();
          },
        ),
      ),
    );
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await tester.pumpAndSettle();
    navigator.pop();
    await tester.pumpAndSettle();
    expect(builds, 1);
    navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await tester.pumpAndSettle();
    value.value = 1;
    await tester.pumpAndSettle();
    navigator.pop();
    await tester.pumpAndSettle();
    expect(builds, 2);
  });
}

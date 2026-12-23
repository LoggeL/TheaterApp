import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/shared/feedback.dart';

final _navigator = GlobalKey<NavigatorState>();

Future<void> _app(WidgetTester tester) => tester.pumpWidget(
  MaterialApp(
    navigatorKey: _navigator,
    navigatorObservers: [ActionMessageObserver()],
    home: const Scaffold(body: Text('Start')),
  ),
);

BuildContext get _page => _navigator.currentState!.overlay!.context;

void _open() => _navigator.currentState!.push(
  MaterialPageRoute<void>(
    builder: (_) => const Scaffold(body: Text('Nächste Seite')),
  ),
);

void main() {
  late int undone;
  setUp(() => undone = 0);

  void delete(WidgetTester tester, {bool forPage = false}) => showDone(
    tester.element(find.byType(Scaffold).last),
    'Cue gelöscht',
    actionLabel: 'Rückgängig',
    onAction: () => undone++,
    forPage: forPage,
  );

  testWidgets('a message with a button goes by itself', (tester) async {
    await _app(tester);
    delete(tester);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 8));
    expect(find.text('Rückgängig'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Cue gelöscht'), findsNothing);
  });

  testWidgets('it does not come along to the next page', (tester) async {
    await _app(tester);
    delete(tester);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));
    _open();
    await tester.pumpAndSettle();
    expect(find.text('Nächste Seite'), findsOneWidget);
    expect(find.text('Cue gelöscht'), findsNothing);
  });

  testWidgets('leaving at once leaves the time to undo', (tester) async {
    await _app(tester);
    delete(tester);
    await tester.pumpAndSettle();
    _open();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Rückgängig').hitTestable(), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Cue gelöscht'), findsNothing);

    // Also on the way back, and the button still does it.
    delete(tester);
    await tester.pumpAndSettle();
    _navigator.currentState!.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    expect(undone, 1);
    expect(find.text('Cue gelöscht'), findsNothing);
  });

  testWidgets('a message about the page behind it keeps its full time', (
    tester,
  ) async {
    await _app(tester);
    _open();
    await tester.pumpAndSettle();
    // Saved and closed in one go.
    delete(tester);
    _navigator.currentState!.pop();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 8));
    expect(find.text('Rückgängig'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Rückgängig'), findsNothing);
  });

  testWidgets('what only helps on this page leaves with it', (tester) async {
    await _app(tester);
    delete(tester, forPage: true);
    await tester.pumpAndSettle();
    _open();
    await tester.pumpAndSettle();
    expect(find.text('Cue gelöscht'), findsNothing);
  });

  testWidgets('a dialog is no other page', (tester) async {
    await _app(tester);
    delete(tester, forPage: true);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));
    showDialog<void>(context: _page, builder: (_) => const AlertDialog());
    await tester.pumpAndSettle();
    expect(find.text('Cue gelöscht'), findsOneWidget);
    _navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('Cue gelöscht'), findsOneWidget);
  });

  testWidgets('with a screen reader it waits and can be closed', (
    tester,
  ) async {
    final platform = tester.platformDispatcher;
    platform.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      accessibleNavigation: true,
    );
    addTearDown(platform.clearAccessibilityFeaturesTestValue);
    await _app(tester);
    delete(tester);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(minutes: 2));
    await tester.pumpAndSettle();
    expect(find.text('Rückgängig'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('Rückgängig'), findsNothing);

    delete(tester);
    await tester.pumpAndSettle();
    _open();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 15));
    expect(find.text('Rückgängig').hitTestable(), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('Rückgängig'), findsNothing);
  });

  testWidgets('a message without a button is as short as ever', (tester) async {
    await _app(tester);
    showDone(tester.element(find.byType(Scaffold)), 'Gespeichert.');
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Gespeichert.'), findsNothing);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/demo_data.dart';
import 'package:theater_app/features/casting/casting.dart';
import 'package:theater_app/features/scripts/scripts.dart';
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show TestServer, signIn;

const _id = DemoData.mainProductionId;

class _MemberServer extends TestServer {
  @override
  JsonMap get user => {...super.user, 'personId': 7, 'role': 'member'};
}

Future<void> _pump(
  WidgetTester tester,
  AppController controller, {
  Size size = const Size(390, 844),
  double scale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.build(Brightness.dark),
      home: Scaffold(body: ProductionsScreen(controller: controller)),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Finder _in(String id, String text) => find.descendant(
  of: find.byKey(ValueKey('production.$id')),
  matching: find.textContaining(text),
);

void main() {
  testWidgets('the own play leads, before a newer one of others', (
    tester,
  ) async {
    final server = _MemberServer()
      ..data['productions'] = [
        {'id': 'winter2027', 'title': 'Neues Stück'},
        {
          'id': 'sommer2026',
          'title': 'Mein Stück',
          'ensemble': [7],
        },
      ];
    final controller = server.controller();
    addTearDown(controller.dispose);
    await signIn(controller);
    await _pump(tester, controller);
    final card = tester.widget<ProductionCard>(find.byType(ProductionCard));
    expect(card.production.id, 'sommer2026');
    expect(
      find.descendant(
        of: find.byType(RowSheet),
        matching: find.text('Neues Stück'),
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the card reads on, learns the lines and shows the cast', (
    tester,
  ) async {
    final controller = TestServer().controller();
    addTearDown(controller.dispose);
    await signIn(controller);
    await _pump(tester, controller);
    // Never opened and no role yet.
    expect(find.text('Lesen'), findsOneWidget);
    expect(find.text('Rolle wählen'), findsOneWidget);
    expect(_in(_id, 'Wird beim Öffnen gespeichert'), findsOneWidget);

    await controller.loadScript(_id);
    final document = controller.scripts[_id]!;
    await controller.setPreference(
      ReaderPreferences.key(_id, 'lastCueId'),
      document.cues.last.id,
    );
    await controller.setPreference(ReaderPreferences.key(_id, 'roles'), [
      document.roles.first.id,
    ]);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Weiterlesen · ${sceneName(document, document.cues.last.sceneId)}',
      ),
      findsOneWidget,
    );
    expect(find.text('Text lernen'), findsOneWidget);
    expect(
      _in(_id, 'Deine Rolle: ${document.roles.first.name}'),
      findsOneWidget,
    );
    expect(_in(_id, 'Auf diesem Gerät gespeichert'), findsOneWidget);

    await tester.tap(find.text('Besetzung'));
    await tester.pumpAndSettle();
    expect(find.byType(ProductionOverviewScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('offline a script without a copy says so', (tester) async {
    final server = TestServer();
    final controller = server.controller();
    addTearDown(controller.dispose);
    await signIn(controller);
    server.offline = true;
    await controller.refresh();
    await _pump(tester, controller);
    expect(_in(_id, 'Nur online verfügbar'), findsOneWidget);
    expect(find.textContaining('Lesen nur online'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('without any play the page says so', (tester) async {
    final server = TestServer()..data['productions'] = <dynamic>[];
    final controller = server.controller();
    addTearDown(controller.dispose);
    await signIn(controller);
    await _pump(tester, controller);
    expect(find.text('Noch kein Drehbuch freigegeben.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('long titles fit small phones, large text and two columns', (
    tester,
  ) async {
    const long = 'Der eingebildete Kranke oder die Heilkunst der Gesellschaft';
    final server = TestServer()
      ..data['productions'] = [
        for (final id in ['winter2027', 'sommer2026', 'winter2025'])
          {'id': id, 'title': long, 'subtitle': long, 'sceneCount': 18},
        {'id': 'old', 'title': long, 'archived': true},
      ];
    final controller = server.controller();
    addTearDown(controller.dispose);
    await signIn(controller);
    for (final (size, scale) in [
      (const Size(320, 3000), 2.0),
      (const Size(844, 390), 1.0),
      (const Size(1040, 800), 1.0),
      (const Size(1040, 3000), 2.0),
    ]) {
      await _pump(tester, controller, size: size, scale: scale);
    }
    final card = tester.getRect(find.byType(ProductionCard));
    await _pump(tester, controller, size: const Size(1040, 800));
    expect(
      tester.getRect(find.byType(ProductionCard)).width,
      lessThan(card.width),
    );
    await tester.pumpWidget(const SizedBox());
  });
}

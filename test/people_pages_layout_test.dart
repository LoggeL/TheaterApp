import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/accounts/accounts.dart';
import 'package:theater_app/features/casting/casting.dart';
import 'package:theater_app/features/ensemble/ensemble.dart';
import 'package:theater_app/features/productions/productions.dart';

import 'app_controller_test.dart' show TestServer, jsonResponse, signIn;
import 'casting_test.dart' show castingServer, mainId;

final _waiting = <JsonMap>{
  {
    'uid': 'w1',
    'name': 'Maximiliane Baumgartner-Lindenthal',
    'email': 'maximiliane.baumgartner-lindenthal@example.test',
    'personId': null,
    'status': 'pending',
    'identityReady': true,
    'emailVerified': false,
    'botCheck': 'missing',
    'version': 1,
    'createdAt': '2026-09-11T10:00:00Z',
  },
}.toList();

TestServer _server() {
  final server = castingServer();
  final casting = server.override!;
  server.override = (request) => request.url.path.contains('/admin/accounts')
      ? Future.value(
          jsonResponse({
            'members': server.data['members'],
            'accounts': _waiting,
            'productions': server.data['productions'],
          }),
        )
      : casting(request);
  return server;
}

final _pages = <String, Widget Function(AppController)>{
  'people': (c) => AccountsAdminScreen(controller: c),
  'approval': (c) => AccountApprovalScreen(
    controller: c,
    account: _waiting.single,
    accounts: _waiting,
  ),
  'person': (c) =>
      MemberEditorScreen(controller: c, member: c.memberRecords.first),
  'new person': (c) => MemberEditorScreen(controller: c),
  'roles': (c) => RolesAdminScreen(controller: c),
  'plays': (c) => ProductionsAdminScreen(controller: c),
  'play': (c) => ProductionEditorScreen(
    controller: c,
    production: c.productionRecords.firstWhere((p) => p['id'] == mainId),
  ),
  'script roles': (c) => ScriptRolesScreen(controller: c),
  'casting': (c) => CastingScreen(controller: c, productionId: mainId),
  'ensembles': (c) => EnsemblesAdminScreen(controller: c),
  'production': (c) =>
      ProductionOverviewScreen(controller: c, productionId: mainId),
};

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  for (final MapEntry(key: name, value: page) in _pages.entries) {
    for (final (size, scale) in [
      (const Size(320, 568), 2.0),
      (const Size(844, 390), 1.0),
      (const Size(1280, 800), 1.0),
    ]) {
      testWidgets(
        '$name fits ${size.width.round()} px at text scale $scale down to '
        'the end',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final controller = _server().controller();
          addTearDown(controller.dispose);
          await signIn(controller);
          await tester.pumpWidget(
            MaterialApp(
              theme: StageTheme.build(Brightness.light),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: page(controller),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final list = tester
              .stateList<ScrollableState>(find.byType(Scrollable))
              .where((s) => s.axisDirection == AxisDirection.down)
              .first
              .position;
          while (list.extentAfter > 0) {
            list.jumpTo(
              (list.pixels + list.viewportDimension).clamp(
                0,
                list.maxScrollExtent,
              ),
            );
            await tester.pump();
            expect(tester.takeException(), isNull, reason: '${list.pixels}');
          }
        },
      );
    }
  }

  testWidgets('the rights sheet fits 320 px at text scale 2.0', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = _server().controller();
    addTearDown(controller.dispose);
    await signIn(controller);
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          body: AccountRightsSheet(
            controller: controller,
            account: const {'uid': 'u', 'role': 'member', 'version': 1},
            name: 'Kim Kulisse',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

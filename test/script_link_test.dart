import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:theater_app/app/deep_links.dart';
import 'package:theater_app/app/shell/app_navigation.dart';
import 'package:theater_app/app/shell/app_section.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/device_services.dart';
import 'package:theater_app/features/scripts/scripts.dart';

import 'app_controller_test.dart' show jsonResponse, signIn;
import 'script_server_fixture.dart';

/// Where skript.logge.top?play=ID leads (docs/script-editor.md).
String _address(String play) =>
    'https://app.kolpingtheater-ramsen.de/?target='
    '${Uri.encodeComponent('theaterapp://app/productions/${Uri.encodeComponent(play)}')}';

/// The app around the router, as `TheaterApp` wires it: a target that came
/// before the sign-in is opened once there is access.
class _App {
  _App(this.controller) {
    router = DeepLinkRouter(
      controller: controller,
      navigator: navigator,
      messenger: messenger,
      isMounted: () => true,
    );
    controller.addListener(() {
      if (!controller.hasAccess || !router.hasPending) return;
      final target = router.takePending()!;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => router.handle(target),
      );
    });
  }
  final AppController controller;
  final navigator = GlobalKey<NavigatorState>();
  final messenger = GlobalKey<ScaffoldMessengerState>();
  final selection = ValueNotifier(AppSection.today.index);
  late final DeepLinkRouter router;

  Future<void> pump(WidgetTester tester) => tester.pumpWidget(
    AppNavigationScope(
      selection: selection,
      controller: controller,
      child: MaterialApp(
        navigatorKey: navigator,
        scaffoldMessengerKey: messenger,
        theme: StageTheme.build(Brightness.light),
        home: Scaffold(body: ProductionsScreen(controller: controller)),
      ),
    ),
  );

  void open(String play) =>
      router.handle(AppTarget.fromWebUri(Uri.parse(_address(play)))!);

  Future<void> close(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  }
}

String _openScript(WidgetTester tester) => tester
    .widget<ScriptReaderScreen>(find.byType(ScriptReaderScreen))
    .productionId;

void main() {
  test('the address of a play', () {
    expect(
      _address('winterstueck2027'),
      'https://app.kolpingtheater-ramsen.de/?target='
      'theaterapp%3A%2F%2Fapp%2Fproductions%2Fwinterstueck2027',
    );
    for (final play in ['winterstueck2027', 'Stück 1/2', 'a&b=c']) {
      final target = AppTarget.fromWebUri(Uri.parse(_address(play)))!;
      expect((target.kind, target.id), ('productions', play));
    }
  });

  testWidgets('opens the play at once when signed in', (tester) async {
    final app = _App(ScriptServer().controller());
    await signIn(app.controller);
    await app.pump(tester);
    app.open(playId);
    await tester.pumpAndSettle();
    expect(_openScript(tester), playId);
    expect(app.selection.value, AppSection.scripts.index);
    await app.close(tester);
  });

  testWidgets('waits for the sign-in and the first plays after it', (
    tester,
  ) async {
    final server = ScriptServer();
    // The plays arrive only after the account has access.
    final gate = Completer<void>();
    server.override = (request) => request.url.path.contains('/snapshot')
        ? gate.future.then((_) => jsonResponse(server.data))
        : null;
    final app = _App(server.controller());
    await app.controller.init();
    await app.pump(tester);
    app.open(playId);
    await tester.pumpAndSettle();
    expect(app.router.hasPending, isTrue);
    expect(find.byType(ScriptReaderScreen), findsNothing);

    final done = signIn(app.controller);
    await tester.pumpAndSettle();
    expect(app.controller.hasAccess, isTrue);
    expect(app.controller.productionById(playId), isNull);
    expect(find.byType(ScriptReaderScreen), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    gate.complete();
    await done;
    await tester.pumpAndSettle();
    expect(_openScript(tester), playId);
    await app.close(tester);
  });

  testWidgets('an unknown play leads to the list', (tester) async {
    final app = _App(ScriptServer().controller());
    await signIn(app.controller);
    await app.pump(tester);
    app.open('gibt-es-nicht');
    await tester.pumpAndSettle();
    expect(find.byType(ScriptReaderScreen), findsNothing);
    expect(app.selection.value, AppSection.scripts.index);
    expect(find.text('Dieses Stück gibt es nicht (mehr).'), findsOneWidget);
    await app.close(tester);
  });

  testWidgets('a play that has just been added is found', (tester) async {
    final server = ScriptServer();
    final app = _App(server.controller());
    await signIn(app.controller);
    await app.pump(tester);
    server.data['productions'] = [
      ...server.data['productions'] as List,
      {'id': 'frisch', 'title': 'Frisch dazu', 'scriptSource': 'app'},
    ];
    app.open('frisch');
    await tester.pumpAndSettle();
    expect(_openScript(tester), 'frisch');
    await app.close(tester);
  });

  testWidgets('without a connection the list says why', (tester) async {
    final server = ScriptServer();
    final app = _App(server.controller());
    await signIn(app.controller);
    await app.pump(tester);
    server.override = (request) => throw http.ClientException('test offline');
    app.open('gibt-es-nicht');
    await tester.pumpAndSettle();
    expect(
      find.text('Ohne Verbindung ist dieses Stück nicht zu finden.'),
      findsOneWidget,
    );
    await app.close(tester);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/device_services.dart';
import 'package:theater_app/core/json.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/me/ui/widgets/logout_button.dart';
import 'package:theater_app/features/script_editor/data/script_backend.dart'
    show UnsentKind;
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/state/script_editor_session.dart';
import 'package:theater_app/features/scripts/data/script_writing.dart';
import 'package:theater_app/features/settings/settings.dart';
import 'package:theater_app/features/sync/sync.dart';

import 'app_controller_test.dart' show signIn;
import 'script_editor_open_test.dart' show AppServer;
import 'script_editor_session_fixture.dart' as fixture;
import 'script_editor_session_fixture.dart' show SessionTester, teaPlay;
import 'script_server_fixture.dart' show playId;

/// Text that waits, that needs a decision and of a deleted draft.
const _waiting = {
  'pending': [
    {'op': 'scene.renumber'},
  ],
};
const _undecided = <String, dynamic>{};
const _lost = {'title': 'Der letzte Bus', 'text': 'Endstation.'};

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  late AppServer server;
  late MemoryLocalStore store;
  late MemoryCredentialStore credentials;
  late AppController controller;
  late String title;

  Future<void> signedIn() async {
    controller = server.controller(store: store, credentials: credentials);
    await signIn(controller);
    title = '„${controller.productionById(playId)!.title}“';
  }

  setUp(() {
    final play = teaPlay();
    server = AppServer(
      fixture.ScriptServer(
        ScriptSource(
          productionId: playId,
          roles: play.roles,
          scenes: play.scenes,
          blocks: play.blocks,
        ),
      ),
    );
    store = MemoryLocalStore();
    credentials = MemoryCredentialStore();
  });

  Future<void> keep(JsonMap record, {UnsentKind kind = UnsentKind.open}) =>
      controller.scriptBackend!.write(
        kind.key(playId, '1'),
        record,
        unsent: true,
      );

  Future<void> pump(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(600, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: StageTheme.build(Brightness.light), home: page),
    );
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  }

  Widget settings() => SettingsScreen(
    controller: controller,
    devices: DeviceServices(
      controller,
      onTarget: (_) {},
      onForegroundMessage: (_) {},
    ),
  );

  testWidgets('the settings do not say that everything was sent', (
    tester,
  ) async {
    await signedIn();
    await pump(tester, settings());
    expect(find.text('Alles übertragen'), findsOneWidget);
    // The page is open while something is written elsewhere.
    await keep(_waiting);
    await tester.pumpAndSettle();
    expect(find.text('Alles übertragen'), findsNothing);
    expect(find.text('Drehbuchtext wartet noch'), findsOneWidget);
    await keep(_undecided);
    await tester.pumpAndSettle();
    expect(
      find.text('Drehbuchtext braucht deine Entscheidung'),
      findsOneWidget,
    );
    await close(tester);
  });

  testWidgets('offline the settings name it as well', (tester) async {
    await signedIn();
    await keep(_waiting);
    server.offline = true;
    await controller.refresh();
    await pump(tester, settings());
    expect(find.text('Offline · Drehbuchtext wartet noch'), findsOneWidget);
    await close(tester);
  });

  testWidgets('the sync page lists what is only on this device', (
    tester,
  ) async {
    await signedIn();
    await keep(_waiting);
    await keep(_lost, kind: UnsentKind.lost);
    await pump(tester, SyncScreen(controller: controller));
    expect(find.text('Alles auf dem aktuellen Stand.'), findsNothing);
    expect(find.text('Drehbuchtext zu $title'), findsOneWidget);
    expect(find.text('Wartet auf Übertragung'), findsOneWidget);
    expect(find.text('Der letzte Bus'), findsOneWidget);
    await close(tester);
  });

  testWidgets('syncing sends the text of scripts, too', (tester) async {
    await signedIn();
    final editor = await tester.during(
      ScriptEditorSession.open(controller, playId),
    );
    await tester.pass(1);
    server.cut = true;
    editor.updateBlock('b2', text: 'Aus dem Funkloch');
    await tester.pass(2);
    await tester.close(editor);
    server.cut = false;
    await controller.refresh();
    await pump(tester, SyncScreen(controller: controller));
    expect(find.text('Drehbuchtext zu $title'), findsOneWidget);
    await tester.tap(find.text('Jetzt synchronisieren'));
    await tester.pass(2);
    await tester.pumpAndSettle();
    expect(server.script.model.block('b2')!.text, 'Aus dem Funkloch');
    expect(find.text('Alles übertragen'), findsOneWidget);
    expect(find.text('Alles auf dem aktuellen Stand.'), findsOneWidget);
    await close(tester);
  });

  testWidgets('signing out names the text, and it is there again', (
    tester,
  ) async {
    await signedIn();
    await keep(_waiting);
    await keep(_lost, kind: UnsentKind.lost);
    server.offline = true;
    await controller.refresh();
    await pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => confirmLogout(context, controller),
          child: const Text('Los'),
        ),
      ),
    );
    await tester.tap(find.text('Los'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        'Drehbuchtext zu $title und „Der letzte Bus“ ist noch nicht '
        'übertragen. Er bleibt auf diesem Gerät',
      ),
      findsOneWidget,
    );
    expect(find.text('Erst synchronisieren'), findsNothing);
    // Nothing gets lost by it.
    expect(find.text('Trotzdem abmelden'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Abmelden'));
    await tester.pumpAndSettle();
    expect(controller.user, isNull);
    expect(controller.unsentScripts.value.waiting, isEmpty);
    await close(tester);

    server.offline = false;
    await signedIn();
    await controller.loadUnsentScripts();
    expect(controller.unsentScripts.value.waiting, {playId});
    expect(
      controller.unsentScripts.value.lost[playId]!.text,
      contains('Endstation.'),
    );
    controller.dispose();
  });

  testWidgets('a script that is closed by now leaves no copy here', (
    tester,
  ) async {
    await signedIn();
    final backend = controller.scriptBackend!;
    const copies = ['script_source:$playId', 'script_log:$playId'];
    for (final key in copies) {
      await backend.write(key, {'source': 'Unveröffentlicht'});
    }
    await controller.refresh();
    expect(await backend.read(copies.first), isNotNull);
    await keep(_waiting);

    server.data['productions'] = [
      for (final p in jsonList(server.data['productions']).map(jsonMap))
        p['id'] == playId ? {...p, 'scriptClosed': true} : p,
    ];
    await controller.refresh();
    expect(controller.canEditScript(playId), isFalse);
    // First it has to be known what becomes of the text that waits.
    expect(await backend.read(copies.first), isNotNull);
    expect(controller.unsettledScripts, {playId});
    await backend.remove(UnsentKind.open.key(playId, '1'), unsent: true);
    await controller.refresh();
    for (final key in copies) {
      expect(await backend.read(key), isNull);
    }
    controller.dispose();
  });

  testWidgets('online it can be sent before signing out', (tester) async {
    await signedIn();
    await keep(_waiting);
    await pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => confirmLogout(context, controller),
          child: const Text('Los'),
        ),
      ),
    );
    await tester.tap(find.text('Los'));
    await tester.pumpAndSettle();
    expect(find.text('Erst synchronisieren'), findsOneWidget);
    await tester.tap(find.text('Hierbleiben'));
    await tester.pumpAndSettle();
    expect(controller.user, isNotNull);
    await close(tester);
  });
}

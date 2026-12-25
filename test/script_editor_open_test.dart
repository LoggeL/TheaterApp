import 'dart:convert';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/json.dart';
import 'package:theater_app/data/api_client.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/state/script_editor_session.dart';
import 'package:theater_app/features/scripts/data/script_writing.dart';

import 'app_controller_test.dart' show jsonResponse, signIn;
import 'script_editor_session_fixture.dart' as fixture;
import 'script_editor_session_fixture.dart' show SessionTester, teaPlay;
import 'script_server_fixture.dart' show ScriptServer, playId;

/// Where the store keeps what belongs to the signed-in account.
final _account = base64Url.encode(
  utf8.encode('https://theater.example.invalid\nmember-a'),
);

/// The whole app's server, the script itself kept by the other fixture.
class AppServer extends ScriptServer {
  AppServer(this.script);
  final fixture.ScriptServer script;
  bool cut = false, deleted = false, mayWrite = true;
  final asked = <String>[];

  @override
  JsonMap get user => {
    ...super.user,
    if (!mayWrite) 'permissions': const <String>[],
  };

  @override
  Future<http.Response> handle(http.Request request) async {
    // The app ends every address with a slash.
    final path = request.url.path.replaceFirst(RegExp(r'/$'), '');
    if (!path.contains('/productions/$playId/script/')) {
      if (path.contains('/script/')) return _missing;
      return super.handle(request);
    }
    asked.add('${request.method} ${path.split('/').last}');
    if (cut) throw http.ClientException('test offline');
    if (deleted) return _missing;
    try {
      return jsonResponse(
        script.handle(
          'Leo',
          request.method,
          '$path?${request.url.query}',
          request.body.isEmpty ? null : fixture.decoded(request.body),
        ),
      );
    } on ApiException catch (e) {
      return jsonResponse({'error': e.message, 'code': ?e.code}, e.statusCode);
    }
  }

  static http.Response get _missing => jsonResponse({
    'error': 'Produktion nicht gefunden.',
    'code': 'not_found',
  }, 404);

  /// Somebody deletes the play for all.
  void delete() {
    deleted = true;
    data['productions'] = [
      for (final p in jsonList(data['productions']).map(jsonMap))
        if (p['id'] != playId) p,
    ];
  }
}

void main() {
  late AppServer server;
  late MemoryLocalStore store;
  late AppController controller;

  /// Signs in and hands over to [body]; afterwards nothing may be running.
  void app(String description, Future<void> Function(WidgetTester) body) =>
      testWidgets(description, (tester) async {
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
        controller = server.controller(store: store);
        await signIn(controller);
        await body(tester);
        controller.dispose();
      });

  app('Wer es zweimal öffnet, bekommt dieselbe Sitzung', (tester) async {
    final first = ScriptEditorSession.open(controller, playId);
    final second = ScriptEditorSession.open(controller, playId);
    final editor = await tester.during(first);
    expect(await tester.during(second), same(editor));
    expect(server.asked.where((a) => a == 'GET source'), hasLength(1));
    editor.updateBlock('b2', text: 'Heiß!');
    editor.dispose();
    // Still open for the other one.
    await tester.pass(2);
    expect(server.script.model.block('b2')!.text, 'Heiß!');
    editor.updateBlock('b2', text: 'Kalt!');
    editor.dispose();
    await tester.during(editor.closed);
    expect(server.script.model.block('b2')!.text, 'Kalt!');

    final again = await tester.during(
      ScriptEditorSession.open(controller, playId),
    );
    expect(again, isNot(same(editor)));
    expect(again.block('b2').value!.text, 'Kalt!');
    await tester.close(again);
  });

  app('Schließen und gleich wieder öffnen verliert nichts', (tester) async {
    final editor = await tester.during(
      ScriptEditorSession.open(controller, playId),
    );
    editor
      ..updateBlock('b2', text: 'Letztes Wort')
      ..dispose();
    final next = await tester.during(
      ScriptEditorSession.open(controller, playId),
    );
    expect(next.block('b2').value!.text, 'Letztes Wort');
    await tester.pass(3);
    expect(next.saveState, SaveState.saved);
    await tester.close(next);
  });

  group('Die Kopie auf dem Gerät', () {
    Future<List<String>> copies([LocalStore? of]) async => [
      for (final key in await (of ?? store).keys(_account))
        if (key.startsWith('script_')) key,
    ];

    /// The script was open once, and somebody else wrote in it.
    Future<void> read(WidgetTester tester) async {
      final editor = await tester.during(
        ScriptEditorSession.open(controller, playId),
      );
      await tester.pass(2);
      await tester.close(editor);
      expect(await copies(), contains('script_source:$playId'));
    }

    app('geht mit dem Stück, auch wenn niemand den Editor öffnet', (
      tester,
    ) async {
      await read(tester);
      await tester.during(controller.refresh());
      expect(await copies(), isNotEmpty, reason: 'still theirs');
      server.delete();
      await tester.during(controller.refresh());
      expect(await copies(), isEmpty);
    });

    app('geht mit dem Recht', (tester) async {
      await read(tester);
      server.mayWrite = false;
      await tester.during(controller.refresh());
      expect(controller.productionById(playId), isNotNull);
      expect(controller.canEditScripts, isFalse);
      expect(await copies(), isEmpty);
    });

    app('bleibt, solange der Abgleich nichts Sicheres sagt', (tester) async {
      await read(tester);
      final kept = await copies();
      server
        ..delete()
        ..offline = true;
      await tester.during(controller.refresh());
      expect(await copies(), kept, reason: 'without a connection');
      server.offline = false;
      server.data['scriptService'] = {'available': false};
      await tester.during(controller.refresh());
      expect(await copies(), kept, reason: 'without the plays');
      server.data['scriptService'] = {'available': true};
      await tester.during(controller.refresh());
      expect(await copies(), isEmpty);
    });

    app('eines früheren Starts geht auch, wenn sich nichts geändert hat', (
      tester,
    ) async {
      await read(tester);
      final left = {
        for (final key in await copies())
          key: (await store.read(_account, key))!,
      };
      server.delete();
      await tester.during(controller.refresh());
      for (final MapEntry(:key, :value) in left.entries) {
        await store.write(_account, key, value);
      }
      final again = server.controller(store: store);
      await tester.during(signIn(again));
      await tester.during(again.refresh(silent: true));
      expect(await copies(), isEmpty);
      again.dispose();
    });
  });

  app('Ohne Drehbuch und ohne Konto sagt das Öffnen, warum', (tester) async {
    expect(
      await tester.failure(
        tester.during(ScriptEditorSession.open(controller, 'gibt-es-nicht')),
      ),
      isA<ApiException>().having((e) => e.statusCode, 'Status', 404),
    );
    await controller.logout();
    expect(
      await tester.failure(
        tester.during(ScriptEditorSession.open(controller, playId)),
      ),
      isA<ApiException>(),
    );
  });

  app('Offline geschrieben, abgemeldet, wieder da: es geht hinaus', (
    tester,
  ) async {
    final editor = await tester.during(
      ScriptEditorSession.open(controller, playId),
    );
    server.cut = true;
    editor.updateBlock('b2', text: 'Aus dem Funkloch');
    await tester.pass(3);
    expect(editor.saveState, SaveState.offline);
    await tester.close(editor);

    // Signing out takes the script off this device, not what is unsent.
    await controller.logout();
    expect(server.script.model.block('b2')!.text, 'Der Tee ist kalt.');
    server.cut = false;
    controller.dispose();
    controller = server.controller(
      store: store,
      credentials: MemoryCredentialStore(),
    );
    await signIn(controller);
    await controller.loadUnsentScripts();
    server.asked.clear();
    await tester.during(ScriptEditorSession.sendWaiting(controller));
    expect(server.script.model.block('b2')!.text, 'Aus dem Funkloch');

    // Nothing is waiting any more, so nothing is asked for.
    server.asked.clear();
    await tester.during(ScriptEditorSession.sendWaiting(controller));
    expect(server.asked, isEmpty);
  });

  app('Im Hintergrund wird nicht nachgesehen', (tester) async {
    final editor = await tester.during(
      ScriptEditorSession.open(controller, playId),
    );
    await tester.pass(4);
    for (final state in ['inactive', 'hidden', 'paused']) {
      tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.values.byName(state),
      );
    }
    await tester.pass(1);
    server.asked.clear();
    await tester.pass(20);
    expect(server.asked, isEmpty);
    for (final state in ['hidden', 'inactive', 'resumed']) {
      tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.values.byName(state),
      );
    }
    await tester.pass(4);
    expect(server.asked, isNotEmpty);
    await tester.close(editor);
  });
}

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/script_editor/domain/free/free_text.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/story/story_access.dart';
import 'package:theater_app/features/script_editor/state/scene_structure.dart';

import 'app_controller_test.dart' show jsonResponse, signIn;
import 'script_editor_session_fixture.dart' show Device, SessionTester, teaPlay;
import 'script_editor_session_fixture.dart' as written show ScriptServer;
import 'script_editor_ui_memory.dart';
import 'script_server_fixture.dart';

/// Puts scenes in order like the server of docs/script-editor.md, step by step
/// as the test wants.
class StructureServer extends ScriptServer {
  StructureServer({bool feature = true}) {
    if (!feature) return;
    final capabilities = jsonMap(data['capabilities']);
    data['capabilities'] = {
      ...capabilities,
      'features': [...jsonList(capabilities['features']), 'scriptDraft'],
    };
  }

  /// What it was asked to put in order, and what it was told to drop.
  final sent = <JsonMap>[], dropped = <String>[];
  int asked = 0, _count = 0;

  /// The runs it knows, with what it says about each.
  final runs = <String, JsonMap>{};

  /// Refuses the next one with this.
  http.Response? refusal;
  bool lost = false;

  void finish(List<JsonMap> lines) =>
      runs[runs.keys.last] = {'state': 'done', 'lines': lines};

  @override
  Future<http.Response> handle(http.Request request) async {
    final parts = request.url.path.replaceFirst(RegExp(r'/$'), '').split('/');
    if (!parts.contains('structure')) return super.handle(request);
    if (request.method == 'GET') asked++;
    if (lost) throw http.ClientException('test offline');
    final job = Uri.decodeComponent(parts.last);
    switch (request.method) {
      case 'POST':
        final answer = refusal;
        refusal = null;
        if (answer != null) return answer;
        if (runs.values.any((run) => run['state'] != 'done')) {
          return jsonResponse({'error': 'Moment noch.', 'code': 'busy'}, 409);
        }
        sent.add(jsonMap(jsonDecode(request.body)));
        final id = 'job ${++_count}';
        runs[id] = {'state': 'waiting'};
        return jsonResponse({'job': id, 'state': 'waiting'});
      case 'DELETE':
        dropped.add(job);
        runs.remove(job);
        return jsonResponse({'ok': true});
      default:
        return runs[job] == null
            ? jsonResponse({'error': 'Weg.', 'code': 'not_found'}, 404)
            : jsonResponse(runs[job]!);
    }
  }
}

/// The script by the lake in the hands of its author.
class FreeEditor extends MemoryEditor implements ScriptEditorStructuring {
  FreeEditor() : super(lakeSource(), isDraft: true) {
    access.value = const StoryAccess(isOwner: true, hasStory: true);
  }
  @override
  final ValueNotifier<bool?> structuring = ValueNotifier(true);
}

void main() {
  late StructureServer server;
  late AppController controller;
  late FreeEditor editor;
  late SceneStructure structure;
  var told = 0;

  Future<void> begin({bool feature = true}) async {
    server = StructureServer(feature: feature);
    controller = server.controller(store: MemoryLocalStore());
    await signIn(controller);
    editor = FreeEditor();
    structure = SceneStructure(
      controller,
      editor,
      poll: const Duration(milliseconds: 5),
    )..addListener(() => told++);
    told = 0;
    addTearDown(structure.dispose);
    addTearDown(controller.dispose);
  }

  /// Waits until [test] is true.
  Future<void> until(bool Function() test) async {
    for (var i = 0; i < 2000 && !test(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    expect(test(), isTrue, reason: 'dauert zu lange');
  }

  const text = 'Es dämmert. Komm rein! Gleich, sagt sie nicht.\nDOC: Hallo.';
  final lines = [
    {'kind': 'direction', 'role': null, 'text': 'Es dämmert.'},
    {'kind': 'dialogue', 'role': 'BENNO', 'text': 'Komm rein!'},
    {'kind': 'direction', 'role': '', 'text': 'Gleich, sagt sie nicht.'},
    {'kind': 'dialogue', 'role': 'DOC', 'text': 'Hallo.'},
  ];

  test('fragt nach, bis es fertig ist, und ändert dabei nichts', () async {
    await begin();
    expect((structure.allowed, structure.available), (true, true));
    editor.updateScene('s2', draft: text);
    await structure.start('s2', text);
    expect(server.sent.single, {'sceneId': 's2', 'text': text});
    expect(structure.run('s2')!.state, StructureState.running);
    expect(structure.run('s1'), isNull);
    // A long scene takes minutes.
    await until(() => server.asked > SceneStructure.patience + 5);
    expect(structure.run('s2')!.state, StructureState.running);
    server.runs['job 1'] = {'state': 'running'};
    final before = server.asked;
    await until(() => server.asked > before + 1);
    server.finish(lines);
    await until(() => structure.run('s2')!.state != StructureState.running);
    final run = structure.run('s2')!;
    expect(
      (run.state, run.text, run.reason),
      (StructureState.done, text, null),
    );
    expect(run.plan!.newRoles, ['DOC']);
    expect(sameWords(text, run.plan!), isTrue);
    expect(told, 2, reason: 'begonnen und fertig');
    expect(editor.draft('s2').value, text);
    final asked = server.asked;
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(server.asked, asked);

    applyStructure(editor, 's2', run.plan!);
    expect(editor.draft('s2').value, '');
    structure.cancel('s2');
    expect(structure.run('s2'), isNull);
    expect(server.dropped, isEmpty, reason: 'sie war schon fertig');
  });

  test('fehlt der Antwort ein Wort, wird nichts daraus', () async {
    await begin();
    await structure.start('s2', text);
    server.finish(lines.sublist(1));
    await until(() => structure.run('s2')!.state == StructureState.failed);
    expect(structure.run('s2')!.reason, StructureFailure.words);
    expect(structure.run('s2')!.plan, isNull);
  });

  test('der Server sagt, woran es lag', () async {
    await begin();
    for (final (reason, failure) in [
      ('words', StructureFailure.words),
      ('timeout', StructureFailure.timeout),
      ('failed', StructureFailure.failed),
      ('etwas Neues', StructureFailure.failed),
    ]) {
      await structure.start('s2', text);
      server.runs[server.runs.keys.last] = {
        'state': 'failed',
        'reason': reason,
      };
      await until(() => structure.run('s2')!.state == StructureState.failed);
      expect(structure.run('s2')!.reason, failure);
      server.runs.clear();
    }
  });

  test('was der Server nicht annimmt', () async {
    await begin();
    for (final (status, code, failure) in [
      (413, 'too_long', StructureFailure.tooLong),
      (409, 'busy', StructureFailure.busy),
      (429, 'limit', StructureFailure.limit),
      (503, 'unavailable', StructureFailure.unavailable),
      (403, null, StructureFailure.failed),
      (404, 'not_found', StructureFailure.failed),
    ]) {
      server.refusal = jsonResponse({'error': 'Nein.', 'code': ?code}, status);
      await structure.start('s2', text);
      expect(structure.run('s2')!.reason, failure, reason: '$status');
    }
    server.lost = true;
    await structure.start('s2', text);
    expect(structure.run('s2')!.reason, StructureFailure.offline);
    server.lost = false;
    await structure.start('s2', 'Zu lang. ' * 4000);
    expect(structure.run('s2')!.reason, StructureFailure.tooLong);
    expect(server.sent, isEmpty);
    await structure.start('s2', ' \n ');
    expect(structure.run('s2'), isNull, reason: 'da steht nichts');
    expect(server.sent, isEmpty);
  });

  test('ohne Netz wird weiter gefragt, aber nicht ewig', () async {
    await begin();
    await structure.start('s2', text);
    server.lost = true;
    final asked = server.asked;
    await until(() => server.asked > asked + 5);
    expect(structure.run('s2')!.state, StructureState.running);
    server
      ..lost = false
      ..finish(lines);
    await until(() => structure.run('s2')!.state == StructureState.done);

    await structure.start('s2', text);
    server.lost = true;
    await until(() => structure.run('s2')!.state == StructureState.failed);
    expect(structure.run('s2')!.reason, StructureFailure.offline);
  });

  test('ein neu gestarteter Server beginnt einmal von vorn', () async {
    await begin();
    await structure.start('s2', text);
    server.runs.clear();
    await until(() => server.sent.length == 2);
    expect(structure.run('s2')!.state, StructureState.running);
    server.finish(lines);
    await until(() => structure.run('s2')!.state == StructureState.done);

    await structure.start('s2', text);
    server.runs.clear();
    await until(() => server.sent.length == 4);
    server.runs.clear();
    await until(() => structure.run('s2')!.state == StructureState.failed);
    expect(structure.run('s2')!.reason, StructureFailure.failed);
    expect(server.sent, hasLength(4));
  });

  test('abgebrochen sagt es dem Server und fragt nicht mehr', () async {
    await begin();
    await structure.start('s2', text);
    structure.cancel('s2');
    expect(structure.run('s2'), isNull);
    await until(() => server.dropped.isNotEmpty);
    final asked = server.asked;
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(server.asked, lessThanOrEqualTo(asked + 1));
    // While it is only on its way.
    final starting = structure.start('s2', text);
    structure.cancel('s2');
    await starting;
    expect(structure.run('s2'), isNull);
    expect(server.runs, isEmpty);
    // Begun anew, the first one is gone before the second one comes.
    await structure.start('s2', text);
    await structure.start('s2', '$text Und noch was.');
    expect(structure.run('s2')!.state, StructureState.running);
    expect(server.runs, hasLength(1));
    // Without a connection the server forgets by itself.
    server.lost = true;
    structure.cancel('s2');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  });

  test(
    'inzwischen geändert ist es überholt, zurückgenommen wieder nicht',
    () async {
      await begin();
      editor.updateScene('s2', draft: text);
      await structure.start('s2', text);
      expect(structure.isOutdated('s2'), isFalse);
      told = 0;
      editor.updateScene('s2', draft: '$text Neu.');
      expect(structure.isOutdated('s2'), isTrue);
      editor.updateScene('s2', draft: '$text Neu und mehr.');
      editor.updateScene('s1', draft: 'Woanders.');
      expect(told, 1);
      editor.updateScene('s2', draft: text);
      expect((structure.isOutdated('s2'), told), (false, 2));
      editor.updateScene('s2', draft: '');
      expect(structure.isOutdated('s2'), isTrue);
      expect(structure.isOutdated('s1'), isFalse);
      // Without the scene nobody waits for it.
      editor.deleteScene('s2');
      expect(structure.run('s2'), isNull);
      await until(() => server.dropped.isNotEmpty);
    },
  );

  test('nur wer darf, und nur wenn es gerade geht', () async {
    await begin();
    editor.structuring.value = false;
    expect((structure.allowed, structure.available), (true, false));
    expect(told, 1);
    editor.structuring.value = null;
    expect((structure.allowed, structure.available), (false, false));
    await begin(feature: false);
    expect((structure.allowed, structure.available), (false, false));
  });

  testWidgets('der Editor hört mit den Antworten, ob es geht', (tester) async {
    final script = written.ScriptServer(teaPlay())
      ..share('Leo', const StoryAccess(isOwner: true, hasStory: true));
    final device = _Structuring(script, 'Leo')..works = true;
    final editor = await tester.open(device);
    expect(editor.structuring.value, isTrue);
    device.works = false;
    await tester.pass(8);
    expect(editor.structuring.value, isFalse);
    editor.updateBlock('b1', text: 'Tee?');
    await tester.pass(1);
    expect(editor.structuring.value, isFalse, reason: 'dort steht es nicht');
    script.share('Leo', const StoryAccess());
    device.works = null;
    await tester.pass(8);
    expect(editor.structuring.value, isNull);
    await tester.close(editor);
  });
}

/// Says with the script whether scenes can be put in order.
class _Structuring extends Device {
  _Structuring(super.server, super.member);
  bool? works;

  @override
  Future<JsonMap> request(
    String path, {
    String method = 'GET',
    JsonMap? body,
  }) async => {
    ...await super.request(path, method: method, body: body),
    if (path.contains('/source') || path.contains('/changes'))
      'structure': ?works,
  };
}

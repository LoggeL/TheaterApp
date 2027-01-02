import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/story/story_access.dart';
import 'package:theater_app/features/script_editor/state/story_ai.dart';

import 'app_controller_test.dart' show jsonResponse, signIn;
import 'script_editor_session_fixture.dart' show Device, SessionTester, teaPlay;
import 'script_editor_session_fixture.dart' as written show ScriptServer;
import 'script_editor_ui_memory.dart';
import 'script_server_fixture.dart';

/// Mock server implementing the frozen `#8` + `#11` Story AI HTTP contract.
class StoryAiServer extends ScriptServer {
  StoryAiServer({bool feature = true, this.available = true}) {
    if (!feature) return;
    final capabilities = jsonMap(data['capabilities']);
    data['capabilities'] = {
      ...capabilities,
      'features': [...jsonList(capabilities['features']), 'storyAi'],
    };
  }

  bool available;
  JsonMap? active;
  final List<JsonMap> runs = [];
  final Map<String, JsonMap> lastResults = {};
  final Map<String, JsonMap> jobs = {};
  final List<JsonMap> started = [];
  final List<String> cancelled = [];
  int overviewCalls = 0;
  int pollCalls = 0;
  int _jobCounter = 0;

  /// Optional queued responses for the next POST /script/ai.
  final List<http.Response> startResponses = [];
  bool aiOffline = false;

  String _lastKey(String action, String? sceneId) =>
      '$action|${sceneId ?? ''}';

  void setLast(
    String action, {
    String? sceneId,
    required String at,
    int seq = 5,
    bool changed = false,
    required int count,
    required JsonMap result,
  }) {
    final k = _lastKey(action, sceneId);
    lastResults[k] = {
      'action': action,
      'sceneId': sceneId,
      'at': at,
      'seq': seq,
      'changed': changed,
      'result': result,
    };
    runs.removeWhere(
      (r) => r['action'] == action && (r['sceneId'] ?? '') == (sceneId ?? ''),
    );
    runs.insert(0, {
      'action': action,
      'sceneId': sceneId,
      'at': at,
      'seq': seq,
      'changed': changed,
      'count': count,
    });
  }

  void finishJob(
    String jobId, {
    required String action,
    String? sceneId,
    required JsonMap result,
    required int count,
    String at = '2026-12-26T14:30:00.000Z',
    int seq = 5,
    bool changed = false,
  }) {
    jobs[jobId] = {
      'state': 'done',
      'action': action,
      'sceneId': sceneId,
      'at': at,
      'seq': seq,
      'changed': changed,
      'result': result,
    };
    if (active?['job'] == jobId) active = null;
    setLast(
      action,
      sceneId: sceneId,
      at: at,
      seq: seq,
      changed: changed,
      count: count,
      result: result,
    );
  }

  @override
  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path.replaceFirst(RegExp(r'/$'), '');
    if (!path.contains('/script/ai')) return super.handle(request);
    if (aiOffline) throw http.ClientException('offline test');

    if (path.endsWith('/script/ai/last') && request.method == 'GET') {
      final action = request.url.queryParameters['action'] ?? '';
      final sceneId = request.url.queryParameters['sceneId'];
      final item = lastResults[_lastKey(action, sceneId)];
      if (item == null) {
        return jsonResponse({'error': 'Kein Lauf.', 'code': 'not_found'}, 404);
      }
      return jsonResponse(item);
    }

    final jobMatch = RegExp(r'/script/ai/jobs/([^/]+)$').firstMatch(path);
    if (jobMatch != null) {
      final jobId = Uri.decodeComponent(jobMatch.group(1)!);
      if (request.method == 'DELETE') {
        cancelled.add(jobId);
        jobs.remove(jobId);
        if (active?['job'] == jobId) active = null;
        return jsonResponse({'ok': true});
      }
      pollCalls++;
      final job = jobs[jobId];
      if (job == null) {
        return jsonResponse({'error': 'Weg.', 'code': 'not_found'}, 404);
      }
      return jsonResponse(job);
    }

    if (path.endsWith('/script/ai') && request.method == 'GET') {
      overviewCalls++;
      return jsonResponse({
        'available': available,
        'active': active,
        'runs': runs,
      });
    }

    if (path.endsWith('/script/ai') && request.method == 'POST') {
      final body = jsonMap(jsonDecode(request.body));
      started.add(body);
      if (startResponses.isNotEmpty) return startResponses.removeAt(0);
      if (!available) {
        return jsonResponse({'error': 'Aus.', 'code': 'unavailable'}, 503);
      }
      final id = 'job-${++_jobCounter}';
      final action = textValue(body['action']);
      final sceneId = body['sceneId'] as String?;
      final entry = {
        'job': id,
        'state': 'waiting',
        'action': action,
        'sceneId': sceneId,
        'startedAt': '2026-12-26T14:29:00.000Z',
      };
      active = entry;
      jobs[id] = {
        'state': 'waiting',
        'action': action,
        'sceneId': sceneId,
        'startedAt': '2026-12-26T14:29:00.000Z',
      };
      return jsonResponse(entry);
    }

    return super.handle(request);
  }
}

class AiMemoryEditor extends MemoryEditor
    implements ScriptEditorAi, ScriptEditorRemarks {
  AiMemoryEditor(super.source, {super.isDraft = true, bool owner = true}) {
    access.value = StoryAccess(isOwner: owner, hasStory: owner);
  }

  @override
  final ValueNotifier<bool?> storyAi = ValueNotifier(true);

  @override
  final ValueNotifier<int?> remarksVersion = ValueNotifier(0);

  int flushCalls = 0;
  int seq = 7;

  @override
  Future<void> flush() async {
    flushCalls++;
  }

  @override
  Future<T> withSeq<T>(Future<T> Function(int seq) work) async {
    try {
      return await work(seq);
    } catch (_) {
      seq++;
      rethrow;
    }
  }
}

void main() {
  late StoryAiServer server;
  late AppController controller;
  late AiMemoryEditor editor;
  late StoryAi ai;

  Future<void> begin({
    bool feature = true,
    bool owner = true,
    bool available = true,
    bool empty = false,
  }) async {
    server = StoryAiServer(feature: feature, available: available);
    controller = server.controller(store: MemoryLocalStore());
    await signIn(controller);
    editor = AiMemoryEditor(
      empty ? emptySource() : lakeSource(),
      owner: owner,
    );
    ai = StoryAi(
      controller,
      editor,
      poll: const Duration(milliseconds: 5),
    );
    final curAi = ai, curEditor = editor, curController = controller;
    addTearDown(() {
      curAi.dispose();
      curEditor.dispose();
      curController.dispose();
    });
  }

  Future<void> until(bool Function() test) async {
    for (var i = 0; i < 1000 && !test(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    expect(test(), isTrue, reason: 'timed out waiting for condition');
  }

  test('loads overview, resumes active job, polls to completion, and caches run', () async {
    await begin();
    server.active = {
      'job': 'existing-1',
      'action': 'logic',
      'sceneId': null,
      'state': 'running',
      'startedAt': '2026-12-26T14:29:00.000Z',
    };
    server.jobs['existing-1'] = {
      'state': 'running',
      'action': 'logic',
      'sceneId': null,
      'startedAt': '2026-12-26T14:29:00.000Z',
    };

    StoryAiRun? completed;
    ai.onRunCompleted = (run) => completed = run;

    await ai.refreshOverview();
    expect(ai.isRunning, isTrue);
    expect(ai.running.value, isTrue);
    expect(ai.activeJob?.job, 'existing-1');

    server.finishJob(
      'existing-1',
      action: 'logic',
      count: 1,
      result: {
        'findings': [
          {
            'id': 'l1',
            'kind': 'stage',
            'title': 'Benno geht zweimal ab',
            'detail': 'In Szene 1 und 2.',
            'places': [
              {'sceneId': 's1', 'blockId': 'b4', 'quote': 'Komm rein'},
            ],
          },
        ],
      },
    );

    await until(() => completed != null);
    expect(ai.isRunning, isFalse);
    expect(ai.running.value, isFalse);
    expect(completed!.action, StoryAiAction.logic);
    expect((completed!.result as LogicResult).findings, hasLength(1));
    expect(ai.summaryOf(StoryAiAction.logic)?.count, 1);
  });

  test('guards empty play without flushing, blocks offline start, and retries version_conflict once', () async {
    // Empty play: refuses without flush or HTTP.
    await begin(empty: true);
    expect(await ai.start(StoryAiAction.logic), isFalse);
    expect(ai.error?.failure, StoryAiFailure.emptyText);
    expect(editor.flushCalls, 0);
    expect(server.started, isEmpty);

    // Offline saveState after flush aborts before POST.
    await begin();
    editor.saveState = SaveState.offline;
    expect(await ai.start(StoryAiAction.summary), isFalse);
    expect(ai.error?.failure, StoryAiFailure.offline);
    expect(editor.flushCalls, 1);
    expect(server.started, isEmpty);

    // 409 version_conflict retries ONCE with bumped seq.
    editor.saveState = SaveState.saved;
    server.startResponses.add(
      jsonResponse({'error': 'Neu.', 'code': 'version_conflict'}, 409),
    );
    expect(await ai.start(StoryAiAction.summary), isTrue);
    expect(server.started, hasLength(2));
    expect(server.started[0]['seq'], 7);
    expect(server.started[1]['seq'], 8);
  });

  test('maps busy (even with active null), limit, unavailable, and handles job 404 calmly', () async {
    await begin();
    for (final (status, code, expected) in [
      (409, 'busy', StoryAiFailure.busy),
      (429, 'limit', StoryAiFailure.limit),
      (413, 'too_long', StoryAiFailure.tooLong),
      (503, 'unavailable', StoryAiFailure.unavailable),
    ]) {
      server.startResponses.add(
        jsonResponse({'error': 'Nope', 'code': code}, status),
      );
      expect(await ai.start(StoryAiAction.figures), isFalse);
      expect(ai.error?.failure, expected, reason: '$status/$code');
      expect(ai.activeJob, isNull);
    }
    expect(ai.available, isFalse, reason: '503 flips availability to false');

    // Job 404 after server restart reloads overview calmly with NO error.
    server.available = true;
    await ai.refreshOverview();
    expect(await ai.start(StoryAiAction.logic), isTrue);
    server.jobs.clear();
    server.active = null;
    final beforeOverview = server.overviewCalls;
    await until(() => server.overviewCalls > beforeOverview);
    expect(ai.isRunning, isFalse);
    expect(ai.error, isNull);
  });

  test('cancelActive sends DELETE, whereas dispose keeps server job alive', () async {
    await begin();
    server.setLast(
      'logic',
      at: '2026-12-26T12:00:00.000Z',
      count: 0,
      result: {'findings': []},
    );
    await ai.refreshOverview();
    expect(await ai.start(StoryAiAction.logic), isTrue);
    await ai.cancelActive();
    expect(server.cancelled, ['job-1']);
    expect(ai.summaryOf(StoryAiAction.logic), isNotNull);

    // Separate StoryAi instance disposed while active: NO DELETE sent.
    final ai2 = StoryAi(
      controller,
      editor,
      poll: const Duration(milliseconds: 5),
    );
    expect(await ai2.start(StoryAiAction.summary), isTrue);
    ai2.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(server.cancelled, ['job-1'], reason: 'dispose must not cancel job');
  });

  test('losing ownership clears in-memory state and fires onLostAccess', () async {
    await begin();
    server.setLast(
      'summary',
      at: '2026-12-26T12:00:00.000Z',
      count: 1,
      result: {'logline': 'Test', 'synopsis': 'Text', 'scenes': []},
    );
    await ai.refreshOverview();
    expect(await ai.loadLastRun(StoryAiAction.summary), isNotNull);
    var lost = 0;
    ai.onLostAccess = () => lost++;

    editor.access.value = StoryAccess.none;
    expect(lost, 1);
    expect(ai.allowed, isFalse);
    expect(ai.runs, isEmpty);
    expect(ai.cachedRun(StoryAiAction.summary), isNull);
  });

  testWidgets('ScriptSync reads owner-only ai flag from source/changes and resets when not owner', (
    tester,
  ) async {
    final script = written.ScriptServer(teaPlay())
      ..share('Leo', const StoryAccess(isOwner: true, hasStory: true));
    final device = _AiDevice(script, 'Leo')..aiWorks = true;
    final session = await tester.open(device);
    expect(session.storyAi.value, isTrue);

    // Omitted in ops answer -> preserves previous value.
    session.updateBlock('b1', text: 'Tee mit Zitrone?');
    await tester.pass(1);
    expect(session.storyAi.value, isTrue);

    // Flips to false on changes poll.
    device.aiWorks = false;
    await tester.pass(8);
    expect(session.storyAi.value, isFalse);

    // Non-owner resets to null.
    script.share('Leo', const StoryAccess());
    device.aiWorks = null;
    await tester.pass(8);
    expect(session.storyAi.value, isNull);
    await tester.close(session);
  });
}

class _AiDevice extends Device {
  _AiDevice(super.server, super.member);
  bool? aiWorks;

  @override
  Future<JsonMap> request(
    String path, {
    String method = 'GET',
    JsonMap? body,
  }) async => {
    ...await super.request(path, method: method, body: body),
    if (path.contains('/source') || path.contains('/changes')) 'ai': ?aiWorks,
  };
}

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:theater_app/features/games/data/score_outbox.dart';

import 'app_controller_test.dart' show TestServer, jsonResponse, signIn;

// No points may get lost: neither without a connection nor when the app is
// left while they are being sent.

RunScore _run(String round, int score) =>
    RunScore(round: Future.value(round), score: score, meters: score);

class _Scores {
  final server = TestServer();

  /// The rounds in the order they were sent.
  final sent = <String>[];

  /// The replies in order; each may wait, fail or answer. Beyond them the
  /// server takes everything.
  final replies = <Future<http.Response> Function()>[];

  Future<RunnerScoreOutbox> outbox() async {
    server.override = (request) {
      if (!request.url.path.contains('/scores')) return null;
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      sent.add('${body['roundId']}:${body['score']}');
      if (replies.isNotEmpty) return replies.removeAt(0)();
      return Future.value(ok);
    };
    final controller = server.controller();
    addTearDown(controller.dispose);
    await signIn(controller);
    return runnerScoreOutbox(controller);
  }

  static http.Response get ok => jsonResponse({
    'improved': false,
    'leaderboard': {'players': 0, 'top': <Object>[], 'own': null},
  });
  static Future<http.Response> offline() =>
      Future.error(http.ClientException('offline'));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a request cut off while the app was away is sent once more with its '
      'own round and points', () async {
    final scores = _Scores();
    final outbox = await scores.outbox();
    final cut = Completer<http.Response>();
    scores.replies.add(() => cut.future);
    final sending = expectLater(
      outbox.send(_run('r-1', 120)),
      throwsA(anything),
    );
    await pumpEventQueue();
    expect(await outbox.wake(), 0, reason: 'nothing waits yet');
    cut.completeError(http.ClientException('connection lost'));
    await sending;
    await pumpEventQueue();
    expect(scores.sent, ['r-1:120', 'r-1:120']);
    expect(outbox.waiting, 0);
    expect(outbox.lastResult, isNotNull);
  });

  test(
    'without a connection it waits, and is not asked for in a loop',
    () async {
      final scores = _Scores();
      final outbox = await scores.outbox();
      scores.replies.addAll([for (var i = 0; i < 3; i++) _Scores.offline]);
      await expectLater(outbox.send(_run('r-1', 120)), throwsA(anything));
      await pumpEventQueue();
      expect((scores.sent.length, outbox.waiting), (1, 1));
      expect(await outbox.wake(), 0);
      expect((scores.sent.length, outbox.waiting), (2, 1));
      expect(await outbox.wake(), 0);
      expect((scores.sent.length, outbox.waiting), (3, 1));
      expect(await outbox.wake(), 1);
      expect(outbox.waiting, 0);
      expect(scores.sent, everyElement('r-1:120'));
    },
  );

  test('a resend cut off while the app was away goes on with the first one '
      'that waits', () async {
    final scores = _Scores();
    final outbox = await scores.outbox();
    scores.replies.addAll([_Scores.offline, _Scores.offline]);
    for (final run in [_run('r-1', 120), _run('r-2', 340)]) {
      await expectLater(outbox.send(run), throwsA(anything));
    }
    expect(outbox.waiting, 2);
    scores.sent.clear();
    final cut = Completer<http.Response>();
    scores.replies.add(() => cut.future);
    final retry = outbox.retry();
    await pumpEventQueue();
    final woken = outbox.wake();
    cut.completeError(http.ClientException('connection lost'));
    expect(await retry, 2);
    expect(await woken, 2);
    expect(scores.sent, ['r-1:120', 'r-1:120', 'r-2:340']);
    expect(outbox.waiting, 0);
  });

  test('a rejected result is not sent again after coming back', () async {
    final scores = _Scores();
    final outbox = await scores.outbox();
    final late = Completer<http.Response>();
    scores.replies.add(() => late.future);
    final sending = expectLater(
      outbox.send(_run('r-1', 120)),
      throwsA(anything),
    );
    await pumpEventQueue();
    await outbox.wake();
    late.complete(jsonResponse({'error': 'Passt nicht'}, 422));
    await sending;
    await pumpEventQueue();
    expect(scores.sent, ['r-1:120']);
    expect(outbox.waiting, 0);
  });
}

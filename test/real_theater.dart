import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/json.dart';
import 'package:theater_app/data/api_client.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/script_editor/state/script_editor_session.dart';
import 'package:theater_app/features/script_editor/state/script_sync.dart';

/// The real server of this repository in a process of its own
/// (server/test/helpers/whole-theater.mjs), for tests of the whole way from
/// the app into the database and back. Needs Node, but none of its packages.
class RealTheater {
  RealTheater._(this._process, this.port, this.people) {
    _answers = _lines(_process).listen((line) {
      final answer = jsonMap(jsonDecode(line));
      _asked.remove(answer['id'])?.complete(answer);
    });
  }

  final Process _process;
  final int port;

  /// The ids of the persons by their login: `sam` is an author, `rita` and
  /// `kim` have no rights, `robin` may edit scripts and `alex` is an admin.
  final Map<String, int> people;
  late final StreamSubscription<String> _answers;
  final _asked = <Object?, Completer<JsonMap>>{};
  int _commands = 0;

  /// Null where Node is not installed.
  static Future<RealTheater?> start() async {
    final Process process;
    try {
      process = await Process.start('node', [
        '--no-warnings',
        'server/test/helpers/whole-theater.mjs',
      ]);
    } on ProcessException {
      return null;
    }
    final errors = StringBuffer();
    process.stderr.transform(utf8.decoder).listen(errors.write);
    final out = _lines(process);
    _open[process] = out;
    final first = await out.first.timeout(
      const Duration(seconds: 30),
      onTimeout: () => throw StateError('No server: $errors'),
    );
    final hello = jsonMap(jsonDecode(first));
    return RealTheater._(process, intValue(hello['port']), {
      for (final e in jsonMap(hello['people']).entries) e.key: e.value as int,
    });
  }

  static final _open = <Process, Stream<String>>{};
  static Stream<String> _lines(Process process) => _open[process] ??= process
      .stdout
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .asBroadcastStream();

  Future<void> stop() async {
    _open.remove(_process);
    await _process.stdin.close();
    await _process.exitCode.timeout(
      const Duration(seconds: 10),
      onTimeout: () {
        _process.kill(ProcessSignal.sigkill);
        return -1;
      },
    );
    await _answers.cancel();
  }

  Future<JsonMap> _command(String name, JsonMap value) async {
    final id = ++_commands, answer = _asked[id] = Completer();
    _process.stdin.writeln(jsonEncode({'id': id, name: value}));
    final said = await answer.future.timeout(const Duration(seconds: 10));
    if (said['error'] case final error?) throw StateError('$name: $error');
    return said;
  }

  /// What the worker says to the next orders, the last one again and again:
  /// `{'result': …}`, `{'reason': 'limit'}` or `{'wait': true}`.
  Future<void> worker(List<JsonMap> answers) =>
      _command('worker', {'answers': answers});

  /// Nobody looks after the orders, the last sign of life is [seconds] old.
  Future<void> workerAsleep({int seconds = 60}) =>
      _command('worker', {'asleep': seconds});
  Future<void> workerBack() => _command('worker', {'there': true});

  /// From now on the service of the computer itself looks after the orders,
  /// `tool/ai_worker.py`; [answers] are what its Codex says.
  Future<void> service(List<JsonMap> answers) async {
    await _command('service', {'answers': answers});
    for (var i = 0; i < 100; i++) {
      if ('${(await served())['log']}'.contains('Bereit.')) return;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    throw StateError('The service does not start: ${(await served())['log']}');
  }

  /// What the service was `asked`, its `log`, and the files `left` over.
  Future<JsonMap> served() => _command('served', const {});

  /// The orders so far, those cancelled, and all tables of the server.
  Future<JsonMap> state() => _command('state', const {});

  /// Asks the server as [login] without the app, so also what an older one
  /// would send.
  Future<({int status, JsonMap body})> ask(
    String login,
    String method,
    String path, [
    JsonMap? body,
  ]) async {
    final request =
        http.Request(
            method,
            Uri.parse('http://127.0.0.1:$port${ApiClient.pathPrefix}$path'),
          )
          ..headers['Authorization'] = 'Bearer $login'
          ..headers['Content-Type'] = 'application/json';
    if (body != null) request.body = jsonEncode(body);
    final client = _realClient();
    try {
      final answer = await http.Response.fromStream(await client.send(request));
      return (
        status: answer.statusCode,
        body: jsonMap(jsonDecode(utf8.decode(answer.bodyBytes))),
      );
    } finally {
      client.close();
    }
  }

  /// A device on which [login] has signed in to the app.
  Future<RealDevice> device(String login) async {
    final line = _Line(port, login), stored = MemoryLocalStore();
    final app = AppController(
      apiClient: ApiClient(client: line),
      localStore: stored,
      credentialStore: MemoryCredentialStore(),
    );
    await app.init();
    await app.login(
      email: '$login@example.com',
      password: 'not looked at by the test server',
      baseUrl: 'https://theater.example.invalid',
    );
    return RealDevice._(app, line, stored);
  }
}

/// The tests of widgets replace the client for all; this one is real.
http.Client _realClient() => IOClient(
  HttpOverrides.runZoned(HttpClient.new, createHttpClient: _Real().create),
);

class _Real extends HttpOverrides {
  HttpClient create(SecurityContext? context) =>
      super.createHttpClient(context);
}

/// The way from one device to the server. It signs in here, because the
/// server believes a token to be the name of a login.
class _Line extends http.BaseClient {
  _Line(this._port, this._login);
  final int _port;
  final String _login;
  final _client = _realClient();
  bool offline = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (offline) throw http.ClientException('test offline');
    if (request.url.path.contains('/auth/login')) {
      final answer = jsonEncode({
        'token': _login,
        'expiresAt': '2099-01-01T00:00:00Z',
        'user': {'userId': _login, 'displayName': _login},
      });
      return http.StreamedResponse(Stream.value(utf8.encode(answer)), 200);
    }
    final real =
        http.Request(
            request.method,
            request.url.replace(scheme: 'http', host: '127.0.0.1', port: _port),
          )
          ..headers.addAll(request.headers)
          ..bodyBytes = await request.finalize().toBytes();
    return _client.send(real);
  }

  @override
  void close() => _client.close();
}

class RealDevice {
  RealDevice._(this.app, this._line, this.stored);
  final AppController app;
  final _Line _line;
  final MemoryLocalStore stored;
  final _sessions = <ScriptEditorSession>[];

  set offline(bool value) => _line.offline = value;

  /// Opens the script in the editor, which saves at once here. [clock] is for
  /// what depends on how long somebody has paused.
  Future<ScriptEditorSession> write(
    String productionId, {
    DateTime Function()? clock,
  }) async {
    final session = await ScriptEditorSession.connect(
      backend: app.scriptBackend!,
      productionId: productionId,
      me: (id: '${app.user!.personId ?? ''}', name: app.user!.name),
      clock: clock,
      timing: const ScriptTiming(
        save: Duration(milliseconds: 20),
        saveAtLatest: Duration(milliseconds: 60),
        store: Duration(milliseconds: 10),
        poll: Duration(milliseconds: 60),
        retryAtMost: Duration(milliseconds: 100),
      ),
    );
    _sessions.add(session);
    return session;
  }

  Future<void> close() async {
    for (final session in _sessions) {
      session.dispose();
      await session.closed;
    }
    app.dispose();
    _line.close();
  }
}

/// Lets time pass until [done], and says [what] did not happen.
Future<void> eventually(
  String what,
  bool Function() done, {
  Duration within = const Duration(seconds: 15),
}) async {
  final watch = Stopwatch()..start();
  while (!done()) {
    if (watch.elapsed > within) throw StateError('Did not happen: $what');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

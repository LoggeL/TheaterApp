import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/core/json.dart';
import 'package:theater_app/data/api_client.dart';
import 'package:theater_app/features/script_editor/data/script_backend.dart';
import 'package:theater_app/features/script_editor/domain/script_diff.dart';
import 'package:theater_app/features/script_editor/domain/script_model.dart';
import 'package:theater_app/features/script_editor/domain/script_ops.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/story_access.dart';
import 'package:theater_app/features/script_editor/domain/story/story_card.dart';
import 'package:theater_app/features/script_editor/state/script_editor_session.dart';

/// A small invented play: `s1` with four lines, `s2` with two, `s3` empty.
ScriptSource teaPlay({
  List<SourceNote> notes = const [],
  List<StoryCard> cards = const [],
}) => ScriptSource(
  productionId: 'tee',
  roles: const [
    SourceRole(id: 'ida', name: 'IDA', microphone: '1'),
    SourceRole(id: 'otto', name: 'OTTO'),
    SourceRole(id: 'gast', name: 'GAST'),
  ],
  scenes: const [
    SourceScene(id: 's1', number: '1', title: 'Teestunde'),
    SourceScene(id: 's2', number: '2', title: 'Der Gast'),
    SourceScene(id: 's3', number: '3', title: 'Abschied'),
  ],
  blocks: [
    line('b1', 's1', 'Ida deckt den Tisch.'),
    line('b2', 's1', 'Der Tee ist kalt.', ['ida']),
    line('b3', 's1', 'Dann trink ihn schnell.', ['otto']),
    line('b4', 's1', 'Kalter Tee wird nicht wärmer.', ['ida']),
    line('b5', 's2', 'Es klopft.'),
    line('b6', 's2', 'Störe ich?', ['gast']),
  ],
  notes: notes,
  cards: cards,
);

SourceBlock line(
  String id,
  String sceneId,
  String text, [
  List<String> roles = const [],
]) => SourceBlock(
  id: id,
  sceneId: sceneId,
  kind: roles.isEmpty ? BlockKind.direction : BlockKind.dialogue,
  roles: roles,
  text: text,
);

/// The server of docs/script-editor.md in memory: one script, everything by
/// way of JSON as over the wire.
class ScriptServer {
  ScriptServer(ScriptSource source, {bool draft = false})
    : model = ScriptModel.of(source) {
    if (!draft) _publish('Erste Fassung', 'Regie');
  }

  ScriptModel model;
  int resetSeq = 0;
  final batches = <JsonMap>[];
  final _known = <String, (String, List<JsonMap>)>{};
  final editions = <JsonMap>[], backups = <JsonMap>[];
  final _editors = <String, ({String name, String? blockId})>{};
  int applied = 0;
  static final now = DateTime.utc(2026, 12, 20, 18);

  /// Whether somebody has the story, as the server decides it; everybody else
  /// has it, from a server that says nothing about it.
  final _shares = <String, StoryAccess>{};

  /// From now on that is what [member] has. All devices have to load the
  /// script again.
  void share(String member, StoryAccess access) {
    _shares[member] = access;
    resetSeq = ++model.seq;
    batches.clear();
  }

  JsonMap _story(String member) => {
    if (_shares[member] case final access?) 'story': access.toJson(),
  };

  bool _hides(String member) => !(_shares[member]?.hasStory ?? true);

  JsonMap _sourceFor(String member) => {
    ...model.source.toJson(),
    if (_hides(member)) 'cards': <Object>[],
  };

  JsonMap? get published {
    if (editions.isEmpty) return null;
    final last = editions.last;
    return {
      for (final key in ['edition', 'seq', 'at', 'by', 'note']) key: last[key],
      if (last['partial'] == true) 'partial': true,
      if (last['partial'] == true && last['sceneIds'] != null)
        'sceneIds': last['sceneIds'],
    };
  }

  void _publish(String note, String by) {
    final played = model.source.played;
    if (editions.isNotEmpty) {
      final lastSource = ScriptSource.fromJson(jsonMap(editions.last['source']));
      if (diffScripts(lastSource, played).isEmpty) {
        if (editions.last['partial'] == true) {
          editions.last['seq'] = model.seq;
          editions.last.remove('partial');
          editions.last.remove('sceneIds');
        }
        return;
      }
    }
    editions.add({
      'edition': editions.length + 1,
      'seq': model.seq,
      'at': now.toIso8601String(),
      'by': {'id': 1, 'name': by},
      'note': note,
      'scenes': model.playedScenes.length,
      'blocks': played.blocks.length,
      'source': _withoutCards(),
    });
  }

  JsonMap _publishScenes(String note, String by, List<String> sceneIds) {
    final selected = sceneIds.toSet();
    final previous = editions.isEmpty
        ? null
        : ScriptSource.fromJson(jsonMap(editions.last['source']));
    final mixed = model.source.mixedForPublish(previous, selected);
    final played = model.source.played;
    final partial = !diffScripts(mixed, played).isEmpty;
    final ids = [for (final s in mixed.scenes) s.id];
    final stored = jsonDecode(jsonEncode({...mixed.toJson(), 'cards': const []}));
    if (editions.isNotEmpty && previous != null && diffScripts(previous, mixed).isEmpty) {
      if (editions.last['partial'] == true && !partial) {
        editions.last['seq'] = model.seq;
        editions.last.remove('partial');
        editions.last.remove('sceneIds');
        return {
          'edition': editions.last['edition'],
          'revision': 'r${editions.last['edition']}',
        };
      }
      return {
        'edition': editions.last['edition'],
        'revision': 'r${editions.last['edition']}',
        if (editions.last['partial'] == true) 'partial': true,
        if (editions.last['partial'] == true)
          'sceneIds': editions.last['sceneIds'],
      };
    }
    editions.add({
      'edition': editions.length + 1,
      'seq': partial ? 0 : model.seq,
      'at': now.toIso8601String(),
      'by': {'id': 1, 'name': by},
      'note': note,
      'scenes': {
        for (final s in mixed.scenes)
          if (!isPreSceneId(s.id)) sceneGroupKey(s.id),
      }.length,
      'blocks': mixed.blocks.length,
      if (partial) 'partial': true,
      if (partial) 'sceneIds': ids,
      'source': stored,
    });
    return {
      'edition': editions.length,
      'revision': 'r${editions.length}',
      if (partial) 'partial': true,
      if (partial) 'sceneIds': ids,
    };
  }

  /// Editions and backups know nothing of the story.
  Object? _withoutCards() =>
      jsonDecode(jsonEncode({...model.source.toJson(), 'cards': const []}));

  Never _refuse(int status, String message, [String? code]) =>
      throw ApiException(
        message,
        statusCode: status,
        code: code ?? (status == 404 ? 'not_found' : null),
      );

  /// What a broken client would send.
  void _check(JsonMap op) {
    const fields = {
      'block': {'text', 'kind', 'roles', 'microphone'},
      'scene': {
        'number',
        'title',
        'summary',
        'setting',
        'status',
        'parked',
        'draft',
      },
      'role': {'name', 'actor', 'microphone', 'description'},
      'note': {'text', 'done'},
    };
    final parts = '${op['op']}'.split('.');
    if (parts.first == 'card') _checkCard(op, parts.last);
    if (fields[parts.first] case final known? when parts[1] == 'update') {
      final set = jsonMap(op['set']);
      if (set.isEmpty ||
          !known.containsAll(set.keys) ||
          op['rev'] is! int ||
          op.containsKey('was')) {
        _refuse(400, 'Ungültige Änderung: $op');
      }
    } else if (ScriptOp.fromJson(op) is UnknownOp) {
      _refuse(400, 'Ungültige Änderung: $op');
    }
    for (final key in ['id', 'sceneId', 'target', 'from', 'into']) {
      if (op.containsKey(key) && '${op[key]}'.isEmpty) {
        _refuse(400, 'Ungültige Kennung: $op');
      }
    }
    if (op['ids'] case final List<Object?> ids when ids.isEmpty) {
      _refuse(400, 'Ungültige Auswahl: $op');
    }
  }

  /// A wrong type is a broken client and costs the whole batch.
  void _checkCard(JsonMap op, String what) {
    if (what == 'insert' && op['kind'] is! String ||
        what == 'update' &&
            (jsonMap(op['set']).isEmpty ||
                op['rev'] is! int ||
                op.containsKey('was'))) {
      _refuse(400, 'Ungültige Änderung: $op');
    }
    for (final MapEntry(key: field, :value)
        in (what == 'update' ? jsonMap(op['set']) : op).entries) {
      final fits = switch (cardFields[field]) {
        null => true,
        CardFieldKind.flag => value is bool,
        CardFieldKind.ids => value is List && value.every((id) => id is String),
        _ => value is String,
      };
      if (!fits) _refuse(400, 'Ungültiger Wert für $field: $op');
    }
  }

  /// A value that is too long, or that this server does not know, costs only
  /// its op.
  static bool _isInvalid(JsonMap op) {
    if (op['op'] == 'card.insert' &&
        CardKind.parse(op['kind']) == CardKind.other) {
      return true;
    }
    final set = switch (op['op']) {
      'card.insert' => op,
      'card.update' => jsonMap(op['set']),
      _ => const <String, dynamic>{},
    };
    return set.entries.any(
      (e) => switch (e.value) {
        _ when !cardFields.containsKey(e.key) => op['op'] == 'card.update',
        final String text => text.length > cardFieldLimit(e.key),
        final List<Object?> ids => ids.length > cardFieldLimit(e.key),
        _ => false,
      },
    );
  }

  /// Of somebody typing on a card or in the free text of a scene only the
  /// last batch keeps the text, unless it was thrown away.
  void _shorten() {
    String? typed(JsonMap batch) {
      final ops = jsonList(batch['ops']);
      if (ops.length != 1) return null;
      final op = ops.single['op'];
      final fields = jsonMap(ops.single['set']).keys.toList()..sort();
      final typing = switch (op) {
        'card.update' => fields.every(
          (f) => const {
            CardFieldKind.text,
            CardFieldKind.line,
          }.contains(cardFields[f]),
        ),
        'scene.update' => fields.join() == 'draft',
        _ => false,
      };
      return typing
          ? '${jsonMap(batch['by'])['id']} $op ${ops.single['id']} $fields'
          : null;
    }

    if (batches.length < 2) return;
    final before = batches[batches.length - 2], now = typed(batches.last);
    if (now == null || typed(before) != now) return;
    if (jsonMap(jsonList(batches.last['ops']).single['set'])['draft'] == '') {
      return;
    }
    before['ops'] = const [];
  }

  /// Fields of a single line are kept without blanks around them.
  static JsonMap _clean(JsonMap json) => {
    for (final e in json.entries)
      e.key: switch (e.value) {
        final Map<Object?, Object?> map => _clean(jsonMap(map)),
        final String text
            when const {
                  'number',
                  'name',
                  'actor',
                  'microphone',
                }.contains(e.key) ||
                cardFields[e.key] == CardFieldKind.line =>
          text.trim(),
        final value => value,
      },
  };

  JsonMap handle(String member, String method, String path, JsonMap? body) {
    final uri = Uri.parse(path);
    final what = uri.path.split('/script/').last;
    switch ('$method $what') {
      case 'GET source':
        return {
          'source': _sourceFor(member),
          ..._story(member),
          'status': editions.isEmpty ? 'draft' : 'published',
          'published': published,
          'editors': _others(member),
        };
      case 'GET changes':
        _editors[member] = (
          name: member,
          blockId: uri.queryParameters['editing'],
        );
        final since = int.parse(uri.queryParameters['since']!);
        final list = _since(since);
        return {
          ..._story(member),
          if (list == null) 'reset': true else 'batches': list,
          'seq': model.seq,
          'editors': _others(member),
          'published': published,
        };
      case 'POST ops':
        return _ops(member, body!);
      case 'POST publish':
        if (body!['seq'] != model.seq) {
          _refuse(409, 'Inzwischen geändert.', 'version_conflict');
        }
        _publish('${body['note']}', member);
        return {'edition': editions.length, 'revision': 'r${editions.length}'};
      case 'POST publishscenes':
        if (body!['seq'] != model.seq) {
          _refuse(409, 'Inzwischen geändert.', 'version_conflict');
        }
        final ids = [for (final id in jsonList(body['sceneIds'])) textValue(id)];
        if (ids.isEmpty) {
          _refuse(400, 'Mindestens eine Szene muss veröffentlicht werden.', 'empty_script');
        }
        return _publishScenes('${body['note']}', member, ids);
      case 'GET editions':
        return {
          'editions': [
            for (final e in editions.reversed) {...e}..remove('source'),
          ],
          'backups': [
            for (final b in backups.reversed) {...b}..remove('source'),
          ],
        };
      case 'POST restore':
        final backup = body!['backup'] as int?;
        final old = backup == null
            ? editions[(body['edition'] as int) - 1]
            : backups[backup - 1];
        backups.add({
          'backup': backups.length + 1,
          'at': now.toIso8601String(),
          'by': {'id': 1, 'name': member},
          'scenes': model.playedScenes.length,
          'blocks': model.source.played.blocks.length,
          'source': _withoutCards(),
        });
        final seq = resetSeq = model.seq + 1;
        final cards = [for (final card in model.cards) card.toJson()];
        model = ScriptModel.of(
          ScriptSource.fromJson({...jsonMap(old['source']), 'cards': cards}),
        )..seq = seq;
        batches.clear();
        return handle(member, 'GET', '/x/script/source', null);
    }
    if (what.split('/') case [final list, final number]) {
      final from = list == 'backups' ? backups : editions;
      return {'source': from[int.parse(number) - 1]['source']};
    }
    _refuse(404, 'Nicht gefunden: $method $path');
  }

  List<JsonMap> _others(String member) => [
    for (final MapEntry(:key, :value) in _editors.entries)
      if (key != member)
        {'id': key, 'name': value.name, 'blockId': value.blockId},
  ];

  List<JsonMap>? _since(int since) => since < resetSeq || since > model.seq
      ? null
      : batches.where((b) => intValue(b['seq']) > since).toList();

  JsonMap _ops(String member, JsonMap body) {
    final id = '${body['batchId']}', hash = jsonEncode([member, body['ops']]);
    final known = _known[id];
    if (known != null && known.$1 != hash) {
      _refuse(409, 'Diese Kennung ist vergeben.', 'request_reused');
    }
    var rejected = known?.$2;
    if (rejected == null) {
      final list = jsonList(body['ops']).map(jsonMap).toList();
      if (list.isEmpty) _refuse(400, 'Das Paket ist leer.');
      list.forEach(_check);
      final invalid = <int>{}, hidden = <int>{}, valid = <int>[];
      for (final (i, op) in list.map(_clean).indexed) {
        if ('${op['op']}'.startsWith('card.') && _hides(member)) {
          hidden.add(i);
        } else {
          _isInvalid(op) ? invalid.add(i) : valid.add(i);
        }
      }
      final result = applyAll(model, [
        for (final op in valid.map((i) => list[i]))
          ScriptOp.fromJson({
            ..._clean(op),
            if (op['op'] == 'note.insert') ...{
              'by': {'id': member, 'name': member},
              'at': now.toIso8601String(),
            },
          }),
      ]);
      rejected = [
        for (final index in invalid)
          {'index': index, 'reason': 'invalid', 'current': null},
        for (final index in hidden)
          {'index': index, 'reason': 'missing', 'current': null},
        for (final r in result.rejected)
          {'index': valid[r.index], 'reason': r.reason, 'current': r.current},
      ];
      _known[id] = (hash, rejected);
      applied++;
      final same = editions.isNotEmpty && editions.last['seq'] == model.seq;
      batches.add({
        'id': id,
        'seq': ++model.seq,
        'at': now.toIso8601String(),
        'by': {'id': member, 'name': member},
        'ops': [for (final op in result.applied) op.toStored()..remove('was')],
      });
      if (same &&
          result.applied.every(
            (op) => op.name.startsWith('note.') || op.name.startsWith('card.'),
          )) {
        editions.last['seq'] = model.seq;
      }
      _shorten();
    }
    final list = _since(intValue(body['base']));
    return {
      'seq': model.seq,
      if (list == null) 'reset': true,
      'batches': list ?? const [],
      'rejected': rejected,
      'published': published,
      ..._story(member),
    };
  }

  /// Somebody else, whose every change goes to the server at once.
  void change(List<ScriptOp> ops, {String by = 'Regie'}) => _ops(by, {
    'batchId': 'fremd-${model.seq}-${batches.length}',
    'base': model.seq,
    'ops': jsonDecode(jsonEncode([for (final op in ops) op.toJson()])),
  });

  void changeText(String id, String text) => change([
    UpdateOp(
      EntryType.block,
      id,
      rev: model.block(id)!.rev,
      set: {'text': text},
    ),
  ]);
}

enum Trouble {
  none,

  /// Nothing gets there.
  offline,

  /// It gets there, but the answer does not come back.
  lostAnswer,
}

/// One device of one member, or one tab. Survives a restart: [stored] is the
/// disk.
class Device implements ScriptBackend {
  Device(this.server, this.member, {Map<String, String>? stored})
    : stored = stored ?? {},
      claims = {};
  Device._tab(Device other)
    : server = other.server,
      member = other.member,
      stored = other.stored,
      claims = other.claims;
  final ScriptServer server;
  final String member;
  final Map<String, String> stored;

  /// What living sessions hold, by tab; emptied, they all count as dead.
  final Map<String, Device> claims;
  Trouble trouble = Trouble.none;
  ApiException? refusal;
  Duration latency = const Duration(milliseconds: 40);
  final requests = <({String method, String path, JsonMap? body})>[];
  int written = 0;

  /// After a crash nothing more is stored; with a full storage it fails.
  bool dead = false, full = false;

  @override
  bool active = true;

  Iterable<JsonMap> get sent =>
      requests.where((r) => r.path.endsWith('/ops')).map((r) => r.body!);

  @override
  Future<JsonMap> request(
    String path, {
    String method = 'GET',
    JsonMap? body,
  }) async {
    if (!active) throw const ApiException('Abgemeldet.', statusCode: 401);
    final sent = body == null ? null : jsonMap(jsonDecode(jsonEncode(body)));
    requests.add((method: method, path: path, body: sent));
    await Future<void>.delayed(latency);
    if (trouble == Trouble.offline) {
      throw const ApiException('Keine Verbindung.');
    }
    if (refusal != null) throw refusal!;
    final answer = jsonMap(
      jsonDecode(jsonEncode(server.handle(member, method, path, sent))),
    );
    await Future<void>.delayed(latency);
    if (trouble != Trouble.none) throw const ApiException('Keine Verbindung.');
    return answer;
  }

  String _key(String key, bool unsent) => unsent ? 'unsent/$key' : key;

  @override
  Future<JsonMap?> read(String key, {bool unsent = false}) async {
    final value = stored[_key(key, unsent)];
    return value == null ? null : jsonMap(jsonDecode(value));
  }

  @override
  Future<void> write(String key, JsonMap value, {bool unsent = false}) async {
    if (dead || !unsent && !active) return;
    if (full) throw StateError('Der Speicher ist voll.');
    final text = jsonEncode(value);
    written += text.length;
    stored[_key(key, unsent)] = text;
  }

  @override
  Future<void> remove(String key, {bool unsent = false}) async {
    if (!dead) stored.remove(_key(key, unsent));
  }

  @override
  Future<List<String>> unsentKeys() async => [
    for (final key in stored.keys)
      if (key.startsWith('unsent/')) key.substring('unsent/'.length),
  ];

  @override
  Future<void Function()?> claim(String key) async {
    if (claims.containsKey(key)) return null;
    claims[key] = this;
    return () => claims.removeWhere((k, tab) => k == key && tab == this);
  }

  bool get hasUnsent => stored.keys.any((key) => key.startsWith('unsent/'));

  /// What is stored as unsent, in one text.
  String get unsent => [
    for (final e in stored.entries)
      if (e.key.startsWith('unsent/')) e.value,
  ].join('\n');

  /// The same device after the app was started again.
  Device restarted() {
    dead = true;
    return Device(server, member, stored: {...stored});
  }

  /// Another tab of the same browser.
  Device tab() => Device._tab(this);

  /// The tab is gone from one moment to the next.
  void crash() {
    dead = true;
    active = false;
    claims.removeWhere((_, tab) => tab == this);
  }
}

extension SessionTester on WidgetTester {
  Future<ScriptEditorSession> open(Device device) => during(
    ScriptEditorSession.connect(
      backend: device,
      productionId: device.server.model.productionId,
      me: (id: device.member, name: device.member),
      clock: binding.clock.now,
    ),
  );

  /// Lets time pass until [future] is done.
  Future<T> during<T>(Future<T> future) async {
    var done = false;
    Object? error;
    late T result;
    future.then(
      (value) {
        result = value;
        done = true;
      },
      onError: (Object e) {
        error = e;
        done = true;
      },
    );
    for (var i = 0; i < 400 && !done; i++) {
      await pump(const Duration(milliseconds: 50));
    }
    if (error != null) throw error!;
    if (!done) fail('Dauert zu lange.');
    return result;
  }

  /// What [future] throws.
  Future<Object?> failure(Future<Object?> future) async {
    try {
      await future;
      return null;
    } catch (error) {
      return error;
    }
  }

  Future<void> seconds(num count) =>
      pump(Duration(milliseconds: (count * 1000).round()));

  /// Time in small steps, so that everything that hangs on each other runs.
  Future<void> pass(num seconds) async {
    for (var i = 0; i < seconds * 10; i++) {
      await pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> close(ScriptEditorSession session) async {
    session.dispose();
    await during(session.closed);
  }

  /// Writes [text] after what the line says, one character at a time.
  Future<void> typeOn(
    ScriptEditorSession editor,
    String id,
    String text,
  ) async {
    for (final character in text.split('')) {
      editor.updateBlock(id, text: '${editor.block(id).value!.text}$character');
      await pump(const Duration(milliseconds: 60));
    }
  }
}

JsonMap decoded(String body) => jsonMap(jsonDecode(body));

/// Everything in a script that both sides have to agree on.
String fingerprint(ScriptSource source) => jsonEncode({
  'roles': [for (final r in source.roles) _plain(r.toJson())],
  'scenes': [for (final s in source.scenes) _plain(s.toJson())],
  'blocks': [for (final b in source.blocks) _plain(b.toJson())],
  'notes': [for (final n in source.notes) _plain(n.toJson())],
  'cards': [for (final c in source.cards) _plain(c.toJson())],
});

/// [fingerprint], whatever order roles, notes and cards are listed in: one
/// that comes back is put at the end.
String fingerprintInAnyOrder(ScriptSource source) {
  int byId(dynamic a, dynamic b) => (a.id as String).compareTo(b.id as String);
  return fingerprint(
    ScriptSource(
      productionId: source.productionId,
      roles: [...source.roles]..sort(byId),
      scenes: source.scenes,
      blocks: source.blocks,
      notes: [...source.notes]..sort(byId),
      cards: [...source.cards]..sort(byId),
    ),
  );
}

JsonMap _plain(JsonMap json) => {
  for (final key in json.keys.toList()..sort())
    if (key != 'rev' && key != 'at') key: json[key],
};

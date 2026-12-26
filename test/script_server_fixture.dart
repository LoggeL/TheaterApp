import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/api_client.dart' show ApiException;
import 'package:theater_app/data/demo_data.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';

import 'app_controller_test.dart' show TestServer, jsonResponse;
import 'script_editor_session_fixture.dart' as written;

const playId = DemoData.mainProductionId;

/// A server that keeps one play itself: the script being written, the one
/// the ensemble reads, and the changes sent to them (docs/script-editor.md).
class ScriptServer extends TestServer {
  ScriptServer({
    bool feature = true,
    String scriptSource = 'app',
    bool draft = false,
    bool cueEditing = false,
    this.role = 'member',
    this.permissions = const ['script'],
  }) {
    final capabilities = data['capabilities'] = {
      ...jsonMap(data['capabilities']),
    };
    capabilities['features'] = [
      ...jsonList(capabilities['features']),
      if (feature) 'scriptEditor',
      if (cueEditing) 'cueEditing',
    ];
    describe(playId, {
      if (feature) 'scriptSource': scriptSource,
      if (feature && scriptSource == 'app' && !draft) 'scriptEdition': edition,
      if (draft) 'scriptDraft': true,
    });
  }

  /// Scenes can be written freely here.
  void allowFreeText() {
    final capabilities = jsonMap(data['capabilities']);
    capabilities['features'] = [
      ...jsonList(capabilities['features']),
      'scriptDraft',
    ];
    data['capabilities'] = capabilities;
  }

  final String role;
  final List<String> permissions;

  /// Of the script the member gets nothing but the cues of the published
  /// version, by their rights or because it is private.
  bool get cuesOnly =>
      production(playId)['scriptClosed'] == true ||
      role != 'admin' && !permissions.any(const {'script', 'author'}.contains);

  @override
  JsonMap get user => {...super.user, 'role': role, 'permissions': permissions};

  /// Sets [fields] of the production [id] in the snapshot.
  void describe(String id, JsonMap fields) => data['productions'] = [
    for (final p in jsonList(data['productions']).map(jsonMap))
      p['id'] == id ? {...p, ...fields} : p,
  ];

  JsonMap production(String id) => jsonList(
    data['productions'],
  ).map(jsonMap).firstWhere((p) => p['id'] == id);

  /// Leaves the production [id] without a script.
  void clear(String id) => describe(id, {
    'scriptSource': null,
    'scriptEdition': null,
    'revision': '',
    'roles': <Object>[],
    'casting': <String, Object?>{},
    'sceneCount': 0,
  });

  /// How often a play without its author was opened to others.
  int reopened = 0;

  int seq = 1, edition = 2;

  /// Counts up with every published change.
  int published = 1;
  List<JsonMap> roles = [
    {'id': 'LENA', 'name': 'LENA'},
    {'id': 'r-2', 'name': 'OSKAR'},
  ];

  /// The roles of the script being written, if there are others.
  List<JsonMap>? sourceRoles;
  List<JsonMap> scenes = [
    {'id': '1', 'number': '1', 'title': 'Der Schlüssel', 'ordinal': 0},
    {'id': 's-b', 'number': '10.5', 'title': 'Der Keller', 'ordinal': 1},
  ];

  /// The lines as they are being written.
  late List<JsonMap> blocks = [for (final line in lines) _block(line)];

  /// The lines as everybody reads them.
  late List<JsonMap> lines = [
    _line('direction', 'Die Bühne ist leer.', kind: 'direction'),
    _line('lena-1', 'Wo ist der Schlüssel?', roles: ['LENA']),
    _line('light', 'Warmes Licht, 40 %.', kind: 'lighting'),
    _line('oskar-1', 'Unter der Matte.', roles: ['r-2']),
    {
      ..._line('cue-a-1', 'LENA AN', kind: 'microphone'),
      'isAutoMic': true,
      'micCueType': 'EIN',
    },
    _line('lena-2', 'Da ist nichts.', roles: ['LENA'], scene: 's-b'),
  ];

  static JsonMap _line(
    String id,
    String text, {
    String kind = 'dialogue',
    List<String> roles = const [],
    String scene = '1',
  }) => {
    'id': id,
    'sceneId': scene,
    'category': kind,
    'roles': roles,
    'text': text,
  };

  static JsonMap _block(JsonMap line) => {
    'id': line['id'],
    'sceneId': line['sceneId'],
    'kind': line['category'],
    'roles': line['roles'],
    'text': line['text'],
    'microphone': '',
    'rev': 1,
  };

  JsonMap block(String id) => blocks.firstWhere((b) => b['id'] == id);
  JsonMap line(String id) => lines.firstWhere((b) => b['id'] == id);

  /// The packages that arrived, repeated ones as well.
  final List<JsonMap> packages = [];
  final List<JsonMap> created = [];

  /// The plays begun here, with nothing in them at first; they keep what is
  /// written into them.
  final Map<String, written.ScriptServer> plays = {};

  written.ScriptServer begin(String id) => plays[id] = written.ScriptServer(
    ScriptSource(productionId: id),
    draft: true,
  );

  /// What the server says about one of [plays].
  http.Response _ofPlay(String id, String path, http.Request request) {
    final body = request.body.isEmpty
        ? null
        : jsonMap(jsonDecode(request.body));
    if (path.endsWith('/ops')) packages.add(body!);
    if (path.endsWith('/source')) fetches++;
    try {
      return jsonResponse({
        'canDelete': canDelete,
        ...plays[id]!.handle(
          '${user['personId'] ?? ''}',
          request.method,
          '${request.url.replace(path: path)}',
          body,
        ),
      });
    } on ApiException catch (error) {
      return jsonResponse({
        'error': error.message,
        'code': error.code,
      }, error.statusCode);
    }
  }

  final Set<Object?> _done = {};

  /// Lines deleted in the reader, as they were in both versions.
  final Map<Object?, (JsonMap, int, JsonMap, int)> _deleted = {};

  /// Does what the next request asks for and loses the answer.
  bool loseAnswer = false;

  /// Refuses requests about the script being written with this answer.
  http.Response? refuse;
  int takeovers = 0, starts = 0;

  /// Whether the member may delete scripts nobody has published.
  bool canDelete = true;

  /// How often the script being written was fetched.
  int fetches = 0;

  /// The other people writing right now.
  List<JsonMap> editors = [];
  final List<JsonMap> deletions = [], renames = [];
  List<JsonMap> takeoverNotes = [];

  JsonMap get document => {
    'productionId': playId,
    'revision': 'script-v2-$published',
    'edition': edition,
    'roles': [
      for (final r in roles) {...r, 'name': '${r['name']}'.toUpperCase()},
    ],
    'scenes': scenes,
    'cues': [
      for (final (i, line) in lines.indexed)
        {
          ...line,
          'ordinal': i,
          'role': [
            for (final id in jsonList(line['roles']))
              roles.firstWhere((r) => r['id'] == id)['name'],
          ].join(' & '),
        },
    ],
  };

  @override
  Future<http.Response> handle(http.Request request) async {
    if (this.override?.call(request) case final special?) return special;
    final path = request.url.path.replaceFirst(RegExp(r'/$'), '');
    if (path.endsWith('/snapshot')) {
      data['productions'] = [
        for (final p in jsonList(data['productions']).map(jsonMap))
          {
            ...p,
            'canDelete':
                canDelete &&
                p['scriptSource'] == 'app' &&
                p['scriptEdition'] == null,
          },
      ];
    }
    final id =
        RegExp(r'/productions/([^/]+)/script').firstMatch(path)?.group(1) ??
        playId;
    if (RegExp(
      r'/(?:script|scripts|source|ops|takeover|reopen|start|draft|title)$',
    ).hasMatch(path)) {
      if (offline) throw http.ClientException('test offline');
      if (path.endsWith('/script')) {
        final p = production(id);
        return textValue(p['revision']).isEmpty && p['scriptEdition'] == null
            ? jsonResponse({'error': 'Kein Drehbuch.'}, 404)
            : jsonResponse(document);
      }
      if (refuse case final answer?) return answer;
      if (cuesOnly && path.endsWith('/source')) {
        return jsonResponse({'error': 'Hierfür fehlt das Recht.'}, 403);
      }
    }
    if (plays.containsKey(id) &&
        !offline &&
        RegExp(r'/script/(?:source|ops|changes)$').hasMatch(path)) {
      return _ofPlay(id, path, request);
    }
    if (path.endsWith('/script/changes') && !offline) {
      return jsonResponse({
        'seq': seq,
        'batches': <Object>[],
        'editors': editors,
      });
    }
    if (path.endsWith('/script/start')) {
      starts++;
      describe(id, {'scriptSource': 'app', 'scriptMine': true});
      begin(id);
      return jsonResponse({'id': id});
    }
    if (path.endsWith('/script/title')) {
      final body = jsonMap(jsonDecode(request.body)), play = production(id);
      renames.add({...body, 'id': id, 'method': request.method});
      if (body['version'] != play['version']) {
        return jsonResponse({
          'error': 'Inzwischen geändert.',
          'code': 'version_conflict',
        }, 409);
      }
      final version = intValue(play['version']) + 1;
      describe(id, {'title': body['title'], 'version': version});
      return jsonResponse({'version': version});
    }
    if (path.endsWith('/script/draft')) {
      final body = jsonMap(jsonDecode(request.body));
      deletions.add({...body, 'id': id, 'method': request.method});
      if (body['seq'] != (plays[id]?.model.seq ?? seq)) {
        return jsonResponse({
          'error': 'Inzwischen geändert.',
          'code': 'version_conflict',
        }, 409);
      }
      plays.remove(id);
      if (production(id)['scriptDraft'] == true) {
        data['productions'] = [
          for (final p in jsonList(data['productions']).map(jsonMap))
            if (p['id'] != id) p,
        ];
      } else {
        clear(id);
      }
      if (loseAnswer) {
        loseAnswer = false;
        throw http.ClientException('connection lost');
      }
      return jsonResponse({'ok': true});
    }
    if (path.endsWith('/script/source')) {
      fetches++;
      final unpublished = production(id)['scriptEdition'] == null;
      return jsonResponse({
        'source': {
          'productionId': id,
          'seq': seq,
          'roles': [
            for (final r in sourceRoles ?? roles) {...r, 'rev': 1},
          ],
          'scenes': [
            for (final s in scenes) {...s, 'rev': 1},
          ],
          'blocks': blocks,
        },
        'status': unpublished ? 'draft' : 'published',
        'canDelete': unpublished && canDelete,
        'published': unpublished ? null : {'edition': edition, 'seq': seq},
        'editors': editors,
      });
    }
    if (path.endsWith('/script/ops')) {
      final body = jsonMap(jsonDecode(request.body));
      packages.add(body);
      final rejected = <JsonMap>[];
      if (cuesOnly &&
          (body['live'] != true ||
              jsonList(body['ops']).map(jsonMap).any((op) => !_isCueOp(op)))) {
        return jsonResponse({
          'error': 'Es lassen sich nur Cues ändern.',
          'code': 'only_cues',
        }, 403);
      }
      if (_done.add(body['batchId'])) {
        for (final (i, op) in jsonList(body['ops']).map(jsonMap).indexed) {
          final refused = cuesOnly
              ? _applyCue(op)
              : _apply(op, live: body['live'] == true);
          if (refused != null) rejected.add({'index': i, ...refused});
        }
        seq++;
      }
      if (loseAnswer) {
        loseAnswer = false;
        throw http.ClientException('connection lost');
      }
      return jsonResponse({
        if (!cuesOnly) ...{'seq': seq, 'batches': <Object>[]},
        'rejected': rejected,
      });
    }
    if (path.endsWith('/script/reopen')) {
      reopened++;
      describe(playId, {'scriptClosed': false, 'scriptLeft': false});
      return jsonResponse({'ok': true});
    }
    if (path.endsWith('/script/takeover')) {
      takeovers++;
      describe(playId, {'scriptSource': 'app', 'scriptEdition': 1});
      if (loseAnswer) {
        loseAnswer = false;
        throw http.ClientException('connection lost');
      }
      return jsonResponse({'ok': true, 'notes': takeoverNotes});
    }
    if (path.endsWith('/scripts')) {
      final body = jsonMap(jsonDecode(request.body));
      if (created.every((b) => b['requestId'] != body['requestId'])) {
        data['productions'] = [
          ...jsonList(data['productions']),
          {
            'id': 'neues-stueck',
            'title': body['title'],
            'subtitle': body['subtitle'],
            'version': 1,
            'scriptSource': 'app',
            'scriptDraft': true,
            'scriptMine': true,
          },
        ];
        begin('neues-stueck');
      }
      created.add(body);
      if (loseAnswer) {
        loseAnswer = false;
        throw http.ClientException('connection lost');
      }
      return jsonResponse({'id': 'neues-stueck'});
    }
    return super.handle(request);
  }

  static const _cueKinds = {
    'technical',
    'lighting',
    'audio',
    'props',
    'microphone',
  };
  bool _isCueOp(JsonMap op) {
    final ids = [op['id'], ...jsonList(op['ids'])];
    return _cueKinds.contains(
          op['kind'] ?? jsonMap(op['set'])['kind'] ?? 'lighting',
        ) &&
        lines.every(
          (l) => !ids.contains(l['id']) || _cueKinds.contains(l['category']),
        );
  }

  /// The same for the crew: only the published version counts.
  JsonMap? _applyCue(JsonMap op) {
    final now = lines.where((l) => l['id'] == op['id']).firstOrNull;
    if (op['op'] == 'block.update') {
      if (now == null) return {'reason': 'missing', 'current': null};
      final was = jsonMap(op['was']), current = _block(now);
      if (jsonMap(op['set']).keys.any((f) => was[f] != current[f])) {
        return {'reason': 'conflict', 'current': current..remove('rev')};
      }
      return _apply({...op, 'rev': 1 << 30}, live: true);
    }
    return _apply(op, live: true);
  }

  /// Why [op] was refused, or null once it is applied.
  JsonMap? _apply(JsonMap op, {required bool live}) {
    int at(List<JsonMap> list, Object? id) =>
        list.indexWhere((b) => b['id'] == id);
    switch (op['op']) {
      case 'block.update':
        final i = at(blocks, op['id']);
        if (i < 0) return {'reason': 'missing', 'current': null};
        final now = blocks[i], set = {...jsonMap(op['set'])};
        // Only spoken lines have roles.
        if (set['kind'] case final kind? when kind != 'dialogue') {
          set['roles'] = <String>[];
        }
        if (intValue(op['rev']) < intValue(now['rev']) &&
            set.entries.any(
              (e) => jsonEncode(now[e.key]) != jsonEncode(e.value),
            )) {
          return {'reason': 'conflict', 'current': now};
        }
        blocks[i] = {...now, ...set, 'rev': intValue(now['rev']) + 1};
        // Only what was sent, whatever else the script being written says.
        if (live) {
          published++;
          lines[at(lines, op['id'])].addAll({
            'text': ?set['text'],
            'category': ?set['kind'],
            'roles': ?set['roles'],
            'changedIn': edition,
          });
        }
      case 'block.insert':
        if (!scenes.any((s) => s['id'] == op['sceneId'])) {
          return {'reason': 'missing', 'current': null};
        }
        // Undoing a deletion: both versions get their own line back.
        if (_deleted.remove(op['id']) case (
          final block,
          final i,
          final line,
          final k,
        )) {
          blocks.insert(i, block);
          lines.insert(k, line);
          published++;
          return null;
        }
        final block = {...op, 'rev': 1}
          ..remove('op')
          ..remove('before')
          ..remove('after');
        void put(List<JsonMap> list, JsonMap entry) {
          final before = at(list, op['before']), after = at(list, op['after']);
          list.insert(
            before >= 0
                ? before
                : after >= 0
                ? after + 1
                : list.indexWhere((b) => b['sceneId'] == op['sceneId']),
            entry,
          );
        }

        put(blocks, block);
        if (live) {
          published++;
          put(lines, {
            ..._line(
              '${op['id']}',
              '${op['text']}',
              kind: '${op['kind']}',
              roles: jsonList(op['roles']).cast(),
              scene: '${op['sceneId']}',
            ),
            'changedIn': edition,
          });
        }
      case 'block.delete':
        final ids = jsonList(op['ids']);
        if (!blocks.any((b) => ids.contains(b['id']))) {
          return {'reason': 'missing', 'current': null};
        }
        if (live) {
          final i = at(blocks, ids.single), k = at(lines, ids.single);
          _deleted[ids.single] = (blocks[i], i, lines[k], k);
          lines.removeAt(k);
          published++;
        }
        blocks.removeWhere((b) => ids.contains(b['id']));
    }
    return null;
  }
}

import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:http/http.dart' as http;
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/api_client.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/story_access.dart';
import 'package:theater_app/features/script_editor/domain/story/story_card.dart';

import 'app_controller_test.dart' show jsonResponse;
import 'script_editor_ui_memory.dart';
import 'script_server_fixture.dart';

/// Answers about sharing a story like `server/src/story-access.mjs`.
class SharingServer extends ScriptServer {
  SharingServer({
    super.role,
    super.permissions,
    super.draft,
    bool sharing = true,
    this.sceneShares = false,
  }) {
    if (!sharing) return;
    final capabilities = jsonMap(data['capabilities']);
    data['capabilities'] = {
      ...capabilities,
      'features': [
        ...jsonList(capabilities['features']),
        'storyShares',
        if (sceneShares) 'sceneShares',
      ],
    };
  }

  /// Single scenes can be shared as well.
  final bool sceneShares;

  /// The states of the shared scenes, by scene; one without reads as it was
  /// published.
  final Map<String, JsonMap> stands = {};

  /// Every release that arrived, and every remark as it was sent.
  final List<List<Object?>> releases = [];
  final List<JsonMap> sentRemarks = [];

  /// What reviewers remarked on the own story.
  List<JsonMap> remarks = [];

  /// Whether all who edit scripts write along; null at a server up to 0.22.
  bool? copyOpen;

  /// Whether there is an edition, as far as [copyOpen] is concerned.
  bool copyPublished = true;

  /// Who has written in the open working copy and would lose it.
  String? writer;

  /// Loses the answer to the next change, after it was made.
  bool loseChange = false;

  http.Response _changed(JsonMap answer) {
    if (!loseChange) return jsonResponse(answer);
    loseChange = false;
    throw http.ClientException('connection lost');
  }

  JsonMap get _shares => {
    'people': people,
    'shares': [
      for (final p in people)
        if (shares[p['id']] case final share?)
          {'id': p['id'], 'name': p['name'], ...share},
    ],
    if (sceneShares)
      'scenes': [
        for (final e in stands.entries) {'id': e.key, ...e.value},
      ],
    if (copyOpen case final open?)
      'workingCopy': {'open': open, 'published': copyPublished},
  };

  static const _now = '2026-12-24T18:30:00.000Z';

  /// The state of the script here, once somebody else has written in it.
  int? newestSeq;

  http.Response? _isOutdated(JsonMap body) =>
      newestSeq == null || body['seq'] == null || body['seq'] == newestSeq
      ? null
      : jsonResponse({
          'error':
              'Das Drehbuch wurde inzwischen geändert. Bitte den neuen Stand '
              'ansehen und erneut freigeben.',
          'code': 'version_conflict',
        }, 409);

  void _share(JsonMap body) {
    final id = intValue(body['personId']), scenes = jsonList(body['scenes']);
    if (jsonList(body['areas']).isEmpty && scenes.isEmpty) {
      shares.remove(id);
      return;
    }
    shares[id] = {
      'areas': body['areas'],
      'writes': body['writes'] ?? body['mode'] == 'write',
      if (sceneShares) ...{'mode': body['mode'], 'scenes': scenes},
    };
    for (final scene in scenes) {
      stands['$scene'] ??= {'at': _now, 'changed': false};
    }
  }

  /// What a reviewer does with remarks on [story].
  http.Response _remark(http.Request request, JsonMap story) {
    final own = jsonList(story['remarks']).map(jsonMap).toList();
    if (request.method == 'DELETE') {
      final id = Uri.decodeComponent(
        request.url.pathSegments.lastWhere((s) => s.isNotEmpty),
      );
      story['remarks'] = own.where((r) => r['id'] != id).toList();
      return _changed({'ok': true});
    }
    final body = jsonMap(jsonDecode(request.body));
    sentRemarks.add(body);
    final line = jsonList(
      jsonMap(story['script'])['cues'],
    ).map(jsonMap).where((c) => c['id'] == body['blockId']).firstOrNull;
    final remark = {
      ...body,
      'quote': line?['text'] ?? '',
      'at': _now,
      'done': false,
    };
    story['remarks'] = [
      for (final old in own)
        if (old['id'] != body['id']) old,
      remark,
    ];
    return _changed({'remark': remark});
  }

  /// Who there is to share the own story with.
  List<JsonMap> people = [
    {'id': 5, 'name': 'Clara Obermaier', 'editor': false},
    {'id': 3, 'name': 'Jörg Köhler', 'editor': true},
    {'id': 9, 'name': 'Wilhelmine Brandstetter', 'editor': true},
  ];

  /// What the own story shares, by person.
  final Map<int, JsonMap> shares = {};

  /// Every change that arrived.
  final List<JsonMap> changes = [];

  /// What others share: the answers of `GET /productions/:id/story`.
  List<JsonMap> stories = [];

  /// Refuses everything about stories with this answer.
  http.Response? refuseStories;

  /// How often the list of stories was asked for.
  int listed = 0;

  @override
  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path.replaceFirst(RegExp(r'/$'), '');
    final parts = path.split('/');
    final isList = path.endsWith('/stories');
    if (path.endsWith('/script/access')) {
      if (offline) throw http.ClientException('test offline');
      final open = jsonMap(jsonDecode(request.body))['open'] == true;
      if (!open && writer != null) {
        return jsonResponse({
          'error':
              '$writer hat auch daran geschrieben. Schließen geht erst, wenn '
              'diese Person Co-Autor ist.',
          'code': 'copy_in_use',
        }, 409);
      }
      copyOpen = open;
      return _changed(_shares);
    }
    if (!isList && !parts.contains('story')) return super.handle(request);
    if (isList) listed++;
    if (offline) throw http.ClientException('test offline');
    if (refuseStories case final answer?) return answer;
    final withScenes =
        sceneShares && request.url.queryParameters['scenes'] == '1';
    if (isList) {
      return jsonResponse({
        'stories': [
          for (final story in stories)
            {
              if (withScenes)
                'scenes': jsonList(jsonMap(story['script'])['scenes']).length,
              for (final e in story.entries)
                if (!const {
                  'cards',
                  'roles',
                  'scenes',
                  'people',
                  'script',
                  'remarks',
                  'myRoleIds',
                }.contains(e.key))
                  e.key: e.value,
            },
        ],
      });
    }
    if (path.endsWith('/shares')) {
      if (request.method != 'PUT') return jsonResponse(_shares);
      final body = jsonMap(jsonDecode(request.body));
      changes.add(body);
      if (_isOutdated(body) case final answer?) return answer;
      body['people'] is List
          ? jsonList(body['people']).map(jsonMap).forEach(_share)
          : _share(body);
      for (final scene in jsonList(body['release'])) {
        stands['$scene'] = {'at': _now, 'changed': false};
      }
      return _changed(_shares);
    }
    if (path.endsWith('/scenes/release')) {
      final body = jsonMap(jsonDecode(request.body));
      final scenes = jsonList(body['scenes']);
      if (_isOutdated(body) case final answer?) return answer;
      releases.add(scenes);
      for (final scene in scenes) {
        stands['$scene'] = {'at': _now, 'changed': false};
      }
      return _changed(_shares);
    }
    if (path.endsWith('/done')) {
      final id = Uri.decodeComponent(parts[parts.length - 2]);
      final done = jsonMap(jsonDecode(request.body))['done'];
      remarks = [
        for (final r in remarks) r['id'] == id ? {...r, 'done': done} : r,
      ];
      return _changed({'remark': remarks.firstWhere((r) => r['id'] == id)});
    }
    if (request.method == 'GET' && path.endsWith('/remarks')) {
      return jsonResponse({'remarks': remarks});
    }
    final story = stories
        .where((s) => s['productionId'] == parts[parts.indexOf('story') - 1])
        .firstOrNull;
    if (story != null && parts.contains('remarks')) {
      return _remark(request, story);
    }
    return story == null
        ? jsonResponse({
            'error': 'Diese Story ist nicht (mehr) für dich freigegeben.',
            'code': 'not_shared',
          }, 404)
        : jsonResponse(story);
  }
}

/// Scenes of somebody else, as a reviewer reads them, or with [mode] `cast` an
/// actor. Invented for the tests; the member of [SharingServer] plays MARTA.
JsonMap sharedScenesJson({
  String mode = 'review',
  List<String> areas = const [],
  List<JsonMap> remarks = const [],
}) => {
  ...sharedStoryJson(areas: areas, cards: areas.isEmpty ? const [] : null),
  if (areas.isEmpty) ...{'roles': <Object>[], 'scenes': <Object>[]},
  'mode': mode,
  'updatedAt': '2026-12-24T17:30:00.000Z',
  'myRoleIds': ['r-1'],
  'remarks': remarks,
  'script': {
    'productionId': 'sommer-idee',
    'revision': 'shared-1',
    'roles': [
      {'id': 'r-1', 'name': 'MARTA', 'personId': 7, 'actor': ''},
      {'id': 'r-2', 'name': 'DER FAHRGAST', 'personId': null, 'actor': ''},
    ],
    'scenes': [
      {
        'id': 's-3',
        'number': '3',
        'title': 'An der Haltestelle',
        'ordinal': 0,
        'releasedAt': '2026-12-24T17:30:00.000Z',
      },
      {
        'id': 's-5',
        'number': '5',
        'title': 'Kurz vor Mitternacht',
        'ordinal': 1,
        'releasedAt': '2026-12-20T09:00:00.000Z',
      },
    ],
    'cues': [
      for (final (i, (id, scene, kind, role, text)) in const [
        ('scene-s-3', 's-3', 'scene', '', 'An der Haltestelle'),
        ('c-1', 's-3', 'direction', '', 'Marta sucht den Fahrplan.'),
        ('c-mic', 's-3', 'microphone', '', 'MARTA'),
        ('c-2', 's-3', 'dialogue', 'r-1', 'Hier hing er doch gestern noch.'),
        ('c-3', 's-3', 'dialogue', 'r-2', 'Gestern fuhr auch noch ein Bus.'),
        ('scene-s-5', 's-5', 'scene', '', 'Kurz vor Mitternacht'),
        ('c-4', 's-5', 'dialogue', 'r-2', 'Jetzt kommt keiner mehr.'),
      ].indexed)
        {
          'id': id,
          'ordinal': i,
          'sceneId': scene,
          'category': kind,
          'role': switch (role) {
            'r-1' => 'MARTA',
            'r-2' => 'DER FAHRGAST',
            _ => '',
          },
          if (role.isNotEmpty) 'roles': [role],
          'text': text,
          'microphone': '',
          'isAutoMic': id == 'c-mic',
          'micCueType': id == 'c-mic' ? 'EIN' : null,
        },
    ],
  },
};

/// A story of somebody else, invented for the tests.
JsonMap sharedStoryJson({
  String id = 'sommer-idee',
  List<String> areas = const ['concept', 'figures', 'relations', 'strands'],
  bool writes = false,
  List<JsonMap>? cards,
}) => {
  'productionId': id,
  'title': 'Der letzte Bus',
  'subtitle': 'Eine Komödie',
  'by': {'id': 12, 'name': 'Hannes Vogel'},
  'owner': false,
  'writes': writes,
  'areas': areas,
  'cards':
      cards ??
      [
        {
          'id': conceptId,
          'kind': 'concept',
          'rev': 1,
          'logline': 'Eine Gruppe strandet an einer Haltestelle.',
          'theme': 'Loslassen',
        },
        {
          'id': 'k-2',
          'kind': 'figure',
          'rev': 1,
          'role': 'r-1',
          'weight': 'main',
          'want': 'Alle heil nach Hause bringen.',
        },
        {
          'id': 'k-3',
          'kind': 'figure',
          'rev': 1,
          'title': 'Der Fahrgast',
          'text': 'Sitzt hinten und schweigt.',
        },
        {
          'id': 'k-4',
          'kind': 'relation',
          'rev': 1,
          'title': 'Alte Bekannte',
          'text': 'Sie erkennt ihn sofort.',
          'links': ['role:r-1', 'card:k-3'],
        },
        {
          'id': 'k-5',
          'kind': 'strand',
          'rev': 1,
          'title': 'Kommt der Bus?',
          'weight': 'main',
          'question': 'Kommen sie noch heim?',
        },
        {
          'id': 'k-6',
          'kind': 'beat',
          'rev': 1,
          'strand': 'k-5',
          'scene': 's-3',
          'title': 'Der Fahrplan fehlt',
        },
      ],
  'roles': [
    {'id': 'r-1', 'name': 'MARTA'},
  ],
  'scenes': [
    {'id': 's-3', 'number': '3', 'title': 'An der Haltestelle'},
  ],
  'people': <Object>[],
};

/// A remark on the own story, as its author gets it.
JsonMap remarkJson(
  String id,
  String scene, {
  String? line,
  String quote = '',
  String text = 'Das dürfte kürzer sein.',
  String by = '',
  bool done = false,
}) => {
  'id': id,
  'sceneId': scene,
  'blockId': line,
  'quote': quote,
  'text': text,
  'at': '2026-12-24T16:00:00.000Z',
  'done': done,
  if (by.isNotEmpty) 'by': {'id': 5, 'name': by},
};

/// The script by the lake, open in the editor, with reviewers.
class ReviewedEditor extends MemoryEditor implements ScriptEditorRemarks {
  ReviewedEditor({bool owner = true, ScriptSource? source})
    : super(source ?? lakeSource(), isDraft: true) {
    access.value = StoryAccess(
      isOwner: owner,
      writes: true,
      areas: StoryArea.values.toSet(),
    );
  }

  @override
  final ValueNotifier<int?> remarksVersion = ValueNotifier(null);

  /// The state of the script here, and at the server after a conflict.
  int seq = 7;
  int? newer;

  @override
  Future<T> withSeq<T>(Future<T> Function(int seq) work) async {
    try {
      return await work(seq);
    } on ApiException catch (error) {
      if (error.code == 'version_conflict') seq = newer ?? seq;
      rethrow;
    }
  }

  /// How often everything had to be sent.
  int flushed = 0;

  @override
  Future<void> flush() async => flushed++;
}

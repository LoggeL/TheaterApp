import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:http/http.dart' as http;
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/api_client.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/story_access.dart';

import 'app_controller_test.dart' show jsonResponse;
import 'script_editor_ui_memory.dart';
import 'script_server_fixture.dart';

/// Answers about sharing scenes like `server/src/story-access.mjs`.
class SharingServer extends ScriptServer {
  SharingServer({
    super.role,
    super.permissions,
    super.draft,
    bool sharing = true,
    bool partialPublish = false,
  }) {
    final capabilities = jsonMap(data['capabilities']);
    data['capabilities'] = {
      ...capabilities,
      'features': [
        ...jsonList(capabilities['features']),
        if (sharing) ...['storyShares', 'sceneShares'],
        if (partialPublish) 'partialPublish',
      ],
    };
  }

  /// Who has access to the app besides the member.
  List<JsonMap> people = [
    {'id': 5, 'name': 'Clara Obermaier'},
    {'id': 3, 'name': 'Jörg Köhler'},
    {'id': 9, 'name': 'Wilhelmine Brandstetter'},
  ];

  /// Which of them review the member's own play, and who reads its scenes: the
  /// `readers`, `at` and `changed` of each. Without `at` one reads as it was
  /// published.
  final Set<int> reviewers = {};
  final Map<String, JsonMap> shown = {};

  void show(
    String scene,
    String readers, {
    String? at,
    bool changed = false,
    bool? published,
  }) => shown[scene] = {
    'readers': readers,
    'at': at,
    'changed': changed,
    'published': ?published,
  };

  /// Every change that arrived.
  final List<JsonMap> changes = [];

  /// Every remark as it was sent.
  final List<JsonMap> sentRemarks = [];

  /// What reviewers remarked on the own play.
  List<JsonMap> remarks = [];

  /// Loses the answer to the next change, after it was made.
  bool loseChange = false;

  http.Response _changed(JsonMap answer) {
    if (!loseChange) return jsonResponse(answer);
    loseChange = false;
    throw http.ClientException('connection lost');
  }

  JsonMap get _shares => {
    'people': people,
    'reviewers': [
      for (final p in people)
        if (reviewers.contains(p['id'])) p,
    ],
    'scenes': [
      for (final e in shown.entries) {'id': e.key, ...e.value},
    ],
  };

  static const now = '2026-12-24T18:30:00.000Z';

  /// The state of the script here, once somebody else has written in it.
  int? newestSeq;

  http.Response _share(JsonMap body) {
    changes.add(body);
    final scenes = jsonList(body['scenes']).map(jsonMap);
    final anew = {
      ...jsonList(body['release']),
      for (final scene in scenes)
        if (scene['readers'] != null && !shown.containsKey(scene['id']))
          scene['id'],
    };
    if (anew.isNotEmpty &&
        newestSeq != null &&
        body['seq'] != null &&
        body['seq'] != newestSeq) {
      return jsonResponse({
        'error':
            'Das Drehbuch wurde inzwischen geändert. Bitte den neuen Stand '
            'ansehen und erneut freigeben.',
        'code': 'version_conflict',
      }, 409);
    }
    for (final scene in scenes) {
      final id = textValue(scene['id']);
      scene['readers'] == null
          ? shown.remove(id)
          : shown[id] = {...?shown[id], 'readers': scene['readers']};
    }
    for (final id in anew) {
      shown['$id'] = {...shown['$id']!, 'at': now, 'changed': false};
    }
    for (final person in jsonList(body['reviewers']).map(jsonMap)) {
      final id = intValue(person['id']);
      person['reviews'] == true ? reviewers.add(id) : reviewers.remove(id);
    }
    return _changed(_shares);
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
      'at': now,
      'done': false,
    };
    story['remarks'] = [
      for (final old in own)
        if (old['id'] != body['id']) old,
      remark,
    ];
    return _changed({'remark': remark});
  }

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
    if (!isList && !parts.contains('story')) return super.handle(request);
    if (isList) listed++;
    if (offline) throw http.ClientException('test offline');
    if (refuseStories case final answer?) return answer;
    if (isList) {
      return jsonResponse({
        'stories': [
          for (final story in stories)
            {
              for (final e in story.entries)
                if (!const {'script', 'remarks', 'myRoleIds'}.contains(e.key))
                  e.key: e.value,
            },
        ],
      });
    }
    if (path.endsWith('/shares')) {
      return request.method == 'PUT'
          ? _share(jsonMap(jsonDecode(request.body)))
          : jsonResponse(_shares);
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
            'error': 'Aus diesem Stück ist nichts (mehr) für dich freigegeben.',
            'code': 'not_shared',
          }, 404)
        : jsonResponse(story);
  }
}

/// Scenes of somebody else, as a [reviewer] reads them or like everybody.
/// Invented for the tests; the member of [SharingServer] plays MARTA.
JsonMap sharedScenesJson({
  String id = 'sommer-idee',
  bool reviewer = true,
  List<JsonMap> remarks = const [],
}) => {
  'productionId': id,
  'title': 'Der letzte Bus',
  'subtitle': 'Eine Komödie',
  'by': {'id': 12, 'name': 'Hannes Vogel'},
  'reviewer': reviewer,
  'scenes': 2,
  'updatedAt': '2026-12-24T17:30:00.000Z',
  'myRoleIds': ['r-1'],
  'remarks': remarks,
  'script': {
    'productionId': id,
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

/// A remark on the own play, as its author gets it.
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
    access.value = StoryAccess(isOwner: owner, hasStory: owner);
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

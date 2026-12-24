import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/script_editor/domain/story/story_card.dart';

import 'app_controller_test.dart' show jsonResponse;
import 'script_server_fixture.dart';

/// Answers about sharing a story like `server/src/story-access.mjs`.
class SharingServer extends ScriptServer {
  SharingServer({
    super.role,
    super.permissions,
    super.draft,
    bool sharing = true,
  }) {
    if (!sharing) return;
    final capabilities = jsonMap(data['capabilities']);
    data['capabilities'] = {
      ...capabilities,
      'features': [...jsonList(capabilities['features']), 'storyShares'],
    };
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
                if (!const {
                  'cards',
                  'roles',
                  'scenes',
                  'people',
                }.contains(e.key))
                  e.key: e.value,
            },
        ],
      });
    }
    if (path.endsWith('/shares')) {
      if (request.method == 'PUT') {
        final body = jsonMap(jsonDecode(request.body));
        changes.add(body);
        final id = intValue(body['personId']);
        if (jsonList(body['areas']).isEmpty) {
          shares.remove(id);
        } else {
          shares[id] = {'areas': body['areas'], 'writes': body['writes']};
        }
      }
      return jsonResponse({
        'people': people,
        'shares': [
          for (final p in people)
            if (shares[p['id']] case final share?)
              {'id': p['id'], 'name': p['name'], ...share},
        ],
      });
    }
    final story = stories
        .where((s) => s['productionId'] == parts[parts.length - 2])
        .firstOrNull;
    return story == null
        ? jsonResponse({
            'error': 'Diese Story ist nicht (mehr) für dich freigegeben.',
            'code': 'not_shared',
          }, 404)
        : jsonResponse(story);
  }
}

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

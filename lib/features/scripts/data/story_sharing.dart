import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;

import '../../../core/app_controller.dart';
import '../../../core/json.dart';
import '../../../data/api_client.dart';
import '../domain/scene_sharing.dart';

export '../domain/scene_sharing.dart';

/// A play somebody else shares scenes of with the member.
class SharedStory {
  const SharedStory({
    required this.productionId,
    required this.title,
    this.subtitle = '',
    this.by = '',
    this.reviewer = false,
    this.scenes = 0,
  });
  factory SharedStory.fromJson(JsonMap json) => SharedStory(
    productionId: textValue(json['productionId']),
    title: textValue(json['title']),
    subtitle: textValue(json['subtitle']),
    by: textValue(jsonMap(json['by'])['name']),
    reviewer: json['reviewer'] == true,
    scenes: intValue(json['scenes']),
  );

  final String productionId, title, subtitle;

  /// Whose play it is.
  final String by;

  /// Whether the member may remark on the scenes.
  final bool reviewer;

  /// How many there are for them to read.
  final int scenes;
}

/// The shared scenes, to be read.
class SharedStoryText {
  SharedStoryText.fromJson(JsonMap json, {this.isKept = false})
    : story = SharedStory.fromJson(json),
      scenes = SharedScenes.fromJson({
        ...jsonMap(json['script']),
        'productionId': json['productionId'],
      }),
      myRoleIds = {for (final id in jsonList(json['myRoleIds'])) '$id'},
      remarks = [
        for (final remark in jsonList(json['remarks']).map(jsonMap))
          StoryRemark.fromJson(remark),
      ];
  final SharedStory story;

  /// The copy on this device.
  final bool isKept;
  final SharedScenes scenes;

  /// The roles the member is cast in.
  final Set<String> myRoleIds;

  /// What the member remarked on the scenes.
  final List<StoryRemark> remarks;
}

typedef StoryPerson = ({int id, String name});

/// Who reads which scenes of the member's own play.
class StoryShares {
  StoryShares.fromJson(JsonMap json)
    : people = _people(json['people']),
      reviewers = _people(json['reviewers']),
      scenes = {
        for (final s in jsonList(json['scenes']).map(jsonMap))
          textValue(s['id']): (
            readers: s['readers'] == SceneReaders.all.name
                ? SceneReaders.all
                : SceneReaders.review,
            at: dateValue(s['at']),
            changed: s['changed'] == true,
            published: s['published'] is bool ? s['published'] as bool : null,
          ),
      };

  static List<StoryPerson> _people(Object? json) => [
    for (final p in jsonList(json).map(jsonMap))
      (id: intValue(p['id']), name: textValue(p['name'])),
  ];

  /// Everybody with access to the app but the member, by name.
  final List<StoryPerson> people;
  final List<StoryPerson> reviewers;

  /// The scenes others read, by their id.
  final Map<String, SharedScene> scenes;

  SceneReaders readersOf(String sceneId) =>
      scenes[sceneId]?.readers ?? SceneReaders.author;

  late final Set<int> _reviewerIds = {for (final p in reviewers) p.id};

  /// Everybody who could become a reviewer.
  late final List<StoryPerson> others = [
    for (final person in people)
      if (!_reviewerIds.contains(person.id)) person,
  ];
}

/// Sharing scenes (docs/story-writer.md). Changes always ask the server.
/// What is shared with the member can be read without a connection; it goes
/// as soon as the server says that it is no longer shared.
extension StorySharing on AppController {
  bool get sharesScenes => supports('sceneShares');

  String _story(String productionId, [String what = '']) =>
      '/productions/${Uri.encodeComponent(productionId)}/story$what';

  /// What others share with the member.
  Future<List<SharedStory>> sharedStories() async {
    final stories = [
      for (final story in jsonList(
        (await remote('/stories?scenes=1'))['stories'],
      ))
        jsonMap(story),
    ];
    await _copying(() => _keepOnly(stories));
    return [for (final story in stories) SharedStory.fromJson(story)];
  }

  /// The same as this device knew it last.
  Future<List<SharedStory>> keptStories() async => [
    if (sharesScenes)
      for (final story in await _keptList()) SharedStory.fromJson(story),
  ];

  /// Fails with the code `not_shared` once it is no longer shared.
  Future<SharedStoryText> sharedStory(String productionId) async {
    try {
      final story = await remote(_story(productionId, '?scenes=1'));
      await _copying(() => _keep(productionId, story));
      return SharedStoryText.fromJson(story);
    } on ApiException catch (error) {
      if (error.code == 'not_shared') {
        await _copying(() => _forget(productionId));
      }
      rethrow;
    }
  }

  /// Its scenes as they were read last, for a time without a connection.
  Future<SharedStoryText?> keptStory(String productionId) async {
    final kept = sharesScenes
        ? await scriptBackend?.read(_textKey(productionId))
        : null;
    return kept == null ? null : SharedStoryText.fromJson(kept, isKept: true);
  }

  /// What came from the server is there also when the device is full.
  static Future<void> _copying(Future<void> Function() work) async {
    try {
      await work();
    } catch (error) {
      if (kDebugMode) debugPrint('Shared scenes are not kept: $error');
    }
  }

  static const _listKey = 'shared_scenes';
  static String _textKey(String productionId) => 'shared_scenes:$productionId';

  Future<List<JsonMap>> _keptList() async => [
    for (final story in jsonList(
      (await scriptBackend?.read(_listKey))?['stories'],
    ))
      jsonMap(story),
  ];

  /// Takes the copies along of what is no longer shared.
  Future<void> _keepOnly(List<JsonMap> stories) async {
    final backend = scriptBackend;
    if (backend == null) return;
    final ids = {for (final story in stories) story['productionId']};
    final before = await _keptList();
    if (stories.isEmpty && before.isEmpty) return;
    for (final story in before) {
      final id = textValue(story['productionId']);
      if (!ids.contains(id)) await backend.remove(_textKey(id));
    }
    await backend.write(_listKey, {'stories': stories});
  }

  Future<void> _keep(String productionId, JsonMap story) async {
    final backend = scriptBackend;
    if (backend == null) return;
    // First the list: only what is on it is found again to be removed.
    final list = await _keptList();
    if (!list.any((s) => s['productionId'] == productionId)) {
      await backend.write(_listKey, {
        'stories': [
          ...list,
          {
            for (final e in story.entries)
              if (!const {'script', 'remarks', 'myRoleIds'}.contains(e.key))
                e.key: e.value,
          },
        ],
      });
    }
    await backend.write(_textKey(productionId), story);
  }

  Future<void> _forget(String productionId) async {
    final backend = scriptBackend;
    if (backend == null) return;
    await backend.remove(_textKey(productionId));
    final list = await _keptList();
    final rest = [
      for (final story in list)
        if (story['productionId'] != productionId) story,
    ];
    if (rest.length < list.length) {
      await backend.write(_listKey, {'stories': rest});
    }
  }

  // ------------------------------------------------------------- Remarks

  /// Adds the member's own [remark] or changes the one with its id; returns
  /// it as the server has it. Never waits in the outbox: the field keeps the
  /// text until it has arrived.
  Future<StoryRemark> saveRemark(
    String productionId,
    StoryRemark remark,
  ) async {
    final saved = StoryRemark.fromJson(
      jsonMap(
        (await remote(
          _story(productionId, '/remarks'),
          method: 'POST',
          body: {
            'id': remark.id,
            'sceneId': remark.sceneId,
            'blockId': remark.blockId,
            'text': remark.text,
          },
        ))['remark'],
      ),
    );
    await _copying(() => _keepRemark(productionId, remark.id, saved));
    return saved;
  }

  Future<void> deleteRemark(String productionId, String id) async {
    await remote(_remark(productionId, id), method: 'DELETE');
    await _copying(() => _keepRemark(productionId, id, null));
  }

  /// Everything the reviewers remarked; only for the owner.
  Future<List<StoryRemark>> storyRemarks(String productionId) async => [
    for (final remark in jsonList(
      (await remote(_story(productionId, '/remarks')))['remarks'],
    ))
      StoryRemark.fromJson(jsonMap(remark)),
  ];

  /// Ticks a remark off, or opens it again.
  Future<void> settleRemark(
    String productionId,
    String id, {
    required bool done,
  }) => remote(
    '${_remark(productionId, id)}/done',
    method: 'PUT',
    body: {'done': done},
  );

  String _remark(String productionId, String id) =>
      _story(productionId, '/remarks/${Uri.encodeComponent(id)}');

  /// Puts [remark] in place of the one with this [id] in the copy, too.
  Future<void> _keepRemark(
    String productionId,
    String id,
    StoryRemark? remark,
  ) async {
    final backend = scriptBackend, key = _textKey(productionId);
    final copy = await backend?.read(key);
    if (backend == null || copy == null) return;
    await backend.write(key, {
      ...copy,
      'remarks': [
        for (final old in jsonList(copy['remarks']).map(jsonMap))
          if (old['id'] != id) old,
        ?remark?.toJson(),
      ],
    });
  }

  // -------------------------------------------------------------- Sharing

  /// Only for the owner.
  Future<StoryShares> storyShares(String productionId) async =>
      StoryShares.fromJson(await remote(_story(productionId, '/shares')));

  /// Changes who reads [scenes], by their id, and who is a reviewer; what is
  /// not named stays. A scene that was the author's alone is held on to as it
  /// is now, and so are those in [release], for everybody who reads them. With
  /// [seq], the state of the script here, that fails as `version_conflict` if
  /// there is a newer one. Never waits in the outbox: whoever takes something
  /// back has to know that it is gone.
  Future<StoryShares> changeShares(
    String productionId, {
    Map<String, SceneReaders> scenes = const {},
    Map<int, bool> reviewers = const {},
    Set<String> release = const {},
    int? seq,
  }) async => StoryShares.fromJson(
    await remote(
      _story(productionId, '/shares'),
      method: 'PUT',
      body: {
        'scenes': [
          for (final MapEntry(key: id, value: readers) in scenes.entries)
            {
              'id': id,
              'readers': readers == SceneReaders.author ? null : readers.name,
            },
        ],
        'reviewers': [
          for (final MapEntry(key: id, value: reviews) in reviewers.entries)
            {'id': id, 'reviews': reviews},
        ],
        if (release.isNotEmpty) 'release': release.toList(),
        'seq': ?seq,
      },
    ),
  );
}

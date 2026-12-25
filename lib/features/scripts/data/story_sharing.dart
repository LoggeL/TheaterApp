import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;

import '../../../core/app_controller.dart';
import '../../../core/json.dart';
import '../../../data/api_client.dart';
import '../../../shared/format.dart';
import '../../script_editor/domain/script_source.dart';
import '../../script_editor/domain/story/story_access.dart';
import '../domain/scene_sharing.dart';

export '../domain/scene_sharing.dart';

/// [areas] in words, in the order of the pages.
String storyAreasText(Set<StoryArea> areas) =>
    areas.length == StoryArea.values.length
    ? 'Ganze Story'
    : [
        for (final area in StoryArea.values)
          if (areas.contains(area)) area.label,
      ].join(', ');

/// How many scenes, and which [areas]: '3 Szenen · Figuren, Stränge'.
String sharedPartsText({required int scenes, required Set<StoryArea> areas}) =>
    [
      if (scenes > 0) Fmt.count(scenes, 'Szene', 'Szenen'),
      if (areas.isNotEmpty) storyAreasText(areas),
    ].join(' · ');

/// A story somebody else shares with the member.
class SharedStory {
  const SharedStory({
    required this.productionId,
    required this.title,
    this.subtitle = '',
    this.by = '',
    this.access = StoryAccess.none,
    this.mode = ShareMode.review,
    this.scenes = 0,
  });
  factory SharedStory.fromJson(JsonMap json) => SharedStory(
    productionId: textValue(json['productionId']),
    title: textValue(json['title']),
    subtitle: textValue(json['subtitle']),
    by: textValue(jsonMap(json['by'])['name']),
    access: StoryAccess.fromJson(json),
    mode: ShareMode.of(json),
    // The list only counts them, the story itself brings them along.
    scenes: json['script'] is Map
        ? jsonList(jsonMap(json['script'])['scenes']).length
        : json['scenes'] is num
        ? intValue(json['scenes'])
        : 0,
  );

  /// The play it belongs to.
  final String productionId, title, subtitle;

  /// Whose story it is.
  final String by;
  final StoryAccess access;

  /// As whom the member sees it.
  final ShareMode mode;

  /// How many scenes there are for them to read.
  final int scenes;
}

/// The shared parts of a story, to be read.
class SharedStoryText {
  SharedStoryText.fromJson(JsonMap json, {this.isKept = false})
    : story = SharedStory.fromJson(json),
      scenes = jsonList(jsonMap(json['script'])['scenes']).isEmpty
          ? null
          : SharedScenes.fromJson({
              ...jsonMap(json['script']),
              'productionId': json['productionId'],
            }),
      myRoleIds = {for (final id in jsonList(json['myRoleIds'])) '$id'},
      remarks = [
        for (final remark in jsonList(json['remarks']).map(jsonMap))
          StoryRemark.fromJson(remark),
      ],
      source = ScriptSource.fromJson({
        for (final field in ['productionId', 'roles', 'scenes', 'cards'])
          field: json[field],
      }),
      _people = {
        for (final p in jsonList(json['people']).map(jsonMap))
          textValue(p['id']): textValue(p['name']),
      };
  final SharedStory story;

  /// The copy on this device: it has the scenes, not what the story says.
  final bool isKept;

  /// Null without a scene to read.
  final SharedScenes? scenes;

  /// The roles the member is cast in.
  final Set<String> myRoleIds;

  /// What the member remarked on the scenes.
  final List<StoryRemark> remarks;

  /// Only the cards, and the roles and scenes they speak of by name.
  final ScriptSource source;
  final Map<String, String> _people;

  /// Whom the author imagines in a part.
  String? personName(String id) => _people[id];
}

/// Somebody a story can be shared with.
typedef StoryReader = ({
  int id,
  String name,

  /// They may edit scripts, so they can write along.
  bool editor,

  /// The ids of the roles they are cast in.
  List<String> plays,
});

/// What the owner of a story shares with whom.
class StoryShares {
  StoryShares.fromJson(JsonMap json)
    : people = [
        for (final p in jsonList(json['people']).map(jsonMap))
          (
            id: intValue(p['id']),
            name: textValue(p['name']),
            editor: p['editor'] == true,
            plays: [for (final role in jsonList(p['plays'])) '$role'],
          ),
      ],
      _shares = {
        for (final s in jsonList(json['shares']).map(jsonMap))
          intValue(s['id']): StoryShare.fromJson(s),
      },
      stands = {
        for (final s in jsonList(json['scenes']).map(jsonMap))
          textValue(s['id']): (
            at: dateValue(s['at']),
            changed: s['changed'] == true,
          ),
      },
      copyIsOpen = json['workingCopy'] == null
          ? null
          : jsonMap(json['workingCopy'])['open'] == true,
      isPublished = jsonMap(json['workingCopy'])['published'] == true;

  /// Everybody there is to share with, by name.
  final List<StoryReader> people;
  final Map<int, StoryShare> _shares;

  /// The states of shared scenes, by the id of the scene. One without reads
  /// as it was published.
  final Map<String, SceneStand> stands;

  /// Whether all who edit scripts write along in the play; null with servers up
  /// to 0.22. The owner can change that once it [isPublished].
  final bool? copyIsOpen;
  final bool isPublished;

  /// What the person sees; nothing without a share.
  StoryShare of(int personId) => _shares[personId] ?? StoryShare.none;

  Iterable<StoryReader> get readers => people.where((p) => !of(p.id).isEmpty);
  Iterable<StoryReader> get others => people.where((p) => of(p.id).isEmpty);

  /// Whoever gets to see it as [mode].
  List<StoryReader> readersAs(ShareMode mode) => [
    for (final person in readers)
      if (of(person.id).mode == mode) person,
  ];

  /// The scenes somebody reads.
  late final Set<String> scenes = {
    for (final share in _shares.values) ...share.scenes,
  };
}

/// Sharing a story (docs/story-writer.md). Always asks the server and keeps
/// nothing of the story on the device: what somebody no longer shares must
/// not stay here. Only the scenes can be read without a connection; they go
/// as soon as the server says that they are no longer shared.
extension StorySharing on AppController {
  bool get sharesStories => supports('storyShares');

  /// Single scenes can be shared, with readers and with actors.
  bool get sharesScenes => sharesStories && supports('sceneShares');

  String _story(String productionId, [String what = '']) =>
      '/productions/${Uri.encodeComponent(productionId)}/story$what';

  /// What others share with the member.
  Future<List<SharedStory>> sharedStories() async {
    final withScenes = sharesScenes;
    final stories = [
      for (final story in jsonList(
        (await remote(
          withScenes ? '/stories?scenes=1' : '/stories',
        ))['stories'],
      ))
        jsonMap(story),
    ];
    if (withScenes) await _copying(() => _keepOnly(stories));
    return [for (final story in stories) SharedStory.fromJson(story)];
  }

  /// Those of them with scenes, as this device knew them last.
  Future<List<SharedStory>> keptStories() async => [
    if (sharesScenes)
      for (final story in await _keptList()) SharedStory.fromJson(story),
  ];

  /// Fails with the code `not_shared` once it is no longer shared.
  Future<SharedStoryText> sharedStory(String productionId) async {
    if (!sharesScenes) {
      return SharedStoryText.fromJson(await remote(_story(productionId)));
    }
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
    final now = [
      for (final story in stories)
        if (intValue(story['scenes']) > 0) story,
    ];
    final ids = {for (final story in now) story['productionId']};
    final before = await _keptList();
    if (now.isEmpty && before.isEmpty) return;
    for (final story in before) {
      final id = textValue(story['productionId']);
      if (!ids.contains(id)) await backend.remove(_textKey(id));
    }
    await backend.write(_listKey, {'stories': now});
  }

  Future<void> _keep(String productionId, JsonMap story) async {
    final backend = scriptBackend;
    if (backend == null) return;
    if (jsonList(jsonMap(story['script'])['scenes']).isEmpty) {
      return _forget(productionId);
    }
    final copy = {
      for (final e in story.entries)
        // What the story says stays at the server.
        if (!const {'cards', 'roles', 'scenes', 'people'}.contains(e.key))
          e.key: e.value,
    };
    // First the list: only what is on it is found again to be removed.
    final list = await _keptList();
    if (!list.any((s) => s['productionId'] == productionId)) {
      await backend.write(_listKey, {
        'stories': [
          ...list,
          {
            for (final e in copy.entries)
              if (!const {'script', 'remarks', 'myRoleIds'}.contains(e.key))
                e.key: e.value,
            'scenes': SharedStory.fromJson(story).scenes,
          },
        ],
      });
    }
    await backend.write(_textKey(productionId), copy);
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

  /// Everything reviewers remarked; for the owner and co-authors.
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

  /// Shares [areas] with a person, or nothing any more without any. Never
  /// waits in the outbox: whoever takes something back has to know that it
  /// is gone.
  Future<StoryShares> shareStory(
    String productionId, {
    required int personId,
    required Set<StoryArea> areas,
    bool writes = false,
  }) async => StoryShares.fromJson(
    await remote(
      _story(productionId, '/shares'),
      method: 'PUT',
      body: {
        'personId': personId,
        'areas': [
          for (final area in StoryArea.values)
            if (areas.contains(area)) area.name,
        ],
        'writes': writes && areas.isNotEmpty,
      },
    ),
  );

  /// The same for several people at once, all or none of them. Scenes that
  /// nobody read so far are held on to as they are now, and so are those in
  /// [release], for everybody who has them. With [seq], the state of the script
  /// here, that fails as `version_conflict` if there is a newer one.
  Future<StoryShares> shareWith(
    String productionId,
    Map<int, StoryShare> shares, {
    Set<String> release = const {},
    int? seq,
  }) async => StoryShares.fromJson(
    await remote(
      _story(productionId, '/shares'),
      method: 'PUT',
      body: {
        'people': [
          for (final MapEntry(key: id, value: share) in shares.entries)
            {'personId': id, ...share.fitting.toJson()},
        ],
        if (release.isNotEmpty) 'release': release.toList(),
        'seq': ?seq,
      },
    ),
  );

  /// Lets everybody who reads these [scenes] see them as they are now; [seq]
  /// as in [shareWith].
  Future<StoryShares> releaseScenes(
    String productionId,
    Iterable<String> scenes, {
    int? seq,
  }) async => StoryShares.fromJson(
    await remote(
      _story(productionId, '/scenes/release'),
      method: 'POST',
      body: {'scenes': scenes.toList(), 'seq': ?seq},
    ),
  );

  /// Lets all who edit scripts write along in a published play, or closes it
  /// again. Fails with the code `copy_in_use` once somebody else has written
  /// in it who would no longer get at it.
  Future<StoryShares> openWorkingCopy(
    String productionId, {
    required bool open,
  }) async => StoryShares.fromJson(
    await remote(
      '/productions/${Uri.encodeComponent(productionId)}/script/access',
      method: 'PUT',
      body: {'open': open},
    ),
  );
}

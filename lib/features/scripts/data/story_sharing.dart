import '../../../core/app_controller.dart';
import '../../../core/json.dart';
import '../../script_editor/domain/script_source.dart';
import '../../script_editor/domain/story/story_access.dart';

/// [areas] in words, in the order of the pages.
String storyAreasText(Set<StoryArea> areas) =>
    areas.length == StoryArea.values.length
    ? 'Ganze Story'
    : [
        for (final area in StoryArea.values)
          if (areas.contains(area)) area.label,
      ].join(', ');

/// A story somebody else shares with the member.
class SharedStory {
  const SharedStory({
    required this.productionId,
    required this.title,
    this.subtitle = '',
    this.by = '',
    this.access = StoryAccess.none,
  });
  factory SharedStory.fromJson(JsonMap json) => SharedStory(
    productionId: textValue(json['productionId']),
    title: textValue(json['title']),
    subtitle: textValue(json['subtitle']),
    by: textValue(jsonMap(json['by'])['name']),
    access: StoryAccess.fromJson(json),
  );

  /// The play it belongs to.
  final String productionId, title, subtitle;

  /// Whose story it is.
  final String by;
  final StoryAccess access;
}

/// The shared parts of a story, to be read.
class SharedStoryText {
  SharedStoryText.fromJson(JsonMap json)
    : story = SharedStory.fromJson(json),
      source = ScriptSource.fromJson({
        for (final field in ['productionId', 'roles', 'scenes', 'cards'])
          field: json[field],
      }),
      _people = {
        for (final p in jsonList(json['people']).map(jsonMap))
          textValue(p['id']): textValue(p['name']),
      };
  final SharedStory story;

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
          ),
      ],
      _access = {
        for (final s in jsonList(json['shares']).map(jsonMap))
          intValue(s['id']): StoryAccess.fromJson(s),
      };

  /// Everybody there is to share with, by name.
  final List<StoryReader> people;
  final Map<int, StoryAccess> _access;

  /// What the person sees; nothing without a share.
  StoryAccess of(int personId) => _access[personId] ?? StoryAccess.none;

  Iterable<StoryReader> get readers => people.where((p) => !of(p.id).isEmpty);
  Iterable<StoryReader> get others => people.where((p) => of(p.id).isEmpty);
}

/// Sharing a story (docs/story-writer.md). Always asks the server and keeps
/// nothing on the device: what somebody no longer shares must not stay here.
extension StorySharing on AppController {
  bool get sharesStories => supports('storyShares');

  String _story(String productionId, [String what = '']) =>
      '/productions/${Uri.encodeComponent(productionId)}/story$what';

  /// What others share with the member.
  Future<List<SharedStory>> sharedStories() async => [
    for (final story in jsonList((await remote('/stories'))['stories']))
      SharedStory.fromJson(jsonMap(story)),
  ];

  /// Fails with the code `not_shared` once it is no longer shared.
  Future<SharedStoryText> sharedStory(String productionId) async =>
      SharedStoryText.fromJson(await remote(_story(productionId)));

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
}

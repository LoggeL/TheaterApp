import 'package:flutter/foundation.dart';

import '../../../../core/json.dart';
import 'story_card.dart';

/// The pages of the story. Each can be shared on its own; the server calls
/// them the same (`storyAreas` in story-access.mjs).
enum StoryArea {
  scenes('Szenenbögen'),
  figures('Figuren'),
  relations('Beziehungen'),
  wishes('Wunschbesetzung'),
  strands('Stränge'),
  structure('Aufbau'),
  timeline('Zeitleiste'),
  notebook('Notizbuch'),
  concept('Stoff');

  const StoryArea(this.label);
  final String label;

  /// Where a card belongs; null for one of a newer app.
  static StoryArea? of(CardKind kind) => switch (kind) {
    CardKind.concept => concept,
    CardKind.page => notebook,
    CardKind.figure => figures,
    CardKind.scene => scenes,
    CardKind.strand || CardKind.beat => strands,
    CardKind.act => structure,
    CardKind.relation => relations,
    CardKind.event => timeline,
    CardKind.other => null,
  };

  /// It says something about characters and cannot be shared without them.
  bool get needsFigures => this == relations || this == wishes;

  /// What has to be shared along with it. Whoever [writes] on the page of the
  /// acts also changes what the scenes, strands and concept say.
  Set<StoryArea> needs({required bool writes}) => switch (this) {
    relations || wishes => const {figures},
    structure when writes => const {concept, scenes, strands},
    _ => const {},
  };
}

/// What somebody may see of the story of a play. The server decides; this
/// only keeps the app from offering what would be refused.
@immutable
class StoryAccess {
  const StoryAccess({
    this.isOwner = false,
    this.writes = false,
    this.areas = const {},
  });

  /// Of a server that says nothing about it, or in tests of a single part.
  static const all = StoryAccess(
    writes: true,
    areas: {
      StoryArea.scenes,
      StoryArea.figures,
      StoryArea.relations,
      StoryArea.wishes,
      StoryArea.strands,
      StoryArea.structure,
      StoryArea.timeline,
      StoryArea.notebook,
      StoryArea.concept,
    },
  );
  static const none = StoryAccess();

  factory StoryAccess.fromJson(JsonMap json) => StoryAccess(
    isOwner: json['owner'] == true,
    writes: json['writes'] == true,
    areas: {
      for (final name in jsonList(json['areas']))
        ?StoryArea.values.asNameMap()[name],
    },
  );

  /// Whether the story is the member's own, to share as they like.
  final bool isOwner;

  /// Whether they write along, or only read.
  final bool writes;
  final Set<StoryArea> areas;

  bool sees(StoryArea area) => areas.contains(area);

  /// Whether the editor has the page of [area] for them.
  bool opens(StoryArea area) =>
      sees(area) && areas.containsAll(area.needs(writes: true));

  /// Whether there is a page for [area] at all. The scenes and roles belong to
  /// the script: whoever writes has them, also without what the story says.
  bool hasPage(StoryArea area) =>
      opens(area) || area == StoryArea.scenes || area == StoryArea.figures;

  /// Whether a thought can be kept somewhere in the story.
  bool get takesThoughts => const [
    StoryArea.notebook,
    StoryArea.figures,
    StoryArea.strands,
  ].any(opens);

  /// Whether nothing of the story is kept from them.
  bool get isWhole => areas.length == StoryArea.values.length;

  /// Whether they may change [fields] of a card of this [kind]; all of it if
  /// they are null.
  bool mayWrite(CardKind kind, [Iterable<String>? fields]) {
    final area = StoryArea.of(kind);
    return area != null &&
        sees(area) &&
        (kind != CardKind.figure ||
            sees(StoryArea.wishes) ||
            !(fields?.any(const {'people', 'guest'}.contains) ?? false));
  }

  bool get isEmpty => areas.isEmpty;

  JsonMap toJson() => {
    'owner': isOwner,
    'writes': writes,
    'areas': [for (final area in areas) area.name],
  };

  @override
  bool operator ==(Object other) =>
      other is StoryAccess &&
      other.isOwner == isOwner &&
      other.writes == writes &&
      setEquals(other.areas, areas);
  @override
  int get hashCode =>
      Object.hash(isOwner, writes, Object.hashAllUnordered(areas));
}

import 'package:flutter/foundation.dart';

import '../../../../core/json.dart';
import 'story_card.dart';

/// The pages of the story.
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
}

/// Whether somebody has the story of a play: its owner alone, and as long as
/// nobody has begun it every author. The server decides; this only keeps the
/// app from offering what would be refused.
@immutable
class StoryAccess {
  const StoryAccess({this.isOwner = false, this.hasStory = false});

  /// Of a server that says nothing about it, or in tests of a single part.
  static const all = StoryAccess(hasStory: true);
  static const none = StoryAccess();

  /// The server names every one of its pages, or none.
  factory StoryAccess.fromJson(JsonMap json) => StoryAccess(
    isOwner: json['owner'] == true,
    hasStory: jsonList(
      json['areas'],
    ).toSet().containsAll(StoryArea.values.map((area) => area.name)),
  );

  /// Whether the play is the member's own, to share its scenes.
  final bool isOwner;
  final bool hasStory;

  /// Whether there is a page for [area]. The scenes and roles belong to the
  /// script: whoever writes has them, also without what the story says.
  bool hasPage(StoryArea area) =>
      hasStory || area == StoryArea.scenes || area == StoryArea.figures;

  JsonMap toJson() => {
    'owner': isOwner,
    'areas': [
      if (hasStory)
        for (final area in StoryArea.values) area.name,
    ],
  };

  @override
  bool operator ==(Object other) =>
      other is StoryAccess &&
      other.isOwner == isOwner &&
      other.hasStory == hasStory;
  @override
  int get hashCode => Object.hash(isOwner, hasStory);
}

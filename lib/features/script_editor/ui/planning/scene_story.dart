import 'package:flutter/foundation.dart';

import '../../domain/planning/scene_plan.dart';
import '../../domain/story/story_book.dart';

/// A strand in one scene, and how many of its steps there are still to be
/// told. The steps without a strand stand together under an empty [id].
typedef StrandHere = ({String id, String name, String color, int open});

/// What the card of a scene shows of the story. Holds nothing else, so that
/// writing on a sheet does not touch a card.
@immutable
class SceneStory {
  const SceneStory({
    this.level = '',
    this.strands = const [],
    this.planned = const [],
  });

  /// The tension, '1' to '5'; '' when it is not said.
  final String level;

  /// In the order of the strands of the play.
  final List<StrandHere> strands;

  /// Characters linked to the scene who have no line in it, beside those its
  /// content names.
  final List<String> planned;

  bool get isEmpty => level.isEmpty && strands.isEmpty;

  @override
  bool operator ==(Object other) =>
      other is SceneStory &&
      other.level == level &&
      listEquals(other.strands, strands) &&
      listEquals(other.planned, planned);
  @override
  int get hashCode =>
      Object.hash(level, Object.hashAll(strands), Object.hashAll(planned));
}

/// What the story says about each of [cards], by the id of the scene; read
/// once for all of them.
Map<String, SceneStory> storiesOf(StoryBook book, Iterable<PlanCard> cards) {
  // Open steps by scene and strand.
  final open = <String, Map<String, int>>{};
  for (final beat in book.beats) {
    if (beat.scene.isEmpty) continue;
    final strand = book.card(beat.strand)?.kind == CardKind.strand
        ? beat.strand
        : '';
    final here = open[beat.scene] ??= {};
    here[strand] = (here[strand] ?? 0) + (beat.done ? 0 : 1);
  }
  return {
    for (final card in cards)
      card.scene.id: SceneStory(
        level: book.sheetOf(card.scene.id)?['level'] ?? '',
        strands: [
          if (open[card.scene.id] case final here?) ...[
            for (final strand in book.strands)
              if (here[strand.id] case final count?)
                (
                  id: strand.id,
                  name: StoryBook.cardLabel(strand),
                  color: strand.color,
                  open: count,
                ),
            if (here[''] case final count?)
              (id: '', name: 'Ohne Strang', color: '', open: count),
          ],
        ],
        planned: [for (final f in plannedIn(book, card)) f.name],
      ),
  };
}

/// Characters linked to a scene who neither speak in it nor are named in its
/// content.
List<Figure> plannedIn(StoryBook book, PlanCard card) {
  final links = book.sheetOf(card.scene.id)?.links ?? const [];
  if (links.isEmpty) return const [];
  final there = {
    for (final role in card.roles) roleRef(role.id),
    for (final role in card.planned) roleRef(role.id),
  };
  return [
    for (final link in links)
      if (book.figure(link) case final figure? when there.add(figure.ref))
        figure,
  ];
}

/// The scenes among [cards] a strand is told in or a character belongs to:
/// speaks, is planned, or has to do with a step there.
Set<String> scenesWith(StoryBook book, Iterable<PlanCard> cards, String ref) {
  final figure = book.figure(ref);
  final steps = {
    for (final beat in book.beats)
      if (figure == null
          ? cardRef(beat.strand) == ref
          : beat.links.any((link) => identical(book.figure(link), figure)))
        beat.scene,
  };
  bool isThere(PlanCard card) =>
      steps.contains(card.scene.id) ||
      figure != null &&
          ([
                ...card.roles,
                ...card.planned,
              ].any((role) => role.id == figure.role?.id) ||
              (book.sheetOf(card.scene.id)?.links ?? const []).any(
                (link) => identical(book.figure(link), figure),
              ));
  return {
    for (final card in cards)
      if (isThere(card)) card.scene.id,
  };
}

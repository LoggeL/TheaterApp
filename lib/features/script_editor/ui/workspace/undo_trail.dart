import '../../domain/planning/source_memo.dart' show sameEntries;
import '../../domain/script_source.dart';
import '../../domain/story/story_book.dart';
import '../story/story_desk.dart';

/// The page of the story a card belongs to.
StoryArea? areaOf(CardKind kind) => switch (kind) {
  CardKind.concept => StoryArea.concept,
  CardKind.page => StoryArea.notebook,
  CardKind.figure => StoryArea.figures,
  CardKind.scene => StoryArea.scenes,
  CardKind.strand || CardKind.beat => StoryArea.strands,
  CardKind.act => StoryArea.structure,
  CardKind.relation => StoryArea.relations,
  CardKind.event => StoryArea.timeline,
  CardKind.other => null,
};

/// What a step of undo changed apart from the lines, and where to see it.
class StoryChange {
  const StoryChange(
    this.area, {
    this.seen = const {},
    this.ref,
    this.scene,
    this.beside = false,
    this.inScript = false,
  });

  /// Where it belongs, and which other pages show it as well.
  final StoryArea area;
  final Set<StoryArea> seen;

  /// The link to it; null once it is gone.
  final String? ref;

  /// The scene it is about.
  final String? scene;

  /// Whether the story beside the manuscript shows it, for its [scene].
  final bool beside;

  /// Whether it is no card but a scene or role of the script itself.
  final bool inScript;

  bool isSeenOn(StoryArea page) => page == area || seen.contains(page);

  /// Looks for it in two states of a script: a card first, then a role, then
  /// a scene. Null when none of them changed.
  static StoryChange? between(ScriptSource before, ScriptSource after) {
    if (!sameEntries(before.cards, after.cards)) {
      final was = {for (final card in before.cards) card.id: card};
      final now = {for (final card in after.cards) card.id: card};
      final changed = [
        for (final card in after.cards)
          if (!(was[card.id]?.sameAs(card) ?? false)) card,
      ];
      final gone = [
        for (final card in before.cards)
          if (!now.containsKey(card.id)) card,
      ];
      // Of several the one that holds the others: the strand, not its beats.
      final card = _first(changed.isEmpty ? gone : changed);
      if (card != null) {
        return _of(card, was[card.id], isGone: changed.isEmpty);
      }
    }
    if (!sameEntries(before.roles, after.roles)) {
      final was = {for (final role in before.roles) role.id: role};
      final role = after.roles
          .where((role) => !identical(was[role.id], role))
          .firstOrNull;
      return StoryChange(
        StoryArea.figures,
        ref: role == null ? null : roleRef(role.id),
        inScript: true,
      );
    }
    if (!sameEntries(before.scenes, after.scenes)) {
      final was = {for (final scene in before.scenes) scene.id: scene};
      final scene = after.scenes
          .where((scene) => !identical(was[scene.id], scene))
          .firstOrNull;
      return StoryChange(
        StoryArea.scenes,
        seen: const {StoryArea.strands, StoryArea.structure},
        scene: scene?.id,
        inScript: true,
      );
    }
    return null;
  }

  static StoryCard? _first(List<StoryCard> cards) {
    StoryCard? first;
    for (final card in cards) {
      if (first == null || card.kind.index < first.kind.index) first = card;
    }
    return first;
  }

  static StoryChange? _of(
    StoryCard card,
    StoryCard? was, {
    required bool isGone,
  }) {
    final area = areaOf(card.kind);
    if (area == null) return null;
    if (card.kind == CardKind.figure && !isGone && _onlyWishes(card, was)) {
      return const StoryChange(StoryArea.wishes, seen: {StoryArea.figures});
    }
    return StoryChange(
      area,
      seen: switch (card.kind) {
        CardKind.concept || CardKind.scene => const {StoryArea.structure},
        // Who is there, all of them show; what is on the sheet only one.
        CardKind.figure when isGone || was == null => const {
          StoryArea.relations,
          StoryArea.wishes,
        },
        CardKind.beat => const {StoryArea.scenes, StoryArea.structure},
        CardKind.act => const {StoryArea.scenes},
        CardKind.relation => const {StoryArea.figures},
        _ => const {},
      },
      // The link to a sheet of a scene leads to its text.
      ref: isGone || card.kind == CardKind.scene ? null : cardRef(card.id),
      scene: card.scene.isEmpty ? null : card.scene,
      beside: card.kind == CardKind.scene || card.kind == CardKind.beat,
    );
  }

  /// Whether nothing but the imagined casting differs.
  static bool _onlyWishes(StoryCard card, StoryCard? was) {
    if (was == null) return false;
    const wishes = {'people', 'guest'};
    StoryCard without(StoryCard card) => StoryCard(
      id: card.id,
      type: card.type,
      fields: {
        for (final e in card.fields.entries)
          if (!wishes.contains(e.key)) e.key: e.value,
      },
    );
    return without(card).sameAs(without(was));
  }
}

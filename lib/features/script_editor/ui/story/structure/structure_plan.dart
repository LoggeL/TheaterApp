import '../../../domain/script_source.dart';
import '../../../domain/story/story_book.dart';
import '../../../domain/story/story_progress.dart';
import '../../../domain/story/structures.dart';

/// A played scene as the arc shows it.
class ArcScene {
  const ArcScene({
    required this.scene,
    required this.index,
    required this.duration,
    this.level,
    this.expected,
    this.beats = const [],
  });
  final SourceScene scene;

  /// Its place in the play, from 0.
  final int index;
  final Duration duration;

  /// 1 to 5; null while nobody has said it.
  final int? level;

  /// What the chosen structure would have here, 1 to 5.
  final double? expected;

  /// The steps told in it, of every strand.
  final List<StoryCard> beats;

  String get id => scene.id;

  /// 'Szene 3 – An der Haltestelle'.
  String get name => scene.number.trim().isEmpty && scene.title.trim().isEmpty
      ? 'Szene ${index + 1}'
      : StoryBook.sceneLabel(scene);

  /// The same, where there is little room.
  String get short =>
      scene.number.trim().isEmpty ? name : 'Szene ${scene.number.trim()}';

  /// The level as the field holds it.
  String get choice => level == null ? '' : '$level';
}

/// The scenes from the first of an act to the next act.
class ArcAct {
  const ArcAct({
    this.card,
    required this.number,
    required this.from,
    required this.to,
    this.duration = Duration.zero,
  });

  /// Null for the scenes before the first act.
  final StoryCard? card;

  /// The first act is 1.
  final int number;

  /// Places in the play; [to] is the first one behind. Empty when the next
  /// act begins with the same scene.
  final int from, to;
  final Duration duration;

  int get length => to - from;

  /// 'Stillstand', or 'Akt 2' as long as it has no title.
  String get name => card == null
      ? 'Vor dem ersten Akt'
      : card!.title.trim().isEmpty
      ? 'Akt $number'
      : card!.title.trim();
}

/// Everything the page about the structure shows, counted once after a
/// change.
class StructurePlan {
  factory StructurePlan.of(ScriptSource source) =>
      StructurePlan._(StoryBook.of(source));

  StructurePlan._(this.book) {
    final progress = StoryProgress.of(book), expected = expectedTension(book);
    final beats = <String, List<StoryCard>>{};
    for (final beat in book.beats) {
      (beats[beat.scene] ??= []).add(beat);
    }
    duration = progress.duration;
    scenes = List.unmodifiable([
      for (final SceneProgress(:scene, :index, :duration) in progress.scenes)
        ArcScene(
          scene: scene,
          index: index,
          duration: duration,
          level: _level(book.sheetOf(scene.id)?['level']),
          expected: expected[scene.id],
          beats: beats[scene.id] ?? const [],
        ),
    ]);

    final placed = <StoryCard>[], lost = <StoryCard>[];
    for (final act in book.acts) {
      // The parked scenes stand behind all played ones.
      (book.sceneIndex(act.scene) < scenes.length ? placed : lost).add(act);
    }
    int begin(int act) => act < placed.length
        ? book.sceneIndex(placed[act].scene)
        : scenes.length;
    acts = List.unmodifiable([
      if (placed.isNotEmpty && begin(0) > 0) _act(null, 0, 0, begin(0)),
      for (final (i, card) in placed.indexed)
        _act(card, i + 1, begin(i), begin(i + 1)),
    ]);
    lostActs = List.unmodifiable(lost);
  }

  ArcAct _act(StoryCard? card, int number, int from, int to) => ArcAct(
    card: card,
    number: number,
    from: from,
    to: to,
    duration: scenes
        .getRange(from, to)
        .fold(Duration.zero, (sum, s) => sum + s.duration),
  );

  static int? _level(String? value) => switch (int.tryParse(value ?? '')) {
    final level? when level >= 1 && level <= 5 => level,
    _ => null,
  };

  final StoryBook book;

  /// The played ones, in order.
  late final List<ArcScene> scenes;

  /// In playing order, each up to the next. Begins with the scenes that no
  /// act holds, if there are any; empty without acts.
  late final List<ArcAct> acts;

  /// Acts whose first scene is gone or put aside.
  late final List<StoryCard> lostActs;
  late final Duration duration;

  /// The one the play was begun with.
  late final StoryStructure? structure = structureOf(book);

  /// Those that have a card.
  late final List<ArcAct> realActs = List.unmodifiable(
    acts.where((act) => act.card != null),
  );

  bool get hasLevels => scenes.any((scene) => scene.level != null);

  ArcScene? scene(String? id) => id == null
      ? null
      : switch (book.sceneIndex(id)) {
          final at when at < scenes.length => scenes[at],
          _ => null,
        };

  /// The act the scene at [index] is in.
  ArcAct? actAt(int index) =>
      acts.where((act) => act.from <= index && index < act.to).firstOrNull;
  ArcAct? act(String? id) =>
      realActs.where((act) => act.card!.id == id).firstOrNull;

  /// Between which places the act may begin without passing another one.
  ({int first, int last}) roomOf(ArcAct act) {
    final at = realActs.indexOf(act);
    return (
      first: at > 0 ? realActs[at - 1].from + 1 : 0,
      last: at + 1 < realActs.length
          ? realActs[at + 1].from - 1
          : scenes.length - 1,
    );
  }

  /// The strand to show without being asked: the main one, else the first
  /// that has steps.
  StoryCard? get mainStrand =>
      book.strands.where((s) => s['weight'] == 'main').firstOrNull ??
      book.strands.where((s) => book.beatsOf(s.id).isNotEmpty).firstOrNull;

  /// The steps of [strand], or of all, that no played or parked scene tells.
  List<StoryCard> looseBeats(String? strand) => [
    for (final beat in book.looseBeats)
      if (strand == null || beat.strand == strand) beat,
  ];

  /// 'Szene 3–6' as they are numbered, else how many there are.
  String rangeOf(ArcAct act) {
    if (act.length == 0) return 'noch ohne eigene Szene';
    final first = scenes[act.from].scene.number.trim(),
        last = scenes[act.to - 1].scene.number.trim();
    if (first.isEmpty || last.isEmpty) {
      return act.length == 1 ? '1 Szene' : '${act.length} Szenen';
    }
    return act.length == 1 ? 'Szene $first' : 'Szene $first–$last';
  }

  /// Behind which scene a new one belongs that tells [beat]: near the steps
  /// before and after it. Null stands for the beginning.
  String? placeFor(StoryCard beat) {
    if (scenes.isEmpty) return null;
    var after = -1, before = scenes.length;
    var passed = false;
    for (final other in book.beatsOf(beat.strand)) {
      if (other.id == beat.id) {
        passed = true;
        continue;
      }
      final at = book.sceneIndex(other.scene);
      if (at >= scenes.length) continue;
      if (!passed) {
        if (at > after) after = at;
      } else if (at < before) {
        before = at;
      }
    }
    if (after < 0 && before < scenes.length) {
      return before == 0 ? null : scenes[before - 1].id;
    }
    return scenes[after < 0 ? scenes.length - 1 : after].id;
  }
}

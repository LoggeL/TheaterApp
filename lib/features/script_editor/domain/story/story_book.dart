import '../script_source.dart';
import 'story_card.dart';
import 'story_rank.dart';
import 'story_text.dart';

export 'story_card.dart';

/// What a link of a card leads to: `role:<id>`, `scene:<id>` or `card:<id>`.
String roleRef(String id) => 'role:$id';
String sceneRef(String id) => 'scene:$id';
String cardRef(String id) => 'card:$id';

/// A character of the story: a role of the script, with or without a sheet,
/// or somebody who has no role yet.
class Figure {
  const Figure({this.role, this.card})
    : assert(role != null || card != null, 'a figure is one of them');
  final SourceRole? role;

  /// The sheet; missing until something is written on it.
  final StoryCard? card;

  /// How others link to it. A role that was only an idea before is found
  /// under both.
  String get ref => role != null ? roleRef(role!.id) : cardRef(card!.id);

  String get name => role?.name ?? card!.title;

  /// In the script, not only in the plans.
  bool get inPlay => role != null;

  /// The first thing to say about it. For a role that is its description,
  /// which has always been there.
  String get text => role != null ? role!.description : card!.text;

  String operator [](String field) => switch (field) {
    'text' => text,
    'title' => name,
    _ => card?[field] ?? '',
  };

  /// Members the author imagines in the part, the favourite first. Nobody has
  /// been asked, and this is not the casting of the app.
  List<String> get people => card?.people ?? const [];

  /// The same for somebody who is not in the app.
  String get guest => this['guest'];
  bool get hasWish => people.isNotEmpty || guest.isNotEmpty;

  /// `main`, `side`, `small` or ''.
  String get weight => this['weight'];
}

/// Where a link leads.
class StoryPlace {
  const StoryPlace({
    required this.ref,
    required this.label,
    this.figure,
    this.scene,
    this.card,
  });
  final String ref, label;
  final Figure? figure;
  final SourceScene? scene;

  /// Of any other kind.
  final StoryCard? card;
}

/// The story behind a script, put in order: what the pages read. Made anew
/// after a change; `StoryBuilder` does that.
class StoryBook {
  StoryBook.of(this.source) {
    final byKind = <CardKind, List<StoryCard>>{};
    for (final card in source.cards) {
      _cards[card.id] = card;
      (byKind[card.kind] ??= []).add(card);
    }
    List<StoryCard> sorted(CardKind kind) =>
        List.unmodifiable((byKind[kind] ?? const []).toList()..sort(byOrder));
    concept = _cards[conceptId];
    pages = sorted(CardKind.page);
    strands = sorted(CardKind.strand);
    beats = sorted(CardKind.beat);
    relations = sorted(CardKind.relation);
    events = sorted(CardKind.event);
    for (final (i, scene) in source.scenes.indexed) {
      _scenes[scene.id] = scene;
      _sceneIndex[scene.id] = i;
    }
    // In playing order; what has lost its scene comes last.
    acts = List.unmodifiable(
      sorted(CardKind.act).toList()..sort((a, b) {
        final at = sceneIndex(a.scene).compareTo(sceneIndex(b.scene));
        return at != 0 ? at : byOrder(a, b);
      }),
    );

    final roles = {for (final role in source.roles) role.id: role};
    final sheets = <String, StoryCard>{}, ideas = <StoryCard>[];
    for (final card in sorted(CardKind.figure)) {
      if (roles.containsKey(card.role) && !sheets.containsKey(card.role)) {
        sheets[card.role] = card;
      } else {
        ideas.add(card);
      }
    }
    figures = List.unmodifiable([
      for (final role in source.roles)
        Figure(role: role, card: sheets[role.id]),
      for (final card in ideas) Figure(card: card),
    ]);
    for (final figure in figures) {
      _figures[figure.ref] = figure;
      if (figure.card case final card?) _figures[cardRef(card.id)] = figure;
    }
  }

  final ScriptSource source;
  final _cards = <String, StoryCard>{};
  final _scenes = <String, SourceScene>{};
  final _sceneIndex = <String, int>{};
  final _figures = <String, Figure>{};

  /// What the play is about; missing until something is written.
  late final StoryCard? concept;

  /// All of these are in the order they were put in.
  late final List<StoryCard> pages, strands, beats, relations, events;

  /// By the scenes they begin with.
  late final List<StoryCard> acts;

  /// The roles as in the cast list, then those who are only an idea.
  late final List<Figure> figures;

  /// Nothing has been planned yet.
  bool get isEmpty => source.cards.isEmpty;

  /// The scenes that are played, in order.
  late final List<SourceScene> scenes = List.unmodifiable(
    source.scenes.where((s) => !s.parked),
  );

  StoryCard? card(String id) => _cards[id];
  SourceScene? scene(String id) => _scenes[id];

  /// The place of a scene in the play; behind all others when it is gone.
  int sceneIndex(String id) => _sceneIndex[id] ?? source.scenes.length;

  /// By a link (`role:…` or `card:…`).
  Figure? figure(String ref) => _figures[ref];

  /// What drives a scene ([CardKind.scene]).
  StoryCard? sheetOf(String sceneId) => _cards[sceneSheetId(sceneId)];

  /// Whether something is on the sheet of a scene, or a step told in it: what
  /// the manuscript does not show.
  bool isPlanned(String sceneId) =>
      (sheetOf(sceneId)?.fields.keys.any((field) => field != 'scene') ??
          false) ||
      beats.any((beat) => beat.scene == sceneId);

  List<StoryCard> beatsOf(String strandId) => [
    for (final beat in beats)
      if (beat.strand == strandId) beat,
  ];
  List<StoryCard> beatsIn(String sceneId) => [
    for (final beat in beats)
      if (beat.scene == sceneId) beat,
  ];

  /// Beats that are in no scene that is there.
  late final List<StoryCard> looseBeats = List.unmodifiable(
    beats.where((beat) => !_scenes.containsKey(beat.scene)),
  );

  /// Beats without a strand that is there.
  late final List<StoryCard> strayBeats = List.unmodifiable(
    beats.where((beat) => _cards[beat.strand]?.kind != CardKind.strand),
  );

  /// The strands that have a beat in the scene.
  List<StoryCard> strandsIn(String sceneId) {
    final ids = {for (final beat in beatsIn(sceneId)) beat.strand};
    return [
      for (final strand in strands)
        if (ids.contains(strand.id)) strand,
    ];
  }

  /// The act a scene is in: the last one that has begun.
  StoryCard? actOf(String sceneId) {
    final at = sceneIndex(sceneId);
    StoryCard? now;
    for (final act in acts) {
      if (!_scenes.containsKey(act.scene) || sceneIndex(act.scene) > at) break;
      now = act;
    }
    return now;
  }

  /// The characters who speak in a scene, by how early they do.
  List<Figure> figuresIn(String sceneId) {
    final roles = <String>{
      for (final block in source.blocks)
        if (block.sceneId == sceneId) ...block.roles,
    };
    return [for (final id in roles) ?_figures[roleRef(id)]];
  }

  List<StoryCard> relationsOf(Figure figure) => [
    for (final relation in relations)
      if (relation.links.any((ref) => identical(_figures[ref], figure)))
        relation,
  ];

  /// Whether [ref] and [other] lead to the same.
  bool samePlace(String ref, String other) {
    if (ref == other) return true;
    final figure = _figures[ref];
    return figure != null && identical(figure, _figures[other]);
  }

  /// The pages that link to [ref].
  List<StoryCard> pagesFor(String ref) => [
    for (final page in pages)
      if (page.links.any((link) => samePlace(link, ref))) page,
  ];

  /// Where a link leads; null when it is gone.
  StoryPlace? place(String ref) {
    if (_figures[ref] case final figure?) {
      return StoryPlace(
        ref: figure.ref,
        label: figure.name.isEmpty ? 'Figur ohne Namen' : figure.name,
        figure: figure,
      );
    }
    final id = ref.substring(ref.indexOf(':') + 1);
    if (ref.startsWith('scene:')) {
      final scene = _scenes[id];
      return scene == null
          ? null
          : StoryPlace(ref: ref, label: sceneLabel(scene), scene: scene);
    }
    final card = ref.startsWith('card:') ? _cards[id] : null;
    return card == null
        ? null
        : StoryPlace(ref: ref, label: cardLabel(card), card: card);
  }

  static String sceneLabel(SourceScene scene) => [
    if (scene.number.isNotEmpty) 'Szene ${scene.number}',
    if (scene.title.isNotEmpty) scene.title,
  ].join(' – ').ifEmpty(scene.parked ? 'Szene in der Ablage' : 'Szene');

  /// The title, else how the text begins, else what kind of card it is.
  static String cardLabel(StoryCard card) {
    if (card.title.trim().isNotEmpty) return card.title.trim();
    final text = shortened(card.text.trim().split('\n').first, 60);
    if (text.isNotEmpty) return text;
    return switch (card.kind) {
      CardKind.concept => 'Stoff',
      CardKind.page => 'Notiz ohne Titel',
      CardKind.figure => 'Figur ohne Namen',
      CardKind.scene => 'Szene',
      CardKind.strand => 'Strang ohne Namen',
      CardKind.beat => 'Schritt ohne Titel',
      CardKind.act => 'Akt ohne Titel',
      CardKind.relation => 'Beziehung',
      CardKind.event => 'Ereignis ohne Titel',
      CardKind.other => 'Eintrag',
    };
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

import 'package:flutter/foundation.dart';

import '../../../domain/planning/stage_presence.dart' show RoleNames;
import '../../../domain/script_source.dart';
import '../../../domain/story/story_book.dart';
import '../../../domain/story/story_text.dart';

/// A strand and its steps in the scene; without [strand] those that belong to
/// none.
class StrandHere {
  const StrandHere(this.strand, this.steps, this.course);
  final StoryCard? strand;
  final List<StoryCard> steps;

  /// What it told last and brings next, in one sentence; may be empty.
  final String course;
}

/// Somebody in the scene; [planned] without a line so far.
class PersonHere {
  const PersonHere(this.figure, {required this.planned});
  final Figure figure;
  final bool planned;
}

/// A page about the scene, or about the characters named in [about].
class PageHere {
  const PageHere(this.page, this.about);
  final StoryCard page;
  final String about;
}

/// Everything the panel shows about one scene, and nothing else: as long as
/// two of them are the same there is nothing to build anew.
class SceneStory {
  SceneStory._({
    required this.scene,
    required this.sheet,
    required this.act,
    required this.strands,
    required this.others,
    required this.people,
    required this.pages,
  });
  final SourceScene scene;
  final StoryCard? sheet, act;

  /// Those with a step here, then the steps without a strand; [others] have
  /// none here.
  final List<StrandHere> strands, others;
  final List<PersonHere> people;
  final List<PageHere> pages;

  String get title => scene.title.trim();

  /// „Szene 3“; empty when it has no number.
  String get number =>
      scene.number.trim().isEmpty ? '' : 'Szene ${scene.number.trim()}';

  /// Null when the scene is gone.
  static SceneStory? of(ScriptSource source, String sceneId) {
    final book = StoryBook.of(source), scene = book.scene(sceneId);
    if (scene == null) return null;
    final steps = book.beatsIn(sceneId),
        strands = {for (final strand in book.strands) strand.id: <StoryCard>[]};
    final stray = <StoryCard>[];
    for (final step in steps) {
      (strands[step.strand] ?? stray).add(step);
    }
    final sheet = book.sheetOf(sceneId);
    final people = _people(book, scene, [
      ...?sheet?.links,
      for (final step in steps) ...step.links,
    ]);
    return SceneStory._(
      scene: scene,
      sheet: sheet,
      act: book.actOf(sceneId),
      strands: [
        for (final strand in book.strands)
          if (strands[strand.id]!.isNotEmpty)
            StrandHere(
              strand,
              strands[strand.id]!,
              _course(book, strand, scene),
            ),
        if (stray.isNotEmpty) StrandHere(null, stray, ''),
      ],
      others: [
        if (!scene.parked)
          for (final strand in book.strands)
            if (strands[strand.id]!.isEmpty)
              StrandHere(strand, const [], _course(book, strand, scene)),
      ],
      people: people,
      pages: _pages(book, sceneId, people),
    );
  }

  /// Who speaks here, then whom the plans of the scene name, as the scene
  /// plan has it, or link to.
  static List<PersonHere> _people(
    StoryBook book,
    SourceScene scene,
    List<String> links,
  ) {
    final speaking = book.figuresIn(scene.id);
    final names = RoleNames(book.source.roles);
    final planned = <Figure>{
      for (final id in names.idsIn('${scene.title}\n${scene.summary}'))
        ?book.figure(roleRef(id)),
      for (final link in links) ?book.figure(link),
      // An idea says itself where it belongs.
      for (final figure in book.figures)
        if (figure.card?.links.contains(sceneRef(scene.id)) ?? false) figure,
    };
    return [
      for (final figure in speaking) PersonHere(figure, planned: false),
      for (final figure in planned)
        if (!speaking.contains(figure)) PersonHere(figure, planned: true),
    ];
  }

  /// Open pages about the scene first, then those about somebody in it.
  static List<PageHere> _pages(
    StoryBook book,
    String sceneId,
    List<PersonHere> people,
  ) {
    final figures = {for (final person in people) person.figure};
    final here = <PageHere>[], theirs = <PageHere>[];
    for (final page in book.pages) {
      if (page.done) continue;
      if (page.links.contains(sceneRef(sceneId))) {
        here.add(PageHere(page, ''));
        continue;
      }
      final names = {
        for (final link in page.links)
          if (book.figure(link) case final figure?
              when figures.contains(figure))
            book.place(link)!.label,
      };
      if (names.isNotEmpty) theirs.add(PageHere(page, names.join(', ')));
    }
    return [...here, ...theirs];
  }

  static String _course(StoryBook book, StoryCard strand, SourceScene scene) {
    if (scene.parked) return '';
    final here = book.sceneIndex(scene.id);
    StoryCard? last, next, loose;
    var lastAt = -1, nextAt = -1;
    for (final step in book.beatsOf(strand.id)) {
      final place = book.scene(step.scene);
      if (place == null || place.parked) {
        if (!step.done) loose ??= step;
        continue;
      }
      final at = book.sceneIndex(place.id);
      if (at < here && at >= lastAt) (last, lastAt) = (step, at);
      if (at > here && (next == null || at < nextAt)) {
        (next, nextAt) = (step, at);
      }
    }
    String named(StoryCard step) =>
        '„${shortened(StoryBook.cardLabel(step), 48)}“';
    String place(StoryCard step) {
      final scene = book.scene(step.scene);
      if (scene == null || scene.parked) return ', noch ohne Szene';
      final number = scene.number.trim(), title = scene.title.trim();
      return number.isNotEmpty
          ? ' in Szene $number'
          : title.isNotEmpty
          ? ' in „${shortened(title, 32)}“'
          : ' in einer Szene ohne Titel';
    }

    next ??= loose;
    if (next == null) {
      return last == null
          ? ''
          : 'Zuletzt ${named(last)}${place(last)}, danach ist noch nichts '
                'geplant.';
    }
    final then = 'Nächstes ${named(next)}${place(next)}.';
    return last == null
        ? 'Als $then'
        : 'Zuletzt ${named(last)}${place(last)}, als $then';
  }

  /// All that is shown. Cards and roles that nobody touched are the very same
  /// objects after a change elsewhere.
  late final List<Object?> _shown = [
    scene.id,
    title,
    number,
    scene.parked,
    sheet,
    act,
    for (final list in [strands, others])
      for (final StrandHere(:strand, :steps, :course) in list) ...[
        strand,
        ...steps,
        course,
      ],
    for (final PersonHere(:figure, :planned) in people) ...[
      figure.role,
      figure.card,
      planned,
    ],
    for (final PageHere(:page, :about) in pages) ...[page, about],
  ];

  bool sameAs(SceneStory? other) =>
      other != null && listEquals(_shown, other._shown);
}

/// Reads one scene again and again, and hands out the same object until there
/// is something else to show.
class SceneReader {
  SceneReader(this.sceneId);
  final String sceneId;
  SceneStory? _last;

  SceneStory? call(ScriptSource source) {
    final now = SceneStory.of(source, sceneId);
    return _last = now?.sameAs(_last) ?? false ? _last : now;
  }
}

import '../script_editor.dart';
import '../script_source.dart';
import 'story_access.dart';
import 'story_book.dart';
import 'story_rank.dart';
import 'story_words.dart';
import 'story_text.dart';

/// How long the name and the description of a role may be.
const roleNameLimit = 120, roleTextLimit = 5000;

/// Every change of the story the pages make. Each is one step of undo; to
/// join several, wrap them in `together`.
extension StoryEdits on ScriptEditor {
  /// The story as it stands. Pages take a `StoryBuilder` instead.
  StoryBook get story => StoryBook.of(source);

  /// Writes on the one card about the play, begun with the first word.
  void writeConcept(Map<String, Object?> fields) =>
      _write(CardKind.concept, conceptId, fields);

  /// Writes on the sheet of a scene ([CardKind.scene]).
  void writeSceneSheet(String sceneId, Map<String, Object?> fields) =>
      _write(CardKind.scene, sceneSheetId(sceneId), fields, {'scene': sceneId});

  void _write(
    CardKind kind,
    String id,
    Map<String, Object?> fields, [
    Map<String, Object?> first = const {},
  ]) => card(id) == null
      ? addCard(kind, id: id, fields: {...first, ...fields})
      : updateCard(id, fields);

  // -------------------------------------------------------------- Figures

  /// Somebody who has no role yet. Returns the link to them.
  String addFigure(String name, {Map<String, Object?> fields = const {}}) {
    final figures = [
      for (final f in story.figures)
        if (f.card case final card? when !f.inPlay) card,
    ];
    return cardRef(
      addCard(
        CardKind.figure,
        fields: {
          'title': name.trim(),
          'order': rankAfter(figures, figures.lastOrNull?.id),
          ...fields,
        },
      ),
    );
  }

  /// Writes on the sheet of the character [ref] leads to, begun when there is
  /// none. `title` and `text` of a role are its name and description, and go
  /// there; renaming one with all its mentions is `renameRole`.
  void writeFigure(String ref, Map<String, Object?> fields) {
    final figure = story.figure(ref);
    if (figure == null) return;
    final role = figure.role;
    if (role == null) return updateCard(figure.card!.id, fields);
    final sheet = {...fields};
    final name = sheet.remove('title'), text = sheet.remove('text');
    together(() {
      if (name != null || text != null) {
        updateRole(
          role.id,
          name: name as String?,
          description: text as String?,
        );
      }
      if (sheet.isEmpty) return;
      if (figure.card case final card?) return updateCard(card.id, sheet);
      final id = figureCardId(role.id);
      addCard(
        CardKind.figure,
        // Taken, it is about somebody else by now.
        id: card(id) == null ? id : null,
        fields: {'title': role.name, 'role': role.id, ...sheet},
      );
    });
  }

  /// The role somebody called [name] would be. As at the server, a role is
  /// also known by its id, which in old plays is its first name.
  SourceRole? roleCalled(String name, {String? except}) {
    final key = roleName(name);
    SourceRole? byId;
    for (final role in source.roles) {
      if (role.id == except) continue;
      if (roleName(role.name) == key) return role;
      if (roleName(role.id) == key) byId ??= role;
    }
    return byId;
  }

  /// Takes a character that was only an idea into the play: the role called
  /// like it, added when there is none. Returns the id of the role, or null
  /// when the name cannot be one or that role has a sheet of its own.
  String? takeIntoPlay(String ref) {
    final figure = story.figure(ref), idea = figure?.card;
    if (figure == null || figure.inPlay) return figure?.role?.id;
    if (idea == null || !_canName(idea.title)) return null;
    final there = roleCalled(idea.title);
    if (there != null && story.figure(roleRef(there.id))?.card != null) {
      return null;
    }
    return together(() {
      final id = roleNamed(idea.title);
      final said = [
        there?.description.trim() ?? '',
        idea.text.trim(),
      ].where((text) => text.isNotEmpty).join('\n\n');
      // More than a role can say about itself goes along as a note. Without
      // a notebook it stays on the sheet.
      final fits = said.length <= roleTextLimit;
      if (idea.text.isNotEmpty) {
        if (fits) {
          updateRole(id, description: said);
        } else if (opens(StoryArea.notebook)) {
          addPage(title: idea.title, text: idea.text, links: [ref]);
        }
      }
      updateCard(idea.id, {
        'role': id,
        if (idea.text.isNotEmpty && (fits || opens(StoryArea.notebook)))
          'text': '',
      });
      return id;
    });
  }

  static bool _canName(String name) =>
      name.trim().isNotEmpty && roleName(name).length <= roleNameLimit;

  /// Whom the author imagines in the part, the favourite first.
  void wishFor(String ref, List<String> people, {String? guest}) =>
      writeFigure(ref, {'people': people, 'guest': guest});

  // ---------------------------------------------------- Strands and beats

  String addStrand({String title = '', String? color}) {
    final strands = story.strands;
    return addCard(
      CardKind.strand,
      fields: {
        'title': title,
        'color': color ?? nextColor([for (final s in strands) s.color]),
        'order': rankAfter(strands, strands.lastOrNull?.id),
      },
    );
  }

  /// With its beats, as one step of undo.
  void deleteStrand(String id) => together(() {
    for (final beat in story.beatsOf(id)) {
      deleteCard(beat.id);
    }
    deleteCard(id);
  });

  /// Adds a beat behind [after], or as the last of its strand.
  String addBeat({
    String strand = '',
    String scene = '',
    String title = '',
    String text = '',
    String? after,
  }) {
    final beats = story.beats;
    after ??=
        beats.where((b) => b.strand == strand).lastOrNull?.id ??
        beats.lastOrNull?.id;
    return together(
      () => addCard(
        CardKind.beat,
        fields: {
          'strand': strand,
          'scene': scene,
          'title': title,
          'text': text,
          'order': orderBehind(beats, after),
        },
      ),
    );
  }

  /// Puts a beat into another strand or scene; '' takes it out.
  void placeBeat(String id, {String? strand, String? scene}) =>
      updateCard(id, {'strand': strand, 'scene': scene});

  /// Makes a scene out of a beat: its title and text become those of the
  /// scene, and the beat is told there. Returns the scene.
  String sceneFromBeat(String id, {String? after}) => together(() {
    final beat = card(id)!;
    final scene = insertScene(
      after: after,
      title: beat.title,
      summary: beat.text.length > 5000
          ? beat.text.substring(0, cutBefore(beat.text, 5000))
          : beat.text,
    );
    updateCard(id, {'scene': scene});
    return scene;
  });

  // -------------------------------------------------- Everything else

  String addPage({
    String title = '',
    String text = '',
    String folder = '',
    String state = '',
    List<String> links = const [],
  }) => addCard(
    CardKind.page,
    fields: {
      'title': title,
      'text': text,
      'folder': folder,
      'state': state,
      'links': links,
      // The newest on top.
      'order': rankAfter(story.pages, null),
    },
  );

  /// A part of the play that begins with [scene].
  String addAct({required String scene, String title = ''}) =>
      addCard(CardKind.act, fields: {'title': title, 'scene': scene});

  /// What [a] and [b] (links) are to each other.
  String addRelation(String a, String b, {String title = ''}) => addCard(
    CardKind.relation,
    fields: {
      'title': title,
      'links': [a, b],
      'order': rankAfter(story.relations, story.relations.lastOrNull?.id),
    },
  );

  /// Something that happens behind [after], or last of all.
  String addEvent({String title = '', String when = '', String? after}) {
    final events = story.events;
    return together(
      () => addCard(
        CardKind.event,
        fields: {
          'title': title,
          'when': when,
          'order': orderBehind(events, after ?? events.lastOrNull?.id),
        },
      ),
    );
  }

  /// Puts a card behind [after] among [siblings], the sorted cards it stands
  /// with; without [after] at the beginning.
  void moveCard(String id, List<StoryCard> siblings, {String? after}) {
    if (after == id) return;
    together(() => updateCard(id, {'order': orderBehind(siblings, after, id)}));
  }

  /// The `order` for a card behind [after] among [cards], which are sorted;
  /// without [after] at the beginning. [moving] does not count.
  String orderBehind(List<StoryCard> cards, String? after, [String? moving]) {
    final others = [
      for (final card in cards)
        if (card.id != moving) card,
    ];
    final at = after == null ? 0 : others.indexWhere((c) => c.id == after) + 1;
    if (after == null || at > 0) makeRoom(others, at);
    return rankAfter([for (final c in others) card(c.id) ?? c], after);
  }

  /// Two devices may have given out the same place. Between such cards there
  /// is no room for a third, so those of [cards], which are sorted, that
  /// stand at [at] and behind it move up first.
  void makeRoom(List<StoryCard> cards, int at) {
    final before = at == 0 ? '' : cards[at - 1].order;
    var end = at;
    while (end < cards.length && cards[end].order.compareTo(before) <= 0) {
      end++;
    }
    var next = cards.elementAtOrNull(end)?.order ?? '';
    for (var i = end - 1; i >= at; i--) {
      next = rankBetween(before, next);
      updateCard(cards[i].id, {'order': next});
    }
  }

  void link(String cardId, String ref) {
    final now = card(cardId)?.links ?? const [], book = story;
    if (now.any((link) => book.samePlace(link, ref))) return;
    updateCard(cardId, {
      'links': [...now, ref],
    });
  }

  void unlink(String cardId, String ref) {
    final now = card(cardId)?.links ?? const [], book = story;
    updateCard(cardId, {
      'links': [
        for (final link in now)
          if (!book.samePlace(link, ref)) link,
      ],
    });
  }
}

/// The colour that is used least so far, in the order of [storyColors].
String nextColor(List<String> used) {
  final count = {for (final color in storyColors) color: 0};
  for (final color in used) {
    if (count.containsKey(color)) count[color] = count[color]! + 1;
  }
  final least = count.values.reduce((a, b) => a < b ? a : b);
  return storyColors.firstWhere((color) => count[color] == least);
}

import '../../../domain/script_editor.dart';
import '../../../domain/script_mentions.dart';
import '../../../domain/script_source.dart';
import '../kit/kit.dart';

/// What the sheets of the characters do beyond [StoryEdits]. Each is one step
/// of undo.
extension FigureEdits on ScriptEditor {
  /// Whether the role has lines, also in parked scenes; then it stays.
  bool speaks(SourceRole role) =>
      source.blocks.any((block) => block.roles.contains(role.id));

  /// Makes one character of two: [from] goes, and all it has and says is with
  /// [into] from then on. A role never goes into an idea. Returns in how many
  /// directions and cues the name changed.
  int mergeFigures(Figure from, Figure into) => together(() {
    if (from.role case final role?) {
      final mentions = mentionsOf(role.id);
      mergeRoles(from: role.id, into: into.role!.id);
      return replaceMentions(this, mentions, into.name);
    }
    final idea = from.card!;
    writeFigure(into.ref, _joined(idea, into));
    _relink(cardRef(idea.id), into.ref);
    deleteCard(idea.id);
    return 0;
  });

  /// What [into] has to say once the sheet [idea] belongs to it.
  Map<String, Object?> _joined(StoryCard idea, Figure into) {
    final fields = <String, Object?>{};
    for (final MapEntry(key: field, value: kind) in cardFields.entries) {
      if (const {'title', 'order', 'role'}.contains(field)) continue;
      final mine = idea[field], theirs = into[field];
      switch (kind) {
        case CardFieldKind.text || CardFieldKind.line:
          if (mine.isEmpty || mine == theirs) continue;
          final both = [
            if (theirs.isNotEmpty) theirs,
            mine,
          ].join(kind == CardFieldKind.line ? ' / ' : '\n\n');
          final limit = field == 'text' ? roleTextLimit : cardFieldLimit(field);
          if (both.length <= limit) {
            fields[field] = both;
          } else {
            addPage(
              title: '${idea.title}: ${cardFieldLabel(field, idea.kind)}',
              text: mine,
              links: [into.ref],
            );
          }
        case CardFieldKind.choice:
          if (theirs.isEmpty && mine.isNotEmpty) fields[field] = mine;
        case CardFieldKind.flag:
          if (idea.flag(field)) fields[field] = true;
        case CardFieldKind.ids:
          if (idea.ids(field).isEmpty) continue;
          fields[field] = {
            ...?into.card?.ids(field),
            ...idea.ids(field),
          }.toList();
      }
    }
    return fields;
  }

  /// Lets everything that links to [old] link to [now].
  void _relink(String old, String now) {
    final book = story;
    for (final card in source.cards) {
      if (!card.links.contains(old)) continue;
      // Nobody has a relation with themselves.
      if (card.kind == CardKind.relation &&
          card.links.any((link) => link != old && book.samePlace(link, now))) {
        continue;
      }
      updateCard(card.id, {
        'links': [for (final link in card.links) link == old ? now : link],
      });
    }
  }

  /// With its sheet. A role with lines has to stay ([speaks]).
  void deleteFigure(Figure figure) => together(() {
    if (figure.role case final role?) deleteRole(role.id);
    if (figure.card case final card?) deleteCard(card.id);
  });
}

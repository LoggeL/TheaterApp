import '../../../../../shared/format.dart';
import '../../../domain/planning/script_timeline.dart';
import '../../../domain/planning/source_memo.dart';
import '../../../domain/script_source.dart';
import '../../../domain/story/story_book.dart';
import '../../../domain/story/story_checks.dart';
import '../../../domain/story/story_progress.dart';

export '../../../domain/story/story_checks.dart' show StoryHint, StoryHintKind;
export '../../../domain/story/story_progress.dart'
    show NextKind, StoryNext, StoryProgress;

/// How the play stands, counted once, and in whole sentences.
class Stand {
  Stand._(this.progress) {
    hints = [
      for (final hint in checkStory(book, progress: progress))
        // The page says these itself.
        if (hint.kind != StoryHintKind.tooLong &&
            hint.kind != StoryHintKind.openQuestions)
          hint,
    ];
  }
  final StoryProgress progress;
  late final List<StoryHint> hints;
  StoryBook get book => progress.book;

  /// Nothing has been written or planned yet, not even a name.
  late final bool isEmpty =
      book.source.cards.every((card) => card.fields.isEmpty) &&
      book.figures.isEmpty &&
      progress.scenes.every((scene) => scene.isBlank) &&
      // What lies aside counts as well.
      book.source.blocks.every((block) => block.text.trim().isEmpty);

  /// How long it plays, against the plan; null when neither is known.
  late final String? time = () {
    final now = _whole(aboutTime(progress.duration));
    final planned = progress.planned;
    if (progress.written == 0) {
      return planned == null
          ? null
          : 'Geplant sind ${_whole(playingTime(planned))}';
    }
    if (planned == null) return 'Im Moment $now Wie lang soll es werden?';
    final over = progress.duration > planned;
    return 'Im Moment $now, geplant ${over ? 'waren' : 'sind'} '
        '${_whole(playingTime(planned))}';
  }();

  /// The scenes by how far they are; null when there is none.
  late final String? scenes = () {
    final count = progress.scenes.length, written = progress.written;
    if (count == 0) return null;
    final how = [
      for (final MapEntry(key: status, value: word) in _words.entries)
        if (progress.withStatus(status) case final n when n > 0) (n, word),
    ];
    final all = count == 1 ? 'Eine Szene' : '$count Szenen';
    final marked = progress.withStatus(SceneStatus.none) < count;
    return [
      if (!marked)
        '$all.'
      else if (how.length == 1)
        '$all, ${count == 1 ? '' : 'alle '}${how.single.$2}.'
      else
        '$all, davon '
            '${_join([for (final (n, word) in how) _whole('$n $word')])}.',
      if (written == 0)
        'Geschrieben ist noch nichts.'
      else if (count - written == 1)
        'In einer steht noch kein Text.'
      else if (count > written)
        'In ${count - written} steht noch kein Text.',
    ].join(' ');
  }();
  static const _words = {
    SceneStatus.done: 'fertig',
    SceneStatus.draft: 'in Rohfassung',
    SceneStatus.idea: 'als Idee',
    SceneStatus.none: 'ohne Stand',
  };

  /// The steps of the strands, told and open; null when there is none.
  late final String? beats = () {
    final told = progress.beatsTold, count = told + progress.beatsOpen;
    final loose = progress.looseBeats.length;
    if (count == 0) return null;
    if (count == 1) {
      return told == 1
          ? 'Ein Schritt, er ist erzählt.'
          : 'Ein Schritt, noch nicht erzählt'
                '${loose == 1 ? ' und noch ohne Szene' : ''}.';
    }
    return [
      if (told == 0)
        '$count Schritte, noch keiner erzählt.'
      else if (told == count)
        'Alle $count Schritte sind erzählt.'
      else
        '$told von $count Schritten ${told == 1 ? 'ist' : 'sind'} erzählt.',
      if (loose == 1)
        'Einer hat noch keine Szene.'
      else if (loose > 1)
        '$loose haben noch keine Szene.',
    ].join(' ');
  }();

  /// Who speaks, who does not yet, and who is only an idea.
  late final String? figures = () {
    final speaking = progress.speaking.length;
    final silent = progress.silent.length, ideas = progress.ideas.length;
    final idea = ideas == 1 ? 'ein Einfall' : '$ideas Einfälle';
    if (speaking + silent == 0) {
      return switch (ideas) {
        0 => null,
        1 => 'Ein Einfall, noch keine Rolle.',
        _ => '$ideas Einfälle, noch keine Rolle.',
      };
    }
    final parts = [
      if (speaking == 0)
        '${silent == 1 ? 'Eine Rolle' : '$silent Rollen'}, noch ohne Text'
      else ...[
        speaking == 1 ? 'Eine Rolle spricht' : '$speaking Rollen sprechen',
        if (silent == 1) 'eine noch nicht',
        if (silent > 1) '$silent noch nicht',
      ],
      if (ideas > 0) 'dazu $idea',
    ];
    return '${parts.join(', ')}.';
  }();

  /// All of it on one line, for a narrow screen; empty when there is nothing
  /// to count.
  late final String short = () {
    final open = progress.questions.length + progress.tasks.length;
    return [
      if (progress.scenes.isNotEmpty)
        _whole(Fmt.count(progress.scenes.length, 'Szene', 'Szenen')),
      if (progress.written > 0) _whole(aboutTime(progress.duration)),
      if (open > 0) _whole('$open offen'),
    ].join('$_firm· ');
  }();

  /// A number stays on the line of what it counts.
  static String _whole(String text) => text.replaceAll(' ', _firm);
  static const _firm = '\u00a0';

  static String _join(List<String> parts) => parts.length < 2
      ? parts.join()
      : '${parts.take(parts.length - 1).join(', ')} und ${parts.last}';
}

/// Keeps the [Stand] while somebody writes about the play: only a few things
/// on that card matter for it, and with a long play counting takes a moment.
class StandMemo {
  Stand? _stand;

  Stand of(StoryBook book) {
    final last = _stand;
    return last != null && _same(last.book, book)
        ? last
        : _stand = Stand._(StoryProgress.of(book));
  }

  static bool _same(StoryBook a, StoryBook b) =>
      sameEntries(a.source.blocks, b.source.blocks) &&
      sameEntries(a.source.scenes, b.source.scenes) &&
      sameEntries(a.source.roles, b.source.roles) &&
      sameEntries(_others(a), _others(b)) &&
      _matters(a.concept) == _matters(b.concept);

  static List<StoryCard> _others(StoryBook book) => [
    for (final card in book.source.cards)
      if (card.kind != CardKind.concept) card,
  ];

  /// The length, the structure, and whether the play has been summed up.
  static Object _matters(StoryCard? card) => (
    card == null || card.fields.isEmpty,
    card?['minutes'] ?? '',
    card?['structure'] ?? '',
    const [
      'logline',
      'premise',
      'text',
    ].any((field) => (card?[field] ?? '').trim().isNotEmpty),
  );
}

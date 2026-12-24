import '../../../scripts/domain/line_learning.dart' show isGroupSpeaker;
import '../planning/script_timeline.dart';
import '../planning/stage_presence.dart';
import '../script_source.dart';
import 'story_book.dart';
import 'story_progress.dart';
import 'structures.dart';

/// What [checkStory] noticed, the most useful first: hints come in this
/// order.
enum StoryHintKind {
  /// A leading character who is nowhere in the play.
  figureMissing,
  strandWithoutEnd,

  /// A strand that rests for more than a third of the play.
  strandGap,
  strandWithoutBeats,

  /// Somebody who is gone after the first third.
  figureVanishes,

  /// A leading character who comes only after the first third.
  figureLate,
  climaxEarly,
  sameTension,
  looseBeats,
  tooLong,
  openQuestions,
  figureWithoutWant,
  sceneWithoutGoal,
}

/// Something about the shape of the play that is worth a look. Only an
/// observation: there may be a good reason for it.
class StoryHint {
  const StoryHint(this.kind, this.text, this.refs)
    : assert(refs.length > 0, 'a hint leads somewhere');
  final StoryHintKind kind;

  /// A sentence.
  final String text;

  /// Links to all it is about, the one to begin with first.
  final List<String> refs;
  String get ref => refs.first;
}

/// Looks at the play as a whole. Says little: one hint of a kind at most, and
/// nothing twice about the same place. A play that has only just been begun
/// gets none.
List<StoryHint> checkStory(StoryBook book, {StoryProgress? progress}) {
  final check = _Check(book, progress ?? StoryProgress.of(book));
  if (!check.progress.hasShape) return const [];
  final hints = <StoryHint>[], places = <String>{};
  for (final kind in StoryHintKind.values) {
    final hint = check.look(kind);
    if (hint != null && places.add(hint.ref)) hints.add(hint);
  }
  return hints;
}

/// A strand and where it is told.
class _Thread {
  _Thread(this.strand);
  final StoryCard strand;
  final beats = <StoryCard>[];

  /// The scenes of its beats in playing order; empty when it has none there.
  final places = <int>[];

  bool get isSmall => strand['weight'] == 'small';
  bool has(String step) => beats.any((b) => b['step'] == step);
}

class _Check {
  _Check(this.book, this.progress) {
    final threads = {for (final s in book.strands) s.id: _Thread(s)};
    for (final beat in book.beats) {
      final thread = threads[beat.strand];
      if (thread == null) continue;
      thread.beats.add(beat);
      if (_placeOf(beat) case final place?) thread.places.add(place);
    }
    for (final thread in threads.values) {
      thread.places.sort();
      this.threads.add(thread);
    }
  }
  final StoryBook book;
  final StoryProgress progress;
  final threads = <_Thread>[];

  List<SceneProgress> get scenes => progress.scenes;
  int get count => scenes.length;

  /// Where in the play a beat is told; null without a played scene.
  int? _placeOf(StoryCard beat) {
    final index = book.sceneIndex(beat.scene);
    return index < count ? index : null;
  }

  StoryHint? look(StoryHintKind kind) => switch (kind) {
    StoryHintKind.figureMissing => _figureMissing(),
    StoryHintKind.strandWithoutEnd => _strandWithoutEnd(),
    StoryHintKind.strandGap => _strandGap(),
    StoryHintKind.strandWithoutBeats => _strandWithoutBeats(),
    StoryHintKind.figureVanishes => _figureVanishes(),
    StoryHintKind.figureLate => _figureLate(),
    StoryHintKind.climaxEarly => _climaxEarly(),
    StoryHintKind.sameTension => _sameTension(),
    StoryHintKind.looseBeats => _looseBeats(),
    StoryHintKind.tooLong => _tooLong(),
    StoryHintKind.openQuestions => _openQuestions(),
    StoryHintKind.figureWithoutWant => _figureWithoutWant(),
    StoryHintKind.sceneWithoutGoal => _sceneWithoutGoal(),
  };

  // -------------------------------------------------------------- Figures

  /// Whether so much is written that who is missing will be missed.
  late final bool _isHalfWritten =
      progress.written >= 5 && progress.written * 2 >= count;

  late final List<Figure> _leads = [
    for (final figure in book.figures)
      if (figure.weight == 'main' && figure.name.trim().isNotEmpty) figure,
  ];

  /// Who ought to be seen more than now, by what they say alone.
  late final List<Figure> _missing = [
    for (final figure in _leads)
      if (_speech(figure) == null) figure,
  ];
  late final List<Figure> _late = [
    for (final figure in _leads)
      if (_speech(figure) case final speech?
          when speech.first * 3 >= count && speech.first >= 3)
        figure,
  ];
  late final List<Figure> _gone = [
    for (final figure in book.figures)
      if (_speech(figure) case final speech?
          when (speech.last + 1) * 3 <= count && _isMissed(figure, speech))
        figure,
  ];

  RoleProgress? _speech(Figure figure) => progress.roles[figure.role?.id];

  /// Somebody with a line or two may come and go, and so may a choir.
  static bool _isMissed(Figure figure, RoleProgress speech) =>
      figure.weight == 'main' ||
      figure.weight != 'small' &&
          speech.scenes >= 2 &&
          speech.lines >= 10 &&
          !isGroupSpeaker(figure.name);

  /// Where directions and the contents of the scenes name the characters that
  /// are looked for: they need not speak to be there. Looked up once for all.
  late final Map<String, ({int first, int last})> _named = () {
    final names = RoleNames([
      for (final figure in {..._missing, ..._late, ..._gone})
        SourceRole(id: figure.ref, name: figure.name),
    ]);
    final found = <String, ({int first, int last})>{};
    void look(String text, int place) {
      for (final ref in names.idsIn(text)) {
        final now = found[ref];
        found[ref] = (
          first: now == null || place < now.first ? place : now.first,
          last: now == null || place > now.last ? place : now.last,
        );
      }
    }

    for (final SceneProgress(:scene, :index) in scenes) {
      look('${scene.title}\n${scene.summary}', index);
    }
    for (final block in book.source.blocks) {
      if (block.kind != BlockKind.direction) continue;
      final place = book.sceneIndex(block.sceneId);
      if (place < count) look(block.text, place);
    }
    return found;
  }();

  /// The scenes written among those from [from] to before [to].
  int _writtenIn(int from, int to) =>
      scenes.getRange(from, to).where((s) => s.isWritten).length;

  StoryHint? _figureMissing() {
    if (!_isHalfWritten || _missing.isEmpty) return null;
    final figures = [
      for (final figure in _missing)
        if (!_named.containsKey(figure.ref)) figure,
    ];
    if (figures.isEmpty) return null;
    final name = _nameOf(figures.first);
    return StoryHint(
      StoryHintKind.figureMissing,
      figures.length == 1
          ? '$name ist eine Hauptfigur, kommt aber noch nicht vor.'
          : '${_andMore(name, figures, 'eine weitere Hauptfigur', 'weitere Hauptfiguren')} '
                'kommen noch nicht vor.',
      _refsOf(figures),
    );
  }

  StoryHint? _figureVanishes() {
    if (_gone.isEmpty) return null;
    final figures = [
      for (final figure in _gone)
        if ((_lastOf(figure) + 1) * 3 <= count &&
            // The rest has to be written to miss somebody there.
            _writtenIn(_lastOf(figure) + 1, count) * 3 >=
                (count - _lastOf(figure) - 1) * 2)
          figure,
    ];
    if (figures.isEmpty) return null;
    final first = figures.first;
    return StoryHint(
      StoryHintKind.figureVanishes,
      '${_nameOf(first)} kommt nach ${scenes[_lastOf(first)].name} nicht '
      'mehr vor.',
      _refsOf(figures),
    );
  }

  int _lastOf(Figure figure) {
    final spoken = _speech(figure)!.last, named = _named[figure.ref]?.last;
    return named != null && named > spoken ? named : spoken;
  }

  StoryHint? _figureLate() {
    if (_late.isEmpty) return null;
    final figures = [
      for (final figure in _late)
        if (_named[figure.ref]?.first case final named
            when named == null || named >= _speech(figure)!.first)
          if (_writtenIn(0, _speech(figure)!.first) * 2 >=
              _speech(figure)!.first)
            figure,
    ];
    if (figures.isEmpty) return null;
    final first = figures.first;
    return StoryHint(
      StoryHintKind.figureLate,
      '${_nameOf(first)} ist eine Hauptfigur und tritt erst in '
      '${scenes[_speech(first)!.first].name} auf.',
      _refsOf(figures),
    );
  }

  StoryHint? _figureWithoutWant() {
    if (!_isHalfWritten) return null;
    final figures = [
      for (final figure in _leads)
        if (figure['want'].trim().isEmpty && figure['need'].trim().isEmpty)
          figure,
    ];
    if (figures.isEmpty) return null;
    final name = _nameOf(figures.first);
    return StoryHint(
      StoryHintKind.figureWithoutWant,
      figures.length == 1
          ? 'Was $name will, steht noch nicht im Bogen.'
          : 'Was ${_andMore(name, figures, 'eine weitere Hauptfigur', 'weitere Hauptfiguren')} '
                'wollen, steht noch nicht in den Bögen.',
      _refsOf(figures),
    );
  }

  // -------------------------------------------------------------- Strands

  StoryHint? _strandWithoutEnd() {
    final open = [
      for (final thread in threads)
        if (!thread.isSmall &&
            !thread.strand.done &&
            thread.beats.length >= 3 &&
            !thread.has('end') &&
            thread.strand['outcome'].trim().isEmpty &&
            // Told up to the last scenes, it most likely ends there.
            (thread.places.isEmpty || thread.places.last < count - 2) &&
            (progress.isNearlyDone ||
                thread.beats.any((b) => b['step'].isNotEmpty)))
          thread.strand,
    ];
    if (open.isEmpty) return null;
    return StoryHint(
      StoryHintKind.strandWithoutEnd,
      '${_andMore(quoted(open.first), open, 'ein weiterer Strang', 'weitere Stränge')} '
      '${open.length == 1 ? 'hat' : 'haben'} noch keine Auflösung.',
      _cardRefs(open),
    );
  }

  StoryHint? _strandGap() {
    final torn = <({StoryCard strand, int from, int to})>[];
    for (final thread in threads) {
      final places = thread.places;
      if (thread.isSmall || places.length < 3) continue;
      var from = places.first, to = places.first;
      for (var i = 1; i < places.length; i++) {
        if (places[i] - places[i - 1] > to - from) {
          from = places[i - 1];
          to = places[i];
        }
      }
      if ((to - from - 1) * 3 <= count) continue;
      if (_isPlannedBetween(thread, from, to)) continue;
      torn.add((strand: thread.strand, from: from, to: to));
    }
    if (torn.isEmpty) return null;
    torn.sort((a, b) => (b.to - b.from).compareTo(a.to - a.from));
    final (:strand, :from, :to) = torn.first;
    return StoryHint(
      StoryHintKind.strandGap,
      'Zwischen ${scenes[from].name} und ${scenes[to].name} ist von '
      '${quoted(strand)} nichts zu sehen.',
      _cardRefs([for (final gap in torn) gap.strand]),
    );
  }

  /// Whether a beat waits for its scene that belongs into the gap.
  bool _isPlannedBetween(_Thread thread, int from, int to) {
    var begun = false;
    for (final beat in thread.beats) {
      final place = _placeOf(beat);
      if (place == null) {
        if (begun) return true;
      } else {
        if (place >= to) return false;
        begun = place >= from;
      }
    }
    return false;
  }

  StoryHint? _strandWithoutBeats() {
    final empty = [
      for (final thread in threads)
        if (thread.beats.isEmpty &&
            !thread.strand.done &&
            thread.strand['question'].trim().isNotEmpty)
          thread.strand,
    ];
    if (empty.isEmpty) return null;
    return StoryHint(
      StoryHintKind.strandWithoutBeats,
      empty.length == 1
          ? '${quoted(empty.first)} stellt eine Frage, hat aber noch keinen '
                'Schritt.'
          : '${_andMore(quoted(empty.first), empty, 'ein weiterer Strang', 'weitere Stränge')} '
                'stellen eine Frage, haben aber noch keinen Schritt.',
      _cardRefs(empty),
    );
  }

  StoryHint? _looseBeats() {
    if (!progress.isNearlyDone) return null;
    final loose = progress.looseBeats;
    if (loose.isEmpty) return null;
    return StoryHint(
      StoryHintKind.looseBeats,
      '${_andMore('Der Schritt ${quoted(loose.first)}', loose, 'ein weiterer', 'weitere')} '
      '${loose.length == 1 ? 'hat' : 'haben'} noch keine Szene.',
      _cardRefs(loose),
    );
  }

  // --------------------------------------------------------------- Shape

  /// Up to here a climax is early: before the middle, or well before where
  /// the chosen structure has it.
  late final double _early = () {
    final at = structureOf(book)?.climaxAt;
    return at == null || at - .15 > .5 ? .5 : at - .15;
  }();

  bool _isEarly(int place) => place / (count - 1) < _early;

  String _follow(int place) {
    final rest = count - 1 - place;
    return rest == 1 ? 'folgt noch eine Szene' : 'folgen noch $rest Szenen';
  }

  StoryHint? _climaxEarly() {
    final peaks = [
      for (final thread in threads)
        if (thread.has('climax')) thread,
    ];
    if (peaks.isNotEmpty) {
      // A strand on the side may peak whenever it likes.
      final main =
          peaks.where((t) => t.strand['weight'] == 'main').firstOrNull ??
          (peaks.length == 1 && !peaks.single.isSmall ? peaks.single : null);
      final climax = main?.beats.lastWhere((b) => b['step'] == 'climax');
      final place = climax == null ? null : _placeOf(climax);
      if (place == null || !_isEarly(place)) return null;
      return StoryHint(
        StoryHintKind.climaxEarly,
        'Nach dem Höhepunkt von ${quoted(main!.strand)} in '
        '${scenes[place].name} ${_follow(place)}.',
        _cardRefs([climax!]),
      );
    }
    // Without a climax among the steps, the scenes may show one.
    if (_levels.nonNulls.length * 3 < count * 2) return null;
    int? place;
    var most = 0, twice = false;
    for (final (i, level) in _levels.indexed) {
      if (level == null || level < most) continue;
      twice = level == most;
      most = level;
      place = i;
    }
    if (place == null || twice || !_isEarly(place)) return null;
    return StoryHint(
      StoryHintKind.climaxEarly,
      'Am spannendsten ist ${scenes[place].name}, danach ${_follow(place)}.',
      [sceneRef(scenes[place].scene.id)],
    );
  }

  /// The tension of every played scene; null where it is not said.
  late final List<int?> _levels = [
    for (final SceneProgress(:scene) in scenes)
      int.tryParse(book.sheetOf(scene.id)?['level'] ?? ''),
  ];

  StoryHint? _sameTension() {
    var start = 0, from = 0, length = 0;
    for (var i = 0; i < count; i++) {
      if (_levels[i] == null || _levels[i] != _levels[start]) start = i;
      if (_levels[i] != null && i - start + 1 > length) {
        from = start;
        length = i - start + 1;
      }
    }
    if (length < (count < 12 ? 4 : 5)) return null;
    return StoryHint(
      StoryHintKind.sameTension,
      'Von ${scenes[from].name} bis ${scenes[from + length - 1].name} bleibt '
      'die Spannung gleich.',
      [
        for (final scene in scenes.getRange(from, from + length))
          sceneRef(scene.scene.id),
      ],
    );
  }

  StoryHint? _sceneWithoutGoal() {
    var known = 0;
    final open = <SceneProgress>[];
    for (final scene in scenes) {
      if (!scene.isWritten) continue;
      final goal = book.sheetOf(scene.scene.id)?['goal'] ?? '';
      goal.trim().isEmpty ? open.add(scene) : known++;
    }
    // Who hardly ever writes one does not need it.
    if (open.isEmpty || known < 3 || known < open.length) return null;
    return StoryHint(
      StoryHintKind.sceneWithoutGoal,
      'Für ${_andMore(open.first.name, open, 'eine weitere Szene', 'weitere Szenen')} '
      'steht noch kein Ziel fest.',
      [for (final scene in open) sceneRef(scene.scene.id)],
    );
  }

  StoryHint? _tooLong() {
    final planned = progress.planned, now = progress.duration;
    if (planned == null ||
        now < planned * 1.15 ||
        now - planned < const Duration(minutes: 10)) {
      return null;
    }
    return StoryHint(
      StoryHintKind.tooLong,
      'Das Stück dauert inzwischen ${aboutTime(now)}, geplant waren '
      '${playingTime(planned)}',
      [cardRef(conceptId)],
    );
  }

  StoryHint? _openQuestions() {
    final questions = progress.questions;
    if (!progress.isNearlyDone || questions.isEmpty) return null;
    return StoryHint(
      StoryHintKind.openQuestions,
      questions.length == 1
          ? 'Im Notizbuch ist noch eine Frage offen: '
                '${quoted(questions.single)}.'
          : 'Im Notizbuch sind noch ${_inWords(questions.length)} Fragen '
                'offen.',
      _cardRefs(questions),
    );
  }

  // --------------------------------------------------------------- Words

  /// A role is called as in the script, an idea by its title in quotes.
  static String _nameOf(Figure figure) =>
      figure.inPlay ? figure.name : quoted(figure.card!);
  static List<String> _refsOf(List<Figure> figures) => [
    for (final figure in figures) figure.ref,
  ];
  static List<String> _cardRefs(List<StoryCard> cards) => [
    for (final card in cards) cardRef(card.id),
  ];

  /// '„A“', '„A“ und ein weiterer Strang', '„A“ und drei weitere Stränge'.
  static String _andMore(
    String first,
    List<Object> all,
    String one,
    String more,
  ) => switch (all.length - 1) {
    0 => first,
    1 => '$first und $one',
    final rest => '$first und ${_inWords(rest)} $more',
  };

  static String _inWords(int number) =>
      number < _numbers.length ? _numbers[number] : '$number';
  static const _numbers = [
    'null',
    'eine',
    'zwei',
    'drei',
    'vier',
    'fünf',
    'sechs',
    'sieben',
    'acht',
    'neun',
    'zehn',
    'elf',
    'zwölf',
  ];
}

import '../free/free_lines.dart';
import '../planning/script_timeline.dart';
import '../script_checks.dart' show sceneName;
import '../script_source.dart';
import 'story_book.dart';
import 'story_text.dart';

/// How far one played scene is.
class SceneProgress {
  SceneProgress._(this.scene, this.index);
  final SourceScene scene;

  /// Its place in the play, from 0.
  final int index;
  int _lines = 0;
  bool _written = false;
  Duration _duration = Duration.zero;

  int get lines => _lines;

  /// Whether anything is said or done in it so far.
  bool get isWritten => _written;
  Duration get duration => _duration;

  /// Added, but nothing said about it yet.
  bool get isBlank =>
      !_written &&
      scene.title.trim().isEmpty &&
      scene.summary.trim().isEmpty &&
      scene.setting.trim().isEmpty;

  /// What people call it: 'Szene 3'. By its place when it has neither a
  /// number nor a title.
  String get name => scene.number.trim().isEmpty && scene.title.trim().isEmpty
      ? 'Szene ${index + 1}'
      : sceneName(scene);
}

/// Where a role speaks; [first] and [last] are places in the play.
class RoleProgress {
  RoleProgress._(this.first) : _last = first;
  final int first;
  int _last, _lines = 0, _scenes = 1;

  int get last => _last;
  int get lines => _lines;

  /// In how many scenes.
  int get scenes => _scenes;
}

/// What to do next is about; says where to go when there is nothing yet a
/// link could lead to.
enum NextKind {
  /// Saying what the play is about.
  concept,
  figure,
  strand,
  scene,

  /// Writing lines.
  write,
  beat,
  question,
  task,

  /// Reading what is there.
  read,
}

/// One suggestion how to go on.
class StoryNext {
  const StoryNext(this.kind, this.text, [this.ref]);
  final NextKind kind;

  /// A sentence.
  final String text;

  /// Where to; null when it has to be begun first.
  final String? ref;
}

/// How far the play is: scenes, time, steps and people. Counted once for the
/// page and for `checkStory`.
class StoryProgress {
  StoryProgress._(this.book);

  factory StoryProgress.of(StoryBook book) {
    final progress = StoryProgress._(book);
    final scenes = <String, SceneProgress>{
      for (final (i, scene) in book.scenes.indexed)
        scene.id: SceneProgress._(scene, i),
    };
    progress.scenes = List.unmodifiable(scenes.values);
    for (final block in asWritten(book.source).blocks) {
      final scene = scenes[block.sceneId];
      if (scene == null) continue; // Put aside.
      final time = estimatedTime(block);
      scene._duration += time;
      progress._duration += time;
      if (block.kind != BlockKind.dialogue &&
          block.kind != BlockKind.direction) {
        continue;
      }
      scene._written |= block.text.trim().isNotEmpty;
      if (block.kind != BlockKind.dialogue || isNameAlone(block)) continue;
      scene._lines++;
      for (final id in block.roles) {
        final role = progress.roles[id] ??= RoleProgress._(scene.index);
        role._lines++;
        if (role._last != scene.index) {
          role
            .._last = scene.index
            .._scenes += 1;
        }
      }
    }
    return progress;
  }

  final StoryBook book;

  /// The played ones, in order.
  late final List<SceneProgress> scenes;

  /// By the id of the role; who does not speak is missing.
  final roles = <String, RoleProgress>{};

  /// Estimated, as everywhere in the editor.
  Duration get duration => _duration;
  Duration _duration = Duration.zero;

  /// How long the play is meant to be; null when that is not said.
  late final Duration? planned = plannedTime(book.concept?['minutes'] ?? '');

  int withStatus(SceneStatus status) => _byStatus[status] ?? 0;
  late final Map<SceneStatus, int> _byStatus = () {
    final count = <SceneStatus, int>{};
    for (final SceneProgress(:scene) in scenes) {
      count[scene.status] = (count[scene.status] ?? 0) + 1;
    }
    return count;
  }();

  /// Scenes something is said or done in.
  late final int written = scenes.where((s) => s.isWritten).length;

  /// Steps that are ticked off, and those that are not.
  late final int beatsTold = book.beats.where((b) => b.done).length;
  int get beatsOpen => book.beats.length - beatsTold;

  /// Of the open ones, those without a scene.
  late final List<StoryCard> looseBeats = List.unmodifiable(
    book.looseBeats.where((b) => !b.done),
  );

  /// Roles that speak and roles that do not, and those who are only an idea.
  late final List<Figure> speaking = List.unmodifiable(
    book.figures.where((f) => f.inPlay && roles.containsKey(f.role!.id)),
  );
  late final List<Figure> silent = List.unmodifiable(
    book.figures.where((f) => f.inPlay && !roles.containsKey(f.role!.id)),
  );
  late final List<Figure> ideas = List.unmodifiable(
    book.figures.where((f) => !f.inPlay),
  );

  /// Pages of the notebook that wait for an answer, or for being done.
  late final List<StoryCard> questions = _open('question'),
      tasks = _open('task');
  List<StoryCard> _open(String state) => List.unmodifiable(
    book.pages.where((page) => page.state == state && !page.done),
  );

  /// Whether there is enough of the play to say something about its shape.
  bool get hasShape => scenes.length >= 6;

  /// Whether it is written but for the last touches: hardly a scene without
  /// text, and as long as planned, or else long or marked as done.
  bool get isNearlyDone {
    if (!hasShape || written < scenes.length * .8) return false;
    return switch (planned) {
      final planned? => duration >= planned * .75,
      _ =>
        withStatus(SceneStatus.done) >= scenes.length * .7 ||
            duration >= const Duration(minutes: 60),
    };
  }

  /// One thing that would help now. Any other is just as good.
  late final StoryNext next = _next();

  StoryNext _next() {
    final beats = book.beats;
    if (written == 0) {
      if (!_hasConcept && scenes.every((s) => s.isBlank)) {
        return StoryNext(
          NextKind.concept,
          'Schreib in einem Satz auf, worum es gehen könnte.',
          _conceptRef,
        );
      }
      final planned = scenes.where((s) => !s.isBlank).firstOrNull;
      if (planned != null) {
        return StoryNext(
          NextKind.write,
          'Schreib die ersten Zeilen von ${planned.name}.',
          sceneRef(planned.scene.id),
        );
      }
      if (book.figures.isEmpty) {
        return const StoryNext(
          NextKind.figure,
          'Überleg dir, wer vorkommt, und halte die erste Figur fest.',
        );
      }
      if (beats.isEmpty) {
        final strand = book.strands.firstOrNull;
        return strand == null
            ? const StoryNext(
                NextKind.strand,
                'Skizzier einen ersten Strang: Wer will was, und was steht '
                'im Weg?',
              )
            : StoryNext(
                NextKind.strand,
                'Überleg dir einen ersten Schritt für ${quoted(strand)}.',
                cardRef(strand.id),
              );
      }
      final beat = looseBeats.firstOrNull ?? beats.first;
      return StoryNext(
        NextKind.beat,
        'Mach aus ${quoted(beat)} deine erste Szene.',
        cardRef(beat.id),
      );
    }

    if (scenes.where((s) => !s.isWritten).firstOrNull case final empty?) {
      return StoryNext(
        NextKind.write,
        'In ${empty.name} steht noch kein Text, dort könntest du '
        'weiterschreiben.',
        sceneRef(empty.scene.id),
      );
    }
    if (looseBeats.firstOrNull case final beat?) {
      return StoryNext(
        NextKind.beat,
        'Such für ${quoted(beat)} einen Platz im Stück.',
        cardRef(beat.id),
      );
    }
    if (planned case final planned? when duration < planned * .75) {
      return StoryNext(
        NextKind.scene,
        'Bis zur geplanten Dauer fehlen noch ${aboutTime(planned - duration)}, '
        'da ist Platz für eine weitere Szene.',
        sceneRef(scenes.last.scene.id),
      );
    }
    // Only for those who mark their scenes at all.
    if (withStatus(SceneStatus.none) < scenes.length) {
      final draft = scenes
          .where((s) => s.scene.status != SceneStatus.done)
          .firstOrNull;
      if (draft != null) {
        return StoryNext(
          NextKind.write,
          '${draft.name} ist noch nicht fertig, geh sie noch einmal durch.',
          sceneRef(draft.scene.id),
        );
      }
    }
    if (questions.firstOrNull case final page?) {
      return StoryNext(
        NextKind.question,
        'Im Notizbuch wartet noch eine Frage: ${quoted(page)}.',
        cardRef(page.id),
      );
    }
    if (tasks.firstOrNull case final page?) {
      return StoryNext(
        NextKind.task,
        'Im Notizbuch steht noch eine Aufgabe: ${quoted(page)}.',
        cardRef(page.id),
      );
    }
    if (!_hasConcept) {
      return StoryNext(
        NextKind.concept,
        'Das Stück hat überall Text, fass es jetzt in einem Satz zusammen.',
        _conceptRef,
      );
    }
    return StoryNext(
      NextKind.read,
      'Überall steht Text, lies das Stück einmal laut von vorn bis hinten.',
      sceneRef(scenes.first.scene.id),
    );
  }

  bool get _hasConcept => const [
    'logline',
    'premise',
    'text',
  ].any((field) => (book.concept?[field] ?? '').trim().isNotEmpty);

  String? get _conceptRef => book.concept == null ? null : cardRef(conceptId);
}

/// A card by its label, in quotes and not too long for a sentence.
String quoted(StoryCard card) =>
    '„${shortened(StoryBook.cardLabel(card), 60)}“';

final _clock = RegExp(r'\b(\d{1,2}):([0-5]\d)\b');
final _hours = RegExp(
  r'(\d+)(?:[.,](\d+))?\s*(?:h|std|stunden?)\b\.?\s*(?:und\s*)?(\d+)?',
  caseSensitive: false,
);
final _minutes = RegExp(r'(\d+)(?:\s*(?:-|–|bis)\s*(\d+))?');

/// The planned time as people write it: '90', 'ca. 80–100 Minuten',
/// '1,5 Stunden', '1:30'. Of two numbers the longer time; null when there is
/// none.
Duration? plannedTime(String text) {
  double? minutes;
  if (_clock.firstMatch(text) case final match?) {
    minutes = int.parse(match[1]!) * 60.0 + int.parse(match[2]!);
  } else if (_hours.firstMatch(text) case final match?) {
    minutes =
        double.parse('${match[1]}.${match[2] ?? 0}') * 60 +
        double.parse(match[3] ?? '0');
  } else if (_minutes.firstMatch(text) case final match?) {
    minutes = double.parse(match[2] ?? match[1]!);
  }
  return minutes == null || minutes < 1 || minutes > 1000
      ? null
      : Duration(seconds: (minutes * 60).round());
}

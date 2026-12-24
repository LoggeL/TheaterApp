import '../../../domain/script_editor.dart';
import '../../../domain/script_source.dart';
import '../../../domain/story/story_book.dart';
import '../../../domain/story/story_edits.dart';

/// Which step stands where: the strands as rows, across the scenes that are
/// played as columns. A strand or scene is named by its id; '' stands for
/// none, and for one that is gone or put aside.
class StrandMap {
  StrandMap.of(this.book) {
    final strands = {for (final strand in book.strands) strand.id};
    for (final (i, scene) in book.scenes.indexed) {
      _columns[scene.id] = i + 1;
    }
    for (final beat in book.beats) {
      final strand = strands.contains(beat.strand) ? beat.strand : '';
      final scene = _columns.containsKey(beat.scene) ? beat.scene : '';
      final cell = _cells[(strand, scene)] ??= [];
      _places[beat.id] = (strand: strand, scene: scene, index: cell.length);
      cell.add(beat);
    }
    rows = List.unmodifiable([
      ...strands,
      if (_places.values.any((place) => place.strand.isEmpty)) '',
    ]);
    columns = List.unmodifiable(_columns.keys);
  }

  final StoryBook book;

  /// The strands in their order; '' last, if there are steps without one.
  late final List<String> rows;

  /// '' first, then the scenes in the order they are played.
  late final List<String> columns;

  final _columns = <String, int>{'': 0};
  final _cells = <(String, String), List<StoryCard>>{};
  final _places = <String, StepPlace>{};

  /// Nothing to show yet.
  bool get isEmpty => rows.isEmpty;

  /// The steps of a strand in a scene, in their order.
  List<StoryCard> cell(String strand, String scene) =>
      _cells[(strand, scene)] ?? const [];

  /// Where a step stands; null when it is gone.
  StepPlace? placeOf(String beat) => _places[beat];
  int columnOf(String scene) => _columns[scene] ?? 0;

  /// The steps of a strand as they are played, then those without a scene.
  List<StoryCard> stepsOf(String strand) => [
    for (final scene in columns.skip(1)) ...cell(strand, scene),
    ...cell(strand, ''),
  ];

  /// The columns of the first and the last scene a strand is told in; null as
  /// long as it is in none.
  ({int first, int last})? reachOf(String strand) => _reach[strand] ??= () {
    int? first, last;
    for (var i = 1; i < columns.length; i++) {
      if (cell(strand, columns[i]).isEmpty) continue;
      first ??= i;
      last = i;
    }
    return first == null ? null : (first: first, last: last!);
  }();
  final _reach = <String, ({int first, int last})?>{};

  /// Whether the play goes on after the last step of a strand and nothing
  /// says that it has come to its end.
  bool breaksOff(String strand) {
    final reach = reachOf(strand);
    return reach != null &&
        reach.last < columns.length - 1 &&
        !(book.card(strand)?.done ?? false) &&
        !cell(strand, columns[reach.last]).any((b) => b['step'] == 'end');
  }

  /// The scene a new one should follow that is made out of [beat]: its own,
  /// else that of the step before it, else the last.
  String? sceneBefore(StoryCard beat) {
    final place = placeOf(beat.id);
    if (place != null && place.scene.isNotEmpty) return place.scene;
    String? found;
    for (final other in book.beats) {
      if (other.id == beat.id) break;
      final before = placeOf(other.id)!;
      if (before.strand == place?.strand && before.scene.isNotEmpty) {
        found = before.scene;
      }
    }
    return found ?? book.scenes.lastOrNull?.id;
  }
}

/// A step among others: in a cell, the first at 0.
typedef StepPlace = ({String strand, String scene, int index});

/// Every way to put a step or a strand somewhere else ends here, so that each
/// is one step of undo.
extension StrandMoves on ScriptEditor {
  /// Adds a step called [title] with the id it has been given already, behind
  /// [after] in its cell or as the last there.
  void addStep(
    String id, {
    required String strand,
    required String scene,
    required String title,
    String? after,
  }) => together(() {
    final map = StrandMap.of(StoryBook.of(source));
    final cell = map.cell(strand, scene);
    final there = cell.any((beat) => beat.id == after);
    addCard(
      CardKind.beat,
      id: id,
      fields: {
        'strand': strand,
        'scene': scene,
        'title': title,
        'order': orderBehind(
          map.book.beats,
          _before(map, strand, scene, there ? after : cell.lastOrNull?.id),
        ),
      },
    );
  });

  /// Puts a step at [index] of a cell, counted without the step itself.
  /// Returns whether that changed anything.
  bool placeStep(
    String id, {
    required String strand,
    required String scene,
    required int index,
  }) {
    final map = StrandMap.of(StoryBook.of(source));
    final now = map.placeOf(id);
    if (now == null) return false;
    final stays = now.strand == strand && now.scene == scene;
    final others = [
      for (final beat in map.cell(strand, scene))
        if (beat.id != id) beat.id,
    ];
    final at = index.clamp(0, others.length);
    if (stays && at == now.index) return false;
    together(() {
      final before = at > 0
          ? others[at - 1]
          : others.isEmpty
          ? _before(map, strand, scene, null, moving: id)
          : _previous(map.book.beats, others.first, moving: id);
      updateCard(id, {
        // What is gone or put aside may come back: only a change is written.
        if (now.strand != strand) 'strand': strand,
        if (now.scene != scene) 'scene': scene,
        'order': orderBehind(map.book.beats, before, id),
      });
    });
    return true;
  }

  /// The step a new one goes behind so that the strand stays in the order it
  /// is played in: [after], else the last one before this scene.
  String? _before(
    StrandMap map,
    String strand,
    String scene,
    String? after, {
    String? moving,
  }) {
    if (after != null) return after;
    final all = [
      for (final beat in map.book.beats)
        if (beat.id != moving) beat,
    ];
    final own = [
      for (final beat in all)
        if (map.placeOf(beat.id)!.strand == strand) beat,
    ];
    if (own.isEmpty) return all.lastOrNull?.id;
    if (scene.isEmpty) return own.last.id;
    final column = map.columnOf(scene);
    String? before;
    for (final beat in own) {
      final at = map.columnOf(map.placeOf(beat.id)!.scene);
      if (at > 0 && at < column) before = beat.id;
    }
    if (before != null) return before;
    final next = own.where((beat) {
      final at = map.columnOf(map.placeOf(beat.id)!.scene);
      return at > column;
    }).firstOrNull;
    return next == null ? own.last.id : _previous(all, next.id);
  }

  static String? _previous(
    List<StoryCard> cards,
    String id, {
    String? moving,
  }) => cards
      .takeWhile((card) => card.id != id)
      .where((card) => card.id != moving)
      .lastOrNull
      ?.id;

  /// Puts a strand at [index] among the others.
  bool placeStrand(String id, int index) {
    final strands = StoryBook.of(source).strands;
    final now = strands.indexWhere((strand) => strand.id == id);
    final at = index.clamp(0, strands.length - 1);
    if (now < 0 || now == at) return false;
    final others = [
      for (final strand in strands)
        if (strand.id != id) strand,
    ];
    moveCard(id, others, after: at == 0 ? null : others[at - 1].id);
    return true;
  }
}

/// How a scene is called where there is little room: „Szene 3“.
String shortScene(SourceScene scene) => scene.number.isNotEmpty
    ? 'Szene ${scene.number}'
    : scene.title.isNotEmpty
    ? scene.title
    : 'Szene';

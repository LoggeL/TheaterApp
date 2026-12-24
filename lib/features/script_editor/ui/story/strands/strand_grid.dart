import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../../domain/script_source.dart';
import '../kit/kit.dart';
import 'grid_marks.dart';
import 'grid_metrics.dart';
import 'grid_viewport.dart';
import 'strand_actions.dart';
import 'strand_carry.dart';
import 'strand_map.dart';
import 'strand_writer.dart';

part 'grid_cells.dart';
part 'grid_heads.dart';

/// Where the keys are: on the name of a strand, on a cell, on a step in it,
/// or on the row that adds a strand.
@immutable
class GridSpot {
  const GridSpot.name(String this.strand) : scene = null, beat = null;
  const GridSpot.cell(String this.strand, String this.scene, [this.beat]);
  const GridSpot.add() : strand = null, scene = null, beat = null;
  final String? strand, scene, beat;

  bool get isAdd => strand == null;
  bool get isName => strand != null && scene == null;

  @override
  bool operator ==(Object other) =>
      other is GridSpot &&
      other.strand == strand &&
      other.scene == scene &&
      other.beat == beat;
  @override
  int get hashCode => Object.hash(strand, scene, beat);
}

/// What the grid looked like when it was left.
class GridMemory {
  GridSpot? cursor;
  double x = 0, y = 0;
}

/// The strands as rows, across the scenes. One moves in it with the arrow
/// keys and types right away: letters begin a step below the one that is
/// chosen, Enter goes on to the next.
class StrandGrid extends StatefulWidget {
  const StrandGrid({
    super.key,
    required this.desk,
    required this.map,
    required this.mapNow,
    required this.writer,
    required this.opened,
    required this.memory,
  });
  final StoryDesk desk;
  final StrandMap map;

  /// As the story is right now; [map] may be a frame behind who types fast.
  final StrandMap Function() mapNow;
  final StrandWriter writer;

  /// The id of the step or strand that stands beside the grid.
  final String? opened;
  final GridMemory memory;

  @override
  State<StrandGrid> createState() => _StrandGridState();
}

/// A step as it stands in its cell.
class _Item {
  const _Item(this.id, this.card, this.text, this.height);
  final String id;

  /// Null while it is only being written.
  final StoryCard? card;
  final String text;
  final double height;

  bool sameAs(_Item other) =>
      id == other.id &&
      identical(card, other.card) &&
      text == other.text &&
      height == other.height;
}

/// Where what is carried would go: a cell and the place in it; without a row
/// the heading of a scene, without a column the name of a strand.
typedef _Drop = ({int? row, int? column, int index, int mark});

class _StrandGridState extends State<StrandGrid>
    with SingleTickerProviderStateMixin {
  final _keys = FocusNode(debugLabel: 'strands grid');
  late final _vertical = ScrollController(initialScrollOffset: widget.memory.y)
    ..addListener(_scrolled);
  late final _horizontal = ScrollController(
    initialScrollOffset: widget.memory.x,
  )..addListener(_scrolled);
  final _view = GlobalKey();

  GridSpot? _cursor;
  bool _focused = false;

  Carried? _carried;
  _Drop? _drop;
  Offset? _pointer;
  Offset _pull = Offset.zero;
  Ticker? _ticker;
  Duration _tick = Duration.zero;

  late GridMetrics _metrics;
  late GridPlan _plan;
  List<String> _rows = const [];
  Map<(String, String), List<_Item>> _items = const {};

  /// The cells as last built: one stays as it is while others change.
  final _built = <ChildVicinity, ({_CellLook look, Widget widget})>{};

  StoryDesk get _desk => widget.desk;
  StrandWriter get _writer => widget.writer;
  StrandMap get _map => widget.mapNow();
  StrandActions get _actions => StrandActions(context, _desk);

  @override
  void initState() {
    super.initState();
    _cursor = widget.memory.cursor;
    _keys.addListener(_focusChanged);
    _writer.addListener(_changed);
    if (widget.opened case final id?) _goTo(id);
    // A strand begun on the empty page goes on here.
    if (_writer.newStrand != null) _reveal();
  }

  @override
  void didUpdateWidget(StrandGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.writer != widget.writer) {
      oldWidget.writer.removeListener(_changed);
      _writer.addListener(_changed);
    }
    final id = widget.opened;
    if (id != null && id != oldWidget.opened) _goTo(id);
    if (_writer.isGone) {
      // The keys go on in the grid instead of nowhere.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _writer.isGone) _finish();
      });
    }
  }

  @override
  void dispose() {
    widget.memory.cursor = _cursor;
    _writer.removeListener(_changed);
    _ticker?.dispose();
    _vertical.dispose();
    _horizontal.dispose();
    _keys.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    if (_writer.now != null) _reveal();
  }

  void _focusChanged() {
    if (_focused == _keys.hasPrimaryFocus) return;
    setState(() => _focused = _keys.hasPrimaryFocus);
    if (_focused && _here == null) _set(_first);
  }

  void _scrolled() {
    if (_vertical.hasClients) widget.memory.y = _vertical.offset;
    if (_horizontal.hasClients) widget.memory.x = _horizontal.offset;
    // What is carried stays where it is while the page moves below it.
    if (_carried != null && _pointer != null) _aim();
  }

  // -------------------------------------------------------------- Cursor

  /// Chooses what was opened from another place.
  void _goTo(String id) {
    if (_here?.beat == id || _here?.isName == true && _here?.strand == id) {
      return _reveal();
    }
    final place = _map.placeOf(id);
    _cursor = place != null
        ? GridSpot.cell(place.strand, place.scene, id)
        : _map.rows.contains(id)
        ? GridSpot.name(id)
        : _cursor;
    _reveal();
  }

  GridSpot? get _first => _map.rows.isEmpty
      ? const GridSpot.add()
      : GridSpot.cell(
          _map.rows.first,
          _map.columns.first,
          _map.cell(_map.rows.first, _map.columns.first).firstOrNull?.id,
        );

  /// The cursor, where its step is by now; null when its row is gone.
  GridSpot? get _here {
    final at = _cursor;
    if (at == null || at.isAdd) return at;
    final beat = at.beat, map = _map;
    if (beat != null && !_isNew(beat)) {
      final place = map.placeOf(beat);
      if (place != null) return GridSpot.cell(place.strand, place.scene, beat);
    }
    if (!map.rows.contains(at.strand)) return null;
    if (at.isName) return at;
    return GridSpot.cell(
      at.strand!,
      map.columns.contains(at.scene) ? at.scene! : '',
      beat != null && _isNew(beat) ? beat : null,
    );
  }

  bool _isNew(String id) => switch (_writer.now) {
    final now? => now.id == id && now.isNew,
    _ => false,
  };

  void _set(GridSpot? spot, {bool follow = true}) {
    if (!mounted) return;
    setState(() => _cursor = spot);
    if (spot == null) return;
    // What stands beside the grid is what is chosen in it.
    if (follow && widget.opened != null) _open(spot);
    _reveal();
  }

  /// Shows what is there beside the grid.
  void _open(GridSpot spot) {
    if (spot.beat case final beat? when !_isNew(beat)) {
      _desk.beat.value = beat;
    } else if (spot.isName && spot.strand!.isNotEmpty) {
      _desk.strand.value = spot.strand;
    }
  }

  void _close() => _desk.beat.value = _desk.strand.value = null;

  /// Brings the cursor into sight, once it has its place.
  void _reveal() {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        final ready =
            mounted &&
            _vertical.hasClients &&
            _vertical.position.haveDimensions;
        final place = ready ? _placeOfCursor() : null;
        if (place == null) return;
        _show(_vertical, place.top, place.bottom, _plan.top);
        if (place.left >= 0) {
          _show(_horizontal, place.left, place.right, _plan.left);
        }
      })
      ..scheduleFrame();
  }

  /// In what scrolls; left of it when only the row matters.
  Rect? _placeOfCursor() {
    if (_writer.newStrand case final strand?) {
      final row = _rows.indexOf(strand.id);
      return row < 0
          ? null
          : Rect.fromLTRB(-1, _plan.rows[row], 0, _plan.rows[row + 1]);
    }
    final spot = _here;
    if (spot == null) return null;
    if (spot.isAdd) {
      return Rect.fromLTRB(-1, _plan.rows.last, 0, _plan.height);
    }
    final row = _rows.indexOf(spot.strand!);
    if (row < 0) return null;
    if (spot.isName) {
      return Rect.fromLTRB(-1, _plan.rows[row], 0, _plan.rows[row + 1]);
    }
    final column = _map.columnOf(spot.scene!);
    if (column >= _plan.columns) return null;
    final cell = _plan.cellRect(row, column);
    var y = cell.top + GridMetrics.top;
    for (final item in _itemsIn(spot.strand!, spot.scene!)) {
      if (item.id == spot.beat) {
        return Rect.fromLTRB(
          cell.left,
          y - GridMetrics.top,
          cell.right,
          y + item.height + GridMetrics.gap,
        );
      }
      y += item.height + GridMetrics.gap;
    }
    return Rect.fromLTRB(
      cell.left,
      cell.top,
      cell.right,
      math.min(cell.bottom, cell.top + 72),
    );
  }

  void _show(
    ScrollController controller,
    double from,
    double to,
    double stays,
  ) {
    final position = controller.position, now = position.pixels;
    final room = position.viewportDimension - stays;
    final wanted = from < now || to - from > room
        ? from
        : to > now + room
        ? to - room
        : now;
    final target = wanted.clamp(0.0, position.maxScrollExtent);
    if ((target - now).abs() < .5) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      position.jumpTo(target);
    } else {
      position.animateTo(
        target,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
      );
    }
  }

  // ---------------------------------------------------------------- Keys

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final now = _writer.now;
    if (now != null && now.focus.hasFocus) return _writingKey(now, event);
    if (!_keys.hasPrimaryFocus) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance, key = event.logicalKey;
    final command = keys.isControlPressed || keys.isMetaPressed;
    final alt = keys.isAltPressed;
    final (dx, dy) = switch (key) {
      LogicalKeyboardKey.arrowLeft => (-1, 0),
      LogicalKeyboardKey.arrowRight => (1, 0),
      LogicalKeyboardKey.arrowUp => (0, -1),
      LogicalKeyboardKey.arrowDown => (0, 1),
      _ => (0, 0),
    };
    if (dx != 0 || dy != 0) {
      if (command) return KeyEventResult.ignored;
      alt ? _push(dx, dy) : _move(dx, dy);
      return KeyEventResult.handled;
    }
    final here = _here;
    switch (key) {
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter
          when command:
        if (here?.beat case final beat?) _actions.tell(beat);
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
      case LogicalKeyboardKey.f2:
        _write();
      case LogicalKeyboardKey.delete || LogicalKeyboardKey.backspace
          when !command && !alt:
        _delete(here);
      case LogicalKeyboardKey.space when !command && !alt:
        if (here == null) break;
        if (widget.opened == (here.beat ?? here.strand)) {
          _close();
        } else {
          _open(here);
        }
      case LogicalKeyboardKey.home when !command:
        if (here?.strand case final strand?) _set(GridSpot.name(strand));
      case LogicalKeyboardKey.end when !command:
        if (here?.strand case final strand?) {
          _set(_spotIn(strand, _map.columns.length - 1, 0));
        }
      case LogicalKeyboardKey.escape:
        if (widget.opened == null) return KeyEventResult.ignored;
        _close();
      default:
        final letter = event.character ?? '';
        if (letter.trim().isEmpty ||
            letter.codeUnitAt(0) < 32 ||
            letter.codeUnitAt(0) == 127 ||
            keys.isMetaPressed ||
            // AltGr is both of them, and types what is printed on the key.
            keys.isControlPressed && !alt) {
          return KeyEventResult.ignored;
        }
        _type(letter);
    }
    return KeyEventResult.handled;
  }

  KeyEventResult _writingKey(Writing now, KeyEvent event) {
    final empty = now.isNew && now.text.isEmpty;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        if (event is KeyDownEvent) _next();
      case LogicalKeyboardKey.escape:
        _finish();
      case LogicalKeyboardKey.tab:
        _finish();
        _move(HardwareKeyboard.instance.isShiftPressed ? -1 : 1, 0);
      case LogicalKeyboardKey.backspace
          when empty && now.kind == CardKind.beat && event is KeyDownEvent:
        // Back into the step above.
        _finish();
        if (_here?.beat != null) _write();
      case LogicalKeyboardKey.arrowUp when empty:
        _finish();
        if (now.after == null) _move(0, -1);
      case LogicalKeyboardKey.arrowDown when empty:
        _finish();
        _move(0, 1);
      case LogicalKeyboardKey.arrowLeft when empty:
        _finish();
        _move(-1, 0);
      case LogicalKeyboardKey.arrowRight when empty:
        _finish();
        _move(1, 0);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// The step nearest to [index] in a cell, or the empty cell.
  GridSpot _spotIn(String strand, int column, int index) {
    final scene = _map.columns[column], cell = _map.cell(strand, scene);
    return GridSpot.cell(
      strand,
      scene,
      cell.isEmpty ? null : cell[index.clamp(0, cell.length - 1)].id,
    );
  }

  void _move(int dx, int dy) {
    final map = _map, rows = map.rows, here = _here;
    if (here == null) return _set(_first);
    if (here.isAdd) {
      if (dy < 0 && rows.isNotEmpty) _set(GridSpot.name(rows.last));
      return;
    }
    final row = rows.indexOf(here.strand!);
    if (here.isName) {
      if (dx > 0) return _set(_spotIn(here.strand!, 0, 0));
      if (dy > 0 && row == rows.length - 1) return _set(const GridSpot.add());
      final to = row + dy;
      if (dy != 0 && to >= 0) _set(GridSpot.name(rows[to]));
      return;
    }
    final column = map.columnOf(here.scene!);
    final cell = map.cell(here.strand!, here.scene!);
    final index = cell.indexWhere((beat) => beat.id == here.beat);
    if (dx != 0) {
      final to = column + dx;
      if (to < 0) return _set(GridSpot.name(here.strand!));
      if (to < map.columns.length) {
        _set(_spotIn(here.strand!, to, math.max(index, 0)));
      }
      return;
    }
    final next = index + dy;
    if (index >= 0 && next >= 0 && next < cell.length) {
      return _set(GridSpot.cell(here.strand!, here.scene!, cell[next].id));
    }
    final to = row + dy;
    if (to >= 0 && to < rows.length) {
      _set(_spotIn(rows[to], column, dy > 0 ? 0 : 1 << 30));
    }
  }

  /// Moves what is chosen: a step within its cell, then to the strand above
  /// or below; sideways to the next scene. A strand among the others.
  void _push(int dx, int dy) {
    final map = _map, here = _here;
    if (here == null) return;
    if (here.isName) {
      final strands = map.book.strands;
      final to = strands.indexWhere((s) => s.id == here.strand) + dy;
      if (dy != 0 && _desk.editor.placeStrand(here.strand!, to)) {
        _reveal();
        announce(context, 'Strang ${to + 1} von ${strands.length}');
      }
      return;
    }
    final beat = here.beat, place = beat == null ? null : map.placeOf(beat);
    if (beat == null || place == null) return;
    final cell = map.cell(place.strand, place.scene);
    var (:strand, :scene, :index) = place;
    index += dy;
    if (dx != 0) {
      final to = map.columnOf(scene) + dx;
      if (to < 0 || to >= map.columns.length) return;
      scene = map.columns[to];
      index = map.cell(strand, scene).length;
    } else if (index < 0 || index >= cell.length) {
      final to = map.rows.indexOf(strand) + dy;
      if (to < 0 || to >= map.rows.length) return;
      strand = map.rows[to];
      index = dy > 0 ? 0 : map.cell(strand, scene).length;
    }
    _place(beat, strand, scene, index);
  }

  void _place(String beat, String strand, String scene, int index) {
    final before = _map.placeOf(beat);
    if (!_desk.editor.placeStep(
      beat,
      strand: strand,
      scene: scene,
      index: index,
    )) {
      return;
    }
    _set(GridSpot.cell(strand, scene, beat));
    final map = _map;
    announce(context, switch (map.placeOf(beat)) {
      final now? when now.scene != before?.scene =>
        now.scene.isEmpty
            ? 'Noch ohne Szene'
            : 'In ${shortScene(map.book.scene(now.scene)!)}',
      final now? when now.strand != before?.strand => strandName(
        map,
        now.strand,
      ),
      final now? =>
        'An Stelle ${now.index + 1} von '
            '${map.cell(now.strand, now.scene).length}',
      _ => '',
    });
  }

  // ------------------------------------------------------------- Writing

  /// Writes on what is chosen, or begins something where nothing is.
  void _write() {
    final here = _here;
    if (here == null || here.isAdd) return _addStrand();
    if (here.isName) {
      if (_desk.editor.card(here.strand!) case final card?) _writer.edit(card);
    } else if (here.beat case final beat?) {
      if (_desk.editor.card(beat) case final card?) _writer.edit(card);
    } else {
      _addStep(here.strand!, here.scene!);
    }
  }

  /// A letter begins something new right below what is chosen.
  void _type(String letter) {
    // The field of the one just begun has not got the keys yet.
    if (_writer.now case final now?) {
      return _writer.change(now, '${now.text}$letter');
    }
    final here = _here;
    if (here == null || here.isAdd) return _addStrand(letter);
    _addStep(here.strand!, here.scene ?? '', after: here.beat, text: letter);
  }

  void _addStrand([String text = '']) {
    _writer.strand(text: text);
    _reveal();
  }

  void _addStep(
    String strand,
    String scene, {
    String? after,
    String text = '',
  }) {
    final now = _writer.step(
      strand: strand,
      scene: scene,
      after: after,
      text: text,
    );
    _set(GridSpot.cell(strand, scene, now.id), follow: false);
  }

  /// Enter: on to the next step, from the name of a strand to its first. On
  /// an empty one the list is finished instead.
  void _next([Writing? of]) {
    final now = _writer.enteredIn(of);
    if (now == null) return;
    if (now.isBlank) return _finish();
    if (now.kind == CardKind.beat) {
      final place = now.isNew ? null : _map.placeOf(now.id);
      return _addStep(
        place?.strand ?? now.strand,
        place?.scene ?? now.scene,
        after: now.id,
      );
    }
    _finish();
    if (_map.stepsOf(now.id).isEmpty) _addStep(now.id, '');
  }

  /// Back to the keys of the grid, with what was written chosen.
  void _finish() {
    final now = _writer.now;
    if (now == null) return;
    final id = _writer.end();
    _keys.requestFocus();
    _set(switch (now.kind) {
      CardKind.strand when id != null => GridSpot.name(id),
      CardKind.strand => const GridSpot.add(),
      _ => _placeAfter(now, id),
    });
  }

  GridSpot? _placeAfter(Writing now, String? id) {
    if (_map.placeOf(id ?? '') case final place?) {
      return GridSpot.cell(place.strand, place.scene, id);
    }
    // One that was only begun leaves the cursor above it.
    return now.after != null
        ? GridSpot.cell(now.strand, now.scene, now.after)
        : now.isNew
        ? GridSpot.cell(now.strand, now.scene)
        : _here;
  }

  void _delete(GridSpot? here) {
    if (here == null || here.isAdd) return;
    final map = _map;
    if (here.isName) {
      final strand = here.strand!, row = map.rows.indexOf(strand);
      if (strand.isEmpty) return;
      _actions.deleteStrand(strand);
      final rows = _map.rows;
      return _set(
        rows.isEmpty
            ? const GridSpot.add()
            : GridSpot.name(rows[row.clamp(0, rows.length - 1)]),
      );
    }
    final beat = here.beat;
    if (beat == null) return;
    final index = map.placeOf(beat)!.index;
    _actions.deleteStep(beat);
    if (!_map.rows.contains(here.strand)) return _set(null);
    _set(_spotIn(here.strand!, _map.columnOf(here.scene!), index));
  }

  // ------------------------------------------------------------ Pointers

  void _tapStep(String id) {
    final here = _here;
    final again = here?.beat == id && widget.opened == id;
    _keys.requestFocus();
    final place = _map.placeOf(id);
    if (place == null) return;
    _set(GridSpot.cell(place.strand, place.scene, id), follow: false);
    again ? _write() : _desk.beat.value = id;
  }

  void _tapName(String strand) {
    if (strand.isEmpty) {
      _keys.requestFocus();
      return _set(GridSpot.name(strand));
    }
    final again = (_here?.isName ?? false) && widget.opened == strand;
    _keys.requestFocus();
    _set(GridSpot.name(strand), follow: false);
    again ? _write() : _desk.strand.value = strand;
  }

  void _tapCell(String strand, String scene) => _addStep(strand, scene);

  // ------------------------------------------------------------ Carrying

  void _carry(Carried carried) {
    if (_writer.now != null) _finish();
    setState(() => _carried = carried);
  }

  /// Looks what is below the pointer, and scrolls at the edges.
  void _aim() {
    final box = _view.currentContext?.findRenderObject() as RenderBox?;
    final carried = _carried, pointer = _pointer;
    if (box == null || carried == null || pointer == null) return;
    final at = box.globalToLocal(pointer), plan = _plan;
    final drop = switch (carried) {
      CarriedStep(:final id) => _dropOfStep(id, at),
      CarriedStrand(:final id) => _dropOfStrand(id, at),
    };
    if (drop != _drop) setState(() => _drop = drop);

    const edge = 48.0;
    double pull(double at, double from, double to) => at < from + edge
        ? -(from + edge - math.max(at, from)) / edge
        : at > to - edge
        ? (math.min(at, to) - to + edge) / edge
        : 0;
    _pull = !(Offset.zero & box.size).contains(at)
        ? Offset.zero
        : Offset(
            // Over the names and headings something else is meant.
            carried is CarriedStrand || at.dx < plan.left
                ? 0
                : pull(at.dx, plan.left, box.size.width),
            at.dy < plan.top ? 0 : pull(at.dy, plan.top, box.size.height),
          );
    if (_pull == Offset.zero) {
      _ticker?.stop();
    } else if (!(_ticker ??= createTicker(_scrollOn)).isActive) {
      _tick = Duration.zero;
      _ticker!.start();
    }
  }

  void _scrollOn(Duration now) {
    final seconds = (now - _tick).inMicroseconds / 1e6;
    _tick = now;
    const speed = 900.0;
    for (final (controller, pull) in [
      (_horizontal, _pull.dx),
      (_vertical, _pull.dy),
    ]) {
      final position = controller.position;
      final to = (position.pixels + pull * speed * seconds).clamp(
        0.0,
        position.maxScrollExtent,
      );
      if (to != position.pixels) position.jumpTo(to);
    }
  }

  Offset _scrolledBy(Offset at) => Offset(
    at.dx - _plan.left + _horizontal.offset,
    at.dy - _plan.top + _vertical.offset,
  );

  _Drop? _dropOfStep(String id, Offset at) {
    final place = _scrolledBy(at), plan = _plan;
    if (at.dy < plan.top) {
      if (at.dx < plan.left || place.dx >= plan.width) return null;
      return (row: null, column: plan.at(place).column, index: 0, mark: 0);
    }
    if (place.dy >= plan.rows.last) return null;
    final row = plan.at(place).row;
    if (at.dx < plan.left) {
      return (row: row, column: null, index: 0, mark: 0);
    }
    if (place.dx >= plan.width) return null;
    final column = plan.at(place).column;
    var y = plan.rows[row] + GridMetrics.top, index = 0, mark = 0;
    for (final item in _itemsIn(_rows[row], widget.map.columns[column])) {
      if (place.dy < y + item.height / 2) break;
      y += item.height + GridMetrics.gap;
      mark++;
      if (item.id != id) index++;
    }
    return (row: row, column: column, index: index, mark: mark);
  }

  _Drop? _dropOfStrand(String id, Offset at) {
    if (at.dy < _plan.top) return null;
    final y = _scrolledBy(at).dy, strands = widget.map.book.strands;
    var index = 0, mark = 0;
    for (final (i, strand) in strands.indexed) {
      if (y < (_plan.rows[i] + _plan.rows[i + 1]) / 2) break;
      mark++;
      if (strand.id != id) index++;
    }
    return (row: null, column: null, index: index, mark: mark);
  }

  void _putDown() {
    final carried = _carried, drop = _drop;
    _stopCarrying();
    if (carried == null || drop == null) return;
    _keys.requestFocus();
    switch (carried) {
      case CarriedStrand(:final id):
        _desk.editor.placeStrand(id, drop.index);
        _set(GridSpot.name(id));
      case CarriedStep(:final id):
        final map = _map, now = map.placeOf(id);
        if (now == null) return;
        final strand = drop.row == null ? now.strand : _rows[drop.row!];
        final scene = drop.column == null
            ? now.scene
            : map.columns[drop.column!];
        final whole = drop.row == null || drop.column == null;
        if (whole && strand == now.strand && scene == now.scene) {
          return _set(GridSpot.cell(now.strand, now.scene, id));
        }
        _place(
          id,
          strand,
          scene,
          whole ? map.cell(strand, scene).length : drop.index,
        );
        _set(GridSpot.cell(strand, scene, id));
    }
  }

  void _stopCarrying() {
    _ticker?.stop();
    _pointer = null;
    _pull = Offset.zero;
    if (mounted && (_carried != null || _drop != null)) {
      setState(() => _carried = _drop = null);
    }
  }

  // --------------------------------------------------------------- Build

  List<_Item> _itemsIn(String strand, String scene) =>
      _items[(strand, scene)] ?? const [];

  _Item _item(String id, StoryCard? card, String text) =>
      _Item(id, card, text, _metrics.cardHeight(text, hasFoot: _hasFoot(card)));

  /// Something stands below the text of the card.
  static bool _hasFoot(StoryCard? card) =>
      card != null &&
      (beatSteps.containsKey(card['step']) ||
          card.text.trim().isNotEmpty && card.title.trim().isNotEmpty);

  void _lookAt(StrandMap map) {
    final metrics = _metrics;
    _rows = [
      for (final strand in map.rows)
        if (strand.isNotEmpty) strand,
      if (_writer.newStrand case final now? when !map.rows.contains(now.id))
        now.id,
      if (map.rows.lastOrNull == '') '',
    ];
    _items = {
      for (final strand in map.rows)
        for (final scene in map.columns)
          if (_writer.itemsIn(map, strand, scene) case final items
              when items.isNotEmpty)
            (strand, scene): [
              for (final (:id, :card, :text) in items) _item(id, card, text),
            ],
    };
    final heights = <double>[];
    for (final strand in _rows) {
      final card = map.book.card(strand), now = _writer.now;
      final name = now != null && now.id == strand
          ? now.text
          : strandName(map, strand);
      var height = metrics.headHeight(name, card?['question'].trim() ?? '');
      for (final scene in map.columns) {
        final items = _itemsIn(strand, scene);
        if (items.isEmpty) continue;
        height = math.max(
          height,
          GridMetrics.cellHeight(items.map((item) => item.height)),
        );
      }
      heights.add(height);
    }
    final acts = _actsOf(map);
    _plan = GridPlan(
      left: metrics.names,
      act: acts.isEmpty ? 0 : metrics.act,
      head:
          metrics.head +
          (acts.isEmpty ? GridMetrics.headAir : GridMetrics.headAirBelowActs),
      column: metrics.column,
      columns: map.columns.length,
      rows: heights,
      acts: [for (final act in acts) (from: act.from, to: act.to)],
      foot: metrics.add,
    );
    _acts = [for (final act in acts) act.card];
  }

  List<StoryCard> _acts = const [];

  static List<({StoryCard card, int from, int to})> _actsOf(StrandMap map) {
    final acts = [
      for (final act in map.book.acts)
        if (map.columnOf(act.scene) case final column when column > 0)
          (card: act, from: column),
    ];
    return [
      for (final (i, act) in acts.indexed)
        (
          card: act.card,
          from: act.from,
          to: i + 1 < acts.length ? acts[i + 1].from : map.columns.length,
        ),
    ];
  }

  Widget? _child(BuildContext context, ChildVicinity place) {
    final ChildVicinity(xIndex: x, yIndex: y) = place;
    final map = widget.map;
    if (y == GridPlan.actLine) {
      if (x == 0) return _Corner(key: const ValueKey('corner'), grid: this);
      final act = _acts.elementAtOrNull(x - 1);
      return act == null
          ? null
          : _ActHead(key: ValueKey('act ${act.id}'), grid: this, act: act);
    }
    if (y == GridPlan.headLine) {
      final scene = map.columns.elementAtOrNull(x - 1);
      if (scene == null) return null;
      return _SceneHead(
        key: ValueKey('scene $scene'),
        grid: this,
        scene: map.book.scene(scene),
        count: scene.isEmpty
            ? map.book.beats
                  .where((b) => map.placeOf(b.id)!.scene.isEmpty)
                  .length
            : 0,
        target: _drop?.row == null && _drop?.column == x - 1,
        begins: _plan.acts.any((act) => act.from == x - 1),
      );
    }
    if (y == _plan.footRow) {
      return _AddStrand(
        key: const ValueKey('add strand'),
        grid: this,
        chosen: _focused && (_here?.isAdd ?? false),
      );
    }
    final strand = _rows.elementAtOrNull(y - GridPlan.firstRow);
    if (strand == null) return null;
    final row = y - GridPlan.firstRow;
    final card = map.book.card(strand), here = _here;
    final carried = _carried, drop = _drop;
    // The line where a strand that is carried would go.
    final line = carried is CarriedStrand && drop != null
        ? drop.mark == row
              ? -1
              : drop.mark == row + 1 && row + 1 == map.book.strands.length
              ? 1
              : 0
        : 0;
    if (x == 0) {
      final look = _CellLook(
        items: const [],
        strand: card,
        facts: strandFacts(map, strand),
        thread: _Thread.none,
        chosen: here != null && here.isName && here.strand == strand
            ? strand
            : null,
        focused: _focused,
        writing: _writer.isWriting(strand) ? _writer.now : null,
        text: _writer.isWriting(strand) ? _writer.now!.text : '',
        opened: widget.opened == strand,
        carried: carried is CarriedStrand && carried.id == strand
            ? strand
            : null,
        mark: drop != null && drop.row == row && drop.column == null ? 0 : null,
        line: line,
        begins: false,
      );
      return _keep(place, look, () {
        return _StrandName(
          key: ValueKey('name $strand'),
          grid: this,
          id: strand,
          look: look,
        );
      });
    }
    final scene = map.columns.elementAtOrNull(x - 1);
    if (scene == null) return null;
    final items = _itemsIn(strand, scene);
    final inHere = here != null && here.strand == strand && here.scene == scene;
    final writing = _writer.now;
    final writes =
        writing != null && items.any((item) => item.id == writing.id);
    final look = _CellLook(
      items: items,
      strand: card,
      facts: '',
      thread: _threadIn(map, strand, x - 1),
      chosen: inHere ? here.beat ?? '' : null,
      focused: inHere && _focused,
      writing: writes ? writing : null,
      text: writes ? writing.text : '',
      opened: items.any((item) => item.id == widget.opened),
      carried: carried is CarriedStep && items.any((i) => i.id == carried.id)
          ? carried.id
          : null,
      mark: drop != null && drop.row == row && drop.column == x - 1
          ? drop.mark
          : null,
      line: line,
      begins: _plan.acts.any((act) => act.from == x - 1),
    );
    return _keep(place, look, () {
      return _Cell(
        key: ValueKey('cell $strand/$scene'),
        grid: this,
        strandId: strand,
        scene: map.book.scene(scene),
        look: look,
      );
    });
  }

  Widget _keep(ChildVicinity place, _CellLook look, Widget Function() make) {
    final built = _built[place];
    if (built != null && built.look.sameAs(look)) return built.widget;
    final widget = make();
    _built[place] = (look: look, widget: widget);
    return widget;
  }

  static _Thread _threadIn(StrandMap map, String strand, int column) {
    final reach = strand.isEmpty ? null : map.reachOf(strand);
    if (reach == null || column < reach.first || column > reach.last) {
      return _Thread.none;
    }
    final first = column == reach.first, last = column == reach.last;
    if (last) {
      final open = map.breaksOff(strand);
      return first
          ? (open ? _Thread.onlyOpen : _Thread.only)
          : (open ? _Thread.open : _Thread.end);
    }
    if (first) return _Thread.begin;
    return map.cell(strand, map.columns[column]).isEmpty
        ? _Thread.rests
        : _Thread.through;
  }

  @override
  Widget build(BuildContext context) {
    final metrics = GridMetrics.of(context), map = widget.map;
    final theme = Theme.of(context);
    if (_theme != theme || _known != metrics) _built.clear();
    _theme = theme;
    _known = _metrics = metrics;
    _lookAt(map);
    if (_built.length > 2000) _built.clear();
    return Focus(
      focusNode: _keys,
      onKeyEvent: _key,
      child: DragTarget<Carried>(
        onWillAcceptWithDetails: (_) => true,
        onMove: (details) {
          _carried ??= details.data;
          _pointer = details.offset;
          _aim();
        },
        // Let go elsewhere, its card may be out of sight and cannot tell.
        onLeave: (_) => _stopCarrying(),
        onAcceptWithDetails: (details) {
          _pointer = details.offset;
          _aim();
          _putDown();
        },
        builder: (context, _, _) => Scrollbar(
          controller: _horizontal,
          scrollbarOrientation: ScrollbarOrientation.bottom,
          // With a mouse there is no other way to see that it goes on.
          thumbVisibility: hasKeyboard,
          notificationPredicate: (notification) =>
              notification.metrics.axis == Axis.horizontal,
          child: GridScroll(
            key: _view,
            plan: _plan,
            vertical: _vertical,
            horizontal: _horizontal,
            delegate: TwoDimensionalChildBuilderDelegate(
              builder: _child,
              maxXIndex: math.max(map.columns.length, _acts.length),
              maxYIndex: _plan.footRow,
            ),
          ),
        ),
      ),
    );
  }

  ThemeData? _theme;
  GridMetrics? _known;
}

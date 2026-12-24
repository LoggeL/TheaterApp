import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../domain/script_source.dart';
import '../kit/kit.dart';
import 'grid_marks.dart';
import 'strand_actions.dart';
import 'strand_carry.dart';
import 'strand_map.dart';
import 'strand_writer.dart';

part 'strand_rows.dart';

/// How the list looked when it was left.
class ListMemory {
  bool byScene = false;
  double y = 0;
}

/// The strands on a narrow screen: one below the other, each with its steps
/// as they are played; or the same steps scene by scene.
class StrandList extends StatefulWidget {
  const StrandList({
    super.key,
    required this.desk,
    required this.map,
    required this.mapNow,
    required this.writer,
    required this.memory,
  });
  final StoryDesk desk;
  final StrandMap map;
  final StrandMap Function() mapNow;
  final StrandWriter writer;
  final ListMemory memory;

  @override
  State<StrandList> createState() => _StrandListState();
}

/// How far the circle of a check mark stands inside its target: that much the
/// rows begin before the margin, so that all of it can be hit.
const _tickInset = 9.0;

/// What stands in the list, from top to bottom.
sealed class _Line {
  const _Line(this.strand, this.scene);
  final String strand, scene;
}

/// The name of a strand, or a scene.
class _HeadLine extends _Line {
  const _HeadLine(super.strand, super.scene);
}

/// Where the steps below it are told.
class _SceneLine extends _Line {
  const _SceneLine(super.strand, super.scene);
}

class _StepLine extends _Line {
  const _StepLine(
    super.strand,
    super.scene, {
    required this.item,
    required this.index,
    required this.first,
    required this.last,
  });
  final StepItem item;

  /// Its place among the steps of its strand in this scene.
  final int index;

  /// Of its strand.
  final bool first, last;
}

/// Adds a step at the end.
class _AddLine extends _Line {
  const _AddLine(super.strand, super.scene);
}

class _StrandListState extends State<StrandList> {
  late ScrollController _scroll = _scrollFrom(widget.memory.y);
  EdgeDraggingAutoScroller? _edge;
  String? _carried;

  StoryDesk get _desk => widget.desk;
  StrandWriter get _writer => widget.writer;
  StrandMap get _map => widget.mapNow();
  StrandActions get _actions => StrandActions(context, _desk);
  bool get _byScene => widget.memory.byScene;

  @override
  void initState() {
    super.initState();
    _writer.addListener(_changed);
    if (_writer.now != null) _bringUp();
  }

  @override
  void didUpdateWidget(StrandList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.writer == widget.writer) return;
    oldWidget.writer.removeListener(_changed);
    _writer.addListener(_changed);
  }

  @override
  void dispose() {
    _writer.removeListener(_changed);
    _edge?.stopAutoScroll();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  ScrollController _scrollFrom(double y) {
    final scroll = ScrollController(
      initialScrollOffset: y,
      keepScrollOffset: false,
    );
    return scroll..addListener(() => widget.memory.y = scroll.offset);
  }

  /// The other way to look at it is another list, read from the top.
  void _show({required bool byScene}) {
    if (byScene == _byScene) return;
    final old = _scroll;
    setState(() {
      widget.memory
        ..byScene = byScene
        ..y = 0;
      _scroll = _scrollFrom(0);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  // ------------------------------------------------------------- Writing

  /// Scrolls to the field that is being written in. A new strand is the last
  /// one, and far below nothing is built yet.
  void _bringUp([int tries = 8]) {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        final now = _writer.now;
        if (!mounted || now == null) return;
        if (now.field.currentContext case final field?) {
          Scrollable.ensureVisible(
            field,
            alignment: .35,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 160),
          );
        } else if (tries > 0 && now.kind == CardKind.strand) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
          _bringUp(tries - 1);
        }
      })
      ..scheduleFrame();
  }

  void _addStrand() {
    _show(byScene: false);
    _writer.strand();
    _bringUp();
  }

  /// In a scene the step needs a strand: asked for when there are several.
  Future<void> _addIn(String scene) async {
    final strands = _map.book.strands;
    final strand = strands.length > 1
        ? await _actions.askStrand(title: 'Zu welchem Strang?')
        : strands.firstOrNull?.id ?? '';
    if (strand == null || !mounted) return;
    _writer.step(strand: strand, scene: scene);
  }

  void _next([Writing? of]) {
    final now = _writer.enteredIn(of);
    if (now == null) return;
    if (now.isBlank) return _finish();
    if (now.kind == CardKind.beat) {
      final place = now.isNew ? null : _map.placeOf(now.id);
      _writer.step(
        strand: place?.strand ?? now.strand,
        scene: place?.scene ?? now.scene,
        after: now.id,
      );
      return;
    }
    final id = _writer.end();
    if (id != null && _map.stepsOf(id).isEmpty) {
      _writer.step(strand: id, scene: '');
      _bringUp();
    }
  }

  void _finish() {
    _writer.end();
    FocusManager.instance.primaryFocus?.unfocus();
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    final now = _writer.now;
    if (event is KeyUpEvent || now == null || !now.focus.hasFocus) {
      return KeyEventResult.ignored;
    }
    switch (event.logicalKey) {
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        if (event is KeyDownEvent) _next();
      case LogicalKeyboardKey.escape:
        _finish();
      case LogicalKeyboardKey.backspace
          when now.isNew && now.text.isEmpty && event is KeyDownEvent:
        final before = _map.book.card(now.after ?? '');
        before == null ? _finish() : _writer.edit(before);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // -------------------------------------------------------------- Moving

  /// The scenes that stand below each other around a step of [strand].
  List<String> _groupsAround(StrandMap map, String strand) => _byScene
      ? map.columns
      : [
          for (final scene in map.columns.skip(1))
            if (map.cell(strand, scene).isNotEmpty) scene,
          '',
        ];

  bool _canShift(StrandMap map, StepPlace place, int by) {
    final at = place.index + by;
    if (at >= 0 && at < map.cell(place.strand, place.scene).length) return true;
    final groups = _groupsAround(map, place.strand);
    final to = groups.indexOf(place.scene) + by;
    return to >= 0 && to < groups.length;
  }

  /// One place up or down, at the end of a scene into the next one shown.
  void _shift(String id, int by) {
    final map = _map, place = map.placeOf(id);
    if (place == null || !_canShift(map, place, by)) return;
    final at = place.index + by;
    var scene = place.scene, index = at;
    if (at < 0 || at >= map.cell(place.strand, scene).length) {
      final groups = _groupsAround(map, place.strand);
      scene = groups[groups.indexOf(scene) + by];
      index = by > 0 ? 0 : map.cell(place.strand, scene).length;
    }
    _desk.editor.placeStep(
      id,
      strand: place.strand,
      scene: scene,
      index: index,
    );
    final now = _map.placeOf(id)!;
    announce(
      context,
      '${now.scene.isEmpty ? 'Noch ohne Szene' : shortScene(_map.book.scene(now.scene)!)}, '
      'Stelle ${now.index + 1}',
    );
  }

  /// Puts what was carried where it was let go.
  void _drop(Carried carried, _Line line, {required bool before}) {
    final map = _map, id = carried.id, now = map.placeOf(id);
    if (now == null) return;
    // Scene by scene a step stays with its strand.
    final strand = _byScene ? now.strand : line.strand;
    final scene = line is _HeadLine && !_byScene ? now.scene : line.scene;
    final others = [
      for (final beat in map.cell(strand, scene))
        if (beat.id != id) beat.id,
    ];
    final index = switch (line) {
      _StepLine(:final item) when line.strand == strand => () {
        final at = others.indexOf(item.id);
        return at < 0 ? now.index : at + (before ? 0 : 1);
      }(),
      // Of another strand in the same scene: before or behind all of its own.
      _StepLine() =>
        map.rows.indexOf(line.strand) < map.rows.indexOf(strand)
            ? 0
            : others.length,
      _HeadLine() => _byScene ? 0 : others.length,
      _SceneLine() => 0,
      _AddLine() => others.length,
    };
    _desk.editor.placeStep(id, strand: strand, scene: scene, index: index);
  }

  void _moved(Offset position) {
    final view = _scroll.hasClients
        ? _scroll.position.context.notificationContext
        : null;
    final scrollable = view == null ? null : Scrollable.maybeOf(view);
    if (scrollable == null) return;
    if (_edge?.scrollable != scrollable) {
      _edge = EdgeDraggingAutoScroller(scrollable, velocityScalar: 30);
    }
    _edge!.startAutoScrollIfNecessary(
      Rect.fromCenter(center: position, width: 1, height: 120),
    );
  }

  void _take(String id) => setState(() => _carried = id);

  void _letGo() {
    _edge?.stopAutoScroll();
    if (mounted) setState(() => _carried = null);
  }

  // --------------------------------------------------------------- Lines

  List<_Line> _linesOf(StrandMap map) {
    final lines = <_Line>[];
    if (_byScene) {
      for (final scene in map.columns) {
        final steps = [
          for (final strand in map.rows)
            for (final (i, item) in _writer.itemsIn(map, strand, scene).indexed)
              (strand: strand, index: i, item: item),
        ];
        if (scene.isEmpty && steps.isEmpty) continue;
        lines.add(_HeadLine('', scene));
        for (final (:strand, :index, :item) in steps) {
          lines.add(
            _StepLine(
              strand,
              scene,
              item: item,
              index: index,
              first: true,
              last: true,
            ),
          );
        }
      }
      return lines;
    }
    for (final strand in [
      ...map.rows.where((id) => id.isNotEmpty),
      if (_writer.newStrand case final now? when !map.rows.contains(now.id))
        now.id,
      if (map.rows.lastOrNull == '') '',
    ]) {
      lines.add(_HeadLine(strand, ''));
      final steps = [
        for (final scene in [...map.columns.skip(1), ''])
          for (final (i, item) in _writer.itemsIn(map, strand, scene).indexed)
            (scene: scene, index: i, item: item),
      ];
      final placed = steps.any((step) => step.scene.isNotEmpty);
      for (final (i, (:scene, :index, :item)) in steps.indexed) {
        if (index == 0 && placed) lines.add(_SceneLine(strand, scene));
        lines.add(
          _StepLine(
            strand,
            scene,
            item: item,
            index: index,
            first: i == 0,
            last: i == steps.length - 1,
          ),
        );
      }
      lines.add(_AddLine(strand, ''));
    }
    return lines;
  }

  @override
  Widget build(BuildContext context) {
    final map = widget.map, lines = _linesOf(map);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _key,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              StageSpace.l,
              0,
              StageSpace.s,
              StageSpace.xs,
            ),
            child: Row(
              children: [
                Expanded(
                  child: FilterChips<bool>(
                    options: const [
                      FilterOption(false, 'Nach Strängen'),
                      FilterOption(true, 'Nach Szenen'),
                    ],
                    selected: _byScene,
                    onSelected: (byScene) => _show(byScene: byScene),
                  ),
                ),
                const SizedBox(width: StageSpace.xs),
                IconButton(
                  tooltip: 'Neuer Strang',
                  constraints: const BoxConstraints(
                    minWidth: 44,
                    minHeight: 44,
                  ),
                  onPressed: _addStrand,
                  icon: Icon(
                    Icons.add_rounded,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              key: ValueKey(_byScene),
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(
                StageSpace.l - _tickInset,
                0,
                StageSpace.xs,
                StageSpace.xxl * 2,
              ),
              itemCount: lines.length,
              itemBuilder: (context, i) => _row(context, map, lines[i]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, StrandMap map, _Line line) {
    final color = map.book.card(line.strand)?.color ?? '';
    final key = ValueKey(switch (line) {
      _HeadLine() => 'head ${line.strand}/${line.scene}',
      _SceneLine() => 'scene ${line.strand}/${line.scene}',
      _StepLine(:final item) => 'step ${item.id}',
      _AddLine() => 'add ${line.strand}',
    });
    return _Target(
      key: key,
      list: this,
      line: line,
      child: switch (line) {
        _HeadLine(:final scene) when _byScene => _SceneTitle(
          scene: map.book.scene(scene),
          onOpen: () => _desk.openScene(scene),
          onAdd: () => _addIn(scene),
        ),
        _HeadLine() => _StrandTitle(list: this, map: map, strand: line.strand),
        _SceneLine(:final scene) => _SceneMark(
          scene: map.book.scene(scene),
          color: color,
          first:
              scene ==
              map.columns
                  .skip(1)
                  .firstWhere(
                    (scene) => map.cell(line.strand, scene).isNotEmpty,
                    orElse: () => '',
                  ),
        ),
        final _StepLine step => _StepRow(
          list: this,
          map: map,
          line: step,
          color: color,
          strand: _byScene ? strandName(map, line.strand) : null,
        ),
        _AddLine() => Padding(
          padding: const EdgeInsets.only(left: _tickInset + 28),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: _writer.newStrand?.id == line.strand
                ? const SizedBox(height: 44)
                : AddChip(
                    'Schritt',
                    said: 'Neuer Schritt: ${strandName(map, line.strand)}',
                    onTap: () => _writer.step(strand: line.strand, scene: ''),
                  ),
          ),
        ),
      },
    );
  }
}

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../desk/writing_desk.dart';

/// Finds and moves the rows of a [ManuscriptList].
class ManuscriptListController {
  _ManuscriptListState? _state;
  final scroll = ScrollController(keepScrollOffset: false);

  /// The rows built right now, with their boxes.
  final _boxes = <PageRow, RenderBox Function()>{};

  RenderBox? get _view => _state?.context.findRenderObject() as RenderBox?;

  double get height => _view?.size.height ?? 0;

  Offset toView(Offset global) => _view?.globalToLocal(global) ?? global;

  /// Whether it could.
  bool scrollBy(double pixels) {
    if (!scroll.hasClients) return false;
    final position = scroll.position;
    final to = (position.pixels + pixels).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (to == position.pixels) return false;
    scroll.jumpTo(to);
    return true;
  }

  /// Scrolls by [pixels] together with a change of the rows that is about to
  /// make up for it; how far one can scroll is known only after that.
  void shift(double pixels) {
    if (scroll.hasClients) scroll.jumpTo(scroll.position.pixels + pixels);
  }

  /// Whether [row] stands above the row the two lists meet at.
  bool growsUp(PageRow row) => _state?._isAbove(row) ?? false;

  /// Lets [row] grow downwards from now on, without moving it.
  void hold(PageRow row) {
    if (!growsUp(row)) return;
    if (span(row) case (:final top, :final bottom)?
        when bottom > 0 && top < height) {
      _state!._show(row, top);
    }
  }

  /// From now on what is above [row] takes its room upwards, and [row] stays
  /// where it is.
  void pin(PageRow row) {
    if (span(row) case (:final top, bottom: _)?) _state!._show(row, top);
  }

  /// Whether [row] is built, also just outside the view.
  bool isBuilt(PageRow row) => _boxes.containsKey(row);

  /// Top and bottom of [row] within the view; null when it is not laid out.
  ({double top, double bottom})? span(PageRow row) {
    final view = _view, box = _boxes[row]?.call();
    if (view == null || box == null || !box.attached || !box.hasSize) {
      return null;
    }
    // A row kept alive outside the list has no place in it.
    if (!_laidOut(box)) return null;
    final top = box.localToGlobal(Offset.zero, ancestor: view).dy;
    return (top: top, bottom: top + box.size.height);
  }

  static bool _laidOut(RenderObject box) {
    for (RenderObject? o = box; o != null; o = o.parent) {
      final data = o.parentData;
      if (data is SliverMultiBoxAdaptorParentData) {
        return !data.keptAlive && data.layoutOffset != null;
      }
    }
    return true;
  }

  /// The rows in view from top to bottom.
  List<({PageRow row, double top, double bottom})> get visible {
    final view = height;
    final out = [
      for (final row in _boxes.keys)
        if (span(row) case (
          :final top,
          :final bottom,
        ) when bottom > 0 && top < view)
          (row: row, top: top, bottom: bottom),
    ];
    return out..sort((a, b) => a.top.compareTo(b.top));
  }

  /// The row at [y] of the view, or the nearest one.
  PageRow? at(double y) {
    PageRow? nearest;
    var least = double.infinity;
    for (final (:row, :top, :bottom) in visible) {
      if (y >= top && y < bottom) return row;
      final distance = y < top ? top - y : y - bottom;
      if (distance < least) {
        least = distance;
        nearest = row;
      }
    }
    return nearest;
  }

  /// Puts the top of [row] at [alignment] of the view, at once and from
  /// anywhere in the script.
  void jumpTo(PageRow row, {double alignment = 0}) {
    if (_state == null) return;
    _state!._show(row, alignment * height);
    if (_jumping) return;
    _jumping = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _jumping = false);
  }

  /// After a jump, until it is laid out: rows still say where they were.
  bool get jumping => _jumping;
  bool _jumping = false;

  void dispose() => scroll.dispose();
}

/// The rows of a script, built as they come into view. Two lists meet at one
/// row: what is above it grows upwards, so that lines added or changed there
/// never move what is being read, and any row can be put on the screen
/// without laying out those before it.
class ManuscriptList extends StatefulWidget {
  const ManuscriptList({
    super.key,
    required this.desk,
    required this.controller,
    required this.builder,
  });
  final WritingDesk desk;
  final ManuscriptListController controller;
  final Widget Function(PageRow row) builder;

  @override
  State<ManuscriptList> createState() => _ManuscriptListState();
}

class _ManuscriptListState extends State<ManuscriptList> {
  static const _meeting = ValueKey('manuscript-meeting');
  WritingDesk get _desk => widget.desk;
  late List<PageRow> _rows = _desk.rows;

  /// The row the two lists meet at.
  PageRow _anchor = const PageRow(RowKind.cover);

  /// Rows stay the same widget, so that adding one builds only that one.
  final _built = <PageRow, Widget>{};

  @override
  void initState() {
    super.initState();
    widget.controller._state = this;
    _desk.order.addListener(_reorder);
  }

  @override
  void didUpdateWidget(ManuscriptList oldWidget) {
    super.didUpdateWidget(oldWidget);
    assert(oldWidget.desk == widget.desk);
    oldWidget.controller._state = null;
    widget.controller._state = this;
  }

  @override
  void dispose() {
    _desk.order.removeListener(_reorder);
    if (widget.controller._state == this) widget.controller._state = null;
    super.dispose();
  }

  void _reorder() {
    final before = _rows;
    final above = _writingAbove(before.indexOf(_anchor), before.indexOf);
    setState(() {
      _rows = _desk.rows;
      _built.removeWhere((row, _) => _desk.indexOf(row) == null);
      _keepPlace(before);
    });
    _minded(above);
  }

  /// Lets what is read stay where it is: when rows changed between the
  /// anchor and the view, the first row in view that is left takes over.
  void _keepPlace(List<PageRow> before) {
    final first = widget.controller.visible
        .where((v) => _desk.indexOf(v.row) != null)
        .firstOrNull;
    final a2 = _desk.indexOf(_anchor);
    if (first == null) {
      if (a2 == null) _anchor = _rows.first;
      return;
    }
    final a = before.indexOf(_anchor), f = before.indexOf(first.row);
    if (a >= 0 && a2 != null && f - a == _desk.indexOf(first.row)! - a2) {
      var same = true;
      for (var i = math.min(a, f); i <= math.max(a, f) && same; i++) {
        same = before[i] == _rows[i + a2 - a];
      }
      if (same) return;
    }
    _anchor = first.row;
    _place(-first.top);
  }

  bool _isAbove(PageRow row) {
    final index = _desk.indexOf(row), anchor = _desk.indexOf(_anchor);
    return index != null && anchor != null && index < anchor;
  }

  void _place(double pixels) {
    final scroll = widget.controller.scroll;
    if (!scroll.hasClients) return;
    scroll.jumpTo(scroll.offset); // Ends a running scroll.
    scroll.position.correctPixels(pixels);
  }

  void _show(PageRow row, double y) {
    final above = _writingAbove(_desk.indexOf(_anchor) ?? 0, _desk.indexOf);
    if (_desk.indexOf(row) == null) return;
    setState(() {
      _anchor = row;
      _place(-y);
    });
    _minded(above);
  }

  /// Whether the line being written is in the upper list; null for none.
  bool? _writingAbove(int anchor, int? Function(PageRow row) indexOf) {
    final row = _desk.place?.row;
    final index = row == null ? null : indexOf(row);
    return index == null || index < 0 ? null : index < anchor;
  }

  /// The line being written changes to the other list and may not be built
  /// there: the field must not go down with it.
  void _minded(bool? above) {
    final now = _writingAbove(_desk.indexOf(_anchor) ?? 0, _desk.indexOf);
    if (above == null || now == null || above == now) return;
    if (_desk.place!.row == _anchor) return;
    _desk.adrift = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _rejoin());
  }

  /// The line is built again and takes the field back.
  void _rejoin() {
    final row = _desk.place?.row;
    if (mounted && row != null && widget.controller.isBuilt(row)) {
      _desk.adrift = false;
    }
  }

  Widget _row(PageRow row) => _built[row] ??= _Listed(
    key: ValueKey(row),
    row: row,
    list: this,
    child: RepaintBoundary(child: widget.builder(row)),
  );

  Widget _list(
    int count,
    PageRow Function(int index) at,
    int? Function(int index) place, {
    Key? key,
  }) => SliverList(
    key: key,
    delegate: SliverChildBuilderDelegate(
      (context, i) => _row(at(i)),
      childCount: count,
      addRepaintBoundaries: false,
      addSemanticIndexes: false,
      findChildIndexCallback: (key) {
        final index = _desk.indexOf((key as ValueKey<PageRow>).value);
        return index == null ? null : place(index);
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final rows = _rows, anchor = _desk.indexOf(_anchor) ?? 0;
    return CustomScrollView(
      controller: widget.controller.scroll,
      center: _meeting,
      scrollCacheExtent: const ScrollCacheExtent.viewport(.5),
      slivers: [
        _list(
          anchor,
          (i) => rows[anchor - 1 - i],
          (index) => index < anchor ? anchor - 1 - index : null,
        ),
        _list(
          rows.length - anchor,
          (i) => rows[anchor + i],
          (index) => index >= anchor ? index - anchor : null,
          key: _meeting,
        ),
      ],
    );
  }
}

/// A row that says where it is.
class _Listed extends StatefulWidget {
  const _Listed({
    super.key,
    required this.row,
    required this.list,
    required this.child,
  });
  final PageRow row;
  final _ManuscriptListState list;
  final Widget child;

  @override
  State<_Listed> createState() => _ListedState();
}

class _ListedState extends State<_Listed> {
  RenderBox _box() => context.findRenderObject()! as RenderBox;
  Map<PageRow, RenderBox Function()> get _boxes =>
      widget.list.widget.controller._boxes;

  @override
  void initState() {
    super.initState();
    _boxes[widget.row] = _box;
    final desk = widget.list._desk;
    if (desk.adrift && desk.place?.row == widget.row) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => widget.list._rejoin(),
      );
    }
  }

  /// Taken out of the list it has no place any more, though it is disposed of
  /// only when the frame is done: until then the handle may ask for it.
  @override
  void deactivate() {
    // It may have been built anew in the other list already.
    if (_boxes[widget.row] == _box) _boxes.remove(widget.row);
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    _boxes[widget.row] = _box;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

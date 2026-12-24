import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Where everything in the grid stands: the names at the left and two lines
/// of headings at the top stay, the cells scroll below them.
@immutable
class GridPlan {
  GridPlan({
    required this.left,
    required this.act,
    required this.head,
    required this.column,
    required this.columns,
    required List<double> rows,
    required this.acts,
    required this.foot,
  }) : rows = [
         for (var i = 0, y = 0.0; i <= rows.length; i++)
           i == 0 ? y : y += rows[i - 1],
       ];

  /// The width of the names, and the heights of the two headings; that of the
  /// acts is 0 without them.
  final double left, act, head;
  final double column;
  final int columns;

  /// Where each row begins, and where the last one ends.
  final List<double> rows;

  /// From which column up to which an act goes, the last not included.
  final List<({int from, int to})> acts;

  /// Below the last row, to add one.
  final double foot;

  double get top => act + head;
  double get width => columns * column;
  double get height => rows.last + foot;

  /// The kinds of children by their row; the rows themselves follow.
  static const actLine = 0, headLine = 1, firstRow = 2;
  int get footRow => firstRow + rows.length - 1;

  /// The cell at a place of what scrolls; the row is one too many below.
  ({int row, int column}) at(Offset place) => (
    row: rows.lastIndexWhere((y) => y <= place.dy).clamp(0, rows.length - 1),
    column: (place.dx / column).floor().clamp(0, columns - 1),
  );

  Rect cellRect(int row, int column) => Rect.fromLTRB(
    column * this.column,
    rows[row],
    (column + 1) * this.column,
    rows[row + 1],
  );

  bool sameAs(GridPlan other) =>
      left == other.left &&
      act == other.act &&
      head == other.head &&
      column == other.column &&
      columns == other.columns &&
      foot == other.foot &&
      _equal(rows, other.rows) &&
      _equal(acts, other.acts);

  static bool _equal(List<Object> a, List<Object> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Scrolls the grid both ways and builds only what is in sight.
class GridScroll extends TwoDimensionalScrollView {
  const GridScroll({
    super.key,
    required this.plan,
    required this._vertical,
    required this._horizontal,
    required super.delegate,
  }) : super(
         primary: false,
         diagonalDragBehavior: DiagonalDragBehavior.weightedEvent,
       );
  final GridPlan plan;
  final ScrollController _vertical, _horizontal;

  @override
  ScrollableDetails get verticalDetails =>
      ScrollableDetails.vertical(controller: _vertical);
  @override
  ScrollableDetails get horizontalDetails =>
      ScrollableDetails.horizontal(controller: _horizontal);

  @override
  Widget buildViewport(
    BuildContext context,
    ViewportOffset verticalOffset,
    ViewportOffset horizontalOffset,
  ) => _GridViewport(
    plan: plan,
    verticalOffset: verticalOffset,
    horizontalOffset: horizontalOffset,
    delegate: delegate,
  );
}

class _GridViewport extends TwoDimensionalViewport {
  const _GridViewport({
    required this.plan,
    required super.verticalOffset,
    required super.horizontalOffset,
    required super.delegate,
  }) : super(
         verticalAxisDirection: AxisDirection.down,
         horizontalAxisDirection: AxisDirection.right,
         mainAxis: Axis.vertical,
       );
  final GridPlan plan;

  @override
  RenderTwoDimensionalViewport createRenderObject(BuildContext context) =>
      RenderGridViewport(
        plan: plan,
        verticalOffset: verticalOffset,
        horizontalOffset: horizontalOffset,
        delegate: delegate,
        childManager: context as TwoDimensionalChildManager,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderGridViewport renderObject,
  ) => renderObject
    ..plan = plan
    ..verticalOffset = verticalOffset
    ..horizontalOffset = horizontalOffset
    ..delegate = delegate;
}

/// What stays in place lies above what moves; in the order it is painted.
enum _Part { cells, heads, names, corner }

class RenderGridViewport extends RenderTwoDimensionalViewport {
  RenderGridViewport({
    required this._plan,
    required super.verticalOffset,
    required super.horizontalOffset,
    required super.delegate,
    required super.childManager,
  }) : super(
         verticalAxisDirection: AxisDirection.down,
         horizontalAxisDirection: AxisDirection.right,
         mainAxis: Axis.vertical,
       );

  GridPlan _plan;
  set plan(GridPlan value) {
    if (value.sameAs(_plan)) return;
    _plan = value;
    markNeedsLayout();
  }

  /// Built beyond the edges, so that scrolling meets something finished.
  static const _beyond = 160.0;

  final _clips = {
    for (final part in _Part.values) part: LayerHandle<ClipRectLayer>(),
  };

  @override
  void dispose() {
    for (final clip in _clips.values) {
      clip.layer = null;
    }
    super.dispose();
  }

  @override
  void layoutChildSequence() {
    final plan = _plan, size = viewportDimension;
    // First, as it may bring the offsets back into what there is.
    verticalOffset.applyContentDimensions(
      0,
      math.max(0, plan.top + plan.height - size.height),
    );
    horizontalOffset.applyContentDimensions(
      0,
      math.max(0, plan.left + plan.width - size.width),
    );
    final dx = plan.left - horizontalOffset.pixels;
    final dy = plan.top - verticalOffset.pixels;

    void put(int x, int y, Rect place) {
      final child = buildOrObtainChildFor(ChildVicinity(xIndex: x, yIndex: y));
      if (child == null) return;
      child.layout(BoxConstraints.tight(place.size));
      parentDataOf(child).layoutOffset = place.topLeft;
    }

    put(0, GridPlan.actLine, Rect.fromLTWH(0, 0, plan.left, plan.top));
    if (plan.act > 0) {
      for (final (i, act) in plan.acts.indexed) {
        // Its title stays in sight as long as the act does.
        final from = math.max(dx + act.from * plan.column, plan.left);
        final to = dx + act.to * plan.column;
        if (to <= plan.left || from >= size.width) continue;
        put(i + 1, GridPlan.actLine, Rect.fromLTRB(from, 0, to, plan.act));
      }
    }
    final columns = [
      for (var i = 0; i < plan.columns; i++)
        if (dx + (i + 1) * plan.column > plan.left - _beyond &&
            dx + i * plan.column < size.width + _beyond)
          i,
    ];
    for (final i in columns) {
      put(
        i + 1,
        GridPlan.headLine,
        Rect.fromLTWH(dx + i * plan.column, plan.act, plan.column, plan.head),
      );
    }
    for (var row = 0; row < plan.rows.length - 1; row++) {
      final from = dy + plan.rows[row], to = dy + plan.rows[row + 1];
      if (to <= plan.top - _beyond) continue;
      if (from >= size.height + _beyond) break;
      put(0, GridPlan.firstRow + row, Rect.fromLTRB(0, from, plan.left, to));
      for (final i in columns) {
        put(
          i + 1,
          GridPlan.firstRow + row,
          plan.cellRect(row, i).translate(dx, dy),
        );
      }
    }
    if (dy + plan.rows.last < size.height + _beyond) {
      put(
        0,
        plan.footRow,
        Rect.fromLTWH(0, dy + plan.rows.last, plan.left, plan.foot),
      );
    }
  }

  static _Part _partOf(ChildVicinity place) =>
      switch ((place.xIndex == 0, place.yIndex < GridPlan.firstRow)) {
        (true, true) => _Part.corner,
        (true, false) => _Part.names,
        (false, true) => _Part.heads,
        (false, false) => _Part.cells,
      };

  Rect _rectOf(_Part part) {
    final Size(:width, :height) = size;
    final left = math.min(_plan.left, width), top = math.min(_plan.top, height);
    return switch (part) {
      _Part.corner => Rect.fromLTRB(0, 0, left, top),
      _Part.names => Rect.fromLTRB(0, top, left, height),
      _Part.heads => Rect.fromLTRB(left, 0, width, top),
      _Part.cells => Rect.fromLTRB(left, top, width, height),
    };
  }

  Iterable<RenderBox> _childrenIn(_Part part) sync* {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final data = parentDataOf(child);
      if (data.isVisible && _partOf(data.vicinity) == part) yield child;
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final part in _Part.values) {
      final clip = _clips[part]!;
      clip.layer = context.pushClipRect(
        needsCompositing,
        offset,
        _rectOf(part),
        (context, offset) {
          for (final child in _childrenIn(part)) {
            context.paintChild(
              child,
              offset + parentDataOf(child).paintOffset!,
            );
          }
        },
        oldLayer: clip.layer,
      );
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final part = _Part.values.firstWhere(
      (part) => _rectOf(part).contains(position),
      orElse: () => _Part.cells,
    );
    for (final child in _childrenIn(part)) {
      if (result.addWithPaintOffset(
        offset: parentDataOf(child).paintOffset,
        position: position,
        hitTest: (result, place) => child.hitTest(result, position: place),
      )) {
        return true;
      }
    }
    return false;
  }

  @override
  Rect? describeApproximatePaintClip(RenderObject child) {
    final data = child.parentData;
    return data is TwoDimensionalViewportParentData
        ? _rectOf(_partOf(data.vicinity))
        : null;
  }

  /// Not below what stays in place, and that is in sight anyway.
  @override
  RevealedOffset getOffsetToReveal(
    RenderObject target,
    double alignment, {
    Rect? rect,
    Axis? axis,
  }) {
    axis ??= mainAxis;
    final found = super.getOffsetToReveal(
      target,
      alignment,
      rect: rect,
      axis: axis,
    );
    var child = target;
    while (child.parent != this) {
      child = child.parent!;
    }
    final part = _partOf(parentDataOf(child as RenderBox).vicinity);
    final across = axis == Axis.horizontal;
    final stays = switch (part) {
      _Part.corner => true,
      _Part.names => across,
      _Part.heads => !across,
      _Part.cells => false,
    };
    final offset = stays
        ? (across ? horizontalOffset : verticalOffset).pixels
        : found.offset - (across ? _plan.left : _plan.top) * (1 - alignment);
    final moved = found.offset - offset;
    return RevealedOffset(
      offset: offset,
      rect: found.rect.shift(across ? Offset(moved, 0) : Offset(0, moved)),
    );
  }
}

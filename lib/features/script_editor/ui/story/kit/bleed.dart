import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Lets [child] reach beyond its place by [by] on every side: the ground of a
/// field stands out while its text keeps to the edge everything else is on.
class Bleed extends SingleChildRenderObjectWidget {
  const Bleed({super.key, required this.by, required Widget super.child});
  final EdgeInsets by;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderBleed(by);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderBleed).by = by;
}

class _RenderBleed extends RenderShiftedBox {
  _RenderBleed(this._by) : super(null);

  EdgeInsets _by;
  set by(EdgeInsets value) {
    if (value == _by) return;
    _by = value;
    markNeedsLayout();
  }

  BoxConstraints _inner(BoxConstraints outer) => BoxConstraints(
    minWidth: outer.minWidth + _by.horizontal,
    maxWidth: outer.maxWidth + _by.horizontal,
    minHeight: outer.minHeight + _by.vertical,
    maxHeight: outer.maxHeight + _by.vertical,
  );

  Size _outer(Size inner) => Size(
    math.max(0, inner.width - _by.horizontal),
    math.max(0, inner.height - _by.vertical),
  );

  @override
  double computeMinIntrinsicWidth(double height) => math.max(
    0,
    child!.getMinIntrinsicWidth(height + _by.vertical) - _by.horizontal,
  );

  @override
  double computeMaxIntrinsicWidth(double height) => math.max(
    0,
    child!.getMaxIntrinsicWidth(height + _by.vertical) - _by.horizontal,
  );

  @override
  double computeMinIntrinsicHeight(double width) => math.max(
    0,
    child!.getMinIntrinsicHeight(width + _by.horizontal) - _by.vertical,
  );

  @override
  double computeMaxIntrinsicHeight(double width) => math.max(
    0,
    child!.getMaxIntrinsicHeight(width + _by.horizontal) - _by.vertical,
  );

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(_outer(child!.getDryLayout(_inner(constraints))));

  @override
  void performLayout() {
    final child = this.child!
      ..layout(_inner(constraints), parentUsesSize: true);
    size = constraints.constrain(_outer(child.size));
    (child.parentData! as BoxParentData).offset = Offset(-_by.left, -_by.top);
  }
}

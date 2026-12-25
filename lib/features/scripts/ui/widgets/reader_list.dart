import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
// The package's own scroll view always keeps two extra screens in each
// direction and fades between two whole lists on a long jump. Its inner list
// does neither, but is not exported.
// ignore: implementation_imports
import 'package:scrollable_positioned_list/src/item_positions_notifier.dart';
// ignore: implementation_imports
import 'package:scrollable_positioned_list/src/positioned_list.dart';

/// Moves a [ReaderList] and knows which rows it shows.
class ReaderListController {
  final _notifier = ItemPositionsNotifier();
  _ReaderListState? _state;

  /// The rows built right now, including the ones just outside the view.
  Iterable<ItemPosition> get positions => _notifier.itemPositions.value;

  /// Reports [positions] after each frame that moved them.
  Listenable get moved => _notifier.itemPositions;

  bool get isAttached => _state != null;

  /// Puts the top of row [index] at [alignment] (0 top, 1 bottom) of the view.
  void jumpTo(int index, {double alignment = 0}) =>
      _state?._show(index, alignment);

  /// Like [jumpTo], but scrolls there. A row far away slides in from its
  /// direction instead of passing everything in between.
  Future<void> scrollTo(
    int index, {
    double alignment = 0,
    required Duration duration,
    required Curve curve,
  }) async => _state?._scrollTo(index, alignment, duration, curve);
}

/// A lazy vertical list of rows of any height that can begin at, jump to and
/// scroll to a row. It keeps half a screen of rows ready on either side.
class ReaderList extends StatefulWidget {
  const ReaderList({
    super.key,
    required this.controller,
    required this.itemCount,
    required this.itemBuilder,
    this.initialIndex = 0,
    this.initialAlignment = 0,
    this.padding,
    this.physics,
  });
  final ReaderListController controller;
  final int itemCount, initialIndex;
  final double initialAlignment;
  final IndexedWidgetBuilder itemBuilder;
  final EdgeInsets? padding;
  final ScrollPhysics? physics;

  @override
  State<ReaderList> createState() => _ReaderListState();
}

class _ReaderListState extends State<ReaderList> {
  /// Share of the view that is kept ready above and below it.
  static const _spare = .5;

  /// How far a row from far away slides, as a share of the view.
  static const _slide = .4;

  final _scroll = ScrollController(keepScrollOffset: false);
  late int _index = _inRange(widget.initialIndex);
  late double _alignment = widget.initialAlignment;

  int _inRange(int index) => index.clamp(0, math.max(0, widget.itemCount - 1));

  @override
  void initState() {
    super.initState();
    widget.controller._state = this;
  }

  @override
  void didUpdateWidget(ReaderList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller._state == this) oldWidget.controller._state = null;
    widget.controller._state = this;
    _index = _inRange(_index);
  }

  @override
  void deactivate() {
    if (widget.controller._state == this) widget.controller._state = null;
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    widget.controller._state = this;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Rebuilds the list around row [index], [offset] pixels past its place.
  void _show(int index, double alignment, {double offset = 0}) => setState(() {
    if (_scroll.hasClients) {
      _scroll.jumpTo(_scroll.offset); // Ends a running scroll.
      _scroll.position.correctPixels(offset);
    }
    _index = _inRange(index);
    _alignment = alignment;
  });

  Future<void> _scrollTo(
    int index,
    double alignment,
    Duration duration,
    Curve curve,
  ) async {
    if (!_scroll.hasClients) return _show(index, alignment);
    final view = _scroll.position.viewportDimension;
    var target = 0.0;
    final near = widget.controller.positions
        .where((position) => position.index == index)
        .firstOrNull;
    if (near != null) {
      target = _scroll.offset + (near.itemLeadingEdge - alignment) * view;
    } else {
      final first = widget.controller.positions.fold(
        widget.itemCount,
        (first, position) => math.min(first, position.index),
      );
      _show(index, alignment, offset: (index < first ? 1 : -1) * _slide * view);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || !_scroll.hasClients) return;
    }
    final position = _scroll.position;
    await _scroll.animateTo(
      target.clamp(position.minScrollExtent, position.maxScrollExtent),
      duration: duration,
      curve: curve,
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => PositionedList(
      itemCount: widget.itemCount,
      itemBuilder: widget.itemBuilder,
      positionedIndex: _index,
      alignment: _alignment,
      controller: _scroll,
      itemPositionsNotifier: widget.controller._notifier,
      cacheExtent: constraints.maxHeight * _spare,
      padding: widget.padding,
      physics: widget.physics,
      addAutomaticKeepAlives: false,
    ),
  );
}

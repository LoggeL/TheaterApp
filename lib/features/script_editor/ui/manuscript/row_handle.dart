import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../../domain/script_source.dart';
import '../actions/line_actions.dart';
import '../desk/writing_desk.dart';
import '../free/free_scene_head.dart';
import '../line_look.dart';
import 'manuscript_list.dart';
import 'row_pointer.dart';

/// Where dragged lines would go: below the row [above], at [y] of the view.
typedef _Drop = ({PageRow above, double y});

/// The one handle of the page. It stands beside the row under the pointer:
/// a press opens what can be done with it, dragging moves the line or all
/// chosen ones.
class RowHandle extends StatefulWidget {
  const RowHandle({
    super.key,
    required this.desk,
    required this.list,
    required this.hovered,
  });
  final WritingDesk desk;
  final ManuscriptListController list;
  final ValueNotifier<PageRow?> hovered;

  @override
  State<RowHandle> createState() => _RowHandleState();
}

class _RowHandleState extends State<RowHandle> {
  final _menu = MenuController();
  late final _edge = EdgeScroll(widget.list)..onScroll = _follow;

  /// The row the open menu or the drag is about.
  PageRow? _held;
  List<String> _dragged = const [];
  _Drop? _drop;
  double _pointer = 0;

  WritingDesk get _desk => widget.desk;

  @override
  void dispose() {
    _edge.stop();
    super.dispose();
  }

  List<String> _linesFor(PageRow row) =>
      _desk.isChosen(row.id) ? _desk.subject : [row.id];

  void _start(PageRow row) {
    if (row.kind != RowKind.line) return;
    setState(() {
      _held = row;
      _dragged = _linesFor(row);
    });
  }

  void _drag(DragUpdateDetails details) {
    if (_dragged.isEmpty) return;
    _pointer = widget.list.toView(details.globalPosition).dy;
    _edge.follow(_pointer);
    _follow();
  }

  /// The gap between two rows nearest to the pointer.
  void _follow() {
    _Drop? best;
    for (final (:row, :top, :bottom) in widget.list.visible) {
      if (!_desk.takesLines(row)) continue;
      // Above the first line of a scene is below its heading.
      if (best == null ||
          (bottom - _pointer).abs() < (best.y - _pointer).abs()) {
        best = (above: row, y: bottom);
      }
      if (top > _pointer) break;
    }
    setState(() => _drop = best);
  }

  void _end({bool drop = true}) {
    _edge.stop();
    final target = _drop, ids = _dragged;
    setState(() {
      _held = null;
      _dragged = const [];
      _drop = null;
    });
    if (drop && target != null && ids.isNotEmpty) {
      _desk.dropLines(ids, target.above);
    }
  }

  @override
  Widget build(BuildContext context) {
    final look = ManuscriptStyle.of(context), metrics = look.metrics;
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.hovered,
        widget.list.scroll,
        _desk.order,
      ]),
      builder: (context, _) {
        final row = _held ?? widget.hovered.value;
        final span = row == null ? null : widget.list.span(row);
        final drop = _drop;
        return Stack(
          children: [
            if (drop != null)
              Positioned(
                top: drop.y - 1.5,
                left: metrics.margin - StageSpace.m,
                right: metrics.margin - StageSpace.m,
                height: 3,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: look.scheme.primary,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            if (row != null &&
                (row.kind == RowKind.scene || row.kind == RowKind.line) &&
                span != null)
              Positioned(
                top: _top(look, row, span),
                left: metrics.margin - 50,
                width: 44,
                height: 44,
                child: _handle(context, look, row),
              ),
          ],
        );
      },
    );
  }

  double _top(
    ManuscriptLook look,
    PageRow row,
    ({double top, double bottom}) span,
  ) {
    if (row.kind == RowKind.scene) {
      return _desk.canReach(row) || _desk.place?.row == row
          ? span.bottom - 12 - 14 - 22 - 6
          : span.top + FreeHeadPlace.handle;
    }
    final kind = _desk.block(row.id)?.kind ?? BlockKind.dialogue;
    final style = look.style(LinePart.text, kind);
    return span.top + (kind.isCue ? 8 : 5) + look.lineHeight(style) / 2 - 22;
  }

  Widget _handle(BuildContext context, ManuscriptLook look, PageRow row) {
    final chosen = row.kind == RowKind.line && _desk.isChosen(row.id);
    final actions = row.kind == RowKind.scene
        ? sceneActions(context, _desk, row.id)
        : lineActions(context, _desk, chosen ? _desk.subject : [row.id]);
    return MenuAnchor(
      controller: _menu,
      style: menuStyle(context),
      alignmentOffset: const Offset(4, -6),
      onOpen: () => setState(() => _held = row),
      onClose: () {
        if (mounted) setState(() => _held = null);
        _desk.refocus();
      },
      menuChildren: menuButtons(context, actions),
      child: Tooltip(
        message: row.kind == RowKind.scene
            ? 'Szene bearbeiten'
            : 'Ziehen zum Verschieben, klicken für mehr',
        excludeFromSemantics: true,
        child: MouseRegion(
          cursor: _dragged.isEmpty
              ? SystemMouseCursors.grab
              : SystemMouseCursors.grabbing,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            onTap: () => _menu.isOpen ? _menu.close() : _menu.open(),
            onPanStart: (_) => _start(row),
            onPanUpdate: _drag,
            onPanEnd: (_) => _end(),
            onPanCancel: () => _end(drop: false),
            child: Icon(
              Icons.drag_indicator_rounded,
              size: 20,
              color: look.scheme.onSurfaceVariant,
              semanticLabel: 'Aktionen',
            ),
          ),
        ),
      ),
    );
  }
}

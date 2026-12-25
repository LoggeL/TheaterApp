import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../domain/script_source.dart';
import '../desk/writing_desk.dart';
import '../line_look.dart';
import '../workspace/page_count.dart';
import 'line_menu_layer.dart';
import 'line_row.dart';
import 'manuscript_list.dart';
import 'page_marks.dart';
import 'row_handle.dart';
import 'row_pointer.dart';
import 'scene_rows.dart';
import 'writing_field.dart';

/// The page to write on.
class ManuscriptView extends StatefulWidget {
  const ManuscriptView({
    super.key,
    required this.desk,
    required this.list,
    required this.title,
    required this.summary,
    required this.summaryChanged,
    this.pages,
    this.rolesBelow = false,
  });
  final WritingDesk desk;
  final ManuscriptListController list;
  final String title;

  /// One line about the play below its title; see [CoverRow].
  final String Function() summary;
  final Listenable summaryChanged;

  /// Shows where the pages of paper begin.
  final PageCount? pages;

  /// The roles are offered above the keyboard, not beside the line.
  final bool rolesBelow;

  @override
  State<ManuscriptView> createState() => _ManuscriptViewState();
}

class _ManuscriptViewState extends State<ManuscriptView>
    with WidgetsBindingObserver
    implements DeskPage {
  WritingDesk get _desk => widget.desk;
  ManuscriptListController get _list => widget.list;
  late final _pointer = RowPointer(_desk, _list);
  final _hovered = ValueNotifier<PageRow?>(null);
  ManuscriptLook? _look;
  ThemeData? _theme;

  /// The row to bring into view once the page is laid out.
  PageRow? _wanted;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _desk.view = this;
    _desk.text.addListener(_typed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _desk.text.removeListener(_typed);
    if (_desk.view == this) _desk.view = null;
    _pointer.dispose();
    _hovered.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _desk.refocus();
  }

  /// The handle is in the way while writing; the next move brings it back.
  void _typed() => _hovered.value = null;

  // ----------------------------------------------------------- DeskPage

  @override
  TextPainter lay(String text, LinePart part, BlockKind? kind) =>
      _look!.lay(text, part, kind);

  @override
  double startOf(LinePart part, BlockKind? kind) => _look!.startOf(part, kind);

  @override
  bool get covered => !(ModalRoute.of(context)?.isCurrent ?? true);

  @override
  void show(PageRow row) {
    if (_desk.indexOf(row) == null) return;
    if (!_list.isBuilt(row) && !_besideView(row) ||
        _list.isBuilt(row) && _list.span(row) == null) {
      _list.jumpTo(row, alignment: .3);
    }
    if (_wanted == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _settle());
      WidgetsBinding.instance.scheduleFrame();
    }
    _wanted = row;
  }

  /// A new row next to one in view is built with the next frame anyway.
  bool _besideView(PageRow row) {
    final index = _desk.indexOf(row)!;
    final view = _list.height;
    for (final near in [index - 1, index + 1]) {
      if (near < 0 || near >= _desk.rows.length) continue;
      final span = _list.span(_desk.rows[near]);
      if (span != null && span.bottom > 0 && span.top < view) return true;
    }
    return false;
  }

  /// Scrolls just as far as needed for the caret, or the row, to be in view
  /// with some air around it.
  void _settle() {
    final row = _wanted;
    _wanted = null;
    if (!mounted || row == null) return;
    final span = _list.span(row);
    if (span == null) {
      if (_desk.indexOf(row) != null) _list.jumpTo(row, alignment: .3);
      return;
    }
    var (:top, :bottom) = span;
    final height = _list.height;
    if (_desk.place?.row == row) {
      if (_caret() case final caret?) {
        top = caret.top;
        bottom = caret.bottom;
      }
    } else if (bottom - top > height * .6) {
      bottom = top + height * .6;
    }
    final above = height < 420 ? 12.0 : 32.0;
    final below = height < 420 ? 20.0 : 96.0;
    if (top < above) {
      _list.scrollBy(top - above);
    } else if (bottom > height - below) {
      _list.scrollBy(bottom - (height - below));
    }
  }

  /// Top and bottom of the caret within the view.
  Rect? _caret() {
    final field = _desk.fieldKey.currentState;
    if (field is! TextSelectionGestureDetectorBuilderDelegate) return null;
    final editable = (field as TextSelectionGestureDetectorBuilderDelegate)
        .editableTextKey
        .currentState
        ?.renderEditable;
    if (editable == null ||
        !editable.attached ||
        !_desk.text.selection.isValid) {
      return null;
    }
    final caret = editable.getLocalRectForCaret(_desk.text.selection.extent);
    final top = _list.toView(editable.localToGlobal(caret.topLeft)).dy;
    return Rect.fromLTWH(0, top, 0, caret.height);
  }

  @override
  void turnPage(int direction, PageRow from, void Function(PageRow row) then) {
    final y = _list.span(from)?.top ?? _list.height / 2;
    _list.scrollBy(direction * _list.height * .85);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final visible = [
        for (final v in _list.visible)
          if (v.row.writable) v,
      ];
      if (visible.isEmpty) return;
      visible.sort((a, b) => (a.top - y).abs().compareTo((b.top - y).abs()));
      final near = visible.first.row;
      // At either end of the script the caret goes to the last line there.
      then(near == from ? (direction < 0 ? _first : _last) : near);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  PageRow get _first => _desk.rows.firstWhere((row) => row.writable);
  PageRow get _last => _desk.rows.lastWhere((row) => row.writable);

  // -------------------------------------------------------------- Build

  Widget _row(PageRow row) => switch (row.kind) {
    RowKind.cover => CoverRow(
      title: widget.title,
      summary: widget.summary,
      listenable: widget.summaryChanged,
    ),
    RowKind.scene => _paged(
      row,
      SceneRow(desk: _desk, pointer: _pointer, id: row.id),
    ),
    RowKind.line => _paged(
      row,
      LineRow(desk: _desk, pointer: _pointer, id: row.id, pages: widget.pages),
    ),
    RowKind.vacant => VacantRow(desk: _desk, id: row.id),
    RowKind.tail => TailRow(desk: _desk),
    RowKind.shelf => ShelfRow(desk: _desk),
  };

  Widget _paged(PageRow row, Widget child) => widget.pages == null
      ? child
      : PageMarkAbove(pages: widget.pages!, row: row, child: child);

  void _hover(PointerHoverEvent event) =>
      _hovered.value = _list.at(_list.toView(event.position).dy);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final metrics = ManuscriptMetrics.of(
          constraints.maxWidth,
          scaler.scale(10) / 10,
        );
        final before = _look;
        if (before == null ||
            before.metrics != metrics ||
            before.scaler != scaler ||
            _theme != theme) {
          _look = ManuscriptLook(theme, metrics, scaler);
          _theme = theme;
        }
        return ManuscriptStyle(
          look: _look!,
          child: Focus(
            focusNode: _desk.page,
            child: MouseRegion(
              onHover: _hover,
              onExit: (_) => _hovered.value = null,
              child: Stack(
                children: [
                  _Keep(desk: _desk),
                  Positioned.fill(
                    child: ManuscriptList(
                      desk: _desk,
                      controller: _list,
                      builder: _row,
                    ),
                  ),
                  if (!metrics.stacked || metrics.margin >= 48)
                    Positioned.fill(
                      child: RowHandle(
                        desk: _desk,
                        list: _list,
                        hovered: _hovered,
                      ),
                    ),
                  Positioned.fill(
                    child: LineMenuLayer(
                      desk: _desk,
                      list: _list,
                      rolesBelow: widget.rolesBelow,
                    ),
                  ),
                  Positioned.fill(child: _FocusRing(desk: _desk)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Holds the text field while no line is written, so that a tap finds it
/// ready: iPhones open the keyboard only within the tap itself.
class _Keep extends StatelessWidget {
  const _Keep({required this.desk});
  final WritingDesk desk;

  @override
  Widget build(BuildContext context) => Positioned(
    left: 0,
    bottom: 0,
    width: 40,
    height: 40,
    child: ListenableBuilder(
      listenable: desk,
      builder: (context, _) => desk.place != null && !desk.adrift
          ? const SizedBox.shrink()
          : ExcludeSemantics(
              child: IgnorePointer(
                child: Opacity(
                  opacity: 0,
                  // Built apart from the rows. Moving from up here into one
                  // of them, the field would otherwise mix up which of the
                  // other rows are still to be built in that frame, and they
                  // would never change again.
                  child: LayoutBuilder(
                    builder: (context, _) => WritingField(desk: desk),
                  ),
                ),
              ),
            ),
    ),
  );
}

/// Shows where the keyboard is while the page has the focus and nothing on it
/// is chosen.
class _FocusRing extends StatelessWidget {
  const _FocusRing({required this.desk});
  final WritingDesk desk;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ListenableBuilder(
      listenable: Listenable.merge([desk.page, desk]),
      builder: (context, _) =>
          desk.page.hasPrimaryFocus &&
              desk.chosen.isEmpty &&
              FocusManager.instance.highlightMode ==
                  FocusHighlightMode.traditional
          ? DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(
                  color: Theme.of(context).colorScheme.primary,
                  width: 2,
                ),
              ),
            )
          : const SizedBox.shrink(),
    ),
  );
}

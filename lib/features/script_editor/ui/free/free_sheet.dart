import 'package:flutter/material.dart';

import '../desk/writing_desk.dart';
import '../line_look.dart';
import '../manuscript/page_marks.dart';
import '../manuscript/row_pointer.dart';
import '../manuscript/writing_field.dart';
import '../workspace/page_count.dart';

/// All of a scene that is written freely: a blank page to begin with, without
/// names, handles and kinds. At rest the text is set exactly as in the field.
class FreeSheet extends StatefulWidget {
  const FreeSheet({
    super.key,
    required this.desk,
    required this.pointer,
    required this.id,
    this.pages,
  });
  final WritingDesk desk;
  final RowPointer pointer;

  /// Of the scene.
  final String id;

  /// Shows beside the text where pages begin.
  final PageCount? pages;

  /// Free before the first and after the last line of the text.
  static const above = 2.0, below = 20.0;

  @override
  State<FreeSheet> createState() => _FreeSheetState();
}

class _FreeSheetState extends State<FreeSheet>
    with AutomaticKeepAliveClientMixin {
  final _text = GlobalKey();
  WritingDesk get _desk => widget.desk;
  late final _place = WritingPlace(widget.id, LinePart.sheet);
  late final _page = Listenable.merge([
    _desk,
    _desk.headings,
    _desk.find,
    // A line beneath may change as long as the page only shows those.
    _desk.editor,
    _desk.editor.draft(widget.id),
  ]);
  late ({bool writing, String text, int found}) _state = _look();

  /// The page keeps its field while it is scrolled out of sight.
  @override
  bool get wantKeepAlive => _state.writing;

  @override
  void initState() {
    super.initState();
    _page.addListener(_changed);
  }

  @override
  void dispose() {
    _page.removeListener(_changed);
    super.dispose();
  }

  ({bool writing, String text, int found}) _look() {
    final writing = !_desk.adrift && _desk.place == _place;
    final find = _desk.find;
    return (
      writing: writing,
      // The field shows what is typed by itself.
      text: writing ? '' : _desk.textOf(_place) ?? '',
      found: writing || find.hits.isEmpty
          ? 0
          : Object.hash(
              Object.hashAll(find.marksIn(widget.id)),
              find.markedIn(widget.id),
            ),
    );
  }

  void _changed() {
    if (!_desk.isSheet(widget.id)) return; // The row goes in a moment.
    final before = _state, now = _look();
    if (now.writing) {
      final find = _desk.find;
      _desk.text.mark(find.marksIn(widget.id), find.markedIn(widget.id));
    }
    if (now == before) return;
    if (!now.writing && !before.writing && now.text != before.text) {
      _desk.view?.hold(widget.id, before.text, now.text);
    }
    setState(() => _state = now);
    updateKeepAlive();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final look = ManuscriptStyle.of(context), metrics = look.metrics;
    final (:writing, :text, found: _) = _state;
    final blank = text.trim().isEmpty;
    final find = _desk.find;
    final Widget body = writing
        ? KeyedSubtree(
            key: _text,
            child: Semantics(
              label: 'Text der Szene',
              child: WritingSpot(
                desk: _desk,
                part: LinePart.sheet,
                hint: _begin,
              ),
            ),
          )
        : MouseRegion(
            cursor: SystemMouseCursors.text,
            child: blank
                ? RestingText(
                    _begin,
                    key: _text,
                    style: look.spoken.copyWith(
                      color: look.scheme.onSurfaceVariant,
                    ),
                  )
                : RestingText(
                    text,
                    key: _text,
                    style: look.spoken,
                    tabs: true,
                    marks: find.marksIn(widget.id),
                    marked: find.markedIn(widget.id),
                  ),
          );
    final page = RowPointerRegion(
      pointer: widget.pointer,
      row: _place.row,
      textKey: _text,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          metrics.margin,
          FreeSheet.above,
          metrics.margin,
          FreeSheet.below,
        ),
        child: Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: metrics.sheetWidth,
              maxWidth: metrics.sheetWidth,
              // A page one can hardly miss.
              minHeight: look.lineHeight(look.spoken) * 3,
            ),
            child: switch (widget.pages) {
              null => body,
              final pages => PageMarksInside(
                pages: pages,
                row: _place.row,
                laid: () => switch (_desk.textOf(_place)) {
                  final text? => _desk.view?.laid(_place, text, null),
                  null => null,
                },
                textStart: look.startOf(LinePart.sheet, null),
                child: body,
              ),
            },
          ),
        ),
      ),
    );
    if (writing) return page;
    return Semantics(
      container: true,
      label: blank ? 'Leeres Blatt' : text,
      onTap: () => _desk.write(_place),
      onTapHint: 'Schreiben',
      excludeSemantics: true,
      child: page,
    );
  }

  static const _begin = 'Hier losschreiben';
}

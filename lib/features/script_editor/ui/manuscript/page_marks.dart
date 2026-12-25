import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../desk/writing_desk.dart';
import '../line_look.dart';
import '../watch.dart';
import '../workspace/page_count.dart';

/// Shows where a page of paper begins above [row]: a hairline in the gap
/// between two rows. Here as inside of a line it is only paint. Nothing takes
/// room for it or moves when it does, and neither the caret nor a finger nor
/// a screen reader ever meets it.
class PageMarkAbove extends StatelessWidget {
  const PageMarkAbove({
    super.key,
    required this.pages,
    required this.row,
    required this.child,
  });
  final PageCount pages;
  final PageRow row;
  final Widget child;

  @override
  Widget build(BuildContext context) => Watch(
    on: pages,
    what: () => pages.startsIn(row),
    builder: (context) {
      final start = pages.startsIn(row).where((s) => s.offset == 0).firstOrNull;
      return CustomPaint(
        foregroundPainter: start == null
            ? null
            : PageMark(ManuscriptStyle.of(context), [
                (page: start.page, y: row.kind == RowKind.scene ? 14 : 0),
              ]),
        child: child,
      );
    },
  );
}

/// Shows beside the text of the line [id] where a page begins within it.
class PageMarksInside extends StatelessWidget {
  const PageMarksInside({
    super.key,
    required this.pages,
    required this.desk,
    required this.id,
    required this.child,
  });
  final PageCount pages;
  final WritingDesk desk;
  final String id;
  final Widget child;

  @override
  Widget build(BuildContext context) => Watch(
    on: pages,
    what: () => pages.startsIn(PageRow(RowKind.line, id)),
    builder: (context) => CustomPaint(
      foregroundPainter: _marks(ManuscriptStyle.of(context)),
      child: child,
    ),
  );

  PageMark? _marks(ManuscriptLook look) {
    final starts = pages
        .startsIn(PageRow(RowKind.line, id))
        .where((s) => s.offset > 0);
    final block = desk.block(id);
    if (starts.isEmpty || block == null) return null;
    final text = look.lay(block.text, LinePart.text, block.kind);
    final marks = [
      for (final (:page, :offset) in starts)
        (
          page: page,
          y: text
              .getOffsetForCaret(
                TextPosition(offset: math.min(offset, block.text.length)),
                Rect.zero,
              )
              .dy,
        ),
    ];
    text.dispose();
    return PageMark(
      look,
      marks,
      textStart: look.startOf(LinePart.text, block.kind),
      lineHeight: look.lineHeight(look.style(LinePart.text, block.kind)),
    );
  }
}

/// Paints 'Seite 12' in the margin, without [textStart] with a line across
/// the page. On a phone there is no room beside the page: there the number
/// stands at the end of that line, and beside a text on its side.
class PageMark extends CustomPainter {
  PageMark(this.look, this.marks, {this.textStart, this.lineHeight = 0});
  final ManuscriptLook look;

  /// From the top of what this is painted on; inside of a text the top of the
  /// line the page begins with.
  final List<({int page, double y})> marks;

  /// Where the text begins that this is painted beside, from the left of the
  /// column, and how high its lines are.
  final double? textStart;
  final double lineHeight;

  static const _gap = StageSpace.s;

  TextPainter _label(int page, double largest) => TextPainter(
    text: TextSpan(
      text: 'Seite $page',
      style: look.name.copyWith(
        fontSize: StageText.small.fontSize,
        fontWeight: FontWeight.w400,
        letterSpacing: 0,
        height: 1,
        color: look.scheme.onSurfaceVariant.withValues(alpha: .8),
      ),
    ),
    textDirection: TextDirection.ltr,
    textScaler: look.scaler.clamp(maxScaleFactor: largest),
    maxLines: 1,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final metrics = look.metrics;
    final end = metrics.margin + metrics.pageWidth - (textStart ?? 0);
    for (final (:page, :y) in marks) {
      // No larger than the gap between two rows allows.
      final label = _label(page, 1.4);
      final beside = _gap + label.width + 2 <= metrics.margin;
      if (textStart == null) {
        final x = beside ? end + _gap : end - label.width;
        canvas.drawLine(
          Offset(metrics.margin, y),
          Offset(beside ? end : x - _gap, y),
          Paint()
            ..color = look.scheme.outlineVariant.withValues(alpha: .6)
            ..strokeWidth = 1,
        );
        label.paint(canvas, Offset(x, y - label.height / 2));
      } else if (beside) {
        label.paint(
          canvas,
          Offset(end + _gap, y + (lineHeight - label.height) / 2),
        );
      } else {
        final small = _label(page, 1);
        canvas
          ..save()
          ..translate(end + (metrics.margin + small.height) / 2, y)
          ..rotate(math.pi / 2);
        small.paint(canvas, Offset.zero);
        canvas.restore();
        small.dispose();
      }
      label.dispose();
    }
  }

  @override
  bool shouldRepaint(PageMark oldDelegate) =>
      oldDelegate.look != look ||
      oldDelegate.textStart != textStart ||
      oldDelegate.lineHeight != lineHeight ||
      oldDelegate.marks.length != marks.length ||
      oldDelegate.marks.indexed.any((m) => m.$2 != marks[m.$1]);
}

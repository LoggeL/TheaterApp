import 'package:flutter/material.dart';

import '../../../domain/story/story_search.dart';
import '../kit/kit.dart';
import 'page_drag.dart';
import 'page_groups.dart';

/// Where the signs of a row stand: before the text, all below each other.
const rowGutter = 44.0;

/// The box of a question or task. It says which of them it is.
class PageTick extends StatelessWidget {
  const PageTick(this.page, {super.key, required this.onChanged});
  final StoryCard page;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final done = page.done, question = page.state == 'question';
    final hint = done
        ? 'Wieder öffnen'
        : question
        ? 'Als beantwortet abhaken'
        : 'Abhaken';
    return Tooltip(
      message: hint,
      excludeFromSemantics: true,
      child: Semantics(
        container: true,
        checked: done,
        label: question ? 'Beantwortet' : 'Erledigt',
        onTap: () => onChanged(!done),
        excludeSemantics: true,
        child: InkResponse(
          radius: 20,
          onTap: () => onChanged(!done),
          child: SizedBox.square(
            dimension: 44,
            child: Center(
              child: question && !done
                  ? Icon(
                      Icons.help_outline_rounded,
                      size: 20,
                      color: scheme.primary,
                    )
                  : DoneMark(done),
            ),
          ),
        ),
      ),
    );
  }
}

/// [text] with the places a search found set apart.
class MarkedText extends StatelessWidget {
  const MarkedText(
    this.text,
    this.marks, {
    super.key,
    required this.style,
    this.maxLines,
  });
  final String text;
  final List<StoryMark> marks;
  final TextStyle style;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final found = TextStyle(
      color: scheme.onSurface,
      backgroundColor: scheme.primary.withValues(alpha: .24),
    );
    var at = 0;
    final spans = <TextSpan>[];
    for (final (:start, :end) in marks) {
      if (start < at || end > text.length) continue;
      spans
        ..add(TextSpan(text: text.substring(at, start)))
        ..add(TextSpan(text: text.substring(start, end), style: found));
      at = end;
    }
    spans.add(TextSpan(text: text.substring(at)));
    return Text.rich(
      TextSpan(children: spans),
      style: style,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
    );
  }
}

/// A page in the list: what it is called, how it goes on, and what one needs
/// at hand. Another page dropped on it goes before or behind it.
class PageRow extends StatefulWidget {
  const PageRow({
    super.key,
    required this.page,
    this.hit,
    this.where = '',
    required this.selected,
    required this.focusNode,
    required this.onOpen,
    required this.onTick,
    required this.actions,
    this.dragging,
    this.onDragMove,
    this.onDrop,
    this.snippetLines = 1,
  });
  final StoryCard page;

  /// Of a search: its passage and marks take the place of the beginning.
  final StoryHit? hit;

  /// The folder, where the list does not say it.
  final String where;
  final bool selected;
  final FocusNode focusNode;
  final VoidCallback onOpen;
  final ValueChanged<bool> onTick;
  final List<DeskAction> Function() actions;

  /// Holds the page that is on its way; without it the row stays in place.
  final ValueNotifier<String?>? dragging;
  final ValueChanged<Offset>? onDragMove;
  final void Function(String id, {required bool before})? onDrop;
  final int snippetLines;

  @override
  State<PageRow> createState() => _PageRowState();
}

class _PageRowState extends State<PageRow> {
  bool _hovered = false, _focused = false;

  /// Where a page dropped now would go.
  bool? _before;

  bool _isUpper(Offset position) {
    final box = context.findRenderObject()! as RenderBox;
    return box.globalToLocal(position).dy < box.size.height / 2;
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.page, dragging = widget.dragging;
    final row = _row(context);
    if (dragging == null) return row;
    final (:title, more: _) = pageLook(page);
    return DragTarget<String>(
      onWillAcceptWithDetails: (details) => details.data != page.id,
      onMove: (details) {
        final before = _isUpper(details.offset);
        if (before != _before) setState(() => _before = before);
      },
      onLeave: (_) => setState(() => _before = null),
      onAcceptWithDetails: (details) {
        final before = _isUpper(details.offset);
        setState(() => _before = null);
        widget.onDrop!(details.data, before: before);
      },
      builder: (context, over, _) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: over.isEmpty || _before == null
            ? const BoxDecoration()
            : _line(Theme.of(context).colorScheme.primary, _before!),
        child: PageDrag(
          id: page.id,
          title: title.isEmpty ? 'Leere Notiz' : title,
          onStart: () => dragging.value = page.id,
          onMove: widget.onDragMove!,
          onEnd: () => dragging.value = null,
          child: ValueListenableBuilder(
            valueListenable: dragging,
            builder: (context, dragged, child) =>
                Opacity(opacity: dragged == page.id ? .35 : 1, child: child),
            child: row,
          ),
        ),
      ),
    );
  }

  static BoxDecoration _line(Color color, bool before) {
    final side = BorderSide(color: color, width: 2);
    return BoxDecoration(
      border: Border(
        top: before ? side : BorderSide.none,
        bottom: before ? BorderSide.none : side,
      ),
    );
  }

  static List<StoryMark> _moved(List<StoryMark> marks, int by) => [
    for (final (:start, :end) in marks)
      if (start + by >= 0) (start: start + by, end: end + by),
  ];

  /// A page without a title is called by how it begins, up to a whole word.
  /// What was found does not say that again, it goes on from there.
  static ({String title, String text, List<StoryMark> marks}) _found(
    StoryHit hit,
  ) {
    final StoryHit(:excerpt, :marks, :title) = hit;
    final begin = title.endsWith('…')
        ? title.substring(0, title.length - 1)
        : title;
    if (!excerpt.startsWith(begin)) {
      return (title: title, text: excerpt, marks: marks);
    }
    final rest = excerpt.substring(begin.length).trimLeft();
    return (
      title: title,
      text: rest,
      marks: _moved(marks, rest.length - excerpt.length),
    );
  }

  Widget _row(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final page = widget.page, hit = widget.hit;
    final large = StageText.isLarge(context);
    final look = pageLook(page);
    final empty = look.title.isEmpty;
    final found = hit == null ? null : _found(hit);
    final title = found?.title ?? (empty ? 'Leere Notiz' : look.title);
    final more = [
      if (widget.where.isNotEmpty) widget.where,
      found?.text ?? look.more,
    ].where((part) => part.isNotEmpty).join(' · ');
    final quiet = scheme.onSurfaceVariant;
    final titleStyle = StageText.row.copyWith(
      fontSize: 15,
      height: 1.3,
      color: page.done || empty ? quiet : scheme.onSurface,
      fontStyle: empty ? FontStyle.italic : null,
      decoration: page.done ? TextDecoration.lineThrough : null,
    );
    final moreStyle = StageText.note.copyWith(color: quiet);
    final texts = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MarkedText(
          title,
          hit?.titleMarks ?? const [],
          style: titleStyle,
          maxLines: large
              ? 3
              // What was found in it can be seen.
              : hit != null && page.title.trim().isEmpty
              ? 2
              : 1,
        ),
        if (more.isNotEmpty)
          MarkedText(
            more,
            // The passage is the last part.
            found == null
                ? const []
                : _moved(found.marks, more.length - found.text.length),
            style: moreStyle,
            maxLines: large
                ? 3
                : hit != null
                ? 2
                : widget.snippetLines,
          ),
      ],
    );
    final marked = StoryColor.of(page.color) != StoryColor.grey;
    final sign = page.state.isNotEmpty
        ? PageTick(page, onChanged: widget.onTick)
        : marked
        ? Center(child: StoryDot(page.color, size: 8))
        : null;
    // Seen when it is of use, but always there.
    final tools =
        !hasKeyboard || _hovered || _focused || widget.selected || large;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Material(
        color: widget.selected
            ? StageTheme.selectedTint(theme.brightness)
            : Colors.transparent,
        borderRadius: StageRadius.controlAll,
        child: Stack(
          children: [
            Semantics(
              container: true,
              button: true,
              selected: widget.selected ? true : null,
              child: InkWell(
                focusNode: widget.focusNode,
                borderRadius: StageRadius.controlAll,
                onTap: widget.onOpen,
                onFocusChange: (focused) => setState(() => _focused = focused),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      rowGutter,
                      8,
                      rowGutter,
                      8,
                    ),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      heightFactor: 1,
                      child: WholeWords(
                        texts: [(title, titleStyle), (more, moreStyle)],
                        child: texts,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (sign != null)
              PositionedDirectional(
                start: 0,
                top: 0,
                width: rowGutter,
                height: 44,
                child: sign,
              ),
            PositionedDirectional(
              end: 0,
              top: 0,
              width: rowGutter,
              height: 44,
              child: Opacity(
                opacity: tools ? 1 : 0,
                alwaysIncludeSemantics: true,
                child: MoreMenu(
                  tooltip: 'Mehr zu $title',
                  items: widget.actions,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../../domain/story/story_search.dart';
import '../kit/kit.dart';

/// A box to tick at the beginning of a line, „[ ] “ or „[x] “.
class Tick {
  const Tick(this.at, this.end, {required this.done});

  /// Where its bracket opens, and where its line ends.
  final int at, end;
  final bool done;

  static const length = 3;
  static final _line = RegExp(
    r'^([ \t]*(?:[-–*•] )?)\[([ xX])\] ([^\n]*)',
    multiLine: true,
  );

  static List<Tick> allIn(String text) => [
    if (text.contains('['))
      for (final match in _line.allMatches(text))
        Tick(match.start + match[1]!.length, match.end, done: match[2] != ' '),
  ];
}

/// What is written on a page: draws its boxes, marks what is searched for,
/// and keeps the caret at its words when somebody else changes the text.
class PaperText extends TextEditingController {
  PaperText({super.text});

  /// Marked in the text; empty for nothing.
  String get query => _query;
  String _query = '';
  set query(String value) {
    if (value == _query) return;
    _query = value;
    notifyListeners();
  }

  String? _readFor;
  List<Tick> _ticks = const [];
  List<Tick> get ticks {
    if (_readFor != text) {
      _readFor = text;
      _ticks = Tick.allIn(text);
    }
    return _ticks;
  }

  (String, String)? _markedFor;
  List<StoryMark> _marks = const [];

  /// A letter alone is everywhere and would only be in the way.
  List<StoryMark> get marks {
    if (_query.trim().length < 2) return const [];
    if (_markedFor != (text, _query)) {
      _markedFor = (text, _query);
      _marks = marksOf(text, _query);
    }
    return _marks;
  }

  /// The text was changed elsewhere, by undo or by somebody else: caret and
  /// selection stay with the words they are at.
  void follow(String now) {
    final was = text;
    if (was == now) return;
    final most = math.min(was.length, now.length);
    var same = 0;
    while (same < most && was.codeUnitAt(same) == now.codeUnitAt(same)) {
      same++;
    }
    if (same > 0 && _isHigh(was.codeUnitAt(same - 1))) same--;
    var tail = 0;
    while (tail < most - same &&
        was.codeUnitAt(was.length - 1 - tail) ==
            now.codeUnitAt(now.length - 1 - tail)) {
      tail++;
    }
    if (tail > 0 && _isLow(was.codeUnitAt(was.length - tail))) tail--;
    final end = was.length - tail, by = now.length - was.length;
    int moved(int at) => at >= end ? at + by : math.min(at, end + by);
    value = TextEditingValue(
      text: now,
      selection: selection.isValid
          ? selection.copyWith(
              baseOffset: moved(selection.baseOffset),
              extentOffset: moved(selection.extentOffset),
            )
          : selection,
    );
  }

  static bool _isHigh(int unit) => unit & 0xfc00 == 0xd800;
  static bool _isLow(int unit) => unit & 0xfc00 == 0xdc00;

  /// Ticks a box or clears it; nothing else moves.
  void toggle(Tick tick) => value = value.copyWith(
    text: text.replaceRange(tick.at + 1, tick.at + 2, tick.done ? ' ' : 'x'),
    composing: TextRange.empty,
  );

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final ticks = this.ticks, marks = this.marks;
    if (ticks.isEmpty && marks.isEmpty) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final composing = withComposing && value.isComposingRangeValid
        ? value.composing
        : TextRange.empty;
    final cuts = {
      0,
      text.length,
      for (final tick in ticks) ...[
        tick.at,
        tick.at + Tick.length,
        tick.at + Tick.length + 1,
        tick.end,
      ],
      for (final mark in marks) ...[mark.start, mark.end],
      if (composing.isValid) ...[composing.start, composing.end],
    }.toList()..sort();
    final box = style == null || ticks.isEmpty
        ? null
        : TickBox.styles(context, style);
    final children = <TextSpan>[];
    var t = 0, m = 0;
    for (var i = 0; i + 1 < cuts.length; i++) {
      final from = cuts[i], to = cuts[i + 1];
      while (t < ticks.length && ticks[t].end <= from) {
        t++;
      }
      while (m < marks.length && marks[m].end <= from) {
        m++;
      }
      final tick = t < ticks.length && ticks[t].at <= from ? ticks[t] : null;
      final isBox = tick != null && from < tick.at + Tick.length;
      final done = tick != null && tick.done && from > tick.at + Tick.length;
      children.add(
        TextSpan(
          text: text.substring(from, to),
          style:
              TextStyle(
                color: done ? scheme.onSurfaceVariant : null,
                backgroundColor: m < marks.length && marks[m].start <= from
                    ? scheme.primary.withValues(alpha: .24)
                    : null,
                decoration: TextDecoration.combine([
                  if (done) TextDecoration.lineThrough,
                  if (from >= composing.start && to <= composing.end)
                    TextDecoration.underline,
                ]),
              ).merge(
                !isBox || box == null
                    ? null
                    : (tick.done ? box.done : box.open),
              ),
        ),
      );
    }
    return TextSpan(style: style, children: children);
  }
}

/// The place „[ ]“ takes in a line: as wide with a cross as without, so that
/// nothing moves when it is ticked. The box is drawn over it.
abstract final class TickBox {
  static const _width = 1.28;

  static ({TextStyle open, TextStyle done}) styles(
    BuildContext context,
    TextStyle style,
  ) {
    final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
    TextStyle spread(String sign) {
      // Not kept: on the web the font may come later than the first page.
      final painter = TextPainter(
        text: TextSpan(text: sign, style: style),
        textDirection: Directionality.of(context),
      )..layout();
      final natural = painter.width;
      painter.dispose();
      return TextStyle(
        color: Colors.transparent,
        // Letter spacing is not enlarged with the text.
        letterSpacing:
            scale * (_width * style.fontSize! - natural) / sign.length,
      );
    }

    return (open: spread('[ ]'), done: spread('[x]'));
  }
}

/// Carries a list on: Enter behind „- Kaffee“ begins the next point, with the
/// next number or an open box; in an empty one it ends the list.
class ListLines extends TextInputFormatter {
  const ListLines();

  static final _begins = RegExp(
    r'^([ \t]*)(?:([-–*•] )(\[[ xX]\] )?|(\[[ xX]\] )|(\d{1,3})([.)] ))',
  );
  static final _bracket = RegExp(r'^[ \t]*(?:[-–*•] )?\[\]$');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final was = oldValue.text, at = oldValue.selection;
    if (!at.isValid ||
        !newValue.selection.isCollapsed ||
        newValue.selection.end != at.start + 1 ||
        newValue.text.length != was.length - (at.end - at.start) + 1) {
      return newValue;
    }
    final typed = newValue.text[at.start];
    if (typed != '\n' && typed != ' ' ||
        newValue.text != was.replaceRange(at.start, at.end, typed)) {
      return newValue;
    }
    final from = at.start == 0 ? 0 : was.lastIndexOf('\n', at.start - 1) + 1;
    final line = was.substring(from, at.start);
    TextEditingValue put(int from, int to, String text) => TextEditingValue(
      text: was.replaceRange(from, to, text),
      selection: TextSelection.collapsed(offset: from + text.length),
    );
    if (typed == ' ') {
      // Quicker to type than the blank between.
      return _bracket.hasMatch(line)
          ? put(at.start - 1, at.end, ' ] ')
          : newValue;
    }
    final begins = _begins.firstMatch(line);
    if (begins == null) return newValue;
    final next = was.indexOf('\n', at.end);
    final rest = was.substring(at.end, next < 0 ? was.length : next);
    if ('${line.substring(begins.end)}$rest'.trim().isEmpty) {
      return put(from, at.end, '');
    }
    final number = int.tryParse(begins[5] ?? '');
    return put(
      at.start,
      at.end,
      [
        '\n',
        begins[1]!,
        ?begins[2],
        if (begins[3] != null || begins[4] != null) '[ ] ',
        if (number != null) '${number + 1}${begins[6]}',
      ].join(),
    );
  }
}

/// Text on paper: no ground, no frame, only the caret. Every change goes to
/// [onChanged] at once; what is changed elsewhere shows up around the caret.
class PaperField extends StatefulWidget {
  const PaperField({
    super.key,
    required this.text,
    required this.value,
    required this.onChanged,
    required this.focusNode,
    required this.label,
    this.hint,
    required this.style,
    this.query = '',
    this.lines = false,
    required this.maxLength,
    this.onEnter,
  });
  final PaperText text;

  /// What the page says.
  final String value;

  /// [once] for what is no typing: a step of undo of its own.
  final void Function(String text, {bool once}) onChanged;
  final FocusNode focusNode;

  /// Read out; [hint] is seen while the field is empty.
  final String label;
  final String? hint;
  final TextStyle style;
  final String query;

  /// Enter begins a new line instead of [onEnter].
  final bool lines;
  final int maxLength;
  final VoidCallback? onEnter;

  @override
  State<PaperField> createState() => PaperFieldState();
}

class PaperFieldState extends State<PaperField> {
  final _paper = GlobalKey();

  @override
  void initState() {
    super.initState();
    widget.text._query = widget.query;
  }

  @override
  void didUpdateWidget(PaperField oldWidget) {
    super.didUpdateWidget(oldWidget);
    final text = widget.text;
    text.query = widget.query;
    if (text.text != widget.value &&
        plainText(text.text, line: !widget.lines) != widget.value) {
      text.follow(widget.value);
    }
  }

  RenderEditable? get _editable {
    final paper = _paper.currentContext?.findRenderObject();
    return paper is _RenderTicks ? paper.editable : null;
  }

  double? _topOf(int offset) =>
      _editable?.getLocalRectForCaret(TextPosition(offset: offset)).top;

  bool _onLineOf(int offset) {
    final caret = widget.text.selection;
    if (!caret.isValid || !caret.isCollapsed) return false;
    final here = _topOf(caret.extentOffset), there = _topOf(offset);
    return here != null && there != null && (here - there).abs() < 2;
  }

  /// Whether the arrow keys would lead out of the field.
  bool get isOnFirstLine => _onLineOf(0);
  bool get isOnLastLine => _onLineOf(widget.text.text.length);

  /// Scrolls to a place in the text.
  void show(int offset) {
    final editable = _editable;
    if (editable == null || !editable.attached) return;
    final caret = editable.getLocalRectForCaret(TextPosition(offset: offset));
    editable.showOnScreen(
      rect: Rect.fromLTRB(0, caret.top - 80, 1, caret.bottom + 160),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
    );
  }

  void _toggle(Tick tick) {
    widget.text.toggle(tick);
    widget.onChanged(widget.text.text, once: true);
  }

  static final _breaks = FilteringTextInputFormatter.deny(
    RegExp(r'\s*\n\s*'),
    replacementString: ' ',
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final field = TextField(
      controller: widget.text,
      focusNode: widget.focusNode,
      onChanged: widget.onChanged,
      style: widget.style,
      maxLines: null,
      maxLength: widget.maxLength,
      buildCounter: nearLimitCounter,
      keyboardType: widget.lines ? TextInputType.multiline : TextInputType.text,
      textInputAction: widget.lines
          ? TextInputAction.newline
          : TextInputAction.next,
      textCapitalization: TextCapitalization.sentences,
      onEditingComplete: widget.lines ? null : widget.onEnter ?? () {},
      inputFormatters: [widget.lines ? const ListLines() : _breaks],
      // The line one writes on never sticks to the edge.
      scrollPadding: const EdgeInsets.fromLTRB(20, 72, 20, 96),
      decoration: InputDecoration(
        isDense: true,
        filled: false,
        hintText: widget.hint,
        hintMaxLines: 6,
        // Unlike what is written, also where that is bold.
        hintStyle: widget.style.copyWith(
          color: scheme.onSurfaceVariant,
          fontWeight: FontWeight.w400,
        ),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        // The same with a mouse: what stands beside it is measured by it.
        visualDensity: VisualDensity.standard,
        contentPadding: const EdgeInsets.symmetric(vertical: StageSpace.s),
      ),
    );
    return MergeSemantics(
      child: Semantics(
        label: widget.label,
        child: _Ticks(
          key: _paper,
          text: widget.text,
          onTap: _toggle,
          edge: scheme.onSurfaceVariant,
          ground: scheme.primary,
          sign: scheme.onPrimary,
          child: field,
        ),
      ),
    );
  }
}

/// Draws the boxes of [text] over the field below it, and takes the taps on
/// them: these neither move the caret nor open a keyboard.
class _Ticks extends SingleChildRenderObjectWidget {
  const _Ticks({
    super.key,
    required this.text,
    required this.onTap,
    required this.edge,
    required this.ground,
    required this.sign,
    super.child,
  });
  final PaperText text;
  final ValueChanged<Tick> onTap;
  final Color edge, ground, sign;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTicks(text, this);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderTicks)
        ..text = text
        ..look = this;
}

class _RenderTicks extends RenderProxyBox implements MouseTrackerAnnotation {
  _RenderTicks(this._text, this._look);

  PaperText _text;
  set text(PaperText value) {
    if (value == _text) return;
    if (attached) _text.removeListener(markNeedsPaint);
    _text = value;
    if (attached) _text.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  _Ticks _look;
  set look(_Ticks value) {
    final same =
        value.edge == _look.edge &&
        value.ground == _look.ground &&
        value.sign == _look.sign;
    _look = value;
    if (!same) markNeedsPaint();
  }

  late final _tap = TapGestureRecognizer(debugOwner: this)
    ..onTap = () {
      if (_pressed case final tick?) _look.onTap(tick);
    };
  Tick? _pressed;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _text.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _text.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _tap.dispose();
    super.dispose();
  }

  RenderEditable? _editable;
  RenderEditable? get editable {
    if (_editable case final editable? when editable.attached) return editable;
    RenderEditable? found;
    void look(RenderObject object) {
      if (found != null) return;
      object is RenderEditable ? found = object : object.visitChildren(look);
    }

    visitChildren(look);
    return _editable = found;
  }

  Iterable<(Tick, Rect)> get _boxes sync* {
    final ticks = _text.ticks;
    if (ticks.isEmpty) return;
    final editable = this.editable;
    if (editable == null) return;
    final place = editable.getTransformTo(this);
    for (final tick in ticks) {
      final box = editable
          .getBoxesForSelection(
            TextSelection(
              baseOffset: tick.at,
              extentOffset: tick.at + Tick.length,
            ),
          )
          .firstOrNull;
      if (box != null) {
        yield (tick, MatrixUtils.transformRect(place, box.toRect()));
      }
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    for (final (tick, place) in _boxes) {
      final side = place.width * .78;
      final box = RRect.fromRectAndRadius(
        Rect.fromCenter(
          // The middle of the letters is above that of their line.
          center: offset + place.centerLeft + Offset(side / 2 + 1, -side * .1),
          width: side,
          height: side,
        ),
        Radius.circular(side / 4),
      );
      final line = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = side / 10;
      if (!tick.done) {
        context.canvas.drawRRect(
          box.deflate(line.strokeWidth / 2),
          line..color = _look.edge,
        );
        continue;
      }
      final at = box.outerRect.topLeft;
      context.canvas
        ..drawRRect(box, Paint()..color = _look.ground)
        ..drawPath(
          Path()
            ..moveTo(at.dx + side * .26, at.dy + side * .53)
            ..lineTo(at.dx + side * .43, at.dy + side * .70)
            ..lineTo(at.dx + side * .75, at.dy + side * .33),
          line
            ..color = _look.sign
            ..strokeWidth = side / 8,
        );
    }
  }

  /// The margin before a box counts as well; the letters behind it belong to
  /// the caret.
  Tick? _tickAt(Offset position) {
    for (final (tick, place) in _boxes) {
      if (Rect.fromLTRB(
        place.left - 22,
        place.top,
        place.right + 2,
        place.bottom,
      ).contains(position)) {
        return tick;
      }
    }
    return null;
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (_tickAt(position) == null) {
      return super.hitTest(result, position: position);
    }
    result.add(BoxHitTestEntry(this, position));
    return true;
  }

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (event is! PointerDownEvent) return;
    _pressed = _tickAt(entry.localPosition);
    if (_pressed != null) _tap.addPointer(event);
  }

  @override
  MouseCursor get cursor => SystemMouseCursors.click;
  @override
  PointerEnterEventListener? get onEnter => null;
  @override
  PointerExitEventListener? get onExit => null;
  @override
  bool get validForMouseTracker => attached;
}

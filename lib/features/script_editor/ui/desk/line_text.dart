import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart' show RenderEditable;
import 'package:flutter/widgets.dart';

/// The text of the one line being written.
///
/// Software keyboards send no key when backspace is pressed at the start of a
/// field. For them the field begins with [hidden] characters nobody sees:
/// when they go missing, that is the backspace. A full stop and a space, so
/// that the keyboard still begins the line with a capital.
class LineTextController extends TextEditingController {
  LineTextController({this.hidden = ''}) : super(text: hidden);
  static const forKeyboards = '. ';

  final String hidden;

  /// The text of the line, without [hidden].
  String get line =>
      text.startsWith(hidden) ? text.substring(hidden.length) : text;

  int _within(int offset) => (offset - hidden.length).clamp(0, line.length);

  /// The selection within [line].
  int get start => _within(selection.start);
  int get end => _within(selection.end);
  int get base => _within(selection.baseOffset);
  int get extent => _within(selection.extentOffset);
  bool get collapsed => selection.isCollapsed;
  bool get composing =>
      value.isComposingRangeValid && !value.composing.isCollapsed;

  void setLine(
    String line, {
    required int offset,
    int? base,
    TextAffinity affinity = TextAffinity.downstream,
  }) {
    int place(int offset) => offset.clamp(0, line.length) + hidden.length;
    value = TextEditingValue(
      text: '$hidden$line',
      selection: base == null || base == offset
          ? TextSelection.collapsed(offset: place(offset), affinity: affinity)
          : TextSelection(baseOffset: place(base), extentOffset: place(offset)),
    );
  }

  /// The caret never stands before [hidden].
  @override
  set value(TextEditingValue next) {
    final selection = next.selection;
    if (hidden.isNotEmpty &&
        selection.isValid &&
        next.text.startsWith(hidden) &&
        selection.start < hidden.length) {
      next = next.copyWith(
        selection: selection.copyWith(
          baseOffset: math.max(hidden.length, selection.baseOffset),
          extentOffset: math.max(hidden.length, selection.extentOffset),
        ),
      );
    }
    super.value = next;
  }

  static const _unseen = TextStyle(
    fontSize: .01,
    letterSpacing: 0,
    color: Color(0x00000000),
  );

  /// Its tabs are as wide as on the page, see [tabbed]; for text written
  /// freely.
  bool tabs = false;

  /// What a search found in [line]; [marked] is the place shown now.
  List<TextMark> get marks => _marks;
  List<TextMark> _marks = const [];
  TextMark? _marked;

  void mark(List<TextMark> marks, [TextMark? marked]) {
    if (listEquals(marks, _marks) && marked == _marked) return;
    _marks = marks;
    _marked = marked;
    notifyListeners();
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final cut = text.startsWith(hidden) ? hidden.length : 0;
    if (_marks.isNotEmpty) {
      return TextSpan(
        style: style,
        children: [
          if (cut > 0) TextSpan(text: hidden, style: _unseen),
          ...markedText(line, _marks, marked: _marked, tabs: tabs),
        ],
      );
    }
    if (tabs && text.contains('\t')) {
      final marked = withComposing && composing && value.composing.start >= cut;
      final range = value.composing;
      return TextSpan(
        style: style,
        children: [
          if (cut > 0) TextSpan(text: hidden, style: _unseen),
          if (!marked)
            ...tabbed(text.substring(cut))
          else ...[
            ...tabbed(text.substring(cut, range.start)),
            TextSpan(
              text: range.textInside(text),
              style: const TextStyle(decoration: TextDecoration.underline),
            ),
            ...tabbed(range.textAfter(text)),
          ],
        ],
      );
    }
    if (hidden.isEmpty || !text.startsWith(hidden)) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final marked = withComposing && composing && value.composing.start >= cut;
    final range = value.composing;
    return TextSpan(
      style: style,
      children: [
        TextSpan(text: hidden, style: _unseen),
        if (!marked)
          TextSpan(text: text.substring(cut))
        else ...[
          TextSpan(text: text.substring(cut, range.start)),
          TextSpan(
            text: range.textInside(text),
            style: const TextStyle(decoration: TextDecoration.underline),
          ),
          TextSpan(text: range.textAfter(text)),
        ],
      ],
    );
  }
}

/// From where to where in a text something was found.
typedef TextMark = ({int start, int end});

/// [text] with what a search found in it; [marked] is the place shown now.
List<TextSpan> markedText(
  String text,
  List<TextMark> marks, {
  TextMark? marked,
  bool tabs = false,
}) {
  List<TextSpan> plain(String text) =>
      tabs ? tabbed(text) : [if (text.isNotEmpty) TextSpan(text: text)];
  final spans = <TextSpan>[];
  var at = 0;
  for (final mark in marks) {
    if (mark.start < at || mark.end > text.length) continue;
    spans
      ..addAll(plain(text.substring(at, mark.start)))
      ..add(
        TextSpan(
          text: text.substring(mark.start, mark.end),
          style: mark == marked ? _shown : _found,
        ),
      );
    at = mark.end;
  }
  return spans..addAll(plain(text.substring(at)));
}

const _found = TextStyle(
  backgroundColor: Color(0xFFFFD289),
  color: Color(0xFF342111),
);
const _shown = TextStyle(
  backgroundColor: Color(0xFFCB4516),
  color: Color(0xFFFFFFFF),
);

/// [text] with its tabs as a gap one can see: by itself a tab is set no wider
/// than a space.
List<TextSpan> tabbed(String text) {
  if (!text.contains('\t')) return [TextSpan(text: text)];
  final parts = text.split('\t');
  return [
    for (final (i, part) in parts.indexed) ...[
      if (i > 0)
        const TextSpan(text: '\t', style: TextStyle(letterSpacing: 28)),
      if (part.isNotEmpty) TextSpan(text: part),
    ],
  ];
}

/// What an edit put in place of what: characters [start] to [oldEnd] of the
/// old text became [inserted].
({int start, int oldEnd, String inserted}) textChange(String old, String next) {
  final most = math.min(old.length, next.length);
  var start = 0;
  while (start < most && old.codeUnitAt(start) == next.codeUnitAt(start)) {
    start++;
  }
  var tail = 0;
  while (tail < most - start &&
      old.codeUnitAt(old.length - 1 - tail) ==
          next.codeUnitAt(next.length - 1 - tail)) {
    tail++;
  }
  return (
    start: start,
    oldEnd: old.length - tail,
    inserted: next.substring(start, next.length - tail),
  );
}

/// Where [offset] of [old] is in [next].
int movedOffset(String old, String next, int offset) {
  final change = textChange(old, next);
  if (offset <= change.start) return offset;
  if (offset >= change.oldEnd) return offset + next.length - old.length;
  return change.start + change.inserted.length;
}

/// Where the caret at [offset] of [old] belongs in [next], a text of many
/// paragraphs of which several may have changed: in its own paragraph as long
/// as that is there, else behind the last one before it that is.
int movedCaret(String old, String next, int offset) {
  final (:start, :oldEnd, :inserted) = textChange(old, next);
  if (offset <= start) return offset;
  if (offset >= oldEnd) return offset + next.length - old.length;
  // Whole paragraphs from here on.
  final from = start == 0 ? 0 : old.lastIndexOf('\n', start - 1) + 1;
  final end = old.indexOf('\n', oldEnd);
  final now = next.indexOf('\n', start + inserted.length);
  final before = old.substring(from, end < 0 ? old.length : end).split('\n');
  final after = next.substring(from, now < 0 ? next.length : now).split('\n');
  var line = 0, column = offset - from;
  while (column > before[line].length) {
    column -= before[line].length + 1;
    line++;
  }
  int place(int line, int column) {
    var at = from;
    for (var i = 0; i < line; i++) {
      at += after[i].length + 1;
    }
    return at + math.min(column, after[line].length);
  }

  for (var up = line; up >= 0; up--) {
    // An empty one is like any other.
    if (before[up].trim().isEmpty && up > 0) continue;
    // The nearest of several that say the same.
    int? found;
    for (final (i, text) in after.indexed) {
      if (text != before[up]) continue;
      if (found == null || (i - up).abs() < (found - up).abs()) found = i;
    }
    if (found == null) continue;
    if (up == line) return place(found, column);
    final below = math.min(found + line - up, after.length - 1);
    return place(below, below == found ? after[found].length : column);
  }
  return start + inserted.length;
}

/// A text as it is set on the page: where its letters stand.
abstract interface class LaidText {
  double get height;

  /// Of one line.
  double get lineHeight;

  /// The upper end of the caret at [position].
  Offset caret(TextPosition position);
  TextPosition at(Offset point);

  /// The line around [position] as it is broken on the page.
  TextRange line(TextPosition position);
  void dispose();
}

/// A text at rest.
class PaintedText implements LaidText {
  PaintedText(this._painter);
  final TextPainter _painter;

  @override
  double get height => _painter.height;
  @override
  double get lineHeight => _painter.preferredLineHeight;
  @override
  Offset caret(TextPosition position) =>
      _painter.getOffsetForCaret(position, Rect.zero);
  @override
  TextPosition at(Offset point) => _painter.getPositionForOffset(point);
  @override
  TextRange line(TextPosition position) => _painter.getLineBoundary(position);
  @override
  void dispose() => _painter.dispose();
}

/// The text of the field as it stands there already: a long one is not laid
/// out once more for every key. [hidden] characters come before it.
class FieldText implements LaidText {
  FieldText(this._field, this.hidden);
  final RenderEditable _field;
  final int hidden;

  TextPosition _shown(TextPosition position) => TextPosition(
    offset: position.offset + hidden,
    affinity: position.affinity,
  );
  int _within(int offset) => math.max(0, offset - hidden);

  @override
  double get height => _field.size.height;
  @override
  double get lineHeight => _field.preferredLineHeight;
  @override
  Offset caret(TextPosition position) {
    final caret = _field.getLocalRectForCaret(_shown(position));
    return Offset(caret.left, caret.center.dy - lineHeight / 2);
  }

  @override
  TextPosition at(Offset point) {
    final to = _field.getPositionForPoint(_field.localToGlobal(point));
    return TextPosition(offset: _within(to.offset), affinity: to.affinity);
  }

  @override
  TextRange line(TextPosition position) {
    final line = _field.getLineAtOffset(_shown(position));
    return TextRange(start: _within(line.start), end: _within(line.end));
  }

  @override
  void dispose() {}
}

import 'dart:math' as math;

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

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (hidden.isEmpty || !text.startsWith(hidden)) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final cut = hidden.length;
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

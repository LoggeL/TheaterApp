import 'package:flutter/material.dart';

import '../../domain/script_source.dart';
import '../desk/writing_desk.dart';
import '../line_look.dart';

/// The one text field of the page, at the place the caret is in. Its key
/// moves it from line to line together with the focus.
class WritingField extends StatelessWidget {
  const WritingField({super.key, required this.desk, this.part, this.kind});
  final WritingDesk desk;

  /// Null while no line is written and the page keeps the field.
  final LinePart? part;
  final BlockKind? kind;

  @override
  Widget build(BuildContext context) {
    final look = ManuscriptStyle.of(context);
    final part = this.part ?? LinePart.text;
    final style = look.style(part, kind);
    final view = MediaQuery.sizeOf(context).height;
    return TextField(
      key: desk.fieldKey,
      controller: desk.text,
      focusNode: desk.field,
      inputFormatters: [desk.formatter],
      style: style,
      strutStyle: ManuscriptLook.strut(style),
      decoration: null,
      maxLines: null,
      keyboardType: TextInputType.multiline,
      textInputAction: TextInputAction.newline,
      textCapitalization: part == LinePart.role
          ? TextCapitalization.characters
          : TextCapitalization.sentences,
      autocorrect: part != LinePart.role,
      enableSuggestions: part != LinePart.role,
      cursorWidth: ManuscriptLook.caretWidth,
      cursorColor: look.scheme.primary,
      scrollPadding: EdgeInsets.fromLTRB(0, 24, 0, view < 500 ? 24 : 96),
      scrollPhysics: const NeverScrollableScrollPhysics(),
      // Buttons beside the page leave the caret where it is.
      onTapOutside: (_) {},
    );
  }
}

/// The field at its place on the page, with a grey hint while it is empty.
class WritingSpot extends StatelessWidget {
  const WritingSpot({
    super.key,
    required this.desk,
    required this.part,
    this.kind,
    required this.hint,
  });
  final WritingDesk desk;
  final LinePart part;
  final BlockKind? kind;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final look = ManuscriptStyle.of(context);
    final style = look.style(part, kind);
    return CompositedTransformTarget(
      link: desk.link,
      child: Stack(
        children: [
          ValueListenableBuilder(
            valueListenable: desk.text,
            builder: (context, _, hint) =>
                desk.text.line.isEmpty ? hint! : const SizedBox.shrink(),
            child: ExcludeSemantics(
              child: IgnorePointer(
                child: Text(
                  hint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textScaler: look.scaler,
                  strutStyle: ManuscriptLook.strut(style),
                  style: style.copyWith(
                    color: look.scheme.onSurfaceVariant.withValues(alpha: .75),
                    fontStyle: FontStyle.normal,
                    fontWeight: part == LinePart.title ? null : FontWeight.w400,
                  ),
                ),
              ),
            ),
          ),
          WritingField(desk: desk, part: part, kind: kind),
        ],
      ),
    );
  }
}

/// A line at rest, set exactly like the field that replaces it.
class RestingText extends StatelessWidget {
  const RestingText(
    this.text, {
    super.key,
    required this.style,
    this.marks = const [],
    this.marked,
  });
  final String text;
  final TextStyle style;

  /// What a search found in [text]; [marked] is the place shown now.
  final List<({int start, int end})> marks;
  final ({int start, int end})? marked;

  static const _found = TextStyle(
    backgroundColor: Color(0xFFFFD289),
    color: Color(0xFF342111),
  );
  static const _shown = TextStyle(
    backgroundColor: Color(0xFFCB4516),
    color: Color(0xFFFFFFFF),
  );

  TextSpan get _span {
    if (marks.isEmpty) return TextSpan(text: text, style: style);
    final spans = <TextSpan>[];
    var at = 0;
    for (final mark in marks) {
      if (mark.start < at || mark.end > text.length) continue;
      if (mark.start > at) {
        spans.add(TextSpan(text: text.substring(at, mark.start)));
      }
      spans.add(
        TextSpan(
          text: text.substring(mark.start, mark.end),
          style: mark == marked ? _shown : _found,
        ),
      );
      at = mark.end;
    }
    spans.add(TextSpan(text: text.substring(at)));
    return TextSpan(style: style, children: spans);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: ManuscriptLook.caretMargin),
    child: RichText(
      text: _span,
      textScaler: ManuscriptStyle.of(context).scaler,
      strutStyle: ManuscriptLook.strut(style),
    ),
  );
}

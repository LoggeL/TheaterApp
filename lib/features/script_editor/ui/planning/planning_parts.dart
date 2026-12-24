import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../shared/widgets.dart';
import '../../domain/planning/source_memo.dart';
import '../../domain/script_editor.dart';
import '../../domain/script_source.dart';

/// Shows what [make] reads out of the script and keeps it up to date. A
/// change of the order, of a scene or role is there at once; text somebody is
/// writing right now follows within a second.
class SourceBuilder<T> extends StatefulWidget {
  const SourceBuilder({
    super.key,
    required this.editor,
    required this.make,
    this.notes = false,
    this.cards = false,
    required this.builder,
  });
  final ScriptEditor editor;

  /// Pure; runs again only after a change.
  final T Function(ScriptSource source) make;

  /// Whether the notes in the margin matter as well.
  final bool notes;

  /// Whether the cards of the story matter as well.
  final bool cards;
  final Widget Function(BuildContext context, T value) builder;

  @override
  State<SourceBuilder<T>> createState() => _SourceBuilderState<T>();
}

class _SourceBuilderState<T> extends State<SourceBuilder<T>> {
  late SourceMemo<T> _memo = _newMemo();
  late T _value = _memo.of(widget.editor.source);

  /// The editor tells of its order and its save state, but not of every
  /// letter, neither here nor from others. Looking costs next to nothing
  /// while nothing has changed.
  Timer? _look;

  @override
  void initState() {
    super.initState();
    _listen(widget);
  }

  SourceMemo<T> _newMemo() =>
      SourceMemo(widget.make, notes: widget.notes, cards: widget.cards);

  void _listen(SourceBuilder<T> widget) {
    widget.editor.structure.addListener(_refresh);
    if (widget.notes) widget.editor.notes.addListener(_refresh);
    if (widget.cards) widget.editor.cards.addListener(_refresh);
  }

  void _leave(SourceBuilder<T> widget) {
    widget.editor.structure.removeListener(_refresh);
    if (widget.notes) widget.editor.notes.removeListener(_refresh);
    if (widget.cards) widget.editor.cards.removeListener(_refresh);
  }

  @override
  void didUpdateWidget(SourceBuilder<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.editor == widget.editor &&
        oldWidget.notes == widget.notes &&
        oldWidget.cards == widget.cards) {
      return;
    }
    _leave(oldWidget);
    _listen(widget);
    _memo = _newMemo();
    _value = _memo.of(widget.editor.source);
  }

  @override
  void dispose() {
    _look?.cancel();
    _leave(widget);
    super.dispose();
  }

  /// Whether the page is in front; the editor keeps the others behind it,
  /// where they rest and catch up when they are called.
  bool _shown = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shown = TickerMode.valuesOf(context).enabled;
    if (!_shown) {
      _look?.cancel();
      _look = null;
      return;
    }
    _value = _memo.of(widget.editor.source);
    _look ??= Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
  }

  void _refresh() {
    if (!_shown) return;
    final value = _memo.of(widget.editor.source);
    if (!identical(value, _value)) setState(() => _value = value);
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _value);
}

/// Text written right where it stands: it looks like text until the caret is
/// in it. Every change goes to [onChanged] at once; a [value] changed
/// elsewhere (undo, somebody else) shows up in the field.
class InlineField extends StatefulWidget {
  const InlineField({
    super.key,
    required this.value,
    required this.onChanged,
    required this.label,
    this.hint,
    required this.style,
    this.icon,
    this.focusNode,
    this.lines = false,
    this.minLines,
    this.onEnter,
    this.maxLength,
    this.filled = true,
  });
  final String value;
  final ValueChanged<String> onChanged;

  /// Read out; [hint] is seen while the field is empty.
  final String label;
  final String? hint;
  final TextStyle style;
  final IconData? icon;
  final FocusNode? focusNode;

  /// Enter begins a new line instead of [onEnter].
  final bool lines;
  final int? minLines;
  final VoidCallback? onEnter;
  final int? maxLength;

  /// Whether a tone behind it shows where one writes; not where the frame
  /// around it does.
  final bool filled;

  /// Left and right of the text, for aligning it with what is not a field.
  static const inset = 8.0;

  @override
  State<InlineField> createState() => _InlineFieldState();
}

class _InlineFieldState extends State<InlineField> {
  late final _text = TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(InlineField oldWidget) {
    super.didUpdateWidget(oldWidget);
    final value = widget.value;
    // A blank at the end that the script does not keep stays while typing.
    if (value.trim() == _text.text.trim()) return;
    final caret = _text.selection.extentOffset;
    _text.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(
        offset: caret < 0 || caret > value.length ? value.length : caret,
      ),
    );
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const border = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(8)),
      borderSide: BorderSide.none,
      gapPadding: 0,
    );
    final field = TextField(
      controller: _text,
      focusNode: widget.focusNode,
      onChanged: widget.onChanged,
      style: widget.style,
      maxLines: null,
      minLines: widget.minLines,
      maxLength: widget.maxLength,
      buildCounter: nearLimitCounter,
      keyboardType: widget.lines ? TextInputType.multiline : TextInputType.text,
      textInputAction: widget.lines
          ? TextInputAction.newline
          : TextInputAction.next,
      textCapitalization: TextCapitalization.sentences,
      onEditingComplete: widget.lines ? null : widget.onEnter ?? () {},
      decoration: InputDecoration(
        isDense: true,
        hintText: widget.hint,
        hintMaxLines: 3,
        hintStyle: widget.style.copyWith(
          color: scheme.onSurfaceVariant,
          fontWeight: FontWeight.w400,
        ),
        filled: widget.filled,
        fillColor: WidgetStateColor.resolveWith(
          (states) => scheme.onSurface.withValues(
            alpha: states.contains(WidgetState.focused)
                ? .06
                : states.contains(WidgetState.hovered)
                ? .03
                : 0,
          ),
        ),
        hoverColor: Colors.transparent,
        border: border,
        enabledBorder: border,
        focusedBorder: border,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: InlineField.inset,
          vertical: StageSpace.s,
        ),
        prefixIcon: widget.icon == null
            ? null
            : Padding(
                padding: const EdgeInsets.only(left: 8, right: 6),
                child: Icon(
                  widget.icon,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
              ),
        prefixIconConstraints: const BoxConstraints(minHeight: 32),
      ),
    );
    return MergeSemantics(
      child: Semantics(label: widget.label, child: field),
    );
  }
}

/// How far a scene is, in words and colour.
extension SceneStatusLook on SceneStatus {
  String get label => switch (this) {
    SceneStatus.none => 'Ohne Stand',
    SceneStatus.idea => 'Idee',
    SceneStatus.draft => 'Rohfassung',
    SceneStatus.done => 'Fertig',
  };
  Color get color => switch (this) {
    SceneStatus.none => StageTheme.neutralTone.light,
    SceneStatus.idea => StageTheme.violet,
    SceneStatus.draft => StageTheme.amber,
    SceneStatus.done => StageTheme.green,
  };

  /// For bars and dots.
  Color tone(Brightness brightness) => this == SceneStatus.none
      ? StageTheme.neutralTone.of(brightness).withValues(alpha: .5)
      : StageTheme.accentText(color, brightness);
}

/// Tells a screen reader what a key or a drag has done.
void announce(BuildContext context, String message) =>
    SemanticsService.sendAnnouncement(
      View.of(context),
      message,
      Directionality.of(context),
    );

/// The modifier of this keyboard: 'Cmd' on a Mac, 'Strg' elsewhere.
String get commandKey => switch (defaultTargetPlatform) {
  TargetPlatform.macOS || TargetPlatform.iOS => 'Cmd',
  _ => 'Strg',
};

/// Whether hints about keys are of use.
bool get hasKeyboard => switch (defaultTargetPlatform) {
  TargetPlatform.android || TargetPlatform.iOS => false,
  _ => true,
};

final _aside = RegExp(r'\([^()]*\)|\[[^\[\]]*\]');

/// Spoken [text] with the directions in it set apart: '(leise) Komm!'.
TextSpan spokenSpan(String text, {required TextStyle aside}) {
  final spans = <TextSpan>[];
  var from = 0;
  for (final match in _aside.allMatches(text)) {
    if (match.start > from) {
      spans.add(TextSpan(text: text.substring(from, match.start)));
    }
    spans.add(TextSpan(text: match[0], style: aside));
    from = match.end;
  }
  if (from == 0) return TextSpan(text: text);
  spans.add(TextSpan(text: text.substring(from)));
  return TextSpan(children: spans);
}

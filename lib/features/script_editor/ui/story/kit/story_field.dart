import 'package:flutter/material.dart';

import '../../../../../app/theme/stage_tokens.dart';
import '../../../domain/story/story_card.dart';
import '../../../domain/story/story_words.dart';
import '../../planning/planning_parts.dart';
import 'bleed.dart';
import 'story_refs.dart' show AddChip;

/// One field of a sheet to write on: a small caption, and below it text like
/// any other. Ground and frame appear with the mouse or the caret.
///
/// Its text begins exactly at the left edge of its place; the ground reaches
/// 8 beyond, so a card needs at least that much padding.
class StoryField extends StatefulWidget {
  const StoryField(
    this.field, {
    super.key,
    this.kind,
    required this.value,
    required this.onChanged,
    this.hint,
    this.label,
    this.about,
    this.caption = true,
    this.style,
    this.minLines,
    this.maxLength,
    this.focusNode,
    this.onEnter,
  });

  /// A text or line of [cardFields]: gives the caption, the limit, and
  /// whether Enter begins a new line.
  final String field;

  /// Finds the caption: a „Name“ or a „Titel“.
  final CardKind? kind;

  /// What the card says; shows up in the field when it changes elsewhere.
  final String value;

  /// Gets every change at once.
  final ValueChanged<String> onChanged;

  /// Seen while the field is empty, best as a question.
  final String? hint;

  /// Instead of the caption from `story_words.dart`.
  final String? label;

  /// Read out behind the caption, where several sheets stand together.
  final String? about;

  /// Without it the caption is only read out.
  final bool caption;
  final TextStyle? style;
  final int? minLines;

  /// Instead of the limit of the field, e.g. 5000 for the text of a role.
  final int? maxLength;
  final FocusNode? focusNode;

  /// Enter in a field of one line; goes to the next field when not set.
  final VoidCallback? onEnter;

  /// The look of what is written, without a colour.
  static final textStyle = StageText.row.copyWith(
    height: 1.5,
    fontWeight: FontWeight.w400,
  );

  /// The look of a caption, for what is no field but stands among them.
  static final captionStyle = StageText.small.copyWith(
    fontWeight: FontWeight.w500,
  );

  @override
  State<StoryField> createState() => _StoryFieldState();
}

class _StoryFieldState extends State<StoryField> {
  FocusNode? _own;
  FocusNode get _focus =>
      widget.focusNode ?? (_own ??= FocusNode(debugLabel: widget.field));

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final caption = widget.label ?? cardFieldLabel(widget.field, widget.kind);
    final lines = cardFields[widget.field] == CardFieldKind.text;
    final style = widget.style ?? StoryField.textStyle;
    final field = FieldFrame(
      focus: _focus,
      child: InlineField(
        value: widget.value,
        onChanged: widget.onChanged,
        label: [caption, ?widget.about].join(', '),
        // Beside a text it would only take up its lines.
        hint: widget.value.isEmpty ? widget.hint : null,
        style: style.copyWith(color: style.color ?? scheme.onSurface),
        focusNode: _focus,
        lines: lines,
        minLines: widget.minLines,
        maxLength: widget.maxLength ?? cardFieldLimit(widget.field),
        onEnter: widget.onEnter ?? () => FocusScope.of(context).nextFocus(),
      ),
    );
    if (!widget.caption) return field;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The field says it itself.
        ExcludeSemantics(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _focus.requestFocus(),
            child: ListenableBuilder(
              listenable: _focus,
              builder: (context, _) => Text(
                caption,
                style: StoryField.captionStyle.copyWith(
                  color: _focus.hasFocus
                      ? scheme.primary
                      : scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
        field,
      ],
    );
  }
}

/// Sets an [InlineField] so that its text, not its ground, keeps to the edge,
/// and frames it while the caret is in it.
class FieldFrame extends StatelessWidget {
  const FieldFrame({super.key, required this.focus, required this.child});

  /// The one of [child].
  final FocusNode focus;
  final Widget child;

  @override
  Widget build(BuildContext context) => Bleed(
    by: const EdgeInsets.symmetric(horizontal: InlineField.inset),
    child: ListenableBuilder(
      listenable: focus,
      builder: (context, child) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: focus.hasFocus
                ? Theme.of(context).colorScheme.primary.withValues(alpha: .55)
                : Colors.transparent,
          ),
        ),
        child: child,
      ),
      child: child,
    ),
  );
}

/// What the sheet of a scene asks, wherever it is filled in.
const sceneQuestions = {
  'goal': 'Wer will hier was?',
  'conflict': 'Wer oder was steht im Weg?',
  'turn': 'Wo kippt es?',
  'outcome': 'Wie geht es aus?',
};

/// The fields of a sheet that do not push themselves forward: only those
/// with text are shown, the others wait as small chips, „+ Geheimnis“, and
/// open with the caret in them. One that was opened stays until the page is
/// left, also when nothing is written.
///
/// Give it a key with the id of the card where another card can take its
/// place.
class QuietFields extends StatefulWidget {
  const QuietFields({
    super.key,
    required this.hints,
    required this.valueOf,
    required this.onChanged,
    this.kind,
    this.always = const {},
    this.about,
    this.maxLengths = const {},
  });

  /// The fields in their order, each with the question it answers.
  final Map<String, String> hints;

  /// What the card says, e.g. `(field) => figure[field]`.
  final String Function(String field) valueOf;
  final void Function(String field, String text) onChanged;
  final CardKind? kind;

  /// Shown from the beginning, also without text.
  final Set<String> always;

  /// See [StoryField.about] and [StoryField.maxLength].
  final String? about;
  final Map<String, int> maxLengths;

  @override
  State<QuietFields> createState() => _QuietFieldsState();
}

class _QuietFieldsState extends State<QuietFields> {
  final _nodes = <String, FocusNode>{};

  /// Opened here, or written in: these stay although they are empty.
  final _open = <String>{};

  /// From this width on two short fields share a line.
  static const _pair = 420.0;

  @override
  void dispose() {
    for (final node in _nodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  FocusNode _nodeOf(String field) => _nodes[field] ??= () {
    final node = FocusNode(debugLabel: field);
    return node..addListener(() {
      if (node.hasFocus) _open.add(field);
    });
  }();

  void _add(String field) {
    setState(() => _open.add(field));
    _nodeOf(field).requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final shown = <String>[], waiting = <String>[];
    for (final field in widget.hints.keys) {
      (widget.always.contains(field) ||
                  _open.contains(field) ||
                  widget.valueOf(field).isNotEmpty
              ? shown
              : waiting)
          .add(field);
    }
    final large = StageText.isLarge(context);
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final half = !large && width >= _pair
            ? (width - StageSpace.xl) / 2
            : width;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // One flat list: a field keeps its caret when others come and go.
            Wrap(
              spacing: StageSpace.xl,
              runSpacing: StageSpace.s,
              children: [
                for (final field in shown)
                  SizedBox(
                    key: ValueKey(field),
                    width: cardFields[field] == CardFieldKind.line
                        ? half
                        : width,
                    child: StoryField(
                      field,
                      kind: widget.kind,
                      value: widget.valueOf(field),
                      hint: widget.hints[field],
                      about: widget.about,
                      maxLength: widget.maxLengths[field],
                      focusNode: _nodeOf(field),
                      onChanged: (text) => widget.onChanged(field, text),
                    ),
                  ),
              ],
            ),
            if (waiting.isNotEmpty) ...[
              if (shown.isNotEmpty) const SizedBox(height: StageSpace.xs),
              Wrap(
                spacing: StageSpace.s,
                children: [
                  for (final field in waiting)
                    AddChip(
                      cardFieldLabel(field, widget.kind),
                      key: ValueKey('add-$field'),
                      said: '${cardFieldLabel(field, widget.kind)} hinzufügen',
                      tooltip: widget.hints[field],
                      onTap: () => _add(field),
                    ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

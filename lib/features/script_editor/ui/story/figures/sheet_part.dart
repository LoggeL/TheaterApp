import '../kit/bleed.dart';
import '../kit/kit.dart';
import 'package:flutter/material.dart';

/// A part of the sheet: in the margin what it is about, beside it what has
/// been written. Without room for a margin the word goes above.
class SheetPart extends StatelessWidget {
  const SheetPart(
    this.title, {
    super.key,
    this.count = 0,
    this.top = StageSpace.l,
    required this.children,
  });
  final String title;

  /// Behind the title, unless it is 0.
  final int count;
  final double top;
  final List<Widget> children;

  static const margin = 120.0;

  /// Whether a sheet of this [width] has a margin.
  static bool hasMargin(BuildContext context, double width) =>
      width >= 560 && !StageText.isLarge(context);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Above the fields it has to stand out from their captions.
    Widget head(bool beside) => Semantics(
      header: true,
      child: Text.rich(
        TextSpan(
          text: title,
          children: [
            if (count > 0)
              TextSpan(
                text: ' $count',
                style: TextStyle(
                  fontWeight: FontWeight.w400,
                  color: scheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
        style: beside
            ? StageText.chip.copyWith(color: scheme.onSurfaceVariant)
            : StageText.section.copyWith(color: scheme.onSurface),
      ),
    );
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final beside = hasMargin(context, box.maxWidth);
        return Padding(
          padding: EdgeInsets.only(
            top: top + (beside || top == 0 ? 0 : StageSpace.s),
          ),
          // The same widgets either way, so that a field keeps its caret when
          // the window gets narrower.
          child: Flex(
            direction: beside ? Axis.horizontal : Axis.vertical,
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: beside
                ? CrossAxisAlignment.baseline
                : CrossAxisAlignment.stretch,
            textBaseline: TextBaseline.alphabetic,
            children: [
              SizedBox(
                width: beside ? margin : null,
                child: Padding(
                  padding: EdgeInsets.only(
                    right: beside ? StageSpace.m : 0,
                    bottom: beside ? 0 : StageSpace.xs,
                  ),
                  child: head(beside),
                ),
              ),
              Flexible(
                flex: beside ? 1 : 0,
                fit: beside ? FlexFit.tight : FlexFit.loose,
                child: body,
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A field beside the sheet: of a role, or of a relation.
class SideField {
  const SideField(
    this.field, {
    required this.label,
    required this.add,
    required this.hint,
    required this.value,
    required this.onChanged,
    this.maxLength,
  });
  final String field, label, hint, value;

  /// On the chip that opens it.
  final String add;
  final ValueChanged<String> onChanged;
  final int? maxLength;
}

/// What [QuietFields] is for a card, for fields with words of their own: two
/// share a line where there is room, and the empty ones wait as chips.
class SideFields extends StatefulWidget {
  const SideFields(this.fields, {super.key});
  final List<SideField> fields;

  @override
  State<SideFields> createState() => _SideFieldsState();
}

class _SideFieldsState extends State<SideFields> {
  final _nodes = <String, FocusNode>{};
  final _open = <String>{};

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

  bool _shows(SideField field) =>
      field.value.isNotEmpty || _open.contains(field.field);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final width = box.maxWidth;
      final half = !StageText.isLarge(context) && width >= 420
          ? (width - StageSpace.xl) / 2
          : width;
      final waiting = widget.fields.where((f) => !_shows(f)).toList();
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: StageSpace.xl,
            runSpacing: StageSpace.s,
            children: [
              for (final field in widget.fields)
                if (_shows(field))
                  SizedBox(
                    key: ValueKey(field.field),
                    width: half,
                    child: StoryField(
                      field.field,
                      label: field.label,
                      value: field.value,
                      hint: field.hint,
                      maxLength: field.maxLength,
                      focusNode: _nodeOf(field.field),
                      onChanged: field.onChanged,
                    ),
                  ),
            ],
          ),
          if (waiting.isNotEmpty)
            Wrap(
              spacing: StageSpace.s,
              children: [
                for (final field in waiting)
                  AddChip(
                    field.add,
                    key: ValueKey('add-${field.field}'),
                    said: '${field.add} hinzufügen',
                    onTap: () {
                      setState(() => _open.add(field.field));
                      _nodeOf(field.field).requestFocus();
                    },
                  ),
              ],
            ),
        ],
      );
    },
  );
}

/// Something that belongs to the character and stands elsewhere: one tap
/// leads there. Its text keeps to the edge, only the ground reaches beyond.
class TieRow extends StatelessWidget {
  const TieRow({
    super.key,
    required this.mark,
    required this.title,
    this.note = '',
    this.strong = false,
    this.onTap,
    this.trailing,
  });
  final Widget mark;
  final String title, note;
  final bool strong;
  final VoidCallback? onTap;
  final Widget? trailing;

  static const _edge = StageSpace.s;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final row = MergeSemantics(
      child: Semantics(
        button: onTap != null,
        child: InkWell(
          borderRadius: StageRadius.controlAll,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: _edge,
                vertical: 6,
              ),
              child: Row(
                children: [
                  SizedBox(width: 18, child: Center(child: mark)),
                  const SizedBox(width: StageSpace.s),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: StageText.row.copyWith(
                            fontSize: 15,
                            fontWeight: strong
                                ? FontWeight.w700
                                : FontWeight.w400,
                            color: scheme.onSurface,
                          ),
                        ),
                        if (note.isNotEmpty)
                          Text(
                            note,
                            maxLines: StageText.isLarge(context) ? null : 2,
                            overflow: StageText.isLarge(context)
                                ? null
                                : TextOverflow.ellipsis,
                            style: StageText.note.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return Bleed(
      by: const EdgeInsets.symmetric(horizontal: _edge),
      child: trailing == null
          ? row
          : Row(
              children: [
                Expanded(child: row),
                trailing!,
              ],
            ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../../../../shared/layout/breakpoints.dart';
import '../../../../../shared/widgets.dart';
import '../../planning/planning_parts.dart';
import 'choice_menu.dart';
import 'more_menu.dart';
import 'story_color.dart';
import 'story_field.dart';

/// The scrolling body of a sheet: one column no wider than one can read, with
/// the margins of a page. What is out of sight is not built.
class StoryScroll extends StatelessWidget {
  const StoryScroll({
    super.key,
    required this.children,
    this.controller,
    this.maxWidth = Breakpoints.readableWidth,
  });
  final List<Widget> children;
  final ScrollController? controller;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final least = StageSpace.pageForWidth(box.maxWidth);
      final side = (box.maxWidth - maxWidth) / 2;
      return ListView(
        controller: controller,
        // A field that is scrolled to does not end at the very edge.
        padding: EdgeInsets.fromLTRB(
          side > least ? side : least,
          StageSpace.l,
          side > least ? side : least,
          StageSpace.xxl * 2,
        ),
        children: children,
      );
    },
  );
}

/// The head of a sheet: its name, written on right here, what it is above it,
/// and what can be done with it on the right.
class StoryPageHead extends StatelessWidget {
  const StoryPageHead({
    super.key,
    required this.title,
    this.onTitle,
    this.titleHint = 'Titel',
    this.titleFocus,
    this.onEnter,
    this.maxLength = 300,
    this.eyebrow,
    this.mark,
    this.actions = const [],
    this.below,
  });
  final String title;

  /// Gets every change at once; without it the title only stands there.
  final ValueChanged<String>? onTitle;

  /// Also what a screen reader calls the field: „Name der Figur“.
  final String titleHint;

  /// To begin with the title right after adding something.
  final FocusNode? titleFocus;
  final VoidCallback? onEnter;

  /// 120 for the name of a role.
  final int maxLength;

  /// What this is, small above the title: „Strang“.
  final String? eyebrow;

  /// Before the title, e.g. a picture.
  final Widget? mark;

  /// Buttons of 44, usually one [MoreMenu]. Everything wider goes [below].
  final List<Widget> actions;

  /// A [Wrap] of [ChoiceMenu]s and a named [ColorMenu], or a line of facts.
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = StageText.detail.copyWith(color: scheme.onSurface);
    return Padding(
      padding: const EdgeInsets.only(bottom: StageSpace.m),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (eyebrow case final eyebrow?)
            Text(
              eyebrow,
              style: StoryField.captionStyle.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (mark case final mark?) ...[
                mark,
                const SizedBox(width: StageSpace.m),
              ],
              Expanded(
                // Large already; grows as little as the title of a page does.
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.34,
                  child: onTitle == null
                      ? Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: StageSpace.s,
                          ),
                          child: Semantics(
                            header: true,
                            child: Text(title, style: style),
                          ),
                        )
                      : _TitleField(head: this, style: style),
                ),
              ),
              if (actions.isNotEmpty) const SizedBox(width: StageSpace.s),
              ...actions,
            ],
          ),
          ?below,
        ],
      ),
    );
  }
}

class _TitleField extends StatefulWidget {
  const _TitleField({required this.head, required this.style});
  final StoryPageHead head;
  final TextStyle style;

  @override
  State<_TitleField> createState() => _TitleFieldState();
}

class _TitleFieldState extends State<_TitleField> {
  FocusNode? _own;
  FocusNode get _focus =>
      widget.head.titleFocus ?? (_own ??= FocusNode(debugLabel: 'title'));

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FieldFrame(
    focus: _focus,
    child: InlineField(
      value: widget.head.title,
      onChanged: widget.head.onTitle!,
      label: widget.head.titleHint,
      hint: widget.head.title.isEmpty ? widget.head.titleHint : null,
      style: widget.style,
      focusNode: _focus,
      maxLength: widget.head.maxLength,
      onEnter: widget.head.onEnter ?? () => FocusScope.of(context).nextFocus(),
    ),
  );
}

/// A quiet part of a page: a heading, how many there are, at most one link or
/// button beside it, and what belongs to it.
class StorySection extends StatelessWidget {
  const StorySection(
    this.title, {
    super.key,
    this.count,
    this.note,
    this.action,
    this.onAction,
    this.trailing,
    this.top = StageSpace.xl,
    this.children = const [],
  });
  final String title;
  final int? count;

  /// One line that says what this is for.
  final String? note;

  /// A link in words; [trailing] is any other widget in its place.
  final String? action;
  final VoidCallback? onAction;
  final Widget? trailing;

  /// Space above; 0 for the first of a page.
  final double top;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionHead(
        title,
        count: count,
        action: action,
        onAction: onAction,
        trailing: trailing,
        top: top,
      ),
      if (note case final note?)
        Padding(
          padding: const EdgeInsets.only(bottom: StageSpace.m),
          child: Text(
            note,
            style: StageText.note.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ...children,
    ],
  );
}

/// The keys that help most on a page, below its head. All others are listed
/// under „Tasten“.
class KeyHint extends StatelessWidget {
  const KeyHint(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) =>
      !hasKeyboard ||
          MediaQuery.sizeOf(context).width < Breakpoints.compact ||
          StageText.isLarge(context)
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: StageSpace.xs),
          child: Text(
            text,
            style: StageText.note.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        );
}

/// Where there is nothing yet: one sentence that invites, and one thing to
/// do. In the middle of a page, or among other content as high as it is.
class StoryEmpty extends StatelessWidget {
  const StoryEmpty({
    super.key,
    required this.icon,
    required this.text,
    this.action,
    this.onAction,
  });
  final IconData icon;

  /// One sentence; it may be a question.
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final content = Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.all(StageSpace.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 32, color: scheme.primary),
              const SizedBox(height: StageSpace.m),
              WholeText(
                text,
                textAlign: TextAlign.center,
                style: StoryField.textStyle.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (action case final action?) ...[
                const SizedBox(height: StageSpace.l),
                OutlinedButton(
                  onPressed: onAction,
                  child: Text(action, textAlign: TextAlign.center),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, box) => box.hasBoundedHeight
          ? Center(child: SingleChildScrollView(child: content))
          : content,
    );
  }
}

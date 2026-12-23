import 'package:flutter/material.dart';

import '../../app/theme/stage_theme.dart';
import '../../app/theme/stage_tokens.dart';
import 'whole_words.dart';

enum NoticeTone {
  /// Something for the member to do or know.
  accent,

  /// Something is off: called off, failed.
  error,

  /// A quiet state such as "Stand von 18:42".
  neutral,
}

/// One hint with at most one action: the whole bar ([onTap], shows a
/// chevron) or a text button ([actionLabel] with [onAction]).
class NoticeBar extends StatelessWidget {
  const NoticeBar(
    this.text, {
    super.key,
    this.detail,
    this.icon,
    this.tone = NoticeTone.accent,
    this.onTap,
    this.actionLabel,
    this.onAction,
  }) : assert(
         onTap == null || actionLabel == null,
         'A notice has one action at most.',
       );
  final String text;
  final String? detail;
  final IconData? icon;
  final NoticeTone tone;
  final VoidCallback? onTap;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Fill and text colour of [tone].
  static ({Color fill, Color foreground}) colors(
    NoticeTone tone,
    Brightness brightness,
  ) => switch (tone) {
    NoticeTone.accent => (
      fill: StageTheme.selectedTint(brightness),
      foreground: brightness == Brightness.dark
          ? const Color(0xFFF2F3ED)
          : StageTheme.ink,
    ),
    NoticeTone.error => StageTheme.tintedLabel(
      StageTheme.redTone.of(brightness),
      brightness,
    ),
    NoticeTone.neutral => StageTheme.tintedLabel(
      StageTheme.neutralTone.of(brightness),
      brightness,
    ),
  };

  @override
  Widget build(BuildContext context) {
    final (:fill, :foreground) = colors(tone, Theme.of(context).brightness);
    final button = actionLabel == null
        ? null
        : TextButton(
            style: TextButton.styleFrom(
              foregroundColor: foreground,
              minimumSize: const Size(44, 44),
              padding: const EdgeInsets.symmetric(horizontal: StageSpace.m),
            ),
            onPressed: onAction,
            child: Text(actionLabel!),
          );
    final stacked = button != null && StageText.isLarge(context);
    final row = Padding(
      padding: EdgeInsets.fromLTRB(
        StageSpace.m,
        button == null ? 10 : 2,
        button == null ? StageSpace.m : StageSpace.xs,
        button == null ? 10 : 2,
      ),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 20, color: foreground),
            const SizedBox(width: StageSpace.m),
          ],
          Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: button == null ? 0 : 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  WholeText(
                    text,
                    style: StageText.button.copyWith(
                      color: foreground,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (detail != null)
                    WholeText(
                      detail!,
                      style: StageText.note.copyWith(color: foreground),
                    ),
                  if (stacked) button,
                ],
              ),
            ),
          ),
          if (button != null && !stacked) button,
          if (onTap != null) Icon(Icons.chevron_right, color: foreground),
        ],
      ),
    );
    return Material(
      color: fill,
      borderRadius: StageRadius.controlAll,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Align(
          heightFactor: 1,
          child: onTap == null
              ? Semantics(container: true, child: row)
              : Semantics(
                  container: true,
                  button: true,
                  child: InkWell(
                    borderRadius: StageRadius.controlAll,
                    onTap: onTap,
                    child: row,
                  ),
                ),
        ),
      ),
    );
  }
}

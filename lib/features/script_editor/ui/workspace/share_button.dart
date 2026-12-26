import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/widgets/whole_words.dart';
import '../actions/line_actions.dart';
import '../panels/panel_parts.dart';

/// „Freigeben“: the one button that lets others read, for whoever the play
/// belongs to. It opens the [ways] there are; each says who reads what
/// afterwards.
class ShareButton extends StatelessWidget {
  const ShareButton({
    super.key,
    required this.ways,
    this.enabled = true,
    this.touch = false,
    this.compact = false,
    this.worded = true,
  });
  final List<DeskAction> Function() ways;
  final bool enabled;

  /// The ways come as a sheet from below, for the finger.
  final bool touch;

  /// Beside the title of a phone; there only its sign fits unless [worded].
  final bool compact, worded;

  static const label = 'Freigeben';
  static const _compactPadding = StageSpace.m;

  /// How wide the word is on a phone.
  static double compactWidth(BuildContext context) =>
      MediaQuery.textScalerOf(
        context,
      ).scale(WholeWords.lineWidth(context, label, StageText.chip)) +
      2 * _compactPadding;

  @override
  Widget build(BuildContext context) => MoreButton(
    title: label,
    touch: touch,
    actions: ways,
    fromEnd: true,
    button: (focus, open) {
      final onPressed = enabled ? open : null;
      if (!worded) {
        return IconButton.filled(
          focusNode: focus,
          tooltip: label,
          onPressed: onPressed,
          icon: Icon(Icons.adaptive.share_rounded, size: 20),
        );
      }
      return FilledButton(
        focusNode: focus,
        style: FilledButton.styleFrom(
          minimumSize: Size(0, compact ? 40 : 44),
          padding: EdgeInsets.symmetric(
            horizontal: compact ? _compactPadding : StageSpace.l,
          ),
          textStyle: compact
              ? Theme.of(context).textTheme.labelLarge!.merge(StageText.chip)
              : null,
        ),
        onPressed: onPressed,
        child: const Text(label, maxLines: 1, softWrap: false),
      );
    },
  );
}

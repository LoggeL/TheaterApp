import 'package:flutter/material.dart';

import '../../app/theme/stage_theme.dart';
import '../../app/theme/stage_tokens.dart';

class StatePill extends StatelessWidget {
  const StatePill(
    this.label, {
    super.key,
    this.color = StageTheme.green,
    this.icon,
  });
  final String label;
  final Color color;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    // Brand accents switch to their text tone, any other colour is shifted
    // until the label reaches WCAG AA (4.5:1) on its tint.
    final (:fill, :foreground) = StageTheme.tintedLabel(
      color,
      Theme.of(context).brightness,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: StageRadius.controlAll,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: foreground),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              style: StageText.small.copyWith(color: foreground),
            ),
          ),
        ],
      ),
    );
  }
}

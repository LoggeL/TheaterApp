import 'package:flutter/material.dart';

import '../../app/theme/stage_tokens.dart';
import 'row_sheet.dart';
import 'whole_words.dart';

/// Stands in for a page or list without any content: a small icon, a title,
/// one sentence and at most one action. Next to other content use [EmptyRow].
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message = '',
    this.action,
  });
  final IconData icon;
  final String title, message;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(
        vertical: StageSpace.xxl,
        horizontal: StageSpace.l,
      ),
      child: Column(
        children: [
          IconBlock(icon, size: 48),
          const SizedBox(height: StageSpace.m),
          WholeText(
            title,
            style: StageText.section.copyWith(color: scheme.onSurface),
            textAlign: TextAlign.center,
          ),
          if (message.isNotEmpty) ...[
            const SizedBox(height: StageSpace.xs),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
          if (action != null) ...[
            const SizedBox(height: StageSpace.l),
            action!,
          ],
        ],
      ),
    );
  }
}

/// One grey line for an empty section of a page that shows other content,
/// e.g. "Alles erledigt. Vorhang auf."
class EmptyRow extends StatelessWidget {
  const EmptyRow(this.text, {super.key, this.icon, this.iconColor});
  final String text;
  final IconData? icon;
  final Color? iconColor;
  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: 2,
          vertical: StageSpace.s,
        ),
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 20, color: iconColor ?? muted),
              const SizedBox(width: StageSpace.s),
            ],
            Expanded(
              child: Text(
                text,
                style: StageText.note.copyWith(fontSize: 15, color: muted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

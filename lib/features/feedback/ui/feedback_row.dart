import 'package:flutter/material.dart';

import '../../../shared/widgets.dart';
import '../domain/feedback_ticket.dart';
import 'feedback_category_icon.dart';
import 'feedback_pills.dart';

/// One feedback in a list, for its author and for the admins alike: the kind
/// as an icon, the first words, what was said last and the state.
class FeedbackRow extends StatelessWidget {
  const FeedbackRow({
    super.key,
    required this.ticket,
    required this.strong,
    this.quote,
    required this.lines,
    required this.pills,
    required this.onTap,
  });
  final FeedbackTicket ticket;

  /// Whether the feedback asks for something from the viewer.
  final bool strong;

  /// The latest message of the other side.
  final String? quote;
  final List<String> lines;
  final List<Widget> pills;
  final VoidCallback onTap;

  /// Rows do not cut titles at large text sizes, so a long message is cut
  /// here.
  static String _excerpt(String text) =>
      text.length <= 120 ? text : '${text.substring(0, 120).trimRight()} …';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    return SheetRow(
      leading: IconBlock(
        feedbackCategoryIcon(ticket.category),
        color: feedbackCategoryColor(context, ticket.category),
      ),
      title: _excerpt(ticket.message),
      titleMaxLines: 3,
      strong: strong,
      subtitleWidget: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (quote != null)
            Text(
              quote!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: muted.copyWith(color: scheme.onSurface),
            ),
          for (final line in lines) Text(line, style: muted),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: StageSpace.xs),
            child: Wrap(
              spacing: StageSpace.s,
              runSpacing: StageSpace.xs,
              children: pills,
            ),
          ),
        ],
      ),
      onTap: onTap,
    );
  }
}

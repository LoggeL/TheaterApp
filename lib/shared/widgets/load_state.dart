import 'package:flutter/material.dart';

import '../../app/theme/stage_tokens.dart';
import 'empty_state.dart';
import 'row_sheet.dart';

/// Stands in for rows that are still loading: a sheet with still grey bars
/// in the height of the real rows. No spinner and no shimmer, so waiting
/// costs no frames.
class LoadingRows extends StatelessWidget {
  const LoadingRows({super.key, this.count = 4, this.leading = true});
  final int count;

  /// Whether the awaited rows start with an icon or date.
  final bool leading;

  static const double _rowHeight = 64;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      label: 'Wird geladen',
      child: CustomPaint(
        size: Size(double.infinity, _rowHeight * count),
        painter: _RowsPainter(
          count: count,
          leading: leading,
          sheet: theme.cardTheme.color ?? theme.colorScheme.surface,
          bar: theme.colorScheme.onSurface.withValues(alpha: .08),
        ),
      ),
    );
  }
}

class _RowsPainter extends CustomPainter {
  const _RowsPainter({
    required this.count,
    required this.leading,
    required this.sheet,
    required this.bar,
  });
  final int count;
  final bool leading;
  final Color sheet, bar;

  @override
  void paint(Canvas canvas, Size size) {
    const corner = Radius.circular(StageRadius.sheet);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, corner),
      Paint()..color = sheet,
    );
    final paint = Paint()..color = bar;
    final left = SheetRow.textEdge(leading: leading);
    final room = size.width - left - StageSpace.l;
    if (room <= 0) return;
    void block(
      double x,
      double y,
      double width,
      double height,
      double radius,
    ) => canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, width, height),
        Radius.circular(radius),
      ),
      paint,
    );
    for (var i = 0; i < count; i++) {
      final top = i * LoadingRows._rowHeight;
      if (leading) {
        block(StageSpace.m, top + 10, 44, 44, StageRadius.control);
      }
      block(left, top + 18, room * (i.isEven ? .62 : .48), 12, 6);
      block(left, top + 38, room * (i.isEven ? .4 : .55), 9, 4.5);
    }
  }

  @override
  bool shouldRepaint(_RowsPainter oldDelegate) =>
      count != oldDelegate.count ||
      leading != oldDelegate.leading ||
      sheet != oldDelegate.sheet ||
      bar != oldDelegate.bar;
}

/// Stands in for content that could not be loaded. For a hint above content
/// that is still shown use a `NoticeBar` with an action instead.
class LoadError extends StatelessWidget {
  const LoadError({
    super.key,
    this.title = 'Das hat nicht geklappt.',
    required this.message,
    required this.onRetry,
  });
  final String title;

  /// Readable for members, e.g. from `userMessage`.
  final String message;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) => EmptyState(
    icon: Icons.cloud_off_outlined,
    title: title,
    message: message,
    action: FilledButton(
      onPressed: onRetry,
      child: const Text('Erneut versuchen'),
    ),
  );
}

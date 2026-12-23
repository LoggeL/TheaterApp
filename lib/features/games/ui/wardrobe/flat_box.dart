import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';

/// A surface with an outline: one filled round shape on another. A border
/// drawn as a ring, a stroke or a clip would each be a drawing of its own
/// for the graphics card; the wardrobe's boxes, chips and cards share one.
class FlatBox extends StatelessWidget {
  const FlatBox({
    super.key,
    required this.color,
    this.border,
    this.borderWidth = 1,
    this.radius = StageRadius.control,
    this.child,
  });

  /// Opaque where there is a [border], which would shine through.
  final Color color;
  final Color? border;
  final double borderWidth, radius;
  final Widget? child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _FlatBoxPainter(color, border, borderWidth, radius),
    child: child,
  );
}

class _FlatBoxPainter extends CustomPainter {
  _FlatBoxPainter(this.color, this.border, this.width, this.radius);
  final Color color;
  final Color? border;
  final double width, radius;
  static final _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    var rect = Offset.zero & size;
    var r = radius;
    if (border case final border?) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(r)),
        _paint..color = border,
      );
      rect = rect.deflate(width);
      r -= width;
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(r)),
      _paint..color = color,
    );
  }

  @override
  bool shouldRepaint(_FlatBoxPainter old) =>
      old.color != color ||
      old.border != border ||
      old.width != width ||
      old.radius != radius;
}

/// The colours of something that can be chosen: the shared filter chips'.
({Color fill, Color? border}) choiceColors(
  BuildContext context, {
  required bool selected,
}) {
  final theme = Theme.of(context);
  final base = theme.scaffoldBackgroundColor;
  return selected
      ? (
          fill: Color.alphaBlend(
            StageTheme.selectedTint(theme.brightness),
            base,
          ),
          border: null,
        )
      : (
          fill: theme.cardTheme.color ?? theme.colorScheme.surface,
          border: Color.alphaBlend(theme.colorScheme.outlineVariant, base),
        );
}

/// A tap on a [FlatBox]: no ripple, which would be cut to its shape.
class FlatTap extends StatelessWidget {
  const FlatTap({
    super.key,
    required this.onTap,
    required this.child,
    this.radius = StageRadius.control,
  });
  final VoidCallback? onTap;
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: InkWell(
      borderRadius: BorderRadius.circular(radius),
      splashFactory: NoSplash.splashFactory,
      onTap: onTap,
      child: child,
    ),
  );
}

/// A chip of the wardrobe's filters. It looks like the shared ones.
class WardrobeChip extends StatelessWidget {
  const WardrobeChip({
    super.key,
    required this.label,
    required this.onTap,
    this.count,
    this.selected = false,
    this.dot,
    this.removes = false,
  });
  final String label;
  final VoidCallback onTap;

  /// How many items it would show; left out when null or 0.
  final int? count;
  final bool selected;

  /// The colour of a rarity.
  final Color? dot;

  /// A tap takes the filter away: shown by a cross.
  final bool removes;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = choiceColors(context, selected: selected);
    final style = StageText.chip.copyWith(color: scheme.onSurface);
    final n = count ?? 0;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: [
        if (removes) 'Filter $label entfernen' else label,
        if (n > 0) '$n',
      ].join(', '),
      excludeSemantics: true,
      onTap: onTap,
      child: FlatTap(
        onTap: onTap,
        child: Padding(
          // The finger's room above and below the shape.
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: FlatBox(
            color: colors.fill,
            border: colors.border,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 36, minWidth: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: StageSpace.m,
                  vertical: 6,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (dot case final dot?) ...[
                      FlatBox(
                        color: dot,
                        radius: 5,
                        child: const SizedBox.square(dimension: 10),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Flexible(child: Text(label, style: style)),
                    if (n > 0)
                      Text(
                        ' $n',
                        style: style.copyWith(
                          color: selected ? null : scheme.primary,
                        ),
                      ),
                    if (removes) ...[
                      const SizedBox(width: 6),
                      Icon(Icons.close, size: 16, color: scheme.onSurface),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A square button next to the search, with the number of what it holds.
class FlatIconButton extends StatelessWidget {
  const FlatIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.count = 0,
  });
  final IconData icon;

  /// Announced, and shown as a tooltip.
  final String label;
  final VoidCallback? onPressed;
  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = choiceColors(context, selected: false);
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        container: true,
        button: true,
        enabled: onPressed != null,
        label: count > 0 ? '$label, $count aktiv' : label,
        excludeSemantics: true,
        onTap: onPressed,
        child: FlatTap(
          onTap: onPressed,
          child: FlatBox(
            color: colors.fill,
            border: colors.border,
            child: SizedBox.square(
              dimension: 44,
              child: Center(
                child: Badge.count(
                  count: count,
                  isLabelVisible: count > 0,
                  child: Icon(
                    icon,
                    size: 22,
                    color: onPressed == null
                        ? scheme.onSurface.withValues(alpha: .38)
                        : scheme.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

/// A still bar filled to [value] (0 to 1): plain rounded rectangles like the
/// sheets around it, without a clip or an animation.
class ShareBar extends StatelessWidget {
  const ShareBar(this.value, {super.key});
  final double value;

  static const _shape = BorderRadius.all(Radius.circular(3));

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 6,
      width: double.infinity,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.onSurface.withValues(alpha: .1),
          borderRadius: _shape,
        ),
        child: FractionallySizedBox(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: value.clamp(0.0, 1.0),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.primary,
              borderRadius: _shape,
            ),
          ),
        ),
      ),
    );
  }
}

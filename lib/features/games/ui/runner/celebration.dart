import 'dart:math';

import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../stage_runner_look.dart' show paintGlintAt;
import 'menu_parts.dart';

/// The frame of a celebration: what there is to see scrolls, the way on
/// stays below it. Glints fly over it once, along with [burst]; after that
/// nothing moves.
class CelebrationDialog extends StatelessWidget {
  const CelebrationDialog({
    super.key,
    required this.burst,
    required this.glints,
    required this.children,
    required this.primary,
    this.secondary,
  });
  final Animation<double> burst;

  /// The colours of the glints.
  final List<Color> glints;
  final List<Widget> children;

  /// The filled button, and the quiet one beside it (below it where the
  /// room is missing).
  final CelebrationAction primary;
  final CelebrationAction? secondary;

  @override
  Widget build(BuildContext context) => Dialog(
    // Neither shadow nor clip: the barrier sets it off, and the glints keep
    // inside on their own.
    elevation: 0,
    insetPadding: const EdgeInsets.symmetric(
      horizontal: StageSpace.l,
      vertical: StageSpace.xl,
    ),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(painter: _GlintPainter(burst, glints)),
              ),
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    StageSpace.xl,
                    StageSpace.xl,
                    StageSpace.xl,
                    StageSpace.l,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  StageSpace.l,
                  StageSpace.s,
                  StageSpace.l,
                  StageSpace.l,
                ),
                child: _buttons(context),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _buttons(BuildContext context) {
    final next = FilledButton(
      key: primary.key,
      style: RunnerActionBar.primaryStyle,
      onPressed: primary.onPressed,
      child: Text(primary.label, textAlign: TextAlign.center),
    );
    final other = secondary;
    if (other == null) return SizedBox(width: double.infinity, child: next);
    final quiet = TextButton(
      key: other.key,
      style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
      onPressed: other.onPressed,
      child: Text(other.label, textAlign: TextAlign.center),
    );
    return LayoutBuilder(
      builder: (context, constraints) =>
          constraints.maxWidth < 300 || StageText.isLarge(context)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                next,
                const SizedBox(height: StageSpace.xs),
                quiet,
              ],
            )
          : Row(
              children: [
                quiet,
                const SizedBox(width: StageSpace.s),
                Expanded(child: next),
              ],
            ),
    );
  }
}

@immutable
class CelebrationAction {
  const CelebrationAction({
    this.key,
    required this.label,
    required this.onPressed,
  });
  final Key? key;
  final String label;
  final VoidCallback onPressed;
}

/// The headline of a celebration with the line above it.
class CelebrationTitle extends StatelessWidget {
  const CelebrationTitle(this.title, {super.key, this.over});
  final String title;
  final String? over;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (over != null)
          Padding(
            padding: const EdgeInsets.only(bottom: StageSpace.xs),
            child: Text(
              over!,
              textAlign: TextAlign.center,
              style: StageText.button.copyWith(
                color: StageTheme.accentText(
                  StageTheme.orange,
                  theme.brightness,
                ),
              ),
            ),
          ),
        Semantics(
          header: true,
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: StageText.detail.copyWith(
              color: theme.colorScheme.onSurface,
            ),
          ),
        ),
      ],
    );
  }
}

/// Glints flying out of the upper middle once.
class _GlintPainter extends CustomPainter {
  _GlintPainter(this.animation, this.colors) : super(repaint: animation);
  final Animation<double> animation;
  final List<Color> colors;

  static final _paint = Paint();
  static final _glints = () {
    final random = Random(5);
    return [
      for (var i = 0; i < 40; i++)
        () {
          final a = random.nextDouble() * 2 * pi;
          return (
            cos(a),
            sin(a),
            .2 + random.nextDouble() * .6,
            3.0 + random.nextDouble() * 6.0,
          );
        }(),
    ];
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value;
    if (t <= 0 || t >= 1) return;
    final cx = size.width / 2, cy = size.height * .2;
    final shortest = size.shortestSide;
    final dropY = 80 * t * t;
    final alpha = (1 - t) * .9;
    final faded = [for (final c in colors) c.withValues(alpha: alpha)];
    for (var i = 0; i < _glints.length; i++) {
      final (ca, sa, spread, radius) = _glints[i];
      final d = shortest * spread * t;
      final x = cx + ca * d, y = cy + sa * d + dropY;
      // Inside the dialog only, without a clip.
      if (x < radius ||
          y < radius ||
          x > size.width - radius ||
          y > size.height - radius) {
        continue;
      }
      _paint.color = faded[i % faded.length];
      paintGlintAt(canvas, x, y, radius, _paint);
    }
  }

  @override
  bool shouldRepaint(_GlintPainter old) =>
      old.animation != animation || old.colors != colors;
}

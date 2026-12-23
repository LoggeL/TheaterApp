import 'package:flutter/material.dart';

import '../../app/theme/stage_theme.dart';
import '../../app/theme/stage_tokens.dart';
import 'whole_words.dart';

enum SpotlightTone { ink, brown }

/// The one loud element of a page, dark in both themes: the next event or
/// the current play. At most one per page.
///
/// [onTap] covers the head ([eyebrow], [title], [subtitle]) and shows a
/// chevron. [child] holds the answer or buttons, [footer] a closing
/// [SpotlightLink]. [ticket] draws the edge above the footer as a perforation
/// (performances).
class SpotlightCard extends StatelessWidget {
  const SpotlightCard({
    super.key,
    required this.title,
    this.eyebrow,
    this.subtitle,
    this.subtitleIcon,
    this.subtitleIconColor,
    this.titleStyle,
    this.onTap,
    this.child,
    this.footer,
    this.tone = SpotlightTone.ink,
    this.ticket = false,
  });
  final String title;
  final String? eyebrow, subtitle;
  final IconData? subtitleIcon;
  final Color? subtitleIconColor;
  final TextStyle? titleStyle;
  final VoidCallback? onTap;
  final Widget? child, footer;
  final SpotlightTone tone;
  final bool ticket;

  /// Quiet text on the card.
  static const Color muted = Color(0xFFDAE0D9);
  static const Color outline = Color(0x47FFFFFF);

  static Color background(SpotlightTone tone, Brightness brightness) =>
      switch (tone) {
        SpotlightTone.brown => const Color(0xFF3D2B23),
        SpotlightTone.ink when brightness == Brightness.dark => const Color(
          0xFF262E28,
        ),
        SpotlightTone.ink => StageTheme.ink,
      };

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    const corner = Radius.circular(StageRadius.spotlight);
    final headRadius = BorderRadius.vertical(
      top: corner,
      bottom: child == null && footer == null ? corner : Radius.zero,
    );
    final head = Padding(
      padding: EdgeInsets.fromLTRB(
        StageSpace.l,
        StageSpace.l,
        StageSpace.m,
        child == null ? StageSpace.l : StageSpace.m,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (eyebrow != null) ...[
                  Text(
                    eyebrow!,
                    style: StageText.chip.copyWith(
                      color: StageTheme.onInkAccent,
                    ),
                  ),
                  const SizedBox(height: StageSpace.xs),
                ],
                WholeText(
                  title,
                  style: StageText.spotlight
                      .copyWith(color: Colors.white)
                      .merge(titleStyle),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 6),
                  Text.rich(
                    TextSpan(
                      children: [
                        if (subtitleIcon != null)
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Padding(
                              padding: const EdgeInsetsDirectional.only(end: 6),
                              child: Icon(
                                subtitleIcon,
                                size: 16,
                                color: subtitleIconColor ?? muted,
                              ),
                            ),
                          ),
                        TextSpan(text: subtitle),
                      ],
                    ),
                    style: StageText.note.copyWith(color: muted),
                  ),
                ],
              ],
            ),
          ),
          if (onTap != null)
            const Icon(Icons.chevron_right, color: Colors.white),
        ],
      ),
    );
    return Material(
      color: background(tone, Theme.of(context).brightness),
      shape: RoundedRectangleBorder(
        borderRadius: StageRadius.spotlightAll,
        // Alone the dark card would hardly stand out from the dark page.
        side: dark
            ? const BorderSide(color: Color(0x1FFFFFFF))
            : BorderSide.none,
      ),
      child: IconTheme.merge(
        data: const IconThemeData(color: Colors.white),
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: Colors.white),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (onTap == null)
                head
              else
                Semantics(
                  container: true,
                  button: true,
                  child: InkWell(
                    borderRadius: headRadius,
                    onTap: onTap,
                    child: head,
                  ),
                ),
              if (child != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    StageSpace.l,
                    0,
                    StageSpace.l,
                    StageSpace.l,
                  ),
                  child: child,
                ),
              if (footer != null) ...[
                if (ticket)
                  const CustomPaint(
                    painter: _PerforationPainter(),
                    size: Size(double.infinity, 2),
                  )
                else
                  const SizedBox(
                    height: 1,
                    child: ColoredBox(color: Color(0x1FFFFFFF)),
                  ),
                footer!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The closing row of a [SpotlightCard].
class SpotlightLink extends StatelessWidget {
  const SpotlightLink(this.label, {super.key, this.icon, required this.onTap});
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    child: InkWell(
      borderRadius: const BorderRadius.vertical(
        bottom: Radius.circular(StageRadius.spotlight),
      ),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            StageSpace.l,
            StageSpace.m,
            StageSpace.m,
            StageSpace.m,
          ),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 20, color: StageTheme.onInkAccent),
                const SizedBox(width: StageSpace.m),
              ],
              Expanded(
                child: Text(
                  label,
                  style: StageText.button.copyWith(color: Colors.white),
                ),
              ),
              const Icon(Icons.chevron_right, color: Colors.white),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The dashed edge of a ticket.
class _PerforationPainter extends CustomPainter {
  const _PerforationPainter();
  static final _paint = Paint()
    ..color = const Color(0x66FFFFFF)
    ..strokeWidth = 2
    ..strokeCap = StrokeCap.round;

  @override
  void paint(Canvas canvas, Size size) {
    for (var x = 8.0; x < size.width - 8; x += 10) {
      canvas.drawLine(Offset(x, 1), Offset(x + 4, 1), _paint);
    }
  }

  @override
  bool shouldRepaint(_PerforationPainter oldDelegate) => false;
}

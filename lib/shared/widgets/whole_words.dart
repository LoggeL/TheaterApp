import 'dart:math';

import 'package:flutter/material.dart';

import '../../app/theme/stage_tokens.dart';
import '../layout/breakpoints.dart';

/// Keeps the words of [child] in one piece at large text sizes: it is shown
/// in the member's text size, taken back only as far as the longest word of
/// [texts] needs to fit its line.
///
/// Costs nothing at ordinary text sizes. German event titles and names have
/// long words; doubled in size, "Kostümanprobe" is wider than a small phone.
class WholeWords extends StatelessWidget {
  const WholeWords({
    super.key,
    required this.texts,
    this.inset = 0,
    required this.child,
  });

  /// The texts to keep whole, each with its style.
  final List<(String, TextStyle)> texts;

  /// Width that icons, padding and buttons take beside the text.
  final double inset;
  final Widget child;

  static final _separators = RegExp(r'[\s\-–/]+');
  static final _widths = <(String, double?, FontWeight?, double), double>{};

  /// Width of [text] on one line at its original size; the same text is
  /// measured only once.
  static double lineWidth(BuildContext context, String text, TextStyle style) {
    if (_widths.length > 600) _widths.clear();
    final merged = DefaultTextStyle.of(context).style.merge(style);
    // Letter spacing does not grow with the text. Tight spacing is left out,
    // wide spacing counted in full: the measured width holds at every size.
    final spacing = max(0.0, merged.letterSpacing ?? 0);
    return _widths[(text, merged.fontSize, merged.fontWeight, spacing)] ??= () {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: merged.copyWith(letterSpacing: spacing),
        ),
        textDirection: Directionality.of(context),
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }();
  }

  static double _longestWord(
    BuildContext context,
    String text,
    TextStyle style,
  ) {
    var longest = 0.0;
    for (final word in text.split(_separators)) {
      if (word.isEmpty) continue;
      longest = max(longest, lineWidth(context, word, style));
    }
    return longest;
  }

  /// How far text may be enlarged in [width] before a word of [texts]
  /// breaks; never below its original size.
  static double maxScale(
    BuildContext context,
    double width,
    List<(String, TextStyle)> texts,
  ) {
    var scale = double.infinity;
    for (final (text, style) in texts) {
      final longest = _longestWord(context, text, style);
      // A little air for rounding.
      if (longest > 0) scale = min(scale, (width - 1) / longest);
    }
    return scale < 1 ? 1 : scale;
  }

  /// [style] for a single [text] in [width], made smaller only where a word
  /// would break at the member's text size. For texts whose widget cannot be
  /// wrapped on its own.
  static TextStyle fit(
    BuildContext context,
    double width,
    String text,
    TextStyle style,
  ) {
    if (!StageText.isLarge(context)) return style;
    final wanted = MediaQuery.textScalerOf(context).scale(10) / 10;
    final scale = maxScale(context, width, [(text, style)]);
    return scale >= wanted
        ? style
        : style.copyWith(fontSize: style.fontSize! * scale / wanted);
  }

  /// Whether every one of [labels] fits [width] on one line.
  static bool labelsFit(
    BuildContext context,
    double width,
    Iterable<String> labels,
    TextStyle style,
  ) {
    final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
    for (final label in labels) {
      final line = lineWidth(context, label, style);
      if (line * scale > width - 1) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    if (!StageText.isLarge(context)) return child;
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = maxScale(context, constraints.maxWidth - inset, texts);
        return scale.isInfinite
            ? child
            : MediaQuery.withClampedTextScaling(
                maxScaleFactor: scale,
                child: child,
              );
      },
    );
  }
}

/// A heading, often one that members wrote, whose words stay whole at large
/// text sizes; see [WholeWords].
class WholeText extends StatelessWidget {
  const WholeText(this.text, {super.key, required this.style, this.textAlign});
  final String text;
  final TextStyle style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) => WholeWords(
    texts: [(text, style)],
    child: Text(text, style: style, textAlign: textAlign),
  );
}

/// Whether a group of rows leaves out its icons, which only decorate, so
/// that large text keeps the width of a phone for its words.
bool rowsWithoutIcons(BuildContext context) =>
    StageText.isLarge(context) &&
    MediaQuery.sizeOf(context).width < Breakpoints.compact;

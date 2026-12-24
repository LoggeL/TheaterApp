import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../kit/kit.dart';

/// Sizes and type of the grid. How high a card is, is known without building
/// it: so only what is in sight has to be there, and still every row has its
/// place.
class GridMetrics {
  GridMetrics._({
    required this.scaler,
    required this.direction,
    required TextStyle base,
    required this.bold,
  }) : scale = scaler.scale(14) / 14,
       step = _whole(base, StageText.row, 14, 1.35, bold),
       name = _whole(base, StageText.rowStrong, 15, 1.3, bold),
       question = _whole(base, StageText.note, 13, 1.35, bold),
       small = _whole(
         base,
         StageText.small.copyWith(fontWeight: FontWeight.w500),
         12,
         1.25,
         bold,
       );

  static GridMetrics? _last;

  /// The same one until the type changes.
  static GridMetrics of(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final base = Theme.of(context).textTheme.bodyLarge!;
    final bold = MediaQuery.boldTextOf(context);
    final direction = Directionality.of(context);
    final last = _last;
    if (last != null &&
        last.scaler == scaler &&
        last.bold == bold &&
        last.direction == direction &&
        last.step.fontFamily == base.fontFamily) {
      return last;
    }
    return _last = GridMetrics._(
      scaler: scaler,
      direction: direction,
      base: base,
      bold: bold,
    );
  }

  /// Complete, so that a field, a text and what is measured are the same.
  static TextStyle _whole(
    TextStyle base,
    TextStyle style,
    double size,
    double height,
    bool bold,
  ) {
    final whole = base.merge(style).copyWith(fontSize: size, height: height);
    // Without a colour: that is given where it is shown.
    return TextStyle(
      fontFamily: whole.fontFamily,
      fontFamilyFallback: whole.fontFamilyFallback,
      fontSize: whole.fontSize,
      height: whole.height,
      letterSpacing: whole.letterSpacing,
      wordSpacing: whole.wordSpacing,
      fontWeight: bold ? FontWeight.bold : whole.fontWeight,
      textBaseline: whole.textBaseline,
      leadingDistribution: whole.leadingDistribution,
    );
  }

  final TextScaler scaler;
  final TextDirection direction;
  final bool bold;
  final double scale;
  final TextStyle step, name, question, small;

  /// The strands at the left, and a column of steps.
  late final double names = 200 * scale;
  late final double column = 212 * scale;

  /// Around the cards of a cell; the thread of the strand runs above them.
  static const side = 6.0, thread = 12.0, top = 24.0, gap = 6.0, air = 24.0;
  late final double card = column - 2 * side;

  /// The text of a card: behind its check mark.
  static const textLeft = 36.0, textTop = 10.0, _textRight = 13.0;
  late final double _text = card - textLeft - _textRight;

  /// The corner of a card that is kept free for its menu.
  static const _corner = 22.0;
  late final double foot = _lineOf(step);
  late final double _smallLine = _lineOf(small);

  /// The acts above, and the scenes with a title of two lines.
  /// High enough to be hit; the heads below it need less room above them.
  late final double act = math.max(44, _smallLine + 14);
  late final double head = _smallLine + 2 + 2 * _lineOf(question) + 10;
  static const headAir = 10.0, headAirBelowActs = 2.0;
  late final double add = 28 + _lineOf(step);

  double _lineOf(TextStyle style) =>
      scaler.scale(style.fontSize!) * style.height!;

  final _measured =
      <
        (TextStyle, double, String),
        ({double height, double last, int lines})
      >{};

  ({double height, double last, int lines}) _measure(
    TextStyle style,
    double width,
    String text,
  ) {
    final key = (style, width, text);
    if (_measured[key] case final known?) return known;
    if (_measured.length > 3000) _measured.clear();
    final painter = TextPainter(
      // A field keeps the line that has just been begun.
      text: TextSpan(text: text.isEmpty ? ' ' : text, style: style),
      textDirection: direction,
      textScaler: scaler,
      strutStyle: strutOf(style),
    )..layout(maxWidth: width);
    final lines = painter.computeLineMetrics();
    final size = (
      height: painter.height,
      last: lines.isEmpty ? 0.0 : lines.last.width,
      lines: lines.length,
    );
    painter.dispose();
    return _measured[key] = size;
  }

  /// As a text field sets its lines.
  static StrutStyle strutOf(TextStyle style) =>
      StrutStyle.fromTextStyle(style, forceStrutHeight: true);

  /// Whether the last line of a step leaves no room for the menu.
  bool fillsCorner(String text) =>
      _measure(step, _text, text).last > _text - _corner;

  double cardHeight(String text, {required bool hasFoot}) {
    final height = _measure(step, _text, text).height + 2 * textTop;
    final whole = height + (hasFoot || fillsCorner(text) ? foot : 0);
    return whole < 44 ? 44 : whole;
  }

  /// The name of a strand with its question and what there is to say about
  /// it below; each no longer than here.
  static const nameLines = 3, questionLines = 3;
  static const headLeft = 34.0, headRight = 12.0, headTop = 14.0;

  double headHeight(String name, String question) =>
      headTop +
      nameHeight(name) +
      (question.isEmpty
          ? 0
          : 3 + _upTo(this.question, question, questionLines)) +
      5 +
      2 * _smallLine +
      headTop;

  double nameHeight(String text) => _upTo(name, text, nameLines);

  double _upTo(TextStyle style, String text, int most) =>
      _measure(style, names - headLeft - headRight, text).lines.clamp(1, most) *
      _lineOf(style);

  /// A cell with cards of these heights.
  static double cellHeight(Iterable<double> cards) =>
      cards.fold(top, (sum, height) => sum + height + gap) - gap + air;
}

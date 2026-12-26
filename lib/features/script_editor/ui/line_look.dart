import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../app/theme/stage_tokens.dart';
import '../../scripts/domain/cue_category.dart';
import '../domain/script_source.dart';
import 'desk/line_text.dart' show tabbed;

/// The order in which Tab walks through the kinds and the menu lists them.
const lineKinds = [
  BlockKind.dialogue,
  BlockKind.direction,
  BlockKind.lighting,
  BlockKind.audio,
  BlockKind.technical,
  BlockKind.props,
  BlockKind.microphone,
];

/// What a kind of line is called and looks like.
extension BlockKindLook on BlockKind {
  String get label => switch (this) {
    BlockKind.dialogue => 'Text',
    BlockKind.direction => 'Regie',
    BlockKind.lighting => 'Licht',
    BlockKind.audio => 'Ton',
    BlockKind.technical => 'Technik',
    BlockKind.props => 'Requisite',
    BlockKind.microphone => 'Mikrofon',
  };

  /// What the menu says next to the name.
  String get hint => switch (this) {
    BlockKind.dialogue => 'Eine Rolle spricht',
    BlockKind.direction => 'Was auf der Bühne geschieht',
    BlockKind.lighting => 'Lichtwechsel, Blackout',
    BlockKind.audio => 'Einspieler, Musik, Geräusch',
    BlockKind.technical => 'Umbau, Vorhang, Effekt',
    BlockKind.props => 'Was bereitliegen muss',
    BlockKind.microphone => 'Mikrofon ein, aus, Wechsel',
  };

  IconData get icon => this == BlockKind.dialogue
      ? Icons.chat_bubble_outline_rounded
      : cueCategoryInfo(name).icon;

  Color get color => this == BlockKind.dialogue
      ? StageTheme.orange
      : cueCategoryInfo(name).color;

  /// Light, sound and the like: a narrow coloured line.
  bool get isCue => this != BlockKind.dialogue && this != BlockKind.direction;
}

/// Which text of a line is written in.
enum LinePart {
  /// Spoken text, direction or cue.
  text,

  /// The name in front of spoken text.
  role,

  /// The title of a scene.
  title,

  /// All of a scene that is written freely.
  sheet,
}

/// The measures of the manuscript page for one width and text size.
@immutable
class ManuscriptMetrics {
  const ManuscriptMetrics._({
    required this.width,
    required this.stacked,
    required this.margin,
    required this.nameWidth,
    required this.gap,
    required this.textWidth,
    required this.scale,
  });

  /// The page for a column of [width] and text enlarged by [scale].
  factory ManuscriptMetrics.of(double width, double scale) {
    final grown = math.max(1.0, scale);
    if (width < 620 || scale >= 1.3) {
      final least = width < 600 ? StageSpace.l : gutter;
      final text = math.min(width - 2 * least, 640 * grown);
      return ManuscriptMetrics._(
        width: width,
        stacked: true,
        margin: (width - text) / 2,
        nameWidth: text,
        gap: 0,
        textWidth: text,
        scale: scale,
      );
    }
    final name = (width < 760 ? 112 : 136) * grown;
    const gap = 24.0;
    final text = math.min(width - 2 * gutter - name - gap, 600 * grown);
    return ManuscriptMetrics._(
      width: width,
      stacked: false,
      margin: (width - name - gap - text) / 2,
      nameWidth: name,
      gap: gap,
      textWidth: text,
      scale: scale,
    );
  }

  /// Least room beside the page for the handle of a line.
  static const gutter = 52.0;

  /// Of the whole column.
  final double width;

  /// The name stands above the text instead of beside it: on phones and in
  /// large type.
  final bool stacked;

  /// Free on either side of the page; on the left the line's handle and who
  /// else writes there find room.
  final double margin;
  final double nameWidth, gap, textWidth, scale;

  /// Where the text of a line begins, from the left of the column; names and
  /// titles begin at [margin].
  double get textStart => stacked ? margin : margin + nameWidth + gap;
  double get pageWidth => stacked ? textWidth : nameWidth + gap + textWidth;

  /// Of a page written freely. It begins below the title and is no wider than
  /// one likes to read.
  double get sheetWidth =>
      stacked ? textWidth : math.min(pageWidth, 680 * math.max(1.0, scale));

  @override
  bool operator ==(Object other) =>
      other is ManuscriptMetrics &&
      other.width == width &&
      other.scale == scale;
  @override
  int get hashCode => Object.hash(width, scale);
}

/// How everything on the page is set. The line being written and its resting
/// text take the very same style, so that nothing moves when the caret
/// arrives.
class ManuscriptLook {
  ManuscriptLook(ThemeData theme, this.metrics, this.scaler)
    : brightness = theme.brightness,
      scheme = theme.colorScheme {
    TextStyle style(
      double size,
      double height, {
      FontWeight weight = FontWeight.w400,
      FontStyle slant = FontStyle.normal,
      double spacing = 0,
      Color? color,
    }) => theme.textTheme.bodyLarge!.copyWith(
      fontSize: size,
      height: height,
      fontWeight: weight,
      fontStyle: slant,
      letterSpacing: spacing,
      color: color ?? scheme.onSurface,
      decoration: TextDecoration.none,
    );
    final quiet = scheme.onSurfaceVariant;
    spoken = style(17, 1.5);
    direction = style(16, 1.5, slant: FontStyle.italic, color: quiet);
    cue = style(14, 1.45);
    name = style(13, 1.5, weight: FontWeight.w700, spacing: .4);
    title = style(22, 1.25, weight: FontWeight.w900, spacing: -.4);
    number = style(12, 1.25, weight: FontWeight.w700, spacing: 1, color: quiet);
  }

  final ManuscriptMetrics metrics;
  final TextScaler scaler;
  final Brightness brightness;
  final ColorScheme scheme;
  late final TextStyle spoken, direction, cue, name, title, number;

  TextStyle style(LinePart part, BlockKind? kind) => switch (part) {
    LinePart.role => name,
    LinePart.title => title,
    LinePart.sheet => spoken,
    LinePart.text => switch (kind) {
      null || BlockKind.dialogue => spoken,
      BlockKind.direction => direction,
      _ => cue,
    },
  };

  /// Fill and foreground of a cue.
  ({Color fill, Color foreground}) tint(BlockKind kind) =>
      StageTheme.tintedLabel(kind.color, brightness, alpha: .1);

  /// Behind chosen lines.
  Color get chosen => scheme.primary.withValues(
    alpha: brightness == Brightness.dark ? .24 : .12,
  );

  /// Moves [small] type down onto the baseline of the [large] beside it.
  double baselineShift(TextStyle small, TextStyle large) {
    double baseline(TextStyle s) =>
        scaler.scale(s.fontSize!) * (s.height! / 2 + .342);
    return math.max(0, baseline(large) - baseline(small));
  }

  /// Height of one line in [style].
  double lineHeight(TextStyle style) =>
      scaler.scale(style.fontSize!) * style.height!;

  /// The caret and the gap a text field keeps for it; the resting text leaves
  /// it free as well and so breaks at the same words.
  static const caretWidth = 2.0;
  static const caretMargin = caretWidth + 1;

  /// Room before the text of a cue where no name column holds its symbol.
  static const cueIndent = 30.0;

  /// Room for the written text of [part], and where it begins from the left
  /// of the column.
  double widthOf(LinePart part, BlockKind? kind) => switch (part) {
    LinePart.text when metrics.stacked && (kind?.isCue ?? false) =>
      metrics.textWidth - cueIndent - 10,
    LinePart.text => metrics.textWidth,
    LinePart.role => metrics.nameWidth,
    LinePart.title => metrics.pageWidth,
    LinePart.sheet => metrics.sheetWidth,
  };
  double startOf(LinePart part, BlockKind? kind) => switch (part) {
    LinePart.text when metrics.stacked && (kind?.isCue ?? false) =>
      metrics.margin + cueIndent,
    LinePart.text => metrics.textStart,
    _ => metrics.margin,
  };

  /// Keeps every line of a paragraph at the height of its [style].
  static StrutStyle strut(TextStyle style) =>
      StrutStyle.fromTextStyle(style, forceStrutHeight: true);

  /// [text] laid out as it stands on the page. The caller disposes it.
  TextPainter lay(String text, LinePart part, BlockKind? kind) {
    final style = this.style(part, kind);
    return TextPainter(
      text: part == LinePart.sheet
          ? TextSpan(style: style, children: tabbed(text))
          : TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      strutStyle: strut(style),
    )..layout(maxWidth: math.max(0, widthOf(part, kind) - caretMargin));
  }
}

/// Hands the look to every line; they rebuild only when it changes.
class ManuscriptStyle extends InheritedWidget {
  const ManuscriptStyle({super.key, required this.look, required super.child});
  final ManuscriptLook look;

  static ManuscriptLook of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ManuscriptStyle>()!.look;

  @override
  bool updateShouldNotify(ManuscriptStyle oldWidget) => oldWidget.look != look;
}

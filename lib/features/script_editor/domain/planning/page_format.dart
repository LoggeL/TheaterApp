/// The typefaces a page can be set in, by the names a word processor knows.
/// Their widths are those of the standard PDF fonts, so nothing is bundled.
enum PageFont {
  sans('Arial'),
  serif('Times New Roman'),
  mono('Courier New');

  const PageFont(this.label);
  final String label;

  static PageFont parse(Object? value) =>
      values.asNameMap()[value?.toString()] ?? sans;
}

/// The room between two paragraphs.
enum ParagraphGap {
  none('Keiner'),

  /// 6 points.
  small('Klein'),

  /// As high as a line of the text.
  line('Leerzeile');

  const ParagraphGap(this.label);
  final String label;

  static ParagraphGap parse(Object? value) =>
      values.asNameMap()[value?.toString()] ?? small;
}

/// How a page of the manuscript looks: always A4, so that its number of pages
/// can be compared from play to play. The defaults are those of Google Docs.
class PageFormat {
  const PageFormat({
    this.font = PageFont.sans,
    this.size = 11,
    this.lineHeight = 1.15,
    this.gap = ParagraphGap.small,
    this.margin = 25.4,
  });

  factory PageFormat.fromJson(Map<String, Object?> json) => PageFormat(
    font: PageFont.parse(json['font']),
    size: _within(json['size'], 8, 16, 11),
    lineHeight: _within(json['lineHeight'], 1, 2, 1.15),
    gap: ParagraphGap.parse(json['gap']),
    margin: _within(json['margin'], 10, 40, 25.4),
  );

  final PageFont font;

  /// In points.
  final double size;

  /// As a multiple of the natural height of a line, as word processors count.
  final double lineHeight;
  final ParagraphGap gap;

  /// On all four sides, in millimetres.
  final double margin;

  static const double width = 210, height = 297;

  static double _within(Object? value, double min, double max, double or) =>
      value is num && value.isFinite ? value.toDouble().clamp(min, max) : or;

  PageFormat copyWith({
    PageFont? font,
    double? size,
    double? lineHeight,
    ParagraphGap? gap,
    double? margin,
  }) => PageFormat(
    font: font ?? this.font,
    size: size ?? this.size,
    lineHeight: lineHeight ?? this.lineHeight,
    gap: gap ?? this.gap,
    margin: margin ?? this.margin,
  );

  Map<String, Object?> toJson() => {
    'font': font.name,
    'size': size,
    'lineHeight': lineHeight,
    'gap': gap.name,
    'margin': margin,
  };

  @override
  bool operator ==(Object other) =>
      other is PageFormat &&
      other.font == font &&
      other.size == size &&
      other.lineHeight == lineHeight &&
      other.gap == gap &&
      other.margin == margin;

  @override
  int get hashCode => Object.hash(font, size, lineHeight, gap, margin);
}

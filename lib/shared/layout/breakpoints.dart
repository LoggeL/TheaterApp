/// Window widths at which layouts change. The values match the literals the
/// screens used so far; replace a literal only where the value is identical.
abstract final class Breakpoints {
  /// Navigation rail instead of the bottom navigation bar.
  static const double rail = 900;

  /// The rail shows its labels next to the icons.
  static const double extendedRail = 1250;
  static const double todayTwoColumn = 900;
  static const double scheduleMasterDetail = 1000;
  static const double readerDesktop = 1000;
  static const double productionsTwoColumn = 820;
  static const double responsiveGroups = 760;
  static const double compact = 600;

  /// Room for an editor's fields with a side column next to them.
  static const double editorTwoColumn = 1000;

  /// Widest text and form column, and widest page with two columns.
  static const double readableWidth = 720;
  static const double wideWidth = 1080;

  /// The same columns together with the page's margins (`StageSpace.xl` at
  /// these widths), for a box that lays its margins out inside.
  static const double readablePage = readableWidth + 48;
  static const double widePage = wideWidth + 48;
}

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';

import '../page_transitions.dart';
import 'stage_tokens.dart';

abstract final class StageTheme {
  static const orange = Color(0xFFE96131);
  static const ink = Color(0xFF202823);
  static const cream = Color(0xFFF8F6F0);
  static const green = Color(0xFF32775D);
  static const violet = Color(0xFF74619B);

  /// Amber for "later" and "unknown" states.
  static const amber = Color(0xFFA25B06);

  /// Accent for text and icons on [ink] cards (e.g. the next-event card).
  static const onInkAccent = Color(0xFFFFA584);

  /// The brand orange deepened just enough to carry white text (WCAG AA),
  /// for filled buttons and markers on [ink] cards.
  static const orangeDeep = Color(0xFFCB4516);

  /// Cards and input fields in the dark theme.
  static const inkCard = Color(0xFF222923);

  /// Text and icon tones of the accents. The brand colours above stay for
  /// fills, bars and borders; as text they are too light on cream (orange)
  /// or too dark on the dark cards (green, violet). Each tone reaches 4.5:1
  /// on the cards, the surface and the tinted [StatePill]s of its theme.
  static const orangeTone = AccentTone(Color(0xFFB13C15), onInkAccent);
  static const greenTone = AccentTone(Color(0xFF2F7057), Color(0xFF9ED6B6));
  static const violetTone = AccentTone(Color(0xFF6D5B92), Color(0xFFC9B8F0));
  static const amberTone = AccentTone(Color(0xFF965406), Color(0xFFFFB18A));
  static const redTone = AccentTone(Color(0xFFAA4040), Color(0xFFFFB3AB));
  static const neutralTone = AccentTone(Color(0xFF5B665E), Color(0xFFBFC8C0));

  static final Map<Color, AccentTone> _tones = {
    orange: orangeTone,
    const Color(0xFFB83E16): orangeTone,
    green: greenTone,
    violet: violetTone,
    amber: amberTone,
  };

  /// [accent] as a text or icon colour in [brightness]: the brand colours
  /// map to their [AccentTone], anything else is returned unchanged.
  static Color accentText(Color accent, Brightness brightness) =>
      _tones[accent]?.of(brightness) ?? accent;

  /// Tint alpha of [StatePill]s and similar status labels.
  static const tintAlpha = .12;

  /// The base a tinted label is checked against: the lowest-contrast of
  /// the surfaces it sits on (cream in light, the card in dark).
  static Color labelBase(Brightness brightness) =>
      brightness == Brightness.dark ? inkCard : cream;

  static final _tintedLabelCache =
      <(int, Brightness, double, double), ({Color fill, Color foreground})>{};

  /// Fill and foreground of a label tinted with [accent]. The fill is the
  /// accent's tone at [alpha]; the foreground keeps the tone's hue and
  /// reaches [minimum] contrast on that fill over [labelBase].
  static ({Color fill, Color foreground}) tintedLabel(
    Color accent,
    Brightness brightness, {
    double alpha = tintAlpha,
    double minimum = 4.5,
  }) {
    final key = (accent.toARGB32(), brightness, alpha, minimum);
    final cached = _tintedLabelCache[key];
    if (cached != null) return cached;
    final tone = accentText(accent, brightness);
    final fill = tone.withValues(alpha: alpha);
    final background = Color.alphaBlend(fill, labelBase(brightness));
    final result = (
      fill: fill,
      foreground: legible(tone, background, minimum: minimum),
    );
    if (_tintedLabelCache.length < 128) _tintedLabelCache[key] = result;
    return result;
  }

  /// WCAG 2 contrast ratio of two opaque colours (1 to 21).
  static double contrast(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    return la > lb ? (la + .05) / (lb + .05) : (lb + .05) / (la + .05);
  }

  /// [foreground] darkened or lightened (hue and saturation kept) until it
  /// reaches [minimum] contrast against [background].
  static Color legible(
    Color foreground,
    Color background, {
    double minimum = 4.5,
  }) {
    if (contrast(foreground, background) >= minimum) return foreground;
    final darken =
        contrast(Colors.black, background) >=
        contrast(Colors.white, background);
    final hsl = HSLColor.fromColor(foreground);
    for (var step = 1; step <= 100; step++) {
      final lightness = (hsl.lightness + (darken ? -step : step) / 100).clamp(
        0.0,
        1.0,
      );
      final candidate = hsl.withLightness(lightness).toColor();
      if (contrast(candidate, background) >= minimum) return candidate;
    }
    return darken ? Colors.black : Colors.white;
  }

  /// Background of selected chips, segments and navigation indicators.
  static Color selectedTint(Brightness brightness) =>
      brightness == Brightness.dark
      ? const Color(0xFF65311F)
      : const Color(0xFFFFE4D8);

  /// Accent text on [selectedTint], e.g. „Antworten“ in an event row.
  static Color onSelectedTint(Brightness brightness) =>
      brightness == Brightness.dark
      ? const Color(0xFFFFE4D8)
      : const Color(0xFF8F2F0F);

  static final _themes = <(Brightness, TargetPlatform), ThemeData>{};

  /// The app theme for [brightness]. Built once per brightness (and target
  /// platform, which the theme captures) and then shared: the seeded colour
  /// scheme alone costs about a millisecond, too much for every build of a
  /// screen that switches themes (the reader's stage mode).
  static ThemeData build(Brightness brightness) =>
      _themes[(brightness, defaultTargetPlatform)] ??= _create(brightness);

  /// A label on two lines is centred in its button.
  static Widget _centered(
    BuildContext context,
    Set<WidgetState> states,
    Widget? child,
  ) => child == null
      ? const SizedBox.shrink()
      : DefaultTextStyle.merge(textAlign: TextAlign.center, child: child);

  static ThemeData _create(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final scheme =
        ColorScheme.fromSeed(
          seedColor: orange,
          brightness: brightness,
        ).copyWith(
          primary: dark ? onInkAccent : const Color(0xFFB83E16),
          surface: dark ? const Color(0xFF171C19) : cream,
          onSurface: dark ? const Color(0xFFF2F3ED) : ink,
          secondary: dark ? const Color(0xFF9ED6B6) : green,
        );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      brightness: brightness,
      // Material 3's InkSparkle compiles a custom GLSL fragment shader on
      // the first tap, causing a noticeable freeze on WebGL / iOS Safari.
      // InkRipple renders smoothly without custom shader compilation.
      splashFactory: kIsWeb ? InkRipple.splashFactory : null,
    );
    final dialog = dark ? inkCard : scheme.surface;
    return base.copyWith(
      scaffoldBackgroundColor: scheme.surface,
      textTheme: base.textTheme.copyWith(
        headlineLarge: base.textTheme.headlineLarge?.merge(StageText.page),
        headlineMedium: base.textTheme.headlineMedium?.merge(StageText.detail),
        headlineSmall: base.textTheme.headlineSmall?.merge(StageText.spotlight),
        titleLarge: base.textTheme.titleLarge?.merge(StageText.section),
        titleMedium: base.textTheme.titleMedium?.merge(StageText.rowStrong),
        bodyLarge: base.textTheme.bodyLarge?.copyWith(height: 1.5),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: base.textTheme.titleLarge?.copyWith(
          fontSize: 20,
          letterSpacing: -.3,
          fontWeight: FontWeight.w700,
          color: scheme.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        color: dark ? inkCard : Colors.white,
        shape: const RoundedRectangleBorder(borderRadius: StageRadius.sheetAll),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? inkCard : Colors.white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: StageSpace.l,
          vertical: StageSpace.l,
        ),
        border: OutlineInputBorder(
          borderRadius: StageRadius.controlAll,
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: StageRadius.controlAll,
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: const RoundedRectangleBorder(
            borderRadius: StageRadius.controlAll,
          ),
          textStyle: base.textTheme.labelLarge?.merge(StageText.button),
          foregroundBuilder: _centered,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: const RoundedRectangleBorder(
            borderRadius: StageRadius.controlAll,
          ),
          textStyle: base.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
          foregroundBuilder: _centered,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 68,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        backgroundColor: dark ? const Color(0xFF1F2521) : Colors.white,
        indicatorColor: selectedTint(brightness),
        labelTextStyle: const WidgetStatePropertyAll(
          TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(StageRadius.bottomSheet),
          ),
        ),
      ),
      // The app's own surfaces, like the sheets from below, instead of the
      // pink ones Material derives from the accent.
      dialogTheme: DialogThemeData(backgroundColor: dialog),
      datePickerTheme: DatePickerThemeData(backgroundColor: dialog),
      timePickerTheme: TimePickerThemeData(backgroundColor: dialog),
      popupMenuTheme: PopupMenuThemeData(color: dark ? inkCard : Colors.white),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withValues(alpha: .45),
        space: 1,
      ),
      pageTransitionsTheme: stagePageTransitions,
      chipTheme: ChipThemeData(
        shape: const RoundedRectangleBorder(
          borderRadius: StageRadius.controlAll,
        ),
        side: BorderSide(color: scheme.outlineVariant),
        labelStyle: base.textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w700,
        ),
        selectedColor: selectedTint(brightness),
        showCheckmark: false,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          // Narrow for three labels on a phone, but 44 high to the finger.
          visualDensity: const VisualDensity(horizontal: -2, vertical: -1),
          textStyle: WidgetStatePropertyAll(
            base.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
          ),
          side: WidgetStatePropertyAll(
            BorderSide(color: scheme.outlineVariant),
          ),
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? selectedTint(brightness)
                : null,
          ),
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: scheme.primary,
        contentPadding: const EdgeInsets.symmetric(horizontal: StageSpace.l),
        shape: const RoundedRectangleBorder(borderRadius: StageRadius.sheetAll),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          textStyle: base.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      // Filled instead of lifted: a shadow is painted again in every frame
      // of the list scrolling below it.
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: StageRadius.sheetAll,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        width: null,
        shape: const RoundedRectangleBorder(
          borderRadius: StageRadius.controlAll,
        ),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        decoration: BoxDecoration(
          color: dark ? const Color(0xFFE9E4DA) : ink,
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: TextStyle(
          color: dark ? ink : cream,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// An accent as text or icon colour: [light] on cream and white,
/// [dark] on the dark surfaces and cards.
class AccentTone {
  const AccentTone(this.light, this.dark);
  final Color light, dark;
  Color of(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;
}

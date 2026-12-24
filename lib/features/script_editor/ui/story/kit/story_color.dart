import 'package:flutter/material.dart';

import '../../../../../app/theme/stage_theme.dart';
import '../../../domain/story/story_words.dart';
import 'kit_menu.dart';

/// How the `color` of a card looks. The names are those of [storyColors].
///
/// Dark and light ones take turns, so that neighbours differ also for those
/// who do not see red and green apart: every pair is at least 8 apart
/// (OKLab ×100, protanopia and deuteranopia), in both themes. Wherever a
/// colour stands for something, its name or title stands beside it.
enum StoryColor {
  red('Rot', Color(0xFFB12308), Color(0xFFF28A6E)),
  amber('Ocker', Color(0xFFB58120), Color(0xFFFDD264)),
  green('Grün', Color(0xFF006737), Color(0xFF5F875A)),
  teal('Türkis', Color(0xFF009C96), Color(0xFF77E8DB)),
  blue('Blau', Color(0xFF224295), Color(0xFF4B88D3)),
  violet('Violett', Color(0xFFA267CA), Color(0xFFDAA9FF)),
  pink('Beere', Color(0xFF7A1859), Color(0xFFC9549D)),
  grey('Grau', Color(0xFF6E6F6D), Color(0xFFADB3AF));

  const StoryColor(this.label, this._light, this._dark);

  /// As the reader calls it.
  final String label;
  final Color _light, _dark;

  static final _byName = values.asNameMap();

  /// The colour of a card; grey when it has none, or one of a newer app.
  static StoryColor of(String? name) => _byName[name] ?? grey;

  /// Dots, stripes and lines: 3:1 on every surface, too little for text.
  Color mark(Brightness brightness) =>
      brightness == Brightness.dark ? _dark : _light;

  /// A tender ground, see-through, on the page or a card.
  Color fill(Brightness brightness) =>
      StageTheme.tintedLabel(mark(brightness), brightness).fill;

  /// Text and small icons: 4.5:1 on the page, on cards and on [fill].
  Color ink(Brightness brightness) =>
      StageTheme.tintedLabel(mark(brightness), brightness).foreground;
}

/// A dot in the colour of a card, for what stands beside it.
class StoryDot extends StatelessWidget {
  const StoryDot(this.color, {super.key, this.size = 10});

  /// The `color` of the card.
  final String color;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: StoryColor.of(color).mark(Theme.of(context).brightness),
      ),
    ),
  );
}

/// The same as a stripe along the edge of a card; as long as its place, which
/// has to have an end (a row in an [IntrinsicHeight], a [Positioned]).
class StoryStripe extends StatelessWidget {
  const StoryStripe(this.color, {super.key, this.axis = Axis.vertical});
  final String color;
  final Axis axis;

  static const thickness = 4.0;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: axis == Axis.vertical ? thickness : double.infinity,
    height: axis == Axis.horizontal ? thickness : double.infinity,
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(thickness / 2),
        color: StoryColor.of(color).mark(Theme.of(context).brightness),
      ),
    ),
  );
}

/// Shows the colour of a card as a dot and lets one choose another; [named]
/// also with its name, like the other choices of a head.
class ColorMenu extends StatelessWidget {
  const ColorMenu({
    super.key,
    required this.value,
    required this.onChanged,
    this.label = 'Farbe',
    this.named = false,
  });

  /// The `color` of the card.
  final String value;
  final ValueChanged<String> onChanged;

  /// Read out: „Farbe des Strangs“.
  final String label;
  final bool named;

  @override
  Widget build(BuildContext context) {
    final current = StoryColor.of(value);
    return KitMenuButton(
      label: label,
      value: current.label,
      tooltip: named ? 'Farbe' : 'Farbe: ${current.label}',
      entries: () => [
        for (final color in StoryColor.values)
          KitMenuEntry(
            color.label,
            () {
              if (color.name != value) onChanged(color.name);
            },
            mark: StoryDot(color.name, size: 14),
            chosen: color == current,
          ),
      ],
      child: named
          ? KitPill(text: current.label, mark: StoryDot(value), chosen: true)
          : StoryDot(value, size: 16),
    );
  }
}

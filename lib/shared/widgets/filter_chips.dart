import 'package:flutter/material.dart';

import '../../app/theme/stage_tokens.dart';

/// One choice of [FilterChips].
class FilterOption<T> {
  const FilterOption(this.value, this.label, {this.count, this.key});
  final T value;
  final String label;

  /// How many entries the filter shows; left out when null or 0.
  final int? count;

  /// Of the chip.
  final Key? key;
}

/// The one row of filters above a list; exactly one is selected. Wraps onto
/// further lines, or with [scroll] stays on one line that swipes sideways.
class FilterChips<T> extends StatelessWidget {
  const FilterChips({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.scroll = false,
    this.padding = EdgeInsets.zero,
    this.trailing,
  });
  final List<FilterOption<T>> options;
  final T selected;
  final ValueChanged<T> onSelected;
  final bool scroll;

  /// Around the chips; with [scroll] they swipe through it to the edge.
  final EdgeInsets padding;

  /// Between the lines of wrapped chips. Where a chip has a tap target higher
  /// than itself, that is space enough: only large text fills it up.
  static double runSpacing(BuildContext context) =>
      Theme.of(context).materialTapTargetSize == MaterialTapTargetSize.padded &&
          !StageText.isLarge(context)
      ? 0
      : StageSpace.s;

  /// A further chip at the end, e.g. „Filter“ for a sheet with more.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final chips = [
      for (final option in options)
        ChoiceChip(
          key: option.key,
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: Text(option.label)),
              if ((option.count ?? 0) > 0)
                Text(
                  ' ${option.count}',
                  style: TextStyle(
                    color: option.value == selected
                        ? scheme.onSurface
                        : scheme.primary,
                  ),
                ),
            ],
          ),
          labelStyle: StageText.chip.copyWith(color: scheme.onSurface),
          labelPadding: const EdgeInsets.symmetric(horizontal: 4),
          backgroundColor: Theme.of(context).cardTheme.color,
          side: option.value == selected
              ? BorderSide.none
              : BorderSide(color: scheme.outlineVariant),
          selected: option.value == selected,
          onSelected: (_) => onSelected(option.value),
        ),
      ?trailing,
    ];
    if (!scroll) {
      return Padding(
        padding: padding,
        child: Wrap(
          spacing: StageSpace.s,
          runSpacing: runSpacing(context),
          children: chips,
        ),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: padding,
      child: Row(
        children: [
          for (final (i, chip) in chips.indexed) ...[
            if (i > 0) const SizedBox(width: StageSpace.s),
            chip,
          ],
        ],
      ),
    );
  }
}

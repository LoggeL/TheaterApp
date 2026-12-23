import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../../data/wardrobe_api.dart';
import '../../domain/wardrobe_filter.dart';
import 'flat_box.dart';

/// Everything that narrows and orders the collection, from below. Each
/// choice holds at once; the button says how many cards are left.
Future<void> openWardrobeFilterSheet(
  BuildContext context, {
  required Wardrobe wardrobe,
  required ValueNotifier<WardrobeFilter> filter,
  required WardrobeSelection Function(WardrobeFilter) select,
  required bool gage,
  required bool unique,
  required VoidCallback onClear,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  constraints: const BoxConstraints(maxWidth: 640),
  builder: (context) => ValueListenableBuilder(
    valueListenable: filter,
    builder: (context, value, _) => _FilterSheet(
      wardrobe: wardrobe,
      filter: value,
      selection: select(value),
      gage: gage,
      unique: unique,
      onChanged: (next) => filter.value = next,
      onClear: onClear,
    ),
  ),
);

class _FilterSheet extends StatelessWidget {
  const _FilterSheet({
    required this.wardrobe,
    required this.filter,
    required this.selection,
    required this.gage,
    required this.unique,
    required this.onChanged,
    required this.onClear,
  });
  final Wardrobe wardrobe;
  final WardrobeFilter filter;
  final WardrobeSelection selection;
  final bool gage, unique;
  final ValueChanged<WardrobeFilter> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final figures = filter.kind == WardrobeKind.character;
    final catalog = wardrobe.catalog;
    final uniqueRarity = figures && unique && uniqueCards(wardrobe).isNotEmpty
        ? catalog.uniqueRarity
        : null;
    final rarities = [
      ?uniqueRarity,
      for (final r in catalog.rarities.reversed)
        if (catalog.items.any(
          (i) => i.kind == filter.kind && !i.isDefault && i.rarity == r.id,
        ))
          r,
    ];
    final large = StageText.isLarge(context);
    final play = selection.plays.length > 1 || selection.play != null
        ? _Dropdown<String>(
            key: const ValueKey('wardrobe-filter-play'),
            value: selection.play,
            all: 'Alle Stücke',
            options: selection.plays,
            onChanged: (v) => onChanged(filter.copyWith(play: v)),
          )
        : null;
    final person = selection.persons.length > 1 || selection.person != null
        ? _Dropdown<int>(
            key: const ValueKey('wardrobe-filter-person'),
            value: selection.person,
            all: 'Alle Personen',
            options: selection.persons,
            onChanged: (v) => onChanged(filter.copyWith(person: v)),
          )
        : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            StageSpace.xl,
            0,
            StageSpace.m,
            StageSpace.s,
          ),
          // Below each other where large text leaves no room.
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Filter',
                style: StageText.section.copyWith(
                  color: theme.colorScheme.onSurface,
                ),
              ),
              TextButton(
                key: const ValueKey('wardrobe-reset-filters'),
                onPressed: filter == WardrobeFilter(kind: filter.kind)
                    ? null
                    : () {
                        onClear();
                        onChanged(WardrobeFilter(kind: filter.kind));
                      },
                child: const Text('Zurücksetzen'),
              ),
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: StageSpace.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (large) ...[
                  ?play,
                  if (play != null) const SizedBox(height: StageSpace.s),
                  ?person,
                ] else if (play != null || person != null)
                  Row(
                    spacing: StageSpace.s,
                    children: [
                      if (play != null) Expanded(child: play),
                      if (person != null) Expanded(child: person),
                    ],
                  ),
                if (rarities.length > 1)
                  _Choices('Seltenheit', [
                    for (final r in rarities)
                      WardrobeChip(
                        key: ValueKey('wardrobe-filter-rarity-${r.id}'),
                        label: r.name,
                        dot: r.color,
                        selected: filter.rarity == r.id,
                        onTap: () => onChanged(
                          filter.copyWith(
                            rarity: filter.rarity == r.id ? null : r.id,
                          ),
                        ),
                      ),
                  ]),
                _Choices('Besitz', [
                  for (final (ownership, label) in [
                    (WardrobeOwnership.all, 'Alle'),
                    (WardrobeOwnership.owned, 'Meine'),
                    (WardrobeOwnership.missing, 'Fehlt'),
                    if (gage) (WardrobeOwnership.buyable, 'Kaufbar'),
                  ])
                    WardrobeChip(
                      key: ValueKey('wardrobe-filter-${ownership.name}'),
                      label: label,
                      selected: filter.ownership == ownership,
                      onTap: () =>
                          onChanged(filter.copyWith(ownership: ownership)),
                    ),
                ]),
                if (gage)
                  _Choices('Glanz', [
                    for (final (shine, id, label) in const [
                      (WardrobeShine.all, 'any', 'Alle'),
                      (WardrobeShine.shiny, 'shiny', 'Mit Glanz'),
                      (WardrobeShine.plain, 'plain', 'Ohne Glanz'),
                    ])
                      WardrobeChip(
                        key: ValueKey('wardrobe-filter-shine-$id'),
                        label: label,
                        selected: filter.shine == shine,
                        onTap: () => onChanged(filter.copyWith(shine: shine)),
                      ),
                  ]),
                _Choices('Ordnen nach', [
                  for (final sort in WardrobeSort.values)
                    if (figures || sort != WardrobeSort.playYear)
                      WardrobeChip(
                        key: ValueKey('wardrobe-sort-${sort.name}'),
                        label: sort.label,
                        selected: filter.sort.of(filter.kind) == sort,
                        onTap: () => onChanged(filter.copyWith(sort: sort)),
                      ),
                ]),
              ],
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              StageSpace.xl,
              StageSpace.m,
              StageSpace.xl,
              StageSpace.l,
            ),
            child: FilledButton(
              key: const ValueKey('wardrobe-filter-done'),
              onPressed: () => Navigator.pop(context),
              child: Text(switch (selection.shown) {
                0 => 'Nichts gefunden',
                1 => '1 Karte zeigen',
                final n => '$n Karten zeigen',
              }, textAlign: TextAlign.center),
            ),
          ),
        ),
      ],
    );
  }
}

/// A line of the sheet: what is chosen, and its chips.
class _Choices extends StatelessWidget {
  const _Choices(this.title, this.chips);
  final String title;
  final List<Widget> chips;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: StageSpace.l),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: StageText.note.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        Wrap(spacing: StageSpace.s, children: chips),
      ],
    ),
  );
}

class _Dropdown<T> extends StatelessWidget {
  const _Dropdown({
    super.key,
    required this.value,
    required this.all,
    required this.options,
    required this.onChanged,
  });
  final T? value;
  final String all;
  final List<(T, String)> options;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = choiceColors(context, selected: value != null);
    Widget line(String text) =>
        Text(text, maxLines: 1, overflow: TextOverflow.ellipsis);
    return FlatBox(
      color: colors.fill,
      border: colors.border,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Align(
          alignment: Alignment.centerLeft,
          heightFactor: 1,
          child: Padding(
            padding: const EdgeInsets.only(left: StageSpace.m, right: 4),
            child: DropdownButton<T?>(
              value: value,
              isDense: true,
              isExpanded: true,
              underline: const SizedBox.shrink(),
              borderRadius: StageRadius.controlAll,
              // The button takes its style as it is, without the app's font.
              style: Theme.of(context).textTheme.bodyMedium?.merge(
                StageText.chip.copyWith(
                  fontSize: 14,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              items: [
                DropdownMenuItem<T?>(child: line(all)),
                for (final (v, label) in options)
                  DropdownMenuItem<T?>(value: v, child: line(label)),
              ],
              onChanged: onChanged,
            ),
          ),
        ),
      ),
    );
  }
}

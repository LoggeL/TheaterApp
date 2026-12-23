import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../../../../core/app_controller.dart';
import '../../../../shared/layout/content_width.dart';
import '../../data/wardrobe_api.dart';
import '../../data/wardrobe_preferences.dart';
import '../../domain/amounts.dart';
import '../../domain/wardrobe_filter.dart';
import '../stage_runner_art.dart';
import '../wardrobe_cards.dart';
import '../wardrobe_overview.dart';
import 'flat_box.dart';
import 'wardrobe_filter_sheet.dart';

/// The collection: what is worn per kind, the search with its filters, and
/// the cards in groups that open and close. The [filter] lives outside, so
/// that other tabs can point at a part of it; changing it rebuilds the
/// groups, not the page.
class CollectionTab extends StatefulWidget {
  const CollectionTab({
    super.key,
    required this.controller,
    required this.wardrobe,
    required this.overview,
    required this.filter,
    required this.preferences,
    required this.onDetails,
    required this.onWear,
    required this.onRandomOutfit,
    this.art,
    this.fresh = const {},
    this.busy = false,
    this.header,
  });
  final AppController controller;
  final Wardrobe wardrobe;
  final WardrobeOverview overview;
  final RunnerArt? art;
  final ValueNotifier<WardrobeFilter> filter;
  final WardrobePreferences preferences;

  /// The ids that came in this session.
  final Set<String> fresh;
  final bool busy;
  final ValueChanged<WardrobeItem> onDetails, onWear;
  final VoidCallback onRandomOutfit;

  /// The first line of the left column, where the page has one.
  final Widget? header;

  /// From this width on the kinds stand beside the cards.
  static const twoColumns = 680.0;

  @override
  State<CollectionTab> createState() => _CollectionTabState();
}

class _CollectionTabState extends State<CollectionTab> {
  final _sorter = WardrobeSorter();
  late final _search = TextEditingController(text: widget.filter.value.query);
  Timer? _typing;

  /// Groups opened or closed while a filter narrows the page: that choice
  /// ends with the filter and is not remembered.
  final _narrowed = <String, bool>{};
  late WardrobeFilter _last = widget.filter.value;

  Wardrobe get w => widget.wardrobe;
  bool get _gage => dupesAvailable(widget.controller);
  bool get _unique => uniqueFiguresAvailable(widget.controller);

  /// The kinds with something to collect.
  List<WardrobeKind> get _kinds => [
    for (final kind in WardrobeKind.values)
      if (w.catalog.items.any((i) => i.kind == kind && !i.isDefault)) kind,
  ];

  @override
  void initState() {
    super.initState();
    widget.filter.addListener(_filtered);
  }

  @override
  void didUpdateWidget(CollectionTab old) {
    super.didUpdateWidget(old);
    if (old.filter != widget.filter) {
      old.filter.removeListener(_filtered);
      widget.filter.addListener(_filtered);
    }
  }

  @override
  void dispose() {
    widget.filter.removeListener(_filtered);
    _typing?.cancel();
    _search.dispose();
    super.dispose();
  }

  /// Another place (a tab, the filter sheet) set the filter.
  void _filtered() {
    final now = widget.filter.value;
    if (now.copyWith(kind: _last.kind, sort: _last.sort) != _last) {
      _narrowed.clear();
    }
    _last = now;
    if (now.query != _search.text && _typing?.isActive != true) {
      _search.text = now.query;
    }
  }

  void _typed(String text) {
    _typing?.cancel();
    // Not at every letter: the groups follow once the typing pauses.
    _typing = Timer(
      const Duration(milliseconds: 150),
      () => widget.filter.value = widget.filter.value.copyWith(query: text),
    );
  }

  void _clear() {
    _typing?.cancel();
    _search.clear();
    widget.filter.value = widget.filter.value.cleared;
  }

  WardrobeSelection _select(WardrobeFilter filter) => _sorter.select(
    w,
    filter,
    fresh: widget.fresh,
    gage: _gage,
    unique: _unique,
  );

  bool _isOpen(
    WardrobeGroup group,
    WardrobeSelection selection,
    bool narrowed,
  ) =>
      (narrowed ? _narrowed[group.id] : widget.preferences[group.id]) ??
      selection.open.contains(group.id);

  void _toggle(WardrobeGroup group, bool open, bool narrowed) {
    if (narrowed) {
      setState(() => _narrowed[group.id] = !open);
    } else {
      widget.preferences.setOpen(group.id, !open);
    }
  }

  Future<void> _openSheet() => openWardrobeFilterSheet(
    context,
    wardrobe: w,
    filter: widget.filter,
    select: _select,
    gage: _gage,
    unique: _unique,
    onClear: _clear,
  );

  @override
  Widget build(BuildContext context) {
    final kinds = _kinds;
    if (kinds.isEmpty) {
      return Padding(
        padding: pagePadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: StageSpace.s,
          children: [
            ?widget.header,
            const Text('Im Fundus gibt es noch nichts zu sammeln.'),
          ],
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= CollectionTab.twoColumns;
        final padding = pagePadding(context, maxWidth: 1080, top: 12);
        if (!wide) return _cards(kinds, padding, wide: false);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: padding.left + 200 * wardrobeScale(context).clamp(1, 1.5),
              child: SingleChildScrollView(
                primary: false,
                padding: EdgeInsets.fromLTRB(padding.left, 12, 0, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.header case final header?) ...[
                      header,
                      const SizedBox(height: StageSpace.s),
                    ],
                    _fields(kinds, beside: true),
                  ],
                ),
              ),
            ),
            Expanded(
              child: _cards(
                kinds,
                padding.copyWith(left: StageSpace.l),
                wide: true,
              ),
            ),
          ],
        );
      },
    );
  }

  /// The kind that shows: the chosen one, if there is something of it.
  WardrobeKind _kindOf(WardrobeFilter filter, List<WardrobeKind> kinds) =>
      kinds.contains(filter.kind) ? filter.kind : kinds.first;

  Widget _fields(List<WardrobeKind> kinds, {required bool beside}) =>
      ValueListenableBuilder(
        valueListenable: widget.filter,
        builder: (context, filter, _) => _OutfitFields(
          kinds: kinds,
          selected: _kindOf(filter, kinds),
          wardrobe: w,
          overview: widget.overview,
          controller: widget.controller,
          art: widget.art,
          beside: beside,
          onRandomOutfit: beside ? _randomOutfit(kinds) : null,
          onTap: (kind) {
            // The chosen field again: the item it shows.
            if (_kindOf(filter, kinds) != kind) {
              widget.filter.value = filter.copyWith(kind: kind);
            } else if (w.worn(kind) case final item?) {
              widget.onDetails(item);
            }
          },
        ),
      );

  /// Null while no kind has a choice.
  VoidCallback? _randomOutfit(List<WardrobeKind> kinds) {
    final seen = <WardrobeKind>{};
    for (final i in w.catalog.items) {
      if (kinds.contains(i.kind) && w.owns(i) && !seen.add(i.kind)) {
        return widget.busy ? () {} : widget.onRandomOutfit;
      }
    }
    return null;
  }

  Widget _cards(
    List<WardrobeKind> kinds,
    EdgeInsets padding, {
    required bool wide,
  }) {
    final side = EdgeInsets.fromLTRB(padding.left, 0, padding.right, 0);
    return CustomScrollView(
      key: const PageStorageKey('wardrobe-costumes'),
      scrollCacheExtent: kIsWeb ? const ScrollCacheExtent.pixels(300) : null,
      slivers: [
        if (!wide)
          SliverPadding(
            padding: side.copyWith(top: padding.top, bottom: StageSpace.xs),
            sliver: SliverToBoxAdapter(child: _fields(kinds, beside: false)),
          ),
        PinnedHeaderSliver(
          child: ColoredBox(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: Padding(
              padding: side.copyWith(top: StageSpace.s, bottom: StageSpace.s),
              child: _searchRow(kinds, wide: wide),
            ),
          ),
        ),
        if (!wide) SliverToBoxAdapter(child: _quickFilters(kinds, side)),
        ListenableBuilder(
          listenable: Listenable.merge([widget.filter, widget.preferences]),
          builder: (context, _) => _groups(kinds, side),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: StageSpace.xxl)),
      ],
    );
  }

  Widget _searchRow(List<WardrobeKind> kinds, {required bool wide}) =>
      ValueListenableBuilder(
        valueListenable: widget.filter,
        builder: (context, filter, _) {
          final random = wide ? null : _randomOutfit(kinds);
          final search = _SearchField(
            controller: _search,
            hint: switch (_kindOf(filter, kinds)) {
              WardrobeKind.character => 'Figur, Rolle, Stück',
              final kind => '${kind.plural} suchen',
            },
            onChanged: _typed,
            onClear: () {
              _search.clear();
              _typing?.cancel();
              widget.filter.value = filter.copyWith(query: '');
            },
          );
          return Row(
            spacing: StageSpace.s,
            children: [
              if (wide)
                SizedBox(width: 216, child: search)
              else
                Expanded(child: search),
              FlatIconButton(
                key: const ValueKey('wardrobe-filter'),
                icon: Icons.tune,
                label: 'Filter und Reihenfolge',
                count: filter.inSheet,
                onPressed: _openSheet,
              ),
              if (random != null)
                FlatIconButton(
                  key: const ValueKey('wardrobe-random-outfit'),
                  icon: Icons.shuffle,
                  label: 'Zufalls-Outfit',
                  onPressed: widget.busy ? null : random,
                ),
              if (wide) Expanded(child: _quickFilters(kinds, EdgeInsets.zero)),
            ],
          );
        },
      );

  /// One line that swipes sideways: what the filter sheet has set, then the
  /// quick filters with how many cards each would show.
  Widget _quickFilters(List<WardrobeKind> kinds, EdgeInsets side) =>
      ValueListenableBuilder(
        valueListenable: widget.filter,
        builder: (context, set, _) {
          final filter = set.copyWith(kind: _kindOf(set, kinds));
          final s = _select(filter);
          void change(WardrobeFilter next) => widget.filter.value = next;
          void own(WardrobeOwnership ownership) => change(
            filter.copyWith(
              ownership: filter.ownership == ownership
                  ? WardrobeOwnership.all
                  : ownership,
            ),
          );
          final rarity = filter.rarity == null
              ? null
              : w.catalog.rarity(filter.rarity!);
          final chips = [
            if (s.play case final play?)
              WardrobeChip(
                key: const ValueKey('wardrobe-play-active'),
                label: play == wardrobeTech ? 'Technik' : play,
                selected: true,
                removes: true,
                onTap: () => change(filter.copyWith(play: null)),
              ),
            if (s.person case final person?)
              WardrobeChip(
                key: const ValueKey('wardrobe-person-active'),
                label: s.persons
                    .firstWhere((p) => p.$1 == person, orElse: () => (0, '?'))
                    .$2,
                selected: true,
                removes: true,
                onTap: () => change(filter.copyWith(person: null)),
              ),
            if (rarity != null)
              WardrobeChip(
                key: const ValueKey('wardrobe-rarity-active'),
                label: rarity.name,
                dot: rarity.color,
                selected: true,
                removes: true,
                onTap: () => change(filter.copyWith(rarity: null)),
              ),
            if (filter.shine == WardrobeShine.plain)
              WardrobeChip(
                key: const ValueKey('wardrobe-plain-active'),
                label: 'Ohne Glanz',
                selected: true,
                removes: true,
                onTap: () => change(filter.copyWith(shine: WardrobeShine.all)),
              ),
            WardrobeChip(
              key: const ValueKey('wardrobe-all'),
              label: 'Alle',
              selected: !filter.narrows,
              onTap: _clear,
            ),
            WardrobeChip(
              key: const ValueKey('wardrobe-owned-only'),
              label: 'Meine',
              count: s.mine,
              selected: filter.ownership == WardrobeOwnership.owned,
              onTap: () => own(WardrobeOwnership.owned),
            ),
            WardrobeChip(
              key: const ValueKey('wardrobe-missing-only'),
              label: 'Fehlt',
              count: s.missing,
              selected: filter.ownership == WardrobeOwnership.missing,
              onTap: () => own(WardrobeOwnership.missing),
            ),
            if (widget.fresh.isNotEmpty)
              WardrobeChip(
                key: const ValueKey('wardrobe-new-only'),
                label: 'Neu',
                count: s.fresh,
                selected: filter.newOnly,
                onTap: () => change(filter.copyWith(newOnly: !filter.newOnly)),
              ),
            if (_gage) ...[
              WardrobeChip(
                key: const ValueKey('wardrobe-buyable-only'),
                label: 'Kaufbar',
                count: s.buyable,
                selected: filter.ownership == WardrobeOwnership.buyable,
                onTap: () => own(WardrobeOwnership.buyable),
              ),
              WardrobeChip(
                key: const ValueKey('wardrobe-shiny-only'),
                label: 'Glanz',
                count: s.shiny,
                selected: filter.shine == WardrobeShine.shiny,
                onTap: () => change(
                  filter.copyWith(
                    shine: filter.shine == WardrobeShine.shiny
                        ? WardrobeShine.all
                        : WardrobeShine.shiny,
                  ),
                ),
              ),
            ],
          ];
          return SingleChildScrollView(
            key: const ValueKey('wardrobe-quick-filters'),
            scrollDirection: Axis.horizontal,
            padding: side,
            child: Row(spacing: StageSpace.s, children: chips),
          );
        },
      );

  Widget _groups(List<WardrobeKind> kinds, EdgeInsets side) {
    final set = widget.filter.value;
    final filter = set.copyWith(kind: _kindOf(set, kinds));
    final selection = _select(filter);
    if (selection.isEmpty) {
      return SliverPadding(
        padding: side.copyWith(top: StageSpace.l),
        sliver: SliverToBoxAdapter(child: _empty(filter)),
      );
    }
    final figures = filter.kind == WardrobeKind.character;
    return SliverMainAxisGroup(
      slivers: [
        for (final group in selection.groups)
          if (!figures)
            _grid(group, side.copyWith(top: StageSpace.m))
          else ...[
            SliverPadding(
              padding: side.copyWith(top: StageSpace.s),
              sliver: SliverToBoxAdapter(
                child: _GroupHead(
                  group,
                  key: ValueKey('wardrobe-group-${group.id}'),
                  open: _isOpen(group, selection, filter.narrows),
                  onTap: () => _toggle(
                    group,
                    _isOpen(group, selection, filter.narrows),
                    filter.narrows,
                  ),
                ),
              ),
            ),
            // A closed group builds no card and loads no picture.
            if (_isOpen(group, selection, filter.narrows)) ...[
              if (group.items.isNotEmpty) _grid(group, side),
              if (group.missing.isNotEmpty) ..._missing(group, side),
            ],
          ],
      ],
    );
  }

  Widget _empty(WardrobeFilter filter) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        filter.ownership == WardrobeOwnership.buyable
            ? 'Mit deiner Gage (${gageText(w.gage)}) ist gerade nichts kaufbar.'
            : filter.copyWith(ownership: WardrobeOwnership.all).narrows
            ? 'Nichts gefunden.'
            : filter.ownership == WardrobeOwnership.missing
            ? filter.kind == WardrobeKind.character
                  ? 'Dir fehlt keine Figur mehr.'
                  : 'Alle ${filter.kind.plural} gefunden.'
            : 'Hier ist noch nichts.',
      ),
      if (filter.narrows)
        TextButton.icon(
          key: const ValueKey('wardrobe-empty-reset'),
          onPressed: _clear,
          icon: const Icon(Icons.restart_alt, size: 18),
          label: const Text('Filter zurücksetzen'),
        ),
    ],
  );

  /// What a play still lacks: one line, whose cards come when asked for.
  List<Widget> _missing(WardrobeGroup group, EdgeInsets side) {
    final id = 'missing-${group.id}';
    final open = widget.preferences[id] ?? false;
    return [
      SliverPadding(
        padding: side.copyWith(top: StageSpace.s),
        sliver: SliverToBoxAdapter(
          child: _MissingLine(
            key: ValueKey('wardrobe-$id'),
            catalog: w.catalog,
            items: group.missing,
            open: open,
            onTap: () => widget.preferences.setOpen(id, !open),
          ),
        ),
      ),
      if (open) _grid(group, side.copyWith(top: StageSpace.s), missing: true),
    ];
  }

  Widget _grid(
    WardrobeGroup group,
    EdgeInsets padding, {
    bool missing = false,
  }) {
    final items = missing ? group.missing : group.items;
    final scale = wardrobeScale(context);
    return SliverPadding(
      padding: padding,
      sliver: SliverGrid.builder(
        key: ValueKey('wardrobe-grid-${missing ? 'missing-' : ''}${group.id}'),
        // Larger text gets wider cards, so the picture still has room.
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 132 * scale,
          mainAxisSpacing: StageSpace.s,
          crossAxisSpacing: StageSpace.s,
          // Figures are a little taller: their role stands under the name.
          childAspectRatio: items.first.kind == WardrobeKind.character
              ? .7
              : .78,
        ),
        itemCount: items.length,
        itemBuilder: (context, i) {
          final item = items[i];
          return WardrobeCard(
            key: ValueKey('wardrobe-${item.id}'),
            item: item,
            wardrobe: w,
            controller: widget.controller,
            art: widget.art,
            worn: w.worn(item.kind)?.id == item.id,
            onTap: () => widget.onDetails(item),
            onQuickEquip: widget.busy ? null : () => widget.onWear(item),
            isNew: widget.fresh.contains(item.id),
            showPrice: _gage,
            inPlay: group.play,
            small: true,
          );
        },
      ),
    );
  }
}

/// The search without the frame of a form field: it is a [FlatBox].
class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.hint,
    required this.onChanged,
    required this.onClear,
  });
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = choiceColors(context, selected: false);
    return FlatBox(
      color: colors.fill,
      border: colors.border,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            const SizedBox(width: StageSpace.m),
            Icon(Icons.search, size: 20, color: scheme.onSurfaceVariant),
            Expanded(
              child: TextField(
                key: const ValueKey('wardrobe-search'),
                controller: controller,
                textInputAction: TextInputAction.search,
                onChanged: onChanged,
                style: StageText.row,
                decoration: InputDecoration(
                  isDense: true,
                  filled: false,
                  hintText: hint,
                  hintMaxLines: 1,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: StageSpace.s,
                    vertical: 10,
                  ),
                ),
              ),
            ),
            ListenableBuilder(
              listenable: controller,
              builder: (context, _) => controller.text.isEmpty
                  ? const SizedBox(width: StageSpace.xs)
                  : IconButton(
                      key: const ValueKey('wardrobe-search-clear'),
                      tooltip: 'Suche leeren',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: onClear,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What is worn, one field per kind with how much of it is collected; the
/// chosen one says what the cards below are.
class _OutfitFields extends StatelessWidget {
  const _OutfitFields({
    required this.kinds,
    required this.selected,
    required this.wardrobe,
    required this.overview,
    required this.controller,
    required this.onTap,
    required this.beside,
    this.onRandomOutfit,
    this.art,
  });
  final List<WardrobeKind> kinds;
  final WardrobeKind selected;
  final Wardrobe wardrobe;
  final WardrobeOverview overview;
  final AppController controller;
  final RunnerArt? art;
  final ValueChanged<WardrobeKind> onTap;

  /// Beside the cards: the fields stand below each other.
  final bool beside;
  final VoidCallback? onRandomOutfit;

  @override
  Widget build(BuildContext context) {
    // Few enough fields to put the picture beside the words.
    final flat = beside || kinds.length < 3;
    final fields = [for (final kind in kinds) _field(context, kind, flat)];
    if (beside) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: StageSpace.s,
        children: [
          ...fields,
          if (onRandomOutfit != null)
            OutlinedButton.icon(
              key: const ValueKey('wardrobe-random-outfit'),
              onPressed: onRandomOutfit,
              icon: const Icon(Icons.shuffle, size: 20),
              label: const Text('Zufalls-Outfit'),
            ),
        ],
      );
    }
    final perRow = StageText.isLarge(context) ? 2 : 4;
    return Column(
      spacing: StageSpace.s,
      children: [
        for (var i = 0; i < fields.length; i += perRow)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: StageSpace.s,
              children: [
                for (final field in fields.skip(i).take(perRow))
                  Expanded(child: field),
              ],
            ),
          ),
      ],
    );
  }

  Widget _field(BuildContext context, WardrobeKind kind, bool flat) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final chosen = kind == selected;
    final colors = choiceColors(context, selected: chosen);
    final tally = overview.kinds[kind];
    final worn = wardrobe.worn(kind);
    final picture = SizedBox.square(
      dimension: 32,
      child: FlatBox(
        color: wardrobeInk,
        radius: 8,
        child: worn == null
            ? null
            : Padding(
                padding: const EdgeInsets.all(3),
                child: WardrobeItemArt(
                  item: worn.inRole(wardrobe.variantOf(worn)),
                  controller: controller,
                  art: art,
                  small: true,
                ),
              ),
      ),
    );
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: flat
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        // A long name shrinks within its line, so all names stand on one.
        SizedBox(
          height: MediaQuery.textScalerOf(
            context,
          ).scale(StageText.chip.fontSize! * StageText.chip.height!),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: flat ? Alignment.bottomLeft : Alignment.bottomCenter,
            child: Text(
              kind.singular,
              maxLines: 1,
              style: StageText.chip.copyWith(color: scheme.onSurface),
            ),
          ),
        ),
        // Without anything to count the line stays free: the fields are
        // alike in height, and their names on one line.
        Text(
          tally == null ? '' : '${tally.owned}/${tally.total}',
          maxLines: 1,
          style: StageText.small.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
    return Semantics(
      container: true,
      button: true,
      selected: chosen,
      label: [
        if (worn == null)
          kind.singular
        else
          '${kind.singular}: ${worn.unique || kind != WardrobeKind.character ? worn.name : nameInRole(worn.name, wardrobe.roleOf(worn))}',
        if (tally != null) '${tally.text} gesammelt',
      ].join(', '),
      excludeSemantics: true,
      onTap: () => onTap(kind),
      child: FlatTap(
        key: ValueKey('wardrobe-kind-${kind.name}'),
        onTap: () => onTap(kind),
        child: FlatBox(
          color: colors.fill,
          border: chosen ? StageTheme.orange : colors.border,
          borderWidth: chosen ? 2 : 1,
          child: Padding(
            padding: flat
                ? const EdgeInsets.all(StageSpace.s)
                : const EdgeInsets.symmetric(
                    horizontal: StageSpace.xs,
                    vertical: StageSpace.s,
                  ),
            child: flat
                ? Row(
                    children: [
                      picture,
                      const SizedBox(width: 10),
                      Flexible(child: words),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: StageSpace.xs,
                    children: [picture, words],
                  ),
          ),
        ),
      ),
    );
  }
}

/// The head of a group: its name and bar, how much of it is collected, and
/// whether it is open.
class _GroupHead extends StatelessWidget {
  const _GroupHead(
    this.group, {
    super.key,
    required this.open,
    required this.onTap,
  });
  final WardrobeGroup group;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final goal = group.total > 0;
    // Large text needs the whole line for the title.
    final below = StageText.isLarge(context);
    final count = group.complete
        ? TallyDone('alle ${group.total}', style: quiet)
        : Text(
            goal
                ? '${group.owned} von ${group.total}'
                : '${group.items.length}',
            style: quiet,
          );
    return Semantics(
      container: true,
      button: true,
      expanded: open,
      header: true,
      label: [
        group.title,
        if (goal) '${group.owned} von ${group.total} gesammelt',
        if (group.complete) 'komplett',
        ?group.note,
      ].join(', '),
      excludeSemantics: true,
      onTap: onTap,
      child: FlatTap(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: StageSpace.s),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (group.rarity case final rarity?) ...[
                            FlatBox(
                              color: rarity.color,
                              radius: 5,
                              child: const SizedBox.square(dimension: 10),
                            ),
                            const SizedBox(width: StageSpace.s),
                          ] else if (group.unique) ...[
                            const Icon(
                              Icons.diamond,
                              size: 16,
                              color: Color(0xFF9C7BEA),
                            ),
                            const SizedBox(width: 6),
                          ],
                          Flexible(
                            child: Text(
                              group.title,
                              style: StageText.rowStrong.copyWith(
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (group.note case final note?) Text(note, style: quiet),
                      if (below) count,
                      if (goal) ...[
                        const SizedBox(height: 6),
                        TallyBar(
                          group.owned / group.total,
                          color: StageTheme.orange,
                          height: 4,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: StageSpace.m),
                if (!below) count,
                const SizedBox(width: StageSpace.xs),
                Icon(
                  open ? Icons.expand_less : Icons.expand_more,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Fehlt noch: 6 Gold · 4 Rot", and whether their cards show.
class _MissingLine extends StatelessWidget {
  const _MissingLine({
    super.key,
    required this.catalog,
    required this.items,
    required this.open,
    required this.onTap,
  });
  final WardrobeCatalog catalog;
  final List<WardrobeItem> items;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = choiceColors(context, selected: false);
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final counts = <String, int>{};
    for (final i in items) {
      counts[i.rarity] = (counts[i.rarity] ?? 0) + 1;
    }
    final rarities = [
      for (final r in catalog.rarities.reversed)
        if (counts[r.id] case final n?) (r, n),
    ];
    final words = Wrap(
      spacing: StageSpace.m,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('Fehlt noch:', style: quiet),
        for (final (rarity, n) in rarities)
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: StageSpace.xs,
            children: [
              FlatBox(
                color: rarity.color,
                radius: 4,
                child: const SizedBox.square(dimension: 8),
              ),
              Text('$n ${rarity.name}', style: quiet),
            ],
          ),
      ],
    );
    final action = Text(
      open ? 'Ausblenden' : 'Zeigen',
      style: StageText.chip.copyWith(color: scheme.primary),
    );
    return Semantics(
      container: true,
      button: true,
      expanded: open,
      label:
          'Fehlt noch: ${rarities.map((r) => '${r.$2} ${r.$1.name}').join(', ')}, ${open ? 'ausblenden' : 'zeigen'}',
      excludeSemantics: true,
      onTap: onTap,
      child: FlatTap(
        onTap: onTap,
        child: FlatBox(
          color: colors.fill,
          border: colors.border,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: StageSpace.m,
                vertical: StageSpace.s,
              ),
              child: StageText.isLarge(context)
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: StageSpace.xs,
                      children: [words, action],
                    )
                  : Row(
                      spacing: StageSpace.m,
                      children: [
                        Expanded(child: words),
                        action,
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

part of '../wardrobe_screen.dart';

/// The details of everything without a page of its own: what is missing
/// keeps its secret, but says where it can come from.
extension _ItemSheet on _WardrobeScreenState {
  /// Where a missing collectible [item] can come from (crates, trades).
  List<String> _sourcesOf(Wardrobe w, WardrobeItem item) {
    final sources = <String>[];
    if (_targets && w.crateTargets.isNotEmpty) {
      if (w.crateTargets.any((t) => t.isRandom)) {
        sources.add('Zufallskiste');
      }
      if (!item.generalCrateOnly &&
          item.kind == WardrobeKind.character &&
          item.role != null) {
        final role = item.role!;
        if (role.isFunction) {
          final tech = w.crateTargets
              .where((t) => t.kind == CrateTargetKind.tech)
              .firstOrNull;
          if (tech != null) sources.add(tech.title);
        } else if (role.play != null) {
          final playTarget = w.crateTargets
              .where(
                (t) =>
                    t.kind == CrateTargetKind.play &&
                    t.play == role.play &&
                    (t.year == null ||
                        role.year == null ||
                        t.year == role.year),
              )
              .firstOrNull;
          if (playTarget != null) sources.add('Kiste „${playTarget.title}“');
        }
      }
    } else {
      sources.add('Kostümkisten');
    }
    if (_dupes) {
      final trade = w.trades
          .where((t) => item.rarities.contains(t.to))
          .firstOrNull;
      if (trade != null) {
        sources.add('Tauschvertrag (${gageText(trade.cost)})');
      }
    }
    return sources;
  }

  /// An owned figure gets a page of its own; everything else (and what is
  /// still missing, which keeps its secret) the details below.
  void _details(WardrobeItem item) {
    final w = _wardrobe!;
    _markSeen(item.id);
    if (item.kind == WardrobeKind.character && w.owns(item)) {
      openFigureDetail(
        context,
        wardrobe: w,
        item: item,
        controller: controller,
        art: _base,
        busy: _busy,
        dupes: _dupes,
        onWear: _wear,
        onMissingTap: (missing) {
          Navigator.pop(context);
          _details(missing);
        },
      );
      return;
    }
    final catalog = w.catalog;
    final owned = w.owns(item);
    final worn = w.worn(item.kind)?.id == item.id;
    final hint =
        w.lockDetail(item) ?? rewardHint(w, item) ?? uniqueHint(w, item);
    final rarities = catalog.raritiesOf(item);
    final label = catalog.labelOf(item);
    final shiny = owned && w.isShiny(item);
    final cost = _dupes ? w.buyCost(item) : null;
    final milestone = item.reward ? w.ensemble?.rewardOf(item) : null;
    final unique = uniqueProgressOf(w, item);
    final lockProgress =
        !owned && !item.unique && !item.reward && item.lockHint == null
        ? w.lockProgress(catalog.rarityOf(item))
        : null;
    final sources = !owned && !item.unique && !item.reward && hint == null
        ? _sourcesOf(w, item)
        : const <String>[];
    final canGoToCrates =
        !owned && !item.unique && !item.reward && hint == null;
    final showUniqueParts =
        !owned && item.unique && unique != null && !unique.itemSet;
    var replay = 0;
    showModalBottomSheet<void>(
      isScrollControlled: true,
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 96,
                    height: 120,
                    // A tap lets the light pass over it again.
                    child: StatefulBuilder(
                      builder: (context, setState) => GestureDetector(
                        excludeFromSemantics: true,
                        onTap: () => setState(() => replay++),
                        child: WardrobeCard(
                          item: item,
                          wardrobe: w,
                          controller: controller,
                          art: _base,
                          worn: worn,
                          animateShine: true,
                          replay: replay,
                          showRole: false,
                          small: true,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          owned || item.reward
                              ? item.name
                              : item.unique
                              ? '???'
                              : 'Noch nicht gefunden',
                          style: Theme.of(sheetContext).textTheme.titleLarge,
                        ),
                        // "als Lucy · Creepshow 2026": the worn role; a
                        // unique figure is the character itself.
                        if (owned)
                          if (w.roleOf(item) case final playing?)
                            Text(
                              item.unique
                                  ? uniqueRoleLine(playing, unique)
                                  : playing.line,
                              key: const ValueKey('wardrobe-role'),
                              style: Theme.of(
                                sheetContext,
                              ).textTheme.titleSmall,
                            ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            item.kind.singular,
                            ...rarities.map((r) => r.name),
                          ].join(' · '),
                          style: TextStyle(
                            color: legibleColor(
                              rarities.first.color,
                              Theme.of(sheetContext).colorScheme.surface,
                              minimum: 3,
                            ),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (shiny)
                          const Padding(
                            padding: EdgeInsets.only(top: 2),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.auto_awesome,
                                  size: 16,
                                  color: Color(0xFFE4AE39),
                                ),
                                SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    'Glanz-Version',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (owned && label != null) Text(label),
                        if (skinRunHint(w, item) case final text? when _dupes)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(text),
                          ),
                        if (owned && item.rarityReason != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              item.rarityReason!,
                              style: Theme.of(sheetContext).textTheme.bodySmall,
                            ),
                          ),
                        if (owned && item.placeholder)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              'Platzhalter: die eigene Grafik kommt noch.',
                              style: Theme.of(sheetContext).textTheme.bodySmall,
                            ),
                          ),
                        if (milestone != null && owned)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              'Ensemble-Belohnung für ${kmText(milestone.meters)} gemeinsam.',
                            ),
                          ),
                        if (owned && item.unique)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(uniqueUnlockText(unique, item)),
                          ),
                        if (hint != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              item.reward && milestone?.reached != true
                                  ? '$hint: für alle, sobald das Ensemble so weit gelaufen ist.'
                                  : item.unique
                                  ? unique?.itemSet == true
                                        ? '$hint. Wer alle ${unique!.itemNoun!.many} hat, bekommt die Unique-Figur dazu – nicht aus Kisten.'
                                        : unique?.allTechnicians == true
                                        ? '$hint. Wer alle Techniker hat, bekommt die Unique-Figur dazu. Sie kommt nicht aus Kisten.'
                                        : '$hint. Wer alle Rollen ${unique?.several == true ? 'dieser Stücke' : 'des Stücks'} hat, bekommt die Unique-Figur dazu – nicht aus Kisten.'
                                  : hint,
                            ),
                          )
                        else if (!owned)
                          const Padding(
                            padding: EdgeInsets.only(top: 6),
                            child: Text(
                              'Kommt vielleicht aus der nächsten Kostümkiste.',
                            ),
                          ),
                        if (lockProgress != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              'Fortschritt zum Freischalten: ${lockProgress.$1}/${lockProgress.$2}',
                              key: const ValueKey('wardrobe-lock-progress'),
                              style: Theme.of(sheetContext).textTheme.bodySmall,
                            ),
                          ),
                        // Across plays: how far each of them is.
                        if (!owned && unique != null && unique.several)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              unique.parts.map((p) => p.line).join(' · '),
                              key: const ValueKey('wardrobe-unique-parts'),
                              style: Theme.of(sheetContext).textTheme.bodySmall,
                            ),
                          ),
                        if (!owned &&
                            hint == null &&
                            _dupes &&
                            cost == null &&
                            !item.reward &&
                            !item.unique)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              '${catalog.rarityOf(item).name} gibt es nur aus Kisten und Tauschverträgen.',
                              style: Theme.of(sheetContext).textTheme.bodySmall,
                            ),
                          ),
                        if (sources.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              'Fundorte: ${sources.join(' · ')}',
                              key: const ValueKey('wardrobe-source'),
                              style: Theme.of(sheetContext).textTheme.bodySmall
                                  ?.copyWith(
                                    color: Theme.of(
                                      sheetContext,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              if (owned && !worn) ...[
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _busy
                      ? null
                      : () {
                          Navigator.pop(sheetContext);
                          _wear(item);
                        },
                  icon: const Icon(Icons.checkroom),
                  label: const Text('Anlegen'),
                ),
              ],
              if (showUniqueParts) ...[
                const SizedBox(height: 16),
                if (unique.allTechnicians)
                  OutlinedButton.icon(
                    key: const ValueKey('wardrobe-unique-show-missing'),
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      _jumpToMissingPlay(wardrobeTech);
                    },
                    icon: const Icon(Icons.filter_list),
                    label: const Text('Fehlende Techniker anzeigen'),
                  )
                else if (unique.several)
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (i, p) in () {
                        final open = unique.parts
                            .where((p) => p.have < p.total)
                            .toList();
                        return open.isEmpty ? unique.parts : open;
                      }().indexed)
                        OutlinedButton.icon(
                          key: i == 0
                              ? const ValueKey('wardrobe-unique-show-missing')
                              : ValueKey(
                                  'wardrobe-unique-show-missing-${p.production}',
                                ),
                          onPressed: () {
                            Navigator.pop(sheetContext);
                            _jumpToMissingPlay(p.production);
                          },
                          icon: const Icon(Icons.filter_list),
                          label: Text('Fehlende: ${p.production}'),
                        ),
                    ],
                  )
                else
                  OutlinedButton.icon(
                    key: const ValueKey('wardrobe-unique-show-missing'),
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      _jumpToMissingPlay(unique.production);
                    },
                    icon: const Icon(Icons.filter_list),
                    label: const Text('Fehlende Rollen anzeigen'),
                  ),
              ],
              // Too little gage: what it costs and what is missing, no
              // disabled button.
              if ((cost != null && hint == null && w.gage >= cost) ||
                  canGoToCrates) ...[
                const SizedBox(height: 20),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (cost != null && hint == null && w.gage >= cost)
                      FilledButton.tonalIcon(
                        key: const ValueKey('wardrobe-buy'),
                        onPressed: _busy
                            ? null
                            : () {
                                Navigator.pop(sheetContext);
                                _buy(item, cost);
                              },
                        icon: const Icon(Icons.shopping_bag_outlined),
                        label: Text('Gezielt holen · ${gageText(cost)}'),
                      ),
                    if (canGoToCrates)
                      OutlinedButton.icon(
                        key: const ValueKey('wardrobe-to-crates'),
                        onPressed: () {
                          Navigator.pop(sheetContext);
                          _tabs?.animateTo(1);
                        },
                        icon: const Icon(Icons.inventory_2_outlined),
                        label: Text(
                          _waitingCrates > 0
                              ? 'Zu den Kisten ($_waitingCrates)'
                              : 'Zu den Kisten',
                        ),
                      ),
                  ],
                ),
              ],
              if (cost != null && hint == null && w.gage < cost)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    'Gezielt holen kostet ${gageText(cost)} – dir fehlen noch ${gageText(cost - w.gage)}. Gage gibt es für Duplikate.',
                    key: const ValueKey('wardrobe-buy-missing'),
                    style: Theme.of(sheetContext).textTheme.bodySmall?.copyWith(
                      color: Theme.of(
                        sheetContext,
                      ).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              if (!owned &&
                  item.lockHint != null &&
                  w.stageCalendar != null &&
                  w.stageCalendar!.active) ...[
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  key: const ValueKey('wardrobe-open-calendar'),
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    _openCalendar();
                  },
                  icon: const Icon(Icons.calendar_month_outlined),
                  label: Text(w.stageCalendar!.copy.entryCta),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

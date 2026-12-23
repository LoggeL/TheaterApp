part of '../wardrobe_screen.dart';

/// The tab with the crates, the gage and the ways to more crates.
extension _CratesTab on _WardrobeScreenState {
  /// The crates: what waits to be opened, the gage and its price list,
  /// the next crate of the own runs and the ways to more crates.
  Widget _rewards(BuildContext context) {
    final w = _wardrobe!;
    final theme = Theme.of(context);
    final ways = <Widget>[
      if (_missions)
        _goalSection(
          id: 'missions',
          icon: Icons.flag_outlined,
          title: 'Tagesmissionen',
          summary: w.progress.missionCrates > 0
              ? w.progress.missionCrates == 1
                    ? '1 Missionskiste bereit'
                    : '${w.progress.missionCrates} Missionskisten bereit'
              : 'Deine Aufgaben für heute',
          controller: _missionsController,
          sectionKey: _missionsSectionKey,
          child: DailyMissionsCard(
            controller: controller,
            crates: w.progress.missionCrates,
            collectibleNames:
                w.worn(WardrobeKind.backdrop)?.collectibleNames ?? const {},
            showCalendarEntry: false,
            onOpenCrate: _busy ? null : () => _open(mission: true),
            onChanged: (m) {
              if (m.justCompletedAll &&
                  m.dailyReward?.isItem == true &&
                  mounted &&
                  !_loading) {
                _load();
              }
            },
          ),
        ),
      if (_ensemble && w.ensemble != null)
        _goalSection(
          id: 'ensemble',
          icon: Icons.groups_outlined,
          title: 'Ensemble',
          summary: w.progress.ensembleCrates > 0
              ? w.progress.ensembleCrates == 1
                    ? '1 Ensemble-Kiste bereit'
                    : '${w.progress.ensembleCrates} Ensemble-Kisten bereit'
              : 'Gemeinsam ${kmText(w.ensemble!.meters)} gelaufen',
          child: EnsembleCard(
            wardrobe: w,
            controller: controller,
            art: _base,
            onOpen: _busy ? null : () => _open(ensemble: true),
            onReward: _details,
          ),
        ),
      if (_packs && w.packGoals.isNotEmpty)
        _goalSection(
          id: 'packs',
          icon: Icons.collections_outlined,
          title: 'Skinpacks',
          summary: switch ((
            w.packCrates,
            w.packGoals.where((g) => !g.reached).length,
          )) {
            (1, _) => '1 Set-Kiste bereit',
            (final n, _) when n > 1 => '$n Set-Kisten bereit',
            (_, 0) => 'Alle Ziele erreicht',
            (_, 1) => '1 Ziel läuft',
            (_, final n) => '$n Ziele laufen',
          },
          child: PackGoalsCard(
            goals: w.packGoals,
            onOpen: _busy ? null : (goal) => _open(packGoal: goal),
          ),
        ),
      if (_gala && w.gala.trophies.isNotEmpty)
        _goalSection(
          id: 'gala',
          icon: Icons.theater_comedy_outlined,
          title: 'Monatsgala',
          summary: w.gala.trophies.length == 1
              ? '1 Maske in der Vitrine'
              : '${w.gala.trophies.length} Masken in der Vitrine',
          child: GalaVitrineCard(
            gala: w.gala,
            controller: controller,
            art: _base,
            showCrates: false,
          ),
        ),
    ];
    return ListView(
      key: const PageStorageKey('wardrobe-rewards'),
      padding: pagePadding(context, maxWidth: 640, top: 16),
      children: [
        if (_readyCrates(w) case final ready?) ...[
          ready,
          const SizedBox(height: 12),
        ],
        if (_dupes) ...[_gage(context, w), const SizedBox(height: 12)],
        _crates(context, w),
        if (ways.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
            child: Text(
              'Wege zu mehr Kisten',
              style: theme.textTheme.titleSmall,
            ),
          ),
          for (final (i, way) in ways.indexed) ...[
            if (i > 0) const SizedBox(height: 12),
            way,
          ],
        ],
        const SizedBox(height: 32),
      ],
    );
  }

  /// The gage and what it buys, prices straight from the server: the
  /// crate, the Tauschverträge and the way to a chosen item.
  Widget _gage(BuildContext context, Wardrobe w) {
    final price = _gageCrates ? w.catalog.dupes.crateGage : null;
    final surface = Theme.of(context).colorScheme.surface;
    final aimed = _targets && w.crateTargets.isNotEmpty;
    // Single pass over collectible items for both min buy cost and trade counts.
    int? minCost;
    final missingByRarity = <String, int>{};
    for (final i in w.catalog.collectible) {
      if (!w.counts(i)) continue;
      if (!w.owns(i) && i.lockHint == null) {
        for (final r in i.rarities) {
          missingByRarity[r] = (missingByRarity[r] ?? 0) + 1;
        }
      }
      if (w.buyCost(i) case final cost?) {
        if ((w.lockHint(i) ?? rewardHint(w, i) ?? uniqueHint(w, i)) == null) {
          if (minCost == null || cost < minCost) minCost = cost;
        }
      }
    }
    GageOffer trade(TradeOption t) {
      final to = _rarity(w, t.to);
      final remaining = missingByRarity[t.to] ?? 0;
      final subtitle = switch (remaining) {
        1 => 'Tauschvertrag · noch 1 offen (garantiert!)',
        final n when n > 1 => 'Tauschvertrag · noch $n offen',
        _ => 'Tauschvertrag',
      };
      return GageOffer(
        id: 'trade-${t.to}',
        action: 'trade-${t.to}',
        title: 'Neues ${to.name}-Teil',
        subtitle: subtitle,
        // The server's price, never worked out here.
        price: t.cost,
        verb: 'Tauschvertrag für ein neues ${to.name}-Teil',
        order: 1 + to.rank,
        trade: true,
        leading: GageOfferIcon(
          Icons.handshake_outlined,
          color: legibleColor(to.color, surface, minimum: 3),
        ),
        onBuy: () => _tradeOffer(t),
      );
    }

    return GageCard(
      gage: w.gage,
      gala: _gala,
      complete: _overviewOf(w).all.complete,
      busy: _busy,
      offers: [
        if (price != null)
          GageOffer(
            id: 'crate',
            action: 'wardrobe-buy-crate',
            title: 'Kostümkiste',
            subtitle: aimed
                ? 'Zufall, ein Stück oder Technik – du wählst · öffnet sofort'
                : 'Zufällig aus dem ganzen Fundus · öffnet sofort',
            price: price,
            verb: 'Kostümkiste kaufen',
            leading: const GageOfferIcon(
              Icons.inventory_2,
              color: StageTheme.orange,
            ),
            onBuy: () => _buyCrate(price),
          ),
        for (final t in w.trades) trade(t),
      ],
      shop: minCost == null
          ? null
          : GageShop(
              from: minCost,
              onShow: () => _showCollection(
                WardrobeFilter(
                  ownership: WardrobeOwnership.missing,
                  sort: _filter.value.sort,
                ),
              ),
            ),
    );
  }

  /// Every available crate has its one place to open, before everything
  /// else, including rewards from earlier days.
  Widget? _readyCrates(Wardrobe w) {
    final theme = Theme.of(context);
    final actions = <({String id, Widget label, IconData icon, int count, VoidCallback open})>[
      if (w.progress.crates > 0 && (_dupes || !w.progress.complete))
        (
          id: 'own',
          label: Text(
            'Kostümkiste öffnen${w.progress.crates > 1 ? ' (${w.progress.crates})' : ''}',
          ),
          icon: Icons.inventory_2_outlined,
          count: w.progress.crates,
          open: _openOwn,
        ),
      if (_missions && w.progress.missionCrates > 0)
        (
          id: 'mission',
          label: Text(
            'Missionskiste öffnen${w.progress.missionCrates > 1 ? ' (${w.progress.missionCrates})' : ''}',
          ),
          icon: Icons.flag_outlined,
          count: w.progress.missionCrates,
          open: () => _open(mission: true),
        ),
      if (_ensemble && w.ensemble != null && w.progress.ensembleCrates > 0)
        (
          id: 'ensemble',
          label: Text(
            'Ensemble-Kiste öffnen${w.progress.ensembleCrates > 1 ? ' (${w.progress.ensembleCrates})' : ''}',
          ),
          icon: Icons.groups_outlined,
          count: w.progress.ensembleCrates,
          open: () => _open(ensemble: true),
        ),
      // Two lines: which event the crate thanks for.
      if (_eventCrates)
        for (final event in w.eventCrates)
          (
            id: 'event-${event.eventId}',
            label: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Termin-Kiste öffnen', style: theme.textTheme.labelLarge),
                if (eventCrateEvent(event) case final what when what.isNotEmpty)
                  Text(
                    what,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
            icon: Icons.event_available,
            count: 1,
            open: () => _open(event: event),
          ),
      if (_gala && w.gala.crates > 0)
        (
          id: 'gala',
          label: Text(
            'Gala-Kiste öffnen${w.gala.crates > 1 ? ' (${w.gala.crates})' : ''}',
          ),
          icon: Icons.theater_comedy_outlined,
          count: w.gala.crates,
          open: () => _open(gala: true),
        ),
      if (_weekly && w.weekly.crates > 0)
        (
          id: 'weekly',
          label: Text(
            'Wochenkiste öffnen${w.weekly.crates > 1 ? ' (${w.weekly.crates})' : ''}',
          ),
          icon: Icons.emoji_events_outlined,
          count: w.weekly.crates,
          open: () => _open(weekly: true),
        ),
      if (_packs)
        for (final goal in w.packGoals)
          if (goal.crates > 0)
            (
              id: 'pack-${goal.releaseId}',
              label: Text(
                'Set-Kiste öffnen: ${goal.name}${goal.crates > 1 ? ' (${goal.crates})' : ''}',
              ),
              icon: Icons.collections_outlined,
              count: goal.crates,
              open: () => _open(packGoal: goal),
            ),
    ];
    if (actions.isEmpty) return null;
    final inset = wardrobeInset(context);
    return Card(
      key: const ValueKey('wardrobe-ready-crates'),
      child: Padding(
        padding: EdgeInsets.all(inset),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Bereit zum Öffnen',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                // What the buttons below open, nothing else.
                Text(
                  '${actions.fold(0, (sum, a) => sum + a.count)}',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            if (_eventCrates && w.eventCrates.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  'Danke fürs Dabeisein! Für jeden Termin, bei dem du da warst, gibt es eine Kiste – nur für dich.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            for (final action in actions) ...[
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                key: ValueKey('wardrobe-ready-${action.id}'),
                style: FilledButton.styleFrom(
                  alignment: Alignment.centerLeft,
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                ),
                onPressed: _busy ? null : action.open,
                icon: Icon(action.icon),
                label: action.label,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _goalSection({
    required String id,
    required IconData icon,
    required String title,
    required String summary,
    required Widget child,
    ExpansibleController? controller,
    Key? sectionKey,
  }) => Card(
    key: sectionKey,
    clipBehavior: Clip.antiAlias,
    child: ExpansionTile(
      key: PageStorageKey('wardrobe-$id-section'),
      controller: controller,
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(summary),
      shape: const Border(),
      collapsedShape: const Border(),
      children: [child],
    ),
  );

  /// A crate of the own runs: with crate targets first the choice
  /// (Zufallskiste, a play or the Technik-Kiste), else the Zufallskiste.
  Future<void> _openOwn() async {
    final w = _wardrobe;
    if (w == null) return;
    if (!_targets || w.crateTargets.isEmpty) return _open();
    final target = await chooseCrateTarget(
      context,
      controller: controller,
      wardrobe: w,
      art: _base,
    );
    if (target != null && mounted) await _open(target: target);
  }

  /// The next crate of the own runs: how far it is, the Tagesbonus, and
  /// folded the chances and details. It opens with the ready crates.
  Widget _crates(BuildContext context, Wardrobe w) {
    final theme = Theme.of(context);
    final p = w.progress;
    final quiet = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final inset = wardrobeInset(context);
    return Card(
      key: const ValueKey('wardrobe-next-crate'),
      child: Padding(
        padding: EdgeInsets.fromLTRB(inset, inset, inset, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.inventory_2_outlined,
                  color: StageTheme.orange,
                  size: 28,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    p.complete && !_dupes
                        ? 'Fundus komplett'
                        : 'Nächste Kostümkiste',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            LinearProgressIndicator(
              value: p.complete ? 1 : p.fraction,
              minHeight: 6,
              borderRadius: BorderRadius.circular(6),
            ),
            const SizedBox(height: 8),
            Text(nextCrateText(p), style: theme.textTheme.bodyMedium),
            if (_bonus && p.bonusOpen)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  key: const ValueKey('wardrobe-daily-bonus'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.wb_sunny_outlined,
                      size: 16,
                      color: StageTheme.accentText(
                        StageTheme.amber,
                        theme.brightness,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(child: Text(dailyBonusHint, style: quiet)),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            ExpansionTile(
              key: const PageStorageKey('wardrobe-crate-details'),
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 16),
              title: Text(
                'Chancen & Details',
                style: theme.textTheme.bodyMedium,
              ),
              shape: const Border(),
              collapsedShape: const Border(),
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 10,
                  children: [
                    Text(
                      crateDistanceText(p, showBonus: _bonus),
                      style: theme.textTheme.bodySmall,
                    ),
                    if (p.complete && _dupes)
                      Text(
                        roleFiguresAvailable(controller)
                            ? 'Fundus komplett – Kisten bringen jetzt Glanz oder Gage.'
                            : 'Fundus komplett – Kisten bringen jetzt Rollen, Glanz oder Gage.',
                        style: theme.textTheme.bodySmall,
                      )
                    else if (p.complete && p.crates > 0)
                      Text(
                        'Deine Kisten bleiben zu, bis es Neues im Fundus gibt.',
                        style: theme.textTheme.bodySmall,
                      ),
                    if (_targets && w.crateTargets.length > 1)
                      Text(
                        'Beim Öffnen wählst du: Zufallskiste mit allem und mehr Glanz, oder gezielt ein Stück bzw. die Technik.',
                        key: const ValueKey('wardrobe-targets-hint'),
                        style: theme.textTheme.bodySmall,
                      ),
                    if (_eventCrates)
                      Text(
                        'Termin-Kisten: Für jeden Termin, bei dem du da warst, gibt es eine Kiste – nur für dich.',
                        style: theme.textTheme.bodySmall,
                      ),
                    _odds(context, w),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// The chance of each rarity, available before opening a crate.
  Widget _odds(BuildContext context, Wardrobe w) {
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final catalog = w.catalog;
    final lockedNotes = [
      for (final r in catalog.rarities.reversed)
        if (w.lockedRarities.contains(r.id) &&
            catalog.hasCollectibleRarity(r.id))
          if ((w.lockProgress(r), r.hint) case (
            final progress,
            final hint,
          ) when progress != null || hint != null)
            (
              r.id,
              [
                '${r.name} freischalten',
                if (progress != null) '${progress.$1}/${progress.$2}',
                ?hint,
              ].join(' · '),
            ),
    ];
    final dupeGage = _dupes
        ? [
            for (final r in catalog.rarities)
              if (r.gage > 0 && catalog.hasCollectibleRarity(r.id))
                '${r.name} ${r.gage}',
          ]
        : const <String>[];
    const shineLabels = [
      ('targeted', 'Gezielt'),
      ('mission', 'Mission'),
      ('ensemble', 'Ensemble'),
      ('event', 'Termin'),
      ('weekly', 'Woche'),
      ('gala', 'Gala'),
    ];
    final baseShine = catalog.dupes.shinyChance;
    final extraShines = _dupes
        ? [
            for (final (key, label) in shineLabels)
              if (catalog.dupes.shinyChances[key] case final rate?
                  when (rate - baseShine).abs() > 1e-6)
                '$label ${_percent(rate)}',
          ]
        : const <String>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final r in catalog.rarities.reversed)
              if (catalog.hasCollectibleRarity(r.id))
                Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: CircleAvatar(backgroundColor: r.color, radius: 6),
                  label: Text(
                    w.lockedRarities.contains(r.id)
                        ? '${r.name}: gesperrt'
                        : '${r.name}: ${_percent(catalog.chance(r, w.lockedRarities))}',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
            if (_dupes)
              Chip(
                visualDensity: VisualDensity.compact,
                avatar: const Icon(
                  Icons.auto_awesome,
                  size: 14,
                  color: Color(0xFFE4AE39),
                ),
                label: Text(
                  catalog.dupes.shinyPerRun > 0
                      ? 'Zufallskiste ab ${_percent(baseShine)} Glanz'
                      : 'Glanz: ${_percent(baseShine)}',
                  style: theme.textTheme.bodySmall,
                ),
              ),
          ],
        ),
        for (final (id, text) in lockedNotes)
          Text(text, key: ValueKey('wardrobe-odds-locked-$id'), style: quiet),
        if (dupeGage.isNotEmpty)
          Text(
            'Duplikat-Gage: ${dupeGage.join(' · ')}',
            key: const ValueKey('wardrobe-odds-gage'),
            style: quiet,
          ),
        if (extraShines.isNotEmpty)
          Text(
            'Glanz nach Kiste: Zufall ${_percent(baseShine)} · ${extraShines.join(' · ')}',
            key: const ValueKey('wardrobe-odds-shine'),
            style: quiet,
          ),
        if (_dupes && catalog.dupes.shinyPerRun > 0)
          Text(
            'Jeder abgeschlossene Lauf erhöht die Glanzchance der angelegten Skins um '
            '${shineRateText(catalog.dupes.shinyPerRun)} Prozentpunkte auf höchstens 100 %. '
            'Der Bonus gilt, wenn du denselben Skin wieder ziehst. '
            'Frühere Läufe zählen, soweit die Figur gespeichert wurde.',
            key: const ValueKey('wardrobe-odds-skin-runs'),
            style: quiet,
          ),
      ],
    );
  }
}

final _percentOneDecimal = NumberFormat('0.0', 'de');
final _percentWhole = NumberFormat('0', 'de');

String _percent(double share) {
  final p = share * 100;
  final decimal = p < 10 || (p - p.round()).abs() >= .05;
  return '${(decimal ? _percentOneDecimal : _percentWhole).format(p)} %';
}

WardrobeRarity _rarity(Wardrobe w, String id) =>
    w.catalog.rarity(id) ?? WardrobeRarity.unknown;

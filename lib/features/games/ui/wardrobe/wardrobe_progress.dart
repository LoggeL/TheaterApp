part of '../wardrobe_screen.dart';

/// The tab with the numbers: the collection by rarity and by play, the
/// crates and the own runs.
extension _ProgressTab on _WardrobeScreenState {
  Widget _numbers(BuildContext context) {
    final theme = Theme.of(context);
    final w = _wardrobe!;
    final s = w.stats;
    final overview = _overviewOf(w);
    final most = s.deaths.isEmpty ? 1 : s.deaths.first.$2;
    Widget figure(String label, String value) => Expanded(
      child: Column(
        children: [
          Text(value, style: theme.textTheme.headlineSmall),
          Text(
            label,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
    return ListView(
      key: const PageStorageKey('wardrobe-stats'),
      padding: pagePadding(context, maxWidth: 640, top: 16),
      children: [
        CollectionSummaryCard(
          overview: overview,
          waitingCrates: _waitingCrates,
          onCrates: () => _tabs?.animateTo(1),
          onSelectRarity: (rarity) => _showCollection(
            WardrobeFilter(rarity: rarity, sort: _filter.value.sort),
          ),
        ),
        if (overview.plays.isNotEmpty)
          PlayProgressList(
            plays: overview.plays,
            onSelect: (p) => _showCollection(
              WardrobeFilter(
                play: p.technicians ? wardrobeTech : p.production,
                sort: _filter.value.sort,
              ),
            ),
          ),
        const SizedBox(height: StageSpace.xl),
        CrateBalanceCard(
          opened: w.progress.opened,
          earned: w.progress.earned,
          shiny: w.shiny.where((id) => w.catalog.item(id) != null).length,
          gageEarned: _dupes ? w.gageEarned : null,
          duplicates: w.stats.duplicates,
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
            child: Row(
              children: [
                figure(
                  s.rounds == 1 ? 'Versuch' : 'Versuche',
                  _number.format(s.rounds),
                ),
                figure('Gesamtstrecke', metersText(s.meters)),
                figure('Bestwert', _number.format(s.best)),
              ],
            ),
          ),
        ),
        if (s.creditedMeters > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text(
              'Davon ${metersText(s.creditedMeters)} als Gutschrift für frühere Läufe (150 m je Lauf).',
              style: theme.textTheme.bodySmall,
            ),
          ),
        // Crate points (`runnerCratePoints`): what the crates count, apart
        // from the metres of the Gesamtstrecke.
        if (_wardrobe!.progress.points case final points?) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text(
              [
                'Kistenpunkte gesamt: ${pointsText(points.total)}',
                'aus Läufen ${_number.format(points.runs)}',
                if (points.bonus > 0)
                  'Tagesbonus ${_number.format(points.bonus)}',
                if (points.missions > 0)
                  'Missionen ${_number.format(points.missions)}',
              ].join(' · '),
              key: const ValueKey('wardrobe-points-total'),
              style: theme.textTheme.bodySmall,
            ),
          ),
          if (points.base > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
              child: Text(
                s.crateMeters > 0
                    ? 'Davon ${pointsText(points.base)} aus deiner früheren Kistenstrecke (${metersText(s.crateMeters)}): gleich viele Kisten, gleicher Stand bis zur nächsten.'
                    : 'Davon ${pointsText(points.base)} aus deiner früheren Kistenstrecke.',
                key: const ValueKey('wardrobe-points-base'),
                style: theme.textTheme.bodySmall,
              ),
            ),
        ]
        // The Tagesbonus is not in the Gesamtstrecke: it counts only for
        // the crates (the Kistenstrecke).
        else if (_bonus)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text(
              'Tagesbonus gesamt: ${metersText(s.bonusMeters)} · zählt nur für die Kisten (Kistenstrecke ${metersText(_wardrobe!.progress.meters)}).',
              key: const ValueKey('wardrobe-bonus-total'),
              style: theme.textTheme.bodySmall,
            ),
          ),
        if (_missions && !_wardrobe!.progress.inPoints)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
            child: Text(
              'Tagesmissionen gesamt: ${metersText(s.missionMeters)} · zählen wie der Tagesbonus nur für die Kisten.',
              key: const ValueKey('wardrobe-mission-total'),
              style: theme.textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Gestorben an', style: theme.textTheme.titleMedium),
                const SizedBox(height: 12),
                if (s.deaths.isEmpty && s.unknown == 0)
                  const Text(
                    'Noch nichts – oder alles vor der Aufschlüsselung.',
                  ),
                for (final (kind, count) in s.deaths)
                  _deathRow(context, kind, count, most),
                if (s.unknown > 0)
                  _plainRow(context, 'Unbekannt (ältere App)', s.unknown),
                if (s.untracked > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      s.untracked == 1
                          ? '1 früherer Lauf ohne Aufschlüsselung'
                          : '${_number.format(s.untracked)} frühere Läufe ohne Aufschlüsselung',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _deathRow(
    BuildContext context,
    ObstacleKind kind,
    int count,
    int most,
  ) => Padding(
    key: ValueKey('death-${kind.name}'),
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        SizedBox(
          width: 40,
          height: 40,
          child: ObstacleIcon(kind, art: _dressed ?? _base),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(obstacleName(kind))),
                  Text('$count×'),
                ],
              ),
              const SizedBox(height: 4),
              TallyBar(count / most, color: StageTheme.orange),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _plainRow(BuildContext context, String label, int count) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        const SizedBox(width: 40, height: 40, child: Icon(Icons.help_outline)),
        const SizedBox(width: 12),
        Expanded(child: Text(label)),
        Text('$count×'),
      ],
    ),
  );
}

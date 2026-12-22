part of '../stage_runner_screen.dart';

String _pickupLabel(PickupKind kind) => switch (kind) {
  PickupKind.rose => 'Rose',
  PickupKind.mask => 'Maske',
  PickupKind.star => 'Stern des Abends',
};

/// The menu before and after a run.
extension _RunnerMenu on _StageRunnerScreenState {
  /// The menu before and after a run: the countdown to a content drop less
  /// than a day away, the hero (or the last run's result), then the own
  /// standing, the Ensemble-Strecke, the Tagesmissionen and the rankings.
  /// Wide enough, the hero stays on the left and the rest scrolls beside it.
  Widget _menuBody(BuildContext context) {
    final lead = _phase == _Phase.intro ? _hero(context) : _result(context);
    // The drop countdown comes first: above the hero on phones, on top of
    // the column beside it on wide screens.
    final drop = _nextDropCard();
    final outboxBanner = _phase == _Phase.intro ? _outboxBanner(context) : null;
    final rest = [
      ?outboxBanner,
      if (_weeklyShown) _weeklyCard(),
      ?_stand(context),
      ?_ensembleStrip(),
      if (_missionsOn && (_phase == _Phase.intro || _missions != null))
        _missionsCard(),
      _ranking(context),
      if (_phase == _Phase.intro) _rules(context),
    ];
    List<Widget> spaced(List<Widget> items) => [
      for (final (i, w) in items.indexed) ...[
        if (i > 0) const SizedBox(height: 16),
        w,
      ],
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        if (kIsWeb && _phase == _Phase.intro) {
          _schedulePrewarm(
            constraints.biggest,
            MediaQuery.devicePixelRatioOf(context),
          );
        }
        final safe = MediaQuery.paddingOf(context);
        if (constraints.maxWidth < _twoColumns) {
          final pad = pagePadding(context, maxWidth: 640, top: 16);
          return ListView(
            padding: EdgeInsets.fromLTRB(
              max(pad.left, safe.left + 16),
              pad.top,
              max(pad.right, safe.right + 16),
              pad.bottom + safe.bottom,
            ),
            children: spaced([?drop, lead, ...rest]),
          );
        }
        final pad = pagePadding(context, maxWidth: 1040, top: 16);
        final leadWidth = constraints.maxWidth >= 960 ? 380.0 : 320.0;
        return Padding(
          padding: EdgeInsets.only(
            left: max(pad.left, safe.left + 16),
            right: max(pad.right, safe.right + 16),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: leadWidth,
                child: SingleChildScrollView(
                  key: const ValueKey('runner-lead'),
                  // Keep the Scaffold's PrimaryScrollController for the main
                  // list beside it; two vertical scrollables must not share
                  // the same primary controller on mobile platforms.
                  primary: false,
                  padding: EdgeInsets.only(
                    top: pad.top,
                    bottom: 16 + safe.bottom,
                  ),
                  child: lead,
                ),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.only(
                    top: pad.top,
                    bottom: pad.bottom + safe.bottom,
                  ),
                  children: spaced([?drop, ...rest]),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Banner for scores waiting in the offline outbox, with manual retry.
  Widget? _outboxBanner(BuildContext context) {
    final waiting = _outbox.waiting;
    if (!_ranked || waiting == 0) return null;
    final theme = Theme.of(context);
    final busy = _outbox.retrying;
    return Card(
      key: const ValueKey('runner-outbox-banner'),
      color: StageTheme.orange.withValues(alpha: StageTheme.tintAlpha),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(
          children: [
            const Icon(Icons.cloud_upload_outlined, color: StageTheme.orange),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                waiting == 1
                    ? '1 Lauf wartet auf Verbindung.'
                    : '$waiting Läufe warten auf Verbindung.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonal(
              key: const ValueKey('runner-outbox-retry'),
              onPressed: busy ? null : () => _retryOutbox(),
              child: Text(busy ? 'Sende …' : 'Jetzt senden'),
            ),
          ],
        ),
      ),
    );
  }

  /// The worn figure and the big start.
  Widget _hero(BuildContext context) {
    final name = _wardrobe?.wornCharacterName() ?? 'Engel Logge';
    final crates = _wardrobe?.progress.waiting ?? 0;
    return RunnerHero(
      figure: _art == null
          ? const Icon(Icons.theater_comedy, size: 56, color: StageTheme.orange)
          : CustomPaint(
              painter: RunnerSpritePainter(_art!, RunnerSprite.cheer),
            ),
      // Names whoever is worn in the worn role ("Elena als Lucy"), as the
      // picture beside it shows them.
      name: name,
      story:
          '$name hängt zum ersten Mal am Flugseil – und die Technik hat die Bühne nicht aufgeräumt.',
      onStart: _motion.ready ? _play : null,
      startFocusNode: _startFocus,
      autofocusStart:
          _phase == _Phase.intro &&
          _newsChecked &&
          !_overlayActive &&
          !_settingsOpen &&
          _motion.ready,
      note: _bonusOpen ? _dailyBonusHint(context, onDark: true) : null,
      wardrobe: _dressable
          ? WardrobeButton(
              crates: crates,
              onPressed: () => _openWardrobe(initialTab: crates > 0 ? 1 : 0),
            )
          : null,
    );
  }

  /// "Dein Stand", once there is something to tell.
  Widget? _stand(BuildContext context) {
    final w = _wardrobe;
    final own = _board?.own;
    final best =
        own?.score ?? ((w?.stats.best ?? 0) > 0 ? w!.stats.best : null);
    final crates = w == null
        ? null
        : (_progress?.waiting ?? w.progress.waiting);
    if (!RunnerStandCard.has(
      best: best,
      crates: crates,
      collectible: w?.collectible,
    )) {
      return null;
    }
    // After a run its result shows the way to the next crate already.
    final p = _phase == _Phase.intro ? w?.progress : null;
    final next = p != null && p.nextAt > 0 ? nextCrateText(p) : null;
    return RunnerStandCard(
      best: best,
      rank: own?.rank,
      players: _board?.players ?? 0,
      gage: w != null && dupesAvailable(controller) ? w.gage : null,
      crates: crates,
      collected: w?.collected,
      collectible: w?.collectible,
      collectionRank: _collectionShown ? _collection?.own?.rank : null,
      monthRank: _monthShown ? _monthly?.own?.rank : null,
      monthShown: _monthShown,
      nextCrate: next,
      nextCrateFraction: next == null || p!.complete ? null : p.fraction,
      onWardrobe: _dressable ? () => _openWardrobe(initialTab: 0) : null,
      onCrates: _dressable ? () => _openWardrobe(initialTab: 1) : null,
    );
  }

  /// The countdown to the next content drop, while one is less than a day
  /// away (`nextDrop`).
  Widget? _nextDropCard() {
    final drop = _wardrobe?.nextDrop;
    if (drop == null || !_dressable) return null;
    return NextDropCard(
      drop: drop,
      onDue: _reloadWardrobe,
      onTap: drop.ready ? () => _openWardrobe(initialTab: 0) : null,
    );
  }

  /// The way into the Wochenprobe.
  Widget _weeklyCard() {
    final w = _weekly;
    return RunnerWeeklyCard(
      onOpen: _openWeekly,
      week: w?.week,
      startsAt: w?.startsAt,
      endsAt: w?.endsAt,
      used: w?.used ?? 0,
      max: w?.max ?? 3,
      rank: w?.own?.rank,
      reward: w?.lastWeek != null,
      now: controller.now,
    );
  }

  /// The Ensemble-Strecke in short; the full card is in the wardrobe.
  Widget? _ensembleStrip() {
    final e = _wardrobe?.ensemble;
    if (e == null || !ensembleAvailable(controller)) return null;
    return EnsembleStrip(
      ensemble: e,
      run: _progress?.ensemble,
      onOpen: _openWardrobe,
    );
  }

  /// How the game is played and what counts, folded away under the menu.
  Widget _rules(BuildContext context) {
    final theme = Theme.of(context);
    Widget legend(PickupKind? kind, String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 32,
            height: 32,
            child: CustomPaint(painter: RunnerLegendPainter(kind, _art)),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(label)),
          Text(value, style: theme.textTheme.titleMedium),
        ],
      ),
    );
    return Card(
      key: const ValueKey('runner-rules'),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: theme.copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          // Its own key: without one the tile would keep its state under
          // the list's id, which holds the scroll offset.
          key: const PageStorageKey('runner-rules-tile'),
          leading: const Icon(Icons.help_outline, color: StageTheme.orange),
          title: Text('So wird gespielt', style: theme.textTheme.titleMedium),
          subtitle: Text(
            'Halten zum Steigen, Loslassen zum Sinken',
            style: theme.textTheme.bodySmall,
          ),
          childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Vorbei an Kisten, Kulissen, Scheinwerfern und fallenden Requisiten, immer schneller, bis der Vorhang fällt.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            legend(null, 'Jeder Meter', '+1'),
            for (final kind in PickupKind.values)
              legend(
                kind,
                // A backdrop's own collectible keeps the plain name the
                // missions use: "Bonbon (Rose)".
                switch (_art?.pickupNames[kind]) {
                  final name? => '$name (${_pickupLabel(kind)})',
                  null => _pickupLabel(kind),
                },
                '+${kind.points}',
              ),
            const SizedBox(height: 12),
            Text(
              'Halten zieht dich nach oben, Loslassen lässt dich sinken: Finger oder Maustaste auf der Bühne, am Rechner auch Leertaste oder Pfeil nach oben. Ein Zusammenstoß beendet den Lauf.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  /// The day's missions; loads them on first sight.
  Widget _missionsCard() {
    final crates =
        _progress?.missionCrates ?? _wardrobe?.progress.missionCrates ?? 0;
    return DailyMissionsCard(
      controller: controller,
      missions: _missions,
      collectibleNames: _pickupNames,
      crates: crates,
      onOpenCrate: _dressable && crates > 0
          ? () => _openWardrobe(initialTab: 1)
          : null,
      onChanged: (m) {
        if (!mounted) return;
        _update(() => _missions = m);
        if (m.justCompletedAll && m.dailyReward?.isItem == true && _dressable) {
          unawaited(_refreshWardrobe());
        }
      },
    );
  }

  /// A quiet note while today's first run still counts twice for the crates.
  Widget _dailyBonusHint(BuildContext context, {bool onDark = false}) {
    final theme = Theme.of(context);
    final color = onDark ? const Color(0xFFFFD58A) : theme.hintColor;
    return Row(
      key: const ValueKey('runner-daily-bonus'),
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.wb_sunny_outlined, size: 16, color: color),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            dailyBonusHint,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: onDark ? color : null,
            ),
          ),
        ),
      ],
    );
  }

  /// The rankings: this month, all time, and who has the most complete
  /// collection.
  Widget _ranking(BuildContext context) => RunnerRankingCard(
    view: _menu.board,
    onView: _menu.setBoard,
    monthShown: _ranked && _monthShown,
    monthly: _monthly,
    board: _board,
    boardNote: _ranked
        ? null
        : controller.isDemo
        ? 'In der Demo gibt es keine Bestenliste.'
        : 'Die Bestenliste ist auf diesem Server noch nicht verfügbar.',
    boardLoading: _loadingBoard,
    boardError: _boardError,
    onRetryBoard: _loadBoard,
    me: controller.user?.personId,
    collectionShown: _collectionShown,
    collection: _collection,
    collectionLoading: _loadingCollection,
    collectionError: _collectionError,
    onRetryCollection: _loadCollection,
    maskOf: (trophy) => GalaMask(
      trophy: trophy,
      path: _wardrobe?.gala.masks[trophy],
      controller: controller,
      size: 20,
    ),
  );
}

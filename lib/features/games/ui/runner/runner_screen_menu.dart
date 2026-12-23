part of '../stage_runner_screen.dart';

/// The menu before and after a run.
extension _RunnerMenu on _StageRunnerScreenState {
  /// The menu before and after a run: the hero (or the last run's result),
  /// then what the day brings (the calendar, the missions, the Wochenprobe),
  /// the collection and the rankings. The start stays in reach in a bar below
  /// the list. Wide enough, hero and start stay on the left and the rest
  /// scrolls beside them.
  Widget _menuBody(BuildContext context) {
    final lead = _phase == _Phase.intro ? _hero(context) : _result(context);
    final rest = [
      ?_today(),
      if (_weeklyShown) _weeklyCard(),
      ?_collectionCard(),
      _ranking(),
      _rules(),
    ];
    List<Widget> spaced(List<Widget> items) => [
      for (final (i, w) in items.indexed) ...[
        if (i > 0) const SizedBox(height: 12),
        w,
      ],
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final safe = MediaQuery.paddingOf(context);
        if (constraints.maxWidth < _twoColumns) {
          final pad = pagePadding(context, maxWidth: 640, top: 8, bottom: 16);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    max(pad.left, safe.left + 16),
                    pad.top,
                    max(pad.right, safe.right + 16),
                    pad.bottom,
                  ),
                  children: spaced([lead, ...rest]),
                ),
              ),
              _actions(),
            ],
          );
        }
        final pad = pagePadding(context, maxWidth: 1040, top: 8);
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
                child: Padding(
                  padding: EdgeInsets.only(
                    top: pad.top,
                    bottom: max(12, safe.bottom),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Flexible(
                        child: SingleChildScrollView(
                          key: const ValueKey('runner-lead'),
                          // Keep the Scaffold's PrimaryScrollController for
                          // the main list beside it; two vertical scrollables
                          // must not share the same primary controller on
                          // mobile platforms.
                          primary: false,
                          child: lead,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _actions(edge: false),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.only(
                    top: pad.top,
                    bottom: pad.bottom + safe.bottom,
                  ),
                  children: spaced(rest),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// The calendar, what just came up and the day's missions. The calendar
  /// comes first, but after a run the missions do: they are what the run
  /// changed. All of it is one item of the list, so that the way from the
  /// calendar to the missions finds them, also while they are out of view.
  Widget? _today() {
    final before = _phase == _Phase.intro;
    final blocks = [
      ?_nextDropCard(),
      ?_outboxNote(),
      if (_missionsOn && (before || _missions != null))
        KeyedSubtree(key: _missionsKey, child: _missionsCard()),
    ];
    final calendar =
        _dressable && (blocks.isNotEmpty || stageCalendarAvailable(controller))
        ? _calendarCard(
            blocks.isEmpty
                ? EdgeInsets.zero
                : before
                ? const EdgeInsets.only(bottom: 12)
                : const EdgeInsets.only(top: 12),
          )
        : null;
    if (blocks.isEmpty && calendar == null) return null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (before) ?calendar,
        for (final (i, block) in blocks.indexed) ...[
          if (i > 0) const SizedBox(height: 12),
          block,
        ],
        if (!before) ?calendar,
      ],
    );
  }

  /// The way into the stage calendar, while the server has one to show.
  Widget _calendarCard(EdgeInsets margin) => MenuPart(
    inputs: [margin, _missionsOn],
    builder: (context) => StageCalendarCard(
      key: const ValueKey('runner-calendar-entry'),
      controller: controller,
      margin: margin,
      onMissions: _missionsChanged,
      onShowMissions: _missionsOn ? _showMissions : null,
    ),
  );

  /// Scrolls to the missions, once the page above the menu is gone.
  void _showMissions() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final missions = _missionsKey.currentContext;
    if (!mounted || missions == null) return;
    Scrollable.ensureVisible(
      missions,
      duration: const Duration(milliseconds: 250),
      alignment: .15,
    );
  });

  /// The crates waiting, as the last run or the wardrobe left them.
  int get _waitingCrates =>
      waitingCrates(controller, _wardrobe, run: _progress);

  /// Before the first run of all, and always in the demo: nobody has told
  /// how to steer yet.
  bool get _firstVisit {
    final w = _wardrobe;
    if (_board?.own != null || _localBest > 0) return false;
    if (w != null) return w.stats.rounds == 0 && w.stats.best == 0;
    // Unknown while either is still on its way.
    return !_dressable && (!_ranked || _board != null);
  }

  /// The start (or the next run) with the way into the wardrobe beside it.
  Widget _actions({bool edge = true}) {
    final weekly = _phase == _Phase.finished ? _weeklyPlay : null;
    final crates = _waitingCrates;
    final RunnerBarAction primary;
    RunnerBarAction? secondary;
    if (_phase == _Phase.intro) {
      primary = RunnerBarAction(
        key: const ValueKey('runner-start'),
        icon: Icons.play_arrow,
        label: 'Vorhang auf',
        focusNode: _startFocus,
        autofocus:
            _newsChecked && !_overlayActive && !_settingsOpen && _motion.ready,
        onPressed: _motion.ready ? _play : null,
      );
    } else if (weekly == null) {
      primary = RunnerBarAction(
        icon: Icons.replay,
        label: 'Nochmal',
        autofocus: true,
        onPressed: _play,
      );
    } else if (weekly.ranked) {
      primary = RunnerBarAction(
        key: const ValueKey('runner-to-weekly'),
        icon: Icons.event_repeat,
        label: 'Zur Wochenprobe',
        autofocus: true,
        onPressed: _openWeekly,
      );
      secondary = RunnerBarAction(
        key: const ValueKey('runner-weekly-train'),
        icon: Icons.fitness_center,
        label: 'Training',
        onPressed: _trainAgain,
      );
    } else {
      primary = RunnerBarAction(
        key: const ValueKey('runner-train-again'),
        icon: Icons.replay,
        label: 'Nochmal trainieren',
        autofocus: true,
        onPressed: _trainAgain,
      );
      secondary = RunnerBarAction(
        key: const ValueKey('runner-to-weekly'),
        icon: Icons.event_repeat,
        label: 'Wochenprobe',
        onPressed: _openWeekly,
      );
    }
    if (secondary == null && _dressable) {
      final toCrates = _phase == _Phase.finished && crates > 0;
      secondary = RunnerBarAction(
        key: const ValueKey('runner-wardrobe'),
        icon: toCrates ? Icons.inventory_2_outlined : Icons.checkroom,
        label: toCrates ? 'Kisten' : 'Garderobe',
        count: crates,
        countLabel: crates == 1 ? '1 Kiste bereit' : '$crates Kisten bereit',
        onPressed: () => _openWardrobe(initialTab: crates > 0 ? 1 : 0),
      );
    }
    final bar = RunnerActionBar(
      // Another run's button starts over with its own focus.
      key: ValueKey((_phase, weekly?.ranked)),
      primary: primary,
      secondary: secondary,
      edge: edge,
    );
    if (_phase != _Phase.finished) return bar;
    // Back leads from the result to the menu, and only from there out of the
    // game. It stands here as the bar is always built, unlike the list.
    return BackStep(
      key: const ValueKey('runner-result-actions'),
      onBack: _toMenu,
      child: bar,
    );
  }

  /// Scores waiting in the offline outbox, with manual retry.
  Widget? _outboxNote() => !_ranked || _outbox.waiting == 0 || _saving
      ? null
      : RunnerOutboxNote(
          waiting: _outbox.waiting,
          sending: _outbox.retrying,
          onRetry: _retryOutbox,
        );

  /// Who is worn, what was reached and how far the next crate is.
  Widget _hero(BuildContext context) {
    final w = _wardrobe, art = _art, own = _board?.own;
    final worn = w?.worn(WardrobeKind.character);
    final role = worn == null || worn.unique ? null : w!.roleOf(worn);
    final best = [own?.score ?? 0, w?.stats.best ?? 0, _localBest].reduce(max);
    final monthRank = _monthShown ? _monthly?.own?.rank : null;
    final p = _progress ?? w?.progress;
    final bonus = _bonusOpen;
    final first = _firstVisit;
    final loading = _dressable && w == null && !_wardrobeFailed;
    return MenuPart(
      inputs: [
        w,
        loading,
        art,
        best,
        own?.rank,
        _board?.players,
        monthRank,
        _monthShown,
        p,
        bonus,
        first,
      ],
      builder: (context) => RunnerHero(
        figure: art == null
            ? const Icon(
                Icons.theater_comedy,
                size: 56,
                color: StageTheme.orange,
              )
            : CustomPaint(
                painter: RunnerSpritePainter(art, RunnerSprite.cheer),
              ),
        // Whoever is worn in the worn role ("Elena", "als Lucy"), as the
        // picture beside it shows them.
        name: worn?.name ?? 'Engel Logge',
        role: switch (role) {
          null => null,
          final r when r.isFunction => r.role,
          final r => 'als ${r.role}',
        },
        best: best > 0
            ? runnerBestText(
                best,
                rank: own?.rank,
                players: _board?.players ?? 0,
                monthRank: monthRank,
                monthShown: _monthShown,
              )
            : null,
        nextCrate: p != null && p.nextAt > 0 ? nextCrateShort(p) : null,
        nextCrateFraction: p != null && p.nextAt > 0 && !p.complete
            ? p.fraction
            : null,
        bonusOpen: bonus,
        story: first
            ? runnerStory(w?.wornCharacterName() ?? 'Engel Logge')
            : null,
        loading: loading,
      ),
    );
  }

  /// "Sammlung": what is there and what waits in the wardrobe.
  Widget? _collectionCard() {
    if (!_dressable) return null;
    final w = _wardrobe;
    if (w == null) {
      return _wardrobeFailed
          ? MenuPart(
              inputs: const [],
              builder: (context) => MenuBlock(
                icon: Icons.checkroom,
                title: 'Sammlung',
                children: [
                  MenuRow(
                    key: const ValueKey('runner-wardrobe-retry'),
                    icon: Icons.cloud_off_outlined,
                    title: 'Garderobe nicht geladen',
                    note: 'Bis dahin läufst du im Grundkostüm.',
                    value: 'Neu laden',
                    accent: true,
                    leads: false,
                    onTap: _loadWardrobe,
                  ),
                ],
              ),
            )
          : const MenuWait(child: MenuPlaceholder(rows: 4, sheet: true));
    }
    final crates = _waitingCrates;
    final run = _progress?.ensemble;
    final gage = dupesAvailable(controller) ? w.gage : null;
    final together = ensembleAvailable(controller);
    return MenuPart(
      inputs: [w, crates, run, gage, together],
      builder: (context) => RunnerCollectionCard(
        gage: gage,
        crates: crates,
        collected: w.collected,
        collectible: w.collectible,
        ensemble: switch (w.ensemble) {
          final e? when together => EnsembleStrip(
            ensemble: e,
            run: run,
            // The full card with every goal is among the crates.
            onOpen: () => _openWardrobe(initialTab: 1),
          ),
          _ => null,
        },
        onWardrobe: () => _openWardrobe(initialTab: 0),
        onCrates: () => _openWardrobe(initialTab: 1),
      ),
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
    return MenuPart(
      inputs: [w],
      builder: (context) => RunnerWeeklyCard(
        onOpen: _openWeekly,
        week: w?.week,
        endsAt: w?.endsAt,
        used: w?.used ?? 0,
        max: w?.max ?? 3,
        rank: w?.own?.rank,
        reward: w?.lastWeek != null,
        now: () => controller.now,
      ),
    );
  }

  /// How the game is played and what counts, a tap away.
  Widget _rules() => MenuPart(
    inputs: [_art, _wardrobe],
    builder: (context) => MenuBlock(
      headKey: const ValueKey('runner-rules'),
      icon: Icons.help_outline,
      title: 'So wird gespielt',
      onTap: () => showRunnerRules(
        context,
        art: _art,
        name: _wardrobe?.wornCharacterName() ?? 'Engel Logge',
      ),
    ),
  );

  /// The day's missions; loads them on first sight.
  Widget _missionsCard() {
    final crates =
        _progress?.missionCrates ?? _wardrobe?.progress.missionCrates ?? 0;
    final names = _pickupNames;
    return MenuPart(
      inputs: [_missions, crates, names],
      builder: (context) => DailyMissionsCard(
        controller: controller,
        missions: _missions,
        collectibleNames: names,
        preferences: _menu,
        crates: crates,
        onOpenCrate: _dressable && crates > 0
            ? () => _openWardrobe(initialTab: 1)
            : null,
        onChanged: _missionsChanged,
      ),
    );
  }

  void _missionsChanged(DailyMissions m) {
    if (!mounted) return;
    _update(() => _missions = m);
    if (m.justCompletedAll && m.dailyReward?.isItem == true && _dressable) {
      unawaited(_refreshWardrobe());
    }
  }

  /// The ranking chosen last, in a few rows; all of them on a page of their
  /// own.
  Widget _ranking() {
    final monthShown = _ranked && _monthShown;
    return MenuPart(
      inputs: [
        _menu.board,
        monthShown,
        _monthly,
        _board,
        _loadingBoard,
        _boardError,
        _collectionShown,
        _collection,
        _loadingCollection,
        _collectionError,
        _wardrobe?.gala.masks,
      ],
      builder: (context) => RunnerRankingCard(
        view: _menu.board,
        onAll: () => openRunnerRanking(
          this.context,
          controller,
          preferences: _menu,
          monthShown: monthShown,
          // Moved by the last run: the page loads it itself.
          monthly: _due.contains(_Load.monthly) ? null : _monthly,
          board: _board,
          collectionShown: _collectionShown,
          collection: _collection,
          maskOf: _mask,
        ),
        monthShown: monthShown,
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
        maskOf: _mask,
      ),
    );
  }

  /// The mask of the last Monatsgala, as the server drew it.
  Widget _mask(GalaTrophy trophy) => GalaMask(
    trophy: trophy,
    path: _wardrobe?.gala.masks[trophy],
    controller: controller,
    size: 20,
  );
}

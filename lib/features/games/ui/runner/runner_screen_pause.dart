part of '../stage_runner_screen.dart';

/// What lies over the stage while a run waits: pause and countdown.
extension _RunnerPause on _StageRunnerScreenState {
  Widget _pauseOverlay(
    BuildContext context,
    ThemeData theme,
    TextStyle? number,
    List<Shadow> shadow,
    BoxConstraints constraints,
  ) {
    final openMissions = _missionsOn
        ? [
            for (final m in _missions?.missions ?? const <DailyMission>[])
              if (!m.done) m,
          ]
        : const <DailyMission>[];
    // A ranked attempt was counted at its start: nothing here ends it.
    final canEnd = _weeklyPlay?.ranked != true;
    final hasWeeklyGhosts = _weeklyPlay != null;
    final hasSecondary = hasWeeklyGhosts || openMissions.isNotEmpty;
    final wide = hasSecondary && constraints.maxWidth >= 560;
    final primary = <Widget>[
      Text('Pause', textAlign: TextAlign.center, style: number),
      const SizedBox(height: 12),
      FilledButton.icon(
        key: const ValueKey('runner-resume'),
        style: FilledButton.styleFrom(
          // White on the brand orange stays below 4.5:1.
          backgroundColor: StageTheme.orangeDeep,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(48),
        ),
        onPressed: _startResumeCountdown,
        icon: const Icon(Icons.play_arrow),
        label: Semantics(
          label: 'Lauf fortsetzen',
          excludeSemantics: true,
          child: const Text('Weiter'),
        ),
      ),
      if (_keyboard) ...[
        const SizedBox(height: 10),
        Text(
          'Weiter auch mit Leertaste, Esc oder P',
          key: const ValueKey('runner-pause-keys'),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: const Color(0xCCFFF1D6),
            shadows: shadow,
          ),
        ),
      ],
      if (canEnd) ...[const SizedBox(height: 12), _pauseEnds(context)],
    ];
    final secondary = <Widget>[
      if (hasWeeklyGhosts) ...[
        Text(
          'Geister',
          style: theme.textTheme.labelMedium?.copyWith(
            color: const Color(0xCCFFF1D6),
          ),
        ),
        const SizedBox(height: 6),
        Theme(
          data: StageTheme.build(Brightness.dark),
          child: SegmentedButton<GhostMode>(
            key: const ValueKey('runner-pause-ghosts'),
            showSelectedIcon: false,
            segments: [
              for (final m in GhostMode.values)
                ButtonSegment(
                  value: m,
                  label: Text(m.label, key: ValueKey('pause-ghosts-${m.name}')),
                ),
            ],
            selected: {_menu.ghostMode},
            onSelectionChanged: (chosen) => _menu.setGhostMode(chosen.first),
          ),
        ),
      ],
      if (hasWeeklyGhosts && openMissions.isNotEmpty)
        const SizedBox(height: 14),
      if (openMissions.isNotEmpty)
        Column(
          key: const ValueKey('runner-pause-missions'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Offene Tagesmissionen',
              style: theme.textTheme.labelMedium?.copyWith(
                color: const Color(0xCCFFF1D6),
              ),
            ),
            const SizedBox(height: 6),
            for (final m in openMissions) _pauseMissionRow(theme, m),
          ],
        ),
    ];
    return GestureDetector(
      key: const ValueKey('runner-paused'),
      behavior: HitTestBehavior.opaque,
      onTap: _startResumeCountdown,
      child: ColoredBox(
        color: const Color(0x66000000),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: wide ? 640 : 360),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xD9151A17),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: RunnerColors.gold.withValues(alpha: .45),
                    width: 1.2,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                  child: wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: primary,
                              ),
                            ),
                            const SizedBox(width: 20),
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: secondary,
                              ),
                            ),
                          ],
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ...primary,
                            if (hasSecondary) ...[
                              const SizedBox(height: 14),
                              ...secondary,
                            ],
                          ],
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The two ways out of a run that counts for nothing yet: beside each
  /// other, below each other at large text sizes.
  Widget _pauseEnds(BuildContext context) {
    Widget button(String key, IconData icon, String label, VoidCallback act) =>
        OutlinedButton(
          key: ValueKey(key),
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFFFFF1D6),
            side: const BorderSide(color: Color(0x66FFF1D6)),
            minimumSize: const Size.fromHeight(48),
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          onPressed: act,
          // Smaller rather than broken inside a word.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 18),
                const SizedBox(width: 8),
                Text(label),
              ],
            ),
          ),
        );
    final restart = button(
      'runner-pause-restart',
      Icons.replay,
      'Neu starten',
      _restartFromPause,
    );
    final menu = button(
      'runner-pause-menu',
      Icons.home_outlined,
      'Zum Menü',
      _leaveToMenu,
    );
    if (StageText.isLarge(context)) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [restart, const SizedBox(height: 8), menu],
      );
    }
    return Row(
      children: [
        Expanded(child: restart),
        const SizedBox(width: 8),
        Expanded(child: menu),
      ],
    );
  }

  Widget _pauseMissionRow(ThemeData theme, DailyMission m) {
    // The panel is dark in both themes.
    final green = StageTheme.accentText(StageTheme.green, Brightness.dark);
    final made = m.reachedBy(_game);
    final live = m.live(_game);
    final unit = m.unitFor(_pickupNames);
    final progress = made
        ? 'Geschafft!'
        : m.type == 'noPickup' && _game.collected > 0
        ? 'Requisite gesammelt'
        : m.countText(live ?? m.progress, unit: unit);
    final count = Text(
      progress,
      style: theme.textTheme.labelSmall?.copyWith(
        color: made ? green : const Color(0xFFFFD58A),
        fontWeight: FontWeight.w700,
      ),
    );
    // Beside the text it would leave it no room at large sizes.
    final below = StageText.isLarge(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            made ? Icons.check_circle : Icons.flag_outlined,
            size: 16,
            color: made ? green : StageTheme.orange,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  m.textFor(_pickupNames),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: const Color(0xFFFFF1D6),
                  ),
                ),
                if (below) count,
              ],
            ),
          ),
          if (!below) ...[const SizedBox(width: 8), count],
        ],
      ),
    );
  }

  Widget _countdownOverlay(
    BuildContext context,
    ThemeData theme,
    List<Shadow> shadow,
  ) {
    final step = _resumeCountdown;
    return ColoredBox(
      key: const ValueKey('runner-countdown'),
      color: const Color(0x26000000),
      child: Center(
        child: Semantics(
          liveRegion: true,
          label: 'Weiter in $step',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$step',
                style: theme.textTheme.displayLarge?.copyWith(
                  color: const Color(0xFFFFE7A3),
                  fontWeight: FontWeight.w900,
                  shadows: shadow,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Gleich geht’s weiter …',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: const Color(0xFFFFF1D6),
                  shadows: shadow,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

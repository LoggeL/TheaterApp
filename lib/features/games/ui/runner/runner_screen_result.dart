part of '../stage_runner_screen.dart';

/// The card after a run, in the hero's place.
extension _RunnerResult on _StageRunnerScreenState {
  /// The way to the next costume crate after a run.
  Widget _crateProgress(BuildContext context, RunnerProgress p) {
    final theme = Theme.of(context);
    return Column(
      key: const ValueKey('runner-progress'),
      children: [
        const SizedBox(height: 16),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: p.complete ? 1 : p.fraction,
            minHeight: 8,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          runProgressText(p, showBonus: dailyBonusAvailable(controller)),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
        if (p.newCrates > 0) ...[
          const SizedBox(height: 8),
          Text(
            p.newCrates == 1
                ? 'Neue Kostümkiste! Ab in die Garderobe.'
                : '${p.newCrates} neue Kostümkisten! Ab in die Garderobe.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: StageTheme.orange,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
        if (p.ensemble case final e? when ensembleAvailable(controller))
          EnsembleRunNote(e),
      ],
    );
  }

  /// What a weekly run's result adds: which run it was, and for a ranked
  /// one the week's best and place.
  List<Widget> _weeklyLines(BuildContext context, WeeklyPlay play) {
    final theme = Theme.of(context);
    final r = _weeklyResult;
    final max = r?.max ?? play.challenge.max;
    final used = r?.used ?? play.attempt;
    final best = r?.best;
    return [
      if (play.ranked && best != null) ...[
        const SizedBox(height: 8),
        Text(
          r?.rank == null
              ? 'Dein Wochenbestwert: ${best.score} Punkte'
              : 'Dein Wochenbestwert: ${best.score} Punkte · Platz ${r!.rank}',
          key: const ValueKey('runner-weekly-result'),
          textAlign: TextAlign.center,
          style: theme.textTheme.titleSmall,
        ),
      ],
      if (play.ranked && r?.ranked != false && used > 0 && !_saving) ...[
        const SizedBox(height: 4),
        Text(
          used >= max
              ? 'Alle Versuche dieser Woche genutzt'
              : max - used == 1
              ? 'Noch 1 Versuch diese Woche'
              : 'Noch ${max - used} Versuche diese Woche',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
      ],
      if (play.ranked && r?.ranked == false) ...[
        const SizedBox(height: 8),
        const Text(
          'Die Woche ist bereits abgeschlossen. Dieser Lauf zählt als Training; dein Fortschritt bleibt erhalten.',
          textAlign: TextAlign.center,
        ),
      ],
      if (!play.ranked) ...[
        const SizedBox(height: 8),
        Text(
          'Training zählt nicht für die Wochenwertung.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
      ],
    ];
  }

  Widget _result(BuildContext context) {
    final theme = Theme.of(context);
    final weekly = _weeklyPlay;
    final size = MediaQuery.sizeOf(context);
    final narrow = size.width < _twoColumns;
    final short = size.height < Breakpoints.compact;
    final compact = !narrow && short;
    // On phones (both portrait and landscape) place the action buttons above
    // the async crate/mission progress so "Nochmal" stays immediately visible
    // and never jumps down when the server response arrives.
    final actionsAbove = narrow || short;
    final waitingCrates =
        _progress?.waiting ?? _wardrobe?.progress.waiting ?? 0;
    final earnedCrate =
        (_progress?.newCrates ?? 0) > 0 ||
        ((_progress?.missions?.justCompletedAll ?? false) &&
            (_progress?.missions?.dailyReward?.isItem != true));
    final outboxWaiting = _ranked ? _outbox.waiting : 0;
    final weeklyImproved =
        weekly != null && weekly.ranked && (_weeklyResult?.improved ?? false);
    final anyImproved = _improved || weeklyImproved;
    final status = !_ranked
        ? null
        : weekly != null
        ? _saving
              ? weekly.ranked
                    ? 'Der Wertungslauf wird eingetragen …'
                    : null
              : _queued
              ? 'Gerade keine Verbindung: Der Lauf wird nachgetragen, sobald der Server erreichbar ist.'
              : _saveError != null
              ? '${weekly.ranked ? 'Nicht gewertet' : 'Nicht eingetragen'}: $_saveError'
              : weeklyImproved && _improved
              ? 'Neuer Wochen- und persönlicher Bestwert!'
              : weeklyImproved
              ? 'Neuer Wochenbestwert!'
              : _improved
              ? 'Neuer persönlicher Bestwert!'
              : null
        : _saving
        ? 'Punkte werden eingetragen …'
        : _queued
        ? 'Gerade keine Verbindung: Die Punkte werden nachgetragen, sobald der Server erreichbar ist.'
        : _saveError != null
        ? 'Nicht in der Bestenliste: $_saveError'
        : _improved
        ? 'Neuer persönlicher Bestwert!'
        : null;
    final actions = Wrap(
      key: const ValueKey('runner-result-actions'),
      spacing: compact ? 8 : 12,
      runSpacing: compact ? 8 : 12,
      alignment: WrapAlignment.center,
      children: [
        if (weekly == null)
          FilledButton.icon(
            autofocus: true,
            onPressed: _play,
            icon: const Icon(Icons.replay),
            label: const Text('Nochmal'),
          )
        else ...[
          if (!weekly.ranked)
            FilledButton.icon(
              key: const ValueKey('runner-train-again'),
              autofocus: true,
              onPressed: _trainAgain,
              icon: const Icon(Icons.replay),
              label: const Text('Nochmal trainieren'),
            ),
          (weekly.ranked ? FilledButton.icon : OutlinedButton.icon)(
            key: const ValueKey('runner-to-weekly'),
            autofocus: weekly.ranked,
            onPressed: _openWeekly,
            icon: const Icon(Icons.event_repeat),
            label: const Text('Zur Wochenprobe'),
          ),
          if (weekly.ranked)
            OutlinedButton.icon(
              key: const ValueKey('runner-weekly-train'),
              onPressed: _trainAgain,
              icon: const Icon(Icons.fitness_center),
              label: const Text('Training'),
            ),
          OutlinedButton(
            key: const ValueKey('runner-free-run'),
            onPressed: _motion.ready ? _play : null,
            child: const Text('Freier Lauf'),
          ),
        ],
        if (_dressable && earnedCrate)
          FilledButton.tonalIcon(
            key: const ValueKey('runner-result-open-crate'),
            onPressed: () => _openWardrobe(initialTab: 1),
            icon: const Icon(Icons.inventory_2_outlined),
            label: Text(
              waitingCrates > 1
                  ? 'Kisten öffnen ($waitingCrates)'
                  : 'Kiste öffnen',
            ),
          ),
        if (_dressable)
          WardrobeButton(
            crates: waitingCrates,
            onPressed: () =>
                _openWardrobe(initialTab: waitingCrates > 0 ? 1 : 0),
          ),
        OutlinedButton(
          onPressed: () => Navigator.maybePop(context),
          child: const Text('Zurück in die App'),
        ),
      ],
    );
    final scoreText = _game.score == 1 ? '1 Punkt' : '${_game.score} Punkte';
    final metersText =
        '${_game.meters} m · ${_game.collected} ${_game.collected == 1 ? 'Requisite' : 'Requisiten'} gesammelt';
    final weeklyModeText = weekly == null
        ? null
        : weekly.ranked
        ? 'Wertungslauf · Versuch ${weekly.attempt} von ${weekly.challenge.max}'
        : 'Training · Wochenprobe';
    return Card(
      child: Padding(
        padding: compact
            ? const EdgeInsets.symmetric(horizontal: 16, vertical: 12)
            : const EdgeInsets.all(24),
        child: Column(
          children: [
            if (compact) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (_art case final art?)
                    SizedBox(
                      width: 68,
                      height: 44,
                      child: CustomPaint(
                        painter: RunnerSpritePainter(art, RunnerSprite.crash),
                      ),
                    )
                  else
                    const Icon(
                      Icons.theater_comedy,
                      size: 38,
                      color: StageTheme.orange,
                    ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (weeklyModeText != null) ...[
                          Text(
                            weeklyModeText,
                            key: const ValueKey('runner-weekly-mode'),
                            style: theme.textTheme.labelMedium,
                          ),
                          const SizedBox(height: 2),
                        ],
                        Text(
                          'Der Vorhang fällt!',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: StageTheme.orange,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _line,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          scoreText,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.6,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                metersText,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ] else ...[
              if (_art case final art?)
                SizedBox(
                  width: 120,
                  height: 74,
                  child: CustomPaint(
                    painter: RunnerSpritePainter(art, RunnerSprite.crash),
                  ),
                )
              else
                const Icon(
                  Icons.theater_comedy,
                  size: 48,
                  color: StageTheme.orange,
                ),
              const SizedBox(height: 12),
              if (weeklyModeText != null) ...[
                Text(
                  weeklyModeText,
                  key: const ValueKey('runner-weekly-mode'),
                  style: theme.textTheme.labelMedium,
                ),
                const SizedBox(height: 2),
              ],
              Text(
                'Der Vorhang fällt!',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: StageTheme.orange,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _line,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(scoreText, style: theme.textTheme.headlineMedium),
              const SizedBox(height: 4),
              Text(
                metersText,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (weekly != null) ..._weeklyLines(context, weekly),
            if (status != null) ...[
              SizedBox(height: compact ? 8 : 12),
              Text(
                status,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: _saveError != null
                      ? theme.colorScheme.error
                      : anyImproved
                      ? StageTheme.green
                      : null,
                  fontWeight: anyImproved ? FontWeight.w700 : null,
                ),
              ),
            ],
            if (outboxWaiting > 0 && !_saving) ...[
              const SizedBox(height: 8),
              if (!_queued || outboxWaiting > 1)
                Text(
                  outboxWaiting == 1
                      ? '1 Lauf wartet auf Verbindung.'
                      : '$outboxWaiting Läufe warten auf Verbindung.',
                  key: const ValueKey('runner-outbox-count'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                key: const ValueKey('runner-outbox-retry'),
                onPressed: _outbox.retrying ? null : () => _retryOutbox(),
                icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                label: Text(_outbox.retrying ? 'Sende …' : 'Jetzt senden'),
              ),
            ],
            if (actionsAbove) ...[SizedBox(height: compact ? 10 : 16), actions],
            if (_progress case final p?) _crateProgress(context, p),
            if (_progress?.missions case final m? when _missionsOn)
              MissionRunNote(m, names: _pickupNames),
            // A run of 0 m leaves the bonus open for the next one.
            if (_bonusOpen && !_saving) ...[
              const SizedBox(height: 12),
              _dailyBonusHint(context),
            ],
            if (!actionsAbove) ...[const SizedBox(height: 20), actions],
          ],
        ),
      ),
    );
  }
}

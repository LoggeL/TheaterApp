part of '../stage_runner_screen.dart';

/// The card after a run, in the hero's place.
extension _RunnerResult on _StageRunnerScreenState {
  /// The last run: its points, what became of them, and what it brought.
  Widget _result(BuildContext context) {
    final weekly = _weeklyPlay, art = _art, p = _progress;
    final status = _resultStatus(weekly);
    final names = _pickupNames;
    // Training brings nothing for the crates, and the demo has no server to
    // tell of it.
    final waits = p == null && _saving && _dressable && weekly?.ranked != false;
    return MenuPart(
      inputs: [
        _game,
        art,
        _line,
        status,
        waits,
        _saving,
        p,
        _weeklyResult,
        _motion.ready,
        names,
        _bonusOpen,
      ],
      builder: (context) => RunnerResultCard(
        figure: art == null
            ? const Icon(
                Icons.theater_comedy,
                size: 48,
                color: StageTheme.orange,
              )
            : CustomPaint(
                painter: RunnerSpritePainter(art, RunnerSprite.crash),
              ),
        score: _game.score,
        meters: _game.meters,
        collected: _game.collected,
        line: _line,
        mode: weekly == null
            ? null
            : weekly.ranked
            ? 'Wertungslauf · Versuch ${weekly.attempt} von ${weekly.challenge.max}'
            : 'Training · Wochenprobe',
        ranked: _ranked,
        status: status,
        weekly: weekly == null
            ? null
            : RunnerWeeklyLines(
                ranked: weekly.ranked,
                used: _weeklyResult?.used ?? weekly.attempt,
                max: _weeklyResult?.max ?? weekly.challenge.max,
                result: _weeklyResult,
                saving: _saving,
                onFreeRun: _motion.ready ? _play : null,
              ),
        earnings: p == null && !waits
            ? null
            : RunnerEarnings(
                progress: p,
                missions: _missionsOn ? p?.missions : null,
                names: names,
                dailyBonus: dailyBonusAvailable(controller),
                bonusOpen: _bonusOpen,
                together: ensembleAvailable(controller),
                onCrates: _dressable
                    ? () => _openWardrobe(initialTab: 1)
                    : null,
              ),
      ),
    );
  }

  /// What became of the points; null when there is nothing to say.
  RunnerResultStatus? _resultStatus(WeeklyPlay? weekly) {
    if (!_ranked) return null;
    final ranked = weekly?.ranked;
    if (_saving) {
      return switch (ranked) {
        null => const RunnerResultStatus('Punkte werden eingetragen …'),
        true => const RunnerResultStatus('Der Wertungslauf wird eingetragen …'),
        false => null,
      };
    }
    if (_queued) {
      return RunnerResultStatus(
        weekly == null
            ? 'Keine Verbindung. Die Punkte werden nachgetragen.'
            : 'Keine Verbindung. Der Lauf wird nachgetragen.',
        icon: Icons.cloud_off_outlined,
      );
    }
    if (_saveError case final error?) {
      return RunnerResultStatus(
        '${switch (ranked) {
          null => 'Nicht in der Bestenliste',
          true => 'Nicht gewertet',
          false => 'Nicht eingetragen',
        }}: $error',
        icon: Icons.error_outline,
        kind: RunnerStatusKind.failed,
      );
    }
    final week = ranked == true && (_weeklyResult?.improved ?? false);
    if (week || _improved) {
      return RunnerResultStatus(
        week && _improved
            ? 'Neuer Wochen- und persönlicher Bestwert!'
            : week
            ? 'Neuer Wochenbestwert!'
            // A ranked run may race for the lower of two bests.
            : newBestText(_game.score, weekly == null ? _fx.best : null),
        icon: Icons.emoji_events_outlined,
        kind: RunnerStatusKind.record,
      );
    }
    final missing = weekly == null ? (_fx.best ?? 0) - _game.score : 0;
    return missing > 0
        ? RunnerResultStatus(
            'Noch ${pointsText(missing)} bis zu deinem Bestwert',
          )
        : null;
  }
}

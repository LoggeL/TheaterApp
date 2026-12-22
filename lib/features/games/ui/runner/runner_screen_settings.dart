part of '../stage_runner_screen.dart';

/// The dialog behind the gear.
extension _RunnerSettings on _StageRunnerScreenState {
  Future<void> _showSettings() async {
    if (_settingsOpen) return;
    _settingsOpen = true;
    if (_phase == _Phase.playing && !_paused) {
      _pauseRun();
    }
    if (_sound case final RunnerMusicPreview preview) {
      preview.refreshOtherMusic();
    }
    String? saveError;
    var saveRequest = 0;
    final ghosts = _weeklyShown;
    final volumes = _sound is RunnerVolumes ? _sound as RunnerVolumes : null;
    // More than the scenery's motion: a section each.
    final sections = ghosts || volumes != null;
    // Turning the music slider lets the music be heard right away: in a paused
    // run it resumes the run's music while the dialog is open; in the menu it
    // starts a short preview. Adjusting only effects does not resume music.
    var musicHeard = false;
    var previewedMusic = false;
    void hearMusic() {
      if (_phase == _Phase.playing && _paused) {
        if (musicHeard) return;
        musicHeard = true;
        if (_sound case final RunnerMusic music) music.resumeMusic();
      } else if (_phase != _Phase.playing) {
        if (previewedMusic) return;
        previewedMusic = true;
        if (_sound case final RunnerMusicPreview preview) {
          preview.startMusicPreview();
        }
      }
    }

    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, updateDialog) => ListenableBuilder(
            listenable: _motion,
            builder: (context, _) {
              final reduced = MediaQuery.disableAnimationsOf(context);
              return AlertDialog(
                scrollable: true,
                insetPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 24,
                ),
                // The volumes, and with the Wochenprobe its ghosts, are
                // chosen here too, also in the pause of a run: they apply
                // at once.
                title: Text(sections ? 'Spieleinstellungen' : 'Bewegung'),
                content: SizedBox(
                  width: 420,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (volumes != null) ...[
                        RunnerVolumeSettings(
                          key: const ValueKey('runner-volumes'),
                          sound: _sound,
                          volumes: volumes,
                          onMusicAdjust: hearMusic,
                        ),
                        const Divider(height: 32),
                      ],
                      if (sections)
                        Text(
                          'Bewegung',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      SwitchListTile(
                        key: const ValueKey('runner-scenery-motion'),
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Bühne bewegen'),
                        value:
                            _motion.ready && _motion.sceneryMotion && !reduced,
                        onChanged: !_motion.ready || reduced
                            ? null
                            : (value) async {
                                final request = ++saveRequest;
                                updateDialog(() => saveError = null);
                                try {
                                  await _motion.setSceneryMotion(value);
                                } catch (_) {
                                  if (!dialogContext.mounted ||
                                      request != saveRequest) {
                                    return;
                                  }
                                  updateDialog(
                                    () => saveError =
                                        'Die Auswahl gilt für jetzt, konnte aber nicht auf diesem Gerät gespeichert werden.',
                                  );
                                }
                              },
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Gilt für Hintergrund, Vorhänge, Licht und Publikum. Hindernisse und Sammelobjekte bewegen sich weiter.',
                      ),
                      const SizedBox(height: 12),
                      Text(
                        reduced
                            ? 'Auf deinem Gerät ist „Bewegung reduzieren“ aktiv.'
                            : 'Deine Auswahl wird auf diesem Gerät gespeichert.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (saveError != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          saveError!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ],
                      if (ghosts) ...[
                        const Divider(height: 32),
                        GhostModeChoice(
                          key: const ValueKey('runner-ghosts'),
                          preferences: _menu,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Gilt für Wertungsläufe und Training der Wochenprobe.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('Fertig'),
                  ),
                ],
              );
            },
          ),
        ),
      );
    } finally {
      _settingsOpen = false;
    }
    if (previewedMusic) {
      if (_sound case final RunnerMusicPreview preview) {
        preview.stopMusicPreview();
      }
    }
    if (musicHeard && mounted && _phase == _Phase.playing && _paused) {
      if (_sound case final RunnerMusic music) music.pauseMusic();
    }
    if (mounted && _phase == _Phase.playing) {
      _playFocus.requestFocus();
    }
    // An interrupted run stays paused until the player resumes it.
  }
}

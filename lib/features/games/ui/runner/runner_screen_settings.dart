part of '../stage_runner_screen.dart';

/// The sheet behind the gear.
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
    // Turning the music slider lets the music be heard right away: in a paused
    // run it resumes the run's music while the sheet is open; in the menu it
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
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (sheetContext) => StatefulBuilder(
          builder: (context, updateSheet) => ListenableBuilder(
            listenable: Listenable.merge([_motion, _qualities]),
            builder: (context, _) {
              final reduced = MediaQuery.disableAnimationsOf(context);
              return _SettingsSheet(
                // The volumes, and with the Wochenprobe its ghosts, are
                // chosen here too, also in the pause of a run: they apply
                // at once.
                sections: [
                  if (volumes != null)
                    RunnerVolumeSettings(
                      key: const ValueKey('runner-volumes'),
                      sound: _sound,
                      volumes: volumes,
                      onMusicAdjust: hearMusic,
                    ),
                  _SettingsSection(
                    title: 'Bewegung',
                    children: [
                      SwitchListTile(
                        key: const ValueKey('runner-scenery-motion'),
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Bühne bewegen'),
                        subtitle: Text(
                          reduced
                              ? 'Auf deinem Gerät ist „Bewegung reduzieren“ aktiv.'
                              : 'Hintergrund, Vorhänge, Licht und Publikum. '
                                    'Hindernisse und Requisiten bewegen sich immer.',
                        ),
                        value:
                            _motion.ready && _motion.sceneryMotion && !reduced,
                        onChanged: !_motion.ready || reduced
                            ? null
                            : (value) async {
                                final request = ++saveRequest;
                                updateSheet(() => saveError = null);
                                try {
                                  await _motion.setSceneryMotion(value);
                                } catch (_) {
                                  if (!sheetContext.mounted ||
                                      request != saveRequest) {
                                    return;
                                  }
                                  updateSheet(
                                    () => saveError =
                                        'Die Auswahl gilt für jetzt, konnte aber nicht auf diesem Gerät gespeichert werden.',
                                  );
                                }
                              },
                      ),
                      if (saveError != null)
                        Text(
                          saveError!,
                          style: StageText.note.copyWith(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                    ],
                  ),
                  _SettingsSection(
                    title: 'Darstellung',
                    children: [
                      _QualityChoice(
                        preferences: _qualities,
                        later: _phase == _Phase.playing,
                      ),
                    ],
                  ),
                  if (ghosts)
                    Builder(
                      builder: (context) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          GhostModeChoice(
                            key: const ValueKey('runner-ghosts'),
                            preferences: _menu,
                          ),
                          Text(
                            'Gilt für Wertungsläufe und Training der Wochenprobe.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                ],
                onRules: () => showRunnerRules(
                  context,
                  art: _art,
                  name: _wardrobe?.wornCharacterName() ?? 'Engel Logge',
                ),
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

/// The settings one below the other, with "Fertig" always in reach above them
/// and the way to the rules at the end.
class _SettingsSheet extends StatelessWidget {
  const _SettingsSheet({required this.sections, required this.onRules});
  final List<Widget> sections;
  final VoidCallback onRules;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    const side = EdgeInsets.symmetric(horizontal: StageSpace.xl);
    // Merged, as the font comes from the theme's own styles.
    final text = theme.textTheme;
    final quiet = text.bodySmall!
        .merge(StageText.note)
        .copyWith(color: scheme.onSurfaceVariant);
    return Theme(
      // One look for the headings and notes of all sections.
      data: theme.copyWith(
        textTheme: text.copyWith(
          titleSmall: text.titleSmall!
              .merge(StageText.section)
              .copyWith(color: scheme.onSurface),
          bodySmall: quiet,
        ),
        listTileTheme: theme.listTileTheme.copyWith(
          titleTextStyle: text.bodyLarge!
              .merge(StageText.row)
              .copyWith(fontSize: 15, color: scheme.onSurface),
          subtitleTextStyle: quiet,
        ),
      ),
      child: ConstrainedBox(
        // Below the handle, and always a strip of the page above it to tap.
        constraints: BoxConstraints(
          maxHeight:
              MediaQuery.sizeOf(context).height * .92 -
              kMinInteractiveDimension,
        ),
        child: SafeArea(
          child: Column(
            key: const ValueKey('runner-settings-sheet'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(
                  left: StageSpace.xl,
                  right: StageSpace.m,
                  bottom: StageSpace.xs,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: const FitWord(
                          'Spieleinstellungen',
                          style: StageText.spotlight,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Fertig'),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: StageSpace.m),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final section in sections) ...[
                        Padding(padding: side, child: section),
                        const Divider(
                          height: StageSpace.xl,
                          indent: StageSpace.xl,
                          endIndent: StageSpace.xl,
                        ),
                      ],
                      Padding(
                        // Together with the row's own margin the sheet's.
                        padding: const EdgeInsets.symmetric(
                          horizontal: StageSpace.xl - StageSpace.l,
                        ),
                        child: MenuRow(
                          key: const ValueKey('runner-settings-rules'),
                          icon: Icons.help_outline,
                          title: 'So wird gespielt',
                          onTap: onRules,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          StageSpace.xl,
                          StageSpace.s,
                          StageSpace.xl,
                          0,
                        ),
                        child: Text(
                          'Alles wird auf diesem Gerät gespeichert.',
                          style: quiet,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A heading and what is chosen below it.
class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        header: true,
        child: Text(title, style: Theme.of(context).textTheme.titleSmall),
      ),
      ...children,
    ],
  );
}

/// How much of the picture runs draw. A choice made in the pause waits for the
/// next run ([later]).
class _QualityChoice extends StatelessWidget {
  const _QualityChoice({required this.preferences, required this.later});
  final RunnerQualityPreferences preferences;
  final bool later;

  static String note(RunnerQualityChoice choice) => switch (choice) {
    RunnerQualityChoice.auto =>
      'Zeigt alles, bei warmem Gerät oder im Stromsparmodus ruhiger.',
    RunnerQualityChoice.full => 'Zeigt alles.',
    RunnerQualityChoice.calm => 'Der Glanz steht still, die Spur ist dünner.',
    RunnerQualityChoice.sparse =>
      'Ohne Spur, die Bühne steht still, Geister nur als Umriss.',
  };

  @override
  Widget build(BuildContext context) {
    final chosen = preferences.choice;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: StageSpace.xs),
        FilterChips(
          options: [
            for (final choice in RunnerQualityChoice.values)
              FilterOption(choice, choice.label),
          ],
          selected: chosen,
          onSelected: preferences.setChoice,
        ),
        const SizedBox(height: StageSpace.xs),
        Text(
          '${note(chosen)} Ändert nur das Bild, nicht den Lauf.'
          '${later ? ' Gilt ab dem nächsten Lauf.' : ''}',
          key: const ValueKey('runner-quality-note'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

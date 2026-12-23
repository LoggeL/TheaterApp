part of '../read_through_screen.dart';

/// The line that is on, always beginning at the same height; the one before
/// and the next ones stand smaller around it.
class _ReadingStage extends StatelessWidget {
  const _ReadingStage({
    required this.steps,
    required this.at,
    required this.roles,
    required this.mine,
    required this.scroll,
    required this.onGo,
  });
  final List<ReadStep> steps;
  final int at;
  final Map<String, SourceRole> roles;

  /// The readers speak this line themselves.
  final bool mine;
  final ScrollController scroll;
  final ValueChanged<int> onGo;

  @override
  Widget build(BuildContext context) {
    final step = steps[at];
    return LayoutBuilder(
      builder: (context, box) {
        final margin = StageSpace.pageForWidth(box.maxWidth);
        final side = ((box.maxWidth - 760) / 2).clamp(margin, double.infinity);
        final low = box.maxHeight < 480;
        // Room for the line before, so that the current one keeps its place.
        final above = MediaQuery.textScalerOf(
          context,
        ).scale(low ? 0 : 84).clamp(0.0, box.maxHeight * .25);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: () => onGo(at + 1),
          child: SingleChildScrollView(
            controller: scroll,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: box.maxHeight,
                minWidth: box.maxWidth,
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  side,
                  StageSpace.l,
                  side,
                  StageSpace.xl,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (above > 0)
                      SizedBox(
                        height: above,
                        child: at == 0
                            ? null
                            : _Beside(
                                step: steps[at - 1],
                                roles: roles,
                                before: true,
                                onTap: () => onGo(at - 1),
                              ),
                      ),
                    const SizedBox(height: StageSpace.m),
                    Semantics(
                      container: true,
                      liveRegion: true,
                      child: _Current(
                        step: step,
                        roles: roles,
                        mine: mine,
                        large: box.maxWidth >= Breakpoints.compact && !low,
                      ),
                    ),
                    const SizedBox(height: StageSpace.xxl),
                    for (var i = at + 1; i < steps.length && i <= at + 2; i++)
                      _Beside(
                        step: steps[i],
                        roles: roles,
                        onTap: () => onGo(i),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Current extends StatelessWidget {
  const _Current({
    required this.step,
    required this.roles,
    required this.mine,
    required this.large,
  });
  final ReadStep step;
  final Map<String, SourceRole> roles;
  final bool mine, large;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final accent = StageTheme.accentText(StageTheme.orange, theme.brightness);
    final size = large ? 32.0 : 25.0;
    final quiet = TextStyle(
      fontSize: size * .66,
      height: 1.4,
      letterSpacing: 0,
      fontStyle: FontStyle.italic,
      color: scheme.onSurfaceVariant,
    );
    final block = step.block;
    if (block == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            sceneLabel(step.scene).toUpperCase(),
            semanticsLabel: sceneLabel(step.scene),
            style: StageText.small.copyWith(letterSpacing: 1.2, color: accent),
          ),
          const SizedBox(height: StageSpace.s),
          Text(
            step.scene.title.trim().isEmpty
                ? sceneLabel(step.scene)
                : step.scene.title,
            style: TextStyle(
              fontSize: size,
              height: 1.2,
              fontWeight: FontWeight.w900,
              letterSpacing: -.5,
              color: scheme.onSurface,
            ),
          ),
          if (step.scene.setting.trim().isNotEmpty) ...[
            const SizedBox(height: StageSpace.s),
            Text(step.scene.setting, style: quiet),
          ],
        ],
      );
    }
    final spoken = block.kind == BlockKind.dialogue;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final direction in step.directions)
          Padding(
            padding: const EdgeInsets.only(bottom: StageSpace.m),
            child: Text(direction.text, style: quiet),
          ),
        if (spoken)
          Padding(
            padding: const EdgeInsets.only(bottom: StageSpace.s),
            child: Wrap(
              spacing: StageSpace.m,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  block.roles.isEmpty ? 'Ohne Rolle' : speakersOf(block, roles),
                  style: TextStyle(
                    fontSize: size * .56,
                    height: 1.3,
                    fontWeight: FontWeight.w900,
                    letterSpacing: .6,
                    color: accent,
                  ),
                ),
                if (mine)
                  const StatePill('Du bist dran', icon: Icons.mic_none_rounded),
              ],
            ),
          ),
        Text.rich(
          spoken
              ? spokenSpan(
                  block.text,
                  aside: quiet.copyWith(fontSize: size * .8),
                )
              : TextSpan(text: block.text),
          style: spoken
              ? TextStyle(
                  fontSize: size,
                  height: 1.4,
                  letterSpacing: 0,
                  color: scheme.onSurface,
                )
              : quiet.copyWith(fontSize: size * .84),
        ),
      ],
    );
  }
}

/// A line before or after the current one; a tap goes there.
class _Beside extends StatelessWidget {
  const _Beside({
    required this.step,
    required this.roles,
    required this.onTap,
    this.before = false,
  });
  final ReadStep step;
  final Map<String, SourceRole> roles;
  final VoidCallback onTap;
  final bool before;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final block = step.block;
    final style = TextStyle(
      fontSize: 16,
      height: 1.4,
      letterSpacing: 0,
      color: scheme.onSurfaceVariant,
    );
    final speaker = block == null || block.kind != BlockKind.dialogue
        ? null
        : speakersOf(block, roles);
    final text = Text.rich(
      TextSpan(
        children: [
          if (speaker != null && speaker.isNotEmpty)
            TextSpan(
              text: '$speaker  ',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          TextSpan(
            text: block?.text ?? sceneName(step.scene),
            style: block == null
                ? const TextStyle(fontWeight: FontWeight.w700)
                : block.kind == BlockKind.dialogue
                ? null
                : const TextStyle(fontStyle: FontStyle.italic),
          ),
        ],
      ),
      style: style,
      maxLines: before ? 2 : 3,
      overflow: TextOverflow.ellipsis,
    );
    return Semantics(
      button: true,
      hint: before ? 'Zurück zu dieser Zeile' : 'Weiter zu dieser Zeile',
      child: InkWell(
        borderRadius: StageRadius.controlAll,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Align(
            alignment: before
                ? AlignmentDirectional.bottomStart
                : AlignmentDirectional.centerStart,
            heightFactor: before ? null : 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: text,
            ),
          ),
        ),
      ),
    );
  }
}

/// What was measured, scene by scene, beside the estimate.
class _Times extends StatelessWidget {
  const _Times({required this.clock, required this.played});
  final ReadingClock clock;
  final ScriptSource played;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final scenes = [
      for (final s in played.scenes)
        if (clock.timeOf(s.id) > Duration.zero) s,
    ];
    if (scenes.isEmpty) {
      return const EmptyRow(
        'Die Zeit läuft, sobald ihr weitergeht oder vorlesen lasst.',
      );
    }
    final whole = clock.projected(ScriptTimeline.of(played).total);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RowSheet(
          leading: false,
          children: [
            for (final scene in scenes)
              SheetRow(
                title: sceneName(scene),
                subtitle: clock.estimateOf(scene.id) > Duration.zero
                    ? 'geschätzt ${clockTime(clock.estimateOf(scene.id))}'
                    : null,
                trailing: _time(context, clock.timeOf(scene.id)),
              ),
            SheetRow(
              title: 'Zusammen',
              strong: true,
              subtitle: 'geschätzt ${clockTime(clock.estimate)}',
              trailing: _time(context, clock.total),
            ),
          ],
        ),
        const SizedBox(height: StageSpace.m),
        Text(
          whole == null
              ? 'Nach etwa einer Minute Text lässt sich auf das ganze Stück '
                    'hochrechnen.'
              : 'In diesem Tempo dauert das ganze Stück '
                    '${aboutTime(whole)}, ohne Umbauten und Lacher.',
          style: quiet,
        ),
      ],
    );
  }

  Widget _time(BuildContext context, Duration time) => Text(
    clockTime(time),
    style: StageText.rowStrong.copyWith(
      color: Theme.of(context).colorScheme.onSurface,
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  );
}

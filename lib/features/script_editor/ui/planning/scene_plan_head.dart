part of 'scene_plan_view.dart';

/// How long the play is, how far its scenes are, and which of them are shown.
class _PlanHead extends StatelessWidget {
  const _PlanHead({
    required this.plan,
    required this.onRenumber,
    required this.hasStory,
    required this.begins,
    required this.only,
    required this.isShown,
    required this.onChoose,
    required this.onAll,
  });
  final ScenePlan plan;
  final VoidCallback onRenumber;
  final bool hasStory;

  /// The scenes that begin an act.
  final Set<String> begins;

  /// The strand or character whose scenes are shown alone.
  final StoryPlace? only;
  final bool Function(String id) isShown;
  final VoidCallback onChoose, onAll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final time = plan.duration > Duration.zero
        ? ' · ${aboutTime(plan.duration)}'
        : '';
    final title = Semantics(
      header: true,
      child: Text(
        plan.played.isEmpty
            ? 'Szenenplan'
            : '${Fmt.count(plan.played.length, 'Szene', 'Szenen')}$time',
        style: StageText.section.copyWith(color: scheme.onSurface),
      ),
    );
    final width = MediaQuery.sizeOf(context).width;
    final about = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (plan.inSequence)
          title
        else
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: StageSpace.s,
            children: [
              title,
              Tooltip(
                message: 'Nummeriert die Szenen von 1 an durch',
                child: TextButton(
                  onPressed: onRenumber,
                  child: const Text('Neu nummerieren'),
                ),
              ),
            ],
          ),
        const SizedBox(height: StageSpace.xs),
        if (plan.played.isEmpty)
          Text(
            'Leg eine Karte je Szene an und schreib darauf, was passiert. '
            'Den Text brauchst du dafür noch nicht.',
            style: quiet,
          )
        else
          Wrap(
            spacing: StageSpace.l,
            runSpacing: StageSpace.xs,
            children: [
              for (final status in SceneStatus.values.reversed)
                if (plan.withStatus(status) case final count when count > 0)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: status.tone(theme.brightness),
                        ),
                        child: const SizedBox.square(dimension: 8),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '$count ${switch (status) {
                          SceneStatus.done => 'fertig',
                          SceneStatus.none => 'ohne Stand',
                          _ => status.label,
                        }}',
                        style: quiet,
                      ),
                    ],
                  ),
            ],
          ),
      ],
    );
    final beside = width >= 760 && !StageText.isLarge(context);
    final filter = hasStory && plan.played.length > 1
        ? _filter(context, beside: beside)
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (filter != null && beside)
          Row(
            children: [
              Expanded(child: about),
              const SizedBox(width: StageSpace.l),
              Flexible(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: filter,
                ),
              ),
            ],
          )
        else ...[
          about,
          ?filter,
        ],
        if (plan.played.where((c) => c.duration > Duration.zero).length > 1)
          Padding(
            padding: const EdgeInsets.only(top: StageSpace.m),
            child: _Lengths(plan: plan, begins: begins, isShown: isShown),
          ),
        KeyHint(
          'Enter im Titel: nächste Szene · Alt+Pfeil hoch/runter: verschieben'
          '${hasStory ? ' · Alt+Enter: Szenenbogen' : ''}',
        ),
      ],
    );
  }

  Widget _filter(BuildContext context, {required bool beside}) {
    final scheme = Theme.of(context).colorScheme, only = this.only;
    final count = plan.played.where((c) => isShown(c.scene.id)).length;
    return Wrap(
      spacing: StageSpace.s,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: beside ? WrapAlignment.end : WrapAlignment.start,
      children: [
        Semantics(
          container: true,
          button: true,
          label: 'Gezeigte Szenen',
          value: only == null ? 'alle' : 'nur mit ${only.label}',
          onTap: onChoose,
          excludeSemantics: true,
          child: InkWell(
            key: const ValueKey('plan-filter'),
            borderRadius: StageRadius.controlAll,
            onTap: onChoose,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
              child: Align(
                widthFactor: 1,
                heightFactor: 1,
                child: KitPill(
                  text: only?.label ?? 'Alle Szenen',
                  mark: only == null
                      ? const Icon(Icons.filter_list_rounded)
                      : PlaceMark(only),
                  chosen: only != null,
                ),
              ),
            ),
          ),
        ),
        if (only != null) ...[
          Text(
            count == 0
                ? 'In keiner Szene'
                : 'In $count von ${plan.played.length} Szenen',
            style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
          ),
          TextButton(onPressed: onAll, child: const Text('Alle zeigen')),
        ],
      ],
    );
  }
}

/// The scenes as long as they play, so that one that has become too long
/// shows at a glance. Those not shown are pale, and between two acts there is
/// a gap.
class _Lengths extends StatelessWidget {
  const _Lengths({
    required this.plan,
    required this.begins,
    required this.isShown,
  });
  final ScenePlan plan;
  final Set<String> begins;
  final bool Function(String id) isShown;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return ExcludeSemantics(
      child: SizedBox(
        height: 14,
        child: Row(
          children: [
            for (final (i, card)
                in plan.played.where((c) => c.duration.inSeconds > 0).indexed)
              Expanded(
                flex: card.duration.inSeconds,
                child: Tooltip(
                  message:
                      '${sceneName(card.scene)}: '
                      '${playingTime(card.duration)}',
                  child: Padding(
                    padding: EdgeInsets.only(
                      left: i == 0
                          ? 0
                          : begins.contains(card.scene.id)
                          ? StageSpace.s
                          : 2,
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: isShown(card.scene.id)
                            ? card.scene.status.tone(brightness)
                            : Theme.of(
                                context,
                              ).colorScheme.onSurface.withValues(alpha: .1),
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

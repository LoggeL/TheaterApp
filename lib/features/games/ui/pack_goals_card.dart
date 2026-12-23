import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../app/theme/stage_tokens.dart';
import '../data/wardrobe_api.dart';
import '../domain/amounts.dart';
import 'runner/menu_parts.dart';
import 'wardrobe_cards.dart' show kmText;
import 'wardrobe_overview.dart' show TallyBar;

/// The shared goals for released skin packs and the contributor's set crates.
/// The content of a section that names it, so without a card or a title.
class PackGoalsCard extends StatelessWidget {
  const PackGoalsCard({super.key, required this.goals, this.onOpen});

  final List<PackGoal> goals;
  final ValueChanged<PackGoal>? onOpen;

  @override
  Widget build(BuildContext context) {
    if (goals.isEmpty) return const SizedBox.shrink();
    final current = [
      ...goals.where((goal) => goal.crates > 0),
      ...goals.where((goal) => !goal.reached && goal.crates == 0),
    ];
    final completed = goals
        .where((goal) => goal.reached && goal.crates == 0)
        .toList();
    List<Widget> rows(List<PackGoal> goals) => [
      for (final (index, goal) in goals.indexed) ...[
        if (index > 0)
          const Divider(
            height: StageSpace.l,
            indent: StageSpace.l,
            endIndent: StageSpace.l,
          ),
        _goal(context, goal),
      ],
    ];
    return Column(
      key: const ValueKey('runner-pack-goals'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...rows(current),
        if (completed.isNotEmpty)
          ExpansionTile(
            key: const PageStorageKey('pack-completed-goals'),
            shape: const Border(),
            collapsedShape: const Border(),
            title: const Text('Abgeschlossene Ziele', style: StageText.row),
            subtitle: Text(
              completed.length == 1
                  ? '1 Skinpack'
                  : '${completed.length} Skinpacks',
              style: StageText.note,
            ),
            children: rows(completed),
          ),
        const SizedBox(height: StageSpace.s),
      ],
    );
  }

  Widget _goal(BuildContext context, PackGoal goal) {
    final quiet = StageText.note.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return Column(
      key: ValueKey('pack-goal-${goal.releaseId}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            StageSpace.l,
            StageSpace.xs,
            StageSpace.l,
            StageSpace.s,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(goal.name, style: StageText.rowStrong),
              const SizedBox(height: StageSpace.s),
              Semantics(
                label:
                    '${goal.name}: ${kmText(goal.meters)} von ${kmText(goal.goalMeters)}',
                value: percentText((goal.fraction * 100).round()),
                excludeSemantics: true,
                child: TallyBar(goal.fraction, color: StageTheme.orange),
              ),
              const SizedBox(height: StageSpace.s),
              Text(
                goal.reached
                    ? 'Ensembleziel erreicht: ${kmText(goal.goalMeters)}'
                    : '${kmText(goal.meters)} von ${kmText(goal.goalMeters)} gemeinsam',
              ),
              if (!goal.reached)
                Text('Noch ${kmText(goal.remaining)} bis zum Ziel.'),
              const SizedBox(height: StageSpace.xs),
              Text(
                'Dein Beitrag: ${kmText(goal.contributionMeters)} · '
                '${goal.contributors} ${goal.contributors == 1 ? 'Person' : 'Personen'} dabei',
                style: quiet,
              ),
              const SizedBox(height: StageSpace.xs),
              Text(
                '${goal.crateCount} Set-Kisten für alle, die bis zum Erreichen des Ziels mitlaufen. '
                'Die Kisten enthalten nur Figuren aus diesem Skinpack.',
                style: quiet,
              ),
              if (goal.crates == 0 && goal.reached) ...[
                const SizedBox(height: StageSpace.xs),
                Text(
                  goal.eligible
                      ? 'Deine Set-Kisten sind geöffnet.'
                      : goal.contributionMeters > 0
                      ? 'Für dieses abgeschlossene Ziel sind keine Set-Kisten verfügbar.'
                      : 'Für dieses abgeschlossene Ziel ist kein eigener Beitrag erfasst.',
                  style: quiet,
                ),
              ],
            ],
          ),
        ),
        if (goal.crates > 0)
          MenuRow(
            key: ValueKey('open-pack-${goal.releaseId}'),
            icon: Icons.inventory_2_outlined,
            strong: true,
            title: goal.crates == 1
                ? '1 Set-Kiste bereit'
                : '${goal.crates} Set-Kisten bereit',
            value: 'Öffnen',
            accent: true,
            onTap: onOpen == null ? null : () => onOpen!(goal),
          ),
      ],
    );
  }
}

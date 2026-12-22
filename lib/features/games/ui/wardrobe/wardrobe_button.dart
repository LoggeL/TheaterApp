import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../data/wardrobe_api.dart';
import 'wardrobe_texts.dart';

/// After a run: what it added to the Ensemble-Strecke, and a milestone it
/// reached.
class EnsembleRunNote extends StatelessWidget {
  const EnsembleRunNote(this.run, {super.key});
  final EnsembleRun run;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      key: const ValueKey('runner-ensemble'),
      children: [
        const SizedBox(height: 8),
        Text(
          ensembleRunText(run),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
        for (final m in run.reached) ...[
          const SizedBox(height: 6),
          Text(
            ensembleReachedText(m),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: StageTheme.orange,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ],
    );
  }
}

/// Whether [w] has a crate waiting that can be opened.
bool crateWaiting(Wardrobe? w) =>
    w != null &&
    (w.progress.canOpen ||
        w.progress.ensembleCrates > 0 ||
        w.progress.missionCrates > 0 ||
        w.eventCrates.isNotEmpty ||
        w.gala.crates > 0 ||
        w.weekly.crates > 0 ||
        w.packCrates > 0);

/// A small "Garderobe" button with the number of waiting crates.
class WardrobeButton extends StatelessWidget {
  const WardrobeButton({
    super.key,
    required this.crates,
    required this.onPressed,
  });
  final int crates;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    key: const ValueKey('runner-wardrobe'),
    onPressed: onPressed,
    icon: Badge(
      isLabelVisible: crates > 0,
      label: Text('$crates'),
      child: const Icon(Icons.checkroom),
    ),
    label: const Text('Garderobe'),
  );
}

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

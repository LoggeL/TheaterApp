import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../../domain/stage_runner.dart';
import '../stage_runner_art.dart';
import 'runner_pictures.dart';

/// How the flight is steered, in one line.
const runnerSteering = 'Halten zum Steigen, Loslassen zum Sinken';

/// Why [name] hangs up there at all.
String runnerStory(String name) =>
    '$name hängt zum ersten Mal am Flugseil – und die Technik hat die Bühne nicht aufgeräumt.';

String _pickupLabel(PickupKind kind) => switch (kind) {
  PickupKind.rose => 'Rose',
  PickupKind.mask => 'Maske',
  PickupKind.star => 'Stern des Abends',
};

/// "So wird gespielt": how the game is played and what counts, as a sheet
/// from the bottom. [art] brings the pictures and names of the worn backdrop,
/// [name] whoever is worn.
Future<void> showRunnerRules(
  BuildContext context, {
  RunnerArt? art,
  String name = 'Engel Logge',
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => _RunnerRules(art: art, name: name),
);

class _RunnerRules extends StatelessWidget {
  const _RunnerRules({required this.art, required this.name});
  final RunnerArt? art;
  final String name;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final note = StageText.note.copyWith(
      fontSize: 14,
      color: scheme.onSurfaceVariant,
    );
    Widget legend(PickupKind? kind, String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: StageSpace.xs),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 32,
            child: CustomPaint(painter: RunnerLegendPainter(kind, art)),
          ),
          const SizedBox(width: StageSpace.m),
          Expanded(child: Text(label, style: StageText.row)),
          const SizedBox(width: StageSpace.s),
          Text(value, style: StageText.rowStrong),
        ],
      ),
    );
    return SafeArea(
      child: SingleChildScrollView(
        key: const ValueKey('runner-rules-sheet'),
        padding: const EdgeInsets.fromLTRB(
          StageSpace.xl,
          0,
          StageSpace.xl,
          StageSpace.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('So wird gespielt', style: StageText.spotlight),
            const SizedBox(height: StageSpace.xs),
            Text(
              runnerSteering,
              style: StageText.rowStrong.copyWith(
                color: StageTheme.accentText(
                  StageTheme.orange,
                  Theme.of(context).brightness,
                ),
              ),
            ),
            const SizedBox(height: StageSpace.m),
            Text(runnerStory(name), style: note),
            const SizedBox(height: StageSpace.s),
            Text(
              'Vorbei an Kisten, Kulissen, Scheinwerfern und fallenden Requisiten, immer schneller, bis der Vorhang fällt.',
              style: note,
            ),
            const SizedBox(height: StageSpace.m),
            legend(null, 'Jeder Meter', '+1'),
            for (final kind in PickupKind.values)
              legend(
                kind,
                // A backdrop's own collectible keeps the plain name the
                // missions use: "Bonbon (Rose)".
                switch (art?.pickupNames[kind]) {
                  final name? => '$name (${_pickupLabel(kind)})',
                  null => _pickupLabel(kind),
                },
                '+${kind.points}',
              ),
            const SizedBox(height: StageSpace.m),
            Text(
              'Halten zieht dich nach oben, Loslassen lässt dich sinken: Finger oder Maustaste auf der Bühne, am Rechner auch Leertaste oder Pfeil nach oben. Ein Zusammenstoß beendet den Lauf.',
              style: note,
            ),
          ],
        ),
      ),
    );
  }
}

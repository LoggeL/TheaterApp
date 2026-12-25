import 'package:flutter/material.dart';

import '../../../../shared/widgets.dart';
import '../../domain/planning/ensemble_plan.dart';
import 'ensemble_reading.dart';

export 'ensemble_reading.dart' show ReadEnsemble, ensembleReader;

/// How the overview of the ensemble is to be printed. The wishes stay out of
/// it unless they are asked for: a sheet is passed around.
class EnsemblePrint {
  EnsemblePrint(this._read);
  final ReadEnsemble _read;
  bool byScene = false, wishes = false;

  late final _cast = _read(wishes: false), _wished = _read(wishes: true);
  bool get hasWishes => _wished.hasWishes;
  EnsemblePlan get plan => wishes ? _wished : _cast;
  ({EnsemblePlan plan, bool byScene}) get sheet =>
      (plan: plan, byScene: byScene);
}

/// The choices of the print sheet for the overview of the ensemble.
class EnsemblePrintOptions extends StatefulWidget {
  const EnsemblePrintOptions(this.print, {super.key});
  final EnsemblePrint print;

  @override
  State<EnsemblePrintOptions> createState() => _EnsemblePrintOptionsState();
}

class _EnsemblePrintOptionsState extends State<EnsemblePrintOptions> {
  EnsemblePrint get _print => widget.print;

  @override
  Widget build(BuildContext context) {
    if (_print.plan.isEmpty) {
      return const EmptyRow('Noch ist niemand auf der Bühne.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Wer wann welche Rolle spielt und was dort zu tun ist, auch ohne '
          'Text.',
          style: StageText.note.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: StageSpace.m),
        FilterChips<bool>(
          options: const [
            FilterOption(false, 'Nach Person'),
            FilterOption(true, 'Nach Szene'),
          ],
          selected: _print.byScene,
          onSelected: (on) => setState(() => _print.byScene = on),
        ),
        if (_print.hasWishes) ...[
          const SizedBox(height: StageSpace.l),
          RowSheet(
            leading: false,
            children: [
              SwitchRow(
                title: 'Wunschbesetzung mitdrucken',
                subtitle: 'Gefragt hat sie noch niemand',
                value: _print.wishes,
                first: true,
                last: true,
                onChanged: (on) => setState(() => _print.wishes = on),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

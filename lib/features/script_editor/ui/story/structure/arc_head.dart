import 'package:flutter/material.dart';

import '../kit/kit.dart';
import '../kit/kit_menu.dart';
import 'structure_plan.dart';

/// Chooses the strand whose steps stand below the arc.
class StrandButton extends StatelessWidget {
  const StrandButton({
    super.key,
    required this.strands,
    required this.shown,
    required this.onChanged,
  });
  final List<StoryCard> strands;

  /// Null when no steps are to be seen.
  final StoryCard? shown;

  /// Gets the id, '' for none.
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final shown = this.shown;
    return KitMenuButton(
      label: 'Strang unter dem Bogen',
      value: shown == null ? 'Keiner' : StoryBook.cardLabel(shown),
      tooltip: 'Welche Schritte unter dem Bogen stehen',
      entries: () => [
        for (final strand in strands)
          KitMenuEntry(
            StoryBook.cardLabel(strand),
            () => onChanged(strand.id),
            mark: StoryDot(strand.color, size: 14),
            chosen: strand.id == shown?.id,
          ),
        KitMenuEntry(
          'Keine Schritte zeigen',
          () => onChanged(''),
          chosen: shown == null,
        ),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 280),
        child: KitPill(
          text: shown == null ? 'Strang' : _short(StoryBook.cardLabel(shown)),
          mark: shown == null ? null : StoryDot(shown.color),
          chosen: shown != null,
        ),
      ),
    );
  }

  static String _short(String text) =>
      text.length > 40 ? '${text.substring(0, 40).trimRight()} …' : text;
}

/// Opens the structures; shows the one that was chosen.
class StructureButton extends StatelessWidget {
  const StructureButton({super.key, required this.name, required this.onTap});
  final String? name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Vorlagen für den Aufbau',
    excludeFromSemantics: true,
    child: Semantics(
      container: true,
      button: true,
      label: 'Vorlage',
      value: name ?? 'Noch keine',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: StageRadius.controlAll,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          child: Align(
            widthFactor: 1,
            heightFactor: 1,
            child: KitPill(
              text: name ?? 'Vorlage',
              mark: const Icon(Icons.show_chart_rounded),
              chosen: name != null,
            ),
          ),
        ),
      ),
    ),
  );
}

/// What the lines mean, and how to bend the arc.
class ArcLegend extends StatelessWidget {
  const ArcLegend({super.key, required this.plan, required this.arc});
  final StructurePlan plan;

  /// Has the focus while the keys go to the arc.
  final FocusNode arc;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    if (plan.scenes.isEmpty) return const SizedBox.shrink();
    Widget entry(Widget mark, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        mark,
        const SizedBox(width: 6),
        Flexible(child: Text(text, style: style)),
      ],
    );
    return ListenableBuilder(
      listenable: arc,
      builder: (context, _) => Wrap(
        spacing: StageSpace.l,
        runSpacing: StageSpace.xs,
        children: [
          if (plan.structure case final structure?) ...[
            entry(
              SizedBox(
                width: 18,
                height: 2,
                child: ColoredBox(color: scheme.onSurface),
              ),
              'Dein Stück',
            ),
            entry(
              Container(
                width: 18,
                height: 10,
                decoration: BoxDecoration(
                  color: scheme.onSurface.withValues(alpha: .1),
                  border: Border(
                    top: BorderSide(
                      color: scheme.onSurfaceVariant.withValues(alpha: .6),
                    ),
                  ),
                ),
              ),
              'Vorlage „${structure.name}“',
            ),
          ],
          if (_help() case final help?) Text(help, style: style),
        ],
      ),
    );
  }

  String? _help() {
    if (hasKeyboard && arc.hasFocus) {
      return 'Pfeil hoch, runter: Spannung · links, rechts: Szene'
          '${plan.realActs.isEmpty ? '' : ' · mit Umschalt: Aktbeginn'}';
    }
    if (!plan.hasLevels) {
      return hasKeyboard
          ? 'Wo wird es eng? Zieh einen Punkt nach oben.'
          : 'Wo wird es eng? Tippe eine Szene an und wähle die Spannung.';
    }
    return plan.duration > Duration.zero
        ? 'Je länger die Szene, desto breiter'
        : null;
  }
}

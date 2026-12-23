import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../shared/widgets.dart';
import '../../domain/line_learning.dart';
import 'reader_style.dart';

/// How much of the own line is visible.
enum LearnHint { hidden, initials, full }

const _panelPadding = EdgeInsets.fromLTRB(
  StageSpace.l,
  StageSpace.m,
  StageSpace.l,
  StageSpace.l,
);

class _PanelLabel extends StatelessWidget {
  const _PanelLabel(this.text, {required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: StageSpace.s),
    child: Text(
      text,
      style: StageText.small.copyWith(letterSpacing: .8, color: color),
    ),
  );
}

/// The line that gives the cue, with the stage directions after it.
class CuePanel extends StatelessWidget {
  const CuePanel({
    super.key,
    required this.label,
    required this.text,
    required this.directions,
    required this.textSize,
  });
  final String label, text;
  final List<String> directions;
  final double textSize;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return RowSheet(
      children: [
        Padding(
          padding: _panelPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _PanelLabel(label, color: scheme.onSurfaceVariant),
              Text(
                text,
                key: const ValueKey('learn-prompt'),
                style: TextStyle(fontSize: textSize, height: 1.4),
              ),
              for (final direction in directions)
                Padding(
                  padding: const EdgeInsets.only(top: StageSpace.s),
                  child: Text(
                    direction,
                    style: TextStyle(
                      fontSize: textSize * .78,
                      fontStyle: FontStyle.italic,
                      height: 1.35,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The own line: hidden, as first letters or in full. Tapping it shows more.
class OwnLinePanel extends StatelessWidget {
  const OwnLinePanel({
    super.key,
    required this.label,
    required this.hint,
    required this.text,
    required this.textSize,
    required this.onTap,
  });
  final String label, text;
  final LearnHint hint;
  final double textSize;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = readerAccentText(context);
    return Material(
      color: readerAccent.withValues(alpha: dark ? .14 : .08),
      shape: RoundedRectangleBorder(
        borderRadius: StageRadius.sheetAll,
        side: BorderSide(color: readerAccent.withValues(alpha: .6), width: 1.5),
      ),
      child: InkWell(
        key: const ValueKey('learn-own-line'),
        borderRadius: StageRadius.sheetAll,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 140),
          child: Padding(
            padding: _panelPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _PanelLabel(label, color: accent),
                switch (hint) {
                  LearnHint.hidden => _CoveredLine(textSize: textSize),
                  LearnHint.initials => Text(
                    initialsHint(text),
                    key: const ValueKey('learn-initials'),
                    style: TextStyle(
                      fontSize: textSize * 1.05,
                      height: 1.5,
                      letterSpacing: 2,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  LearnHint.full => Text(
                    text,
                    key: const ValueKey('learn-line'),
                    style: TextStyle(
                      fontSize: textSize,
                      height: 1.4,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                },
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Bars in place of the own line, and what to do.
class _CoveredLine extends StatelessWidget {
  const _CoveredLine({required this.textSize});
  final double textSize;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Dein Text ist verdeckt. Tippen zeigt die Anfangsbuchstaben.',
    child: ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.visibility_off_outlined,
                color: readerAccentText(context),
                size: 20,
              ),
              const SizedBox(width: StageSpace.s),
              Expanded(
                child: Text(
                  'Sprich deinen Text. Tippe hier für die Anfangsbuchstaben.',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: StageSpace.m),
          for (final width in const [1.0, .82, .55])
            FractionallySizedBox(
              widthFactor: width,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: ColoredBox(
                  color: readerAccent.withValues(alpha: .18),
                  child: SizedBox(height: textSize * .7),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

/// The learning state of the chosen scenes at a glance.
class LearnSummary extends StatelessWidget {
  const LearnSummary({
    super.key,
    required this.total,
    required this.fresh,
    required this.weak,
    required this.mastered,
  });
  final int total, fresh, weak, mastered;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget stat(int value, String label, Color color) => Expanded(
      child: MergeSemantics(
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '$value',
                style: StageText.detail.copyWith(color: color),
              ),
            ),
            Text(
              label,
              style: StageText.note.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
    return RowSheet(
      children: [
        Padding(
          padding: const EdgeInsets.all(StageSpace.l),
          child: Column(
            children: [
              Row(
                children: [
                  stat(
                    mastered,
                    'sitzen',
                    StageTheme.greenTone.of(theme.brightness),
                  ),
                  stat(weak, 'üben', readerAccentText(context)),
                  stat(fresh, 'neu', theme.colorScheme.onSurface),
                ],
              ),
              const SizedBox(height: StageSpace.m),
              LinearProgressIndicator(
                minHeight: 8,
                borderRadius: const BorderRadius.all(Radius.circular(4)),
                value: total == 0 ? 0 : mastered / total,
                semanticsLabel: 'Sichere Repliken',
                color: StageTheme.greenTone.of(theme.brightness),
                backgroundColor: theme.colorScheme.outlineVariant.withValues(
                  alpha: .5,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

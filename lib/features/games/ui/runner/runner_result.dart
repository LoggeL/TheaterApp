import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/widgets.dart' show NoticeBar, NoticeTone;
import '../../data/missions_api.dart';
import '../../data/wardrobe_api.dart';
import '../../data/weekly_api.dart' show WeeklyRunResult;
import '../missions_card.dart' show MissionRunNote;
import '../wardrobe/wardrobe_texts.dart';
import '../wardrobe_cards.dart' show kmText;
import 'menu_parts.dart';

final _number = NumberFormat.decimalPattern('de');

/// "Nächste Kiste: noch 1.000 Punkte".
String nextCrateShort(RunnerProgress p) => p.complete && !p.dupes
    ? nextCrateText(p)
    : 'Nächste Kiste: noch ${crateUnitText(p, p.remaining)}';

/// "Neuer Bestwert · 80 mehr als bisher"; without the difference when there
/// was none [before].
String newBestText(int score, int? before) =>
    before != null && before > 0 && score > before
    ? 'Neuer Bestwert · ${_number.format(score - before)} mehr als bisher'
    : 'Neuer Bestwert!';

enum RunnerStatusKind { quiet, record, failed }

/// What became of a run's points.
@immutable
class RunnerResultStatus {
  const RunnerResultStatus(
    this.text, {
    this.icon,
    this.kind = RunnerStatusKind.quiet,
  });
  final String text;
  final IconData? icon;
  final RunnerStatusKind kind;

  @override
  bool operator ==(Object other) =>
      other is RunnerResultStatus &&
      other.text == text &&
      other.icon == icon &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(text, icon, kind);
}

/// The last run, in the hero's place: its points, what became of them, and
/// what it brought.
class RunnerResultCard extends StatelessWidget {
  const RunnerResultCard({
    super.key,
    required this.figure,
    required this.score,
    required this.meters,
    required this.collected,
    required this.line,
    this.mode,
    this.ranked = true,
    this.status,
    this.weekly,
    this.earnings,
  });

  /// The fallen figure, 84 × 64.
  final Widget figure;
  final int score, meters, collected;

  /// The closing line of this run.
  final String line;

  /// Which run of the Wochenprobe it was; null for a free one.
  final String? mode;

  /// Whether the points go to a list; then a line keeps its place for
  /// [status], which arrives later.
  final bool ranked;
  final RunnerResultStatus? status;

  /// [RunnerWeeklyLines] and [RunnerEarnings].
  final Widget? weekly, earnings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    return Material(
      key: const ValueKey('runner-result'),
      color: theme.cardTheme.color ?? scheme.surface,
      borderRadius: StageRadius.sheetAll,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: StageSpace.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: StageSpace.l),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (mode != null)
                              Text(
                                mode!,
                                key: const ValueKey('runner-weekly-mode'),
                                style: quiet,
                              ),
                            Text(
                              'Der Vorhang fällt!',
                              style: StageText.chip.copyWith(
                                color: StageTheme.accentText(
                                  StageTheme.orange,
                                  theme.brightness,
                                ),
                              ),
                            ),
                            FitWord(
                              pointsText(score),
                              key: const ValueKey('runner-result-score'),
                              line: true,
                              style: StageText.page.copyWith(
                                color: scheme.onSurface,
                              ),
                            ),
                            Text(
                              '${metersText(meters)} · $collected ${collected == 1 ? 'Requisite' : 'Requisiten'}',
                              style: quiet,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: StageSpace.m),
                      SizedBox(width: 84, height: 64, child: figure),
                    ],
                  ),
                  if (ranked) ...[
                    const SizedBox(height: StageSpace.m),
                    _StatusLine(status),
                  ],
                  const SizedBox(height: StageSpace.s),
                  Text(
                    '„$line“',
                    style: StageText.note.copyWith(
                      fontSize: 14,
                      fontStyle: FontStyle.italic,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            ?weekly,
            ?earnings,
          ],
        ),
      ),
    );
  }
}

/// The line with a run's [RunnerResultStatus]. It keeps its height while
/// empty, so nothing below moves when the server answers.
class _StatusLine extends StatelessWidget {
  const _StatusLine(this.status);
  final RunnerResultStatus? status;

  @override
  Widget build(BuildContext context) {
    final status = this.status;
    final height =
        MediaQuery.textScalerOf(context).scale(18) + 2 * StageSpace.s;
    if (status == null) return SizedBox(height: height);
    final brightness = Theme.of(context).brightness;
    final (:fill, :foreground) = switch (status.kind) {
      RunnerStatusKind.record => StageTheme.tintedLabel(
        StageTheme.green,
        brightness,
      ),
      RunnerStatusKind.failed => NoticeBar.colors(NoticeTone.error, brightness),
      RunnerStatusKind.quiet => NoticeBar.colors(
        NoticeTone.neutral,
        brightness,
      ),
    };
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: StageRadius.controlAll,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: height),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: StageSpace.m,
              vertical: StageSpace.s,
            ),
            child: Row(
              children: [
                if (status.icon != null) ...[
                  Icon(status.icon, size: 18, color: foreground),
                  const SizedBox(width: StageSpace.s),
                ],
                Expanded(
                  child: Text(
                    status.text,
                    key: const ValueKey('runner-result-status'),
                    style: StageText.button.copyWith(
                      fontSize: 14,
                      color: foreground,
                      fontWeight: status.kind == RunnerStatusKind.record
                          ? null
                          : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Das hat der Lauf gebracht": a line for everything the run added, and the
/// way to the next crate. Only lines with something to tell.
class RunnerEarnings extends StatelessWidget {
  const RunnerEarnings({
    super.key,
    required this.progress,
    this.missions,
    this.names = const {},
    this.dailyBonus = false,
    this.bonusOpen = false,
    this.together = false,
    this.onCrates,
  });

  /// Null while the server's answer is on its way.
  final RunnerProgress? progress;

  /// The day's missions after this run, where the server has them.
  final DailyMissions? missions;

  /// What the worn backdrop calls the pickups.
  final Map<String, String> names;

  /// Whether the server knows the Tagesbonus, and whether it is still open:
  /// a run of 0 m leaves it for the next one.
  final bool dailyBonus, bonusOpen;

  /// Whether the server knows the Ensemble-Strecke.
  final bool together;
  final VoidCallback? onCrates;

  Widget _crates(String title, int count, {bool first = true}) => MenuRow(
    key: first ? const ValueKey('runner-result-open-crate') : null,
    icon: Icons.inventory_2_outlined,
    strong: true,
    title: title,
    value: '+$count',
    accent: true,
    onTap: onCrates,
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final p = progress, day = missions;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: StageSpace.m),
        Divider(
          height: 1,
          indent: StageSpace.l,
          endIndent: StageSpace.l,
          color: scheme.outlineVariant,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            StageSpace.l,
            StageSpace.m,
            StageSpace.l,
            StageSpace.xs,
          ),
          child: Text(
            'Das hat der Lauf gebracht',
            style: StageText.button.copyWith(color: scheme.onSurface),
          ),
        ),
        if (p == null)
          const MenuPlaceholder(rows: 2)
        else ...[
          if (p.newCrates > 0)
            _crates(
              p.newCrates == 1 ? 'Neue Kostümkiste' : 'Neue Kostümkisten',
              p.newCrates,
            ),
          if (day != null &&
              day.justCompletedAll &&
              day.dailyReward?.isItem != true)
            _crates('Missionskiste', 1, first: p.newCrates == 0),
          if (day != null) MissionRunNote(day, names: names),
          ?_gained(p, scheme.onSurface),
          if (p.ensemble case final run? when together) ...[
            MenuRow(
              key: const ValueKey('runner-ensemble'),
              icon: Icons.groups_outlined,
              title: 'Fürs Ensemble',
              // A short run counts too: not "+0 km".
              value:
                  '+${run.gained < 1000 ? metersText(run.gained) : kmText(run.gained)}',
              valueColor: scheme.onSurface,
            ),
            for (final m in run.reached)
              MenuRow(
                icon: Icons.auto_awesome,
                strong: true,
                title: ensembleReachedText(m),
              ),
          ],
          Padding(
            key: const ValueKey('runner-progress'),
            padding: const EdgeInsets.fromLTRB(
              StageSpace.l,
              StageSpace.s,
              StageSpace.l,
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                RunnerBar(p.complete ? 1 : p.fraction),
                const SizedBox(height: 6),
                Text(
                  bonusOpen
                      ? '${nextCrateShort(p)} · der erste Lauf heute zählt noch doppelt'
                      : nextCrateShort(p),
                  style: StageText.note.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// What the run itself added towards the next crate, with the Tagesbonus;
  /// the missions have lines of their own.
  Widget? _gained(RunnerProgress p, Color color) {
    final points = p.inPoints ? p.gainedPoints : null;
    final run = points?.run ?? p.gained;
    final bonus = dailyBonus ? points?.bonus ?? p.bonus : 0;
    if (run + bonus <= 0) return null;
    final what = points != null ? 'Kistenpunkte' : 'Strecke für die Kisten';
    final sum = points != null
        ? _number.format(run + bonus)
        : metersText(run + bonus);
    return MenuRow(
      key: const ValueKey('runner-result-gained'),
      icon: Icons.trending_up,
      title: bonus > 0 ? '$what, erster Lauf doppelt' : what,
      value: '+$sum',
      valueColor: color,
    );
  }
}

/// What a run of the Wochenprobe adds to the result: for a ranked one the
/// week's best, the place and the attempts left; and the way back to a free
/// run.
class RunnerWeeklyLines extends StatelessWidget {
  const RunnerWeeklyLines({
    super.key,
    required this.ranked,
    required this.used,
    required this.max,
    this.result,
    this.saving = false,
    this.onFreeRun,
  });
  final bool ranked, saving;

  /// The attempts, as [result] says or as known at the start.
  final int used, max;
  final WeeklyRunResult? result;
  final VoidCallback? onFreeRun;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final best = result?.best, rank = result?.rank;
    final late = result?.ranked == false;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        StageSpace.l,
        StageSpace.s,
        StageSpace.l,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (ranked && best != null)
            Text(
              [
                'Dein Wochenbestwert: ${pointsText(best.score)}',
                if (rank != null) 'Platz $rank',
              ].join(' · '),
              key: const ValueKey('runner-weekly-result'),
              style: StageText.button.copyWith(color: scheme.onSurface),
            ),
          if (ranked && late)
            Text(
              'Die Woche ist bereits abgeschlossen. Dieser Lauf zählt als Training; dein Fortschritt bleibt erhalten.',
              style: style,
            )
          else if (ranked && used > 0 && !saving)
            Text(switch (max - used) {
              <= 0 => 'Alle Versuche dieser Woche genutzt',
              1 => 'Noch 1 Versuch diese Woche',
              final n => 'Noch $n Versuche diese Woche',
            }, style: style),
          if (!ranked)
            Text('Training zählt nicht für die Wochenwertung.', style: style),
          Transform.translate(
            offset: const Offset(-StageSpace.m, 0),
            child: TextButton.icon(
              key: const ValueKey('runner-free-run'),
              onPressed: onFreeRun,
              icon: const Icon(Icons.play_arrow, size: 20),
              label: const Text('Freier Lauf'),
            ),
          ),
        ],
      ),
    );
  }
}

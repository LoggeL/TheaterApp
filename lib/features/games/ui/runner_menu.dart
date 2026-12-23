import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../app/theme/stage_tokens.dart';
import '../../../shared/widgets.dart' show SpotlightCard, SpotlightTone;
import '../data/weekly_api.dart' show WeeklyTrophies, WeeklyTrophy;
import '../domain/amounts.dart';
import '../domain/berlin_time.dart';
import 'runner/menu_parts.dart';
import 'runner/runner_result.dart';
import 'runner/runner_rules.dart';
import 'wardrobe/wardrobe_texts.dart';

export '../domain/berlin_time.dart';
export 'runner/menu_parts.dart';
export 'runner/runner_ranking.dart';
export 'runner/runner_result.dart';
export 'runner/runner_rules.dart';

final _number = NumberFormat.decimalPattern('de');

/// The Bühnenlauf menu ("Hub") in its parts, top down: [RunnerHero] (who is
/// worn, the own best and the next crate), the day's missions,
/// [RunnerWeeklyCard], [RunnerCollectionCard] and [RunnerRankingCard]. The
/// start itself stays below them, in the [RunnerActionBar].

/// "Bestwert 4.180 · Platz 12 im Monat": the own best run with the place in
/// this month's list where there is one ([monthShown]), else with the one of
/// all time.
String runnerBestText(
  int best, {
  int? rank,
  int players = 0,
  int? monthRank,
  bool monthShown = false,
}) => [
  'Bestwert ${_number.format(best)}',
  if (monthRank != null)
    'Platz $monthRank im Monat'
  else if (rank != null)
    monthShown
        ? 'Allzeit Platz $rank'
        : players > 0
        ? 'Platz $rank von $players'
        : 'Platz $rank',
].join(' · ');

/// Who is worn, on the dark stage: the figure, its name and role, the own
/// best and the way to the next crate. A plain surface: no gradient, no clip.
class RunnerHero extends StatelessWidget {
  const RunnerHero({
    super.key,
    required this.figure,
    required this.name,
    this.role,
    this.best,
    this.nextCrate,
    this.nextCrateFraction,
    this.bonusOpen = false,
    this.story,
    this.loading = false,
  });

  /// The worn figure, 72 × 92.
  final Widget figure;

  /// Whoever is worn ("Elena"), and as whom ("als Lucy").
  final String name;
  final String? role;

  /// [runnerBestText]; null before the first run.
  final String? best;

  /// [nextCrateShort] with its share of the way.
  final String? nextCrate;
  final double? nextCrateFraction;

  /// Whether today's first run still counts twice for the crates.
  final bool bonusOpen;

  /// Why the figure hangs up there and how to steer; for the first visit.
  final String? story;

  /// Whether the wardrobe is still on its way: grey lines keep the room of
  /// what it brings.
  final bool loading;

  static const _text = Color(0xFFF2F3ED);

  @override
  Widget build(BuildContext context) {
    final surface = SpotlightCard.background(
      SpotlightTone.ink,
      Theme.of(context).brightness,
    );
    Widget waiting(double width, double height) => MenuWait(
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: _text.withValues(alpha: .12),
            borderRadius: BorderRadius.circular(6),
          ),
          child: SizedBox(width: width, height: height),
        ),
      ),
    );
    return Material(
      key: const ValueKey('runner-hero'),
      color: surface,
      borderRadius: StageRadius.sheetAll,
      child: Padding(
        padding: const EdgeInsets.all(StageSpace.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                SizedBox(width: 72, height: 92, child: figure),
                const SizedBox(width: StageSpace.l),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        name,
                        key: const ValueKey('runner-hero-name'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: StageText.spotlight.copyWith(color: _text),
                      ),
                      if (role != null)
                        Text(
                          role!,
                          key: const ValueKey('runner-hero-role'),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: StageText.note.copyWith(
                            color: SpotlightCard.muted,
                          ),
                        )
                      else if (loading)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: waiting(120, 14),
                        ),
                      if (best != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            best!,
                            key: const ValueKey('stand-best'),
                            style: StageText.chip.copyWith(
                              color: StageTheme.onInkAccent,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (story != null) ...[
              const SizedBox(height: StageSpace.m),
              Text(
                story!,
                style: StageText.note.copyWith(color: SpotlightCard.muted),
              ),
              const SizedBox(height: StageSpace.s),
              Text(
                runnerSteering,
                style: StageText.chip.copyWith(color: _text),
              ),
            ],
            if (nextCrate != null || bonusOpen) ...[
              const SizedBox(height: StageSpace.m),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: StageSpace.s,
                runSpacing: StageSpace.xs,
                children: [
                  if (nextCrate != null)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.inventory_2_outlined,
                          key: ValueKey('stand-next-crate-icon'),
                          size: 18,
                          color: StageTheme.onInkAccent,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            nextCrate!,
                            key: const ValueKey('stand-next-crate'),
                            style: StageText.note.copyWith(color: _text),
                          ),
                        ),
                      ],
                    ),
                  if (bonusOpen) const _BonusMark(),
                ],
              ),
            ] else if (loading)
              MenuWait(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: StageSpace.m),
                  child: waiting(180, 18),
                ),
              ),
            if (nextCrateFraction case final fraction?) ...[
              const SizedBox(height: StageSpace.s),
              RunnerBar(fraction, track: _text.withValues(alpha: .16)),
            ],
          ],
        ),
      ),
    );
  }
}

/// "erster Lauf ×2", on the hero while today's Tagesbonus is open.
class _BonusMark extends StatelessWidget {
  const _BonusMark();
  @override
  Widget build(BuildContext context) => DecoratedBox(
    key: const ValueKey('runner-daily-bonus'),
    decoration: const BoxDecoration(
      color: Color(0xFF4A4433),
      borderRadius: BorderRadius.all(Radius.circular(10)),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: StageSpace.s,
        vertical: 2,
      ),
      child: Text(
        'erster Lauf ×2',
        semanticsLabel: dailyBonusHint,
        style: StageText.small.copyWith(color: const Color(0xFFFFD58A)),
      ),
    ),
  );
}

/// "Sammlung": how much of the collection is there, and a line each for what
/// waits in the wardrobe: crates, gage and the Ensemble-Strecke. What the
/// server does not know is left out.
class RunnerCollectionCard extends StatelessWidget {
  const RunnerCollectionCard({
    super.key,
    this.gage,
    this.crates,
    this.collected,
    this.collectible,
    this.ensemble,
    this.onWardrobe,
    this.onCrates,
  });
  final int? gage, crates;
  final int? collected, collectible;

  /// The line of the Ensemble-Strecke (`EnsembleStrip`).
  final Widget? ensemble;

  /// Into the wardrobe: its collection, and its crates and gage.
  final VoidCallback? onWardrobe, onCrates;

  @override
  Widget build(BuildContext context) {
    final total = collectible ?? 0, have = collected ?? 0;
    final waiting = crates ?? 0;
    return MenuBlock(
      key: const ValueKey('runner-stand'),
      icon: Icons.checkroom,
      title: 'Sammlung',
      value: total > 0
          ? Text(
              '${_number.format(have)} von ${_number.format(total)}',
              style: StageText.chip.copyWith(
                fontSize: 14,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            )
          : null,
      headKey: const ValueKey('stand-collection'),
      onTap: onWardrobe,
      children: [
        if (total > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              StageSpace.l,
              0,
              StageSpace.l,
              StageSpace.s,
            ),
            child: RunnerBar(have / total),
          ),
        if (waiting > 0)
          MenuRow(
            key: const ValueKey('stand-crates'),
            icon: Icons.inventory_2_outlined,
            strong: true,
            title: waiting == 1
                ? '1 Kiste bereit'
                : '${_number.format(waiting)} Kisten bereit',
            value: onCrates == null ? null : 'Öffnen',
            accent: true,
            onTap: onCrates,
          ),
        if (gage != null)
          MenuRow(
            key: const ValueKey('stand-gage'),
            icon: Icons.payments_outlined,
            title: gageText(gage!),
            value: onCrates == null || gage == 0 ? null : 'Ausgeben',
            accent: true,
            onTap: onCrates,
          ),
        ?ensemble,
      ],
    );
  }
}

/// "Letzte Woche: Platz 2 · Silber-Pokal · +50 Gage · 1 Wochenkiste", shown
/// once after a week; older servers name only the place and the Gage.
String weeklyRewardText(
  int rank,
  int gage, {
  WeeklyTrophy? trophy,
  int crates = 0,
}) => [
  'Letzte Woche: Platz $rank',
  ?trophy?.title,
  if (gage > 0) '+${gageText(gage)}',
  if (crates > 0) weeklyCratesText(crates),
].join(' · ');

/// The Pokale of the Wochenprobe beside a name: a small cup in the colour of
/// each kind won with its count ("3×"), the best first. Nothing without any.
class WeeklyTrophyBadges extends StatelessWidget {
  const WeeklyTrophyBadges({super.key, required this.trophies, this.size = 15});
  final WeeklyTrophies trophies;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (trophies.isEmpty) return const SizedBox.shrink();
    final style = Theme.of(
      context,
    ).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w800);
    return Tooltip(
      message: trophies.text,
      excludeFromSemantics: true,
      child: Semantics(
        label: 'Pokale: ${trophies.text}',
        excludeSemantics: true,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, (trophy, n)) in trophies.won.indexed) ...[
              if (i > 0) const SizedBox(width: 4),
              Icon(Icons.emoji_events, size: size, color: trophy.color),
              Text('$n×', style: style),
            ],
          ],
        ),
      ),
    );
  }
}

/// "1 Lauf wartet auf Verbindung. Jetzt senden": results kept in the offline
/// outbox, sent again by a tap.
class RunnerOutboxNote extends StatelessWidget {
  const RunnerOutboxNote({
    super.key,
    required this.waiting,
    this.sending = false,
    required this.onRetry,
  });
  final int waiting;
  final bool sending;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return Material(
      key: const ValueKey('runner-outbox-banner'),
      color: StageTheme.selectedTint(brightness),
      borderRadius: StageRadius.sheetAll,
      child: MenuRow(
        key: const ValueKey('runner-outbox-retry'),
        icon: Icons.cloud_upload_outlined,
        title: waiting == 1
            ? '1 Lauf wartet auf Verbindung.'
            : '$waiting Läufe warten auf Verbindung.',
        value: sending ? 'Sende …' : 'Jetzt senden',
        valueColor: StageTheme.onSelectedTint(brightness),
        leads: false,
        onTap: sending ? null : onRetry,
      ),
    );
  }
}

/// "2 Versuche offen", "Alle Versuche genutzt".
String weeklyOpenText(int used, int max) => switch (max - used) {
  <= 0 => 'Alle Versuche genutzt',
  1 => '1 Versuch offen',
  final n => '$n Versuche offen',
};

/// "noch 4 Tage 23 Std." until the next course.
String weeklyLeftText(DateTime endsAt, DateTime now) {
  final left = endsAt.difference(now);
  if (left <= Duration.zero) return 'die neue Strecke ist da';
  final days = left.inDays, hours = left.inHours % 24;
  if (days > 0) {
    return 'noch $days ${days == 1 ? 'Tag' : 'Tage'}'
        '${hours > 0 ? ' $hours Std.' : ''}';
  }
  if (hours > 0) return 'noch $hours Std.';
  return 'noch ${left.inMinutes < 1 ? 1 : left.inMinutes} Min.';
}

/// The way into the Wochenprobe on the menu, in one line: the attempts left,
/// how long its course stays and the own place.
class RunnerWeeklyCard extends StatelessWidget {
  const RunnerWeeklyCard({
    super.key,
    required this.onOpen,
    this.week,
    this.endsAt,
    this.used = 0,
    this.max = 3,
    this.rank,
    this.reward = false,
    required this.now,
  });
  final VoidCallback onOpen;

  /// Null until the week is known.
  final String? week;
  final DateTime? endsAt;
  final int used, max;
  final int? rank;

  /// Whether last week's reward waits to be seen.
  final bool reward;
  final DateTime Function() now;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ends = endsAt;
    return MenuBlock(
      icon: Icons.event_repeat,
      title: 'Wochenprobe',
      note: week == null || ends == null
          ? const Text('Eine Strecke für alle, jede Woche neu')
          : RunnerClockText(
              (now) =>
                  '${weeklyOpenText(used, max)} · ${weeklyLeftText(ends, now)}',
              now: now,
            ),
      value: rank == null
          ? null
          : Text(
              'Platz $rank',
              style: StageText.chip.copyWith(
                fontSize: 14,
                color: scheme.primary,
              ),
            ),
      headKey: const ValueKey('runner-weekly'),
      onTap: onOpen,
      children: [
        if (reward)
          MenuRow(
            key: const ValueKey('runner-weekly-reward'),
            icon: Icons.redeem,
            strong: true,
            title: 'Deine Belohnung von letzter Woche wartet',
            onTap: onOpen,
          ),
      ],
    );
  }
}

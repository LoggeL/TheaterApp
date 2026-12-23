import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../app/theme/stage_tokens.dart';
import '../../../shared/widgets.dart' show SpotlightCard, SpotlightTone;
import '../data/leaderboard_api.dart';
import '../data/runner_menu_preferences.dart';
import '../data/wardrobe_api.dart' show GalaTrophy;
import '../data/weekly_api.dart' show WeeklyTrophies, WeeklyTrophy;
import '../domain/berlin_time.dart';
import 'gala.dart';
import 'runner/menu_parts.dart';
import 'runner/runner_result.dart';
import 'runner/runner_rules.dart';
import 'wardrobe/wardrobe_texts.dart';

export '../domain/berlin_time.dart';
export 'runner/menu_parts.dart';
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
                    Text(
                      nextCrate!,
                      key: const ValueKey('stand-next-crate'),
                      style: StageText.note.copyWith(color: _text),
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
  if (gage > 0) '+${_number.format(gage)} Gage',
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

/// The rankings: the best run of this month ("Monat", the main view where
/// the server has it), the best points of all time ("Allzeit") and, where
/// the server has it, who owns the most complete collection. A switch picks
/// one; the own row stands out and stays visible below the list when it is
/// not among the first.
class RunnerRankingCard extends StatefulWidget {
  const RunnerRankingCard({
    super.key,
    required this.view,
    required this.onView,
    this.monthShown = false,
    this.monthly,
    this.now,
    this.board,
    this.boardNote,
    this.boardLoading = false,
    this.boardError,
    this.onRetryBoard,
    this.me,
    this.collectionShown = false,
    this.collection,
    this.collectionLoading = false,
    this.collectionError,
    this.onRetryCollection,
    this.maskOf,
  });
  final RunnerBoardView view;
  final ValueChanged<RunnerBoardView> onView;

  /// Whether the Monatsrangliste is offered (announced and not failed);
  /// [monthly] is null while it loads.
  final bool monthShown;
  final Leaderboard? monthly;

  /// The time the month's days are counted from; now by default.
  final DateTime? now;

  /// The best points of all time; [boardNote] instead where there is no list at all
  /// (the demo, older servers).
  final Leaderboard? board;
  final String? boardNote;
  final bool boardLoading;
  final String? boardError;
  final VoidCallback? onRetryBoard;

  /// The member's person, to find the own row of the points.
  final int? me;

  /// Whether the collection ranking is offered (and not refused with 404).
  final bool collectionShown;
  final CollectionBoard? collection;
  final bool collectionLoading;
  final String? collectionError;
  final VoidCallback? onRetryCollection;

  /// The mask of the last Monatsgala beside a name; a coloured icon without.
  final Widget Function(GalaTrophy trophy)? maskOf;

  /// Rows before "Alle anzeigen".
  static const shortList = 10;

  @override
  State<RunnerRankingCard> createState() => _RunnerRankingCardState();
}

class _RunnerRankingCardState extends State<RunnerRankingCard> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final view = switch (widget.view) {
      RunnerBoardView.month when widget.monthShown => RunnerBoardView.month,
      RunnerBoardView.collection when widget.collectionShown =>
        RunnerBoardView.collection,
      RunnerBoardView.collection when widget.monthShown =>
        RunnerBoardView.month,
      _ => RunnerBoardView.score,
    };
    final three = widget.monthShown && widget.collectionShown;
    return Card(
      key: const ValueKey('runner-ranking'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.emoji_events_outlined,
                  color: StageTheme.orange,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('Rangliste', style: theme.textTheme.titleMedium),
                ),
              ],
            ),
            if (widget.monthShown || widget.collectionShown) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<RunnerBoardView>(
                  key: const ValueKey('ranking-switch'),
                  showSelectedIcon: false,
                  // Three labels need the room of their icons on a phone.
                  segments: [
                    if (widget.monthShown)
                      ButtonSegment(
                        value: RunnerBoardView.month,
                        icon: three
                            ? null
                            : const Icon(
                                Icons.calendar_month_outlined,
                                size: 18,
                              ),
                        label: const Text('Monat'),
                      ),
                    ButtonSegment(
                      value: RunnerBoardView.score,
                      icon: three
                          ? null
                          : const Icon(Icons.bolt_outlined, size: 18),
                      label: Text(widget.monthShown ? 'Allzeit' : 'Punkte'),
                    ),
                    if (widget.collectionShown)
                      ButtonSegment(
                        value: RunnerBoardView.collection,
                        icon: three
                            ? null
                            : const Icon(Icons.style_outlined, size: 18),
                        label: const Text('Sammlung'),
                      ),
                  ],
                  selected: {view},
                  onSelectionChanged: (s) {
                    setState(() => _all = false);
                    widget.onView(s.first);
                  },
                ),
              ),
            ],
            const SizedBox(height: 10),
            ...switch (view) {
              RunnerBoardView.month => _month(context),
              RunnerBoardView.score => _score(context),
              RunnerBoardView.collection => _collection(context),
            },
          ],
        ),
      ),
    );
  }

  Widget _retry(String text, VoidCallback? onRetry) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(text),
      if (onRetry != null)
        TextButton(onPressed: onRetry, child: const Text('Erneut laden')),
    ],
  );

  static const _loading = MenuPlaceholder(rows: 3);

  /// The first rows, "Alle anzeigen" for the rest, and the own row apart
  /// when it is not among those shown.
  List<Widget> _rows<T>(
    List<T> entries,
    bool Function(T) own,
    Widget Function(T) row,
  ) {
    final limit = _all || entries.length <= RunnerRankingCard.shortList
        ? entries.length
        : RunnerRankingCard.shortList;
    var mineIndex = -1;
    for (var i = 0; i < entries.length; i++) {
      if (own(entries[i])) {
        mineIndex = i;
        break;
      }
    }
    final mine = mineIndex >= 0 ? entries[mineIndex] : null;
    final mineInShown = mineIndex >= 0 && mineIndex < limit;
    // Only when more than the own row lies beyond the first ones.
    var more = false;
    for (var i = limit; i < entries.length; i++) {
      if (!own(entries[i])) {
        more = true;
        break;
      }
    }
    return [
      for (var i = 0; i < limit; i++) row(entries[i]),
      if (mine != null && !mineInShown) ...[
        const Divider(height: 12),
        row(mine),
      ],
      if (more || _all && entries.length > RunnerRankingCard.shortList)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            key: const ValueKey('ranking-all'),
            onPressed: () => setState(() => _all = !_all),
            child: Text(
              _all ? 'Weniger anzeigen' : 'Alle ${entries.length} anzeigen',
            ),
          ),
        ),
    ];
  }

  /// This month's best runs under "Oktober 2026 · noch 3 Tage". A failed
  /// load never shows here: the screen then offers the all-time list alone.
  List<Widget> _month(BuildContext context) {
    final theme = Theme.of(context);
    final board = widget.monthly;
    if (board == null) return [_loading];
    final headline = monthHeadline(
      board.month,
      board.endsAt,
      widget.now ?? DateTime.now(),
    );
    return [
      if (headline != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
            headline,
            key: const ValueKey('ranking-month'),
            style: theme.textTheme.labelLarge,
          ),
        ),
      ..._points(
        context,
        board,
        empty:
            'Diesen Monat hat noch niemand Punkte. Lauf als Erste oder '
            'Erster!',
        absent: 'Du stehst diesen Monat noch nicht auf der Liste.',
      ),
    ];
  }

  List<Widget> _score(BuildContext context) {
    final board = widget.board;
    if (widget.boardNote case final note?) return [Text(note)];
    if (board == null) {
      return [
        if (widget.boardLoading)
          _loading
        else
          _retry(
            widget.boardError ?? 'Die Bestenliste konnte nicht geladen werden.',
            widget.onRetryBoard,
          ),
      ];
    }
    return _points(
      context,
      board,
      empty: 'Noch keine Punkte. Lauf als Erste oder Erster!',
      absent: 'Du stehst noch nicht auf der Liste.',
    );
  }

  /// The rows of a points list: the best, and the own row apart when it is
  /// not among them.
  List<Widget> _points(
    BuildContext context,
    Leaderboard board, {
    required String empty,
    required String absent,
  }) {
    final theme = Theme.of(context);
    if (board.top.isEmpty) return [Text(empty)];
    final own = board.own;
    final entries = [
      ...board.top,
      if (own != null && !board.top.any((e) => e.personId == own.personId)) own,
    ];
    bool mine(LeaderboardEntry e) => e.personId == (own?.personId ?? widget.me);
    return [
      ..._rows<LeaderboardEntry>(
        entries,
        mine,
        (e) => RunnerRankRow(
          rank: e.rank,
          name: e.name,
          own: mine(e),
          trailing: _number.format(e.score),
          mask: switch (e.trophy) {
            final t? => widget.maskOf?.call(t) ?? GalaMask(trophy: t, size: 20),
            null => null,
          },
        ),
      ),
      if (own == null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(absent, style: theme.textTheme.bodySmall),
        ),
    ];
  }

  List<Widget> _collection(BuildContext context) {
    final theme = Theme.of(context);
    final board = widget.collection;
    if (board == null) {
      return [
        if (widget.collectionLoading || widget.collectionError == null)
          _loading
        else
          _retry(widget.collectionError!, widget.onRetryCollection),
      ];
    }
    if (board.entries.isEmpty) {
      return [const Text('Noch hat niemand etwas gesammelt.')];
    }
    final total = board.total;
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(
          total > 0
              ? 'Wer hat die kompletteste Sammlung? $total Stücke gibt es.'
              : 'Wer hat die kompletteste Sammlung?',
          style: theme.textTheme.bodySmall,
        ),
      ),
      ..._rows<CollectionEntry>(
        board.entries,
        (e) => e.me,
        (e) => RunnerRankRow(
          rank: e.rank,
          name: e.name,
          own: e.me,
          trailing: total > 0 ? '${e.owned}/$total' : '${e.owned}',
          shiny: e.shiny,
          fraction: total > 0
              ? (e.owned / total).clamp(0, 1).toDouble()
              : (e.percent / 100).clamp(0, 1).toDouble(),
        ),
      ),
      if (board.own == null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'Du stehst noch nicht auf der Liste.',
            style: theme.textTheme.bodySmall,
          ),
        ),
    ];
  }
}

/// One place of a ranking; the own one tinted and bold.
class RunnerRankRow extends StatelessWidget {
  const RunnerRankRow({
    super.key,
    required this.rank,
    required this.name,
    required this.own,
    required this.trailing,
    this.shiny = 0,
    this.fraction,
    this.mask,
  });
  final int rank, shiny;
  final String name, trailing;
  final bool own;
  final double? fraction;

  /// The mask of the last Monatsgala, beside the name.
  final Widget? mask;

  static const _medals = {
    1: Color(0xFFE4AE39),
    2: Color(0xFFA9B1B8),
    3: Color(0xFFB07A45),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = own
        ? theme.textTheme.bodyLarge?.copyWith(
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.primary,
          )
        : theme.textTheme.bodyLarge;
    final medal = _medals[rank];
    return Container(
      key: own ? const ValueKey('ranking-own') : null,
      margin: const EdgeInsets.symmetric(vertical: 1),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: own
          ? BoxDecoration(
              color: StageTheme.orange.withValues(alpha: StageTheme.tintAlpha),
              borderRadius: BorderRadius.circular(12),
            )
          : null,
      child: Row(
        children: [
          SizedBox(
            width: 34,
            child: medal == null
                ? Text('$rank.', style: style)
                : Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: CircleAvatar(
                      radius: 12,
                      backgroundColor: medal,
                      child: Text(
                        '$rank',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The mark beside the name may take at most 60 % of the row
                // and shrinks to fit there (several Pokale at a large font
                // on a small phone), so the name always keeps some room.
                if (mask == null)
                  Text(
                    name,
                    style: style,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  )
                else
                  LayoutBuilder(
                    builder: (context, constraints) => Row(
                      children: [
                        Flexible(
                          child: Text(
                            name,
                            style: style,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: constraints.hasBoundedWidth
                                ? constraints.maxWidth * 0.6
                                : double.infinity,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: AlignmentDirectional.centerStart,
                            child: mask,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (fraction != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 3, right: 12),
                    child: LinearProgressIndicator(
                      value: fraction,
                      minHeight: 4,
                      borderRadius: BorderRadius.circular(3),
                      color: own ? StageTheme.orange : null,
                    ),
                  ),
              ],
            ),
          ),
          if (shiny > 0) ...[
            Tooltip(
              message: shiny == 1 ? '1 glänzend' : '$shiny glänzend',
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.auto_awesome,
                    size: 14,
                    color: Color(0xFFE4AE39),
                  ),
                  Text('$shiny', style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            const SizedBox(width: 10),
          ],
          Text(trailing, style: style),
        ],
      ),
    );
  }
}

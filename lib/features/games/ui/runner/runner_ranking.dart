import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../../../../core/app_controller.dart';
import '../../../../shared/feedback.dart' show userMessage;
import '../../../../shared/layout/content_width.dart';
import '../../../../shared/navigation.dart' show openPage;
import '../../../../shared/widgets/one_line_segmented_button.dart';
import '../../data/leaderboard_api.dart';
import '../../data/runner_menu_preferences.dart';
import '../../data/wardrobe_api.dart' show GalaTrophy;
import '../../domain/berlin_time.dart';
import '../gala.dart' show GalaMask;
import 'menu_parts.dart';

final _number = NumberFormat.decimalPattern('de');

/// The mask of the last Monatsgala beside a name.
typedef RunnerMaskBuilder = Widget Function(GalaTrophy trophy);

/// The ranking shown for the chosen [view], where not every one is offered.
RunnerBoardView shownRanking(
  RunnerBoardView view, {
  required bool month,
  required bool collection,
}) => switch (view) {
  RunnerBoardView.month when month => view,
  RunnerBoardView.collection when collection => view,
  RunnerBoardView.collection when month => RunnerBoardView.month,
  _ => RunnerBoardView.score,
};

/// The few rows of a ranking for the menu: the first place and the own one
/// with its neighbours, or the first three.
List<T> rankingExcerpt<T>(List<T> entries, bool Function(T) own) {
  final mine = entries.indexWhere(own);
  final picked = mine < 2 ? {0, 1, 2} : {0, mine - 1, mine, mine + 1};
  return [
    for (final i in picked)
      if (i < entries.length) entries[i],
  ];
}

/// The rows of a points list: the best, and the own row after them when it is
/// not among them.
List<LeaderboardEntry> _pointsRows(Leaderboard board) => [
  ...board.top,
  if (board.own case final own?
      when !board.top.any((e) => e.personId == own.personId))
    own,
];

RunnerRankRow _pointsRow(
  LeaderboardEntry e, {
  required bool own,
  RunnerMaskBuilder? maskOf,
}) => RunnerRankRow(
  rank: e.rank,
  name: e.name,
  own: own,
  trailing: _number.format(e.score),
  mask: switch (e.trophy) {
    final t? => maskOf?.call(t) ?? GalaMask(trophy: t, size: 20),
    null => null,
  },
);

RunnerRankRow _collectionRow(CollectionEntry e, int total) => RunnerRankRow(
  rank: e.rank,
  name: e.name,
  own: e.me,
  trailing: total > 0 ? '${e.owned}/$total' : '${e.owned}',
  shiny: e.shiny,
  fraction: total > 0
      ? (e.owned / total).clamp(0, 1).toDouble()
      : (e.percent / 100).clamp(0, 1).toDouble(),
);

/// "Oktober" of `2026-10`.
String? _monthName(String? month) {
  final over = DateTime.utc(1970);
  return monthHeadline(month, over, over)?.split(' ').first;
}

const _emptyMonth =
    'Diesen Monat hat noch niemand Punkte. Lauf als Erste oder Erster!';
const _emptyScore = 'Noch keine Punkte. Lauf als Erste oder Erster!';
const _emptyCollection = 'Noch hat niemand etwas gesammelt.';
const _absentMonth = 'Du stehst diesen Monat noch nicht auf der Liste.';
const _absent = 'Du stehst noch nicht auf der Liste.';
const _failed = 'Die Bestenliste konnte nicht geladen werden.';

/// The ranking in the menu, in a few rows: the first place and the own one
/// with its neighbours, of the [view] chosen last. The whole list with the
/// other rankings is a tap away ([onAll]).
class RunnerRankingCard extends StatelessWidget {
  const RunnerRankingCard({
    super.key,
    required this.view,
    this.onAll,
    this.monthShown = false,
    this.monthly,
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
  final VoidCallback? onAll;

  /// Whether the Monatsrangliste is offered (announced and not failed);
  /// [monthly] is null while it loads.
  final bool monthShown;
  final Leaderboard? monthly;

  /// The best points of all time; [boardNote] instead where there is no list
  /// at all (the demo, older servers).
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
  final RunnerMaskBuilder? maskOf;

  @override
  Widget build(BuildContext context) {
    final shown = shownRanking(
      view,
      month: monthShown,
      collection: collectionShown,
    );
    final (name, rows) = switch (shown) {
      RunnerBoardView.month => (
        _monthName(monthly?.month) ?? 'Monat',
        _points(context, monthly, empty: _emptyMonth, absent: _absentMonth),
      ),
      RunnerBoardView.score => (
        monthShown ? 'Allzeit' : 'Punkte',
        boardNote != null
            ? [_Note(boardNote!)]
            : board == null && !boardLoading
            ? [_Note(boardError ?? _failed), _retry(onRetryBoard)]
            : _points(context, board, empty: _emptyScore, absent: _absent),
      ),
      RunnerBoardView.collection => ('Sammlung', _collection()),
    };
    final all = boardNote == null || monthShown || collectionShown
        ? onAll
        : null;
    return KeyedSubtree(
      key: const ValueKey('runner-ranking'),
      child: MenuBlock(
        icon: Icons.emoji_events_outlined,
        title: 'Rangliste',
        value: all == null
            ? null
            : Text(
                '$name · alle',
                style: StageText.button.copyWith(
                  color: StageTheme.accentText(
                    StageTheme.orange,
                    Theme.of(context).brightness,
                  ),
                ),
              ),
        headKey: const ValueKey('ranking-all'),
        onTap: all,
        children: rows,
      ),
    );
  }

  List<Widget> _points(
    BuildContext context,
    Leaderboard? board, {
    required String empty,
    required String absent,
  }) {
    if (board == null) return const [MenuPlaceholder(rows: 3)];
    if (board.top.isEmpty) return [_Note(empty)];
    bool own(LeaderboardEntry e) => e.personId == (board.own?.personId ?? me);
    return [
      for (final e in rankingExcerpt(_pointsRows(board), own))
        _pointsRow(e, own: own(e), maskOf: maskOf),
      if (board.own == null) _Note(absent),
    ];
  }

  List<Widget> _collection() {
    final board = collection;
    if (board == null) {
      return collectionLoading || collectionError == null
          ? const [MenuPlaceholder(rows: 3)]
          : [_Note(collectionError!), _retry(onRetryCollection)];
    }
    if (board.entries.isEmpty) return const [_Note(_emptyCollection)];
    return [
      for (final e in rankingExcerpt(board.entries, (e) => e.me))
        _collectionRow(e, board.total),
      if (board.own == null) const _Note(_absent),
    ];
  }

  Widget _retry(VoidCallback? onRetry) => onRetry == null
      ? const SizedBox.shrink()
      : MenuRow(
          icon: Icons.refresh,
          title: 'Erneut laden',
          leads: false,
          onTap: onRetry,
        );
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: StageSpace.l,
      vertical: StageSpace.s,
    ),
    child: Text(
      text,
      style: StageText.note.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

/// Opens the whole rankings; what the menu knows already shows at once.
Future<void> openRunnerRanking(
  BuildContext context,
  AppController controller, {
  required RunnerMenuPreferences preferences,
  bool monthShown = false,
  Leaderboard? monthly,
  Leaderboard? board,
  bool collectionShown = false,
  CollectionBoard? collection,
  RunnerMaskBuilder? maskOf,
}) => openPage<void>(
  context,
  RunnerRankingScreen(
    controller: controller,
    preferences: preferences,
    monthShown: monthShown,
    monthly: monthly,
    board: board,
    collectionShown: collectionShown,
    collection: collection,
    maskOf: maskOf,
  ),
);

/// The rankings in full: the best run of this month, the best points of all
/// time and who owns the most complete collection. A switch picks one, which
/// the menu then shows too. Only the rows in view are built.
class RunnerRankingScreen extends StatefulWidget {
  const RunnerRankingScreen({
    super.key,
    required this.controller,
    required this.preferences,
    this.monthShown = false,
    this.monthly,
    this.board,
    this.collectionShown = false,
    this.collection,
    this.maskOf,
    this.now,
  });
  final AppController controller;
  final RunnerMenuPreferences preferences;

  /// Which rankings are offered besides the points of all time.
  final bool monthShown, collectionShown;

  /// The lists as the menu has them; a missing one is loaded here.
  final Leaderboard? monthly, board;
  final CollectionBoard? collection;
  final RunnerMaskBuilder? maskOf;

  /// The time the month's days are counted from; now by default.
  final DateTime? now;

  @override
  State<RunnerRankingScreen> createState() => _RunnerRankingScreenState();
}

class _RunnerRankingScreenState extends State<RunnerRankingScreen> {
  late Leaderboard? _monthly = widget.monthly, _board = widget.board;
  late CollectionBoard? _collection = widget.collection;

  /// What went wrong, by ranking; a missing one without an entry is loading.
  final _errors = <RunnerBoardView, String>{};
  final _loading = <RunnerBoardView>{};

  RunnerBoardView get _view => shownRanking(
    widget.preferences.board,
    month: widget.monthShown,
    collection: widget.collectionShown,
  );

  @override
  void initState() {
    super.initState();
    widget.preferences.addListener(_chosen);
    _loadMissing();
  }

  @override
  void dispose() {
    widget.preferences.removeListener(_chosen);
    super.dispose();
  }

  void _chosen() {
    if (!mounted) return;
    setState(() {});
    _loadMissing();
  }

  bool _missing(RunnerBoardView view) => switch (view) {
    RunnerBoardView.month => _monthly == null,
    RunnerBoardView.score => _board == null,
    RunnerBoardView.collection => _collection == null,
  };

  /// Loads the shown ranking unless it is there, on its way or failed.
  Future<void> _loadMissing({bool again = false}) async {
    final view = _view;
    if (!_missing(view) || _loading.contains(view)) return;
    if (_errors.containsKey(view)) {
      if (!again) return;
      setState(() => _errors.remove(view));
    }
    _loading.add(view);
    try {
      switch (view) {
        case RunnerBoardView.month:
          _monthly = await loadMonthlyLeaderboard(widget.controller);
        case RunnerBoardView.score:
          _board = await loadLeaderboard(widget.controller);
        case RunnerBoardView.collection:
          _collection =
              await loadCollectionBoard(widget.controller) ??
              const CollectionBoard(total: 0);
      }
    } catch (e) {
      _errors[view] = userMessage(e);
    } finally {
      _loading.remove(view);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final view = _view;
    final pad = pagePadding(context, maxWidth: 640, top: StageSpace.s);
    final safe = MediaQuery.paddingOf(context);
    final (:heading, :count, :row, :note) = _list(view);
    return Scaffold(
      appBar: AppBar(title: const Text('Rangliste')),
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: pad.copyWith(bottom: pad.bottom + safe.bottom),
            sliver: SliverMainAxisGroup(
              slivers: [
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.monthShown || widget.collectionShown)
                        OneLineSegmentedButton<RunnerBoardView>(
                          key: const ValueKey('ranking-switch'),
                          showSelectedIcon: false,
                          segments: [
                            if (widget.monthShown)
                              const ButtonSegment(
                                value: RunnerBoardView.month,
                                label: Text('Monat'),
                              ),
                            ButtonSegment(
                              value: RunnerBoardView.score,
                              label: Text(
                                widget.monthShown ? 'Allzeit' : 'Punkte',
                              ),
                            ),
                            if (widget.collectionShown)
                              const ButtonSegment(
                                value: RunnerBoardView.collection,
                                label: Text('Sammlung'),
                              ),
                          ],
                          selected: {view},
                          onSelectionChanged: (s) =>
                              widget.preferences.setBoard(s.first),
                        ),
                      if (heading != null)
                        Padding(
                          padding: const EdgeInsets.only(top: StageSpace.l),
                          child: Text(
                            heading,
                            key: view == RunnerBoardView.month
                                ? const ValueKey('ranking-month')
                                : null,
                            style: StageText.button.copyWith(
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                        ),
                      const SizedBox(height: StageSpace.m),
                    ],
                  ),
                ),
                DecoratedSliver(
                  decoration: BoxDecoration(
                    color: theme.cardTheme.color ?? theme.colorScheme.surface,
                    borderRadius: StageRadius.sheetAll,
                  ),
                  sliver: SliverPadding(
                    padding: const EdgeInsets.symmetric(vertical: StageSpace.s),
                    sliver: _missing(view) && !_errors.containsKey(view)
                        ? const SliverToBoxAdapter(
                            child: MenuPlaceholder(rows: 8),
                          )
                        : SliverList.builder(
                            itemCount: count + (note == null ? 0 : 1),
                            itemBuilder: (context, i) =>
                                i < count ? row(i) : _Note(note!),
                          ),
                  ),
                ),
                if (_errors.containsKey(view))
                  SliverToBoxAdapter(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        onPressed: () => _loadMissing(again: true),
                        child: const Text('Erneut laden'),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  ({String? heading, int count, Widget Function(int) row, String? note}) _list(
    RunnerBoardView view,
  ) {
    if (_errors[view] case final error?) {
      return (
        heading: null,
        count: 0,
        row: (_) => const SizedBox.shrink(),
        note: error,
      );
    }
    if (view == RunnerBoardView.collection) {
      final board = _collection;
      final entries = board?.entries ?? const <CollectionEntry>[];
      final total = board?.total ?? 0;
      return (
        heading: total > 0
            ? 'Wer hat die kompletteste Sammlung? $total Stücke gibt es.'
            : 'Wer hat die kompletteste Sammlung?',
        count: entries.length,
        row: (i) => _collectionRow(entries[i], total),
        note: entries.isEmpty
            ? _emptyCollection
            : board?.own == null
            ? _absent
            : null,
      );
    }
    final month = view == RunnerBoardView.month;
    final board = month ? _monthly : _board;
    final entries = board == null
        ? const <LeaderboardEntry>[]
        : _pointsRows(board);
    final me = board?.own?.personId ?? widget.controller.user?.personId;
    return (
      heading: month && board != null
          ? monthHeadline(
              board.month,
              board.endsAt,
              widget.now ?? widget.controller.now,
            )
          : null,
      count: entries.length,
      row: (i) => _pointsRow(
        entries[i],
        own: entries[i].personId == me,
        maskOf: widget.maskOf,
      ),
      note: board?.top.isEmpty ?? true
          ? (month ? _emptyMonth : _emptyScore)
          : board?.own == null
          ? (month ? _absentMonth : _absent)
          : null,
    );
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
    3: Color(0xFFB98A58),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final color = own
        ? StageTheme.onSelectedTint(brightness)
        : theme.colorScheme.onSurface;
    final style = (own ? StageText.rowStrong : StageText.row).copyWith(
      color: color,
    );
    final medal = _medals[rank];
    final who = Text(
      name,
      style: style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final value = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (shiny > 0) ...[
          Semantics(
            label: shiny == 1 ? '1 glänzend' : '$shiny glänzend',
            excludeSemantics: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.auto_awesome,
                  size: 14,
                  color: StageTheme.accentText(StageTheme.amber, brightness),
                ),
                const SizedBox(width: 2),
                Text('$shiny', style: StageText.note.copyWith(color: color)),
              ],
            ),
          ),
          const SizedBox(width: StageSpace.s),
        ],
        Text(trailing, style: style),
      ],
    );
    // Large text leaves no room for a name beside its value.
    final large = StageText.isLarge(context);
    Widget row = Row(
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: MenuBlock.textEdge - StageSpace.l,
          ),
          child: medal == null
              ? Padding(
                  padding: const EdgeInsets.only(right: StageSpace.xs),
                  child: Text('$rank.', style: style),
                )
              : Align(
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: 1,
                  child: CircleAvatar(
                    radius: 12,
                    backgroundColor: medal,
                    child: Text(
                      '$rank',
                      textScaler: TextScaler.noScaling,
                      style: StageText.chip.copyWith(color: StageTheme.ink),
                    ),
                  ),
                ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // The mark beside the name may take at most 60 % of the row
              // and shrinks to fit there (several Pokale at a large font
              // on a small phone), so the name always keeps some room.
              if (mask == null)
                who
              else
                LayoutBuilder(
                  builder: (context, constraints) => Row(
                    children: [
                      Flexible(child: who),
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
              if (large) value,
              if (fraction != null)
                Padding(
                  padding: const EdgeInsets.only(top: 3, right: StageSpace.xs),
                  child: RunnerBar(fraction!, height: 4),
                ),
            ],
          ),
        ),
        if (!large) ...[const SizedBox(width: StageSpace.s), value],
      ],
    );
    row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 36),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: StageSpace.s),
        child: row,
      ),
    );
    return Padding(
      key: own ? const ValueKey('ranking-own') : null,
      padding: const EdgeInsets.symmetric(horizontal: StageSpace.s),
      child: own
          ? DecoratedBox(
              decoration: BoxDecoration(
                color: StageTheme.selectedTint(brightness),
                borderRadius: StageRadius.controlAll,
              ),
              child: row,
            )
          : row,
    );
  }
}

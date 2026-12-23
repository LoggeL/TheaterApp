import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:intl/intl.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../data/api_client.dart' show ApiException;
import '../../../shared/feedback.dart';
import '../../../shared/layout/content_width.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../data/runner_menu_preferences.dart';
import '../data/wardrobe_api.dart' show weeklyRewardsAvailable;
import '../data/weekly_api.dart';
import '../domain/runner_ghost.dart';
import 'runner_menu.dart';
import 'stage_runner_sound.dart';
import 'wardrobe_screen.dart' show openWardrobe;

final _number = NumberFormat.decimalPattern('de');

/// What the Wochenprobe hands to the game: a ranked attempt that the
/// server has already started (and counted), or a training run.
class WeeklyPlay {
  const WeeklyPlay({required this.challenge, this.start});
  final WeeklyChallenge challenge;

  /// The ranked attempt; null for training.
  final WeeklyStart? start;

  bool get ranked => start != null;
  int get seed => start?.seed ?? challenge.seed;

  /// Which of the week's attempts a ranked run is (1–3); 0 for training.
  int get attempt => switch (start?.attempt) {
    null => 0,
    final n when n > 0 => n,
    _ => challenge.used + 1,
  };
}

/// "Geister: Aus / Wenige / Alle" for every run of the Wochenprobe, ranked
/// or training, kept on this device ([RunnerMenuPreferences.ghostMode]).
class GhostModeChoice extends StatelessWidget {
  const GhostModeChoice({super.key, required this.preferences});
  final RunnerMenuPreferences preferences;

  static String note(GhostMode mode) => switch (mode) {
    GhostMode.off => 'Keine Geister: Du läufst die Strecke allein.',
    GhostMode.few => 'Platz 1, dein bester Lauf und wer direkt vor dir liegt.',
    GhostMode.all => 'Die besten Läufe aller, die diese Woche gewertet haben.',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: preferences,
      builder: (context, _) {
        final mode = preferences.ghostMode;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Side by side where they fit, else the choice below its name
            // (a small phone at a large font). Not a Wrap: in the game's
            // settings dialog its intrinsic height asks the segmented
            // button for a dry layout, which that cannot give (it reads its
            // own constraints before layout and throws).
            OverflowBar(
              spacing: 16,
              overflowSpacing: 6,
              alignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Geister', style: theme.textTheme.titleSmall),
                SegmentedButton<GhostMode>(
                  showSelectedIcon: false,
                  segments: [
                    for (final m in GhostMode.values)
                      ButtonSegment(
                        value: m,
                        // Smaller rather than broken inside the word.
                        label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            m.label,
                            key: ValueKey('ghosts-${m.name}'),
                          ),
                        ),
                      ),
                  ],
                  selected: {mode},
                  onSelectionChanged: (chosen) =>
                      preferences.setGhostMode(chosen.first),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(note(mode), style: theme.textTheme.bodySmall),
          ],
        );
      },
    );
  }
}

/// Without a connection the ranked start cannot be counted, so it does not
/// start at all; training runs without one.
const weeklyOfflineText =
    'Ohne Verbindung zum Server startet kein Wertungslauf, denn der Versuch '
    'wird beim Start gezählt. Training geht auch so.';

/// A ranked start without an answer: it may have reached the server, and
/// then the attempt counts.
const weeklyNoAnswerText =
    'Keine Antwort vom Server, der Wertungslauf ist nicht gestartet. Kam der '
    'Start dort noch an, ist der Versuch trotzdem gezählt – die Versuche oben '
    'zeigen es, sobald die Verbindung wieder steht.';

/// What a closed week brings (`runnerWeeklyRewards`), under the rules.
const weeklyRewardsNote =
    'Nach der Woche gibt es für jede Teilnahme mit Wertungslauf eine '
    'Wochenkiste, für die Plätze 1 bis 3 dazu einen Pokal und Gage.';

/// Opens the Wochenprobe; gives what to play, or null.
Future<WeeklyPlay?> openRunnerWeekly(
  BuildContext context,
  AppController controller, {
  WeeklyChallenge? initial,
  RunnerMenuPreferences? preferences,
  RunnerSound? sound,
  ValueChanged<WeeklyChallenge>? onLoaded,
}) => openPage<WeeklyPlay>(
  context,
  RunnerWeeklyScreen(
    controller: controller,
    initial: initial,
    preferences: preferences,
    sound: sound,
    onLoaded: onLoaded,
  ),
);

/// The Wochenprobe: this week's course with its countdown, the ranked
/// attempts and training, the week's ranking with everyone's Pokale, the own
/// Pokale and, once, last week's reward.
class RunnerWeeklyScreen extends StatefulWidget {
  const RunnerWeeklyScreen({
    super.key,
    required this.controller,
    this.initial,
    this.preferences,
    this.sound,
    this.cache,
    this.onLoaded,
  });
  final AppController controller;

  /// What the menu knew already; shown until the fresh one arrives.
  final WeeklyChallenge? initial;
  final RunnerMenuPreferences? preferences;
  final RunnerSound? sound;

  /// Where the course is kept for training offline; on this device by
  /// default.
  @visibleForTesting
  final WeeklyCourseCache? cache;

  /// Told about every freshly loaded week.
  final ValueChanged<WeeklyChallenge>? onLoaded;

  /// Rows shown before "Alle anzeigen".
  static const shortList = 10;

  @override
  State<RunnerWeeklyScreen> createState() => _RunnerWeeklyScreenState();
}

class _RunnerWeeklyScreenState extends State<RunnerWeeklyScreen> {
  late final RunnerMenuPreferences _menu =
      widget.preferences ?? RunnerMenuPreferences();
  late final WeeklyCourseCache _cache = widget.cache ?? WeeklyCourseCache();
  WeeklyChallenge? _week;
  String? _error, _startError;
  bool _loading = false, _starting = false;
  bool _allRanking = false, _rules = false;
  final _scroll = ScrollController();
  final _ownRankKey = GlobalKey(), _firstRankKey = GlobalKey();
  final _seenWeeks = <String>{};

  /// Last week's reward, kept for this visit once the server shows it.
  WeeklyLastWeek? _reward;
  bool _rewardClosed = false;
  Timer? _clock;
  ValueListenable<TickerModeData>? _ticking;

  AppController get controller => widget.controller;
  DateTime get _now => controller.now;

  /// Whether the server gives the Wochenkiste and the Pokale.
  bool get _rewards => weeklyRewardsAvailable(controller);

  @override
  void initState() {
    super.initState();
    _week = widget.initial;
    _menu.addListener(_changed);
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ticking = TickerMode.getValuesNotifier(context);
    if (!identical(ticking, _ticking)) {
      _ticking?.removeListener(_syncClock);
      _ticking = ticking..addListener(_syncClock);
    }
    _syncClock();
  }

  void _syncClock() {
    final enabled = _ticking?.value.enabled ?? true;
    if (!enabled) {
      _clock?.cancel();
      _clock = null;
      return;
    }
    // A week that ends meanwhile brings the next; the countdown ticks on its
    // own ([RunnerClockText]).
    _clock ??= Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      final week = _week;
      if (week != null && !week.currentAt(_now) && !_loading) _load();
    });
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _clock?.cancel();
    _scroll.dispose();
    _ticking?.removeListener(_syncClock);
    _menu.removeListener(_changed);
    if (widget.preferences == null) _menu.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final week = await loadWeekly(controller);
      if (!mounted) return;
      setState(() {
        _week = week;
        if (week.lastWeek case final last? when _reward == null) {
          _reward = last;
        }
      });
      widget.onLoaded?.call(week);
      unawaited(_cache.write(week));
    } catch (e) {
      final cached = _week == null || _week!.cached
          ? await _cache.read()
          : null;
      if (!mounted) return;
      setState(() {
        _error = userMessage(e);
        if (cached != null && cached.currentAt(_now)) _week = cached;
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _startRanked() async {
    final week = _week;
    if (week == null || _starting) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('weekly-confirm'),
        title: const Text('Wertungslauf starten?'),
        content: Text(
          'Das ist dein Versuch ${week.used + 1} von ${week.max}. Er zählt, '
          'sobald der Lauf startet – auch wenn du abbrichst oder die App '
          'schließt.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            key: const ValueKey('weekly-confirm-start'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Los geht’s'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _starting = true;
      _startError = null;
    });
    try {
      final start = await startWeeklyRound(
        controller,
        week: week.week,
        ranked: true,
      );
      if (!mounted) return;
      Navigator.pop(context, WeeklyPlay(challenge: week, start: start));
    } catch (e) {
      if (!mounted) return;
      final refusal = weeklyRefusal(e);
      setState(() {
        _startError = switch (refusal) {
          WeeklyRefusal.attemptsUsed =>
            'Alle Versuche dieser Woche sind schon genutzt.',
          WeeklyRefusal.weekOver =>
            'Diese Woche ist vorbei – die neue Strecke ist da.',
          null when e is ApiException && e.statusCode == 0 =>
            weeklyNoAnswerText,
          null => userMessage(e),
        };
      });
      // The reason stands at the top of the list.
      if (_scroll.hasClients) {
        unawaited(
          _scroll.animateTo(
            0,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
          ),
        );
      }
      // The attempts as the server counted them: also a start that got no
      // answer may have counted.
      unawaited(_load());
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  void _train() {
    final week = _week;
    if (week == null || _starting) return;
    Navigator.pop(context, WeeklyPlay(challenge: week));
  }

  @override
  Widget build(BuildContext context) {
    final week = _week;
    // While a ranked start is on its way the page stays: the server counts
    // the attempt with the start, so its run must be played from here.
    return PopScope(canPop: !_starting, child: _page(context, week));
  }

  Widget _page(BuildContext context, WeeklyChallenge? week) {
    final pad = pagePadding(context, maxWidth: 640, top: StageSpace.s);
    return Scaffold(
      appBar: AppBar(title: const Text('Wochenprobe')),
      body: week == null
          ? _loading
                ? ListView(
                    padding: pad,
                    children: const [
                      MenuWait(child: MenuPlaceholder(rows: 5, sheet: true)),
                    ],
                  )
                : Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _error ??
                                'Die Wochenprobe konnte nicht geladen werden.',
                            key: const ValueKey('weekly-error'),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 12),
                          TextButton(
                            onPressed: _load,
                            child: const Text('Erneut laden'),
                          ),
                        ],
                      ),
                    ),
                  )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: CustomScrollView(
                    controller: _scroll,
                    slivers: [
                      SliverPadding(
                        padding: pad.copyWith(bottom: StageSpace.l),
                        sliver: SliverMainAxisGroup(
                          slivers: [
                            SliverList.list(children: _head(context, week)),
                            _ranking(context, week),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                _actions(context, week),
              ],
            ),
    );
  }

  /// What there is to know, above the week itself.
  List<Widget> _head(BuildContext context, WeeklyChallenge week) => [
    if (_startError case final error?) ...[
      _Notice(
        error,
        textKey: const ValueKey('weekly-start-error'),
        tone: NoticeTone.error,
        icon: Icons.error_outline,
      ),
      const SizedBox(height: StageSpace.m),
    ],
    if (week.cached) ...[
      const _Notice(
        weeklyOfflineText,
        textKey: ValueKey('weekly-ranked-note'),
        tone: NoticeTone.neutral,
        icon: Icons.cloud_off_outlined,
      ),
      const SizedBox(height: StageSpace.m),
    ],
    if (_reward case final r? when !_rewardClosed) ...[
      _rewardBanner(context, r),
      const SizedBox(height: StageSpace.m),
    ],
    _course(context, week),
    const SizedBox(height: StageSpace.m),
  ];

  /// The two ways to run, always in reach.
  Widget _actions(BuildContext context, WeeklyChallenge week) {
    final current = week.currentAt(_now);
    return RunnerActionBar(
      note: week.cached
          ? null
          : Text(
              week.left == 0
                  ? 'Nächste Woche gibt es neue Versuche. Training geht weiter.'
                  : 'Ein Versuch zählt, sobald der Lauf startet.',
              key: const ValueKey('weekly-ranked-note'),
              textAlign: TextAlign.center,
              style: StageText.note.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
      primary: RunnerBarAction(
        key: const ValueKey('weekly-ranked'),
        icon: Icons.flag_outlined,
        label: 'Wertungslauf starten',
        busy: _starting,
        onPressed: !week.cached && current && week.left > 0 && !_starting
            ? _startRanked
            : null,
      ),
      secondary: RunnerBarAction(
        key: const ValueKey('weekly-training'),
        icon: Icons.fitness_center,
        label: 'Training',
        onPressed: current && !_starting ? _train : null,
      ),
    );
  }

  void _markRewardSeen(WeeklyLastWeek reward) {
    final updated = _week?.withoutLastWeek();
    setState(() {
      _rewardClosed = true;
      if (updated != null) _week = updated;
    });
    if (updated != null) widget.onLoaded?.call(updated);
    if (_seenWeeks.add(reward.week)) {
      unawaited(
        markWeeklySeen(controller, reward.week).catchError((Object e) {
          if (kDebugMode) debugPrint('Wochenprobe: nicht gesehen: $e');
        }),
      );
    }
  }

  Future<void> _openWeeklyCrate(WeeklyLastWeek reward) async {
    _markRewardSeen(reward);
    final ownSound = widget.sound == null ? RunnerSound() : null;
    try {
      await openWardrobe(
        context,
        controller,
        sound: widget.sound ?? ownSound!,
        initialTab: 1,
      );
    } finally {
      ownSound?.dispose();
    }
  }

  /// Scrolls to the own row, the [index]th of all.
  void _jumpToOwnRank(int index, {required bool shown}) {
    void reveal() {
      final own = _ownRankKey.currentContext;
      if (own == null) return;
      Scrollable.ensureVisible(
        own,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOut,
        alignment: 0.5,
      );
    }

    void scroll() {
      if (_ownRankKey.currentContext != null) return reveal();
      // Further down than rows are built: there at once, as far as so many
      // rows like the first one reach.
      final first = _firstRankKey.currentContext?.findRenderObject();
      if (first is! RenderBox || !_scroll.hasClients) return;
      final top = RenderAbstractViewport.of(
        first,
      ).getOffsetToReveal(first, .5).offset;
      _scroll.jumpTo(
        min(top + index * first.size.height, _scroll.position.maxScrollExtent),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) reveal();
      });
    }

    if (!shown && !_allRanking) {
      setState(() => _allRanking = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) scroll();
      });
    } else {
      scroll();
    }
  }

  Widget _rewardBanner(BuildContext context, WeeklyLastWeek reward) {
    final theme = Theme.of(context);
    final trophy = reward.trophy;
    return Material(
      key: const ValueKey('weekly-reward'),
      color: StageTheme.selectedTint(theme.brightness),
      borderRadius: StageRadius.sheetAll,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                trophy != null
                    ? Icon(Icons.emoji_events, color: trophy.color)
                    : reward.crates > 0
                    ? const Icon(
                        Icons.inventory_2_outlined,
                        color: StageTheme.orange,
                      )
                    : const Icon(
                        Icons.payments_outlined,
                        color: StageTheme.orange,
                      ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    weeklyRewardText(
                      reward.rank,
                      reward.gage,
                      trophy: trophy,
                      crates: reward.crates,
                    ),
                    style: StageText.button.copyWith(
                      color: StageTheme.onSelectedTint(theme.brightness),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Schließen',
                  icon: const Icon(Icons.close),
                  onPressed: () => _markRewardSeen(reward),
                ),
              ],
            ),
            if (reward.crates > 0 && _rewards)
              Padding(
                padding: const EdgeInsets.only(top: 8, right: 12, bottom: 2),
                child: FilledButton.icon(
                  key: const ValueKey('weekly-reward-open-crate'),
                  style: FilledButton.styleFrom(
                    backgroundColor: StageTheme.orangeDeep,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => _openWeeklyCrate(reward),
                  icon: const Icon(Icons.inventory_2_outlined),
                  label: Text(
                    reward.crates == 1
                        ? 'Wochenkiste öffnen'
                        : '${reward.crates} Wochenkisten öffnen',
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// The week, its countdown, the own attempts and best, and the ghosts.
  Widget _course(BuildContext context, WeeklyChallenge week) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final own = week.own;
    final best =
        week.best ?? (own == null ? null : WeeklyBest(score: own.score));
    final accent = StageTheme.accentText(StageTheme.orange, theme.brightness);
    Widget row(Widget icon, Widget text, {Key? key}) => Padding(
      key: key,
      padding: const EdgeInsets.only(top: StageSpace.s),
      child: Row(
        children: [
          icon,
          const SizedBox(width: StageSpace.s),
          Expanded(child: text),
        ],
      ),
    );
    return Material(
      key: const ValueKey('weekly-course'),
      color: theme.cardTheme.color ?? scheme.surface,
      borderRadius: StageRadius.sheetAll,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              StageSpace.l,
              StageSpace.l,
              StageSpace.l,
              StageSpace.s,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  weeklyHeadline(week.week, week.startsAt, week.endsAt),
                  style: StageText.section.copyWith(color: scheme.onSurface),
                ),
                DefaultTextStyle.merge(
                  style: StageText.note.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                  child: RunnerClockText(
                    (now) => weeklyCountdown(week.endsAt, now),
                    key: const ValueKey('weekly-countdown'),
                    now: () => _now,
                  ),
                ),
                if (!week.cached)
                  row(
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < week.max; i++)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: Icon(
                              i < week.used
                                  ? Icons.circle
                                  : Icons.circle_outlined,
                              size: 14,
                              color: accent,
                            ),
                          ),
                      ],
                    ),
                    Text(
                      weeklyAttemptsText(week.used, week.max),
                      key: const ValueKey('weekly-attempts'),
                      style: StageText.button.copyWith(color: scheme.onSurface),
                    ),
                  ),
                if (best != null)
                  Padding(
                    padding: const EdgeInsets.only(top: StageSpace.s),
                    child: Text(
                      own == null
                          ? 'Dein Wochenbestwert: ${_number.format(best.score)} Punkte'
                          : 'Dein Wochenbestwert: ${_number.format(best.score)} '
                                'Punkte · Platz ${own.rank}',
                      key: const ValueKey('weekly-best'),
                      style: StageText.button.copyWith(color: accent),
                    ),
                  ),
                if (!week.trophies.isEmpty)
                  row(
                    key: const ValueKey('weekly-trophies'),
                    // The text beside says it all to a screen reader.
                    ExcludeSemantics(
                      child: WeeklyTrophyBadges(
                        trophies: week.trophies,
                        size: 18,
                      ),
                    ),
                    Text(
                      'Deine Pokale: ${week.trophies.text}',
                      style: StageText.button.copyWith(color: scheme.onSurface),
                    ),
                  ),
                if (!week.cached) ...[
                  const SizedBox(height: StageSpace.l),
                  GhostModeChoice(
                    key: const ValueKey('weekly-ghosts'),
                    preferences: _menu,
                  ),
                ],
              ],
            ),
          ),
          MenuRow(
            key: const ValueKey('weekly-rules'),
            icon: Icons.help_outline,
            title: 'So funktioniert’s',
            expanded: _rules,
            onTap: () => setState(() => _rules = !_rules),
            below: !_rules
                ? null
                : Padding(
                    padding: const EdgeInsets.fromLTRB(
                      MenuBlock.textEdge,
                      0,
                      StageSpace.l,
                      StageSpace.s,
                    ),
                    child: DefaultTextStyle.merge(
                      style: StageText.note.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Diese Woche laufen alle dieselbe Strecke. Drei '
                            'Wertungsläufe, der beste zählt; trainieren kannst '
                            'du so oft du willst.',
                          ),
                          if (_rewards) ...[
                            const SizedBox(height: StageSpace.s),
                            const Text(
                              weeklyRewardsNote,
                              key: ValueKey('weekly-rewards-note'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: StageSpace.xs),
        ],
      ),
    );
  }

  /// The week's list as a sliver: opened in full it may be long, and only
  /// the rows in view are built.
  Widget _ranking(BuildContext context, WeeklyChallenge week) {
    final theme = Theme.of(context);
    final rows = week.leaderboard;
    final limit = _allRanking || rows.length <= RunnerWeeklyScreen.shortList
        ? rows.length
        : RunnerWeeklyScreen.shortList;
    var mineIndex = -1;
    for (var i = 0; i < rows.length; i++) {
      if (rows[i].me) {
        mineIndex = i;
        break;
      }
    }
    final mine = mineIndex >= 0 ? rows[mineIndex] : null;
    final mineInShown = mineIndex >= 0 && mineIndex < limit;
    var more = false;
    for (var i = limit; i < rows.length; i++) {
      if (!rows[i].me) {
        more = true;
        break;
      }
    }
    WeeklyEntry? above;
    if (mine != null && mine.rank > 1) {
      for (var i = mineIndex - 1; i >= 0; i--) {
        if (rows[i].rank < mine.rank) {
          above = rows[i];
          break;
        }
      }
    }
    Widget rankRow(WeeklyEntry e, {bool attachKey = false}) {
      final row = RunnerRankRow(
        rank: e.rank,
        name: e.name,
        own: e.me,
        trailing: _number.format(e.score),
        mask: e.trophies.isEmpty
            ? null
            : WeeklyTrophyBadges(trophies: e.trophies),
      );
      return attachKey ? KeyedSubtree(key: _ownRankKey, child: row) : row;
    }

    final quiet = StageText.note.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    Widget note(String text, {Key? key}) => Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: StageSpace.l,
        vertical: StageSpace.s,
      ),
      child: Text(text, key: key, style: quiet),
    );
    Widget link(String label, VoidCallback? onPressed, {Key? key}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: StageSpace.xs),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(key: key, onPressed: onPressed, child: Text(label)),
      ),
    );
    final listed = !week.cached && rows.isNotEmpty;
    return DecoratedSliver(
      key: const ValueKey('weekly-ranking'),
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? theme.colorScheme.surface,
        borderRadius: StageRadius.sheetAll,
      ),
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: MenuBlock(
              icon: Icons.emoji_events_outlined,
              title: 'Wochenwertung',
              value:
                  !week.cached &&
                      mine != null &&
                      rows.length > RunnerWeeklyScreen.shortList
                  ? IconButton(
                      key: const ValueKey('weekly-jump-own'),
                      tooltip: 'Zu meinem Rang',
                      onPressed: () =>
                          _jumpToOwnRank(mineIndex, shown: mineInShown),
                      icon: const Icon(Icons.my_location, size: 20),
                    )
                  : null,
            ),
          ),
          if (listed)
            SliverList.builder(
              itemCount: limit,
              itemBuilder: (context, i) {
                final row = rankRow(rows[i], attachKey: rows[i].me);
                return i == 0
                    ? KeyedSubtree(key: _firstRankKey, child: row)
                    : row;
              },
            ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: StageSpace.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (week.cached) ...[
                    note(
                      _error == null
                          ? 'Die Wochenwertung lädt, sobald der Server erreichbar ist.'
                          : 'Gerade keine Verbindung: Die Wochenwertung lädt, '
                                'sobald der Server erreichbar ist.',
                      key: const ValueKey('weekly-offline'),
                    ),
                    link('Erneut laden', _loading ? null : _load),
                  ] else if (rows.isEmpty)
                    note(
                      'Diese Woche hat noch niemand gewertet. Lauf als Erste oder '
                      'Erster!',
                    )
                  else ...[
                    if (mine != null && !mineInShown) ...[
                      const Divider(
                        height: StageSpace.m,
                        indent: StageSpace.l,
                        endIndent: StageSpace.l,
                      ),
                      rankRow(mine, attachKey: !more),
                    ],
                    if (above case final target?)
                      note(switch (target.score - mine!.score + 1) {
                        1 => 'Noch 1 Punkt bis Platz ${target.rank}',
                        final gap =>
                          'Noch ${_number.format(gap)} Punkte bis Platz ${target.rank}',
                      }, key: const ValueKey('weekly-rank-gap')),
                    if (more ||
                        (_allRanking &&
                            rows.length > RunnerWeeklyScreen.shortList))
                      link(
                        _allRanking
                            ? 'Weniger anzeigen'
                            : 'Alle ${rows.length} anzeigen',
                        () => setState(() => _allRanking = !_allRanking),
                        key: const ValueKey('weekly-ranking-all'),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A sentence in its own box at the top of the page.
class _Notice extends StatelessWidget {
  const _Notice(
    this.text, {
    required this.textKey,
    required this.tone,
    required this.icon,
  });
  final Key textKey;
  final String text;
  final NoticeTone tone;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final (:fill, :foreground) = NoticeBar.colors(
      tone,
      Theme.of(context).brightness,
    );
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: StageRadius.sheetAll,
        ),
        child: Padding(
          padding: const EdgeInsets.all(StageSpace.l),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: foreground),
              const SizedBox(width: StageSpace.m),
              Expanded(
                child: Text(
                  text,
                  key: textKey,
                  style: StageText.note.copyWith(
                    fontSize: 14,
                    color: foreground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

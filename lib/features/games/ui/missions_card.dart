import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../app/shell/server_notices.dart' show showServerNoticeReadOnly;
import '../../../app/theme/stage_theme.dart';
import '../../../app/theme/stage_tokens.dart';
import '../../../core/app_controller.dart';
import '../../../shared/feedback.dart';
import '../../../shared/navigation.dart';
import '../data/missions_api.dart';
import '../data/runner_menu_preferences.dart';
import '../data/stage_calendar_api.dart';
import '../data/wardrobe_api.dart';
import '../domain/amounts.dart';
import 'figure_detail.dart';
import 'runner/menu_parts.dart';
import 'runner_menu.dart' show berlinWallClock;
import 'stage_calendar_screen.dart';
import 'stage_runner_art.dart';
import 'wardrobe_cards.dart' show WardrobeCard, legibleColor;

final _number = NumberFormat.decimalPattern('de');

/// How long until the next midnight in Europe/Berlin (when the day's missions
/// reset): e.g. "noch 4 Std. 12 Min." or "noch 18 Min.".
String missionResetCountdown(DateTime now) {
  final wall = berlinWallClock(now);
  final nextDay = DateTime.utc(wall.year, wall.month, wall.day + 1);
  // DST switches in Europe/Berlin happen at 01:00 UTC, never around midnight.
  final probe = nextDay.subtract(const Duration(hours: 2));
  final offset = berlinWallClock(probe).difference(probe);
  final midnightUtc = nextDay.subtract(offset);
  final left = midnightUtc.difference(now.toUtc());
  if (left <= Duration.zero) return 'gleich neu';
  final hours = left.inHours;
  final minutes = left.inMinutes % 60;
  if (hours > 0) {
    return minutes > 0 ? 'noch $hours Std. $minutes Min.' : 'noch $hours Std.';
  }
  return 'noch ${minutes < 1 ? 1 : minutes} Min.';
}

/// [missionResetCountdown] in short: whole hours until the last one, then
/// minutes.
String missionResetShort(DateTime now) {
  final text = missionResetCountdown(now);
  final cut = text.indexOf(' Std.');
  return cut < 0 ? text : text.substring(0, cut + 5);
}

/// "120/300 m", "3/3 Läufe", "4/25 Bonbons" ([names]: the worn backdrop's
/// `collectibleNames`).
String missionProgressText(
  DailyMission m, [
  Map<String, String> names = const {},
]) =>
    '${_number.format(m.progress)}/${_number.format(m.target)} ${m.unitFor(names)}'
        .trim();

/// "+900 Punkte für die Kisten" (older servers: "+600 m für die Kisten").
String missionRewardText(DailyMission m) =>
    '+${_number.format(m.reward)} ${m.rewardInPoints ? 'Punkte' : 'm'} für die Kisten';

/// Opens the visual stage calendar page, kept in sync with live wardrobe and
/// calendar updates. Shared by both the Bühnenlauf hub ([DailyMissionsCard])
/// and the Garderobe ([WardrobeScreen]).
Future<void> openStageCalendar(
  BuildContext context, {
  required AppController controller,
  required StageCalendar initial,
  Wardrobe? wardrobe,
  RunnerArt? art,
  Future<StageCalendar?> Function()? onRefresh,
  void Function(BuildContext calendarContext)? onOpenMissions,
  Future<void> Function(BuildContext calendarContext, StageCalendarDoor door)?
  onOpenFigure,
  ValueChanged<Wardrobe>? onWardrobeChanged,
}) => openPage<void>(
  context,
  _StageCalendarPage(
    controller: controller,
    initial: initial,
    wardrobe: wardrobe,
    art: art,
    onRefresh: onRefresh,
    onOpenMissions: onOpenMissions,
    onOpenFigure: onOpenFigure,
    onWardrobeChanged: onWardrobeChanged,
  ),
);

class _StageCalendarPage extends StatefulWidget {
  const _StageCalendarPage({
    required this.controller,
    required this.initial,
    this.wardrobe,
    this.art,
    this.onRefresh,
    this.onOpenMissions,
    this.onOpenFigure,
    this.onWardrobeChanged,
  });

  final AppController controller;
  final StageCalendar initial;
  final Wardrobe? wardrobe;
  final RunnerArt? art;
  final Future<StageCalendar?> Function()? onRefresh;
  final void Function(BuildContext calendarContext)? onOpenMissions;
  final Future<void> Function(
    BuildContext calendarContext,
    StageCalendarDoor door,
  )?
  onOpenFigure;
  final ValueChanged<Wardrobe>? onWardrobeChanged;

  @override
  State<_StageCalendarPage> createState() => _StageCalendarPageState();
}

class _StageCalendarPageState extends State<_StageCalendarPage> {
  bool _wearing = false;
  late Wardrobe? _wardrobe =
      widget.wardrobe ?? wardrobeNotifier(widget.controller).value;

  AppController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    wardrobeNotifier(_controller).addListener(_onWardrobeChanged);
    if (_wardrobe == null && wardrobeAvailable(_controller)) {
      unawaited(_ensureWardrobe());
    }
  }

  void _onWardrobeChanged() {
    final next = wardrobeNotifier(_controller).value;
    if (mounted && next != null && !identical(next, _wardrobe)) {
      setState(() => _wardrobe = next);
    }
  }

  @override
  void dispose() {
    wardrobeNotifier(_controller).removeListener(_onWardrobeChanged);
    super.dispose();
  }

  Future<Wardrobe?> _ensureWardrobe() async {
    final existing = _wardrobe ?? wardrobeNotifier(_controller).value;
    if (existing != null || !wardrobeAvailable(_controller)) return existing;
    try {
      final loaded = await loadWardrobe(_controller);
      if (mounted) setState(() => _wardrobe = loaded);
      widget.onWardrobeChanged?.call(loaded);
      return loaded;
    } catch (_) {
      return _wardrobe;
    }
  }

  Future<StageCalendar?> _refresh() async {
    if (widget.onRefresh case final custom?) {
      return custom();
    }
    StageCalendar? latest;
    if (wardrobeAvailable(_controller)) {
      try {
        final w = await loadWardrobe(_controller);
        if (mounted) setState(() => _wardrobe = w);
        widget.onWardrobeChanged?.call(w);
        latest = w.stageCalendar;
      } catch (_) {
        // Fall through to the lightweight calendar endpoint when available.
      }
    }
    if (latest == null && stageCalendarAvailable(_controller)) {
      try {
        latest = await loadStageCalendar(_controller);
      } catch (_) {
        // Keep current calendar state on transient offline failure.
      }
    }
    return latest ?? stageCalendarNotifier(_controller).value;
  }

  Future<void> _wear(WardrobeItem item) async {
    if (_wearing) return;
    setState(() => _wearing = true);
    try {
      final w = await wearItem(_controller, item);
      if (!mounted) return;
      setState(() => _wardrobe = w);
      widget.onWardrobeChanged?.call(w);
      final label = item.kind == WardrobeKind.character && !item.unique
          ? nameInRole(item.name, w.roleOf(item))
          : item.name;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Angelegt: $label'),
            duration: const Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
          ),
        );
    } catch (e) {
      if (mounted) showProblem(context, e);
    } finally {
      if (mounted) setState(() => _wearing = false);
    }
  }

  Future<void> _openFigure(StageCalendarDoor door) async {
    if (widget.onOpenFigure case final custom?) {
      await custom(context, door);
      return;
    }
    final w = await _ensureWardrobe();
    if (!mounted || w == null) return;
    final item = door.resolveItem(w);
    if (item == null) return;
    if (item.kind == WardrobeKind.character && w.owns(item)) {
      await openFigureDetail(
        context,
        wardrobe: w,
        item: item,
        controller: _controller,
        art: widget.art ?? RunnerArt.loaded,
        busy: _wearing,
        dupes: dupesAvailable(_controller),
        onWear: _wear,
      );
      return;
    }
    await _showFallbackItemSheet(w, item, door);
  }

  Future<void> _showFallbackItemSheet(
    Wardrobe w,
    WardrobeItem item,
    StageCalendarDoor door,
  ) {
    final owned = w.owns(item);
    final worn = w.worn(item.kind)?.id == item.id;
    final rarities = w.catalog.raritiesOf(item);
    final detail = w.lockDetail(item) ?? door.detailBody;
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 96,
                    height: 120,
                    child: WardrobeCard(
                      item: item,
                      wardrobe: w,
                      controller: _controller,
                      art: widget.art ?? RunnerArt.loaded,
                      worn: worn,
                      showRole: false,
                      small: true,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          owned ? item.name : 'Noch nicht gefunden',
                          style: Theme.of(sheetContext).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            item.kind.singular,
                            ...rarities.map((r) => r.name),
                          ].join(' · '),
                          style: TextStyle(
                            color: legibleColor(
                              rarities.first.color,
                              Theme.of(sheetContext).colorScheme.surface,
                              minimum: 3,
                            ),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (detail.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(detail),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              if (owned && !worn) ...[
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _wearing
                      ? null
                      : () {
                          Navigator.pop(sheetContext);
                          _wear(item);
                        },
                  icon: const Icon(Icons.checkroom),
                  label: const Text('Anlegen'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _openRules() {
    final current = stageCalendarNotifier(_controller).value ?? widget.initial;
    final notice = current.notice;
    if (notice != null) {
      showServerNoticeReadOnly(context, notice);
    }
  }

  @override
  Widget build(BuildContext context) {
    final liveCalendar =
        stageCalendarNotifier(_controller).value ?? widget.initial;
    return StageCalendarScreen(
      calendar: liveCalendar,
      controller: _controller,
      wardrobe: _wardrobe,
      art: widget.art ?? RunnerArt.loaded,
      onRefresh: _refresh,
      onOpenMissions: widget.onOpenMissions == null
          ? null
          : () => widget.onOpenMissions!(context),
      onOpenFigure: _openFigure,
      onOpenRules: _openRules,
    );
  }
}

/// "Heute": the day's three missions, a line each with how far it is; a tap
/// opens what it brings and the free reroll. Loads them itself when
/// [missions] is not given. Once all are done they fold into one line, which
/// opens them again; that choice is remembered on the device
/// ([RunnerMenuPreferences]).
class DailyMissionsCard extends StatefulWidget {
  const DailyMissionsCard({
    super.key,
    required this.controller,
    this.missions,
    this.onChanged,
    this.crates = 0,
    this.onOpenCrate,
    this.collectibleNames = const {},
    this.preferences,
    this.embedded = false,
  });
  final AppController controller;

  /// Where the folding is remembered; by default this device's storage.
  final RunnerMenuPreferences? preferences;

  /// What the worn backdrop calls the pickups (`collectibleNames`).
  final Map<String, String> collectibleNames;
  final DailyMissions? missions;
  final ValueChanged<DailyMissions>? onChanged;

  /// Missionskisten waiting, and how to open one (in the wardrobe).
  final int crates;
  final VoidCallback? onOpenCrate;

  /// Whether it is the content of a section that names it, as in the
  /// wardrobe: no card, no title, and no line for the stage calendar, which
  /// the wardrobe has in its bar.
  final bool embedded;

  @override
  State<DailyMissionsCard> createState() => _DailyMissionsCardState();
}

class _DailyMissionsCardState extends State<DailyMissionsCard> {
  DailyMissions? _loaded;
  StageCalendar? _liveCalendar;
  Wardrobe? _wardrobe;
  bool _busy = false;
  bool _loading = false;
  String? _error;
  final _missionsCardKey = GlobalKey();

  /// The slots whose line is open.
  final _open = <String>{};

  DailyMissions? get _missions => widget.missions ?? _loaded;
  StageCalendar? get _calendar => _liveCalendar ?? _missions?.stageCalendar;

  late final RunnerMenuPreferences _preferences =
      widget.preferences ?? RunnerMenuPreferences();

  late ValueListenable<StageCalendar?> _calendarFeed;
  late ValueListenable<Wardrobe?> _wardrobeFeed;

  @override
  void initState() {
    super.initState();
    _preferences.addListener(_preferencesChanged);
    _attachCalendarFeeds();
    if (widget.missions?.stageCalendar case final initialCal?) {
      _liveCalendar = initialCal;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) recordStageCalendar(widget.controller, initialCal);
      });
    }
    if (widget.missions == null) _load();
  }

  void _attachCalendarFeeds() {
    _calendarFeed = stageCalendarNotifier(widget.controller)
      ..addListener(_calendarFeedChanged);
    _wardrobeFeed = wardrobeNotifier(widget.controller)
      ..addListener(_wardrobeFeedChanged);
    _liveCalendar = _calendarFeed.value ?? widget.missions?.stageCalendar;
    _wardrobe = _wardrobeFeed.value;
  }

  void _detachCalendarFeeds() {
    _calendarFeed.removeListener(_calendarFeedChanged);
    _wardrobeFeed.removeListener(_wardrobeFeedChanged);
  }

  void _calendarFeedChanged() {
    if (!mounted) return;
    final next = _calendarFeed.value;
    if (!identical(next, _liveCalendar)) {
      setState(() => _liveCalendar = next);
    }
  }

  /// Only the calendar's page needs it; nothing here shows it.
  void _wardrobeFeedChanged() => _wardrobe = _wardrobeFeed.value;

  @override
  void didUpdateWidget(DailyMissionsCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _detachCalendarFeeds();
      _attachCalendarFeeds();
    }
    final nextCal = widget.missions?.stageCalendar;
    if (nextCal != null &&
        !identical(nextCal, oldWidget.missions?.stageCalendar)) {
      _liveCalendar = nextCal;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) recordStageCalendar(widget.controller, nextCal);
      });
    }
  }

  void _preferencesChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _detachCalendarFeeds();
    _preferences.removeListener(_preferencesChanged);
    if (widget.preferences == null) _preferences.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final m = await loadMissions(widget.controller);
      if (!mounted) return;
      setState(() {
        _loaded = m;
        _error = null;
      });
      widget.onChanged?.call(m);
    } catch (e) {
      if (mounted) setState(() => _error = userMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _reroll(DailyMission m) async {
    final text = m.textFor(widget.collectibleNames);
    final hasProgress = m.progress > 0;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('mission-reroll-confirm'),
        title: const Text('Mission neu würfeln?'),
        content: Text(
          hasProgress
              ? 'Du kannst nur einmal am Tag neu würfeln. Dein bisheriger Fortschritt '
                    '(${missionProgressText(m, widget.collectibleNames)}) bei „$text“ '
                    'geht dabei verloren.'
              : 'Du kannst nur einmal am Tag neu würfeln. „$text“ wird durch eine '
                    'andere Mission ersetzt.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            key: const ValueKey('mission-reroll-confirm-ok'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Neu würfeln'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final next = await rerollMission(widget.controller, m.slot);
      if (!mounted) return;
      setState(() {
        _loaded = next;
        _error = null;
      });
      widget.onChanged?.call(next);
      if (widget.onChanged == null &&
          next.justCompletedAll &&
          next.dailyReward?.isItem == true &&
          wardrobeAvailable(widget.controller)) {
        unawaited(
          loadWardrobe(
            widget.controller,
          ).then<void>((_) {}, onError: (Object _) {}),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = userMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<StageCalendar?> _refreshFromCalendar() async {
    StageCalendar? latest;
    if (wardrobeAvailable(widget.controller)) {
      try {
        final w = await loadWardrobe(widget.controller);
        latest = w.stageCalendar;
      } catch (_) {}
    }
    if (missionsAvailable(widget.controller)) {
      try {
        final m = await loadMissions(widget.controller);
        if (mounted) {
          setState(() {
            _loaded = m;
            _error = null;
          });
          widget.onChanged?.call(m);
        }
        latest ??= m.stageCalendar;
      } catch (_) {}
    }
    if (latest == null && stageCalendarAvailable(widget.controller)) {
      try {
        latest = await loadStageCalendar(widget.controller);
      } catch (_) {}
    }
    return latest ?? _calendar;
  }

  void _openCalendar(BuildContext context, StageCalendar calendar) {
    unawaited(
      openStageCalendar(
        context,
        controller: widget.controller,
        initial: calendar,
        wardrobe: _wardrobe,
        art: RunnerArt.loaded,
        onRefresh: _refreshFromCalendar,
        onOpenMissions: (calendarContext) {
          Navigator.of(calendarContext).pop();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final cardCtx = _missionsCardKey.currentContext;
            if (mounted && cardCtx != null) {
              Scrollable.ensureVisible(
                cardCtx,
                duration: const Duration(milliseconds: 250),
                alignment: 0.15,
              );
            }
          });
        },
      ),
    );
  }

  Widget _mission(DailyMissions all, DailyMission m) {
    final open = _open.contains(m.slot);
    final scheme = Theme.of(context).colorScheme;
    return MenuRow(
      key: ValueKey('mission-${m.slot}'),
      leading: RunnerRing(m.fraction, done: m.done),
      title: m.textFor(widget.collectibleNames),
      value: m.done
          ? 'fertig'
          // Long goals leave no room for both; the text names them.
          : m.target >= 1000
          ? _number.format(m.progress)
          : '${_number.format(m.progress)}/${_number.format(m.target)}',
      valueColor: m.done
          ? StageTheme.accentText(
              StageTheme.green,
              Theme.of(context).brightness,
            )
          : scheme.onSurfaceVariant,
      expanded: open,
      onTap: () =>
          setState(() => open ? _open.remove(m.slot) : _open.add(m.slot)),
      below: open
          ? _MissionDetails(
              all,
              m,
              names: widget.collectibleNames,
              onReroll: all.rerollAvailable && !_busy && !m.done
                  ? () => _reroll(m)
                  : null,
            )
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final m = _missions;
    final total = m?.missions.length ?? 0;
    final done = m?.missions.where((x) => x.done).length ?? 0;
    final all = total > 0 && done == total;
    final showDone = _preferences.doneMissionsOpen;
    final calendar = widget.embedded ? null : _calendar;
    // The day's reward where it is a special one, and what came of it.
    final note = m == null
        ? null
        : m.allDone
        ? m.dailyReward?.earnedSummary ??
              'Alle drei geschafft – die Missionskiste ist verdient.'
        : m.dailyReward?.summary;
    final left = RunnerClockText(
      (now) => [
        if (total > 0) '$done von $total',
        missionResetShort(now),
      ].join(' · '),
      key: const ValueKey('missions-reset'),
      now: () => widget.controller.now,
      style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
    );
    final rows = [
      if (calendar != null && calendar.visibleInMenu)
        _CalendarRow(
          calendar,
          key: const ValueKey('runner-calendar-entry'),
          onOpen: () => _openCalendar(context, calendar),
        ),
      if (m == null && (_loading || _error == null))
        const MenuPlaceholder(rows: 3),
      if (m != null) ...[
        if (all)
          MenuRow(
            key: const ValueKey('missions-done-toggle'),
            leading: const RunnerRing(1, done: true),
            title: total == 1
                ? 'Mission geschafft'
                : 'Alle $total Missionen geschafft',
            expanded: showDone,
            onTap: () => _preferences.setDoneMissionsOpen(!showDone),
          ),
        if (!all || showDone)
          for (final mission in m.missions) _mission(m, mission),
      ],
      if (_error case final error?)
        Padding(
          padding: const EdgeInsets.fromLTRB(
            MenuBlock.textEdge,
            StageSpace.xs,
            StageSpace.l,
            StageSpace.xs,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(error, style: StageText.note.copyWith(color: scheme.error)),
              if (m == null)
                TextButton(
                  key: const ValueKey('missions-retry'),
                  onPressed: _loading ? null : _load,
                  child: const Text('Erneut laden'),
                ),
            ],
          ),
        ),
      if (note != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(
            MenuBlock.textEdge,
            2,
            StageSpace.l,
            StageSpace.s,
          ),
          child: Text(
            note,
            style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      if (widget.crates > 0 && widget.onOpenCrate != null)
        MenuRow(
          key: const ValueKey('mission-crate-open'),
          icon: Icons.inventory_2_outlined,
          strong: true,
          title: widget.crates == 1
              ? 'Missionskiste bereit'
              : '${widget.crates} Missionskisten bereit',
          value: 'Öffnen',
          accent: true,
          onTap: widget.onOpenCrate,
        ),
    ];
    return KeyedSubtree(
      key: _missionsCardKey,
      child: widget.embedded
          ? Column(
              key: const ValueKey('runner-missions'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    MenuBlock.textEdge,
                    0,
                    StageSpace.l,
                    StageSpace.xs,
                  ),
                  child: left,
                ),
                ...rows,
                const SizedBox(height: StageSpace.s),
              ],
            )
          : MenuBlock(
              key: const ValueKey('runner-missions'),
              icon: Icons.flag_outlined,
              title: 'Heute',
              value: left,
              children: rows,
            ),
    );
  }
}

/// The active stage calendar in one line, in the server's words only.
class _CalendarRow extends StatelessWidget {
  const _CalendarRow(this.calendar, {super.key, required this.onOpen});
  final StageCalendar calendar;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final copy = calendar.copy, today = calendar.todayDoor;
    String? said(String text) => text.trim().isEmpty ? null : text.trim();
    final collected = today?.isCollected ?? false;
    final earnable = today?.isTodayEarnable ?? false;
    return MenuRow(
      leading: Icon(
        collected
            ? Icons.stars_rounded
            : earnable
            ? Icons.star_border_rounded
            : Icons.event_available_outlined,
        size: 22,
        color: collected || earnable
            ? StageTheme.accentText(
                collected ? StageTheme.green : StageTheme.orange,
                Theme.of(context).brightness,
              )
            : Theme.of(context).colorScheme.onSurfaceVariant,
        semanticLabel: collected
            ? said(today!.statusLabel) ?? said(copy.statusTodayCollected)
            : earnable
            ? said(today!.statusLabel) ?? said(copy.statusTodayEarnable)
            : null,
      ),
      strong: true,
      title: said(copy.entryTitle) ?? calendar.title.trim(),
      note:
          said(copy.progressSummary) ??
          said(copy.progressShort) ??
          '${calendar.collectedCount} von ${calendar.totalDays}',
      onTap: onOpen,
    );
  }
}

/// What a tap on a mission opens: its progress and reward, whether one run
/// must make it, what all three bring, and the free reroll.
class _MissionDetails extends StatelessWidget {
  const _MissionDetails(
    this.day,
    this.mission, {
    required this.names,
    this.onReroll,
  });
  final DailyMissions day;
  final DailyMission mission;
  final Map<String, String> names;
  final VoidCallback? onReroll;

  @override
  Widget build(BuildContext context) {
    final m = mission;
    final style = StageText.note.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final shiny = _number.format((day.shinyChance * 100).round());
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MenuBlock.textEdge,
        0,
        StageSpace.l,
        StageSpace.s,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${m.slotLabel} · ${missionProgressText(m, names)} · ${missionRewardText(m)}',
            style: style,
          ),
          Text(
            m.perRun
                ? !m.done && m.progress > 0
                      ? 'In einem Lauf · Bester: ${_number.format(m.progress)} ${m.unitFor(names)}'
                            .trim()
                      : 'In einem Lauf'
                : 'Heute gesamt',
            key: ValueKey('mission-scope-${m.slot}'),
            style: style,
          ),
          if (!day.allDone && day.dailyReward?.summary == null)
            Text(
              'Alle drei an einem Tag: eine Missionskiste dazu${day.shinyChance > 0 ? ' (ab ${percentText(shiny)} Glanzchance)' : ''}.',
              style: style,
            ),
          if (onReroll != null)
            Transform.translate(
              offset: const Offset(-StageSpace.m, 0),
              child: TextButton.icon(
                key: ValueKey('mission-reroll-${m.slot}'),
                onPressed: onReroll,
                icon: const Icon(Icons.casino_outlined, size: 20),
                label: const Text('Neu würfeln (einmal am Tag)'),
              ),
            )
          else if (!m.done && !day.rerollAvailable)
            Text('Heute schon neu gewürfelt.', style: style),
        ],
      ),
    );
  }
}

/// After a run: a line for each mission it completed, and a small
/// celebration when the day's last one fell.
class MissionRunNote extends StatelessWidget {
  const MissionRunNote(this.missions, {super.key, this.names = const {}});
  final DailyMissions missions;
  final Map<String, String> names;

  @override
  Widget build(BuildContext context) {
    final done = missions.justDone;
    if (done.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final accent = StageTheme.accentText(StageTheme.orange, theme.brightness);
    return Column(
      key: const ValueKey('runner-mission-note'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final m in done)
          MenuRow(
            leading: const RunnerRing(1, done: true),
            title: 'Mission: ${m.textFor(names)}',
            value:
                '+${_number.format(m.reward)}${m.rewardInPoints ? '' : ' m'}',
            valueColor: theme.colorScheme.onSurface,
          ),
        if (missions.justCompletedAll)
          Padding(
            key: const ValueKey('runner-missions-all'),
            padding: const EdgeInsets.symmetric(
              horizontal: StageSpace.l,
              vertical: StageSpace.s,
            ),
            child: Row(
              children: [
                // Only the icon springs: scaled text is drawn anew each frame.
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: .6, end: 1),
                  duration:
                      (MediaQuery.maybeDisableAnimationsOf(context) ?? false)
                      ? Duration.zero
                      : const Duration(milliseconds: 600),
                  curve: Curves.elasticOut,
                  builder: (context, scale, child) =>
                      Transform.scale(scale: scale, child: child),
                  child: Icon(Icons.celebration, color: accent),
                ),
                const SizedBox(width: StageSpace.m),
                Expanded(
                  child: Text(
                    missions.dailyReward?.runNote ??
                        'Alle drei Tagesmissionen geschafft! Eine Missionskiste wartet in der Garderobe.',
                    style: StageText.button.copyWith(color: accent),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The short banner while running, when a mission is made.
class MissionBanner extends StatelessWidget {
  const MissionBanner(this.mission, {super.key, this.names = const {}});
  final DailyMission mission;
  final Map<String, String> names;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      key: const ValueKey('runner-mission-banner'),
      decoration: BoxDecoration(
        color: theme.colorScheme.inverseSurface.withValues(alpha: .85),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.flag, size: 16, color: StageTheme.green),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'Mission geschafft: ${mission.textFor(names)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onInverseSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

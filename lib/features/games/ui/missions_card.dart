import 'dart:async';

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
]) => m.countText(m.progress, unit: m.unitFor(names));

/// "+900 Punkte für die Kisten" (older servers: "+600 m für die Kisten").
String missionRewardText(DailyMission m) =>
    '${missionRewardShort(m)} für die Kisten';

/// [missionRewardText] in short, beside the picture of a crate: "+900 Punkte".
String missionRewardShort(DailyMission m) =>
    '+${_number.format(m.reward)} ${m.rewardInPoints ? 'Punkte' : 'm'}';

/// Opens the visual stage calendar page, kept in sync with live wardrobe and
/// calendar updates. Shared by both the Bühnenlauf menu ([StageCalendarCard])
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

/// "Tagesmissionen": the day's three missions, each with how far it is, how
/// hard, what it brings and, while there is one left, the die that swaps it.
/// Loads them itself when [missions] is not given. Once all are done they
/// fold into one line, which opens them again; that choice is remembered on
/// the device ([RunnerMenuPreferences]).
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
  /// wardrobe: no card and no title.
  final bool embedded;

  @override
  State<DailyMissionsCard> createState() => _DailyMissionsCardState();
}

class _DailyMissionsCardState extends State<DailyMissionsCard> {
  DailyMissions? _loaded;
  bool _busy = false;
  bool _loading = false;
  String? _error;

  DailyMissions? get _missions => widget.missions ?? _loaded;

  late final RunnerMenuPreferences _preferences =
      widget.preferences ?? RunnerMenuPreferences();

  @override
  void initState() {
    super.initState();
    _preferences.addListener(_preferencesChanged);
    if (widget.missions == null) _load();
  }

  void _preferencesChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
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

  Widget _mission(DailyMissions all, DailyMission m) => m.done
      ? MenuRow(
          key: ValueKey('mission-${m.slot}'),
          leading: const DoneMark(),
          title: m.textFor(widget.collectibleNames),
          value: 'fertig',
          valueColor: StageTheme.accentText(
            StageTheme.green,
            Theme.of(context).brightness,
          ),
        )
      : _OpenMission(
          m,
          key: ValueKey('mission-${m.slot}'),
          names: widget.collectibleNames,
          swaps: all.rerollAvailable,
          onReroll: _busy ? null : () => _reroll(m),
        );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final m = _missions;
    final total = m?.missions.length ?? 0;
    final done = m?.missions.where((x) => x.done).length ?? 0;
    final all = total > 0 && done == total;
    final showDone = _preferences.doneMissionsOpen;
    // What all three bring together, and what came of it.
    final note = m == null
        ? null
        : m.allDone
        ? m.dailyReward?.earnedSummary ??
              'Alle drei geschafft – die Missionskiste ist verdient.'
        : [
            m.dailyReward?.summary ??
                'Alle drei an einem Tag: eine Missionskiste dazu${m.shinyChance > 0 ? ' (ab ${percentText(_number.format((m.shinyChance * 100).round()))} Glanzchance)' : ''}.',
            if (!m.rerollAvailable) 'Heute schon neu gewürfelt.',
          ].join(' ');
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
      if (m == null && (_loading || _error == null))
        const MenuPlaceholder(rows: 3, rowHeight: _OpenMission.usualHeight),
      if (m != null) ...[
        if (all)
          MenuRow(
            key: const ValueKey('missions-done-toggle'),
            leading: const DoneMark(),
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
            StageSpace.xs,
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
    if (!widget.embedded) {
      return MenuBlock(
        key: const ValueKey('runner-missions'),
        icon: Icons.flag_outlined,
        title: 'Tagesmissionen',
        value: left,
        children: rows,
      );
    }
    return Column(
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
    );
  }
}

/// A mission still to be made: its text over the bar with how far it is, then
/// how hard it is, what counts and what it brings. Beside it the die that
/// swaps it for another one, while the day has a swap left ([swaps]).
class _OpenMission extends StatelessWidget {
  const _OpenMission(
    this.mission, {
    super.key,
    required this.names,
    required this.swaps,
    this.onReroll,
  });
  final DailyMission mission;
  final Map<String, String> names;
  final bool swaps;

  /// Null while a swap is on its way.
  final VoidCallback? onReroll;

  /// About what it takes at the usual text size.
  static const usualHeight = 92.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final m = mission;
    final text = m.textFor(names), unit = m.unitFor(names);
    final scope = m.perRun ? 'In einem Lauf' : 'Heute gesamt';
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final strong = StageText.chip.copyWith(color: scheme.onSurface);
    final goal = Semantics(
      label:
          '${m.slotLabel}: $text. ${_number.format(m.progress)} von ${_number.format(m.target)} $unit. $scope. ${missionRewardText(m)}',
      excludeSemantics: true,
      child: FitWord(
        text,
        style: StageText.row.copyWith(fontSize: 15, color: scheme.onSurface),
      ),
    );
    final die = !swaps
        ? null
        : IconButton(
            key: ValueKey('mission-reroll-${m.slot}'),
            tooltip: '„${m.slotLabel}“ neu würfeln (einmal am Tag)',
            onPressed: onReroll,
            style: IconButton.styleFrom(
              minimumSize: const Size.square(_dieSize),
              fixedSize: const Size.square(_dieSize),
              padding: EdgeInsets.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              splashFactory: NoSplash.splashFactory,
              foregroundColor: scheme.onSurfaceVariant,
            ),
            icon: const Icon(Icons.casino_outlined, size: _dieIcon),
          );
    final way = LayoutBuilder(
      builder: (context, room) => Row(
        children: [
          Expanded(
            child: RunnerBar(
              m.fraction,
              key: ValueKey('mission-bar-${m.slot}'),
            ),
          ),
          const SizedBox(width: StageSpace.m),
          // The longest count in the largest text leaves some of the bar.
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: room.maxWidth * .8),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              // Short counts take the same room: the bars end alike.
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: MediaQuery.textScalerOf(context).scale(40),
                ),
                child: Text(
                  m.countText(m.progress, unit: ''),
                  textAlign: TextAlign.end,
                  style: StageText.chip.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    final terms = Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: StageSpace.s,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: m.slotLabel, style: strong),
              TextSpan(text: ' · $scope'),
            ],
          ),
          key: ValueKey('mission-scope-${m.slot}'),
          style: quiet,
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // As on the way to the next crate: that is where they count.
            Icon(Icons.inventory_2_outlined, size: 15, color: scheme.primary),
            const SizedBox(width: StageSpace.xs),
            Flexible(
              child: Text(
                missionRewardShort(m),
                key: ValueKey('mission-reward-${m.slot}'),
                style: strong,
              ),
            ),
          ],
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(StageSpace.l, 0, 0, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 36),
            child: Row(
              children: [
                SizedBox(
                  width: MenuBlock.textEdge - StageSpace.l - StageSpace.m,
                  child: Icon(
                    Icons.radio_button_unchecked,
                    size: 22,
                    color: scheme.outline,
                  ),
                ),
                const SizedBox(width: StageSpace.m),
                Expanded(child: goal),
                // The die's picture, not its tapped area, ends where the
                // lines below it do.
                ?die,
                SizedBox(
                  width: die == null
                      ? StageSpace.l
                      : StageSpace.l - (_dieSize - _dieIcon) / 2,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(
              left: MenuBlock.textEdge - StageSpace.l,
              right: StageSpace.l,
            ),
            // All of it is in what the goal says.
            child: ExcludeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [way, const SizedBox(height: 2), terms],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static const _dieSize = 44.0, _dieIcon = 22.0;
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
            leading: const DoneMark(),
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

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../shared/feedback.dart';
import '../../../shared/layout/content_width.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../data/missions_api.dart';
import '../data/stage_calendar_api.dart';
import '../data/wardrobe_api.dart';
import '../data/wardrobe_preferences.dart';
import '../domain/amounts.dart';
import '../domain/stage_runner.dart';
import '../domain/wardrobe_filter.dart';
import 'crate_choice.dart';
import 'crate_opening.dart';
import 'event_crates_card.dart';
import 'ensemble_card.dart';
import 'figure_detail.dart';
import 'gage_card.dart';
import 'gala.dart';
import 'missions_card.dart';
import 'next_drop.dart';
import 'pack_goals_card.dart';
import 'runner/menu_parts.dart' show FitWord, MenuBlock;
import 'stage_runner_art.dart';
import 'stage_runner_fx.dart' show obstacleName;
import 'stage_runner_look.dart';
import 'stage_runner_sound.dart';
import 'unique_figures.dart';
import 'wardrobe_cards.dart';
import 'wardrobe_overview.dart';
import 'wardrobe/wardrobe_collection.dart';
import 'wardrobe/wardrobe_texts.dart';

export 'wardrobe/wardrobe_button.dart';
export 'wardrobe/wardrobe_texts.dart';

part 'wardrobe/wardrobe_crates.dart';
part 'wardrobe/wardrobe_item_sheet.dart';
part 'wardrobe/wardrobe_progress.dart';

/// Opens the wardrobe; [onChanged] gets every new state of it.
/// [initialTab]: 0 Sammlung, 1 Kisten, 2 Fortschritt.
Future<void> openWardrobe(
  BuildContext context,
  AppController controller, {
  Wardrobe? wardrobe,
  RunnerArt? dressed,
  required RunnerSound sound,
  ValueChanged<Wardrobe>? onChanged,
  int initialTab = 0,
}) => openPage<void>(
  context,
  WardrobeScreen(
    controller: controller,
    initial: wardrobe,
    dressed: dressed,
    sound: sound,
    onChanged: onChanged,
    initialTab: initialTab,
  ),
);

final _number = NumberFormat.decimalPattern('de');

/// Calls [onEntered] once, the frame after the page's route has come in. A
/// widget of its own: reading the route ties this to every change of it (a
/// page pushed on top), and this widget alone rebuilds then, not the page.
class _AfterEntrance extends StatefulWidget {
  const _AfterEntrance({required this.onEntered, required this.child});
  final VoidCallback onEntered;
  final Widget child;

  @override
  State<_AfterEntrance> createState() => _AfterEntranceState();
}

class _AfterEntranceState extends State<_AfterEntrance> {
  Animation<double>? _entrance;

  @override
  void initState() {
    super.initState();
    // After the first frame: a pushed route's first frame is built offstage
    // for its heroes, and until then its animation reads as complete.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final entrance = ModalRoute.of(context)?.animation;
      if (entrance == null || entrance.isCompleted) {
        widget.onEntered();
      } else {
        _entrance = entrance..addStatusListener(_changed);
      }
    });
  }

  void _changed(AnimationStatus status) {
    if (!status.isCompleted) return;
    _entrance?.removeStatusListener(_changed);
    _entrance = null;
    WidgetsBinding.instance.endOfFrame.then((_) {
      if (mounted) widget.onEntered();
    });
  }

  @override
  void dispose() {
    _entrance?.removeStatusListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// "Garderobe" of the stage runner: the collection by kind with what is
/// worn, the crates to open, and how far everything is.
class WardrobeScreen extends StatefulWidget {
  const WardrobeScreen({
    super.key,
    required this.controller,
    required this.sound,
    this.initial,
    this.dressed,
    this.onChanged,
    this.initialTab = 0,
  });
  final AppController controller;
  final RunnerSound sound;

  /// What is known already (the game's wardrobe): on the default tab the page
  /// is there at once and the refresh waits until it has come in.
  final Wardrobe? initial;

  /// The art in the costume of [initial], if the game has it.
  final RunnerArt? dressed;

  /// Told about every new state, e.g. so the game wears the new costume.
  final ValueChanged<Wardrobe>? onChanged;

  /// The tab shown first: 0 Sammlung, 1 Kisten, 2 Fortschritt.
  final int initialTab;

  @override
  State<WardrobeScreen> createState() => _WardrobeScreenState();
}

class _WardrobeScreenState extends State<WardrobeScreen> {
  late Wardrobe? _wardrobe = widget.initial;
  RunnerArt? _base = RunnerArt.loaded;
  late RunnerArt? _dressed = widget.dressed;

  /// The costume of [_dressed], as [outfitOf] says; null for none yet.
  late String? _outfit = widget.dressed == null || widget.initial == null
      ? null
      : outfitOf(widget.initial!);
  String? _error;
  bool _loading = false,
      _busy = false,
      _celebrating = false,
      _celebratingUnique = false;
  TabController? _tabs;

  /// Items newly obtained (or upgraded to shine) during this wardrobe session.
  final Set<String> _newIds = <String>{};

  /// What the collection shows; changing it rebuilds only that tab's cards.
  final _filter = ValueNotifier(const WardrobeFilter());
  final _groups = WardrobePreferences();
  final ExpansibleController _missionsController = ExpansibleController();
  final GlobalKey _missionsSectionKey = GlobalKey();

  Wardrobe? _overviewFor;
  bool _overviewUnique = false;
  WardrobeOverview? _cachedOverview;

  WardrobeOverview _overviewOf(Wardrobe w) {
    final u = _unique;
    if (!identical(_overviewFor, w) ||
        _overviewUnique != u ||
        _cachedOverview == null) {
      _overviewFor = w;
      _overviewUnique = u;
      _cachedOverview = WardrobeOverview.of(w, unique: u);
    }
    return _cachedOverview!;
  }

  bool get _waitForEntrance => widget.initial != null && widget.initialTab == 0;

  AppController get controller => widget.controller;
  bool get _dupes => dupesAvailable(controller);
  bool get _ensemble => ensembleAvailable(controller);
  bool get _bonus => dailyBonusAvailable(controller);
  bool get _missions => missionsAvailable(controller);
  bool get _eventCrates => eventCratesAvailable(controller);
  bool get _gala => monthlyGalaAvailable(controller);
  bool get _weekly => weeklyRewardsAvailable(controller);
  bool get _gageCrates => gageCratesAvailable(controller);
  bool get _packs => packGoalsAvailable(controller);
  bool get _unique => uniqueFiguresAvailable(controller);
  bool get _targets => crateTargetsAvailable(controller);

  int get _waitingCrates => switch (_wardrobe) {
    final w? => waitingCrates(controller, w),
    null => 0,
  };

  @override
  void initState() {
    super.initState();
    if (!_waitForEntrance) _start();
  }

  @override
  void dispose() {
    _filter.dispose();
    _groups.dispose();
    _missionsController.dispose();
    super.dispose();
  }

  void _start() {
    _load();
    if (_base == null) {
      RunnerArt.load().then((art) {
        if (!mounted || art == null) return;
        setState(() => _base = art);
        _dress();
      });
    } else {
      _dress();
    }
  }

  /// Loads the wardrobe; false when none came.
  Future<bool> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final w = await loadWardrobe(controller);
      if (!mounted) return false;
      _update(w, recordNew: _wardrobe != null);
      _celebrate(w);
      return true;
    } catch (e) {
      if (mounted) setState(() => _error = userMessage(e));
      return false;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// The art in the worn costume, for the obstacles in the statistics; only
  /// if it changed.
  Future<void> _dress() async {
    final base = _base, w = _wardrobe;
    if (base == null || w == null || outfitOf(w) == _outfit) return;
    final dressed = await dressArt(base, w, controller);
    if (mounted && identical(w, _wardrobe)) {
      setState(() => _dressed = dressed);
      _outfit = dressedOutfit(w);
    }
  }

  void _update(Wardrobe w, {bool recordNew = false}) {
    final prev = _wardrobe;
    if (recordNew && prev != null) {
      for (final id in w.owned) {
        if (!prev.owned.contains(id) && w.catalog.item(id) != null) {
          _newIds.add(id);
        }
      }
      for (final id in w.shiny) {
        if (!prev.shiny.contains(id) && w.catalog.item(id) != null) {
          _newIds.add(id);
        }
      }
    }
    _newIds.removeWhere(
      (id) => !w.owned.contains(id) || w.catalog.item(id) == null,
    );
    _seenAll();
    setState(() => _wardrobe = w);
    widget.onChanged?.call(w);
    _dress();
  }

  void _markSeen(String id) {
    if (_newIds.remove(id)) setState(_seenAll);
  }

  /// Without anything new there is nothing to narrow the collection to.
  void _seenAll() {
    if (_newIds.isEmpty && _filter.value.newOnly) {
      _filter.value = _filter.value.copyWith(newOnly: false);
    }
  }

  /// Shows the part of the collection [filter] leaves.
  void _showCollection(WardrobeFilter filter) {
    _filter.value = filter;
    _tabs?.animateTo(0);
  }

  Future<void> _open({
    bool ensemble = false,
    bool mission = false,
    bool gala = false,
    bool weekly = false,
    bool gage = false,
    EventCrate? event,
    PackGoal? packGoal,
    CrateTarget? target,
  }) async {
    final w = _wardrobe;
    if (w == null) return;
    final next = await showCrateOpening(
      context,
      controller: controller,
      wardrobe: w,
      sound: widget.sound,
      art: _base,
      ensemble: ensemble,
      mission: mission,
      gala: gala,
      weekly: weekly,
      gage: gage,
      event: event != null,
      eventCrate: event,
      packGoal: packGoal,
      target: target,
      // The next crate of the own runs is chosen again.
      chooseTarget: target == null
          ? null
          : (w) => chooseCrateTarget(
              context,
              controller: controller,
              wardrobe: w,
              art: _base,
            ),
    );
    if (next != null && mounted) {
      _update(next, recordNew: true);
      await _celebrateUnique(next);
    }
  }

  /// A reached milestone not celebrated yet: once, when the wardrobe opens;
  /// then the unique figures unlocked meanwhile.
  Future<void> _celebrate(Wardrobe w) async {
    await _celebrateEnsemble(w);
    final now = _wardrobe;
    if (mounted && now != null) await _celebrateUnique(now);
  }

  /// A unique figure unlocked and not celebrated yet: once, like an
  /// ensemble goal, right when it comes (from a crate, trade or purchase)
  /// or when the wardrobe opens.
  Future<void> _celebrateUnique(Wardrobe w) async {
    final unseen = w.uniqueFigures?.unseen ?? const <String>[];
    if (!_unique || unseen.isEmpty || _celebratingUnique || !mounted) return;
    final items = [for (final id in unseen) ?w.catalog.item(id)];
    if (items.isEmpty) return;
    _celebratingUnique = true;
    widget.sound.play(RunnerSfx.jackpot);
    final wear = await showDialog<bool>(
      context: context,
      builder: (context) => UniqueCelebration(
        items: items,
        wardrobe: w,
        controller: controller,
        art: _base,
      ),
    );
    try {
      final next = await markUniqueSeen(controller, unseen);
      if (mounted) _update(next);
    } catch (_) {
      // Shown again next time.
    } finally {
      _celebratingUnique = false;
    }
    if (wear == true && mounted) await _wear(items.last);
  }

  Future<void> _celebrateEnsemble(Wardrobe w) async {
    final e = w.ensemble;
    if (!_ensemble || e == null || e.unseen.isEmpty || _celebrating) return;
    _celebrating = true;
    widget.sound.play(RunnerSfx.jackpot);
    final reached = [for (final km in e.unseen) ?e.milestone(km)];
    final open = await showDialog<bool>(
      context: context,
      builder: (context) => EnsembleCelebration(
        reached: reached,
        wardrobe: w,
        controller: controller,
        art: _base,
      ),
    );
    try {
      final next = await markEnsembleSeen(controller, e.unseen.last);
      if (mounted) _update(next);
    } catch (_) {
      // Shown again next time.
    }
    if (open == true && mounted) await _open(ensemble: true);
  }

  /// Wears [item]: every role is a figure of its own (`runnerRoleFigures`),
  /// so there is no role to choose; with older servers the worn role stays.
  Future<void> _wear(WardrobeItem item) async {
    setState(() => _busy = true);
    try {
      final w = await wearItem(controller, item);
      if (!mounted) return;
      _newIds.remove(item.id);
      _update(w);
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
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Picks a random owned item (different from the worn one) for every slot
  /// with at least two owned items.
  Future<void> _randomizeOutfit(Wardrobe w) async {
    final random = Random();
    final picks = <WardrobeItem>[];
    for (final kind in WardrobeKind.values) {
      final owned = [
        for (final i in w.catalog.items)
          if (i.kind == kind && w.owns(i)) i,
      ];
      if (owned.length < 2) continue;
      final wornId = w.worn(kind)?.id;
      final choices = owned.where((i) => i.id != wornId).toList();
      if (choices.isEmpty) continue;
      picks.add(choices[random.nextInt(choices.length)]);
    }
    if (picks.isEmpty) return;
    setState(() => _busy = true);
    try {
      var latest = w;
      for (final pick in picks) {
        latest = await wearItem(controller, pick);
        _newIds.remove(pick.id);
        if (!mounted) return;
      }
      _update(latest);
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              picks.length == 1
                  ? 'Zufällig angelegt: ${picks.single.name}'
                  : 'Zufalls-Outfit angelegt',
            ),
            duration: const Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
          ),
        );
    } catch (e) {
      if (mounted) showProblem(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The missing figures of [play] (a production or [wardrobeTech]).
  void _jumpToMissingPlay(String play) => _showCollection(
    WardrobeFilter(
      play: play,
      ownership: WardrobeOwnership.missing,
      sort: _filter.value.sort,
    ),
  );

  Future<void> _openCalendar() async {
    final w = _wardrobe;
    final cal = w?.stageCalendar ?? stageCalendarNotifier(controller).value;
    if (cal == null) return;
    await openStageCalendar(
      context,
      controller: controller,
      initial: cal,
      wardrobe: w,
      art: _base,
      onRefresh: () async {
        await _load();
        return _wardrobe?.stageCalendar ??
            (stageCalendarAvailable(controller)
                ? await loadStageCalendar(controller)
                : null);
      },
      onOpenMissions: (calendarContext) {
        Navigator.of(calendarContext).pop();
        _missionsController.expand();
        _tabs?.animateTo(1);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final sectionCtx = _missionsSectionKey.currentContext;
          if (mounted && sectionCtx != null) {
            Scrollable.ensureVisible(
              sectionCtx,
              duration: const Duration(milliseconds: 250),
              alignment: 0.1,
            );
          }
        });
      },
      onOpenFigure: (calendarContext, door) async {
        final current = _wardrobe ?? wardrobeNotifier(controller).value;
        final item = door.resolveItem(current);
        if (current == null || item == null) return;
        if (item.kind == WardrobeKind.character && current.owns(item)) {
          await openFigureDetail(
            calendarContext,
            wardrobe: current,
            item: item,
            controller: controller,
            art: _base,
            busy: _busy,
            dupes: _dupes,
            onWear: _wear,
            onMissingTap: (missing) {
              Navigator.pop(calendarContext);
              Navigator.pop(calendarContext);
              _details(missing);
            },
          );
          return;
        }
        Navigator.of(calendarContext).pop();
        if (mounted) _details(item);
      },
      onWardrobeChanged: (next) {
        if (mounted) _update(next);
      },
    );
  }

  Future<bool> _confirm(String title, String text, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Abbrechen'),
            ),
            FilledButton(
              key: const ValueKey('deal-confirm'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _buy(WardrobeItem item, int cost) async {
    final w = _wardrobe!;
    final ok = await _confirm(
      'Gezielt holen?',
      '${item.kind.singular} der Stufe ${w.catalog.rarityOf(item).name} für ${gageText(cost)}. Danach bleiben ${gageText(w.gage - cost)}.',
      'Für ${gageText(cost)} holen',
    );
    if (!ok || !mounted) return;
    await _deal(() => buyItem(controller, item));
  }

  /// A crate for gage: the same choice as a crate of the own runs, then the
  /// confirmation every purchase has, then it opens at once.
  Future<void> _buyCrate(int price) async {
    final w = _wardrobe!;
    CrateTarget? target;
    if (_targets && w.crateTargets.isNotEmpty) {
      target = await chooseCrateTarget(
        context,
        controller: controller,
        wardrobe: w,
        art: _base,
      );
      if (target == null || !mounted) return;
    }
    final ok = await _confirm(
      'Kiste kaufen?',
      '${target?.name ?? 'Eine Kiste'} für ${gageText(price)}. Danach bleiben ${gageText(w.gage - price)}.',
      'Für ${gageText(price)} kaufen',
    );
    if (!ok || !mounted) return;
    await _open(gage: true, target: target);
  }

  /// The Tauschvertrag of [t]: the confirmation, then the trade.
  Future<void> _tradeOffer(TradeOption t) async {
    final w = _wardrobe!;
    final name = _rarity(w, t.to).name;
    final ok = await _confirm(
      'Tauschvertrag unterschreiben?',
      '${gageText(t.cost)} gegen ein zufälliges $name-Teil, das dir noch fehlt. Danach bleiben ${gageText(w.gage - t.cost)}.',
      'Unterschreiben',
    );
    if (!ok || !mounted) return;
    await _deal(() => tradeGage(controller, t.from));
  }

  /// Runs a trade or purchase and shows what it brought.
  Future<void> _deal(Future<GageDeal> Function() run) async {
    setState(() => _busy = true);
    try {
      final deal = await run();
      if (!mounted) return;
      _update(deal.wardrobe, recordNew: true);
      widget.sound.play(RunnerSfx.reveal);
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(deal.outcome.line ?? 'Neu in der Garderobe'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 140,
                height: 175,
                child: WardrobeCard(
                  key: const ValueKey('deal-item'),
                  item: deal.item,
                  wardrobe: deal.wardrobe,
                  controller: controller,
                  art: _base,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                deal.item.name,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (deal.wardrobe.roleOf(deal.item) case final playing?)
                Text(playing.line, textAlign: TextAlign.center),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                _wear(deal.item);
              },
              child: const Text('Anlegen'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Fertig'),
            ),
          ],
        ),
      );
      if (mounted) await _celebrateUnique(deal.wardrobe);
    } catch (e) {
      if (mounted) showProblem(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    // On a phone held sideways the tabs stand in the title's line.
    final low = size.height < 480 && size.width >= 600;
    final page = DefaultTabController(
      length: 3,
      initialIndex: widget.initialTab.clamp(0, 2),
      child: Builder(
        builder: (context) {
          _tabs = DefaultTabController.maybeOf(context);
          final w = _wardrobe;
          return Scaffold(
            appBar: AppBar(
              title: low ? _tabBar(context, scrolls: true) : _title(),
              actions: [
                if (w != null && _dupes) _gageButton(context, w),
                if (w?.stageCalendar case final cal?)
                  IconButton(
                    key: const ValueKey('wardrobe-calendar-action'),
                    tooltip: cal.title,
                    icon: const Icon(Icons.calendar_month_outlined),
                    onPressed: _openCalendar,
                  ),
              ],
              // Room for the countdown line under the title in large text.
              toolbarHeight: low || w?.nextDrop == null
                  ? null
                  : max(
                      kToolbarHeight,
                      MediaQuery.textScalerOf(context).scale(44) + 12,
                    ),
              bottom: low
                  ? null
                  : _tabBar(context, scrolls: StageText.isLarge(context)),
            ),
            body: w == null
                ? _waiting()
                : TabBarView(
                    children: [
                      _collection(w, low: low),
                      // Below the DefaultTabController: the tabs switch to
                      // each other with it.
                      Builder(builder: _rewards),
                      Builder(builder: _numbers),
                    ],
                  ),
          );
        },
      ),
    );
    return _waitForEntrance
        ? _AfterEntrance(onEntered: _start, child: page)
        : page;
  }

  /// While the first wardrobe loads, or when it did not come.
  Widget _waiting() => SingleChildScrollView(
    padding: pagePadding(context),
    child: _loading
        ? const LoadingRows(count: 6)
        : LoadError(
            title: 'Die Garderobe konnte nicht geladen werden.',
            message: _error ?? '',
            onRetry: _load,
          ),
  );

  Widget _collection(Wardrobe w, {required bool low}) => CollectionTab(
    controller: controller,
    wardrobe: w,
    overview: _overviewOf(w),
    art: _base,
    filter: _filter,
    preferences: _groups,
    fresh: _newIds,
    busy: _busy,
    onDetails: _details,
    onWear: _wear,
    onRandomOutfit: () => _randomizeOutfit(w),
    // The title gave its place to the tabs.
    header: low ? _dropLine() : null,
  );

  /// The gage, on every tab; a tap goes to what it buys.
  Widget _gageButton(BuildContext context, Wardrobe w) => TextButton(
    key: const ValueKey('wardrobe-gage-action'),
    onPressed: () => _tabs?.animateTo(1),
    style: TextButton.styleFrom(
      foregroundColor: Theme.of(context).colorScheme.onSurface,
      padding: const EdgeInsets.symmetric(horizontal: StageSpace.m),
    ),
    child: Text(
      gageText(w.gage),
      // The bar does not grow with the text.
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
      style: StageText.button,
      semanticsLabel: '${gageText(w.gage)}, zu den Kisten',
    ),
  );

  TabBar _tabBar(BuildContext context, {required bool scrolls}) {
    Tab tab(String id, String name, int count, String announced) => Tab(
      key: ValueKey('wardrobe-tab-$id'),
      height: StageText.isLarge(context) ? 64 : null,
      child: Semantics(
        label: announced.isEmpty ? name : '$name, $announced',
        excludeSemantics: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Badge.count(
            // Beside the word, not over its last letter.
            offset: const Offset(14, -6),
            count: count,
            isLabelVisible: count > 0,
            child: Text(name),
          ),
        ),
      ),
    );
    final crates = _waitingCrates;
    return TabBar(
      isScrollable: scrolls,
      tabAlignment: scrolls ? TabAlignment.start : TabAlignment.fill,
      dividerHeight: 0,
      tabs: [
        tab('collection', 'Sammlung', _newIds.length, '${_newIds.length} neu'),
        tab('crates', 'Kisten', crates, '$crates wartend'),
        tab('stats', 'Fortschritt', 0, ''),
      ],
    );
  }

  /// "Garderobe", with the countdown to a content drop less than a day away
  /// under it.
  Widget _title() {
    final drop = _dropLine();
    if (drop == null) return const Text('Garderobe');
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [const Text('Garderobe'), drop],
    );
  }

  /// The countdown; at zero a fresh wardrobe brings the new costumes.
  Widget? _dropLine() => switch (_wardrobe?.nextDrop) {
    null => null,
    final drop => NextDropLine(
      drop: drop,
      // Another load under way: asked again in a while.
      onDue: () async => mounted && !_loading && await _load(),
    ),
  };
}

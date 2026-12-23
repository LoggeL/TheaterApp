import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../app/theme/stage_tokens.dart';
import '../../../core/app_controller.dart';
import '../../../core/telemetry/perf_telemetry.dart';
import '../../../shared/feedback.dart';
import '../../../shared/widgets/bottom_action_bar.dart';
import '../data/missions_api.dart' show missionsAvailable;
import '../data/wardrobe_api.dart';
import '../domain/crate_reel.dart';
import 'crate_animation.dart';
import 'crate_choice.dart' show chooseCrateTarget;
import 'crate_painters.dart';
import 'event_crates_card.dart';
import 'stage_runner_art.dart';
import 'stage_runner_look.dart';
import 'stage_runner_sound.dart';
import 'wardrobe_cards.dart';

final _crateNumber = NumberFormat.decimalPattern('de');

/// Opens a costume crate with the reel animation; returns the wardrobe as
/// it is afterwards (null if nothing changed).
Future<Wardrobe?> showCrateOpening(
  BuildContext context, {
  required AppController controller,
  required Wardrobe wardrobe,
  required RunnerSound sound,
  RunnerArt? art,
  bool ensemble = false,
  bool mission = false,
  bool event = false,
  bool gala = false,
  bool weekly = false,
  bool gage = false,
  EventCrate? eventCrate,
  PackGoal? packGoal,
  CrateTarget? target,
  Future<CrateTarget?> Function(Wardrobe wardrobe)? chooseTarget,
}) {
  // Opaque: the wardrobe below would otherwise be painted in every frame of
  // the animation, hidden behind the dark stage.
  final route = PageRouteBuilder<Wardrobe>(
    pageBuilder: (context, _, _) => CrateOpeningPage(
      controller: controller,
      wardrobe: wardrobe,
      sound: sound,
      art: art,
      ensemble: ensemble,
      mission: mission,
      event: event,
      gala: gala,
      weekly: weekly,
      gage: gage,
      eventCrate: eventCrate,
      packGoal: packGoal,
      target: target,
      chooseTarget: chooseTarget,
      paintsStage: false,
    ),
    transitionsBuilder: (context, animation, _, child) =>
        _StageFade(animation: animation, child: child),
  );
  PerfTelemetry.nameRouteAs(route, 'CrateOpening');
  return Navigator.of(context).push(route);
}

/// The stage goes dark (and light again) behind the page: a coloured area
/// whose colour changes, instead of a layer that is faded as a whole.
class _StageFade extends StatelessWidget {
  const _StageFade({required this.animation, required this.child});
  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (context, child) => ColoredBox(
      color: crateStage.withValues(
        alpha: Curves.easeOutCubic.transform(animation.value),
      ),
      // On the way out only the stage is left to fade.
      child: Offstage(
        offstage: animation.status == AnimationStatus.reverse,
        child: child,
      ),
    ),
  );
}

enum _Phase { opening, unboxing, spinning, revealed, failed }

/// The unboxing: a short shake of the crate while the server draws, then the
/// reel runs fast and brakes long, ticking at every card, and stops on the
/// won item, which shines in its rarity colour. A tap skips to the end.
class CrateOpeningPage extends StatefulWidget {
  const CrateOpeningPage({
    super.key,
    required this.controller,
    required this.wardrobe,
    required this.sound,
    this.art,
    this.open,
    this.random,
    this.ensemble = false,
    this.mission = false,
    this.event = false,
    this.gala = false,
    this.weekly = false,
    this.gage = false,
    this.eventCrate,
    this.packGoal,
    this.target,
    this.chooseTarget,
    this.paintsStage = true,
  });
  final AppController controller;

  /// Paints the dark stage below itself; the route of [showCrateOpening]
  /// does so instead, because there it fades in and out.
  final bool paintsStage;

  /// A crate of the own runs aimed at a play or the Technik-Kiste, or the
  /// Zufallskiste (`runnerCrateTargets`): it opens with its own animation.
  /// Null: the plain crate of older servers and the other crate kinds.
  final CrateTarget? target;

  /// Asks for the target of the next crate ("Nächste Kiste").
  final Future<CrateTarget?> Function(Wardrobe wardrobe)? chooseTarget;
  final Wardrobe wardrobe;
  final RunnerSound sound;
  final RunnerArt? art;

  /// An Ensemble-Kiste instead of a crate of the own metres.
  final bool ensemble;

  /// A Missionskiste (all three Tagesmissionen of a day).
  final bool mission;

  /// A Termin-Kiste: [eventCrate] if one was chosen, else the earliest.
  final bool event;
  final EventCrate? eventCrate;

  /// A Gala-Kiste of the Monatsgala, the earliest waiting.
  final bool gala;

  /// A Wochenkiste of the Wochenprobe, the earliest waiting.
  final bool weekly;

  /// A crate bought with gage: each one is paid and confirmed on its own, so
  /// it offers no "Nächste Kiste".
  final bool gage;

  /// A contributor reward restricted to this release's skin set.
  final PackGoal? packGoal;

  /// Replaces the server call in tests.
  @visibleForTesting
  final Future<CrateOpening> Function()? open;

  /// Fixes where on the card the reel stops, in tests.
  @visibleForTesting
  final Random? random;

  @override
  State<CrateOpeningPage> createState() => _CrateOpeningPageState();
}

class _CrateOpeningPageState extends State<CrateOpeningPage>
    with TickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);

  /// The light behind the won card: one round, then it stands still.
  late final AnimationController _glow = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );
  late final AnimationController _pop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  late final CurvedAnimation _elasticPop = CurvedAnimation(
    parent: _pop,
    curve: Curves.elasticOut,
  );
  late final CurvedAnimation _easeOutBackPop = CurvedAnimation(
    parent: _pop,
    curve: Curves.easeOutBack,
  );
  final _position = ValueNotifier<double>(0);
  _Phase _phase = _Phase.opening;
  CrateOpening? _result;
  CrateReel? _reel;

  /// The reel's pictures, held while the crate is open: the shared cache
  /// may drop them meanwhile, the reel must not.
  final _pictures = <String, ui.Image>{};
  late Wardrobe _wardrobe = widget.wardrobe;

  /// The crate source currently opening; may advance to another waiting
  /// category once this one runs out.
  late bool _ensemble = widget.ensemble;
  late bool _mission = widget.mission;
  late bool _event = widget.event;
  late bool _gala = widget.gala;
  late bool _weekly = widget.weekly;
  late bool _gage = widget.gage;

  /// The Termin-Kiste to open; after the first one "Nächste Kiste" takes the
  /// earliest waiting.
  late EventCrate? _eventCrate = widget.eventCrate;

  /// The Set-Kiste's pack goal, if opening from one.
  late PackGoal? _packGoal = widget.packGoal;

  /// The target of the crate opening now; "Nächste Kiste" may choose another.
  late CrateTarget? _target = _own ? widget.target : null;

  /// True after chaining from another category into own crates with target
  /// selection, so subsequent own crates can repeat or re-pick a target even
  /// when the original caller omitted [widget.chooseTarget].
  bool _chainedTargetChoice = false;

  /// Remembered on this device: skip unboxing & reel and show the reveal at
  /// once.
  static const _fastOpenKey = 'stageRunner.fastCrateOpen';
  bool _fastOpen = false;
  bool _fastOpenTouched = false;

  /// The crate with a look of its own: it opens its own way before the reel.
  /// A Set-Kiste borrows the look of its play's crate (a set named like the
  /// play, e.g. „Eine höllische Herausforderung“), if that has one.
  CrateTarget? get _look =>
      _target ??
      (_gala
          ? _wardrobe.gala.crate
          : _weekly
          ? _wardrobe.weekly.crate
          : _packGoal != null
          ? _wardrobe.crateTargets
                .where(
                  (t) =>
                      t.kind == CrateTargetKind.play &&
                      (t.play ?? t.name) == _packGoal!.name &&
                      t.image != null,
                )
                .firstOrNull
          : null);

  // Keep the key after a failed reply: retrying must return this opening,
  // even if the server already consumed its crate before the connection failed.
  String _openingKey = crateKey();

  /// An opening that waits for its crate's animation before the reel.
  CrateOpening? _pending;

  bool get _own =>
      !_ensemble &&
      !_mission &&
      !_event &&
      !_gala &&
      !_weekly &&
      _packGoal == null;
  bool _changed = false, _wearing = false;
  String? _error;
  int _card = 0;
  Duration _lastTick = Duration.zero;
  double _skipTo = -1;

  @override
  void initState() {
    super.initState();
    unawaited(_loadFastOpen());
    _start();
  }

  Future<void> _loadFastOpen() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final fast = prefs.getBool(_fastOpenKey);
      if (!mounted || _fastOpenTouched || fast != true) return;
      setState(() => _fastOpen = true);
      if (_phase == _Phase.unboxing && _pending != null) {
        _revealInstant(_pending!);
      } else if (_phase == _Phase.spinning && _reel != null) {
        _skipTo = _reel!.duration;
      }
    } catch (_) {
      // Storage may be unavailable; defaults to animated opening.
    }
  }

  void _toggleFastOpen() {
    _fastOpenTouched = true;
    final next = !_fastOpen;
    setState(() => _fastOpen = next);
    unawaited(
      SharedPreferences.getInstance()
          .then((prefs) => prefs.setBool(_fastOpenKey, next))
          .catchError((Object _) => false),
    );
    if (next) _skip();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _elasticPop.dispose();
    _easeOutBackPop.dispose();
    _glow.dispose();
    _pop.dispose();
    _position.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    // The previous reveal is no longer visible while the next crate loads
    // or rolls. A failed request must also leave no reveal ticker running.
    _glow.stop();
    _pop.stop();
    setState(() {
      _phase = _Phase.opening;
      _error = null;
      _result = null;
      _reel = null;
      _pictures.clear();
      _position.value = 0;
    });
    widget.sound.prepare();
    try {
      final opening =
          await (widget.open ??
              () => openCrate(
                widget.controller,
                key: _openingKey,
                dupes: dupesAvailable(widget.controller),
                ensemble: _ensemble,
                mission: _mission,
                event: _event,
                gala: _gala,
                weekly: _weekly,
                gage: _gage,
                eventId: _eventCrate?.eventId,
                target: _target?.id,
                packId: _packGoal?.releaseId,
              ))();
      await _loadReel(opening);
      if (!mounted) return;
      _wardrobe = opening.wardrobe;
      _changed = true;
      _eventCrate = null;
      if (_fastOpen) {
        _revealInstant(opening);
        return;
      }
      if (_look != null) {
        // The crate opens its own way first, then the reel runs.
        widget.sound.play(RunnerSfx.whoosh);
        setState(() {
          _pending = opening;
          _phase = _Phase.unboxing;
        });
        return;
      }
      _spin(opening);
    } catch (e) {
      if (mounted) {
        setState(() {
          _phase = _Phase.failed;
          _error = userMessage(e);
        });
      }
    }
  }

  /// The pictures of the reel. Around the winner it comes to rest and is
  /// looked at: only those (and the large won card) are waited for, a moment
  /// at most on a slow connection. The others follow as they come: they fly
  /// past, and all of them at once are a burst the connection handles well,
  /// but a slow one should not hold up the crate.
  Future<void> _loadReel(CrateOpening opening) {
    final reel = opening.reel, winner = opening.winnerIndex;
    final asked = <String>{};
    Future<void>? card(WardrobeItem item, {bool Function()? shown}) {
      final path = item.thumb ?? item.portrait;
      if (path == null || !asked.add(path)) return null;
      final load = item.thumb != null
          ? WardrobePictures.load(widget.controller, path, shown: shown)
          : WardrobePictures.loadPortrait(
              widget.controller,
              path,
              shown: shown,
            );
      return load.then((image) {
        if (image != null) _pictures[path] = image;
      });
    }

    final waited = [
      for (
        var i = max(0, winner - 4);
        i <= min(reel.length - 1, winner + 4);
        i++
      )
        ?card(reel[i]),
      loadLargeArt(widget.controller, opening.item),
    ];
    for (final item in reel) {
      card(item, shown: () => false);
    }
    return Future.wait(
      waited,
    ).timeout(const Duration(milliseconds: 1500), onTimeout: () => []);
  }

  /// The reel of [opening], after its crate opened (or at once).
  void _spin(CrateOpening opening) {
    if (!mounted || _phase == _Phase.spinning || _phase == _Phase.revealed) {
      return;
    }
    _pending = null;
    final quick = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    setState(() {
      _result = opening;
      _reel = CrateReel(
        winner: opening.winnerIndex,
        duration: quick ? 2.2 : 6.4,
        random: widget.random,
      );
      _phase = _Phase.spinning;
      _card = 0;
      _skipTo = -1;
    });
    _lastTick = Duration.zero;
    _ticker
      ..stop()
      ..start();
  }

  /// Jumps directly to the revealed item (skipping both unboxing and reel).
  void _revealInstant(CrateOpening opening) {
    if (!mounted || _phase == _Phase.revealed) return;
    _pending = null;
    final reel = CrateReel(
      winner: opening.winnerIndex,
      duration: 6.4,
      random: widget.random,
    );
    _ticker.stop();
    _result = opening;
    _reel = reel;
    _card = opening.winnerIndex;
    _skipTo = reel.duration;
    _position.value = reel.stop;
    _reveal();
  }

  bool get _hasTargetChoice =>
      widget.chooseTarget != null || _chainedTargetChoice;

  Future<CrateTarget?> _chooseTarget(Wardrobe w) => widget.chooseTarget != null
      ? widget.chooseTarget!(w)
      : chooseCrateTarget(
          context,
          controller: widget.controller,
          wardrobe: w,
          art: widget.art,
        );

  /// "Nächste Kiste": with a choice the target is asked again unless
  /// [sameTarget] repeats the current target directly.
  Future<void> _next({bool sameTarget = false}) async {
    if (_own && _target != null) {
      if (sameTarget) {
        _target = _wardrobe.crateTarget(_target!.id) ?? _target;
      } else if (_hasTargetChoice) {
        final next = await _chooseTarget(_wardrobe);
        if (next == null || !mounted) return;
        _target = next;
      }
    }
    _openingKey = crateKey();
    await _start();
  }

  void _resetSource() {
    _ensemble = false;
    _mission = false;
    _event = false;
    _gala = false;
    _weekly = false;
    _gage = false;
    _eventCrate = null;
    _packGoal = null;
    _target = null;
    _chainedTargetChoice = false;
  }

  /// Next waiting crate from another category once the current one is empty.
  ({String label, Future<void> Function() open})? _nextCategory() {
    final w = _wardrobe;
    final p = w.progress;
    final c = widget.controller;
    String withCount(String name, int n) =>
        n > 1 ? 'Nächste: $name ($n)' : 'Nächste: $name';
    if (!_own && p.crates > 0 && (p.dupes || !p.complete)) {
      return (
        label: withCount('Kostümkiste', p.crates),
        open: () async {
          CrateTarget? chosen;
          var usedChoice = false;
          if (crateTargetsAvailable(c) && w.crateTargets.isNotEmpty) {
            chosen = await _chooseTarget(w);
            if (chosen == null || !mounted) return;
            usedChoice = true;
          }
          _resetSource();
          _target = chosen;
          _chainedTargetChoice = usedChoice;
          _openingKey = crateKey();
          await _start();
        },
      );
    }
    if (!_mission && missionsAvailable(c) && p.missionCrates > 0) {
      return (
        label: withCount('Missionskiste', p.missionCrates),
        open: () async {
          _resetSource();
          _mission = true;
          _openingKey = crateKey();
          await _start();
        },
      );
    }
    final ensembleLeft = w.ensemble?.crates ?? 0;
    if (!_ensemble && ensembleAvailable(c) && ensembleLeft > 0) {
      return (
        label: withCount('Ensemble-Kiste', ensembleLeft),
        open: () async {
          _resetSource();
          _ensemble = true;
          _openingKey = crateKey();
          await _start();
        },
      );
    }
    if (!_event && eventCratesAvailable(c) && w.eventCrates.isNotEmpty) {
      final first = w.eventCrates.first;
      return (
        label: withCount('Termin-Kiste', w.eventCrates.length),
        open: () async {
          _resetSource();
          _event = true;
          _eventCrate = first;
          _openingKey = crateKey();
          await _start();
        },
      );
    }
    if (!_gala && monthlyGalaAvailable(c) && w.gala.crates > 0) {
      return (
        label: withCount('Gala-Kiste', w.gala.crates),
        open: () async {
          _resetSource();
          _gala = true;
          _openingKey = crateKey();
          await _start();
        },
      );
    }
    if (!_weekly && weeklyRewardsAvailable(c) && w.weekly.crates > 0) {
      return (
        label: withCount('Wochenkiste', w.weekly.crates),
        open: () async {
          _resetSource();
          _weekly = true;
          _openingKey = crateKey();
          await _start();
        },
      );
    }
    if (packGoalsAvailable(c)) {
      final other = w.packGoals
          .where((g) => g.crates > 0 && g.releaseId != _packGoal?.releaseId)
          .firstOrNull;
      if (other != null) {
        return (
          label: withCount('Set-Kiste · ${other.name}', other.crates),
          open: () async {
            _resetSource();
            _packGoal = other;
            _openingKey = crateKey();
            await _start();
          },
        );
      }
    }
    return null;
  }

  /// Contextual progress pills shown below the outcome in [_revealView].
  List<({IconData icon, String text, bool highlight})> _revealContext(
    CrateOpening result,
  ) {
    final chips = <({IconData icon, String text, bool highlight})>[];
    final outcome = result.outcome;
    final w = _wardrobe;
    if (outcome.type == 'gage') {
      chips.add((
        icon: Icons.payments_outlined,
        text: 'Kontostand: ${_crateNumber.format(w.gage)} Gage',
        highlight: false,
      ));
      final offers = <({int price, String label})>[
        if (gageCratesAvailable(widget.controller))
          if (w.catalog.dupes.crateGage case final price?)
            (price: price, label: 'Kostümkiste'),
        for (final t in w.trades)
          (
            price: t.cost,
            label: 'Tauschvertrag (${w.catalog.rarity(t.to)?.name ?? t.to})',
          ),
      ]..sort((a, b) => a.price.compareTo(b.price));
      if (offers.isNotEmpty) {
        final affordable = offers.where((o) => o.price <= w.gage).toList();
        if (affordable.isNotEmpty) {
          chips.add((
            icon: Icons.check_circle_outline,
            text: 'Reicht für ${affordable.last.label}',
            highlight: true,
          ));
        } else {
          final next = offers.first;
          chips.add((
            icon: Icons.savings_outlined,
            text:
                'Noch ${_crateNumber.format(next.price - w.gage)} Gage bis ${next.label}',
            highlight: false,
          ));
        }
      }
      return chips;
    }
    if (outcome.type == 'new' ||
        outcome.type == 'shine' ||
        outcome.type == 'variant') {
      if (_target case final target?) {
        final updated = w.crateTarget(target.id);
        if (updated != null && updated.total > 0) {
          chips.add((
            icon: updated.complete
                ? Icons.check_circle_outline
                : Icons.inventory_2_outlined,
            text: updated.complete
                ? '${updated.title}: ${updated.owned}/${updated.total} · komplett!'
                : '${updated.title}: ${updated.owned}/${updated.total}',
            highlight: updated.complete,
          ));
        }
      }
      if (w.collectible > 0 && _target?.isRandom != true) {
        chips.add((
          icon: Icons.style_outlined,
          text: 'Sammlung: ${w.collected}/${w.collectible}',
          highlight: w.collected >= w.collectible,
        ));
      }
      final item = result.item;
      final uniques = w.uniqueFigures?.plays;
      if (uniques != null && uniques.isNotEmpty) {
        final isTech =
            item.kind == WardrobeKind.character &&
            (item.role?.isFunction ?? false);
        final play = item.role?.play;
        final match = uniques.where((u) {
          if (isTech) return u.allTechnicians;
          if (play == null) return false;
          return !u.allTechnicians &&
              !u.itemSet &&
              (u.play == play || u.parts.any((part) => part.play == play));
        }).firstOrNull;
        if (match != null && match.total > 0) {
          final missing = max(0, match.total - match.have);
          chips.add((
            icon: Icons.auto_awesome,
            text: match.unlocked
                ? 'Unique freigeschaltet: ${match.name}!'
                : missing == 1
                ? 'Noch 1 Figur bis Unique (${match.production})'
                : 'Unique (${match.production}): ${match.have}/${match.total}',
            highlight: match.unlocked || missing == 1,
          ));
        }
      }
    }
    return chips;
  }

  Widget _fastOpenToggle() => TextButton.icon(
    key: const ValueKey('crate-fast-open'),
    onPressed: _toggleFastOpen,
    style: TextButton.styleFrom(
      foregroundColor: _fastOpen ? const Color(0xFFFFD86B) : Colors.white70,
      minimumSize: const Size(48, 48),
    ),
    icon: Icon(_fastOpen ? Icons.bolt : Icons.bolt_outlined, size: 18),
    label: Text(_fastOpen ? 'Schnell öffnen: An' : 'Schnell öffnen'),
  );

  void _tick(Duration elapsed) {
    final reel = _reel;
    if (reel == null) return;
    var t = elapsed.inMicroseconds / 1e6;
    if (_skipTo >= 0) t = _skipTo;
    _position.value = reel.position(t);
    final card = reel.cardAt(t);
    if (card != _card) {
      _card = card;
      // One tick per card, but never closer than 35 ms: at full speed the
      // cards pass faster than a click can sound.
      if (_skipTo < 0 &&
          elapsed - _lastTick >= const Duration(milliseconds: 35)) {
        _lastTick = elapsed;
        widget.sound.play(RunnerSfx.tick);
      }
    }
    if (reel.done(t)) {
      _ticker.stop();
      _reveal();
    }
  }

  /// A new shine: its own, bigger reveal.
  bool get _shine => _result?.outcome.shineNew ?? false;

  bool get _jackpot {
    final item = _result?.item;
    if (item == null) return false;
    if (_shine) return true;
    final rarities = _wardrobe.catalog.rarities;
    return rarities.isNotEmpty &&
        _wardrobe.catalog.rarityOf(item).id == rarities.last.id;
  }

  void _reveal() {
    widget.sound.play(_jackpot ? RunnerSfx.jackpot : RunnerSfx.reveal);
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    setState(() => _phase = _Phase.revealed);
    if (reduced) {
      _pop.value = 1;
      _glow.value = 1;
    } else {
      _pop.forward(from: 0);
      _glow.forward(from: 0);
    }
  }

  void _skip() {
    if (_phase == _Phase.unboxing && _pending != null) {
      _revealInstant(_pending!);
      return;
    }
    if (_phase == _Phase.spinning && _reel != null) {
      _skipTo = _reel!.duration;
    }
  }

  Future<void> _wear(WardrobeItem item, [WardrobeVariant? role]) async {
    setState(() => _wearing = true);
    try {
      final next = await wearItem(widget.controller, item, variant: role);
      if (mounted) setState(() => _wardrobe = next);
    } catch (e) {
      if (mounted) showProblem(context, e);
    } finally {
      if (mounted) setState(() => _wearing = false);
    }
  }

  void _close() => Navigator.of(context).pop(_changed ? _wardrobe : null);

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _phase != _Phase.spinning && _phase != _Phase.unboxing,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _skip();
    },
    // The stage is dark whatever the app's theme is.
    child: Theme(
      data: StageTheme.build(Brightness.dark),
      child: Builder(
        builder: (context) => Scaffold(
          backgroundColor: widget.paintsStage ? crateStage : Colors.transparent,
          body: _phase == _Phase.revealed
              ? _revealView(context, _result!)
              : SafeArea(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _skip,
                    child: switch (_phase) {
                      _Phase.opening when _look != null => _unboxing(
                        context,
                        false,
                      ),
                      _Phase.unboxing => _unboxing(context, true),
                      _Phase.opening => _opening(context),
                      _Phase.failed => _failed(context),
                      _ => _stage(context),
                    },
                  ),
                ),
        ),
      ),
    ),
  );

  Widget _opening(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(StageSpace.l),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ShakingCrate(vsync: this),
          const SizedBox(height: 24),
          Text(
            _packGoal != null
                ? 'Die Set-Kiste geht auf …'
                : _gala
                ? 'Die Gala-Kiste geht auf …'
                : _weekly
                ? 'Die Wochenkiste geht auf …'
                : _event
                ? 'Die Termin-Kiste geht auf …'
                : _mission
                ? 'Die Missionskiste geht auf …'
                : _ensemble
                ? 'Die Ensemble-Kiste geht auf …'
                : 'Die Kostümkiste geht auf …',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70, fontSize: 16),
          ),
          const SizedBox(height: 16),
          _fastOpenToggle(),
        ],
      ),
    ),
  );

  /// A crate of the own runs in its own look: wobbling while the server
  /// draws, then [opening] it its own way (see [CrateMotion]).
  Widget _unboxing(BuildContext context, bool opening) {
    final target = _look!;
    final quick = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final size = min(220.0, MediaQuery.sizeOf(context).shortestSide * .5);
    return Column(
      children: [
        Expanded(
          child: Container(
            // As wide as the page, or everything would stand on its left.
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: StageSpace.l),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Lying down with large text the crate makes room.
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: CrateUnboxing(
                      key: ValueKey('crate-unboxing-${target.id}'),
                      target: target,
                      controller: widget.controller,
                      art: widget.art,
                      opening: opening,
                      quick: quick,
                      size: size,
                      onOpened: () {
                        if (_pending case final pending?) _spin(pending);
                      },
                    ),
                  ),
                ),
                Text(
                  _packGoal != null
                      ? 'Die Set-Kiste geht auf …'
                      : '${_crateName(target)} geht auf …',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 16),
                ),
              ],
            ),
          ),
        ),
        // Its room is kept while the server draws: nothing moves then.
        Visibility(
          visible: opening,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: _skipHint,
        ),
        _fastOpenToggle(),
        const SizedBox(height: StageSpace.s),
      ],
    );
  }

  static const _skipHint = Padding(
    padding: EdgeInsets.symmetric(horizontal: StageSpace.l),
    child: Text(
      'Antippen zum Überspringen',
      key: ValueKey('crate-skip-hint'),
      textAlign: TextAlign.center,
      style: TextStyle(color: Colors.white60),
    ),
  );

  /// "Die Zufallskiste", "Die Technik-Kiste", "Die Kiste „Creepshow“".
  static String _crateName(CrateTarget t) => t.kind == CrateTargetKind.play
      ? 'Die Kiste „${t.name}“'
      : 'Die ${t.name}';

  Widget _failed(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.inventory_2_outlined,
            color: Colors.white54,
            size: 48,
          ),
          const SizedBox(height: 16),
          Text(
            _error ?? 'Die Kiste klemmt.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 16),
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 12,
            runSpacing: StageSpace.s,
            alignment: WrapAlignment.center,
            children: [
              FilledButton(
                style: _mainButton,
                onPressed: _start,
                child: const Text('Erneut versuchen'),
              ),
              OutlinedButton(onPressed: _close, child: const Text('Schließen')),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _stage(BuildContext context) {
    final result = _result!;
    return Column(
      children: [
        const SizedBox(height: StageSpace.l),
        _stageTitle(
          _packGoal != null
              ? 'Set-Kiste · ${result.outcome.packName ?? _packGoal!.name}'
              : _gala
              ? 'Gala-Kiste'
              : _weekly
              ? 'Wochenkiste'
              : _event
              ? eventCrateTitle(result.outcome.event ?? _eventCrate)
              : _mission
              ? 'Missionskiste'
              : _ensemble
              ? 'Ensemble-Kiste'
              : _target?.title ?? 'Kostümkiste',
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final cardWidth = min(
                (box.maxWidth / 5.2).clamp(92.0, 150.0),
                (box.maxHeight - 40) / 1.25,
              );
              return Center(
                child: SizedBox(
                  height: cardWidth * 1.25 + 40,
                  child: RepaintBoundary(
                    child: CustomPaint(
                      key: const ValueKey('crate-reel'),
                      size: Size.infinite,
                      painter: CrateReelPainter(
                        result.reel,
                        _wardrobe.catalog,
                        widget.art,
                        _position,
                        cardWidth,
                        pictures: _pictures,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        _skipHint,
        _fastOpenToggle(),
        const SizedBox(height: StageSpace.s),
      ],
    );
  }

  Widget _stageTitle(String text) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: StageSpace.l),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: const TextStyle(
        color: Colors.white70,
        fontSize: 15,
        letterSpacing: 1.2,
      ),
    ),
  );

  Widget _revealView(BuildContext context, CrateOpening result) {
    final item = result.item;
    final catalog = _wardrobe.catalog;
    final rarity = catalog.rarityOf(item);
    final shine = _shine;
    final colors = shine ? shineColors : rarityColors(catalog, item);
    final jackpot = _jackpot;
    final outcome = result.outcome;
    final role = outcome.type == 'variant'
        ? item.variants.where((v) => v.id == outcome.variantId).firstOrNull
        : null;
    final worn =
        _wardrobe.worn(item.kind)?.id == item.id &&
        (role == null || _wardrobe.variantOf(item)?.id == role.id);
    final p = _wardrobe.progress;
    final left = _gage
        ? 0
        : _packGoal != null
        ? _wardrobe.packGoal(_packGoal!.releaseId)?.crates ?? 0
        : _gala
        ? _wardrobe.gala.crates
        : _weekly
        ? _wardrobe.weekly.crates
        : _event
        ? _wardrobe.eventCrates.length
        : _mission
        ? p.missionCrates
        : _ensemble
        ? _wardrobe.ensemble?.crates ?? 0
        : p.crates;
    final more =
        left > 0 &&
        (_packGoal != null ||
            _ensemble ||
            _mission ||
            _event ||
            _gala ||
            _weekly ||
            p.dupes ||
            !p.complete);
    final currentTarget = _own && _target != null
        ? _wardrobe.crateTarget(_target!.id) ?? _target
        : null;
    final canRepeatTarget =
        more &&
        currentTarget != null &&
        currentTarget.available &&
        _hasTargetChoice;
    final nextCategory = !_gage && !more ? _nextCategory() : null;
    final contextChips = _revealContext(result);
    final line = outcome.type == 'new' && outcome.shiny
        ? 'Neu – und gleich in Glanz!'
        : outcome.line;
    final label = catalog.labelOf(item);
    // "als Johanna · Anno 1146 2025": the role just won, else the one the
    // card shows.
    final playing = role != null
        ? role.role ?? outcome.variantRole
        : _wardrobe.roleOf(item);
    final media = MediaQuery.sizeOf(context);
    final large = StageText.isLarge(context);
    // Lying down, the card stands beside its text.
    final beside = media.width > media.height && media.height < 560;
    final roomy = media.height >= 700;
    // The buttons that lead nowhere new, above the bar; where there is little
    // room they scroll along with the text.
    final again = [
      if (canRepeatTarget)
        TextButton.icon(
          key: const ValueKey('crate-next-same'),
          onPressed: () => _next(sameTarget: true),
          style: _quietButton,
          icon: const Icon(Icons.replay),
          label: const Text('Gleiche Kiste nochmal'),
        ),
      if (more || nextCategory != null)
        TextButton(
          onPressed: _close,
          style: _quietButton,
          child: const Text('Fertig'),
        ),
    ];
    final againRow = again.isEmpty
        ? null
        : Wrap(
            alignment: WrapAlignment.center,
            spacing: StageSpace.s,
            children: again,
          );
    final againFixed = !large;
    final title = shine
        ? const Text.rich(
            // A colour per letter: a gradient through the text would be a
            // shader of its own.
            TextSpan(
              children: [
                TextSpan(
                  text: 'G',
                  style: TextStyle(color: Color(0xFFFFD86B)),
                ),
                TextSpan(
                  text: 'L',
                  style: TextStyle(color: Color(0xFFFFECB5)),
                ),
                TextSpan(
                  text: 'A',
                  style: TextStyle(color: Color(0xFFFFFFFF)),
                ),
                TextSpan(
                  text: 'N',
                  style: TextStyle(color: Color(0xFFB8F1FF)),
                ),
                TextSpan(
                  text: 'Z',
                  style: TextStyle(color: Color(0xFFFFC2F0)),
                ),
                TextSpan(
                  text: '!',
                  style: TextStyle(color: Color(0xFFFFD86B)),
                ),
              ],
            ),
            key: ValueKey('crate-shine'),
            style: _wonTitle,
          )
        : jackpot
        ? Text(
            '${rarity.name.toUpperCase()}!',
            style: _wonTitle.copyWith(color: rarity.color),
          )
        : null;
    final card = ScaleTransition(
      scale: jackpot ? _elasticPop : _easeOutBackPop,
      child: AspectRatio(
        aspectRatio: 4 / 5,
        child: WardrobeCard(
          key: const ValueKey('crate-won'),
          item: item,
          wardrobe: _wardrobe,
          controller: widget.controller,
          art: widget.art,
          worn: worn,
          animateShine: true,
          role: role,
        ),
      ),
    );
    final prize = [
      if (title != null)
        ScaleTransition(
          scale: _elasticPop,
          child: FittedBox(fit: BoxFit.scaleDown, child: title),
        ),
      const SizedBox(height: StageSpace.s),
    ];
    final words = [
      // Read out once the card has been turned over, not before: this only
      // exists after the reel has come to rest.
      Semantics(
        container: true,
        liveRegion: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              item.name,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 26,
                height: 1.2,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (playing != null && !item.reward)
              Text(
                playing.line,
                key: const ValueKey('crate-role'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            const SizedBox(height: StageSpace.xs),
            Text(
              [
                item.kind.singular,
                ...catalog.raritiesOf(item).map((r) => r.name),
                ?label,
              ].join(' · '),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: legibleColor(colors.first, crateStage),
                fontWeight: FontWeight.w700,
              ),
            ),
            if (line != null) ...[
              const SizedBox(height: StageSpace.m),
              DecoratedBox(
                key: const ValueKey('crate-outcome'),
                decoration: BoxDecoration(
                  color: Color.alphaBlend(
                    colors.first.withValues(alpha: .28),
                    crateStage,
                  ),
                  borderRadius: StageRadius.controlAll,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: StageSpace.l,
                    vertical: StageSpace.s,
                  ),
                  child: _outcomeLine(line),
                ),
              ),
            ],
          ],
        ),
      ),
      if (contextChips.isNotEmpty) ...[
        const SizedBox(height: StageSpace.m),
        Column(
          key: const ValueKey('crate-context'),
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, chip) in contextChips.indexed)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : StageSpace.xs),
                child: _contextLine(chip),
              ),
          ],
        ),
      ],
      if (item.rarityReason case final reason?) ...[
        const SizedBox(height: StageSpace.s),
        Text(
          reason,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        ),
      ],
      if (!againFixed && againRow != null) ...[
        const SizedBox(height: StageSpace.s),
        againRow,
      ],
      const SizedBox(height: StageSpace.xs),
      _fastOpenToggle(),
    ];

    final wear = worn
        ? OutlinedButton.icon(
            onPressed: null,
            icon: const Icon(Icons.check),
            label: const Text('Angelegt'),
          )
        : OutlinedButton.icon(
            onPressed: _wearing ? null : () => _wear(item, role),
            icon: const Icon(Icons.checkroom),
            label: Text(role == null ? 'Anlegen' : 'Rolle anlegen'),
          );
    // The main button: the next crate, else wearing what was won, else done.
    final (Widget secondary, Widget action) = more
        ? (
            wear,
            Tooltip(
              message: canRepeatTarget
                  ? 'Anderes Ziel wählen'
                  : 'Nächste Kiste öffnen',
              child: FilledButton(
                key: const ValueKey('crate-next-choose'),
                style: _mainButton,
                onPressed: _next,
                child: Text(
                  'Nächste Kiste ($left)',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          )
        : nextCategory != null
        ? (
            wear,
            FilledButton(
              key: const ValueKey('crate-next-category'),
              style: _mainButton,
              onPressed: nextCategory.open,
              child: Text(
                nextCategory.label,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
        : worn
        ? (
            wear,
            FilledButton(
              style: _mainButton,
              onPressed: _close,
              child: const Text('Fertig'),
            ),
          )
        : (
            OutlinedButton(onPressed: _close, child: const Text('Fertig')),
            FilledButton.icon(
              style: _mainButton,
              onPressed: _wearing ? null : () => _wear(item, role),
              icon: const Icon(Icons.checkroom),
              label: Text(role == null ? 'Anlegen' : 'Rolle anlegen'),
            ),
          );

    Widget scroll(List<Widget> children) => Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(
          horizontal: StageSpace.xl,
          vertical: StageSpace.s,
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
    final fixed = againFixed && againRow != null ? againRow : null;
    return Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: CrateGlowPainter(
                        colors,
                        _glow,
                        _pop,
                        jackpot: jackpot,
                        center: beside
                            ? const Alignment(-.5, 0)
                            : const Alignment(0, -.35),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: SafeArea(
                  bottom: false,
                  child: beside
                      ? Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: Padding(
                                padding: const EdgeInsets.all(StageSpace.m),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    ...prize,
                                    Flexible(
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxHeight: 250,
                                        ),
                                        child: card,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Expanded(
                              flex: 3,
                              child: Column(
                                children: [
                                  Expanded(child: scroll(words)),
                                  ?fixed,
                                ],
                              ),
                            ),
                          ],
                        )
                      : Column(
                          children: [
                            Expanded(
                              child: scroll([
                                if (roomy) ...[
                                  _stageTitle('Aus der Kiste:'),
                                  const SizedBox(height: StageSpace.s),
                                ],
                                ...prize,
                                SizedBox(
                                  height: roomy || large ? 250 : 190,
                                  child: card,
                                ),
                                const SizedBox(height: StageSpace.l),
                                ...words,
                              ]),
                            ),
                            ?fixed,
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
        BottomActionBar(secondary: secondary, action: action),
      ],
    );
  }

  static final _mainButton = FilledButton.styleFrom(
    backgroundColor: StageTheme.orangeDeep,
    foregroundColor: Colors.white,
    padding: const EdgeInsets.symmetric(horizontal: StageSpace.m, vertical: 10),
  );
  static final _quietButton = TextButton.styleFrom(
    foregroundColor: Colors.white,
    minimumSize: const Size(48, 48),
  );
  static const _wonTitle = TextStyle(
    fontSize: 42,
    height: 1.15,
    fontWeight: FontWeight.w900,
    letterSpacing: 5,
  );

  /// "Duplikat → +40 Gage": the arrow is an icon, Roboto has no such
  /// character and WebKit would show an empty box.
  Widget _outcomeLine(String line) {
    const style = TextStyle(
      color: Colors.white,
      fontSize: 16,
      fontWeight: FontWeight.w800,
    );
    final parts = line.split(' → ');
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      children: [
        for (final (i, part) in parts.indexed) ...[
          if (i > 0)
            const Icon(
              Icons.arrow_forward_rounded,
              size: 18,
              color: Colors.white,
            ),
          Text(part, textAlign: TextAlign.center, style: style),
        ],
      ],
    );
  }

  /// One line of progress below the outcome, e.g. the set it belongs to.
  Widget _contextLine(({IconData icon, String text, bool highlight}) chip) {
    final color = chip.highlight ? const Color(0xFFFFE7A3) : Colors.white70;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(chip.icon, size: 16, color: color),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            chip.text,
            style: TextStyle(
              color: color,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

/// The closed crate wobbling while the server draws.
class _ShakingCrate extends StatefulWidget {
  const _ShakingCrate({required this.vsync});
  final TickerProvider vsync;
  @override
  State<_ShakingCrate> createState() => _ShakingCrateState();
}

class _ShakingCrateState extends State<_ShakingCrate> {
  late final AnimationController _shake = AnimationController(
    vsync: widget.vsync,
    duration: const Duration(milliseconds: 420),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _shake.stop();
    } else if (!_shake.isAnimating) {
      _shake.repeat();
    }
  }

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: AnimatedBuilder(
      animation: _shake,
      builder: (context, child) => Transform.rotate(
        angle: sin(_shake.value * 2 * pi) * .08,
        child: child,
      ),
      child: const Icon(Icons.inventory_2, size: 96, color: Color(0xFFB07A45)),
    ),
  );
}

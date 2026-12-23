import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../../app/shell/app_navigation.dart';
import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../shared/feedback.dart';
import '../../../shared/layout/breakpoints.dart';
import '../../../shared/layout/content_width.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../data/leaderboard_api.dart';
import '../data/missions_api.dart';
import '../data/runner_menu_preferences.dart';
import '../data/runner_motion_preferences.dart';
import '../data/runner_quality_preferences.dart';
import '../data/score_outbox.dart';
import '../data/wardrobe_api.dart';
import '../data/weekly_api.dart';
import '../domain/runner_ghost.dart';
import '../domain/stage_runner.dart';
import 'ensemble_card.dart' show EnsembleStrip;
import 'gala.dart';
import 'missions_card.dart';
import 'next_drop.dart';
import 'runner/runner_painter.dart';
import 'runner/runner_paints.dart';
import 'runner/runner_pictures.dart';
import 'runner/runner_rehearsal.dart';
import 'runner_calm_trail.dart';
import 'runner_menu.dart';
import 'runner_news.dart';
import 'runner_volume_settings.dart';
import 'runner_weekly.dart';
import 'stage_runner_art.dart';
import 'stage_runner_fx.dart';
import 'stage_runner_ghosts.dart';
import 'stage_runner_look.dart';
import 'stage_runner_music.dart';
import 'stage_runner_perf.dart';
import 'stage_runner_sound.dart';
import 'wardrobe_screen.dart';

export 'runner/runner_glyphs.dart' show RunnerGlyphs;
export 'runner/runner_painter.dart'
    show StageRunnerPainter, stageLayout, stagePainterFor;

part 'runner/runner_screen_menu.dart';
part 'runner/runner_screen_pause.dart';
part 'runner/runner_screen_result.dart';
part 'runner/runner_screen_settings.dart';
part 'runner/runner_screen_stage.dart';

/// Android draws the app behind its navigation bar (edge-to-edge, enforced
/// from Android 15); the three-button bar, at the left or right edge in
/// landscape, lays a translucent veil over it. During a run the stage passes
/// right to the screen's edge, so the veil would half hide whatever runs
/// out there: the bar stays clear while running, only its light buttons
/// lie on the dark stage. Elsewhere the system's veil keeps the buttons
/// readable. Light buttons are what the app bar asks for anyway.
@visibleForTesting
const runnerBarsPlaying = SystemUiOverlayStyle(
  systemNavigationBarContrastEnforced: false,
  systemNavigationBarIconBrightness: Brightness.light,
);
@visibleForTesting
const runnerBarsDefault = SystemUiOverlayStyle(
  systemNavigationBarContrastEnforced: true,
  systemNavigationBarIconBrightness: Brightness.light,
);

/// Opens the stage runner.
Future<void> openStageRunner(BuildContext context, AppController controller) =>
    openPage<void>(context, StageRunnerScreen(controller: controller));

enum _Phase { intro, playing, finished }

/// What a run may have moved besides its own result, in the order the menu
/// shows it.
enum _Load { weekly, monthly, wardrobe }

/// Whether the screen is a phone's: its shorter side below
/// [Breakpoints.compact] (600 logical pixels, Material's "compact" window
/// class). Turned sideways a large phone is wider than [Breakpoints.rail],
/// and the route frame would put the section rail beside the game; on
/// phones the Bühnenlauf covers it and uses the whole screen instead.
/// Tablets and desktop windows keep the rail.
@visibleForTesting
bool runnerCoversRail(Size size) => size.shortestSide < Breakpoints.compact;

/// From this width the menu shows the hero (or the result) beside the rest,
/// e.g. on a phone held sideways (844 × 390) and on tablets.
const _twoColumns = 720.0;

/// "Bühnenlauf": an endless run on the flying wire with the ensemble's
/// shared leaderboard.
class StageRunnerScreen extends StatefulWidget {
  const StageRunnerScreen({
    super.key,
    required this.controller,
    this.random,
    this.onRun,
    this.sound,
    this.motionPreferences,
    this.qualityPreferences,
    this.menuPreferences,
    this.news = runnerNews,
  });
  final AppController controller;

  /// The entries of "Neu im Bühnenlauf"; replaced in tests.
  @visibleForTesting
  final List<RunnerNews> news;

  /// Where the menu's small choices are kept; by default on this device.
  @visibleForTesting
  final RunnerMenuPreferences? menuPreferences;

  /// Replaced in tests; by default the [RunnerSound] of this platform.
  @visibleForTesting
  final RunnerSound? sound;

  @visibleForTesting
  final RunnerMotionPreferences? motionPreferences;

  @visibleForTesting
  final RunnerQualityPreferences? qualityPreferences;

  /// Fixed in tests for reproducible courses.
  final Random? random;

  /// Gets each new run, so tests can follow it.
  @visibleForTesting
  final ValueChanged<StageRunner>? onRun;

  /// Step duration for the 3-2-1 countdown when resuming from pause.
  @visibleForTesting
  static Duration resumeCountdownStep = const Duration(milliseconds: 500);

  /// How long nobody touches the result before the menu's cards below it are
  /// loaded again.
  @visibleForTesting
  static const quietBeforeLoads = Duration(seconds: 1);

  @override
  State<StageRunnerScreen> createState() => _StageRunnerScreenState();
}

class _StageRunnerScreenState extends State<StageRunnerScreen>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _lastFrame = Duration.zero;
  _Phase _phase = _Phase.intro;
  StageRunner _game = StageRunner();
  RunnerFx _fx = RunnerFx();

  /// Frame times of the current run for the performance telemetry.
  RunnerPerf? _perf;

  /// The art in the worn costume (see [dressArt]); the default art until
  /// the wardrobe is known.
  RunnerArt? _art = RunnerArt.loaded;
  RunnerTrail _trail = RunnerTrail();
  late final RunnerSound _sound = widget.sound ?? RunnerSound();
  late final RunnerMotionPreferences _motion =
      widget.motionPreferences ?? RunnerMotionPreferences();

  /// How much of the picture runs draw, and what the current one does: fixed
  /// at its start, also when the settings change in its pause.
  late final RunnerQualityPreferences _qualities =
      widget.qualityPreferences ?? RunnerQualityPreferences();
  RunnerQuality _quality = RunnerQuality.full;
  bool _systemReducedMotion = false,
      _settingsOpen = false,
      _overlayActive = false,
      _newsChecked = false;

  late final RunnerMenuPreferences _menu =
      widget.menuPreferences ?? RunnerMenuPreferences();
  late final RunnerScoreOutbox _outbox = runnerScoreOutbox(controller);
  RoundResult? _seenOutboxResult;
  int _seenWaiting = 0;

  bool get _sceneryMotion =>
      _motion.ready &&
      _motion.sceneryMotion &&
      !_systemReducedMotion &&
      _quality != RunnerQuality.sparse;

  /// The wardrobe, if the server offers it, and the progress after the last
  /// run.
  Wardrobe? _wardrobe;
  RunnerProgress? _progress;

  /// The wardrobe did not come: the menu says so and offers another try
  /// instead of waiting on.
  bool _wardrobeFailed = false;

  /// The day's Tagesmissionen (`runnerMissions`), the watch of the current
  /// run, its live progress pill and its banner when the run makes one.
  DailyMissions? _missions;
  MissionWatch? _watch;
  final _missionBanner = ValueNotifier<DailyMission?>(null);
  final _liveMission = ValueNotifier<String?>(null);
  double _bannerUntil = 0;
  bool get _missionsOn => missionsAvailable(controller);

  /// What the worn backdrop calls the pickups, for the missions' texts.
  Map<String, String> get _pickupNames =>
      _wardrobe?.worn(WardrobeKind.backdrop)?.collectibleNames ?? const {};

  /// The closing line of the last run; its own dice, so courses stay
  /// reproducible.
  final _lines = Random();
  String _line = '';

  /// Repaints the stage without rebuilding widgets; the HUD only rebuilds
  /// when its numbers change.
  final _frame = _FrameSignal();
  final _hud = ValueNotifier<(int, int)>((0, 0));
  int _lastHudScore = 0, _lastHudMeters = 0;
  // Cached mission live-pill state so _tick does zero string/RegExp work when
  // mission counters have not changed.
  Map<DailyMission, String> _missionUnits = const {};
  int _lastMissionMeters = -1,
      _lastMissionScore = -1,
      _lastMissionCollected = -1,
      _lastMissionGround = -1,
      _lastMissionCeiling = -1,
      _lastMissionPassed = -1;
  DailyMission? _lastLiveMission;
  int _lastLiveValue = -1;
  final _activePointers = <int>{};
  final _resumeIgnoredKeys = <LogicalKeyboardKey>{};
  final _playFocus = FocusNode(debugLabel: 'runner-stage');
  final _startFocus = FocusNode(debugLabel: 'runner-start');
  bool _didAutoFocusStart = false;

  /// Increases with every run, so late server replies of an earlier run are
  /// ignored.
  int _run = 0;
  Future<String?>? _start;
  Leaderboard? _board;
  String? _boardError, _saveError;
  bool _loadingBoard = false,
      _saving = false,
      _improved = false,
      _unrankedOffline = false;

  /// The collection ranking; [_collectionMissing] once the server answered
  /// that it does not know it (404): the menu then leaves it out.
  CollectionBoard? _collection;
  String? _collectionError;
  bool _loadingCollection = false, _collectionMissing = false;
  bool get _collectionShown =>
      collectionBoardAvailable(controller) && !_collectionMissing;

  /// The Monatsrangliste; [_monthlyFailed] once it could not be loaded
  /// without a list in hand: the menu then shows the all-time list as before.
  Leaderboard? _monthly;
  bool _monthlyFailed = false;
  bool get _monthShown => monthlyBoardAvailable(controller) && !_monthlyFailed;

  /// Whether the last run's result waits in the outbox for a connection.
  bool _queued = false;

  /// The Wochenprobe (`runnerWeekly`): this week as last loaded, for the
  /// menu's entry; the mode of the current (or last) run, null for a normal
  /// one; the ghost a ranked run records and the figure it runs in; the
  /// ghosts it shows with their figures; and what its result changed.
  WeeklyChallenge? _weekly;
  WeeklyPlay? _weeklyPlay;
  GhostRecorder? _recorder;
  String? _runFigure;
  RunnerGhosts? _ghosts;
  GhostSkins? _ghostSkins;
  WeeklyRunResult? _weeklyResult;
  bool get _weeklyShown => weeklyAvailable(controller);

  /// "Neu im Bühnenlauf", offered once as the menu opens; completes with
  /// whether it led to another page (the gala's celebration then waits for
  /// the next visit).
  Future<bool>? _news;

  /// The stage's size in this run, whether the run waits in pause, and the
  /// remaining 3-2-1 countdown steps before flying on.
  Size? _stageSize;
  bool _paused = false;
  int _resumeCountdown = 0;
  Timer? _countdownTimer;

  /// Prepares the stage behind the menu, on the web. The server can switch the
  /// drawing off (`noRunnerRehearsal`).
  late final RunnerRehearsal _rehearsal = RunnerRehearsal(
    painter: _stagePainter,
    allowed: () => !controller.supports('noRunnerRehearsal'),
    ghostSkins: GhostSkins(controller),
  );

  AppController get controller => widget.controller;
  bool get _ranked => leaderboardAvailable(controller);
  bool get _dressable => wardrobeAvailable(controller);

  /// Whether to point out today's open Tagesbonus before the next run: as
  /// the last run left it, else as the wardrobe said.
  bool get _bonusOpen =>
      dailyBonusAvailable(controller) &&
      (_progress ?? _wardrobe?.progress)?.bonusOpen == true;

  /// The music holds while the app is in the background.
  late final AppLifecycleListener _lifecycle;

  /// Lets the part files rebuild; `setState` is protected.
  void _update(VoidCallback change) => setState(change);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
    _seenWaiting = _outbox.waiting;
    _outbox.addListener(_outboxChanged);
    _lifecycle = AppLifecycleListener(
      // Control Center, a call or another app in front: the run waits for a
      // resume, as after a new size, instead of flying on unsteered (a ranked
      // attempt of the Wochenprobe has no second try).
      onInactive: _pauseRun,
      onHide: () {
        if (_pauseRun()) return;
        if (_sound case final RunnerMusic music) music.pauseMusic();
      },
      onShow: () {
        if (_ranked) unawaited(_retryOutbox(silent: true, woken: true));
        if (_wardrobeFailed && _phase != _Phase.playing) {
          unawaited(_loadWardrobe());
        }
        if (_paused || _resumeCountdown > 0) return;
        if (_sound case final RunnerMusic music) music.resumeMusic();
      },
    );
    if (_ranked) {
      unawaited(_initRanked());
    } else if (_weeklyShown) {
      unawaited(_loadWeekly());
    }
    if (_collectionShown) _loadCollection();
    _menu.addListener(_menuChanged);
    if (_art == null) {
      RunnerArt.load().then((art) {
        if (mounted && art != null) {
          setState(() => _art = art);
          // A run that started without art: its ghosts' figures now.
          _ghostSkins?.artReady(art);
        }
        _dress();
      });
    }
    if (_dressable) _loadWardrobe();
    // Native players load during the intro; browsers preload only bytes.
    // The browser's audio context still opens in the start gesture.
    _sound.enabled.addListener(_soundChanged);
    _motion.addListener(_motionChanged);
    // Read now, for the first run.
    unawaited(_qualities.loaded);
    if (_sound case final RunnerMusic music) music.warmUp();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _news = _offerNews();
    });
  }

  /// Sends waiting offline scores before loading the boards so newly delivered
  /// scores show up right away; without any waiting, loads immediately.
  Future<void> _initRanked() async {
    if (_outbox.waiting > 0) {
      await _retryOutbox(silent: true);
    }
    if (!mounted) return;
    _due
      ..remove(_Load.monthly)
      ..remove(_Load.weekly);
    unawaited(_loadBoard());
    if (_monthShown) unawaited(_loadMonthly());
    if (_weeklyShown) unawaited(_loadWeekly());
  }

  void _outboxChanged() {
    if (!mounted) return;
    final latest = _outbox.lastResult;
    final applyResult = latest != null && !identical(latest, _seenOutboxResult);
    if (applyResult) _seenOutboxResult = latest;
    // One that had waited arrived, whoever sent it.
    if (_outbox.waiting < _seenWaiting) _loadSoon();
    _seenWaiting = _outbox.waiting;
    setState(() {
      if (applyResult && _phase != _Phase.playing) {
        _board = latest.leaderboard;
        _boardError = null;
        if (latest.progress case final p?) _progress = p;
        if (latest.progress?.missions case final m?) _missions = m;
        if (latest.weekly case final w? when _weeklyPlay != null) {
          _weeklyResult = w;
        }
      }
      if (_outbox.waiting == 0 && _queued) {
        _queued = false;
        _saveError = null;
      }
    });
  }

  Future<void> _retryOutbox({bool silent = false, bool woken = false}) async {
    if (!woken && _outbox.waiting == 0) return;
    final sent = await (woken ? _outbox.wake() : _outbox.retry());
    if (!mounted) return;
    if (sent > 0) {
      final latest = _outbox.lastResult;
      if (latest != null) _seenOutboxResult = latest;
      setState(() {
        if (latest != null) {
          _board = latest.leaderboard;
          _boardError = null;
          if (latest.progress case final p?) _progress = p;
          if (latest.progress?.missions case final m?) _missions = m;
          if (latest.weekly case final w? when _weeklyPlay != null) {
            _weeklyResult = w;
          }
        }
        if (_outbox.waiting == 0) {
          _queued = false;
          _saveError = null;
        }
      });
      if (!silent) {
        showDone(
          context,
          sent == 1
              ? '1 gespeicherter Lauf wurde nachgetragen.'
              : '$sent gespeicherte Läufe wurden nachgetragen.',
        );
      }
    } else if (!silent) {
      showProblem(
        context,
        'Gerade keine Verbindung. Die gespeicherten Läufe bleiben in der Warteschlange.',
      );
    }
  }

  /// What is still to load once the page rests, see [_loadSoon].
  final _due = <_Load>{};
  Timer? _quiet;
  bool _loadingDue = false;
  int _fingers = 0, _touches = 0;

  /// A run was counted: this week, this month's list and the wardrobe may
  /// have changed. They are loaded one after the other once nobody has
  /// touched the page for [StageRunnerScreen.quietBeforeLoads], so neither
  /// the result's first pictures nor the next run wait for them; what a next
  /// run leaves open follows after it.
  void _loadSoon({bool weekly = true, bool monthly = true}) {
    if (weekly && _weeklyShown) _due.add(_Load.weekly);
    if (monthly && monthlyBoardAvailable(controller)) _due.add(_Load.monthly);
    if (_dressable) _due.add(_Load.wardrobe);
    _restQuiet();
  }

  void _restQuiet() {
    _quiet?.cancel();
    _quiet = null;
    if (!mounted ||
        _due.isEmpty ||
        _loadingDue ||
        _fingers > 0 ||
        _phase == _Phase.playing) {
      return;
    }
    _quiet = Timer(StageRunnerScreen.quietBeforeLoads, _loadDue);
  }

  void _touched(int fingers) {
    _fingers = max(0, _fingers + fingers);
    _touches++;
    _restQuiet();
  }

  Future<void> _loadDue() async {
    _quiet = null;
    // A page in front loads for itself; the menu's cards can wait.
    if (ModalRoute.of(context)?.isCurrent == false) return _restQuiet();
    final touches = _touches;
    _loadingDue = true;
    while (_due.isNotEmpty &&
        touches == _touches &&
        mounted &&
        _phase != _Phase.playing) {
      final next = _Load.values.firstWhere(_due.contains);
      _due.remove(next);
      await switch (next) {
        _Load.weekly => _loadWeekly(),
        _Load.monthly => _loadMonthly(),
        _Load.wardrobe => _refreshWardrobe(),
      };
    }
    _loadingDue = false;
    _restQuiet();
  }

  /// Shows the newest entry of "Neu im Bühnenlauf" not seen on this device,
  /// once the menu is free: not during a run, nor over another dialog or
  /// page. It counts as seen as soon as it shows.
  Future<bool> _offerNews() async {
    try {
      await _menu.loaded;
      if (!mounted ||
          !_menu.newsKnown ||
          _phase != _Phase.intro ||
          _settingsOpen ||
          ModalRoute.of(context)?.isCurrent == false) {
        return false;
      }
      final pending = pendingRunnerNews(
        widget.news,
        _menu.newsSeen,
        (news) => news.offered?.call(controller) ?? true,
      );
      if (pending == null) return false;
      _menu.markNewsSeen(pending.seen);
      setState(() => _overlayActive = true);
      final RunnerNewsAction? action;
      try {
        action = await showRunnerNews(context, pending.news);
      } finally {
        if (mounted) setState(() => _overlayActive = false);
      }
      if (!mounted || _phase != _Phase.intro) return false;
      switch (action) {
        case RunnerNewsAction.weekly:
          unawaited(_openWeekly());
          return true;
        case null:
          return false;
      }
    } finally {
      if (mounted) {
        if (!_newsChecked) setState(() => _newsChecked = true);
        WidgetsBinding.instance.addPostFrameCallback((_) => _maybeFocusStart());
      }
    }
  }

  void _maybeFocusStart() {
    if (_didAutoFocusStart ||
        !mounted ||
        !_newsChecked ||
        _phase != _Phase.intro ||
        _overlayActive ||
        _settingsOpen ||
        !_motion.ready ||
        !_startFocus.canRequestFocus ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    _didAutoFocusStart = true;
    _startFocus.requestFocus();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (_systemReducedMotion != reduced) {
      _systemReducedMotion = reduced;
      _frame.tick();
    }
  }

  void _menuChanged() {
    if (!mounted) return;
    setState(() {});
    // "Geister: Aus / Wenige / Alle", also changed during a run (its
    // pause): it applies at once, and only figures now shown load.
    final ghosts = _ghosts;
    if (ghosts != null && ghosts.mode != _menu.ghostMode) {
      ghosts.mode = _menu.ghostMode;
      _ghostSkins?.want(ghosts.wanted, _art);
      _frame.tick();
    }
  }

  void _motionChanged() {
    if (!mounted) return;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeFocusStart());
    // The painter is kept across builds; a paused stage needs a repaint too.
    _frame.tick();
  }

  /// Only the worn costume is loaded; without it the default one plays.
  Future<void> _loadWardrobe() async {
    if (_wardrobeFailed) setState(() => _wardrobeFailed = false);
    try {
      final w = await loadWardrobe(controller);
      // A late reply must not undo what was worn in the wardrobe meanwhile.
      if (!mounted || _wardrobe != null) return;
      setState(() => _wardrobe = w);
      await _dress();
      // Not over the news; after it, unless that led elsewhere.
      if (await (_news ?? Future.value(false))) return;
      if (mounted && _phase == _Phase.intro) {
        setState(() => _overlayActive = true);
        try {
          await celebrateGala(
            context,
            controller: controller,
            wardrobe: w,
            sound: _sound,
            onChanged: (next) {
              if (mounted) setState(() => _wardrobe = next);
            },
          );
        } finally {
          if (mounted) setState(() => _overlayActive = false);
        }
      }
    } catch (e) {
      if (kDebugMode) debugPrint('Bühnenlauf: Garderobe nicht geladen: $e');
      if (mounted && _wardrobe == null) {
        setState(() => _wardrobeFailed = true);
      }
    }
  }

  /// Refreshes the wardrobe after a run or outbox sync so freshly earned
  /// crates and progress are already present when opening the wardrobe.
  Future<void> _refreshWardrobe() async {
    if (!_dressable) return;
    final worn = _wardrobe;
    try {
      final w = await loadWardrobe(controller);
      // Something newer meanwhile: worn or opened in the wardrobe itself.
      if (!mounted || !identical(worn, _wardrobe)) return;
      setState(() => _wardrobe = w);
      if (worn == null || outfitOf(w) != outfitOf(worn)) {
        unawaited(_dress());
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Bühnenlauf: Garderobe nicht aktualisiert: $e');
      }
    }
  }

  /// A fresh wardrobe when the drop countdown reaches zero: the new
  /// costumes join the catalog. Not during a run, where it would only wait:
  /// the countdown asks again once the menu shows it. False when none came.
  Future<bool> _reloadWardrobe() async {
    if (!_dressable || _phase == _Phase.playing) return false;
    try {
      final w = await loadWardrobe(controller);
      if (!mounted || _phase == _Phase.playing) return false;
      final worn = _wardrobe;
      setState(() {
        _wardrobe = w;
        if (_progress != null) _progress = w.progress;
      });
      if (worn == null || outfitOf(w) != outfitOf(worn)) {
        await _dress();
      }
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('Bühnenlauf: Garderobe nicht neu geladen: $e');
      return false;
    }
  }

  Future<void> _dress() async {
    unawaited(_tune());
    final base = RunnerArt.loaded, w = _wardrobe;
    if (base == null || w == null) return;
    final art = await dressArt(base, w, controller);
    if (mounted && identical(w, _wardrobe)) {
      setState(() => _art = art);
      _ghostSkins?.artReady(art);
      _outfit = dressedOutfit(w);
      _perf?.skin();
    }
  }

  /// The costume [_art] is dressed in, as [outfitOf] says; null for none yet.
  String? _outfit;

  int _tuneRequest = 0;

  void _soundChanged() {
    if (_sound.enabled.value) unawaited(_tune());
  }

  /// Gives the sound the worn backdrop's music; without one (or until it
  /// is loaded) the game's own tune plays.
  Future<void> _tune() async {
    if (_sound is! RunnerMusic) return;
    final request = ++_tuneRequest;
    await runnerSoundSettingsReady(_sound);
    if (!mounted || !_sound.enabled.value || request != _tuneRequest) return;
    final path = RunnerTunes.of(_wardrobe);
    final tune = await RunnerTunes.load(controller, path);
    if (!mounted ||
        !_sound.enabled.value ||
        request != _tuneRequest ||
        path != RunnerTunes.of(_wardrobe)) {
      return;
    }
    if (_sound case final RunnerMusic music) music.useTune(tune);
  }

  Future<void> _openWardrobe({int initialTab = 0}) async {
    var changed = false;
    final worn = _wardrobe;
    await openWardrobe(
      context,
      controller,
      wardrobe: worn,
      dressed: worn != null && outfitOf(worn) == _outfit ? _art : null,
      sound: _sound,
      initialTab: initialTab,
      onChanged: (w) {
        if (!mounted) return;
        changed = true;
        _due.remove(_Load.wardrobe);
        setState(() {
          _wardrobe = w;
          if (_progress != null) _progress = w.progress;
        });
        // [_outfit] moves with a finished dress only: back on the costume
        // still shown, the dress on its way is dropped, but the music of
        // that other backdrop may already be playing.
        if (outfitOf(w) != _outfit) {
          _dress();
        } else {
          unawaited(_tune());
        }
      },
    );
    // Opened crates move the own place in the collection ranking.
    if (mounted && changed && _collectionShown) unawaited(_loadCollection());
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _quiet?.cancel();
    _rehearsal.dispose();
    _outbox.removeListener(_outboxChanged);
    // Left during a run: the rest of the app gets the usual bar back. Only
    // Android has that bar; in browsers the call would only drop the
    // page's theme colour.
    if (_phase == _Phase.playing) {
      _perf?.finish(_wardrobe, end: 'quit');
      // Crashed, but left before the curtain had closed: that run is over
      // and counts like any other. The outbox outlives this page. A run
      // left in mid-flight stays abandoned.
      if (_game.over) {
        if (_runScore() case final score?) {
          unawaited(
            runnerScoreOutbox(
              controller,
            ).send(score).then<void>((_) {}, onError: (Object _) {}),
          );
        }
      }
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        SystemChrome.setSystemUIOverlayStyle(runnerBarsDefault);
      }
    }
    _lifecycle.dispose();
    _sound.enabled.removeListener(_soundChanged);
    _motion.removeListener(_motionChanged);
    if (widget.motionPreferences == null) _motion.dispose();
    if (widget.qualityPreferences == null) _qualities.dispose();
    _menu.removeListener(_menuChanged);
    if (widget.menuPreferences == null) _menu.dispose();
    _painter?.dispose();
    _ghostSkins?.dispose();
    _sound.stopMusic();
    if (widget.sound == null) _sound.dispose();
    _ticker.dispose();
    _playFocus.dispose();
    _startFocus.dispose();
    _frame.dispose();
    _hud.dispose();
    _missionBanner.dispose();
    _liveMission.dispose();
    super.dispose();
  }

  Future<void> _loadBoard() async {
    setState(() {
      _loadingBoard = true;
      _boardError = null;
    });
    try {
      final board = await loadLeaderboard(controller);
      if (mounted) setState(() => _board = board);
    } catch (e) {
      if (mounted) setState(() => _boardError = userMessage(e));
    } finally {
      if (mounted) setState(() => _loadingBoard = false);
    }
  }

  /// Loads the Monatsrangliste quietly: a failure without a list in hand
  /// leaves the all-time list alone; a list in hand stays.
  Future<void> _loadMonthly() async {
    if (!monthlyBoardAvailable(controller)) return;
    try {
      final board = await loadMonthlyLeaderboard(controller);
      if (mounted) {
        setState(() {
          _monthly = board;
          _monthlyFailed = false;
        });
      }
    } catch (e) {
      if (kDebugMode) debugPrint('Bühnenlauf: Monatsrangliste fehlt: $e');
      if (mounted && _monthly == null) setState(() => _monthlyFailed = true);
    }
  }

  Future<void> _loadCollection() async {
    setState(() {
      _loadingCollection = true;
      _collectionError = null;
    });
    try {
      final board = await loadCollectionBoard(controller);
      if (!mounted) return;
      setState(() {
        if (board == null) {
          _collectionMissing = true;
        } else {
          _collection = board;
        }
      });
    } catch (e) {
      // A list that loaded once stays; the card shows the error only
      // without one.
      if (mounted) setState(() => _collectionError = userMessage(e));
    } finally {
      if (mounted) setState(() => _loadingCollection = false);
    }
  }

  /// This week's Wochenprobe for the menu, quietly: without it the entry
  /// still leads there.
  Future<void> _loadWeekly() async {
    try {
      final week = await loadWeekly(controller);
      if (mounted) setState(() => _weekly = week);
    } catch (e) {
      if (kDebugMode) debugPrint('Bühnenlauf: Wochenprobe fehlt: $e');
    }
  }

  Future<void> _openWeekly() async {
    final play = await openRunnerWeekly(
      context,
      controller,
      initial: _weekly,
      preferences: _menu,
      // Keep lastWeek intact until the weekly screen itself marks it seen
      // (explicit close or opening the weekly crate).
      onLoaded: (week) {
        _due.remove(_Load.weekly);
        if (mounted) setState(() => _weekly = week);
      },
    );
    if (!mounted) return;
    if (play != null) {
      _play(play);
    } else if (_phase != _Phase.playing) {
      // A reward dismissed or claimed there updates the menu entry.
      _due.remove(_Load.weekly);
      unawaited(_loadWeekly());
    }
  }

  /// Starts a run: a normal one on a fresh course, or one of the
  /// Wochenprobe ([weekly]) on this week's course. A ranked attempt was
  /// started on the server already and plays even before the motion
  /// setting is known, as it counts.
  void _play([WeeklyPlay? weekly]) {
    if (!_motion.ready && weekly?.ranked != true) return;
    final run = ++_run;
    final game = _game = weekly == null
        ? StageRunner(random: widget.random)
        : StageRunner(seed: weekly.seed);
    _quality = _qualities.quality;
    _weeklyPlay = weekly;
    _weeklyResult = null;
    _recorder = weekly?.ranked ?? false
        ? (GhostRecorder()..record(game))
        : null;
    // The figure the ghost is run in, if the game is dressed in it; else the
    // server takes the selected one.
    _runFigure = _recorder != null && _outfit != null
        ? _wardrobe?.worn(WardrobeKind.character)?.id
        : null;
    final ghosts = _ghosts = weekly == null
        ? null
        : RunnerGhosts(
            weekly.challenge.ghosts,
            mode: _menu.ghostMode,
            ownRank: weekly.challenge.own?.rank,
          );
    _ghostSkins?.dispose();
    _ghostSkins = null;
    if (ghosts != null &&
        ghosts.ghosts.isNotEmpty &&
        _quality != RunnerQuality.sparse) {
      // The named ones first: they show from the start. With the ghosts
      // off nothing loads until they are turned on.
      _ghostSkins = GhostSkins(controller, onLoaded: _frame.tick)
        ..want(ghosts.wanted, _art);
    }
    final perf = _perf = RunnerPerf(
      game,
      curtainStart: runnerCurtainStart,
      sound: () => _sound.enabled.value,
      quality: _quality,
    );
    final fx = _fx = RunnerFx(
      // Training counts for no list: no record to break.
      best: _runBest(weekly),
      onSound: (sfx) {
        perf.played();
        _sound.play(sfx);
      },
    );
    // Its own dice, so courses stay reproducible.
    _trail = switch (_quality) {
      RunnerQuality.full => RunnerTrail(),
      RunnerQuality.calm => RunnerCalmTrail(),
      RunnerQuality.sparse => RunnerCalmTrail(trail: false),
    };
    _progress = null;
    _watch = _missionsOn ? MissionWatch(_missions) : null;
    _missionBanner.value = null;
    _resetMissionCache();
    _updateLiveMission(game);
    game.onPickup = (kind, x, y) {
      perf.pickup();
      fx.pickup(kind, x - game.distance, y);
    };
    // Called from the tap on "Vorhang auf", so browsers allow the sound.
    _sound
      ..prepare()
      ..startMusic();
    perf.start();
    widget.onRun?.call(_game);
    _lastHudScore = 0;
    _lastHudMeters = 0;
    _hud.value = (0, 0);
    _activePointers.clear();
    _resumeIgnoredKeys.clear();
    _heldOver.clear();
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _rehearsal.stop();
    _quiet?.cancel();
    _quiet = null;
    _fingers = 0;
    _resumeCountdown = 0;
    _saveError = null;
    _unrankedOffline = false;
    _improved = false;
    _saving = false;
    _queued = false;
    _stageSize = null;
    _paused = false;
    // The server times the run; a failed start only means it is not ranked.
    // A ranked weekly run was started before (and counted).
    final Future<String>? starting = weekly?.start != null
        ? Future.value(weekly!.start!.roundId)
        : !_ranked
        ? null
        : weekly != null
        ? startWeeklyRound(
            controller,
            week: weekly.challenge.week,
            ranked: false,
          ).then((s) => s.roundId)
        : startRound(controller);
    _start = starting?.then<String?>(
      (id) => id,
      onError: (Object e) {
        if (mounted && run == _run) {
          setState(() {
            _saveError = userMessage(e);
            _unrankedOffline = true;
          });
        }
        return null;
      },
    );
    setState(() => _phase = _Phase.playing);
    _lastFrame = Duration.zero;
    _ticker
      ..stop()
      ..start();
  }

  static final _holdKeys = {
    LogicalKeyboardKey.space,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.keyW,
  };

  void _resetMissionCache() {
    _lastMissionMeters = -1;
    _lastMissionScore = -1;
    _lastMissionCollected = -1;
    _lastMissionGround = -1;
    _lastMissionCeiling = -1;
    _lastMissionPassed = -1;
    _lastLiveMission = null;
    _lastLiveValue = -1;
    final list = _missions?.missions;
    if (!_missionsOn || list == null || list.isEmpty) {
      _missionUnits = const {};
      return;
    }
    final names = _pickupNames;
    _missionUnits = {
      for (final m in list)
        if (!m.done && (m.type == 'collect' || m.type == 'pass'))
          m: m.unitFor(names),
    };
  }

  /// Updates [_liveMission] only when at least one mission counter changed,
  /// avoiding per-frame string/RegExp allocations during a run.
  void _updateLiveMission(StageRunner game) {
    final list = _missions?.missions;
    if (!_missionsOn || list == null || list.isEmpty) {
      if (_liveMission.value != null) _liveMission.value = null;
      return;
    }
    final meters = game.meters;
    final score = game.score;
    final collected = game.collected;
    final ground = game.groundMeters;
    final ceiling = game.ceilingMeters;
    var passed = 0;
    final passedBy = game.passedBy;
    for (var i = 0; i < passedBy.length; i++) {
      passed += passedBy[i];
    }
    if (meters == _lastMissionMeters &&
        score == _lastMissionScore &&
        collected == _lastMissionCollected &&
        ground == _lastMissionGround &&
        ceiling == _lastMissionCeiling &&
        passed == _lastMissionPassed) {
      return;
    }
    _lastMissionMeters = meters;
    _lastMissionScore = score;
    _lastMissionCollected = collected;
    _lastMissionGround = ground;
    _lastMissionCeiling = ceiling;
    _lastMissionPassed = passed;

    DailyMission? best;
    double bestRatio = -1;
    int? bestLive;
    for (var i = 0; i < list.length; i++) {
      final m = list[i];
      if (m.done || m.reachedBy(game)) continue;
      final live = m.live(game);
      if (live == null) continue;
      // Active noPickup mission gets top priority while no pickup was taken.
      if (m.type == 'noPickup' && collected == 0) {
        best = m;
        bestLive = live;
        break;
      }
      if (m.type == 'noPickup' && collected > 0) continue;
      final ratio = m.target > 0 ? live / m.target : 0.0;
      if (best == null || ratio > bestRatio) {
        best = m;
        bestRatio = ratio;
        bestLive = live;
      }
    }
    if (best == null || bestLive == null) {
      _lastLiveMission = null;
      _lastLiveValue = -1;
      if (_liveMission.value != null) _liveMission.value = null;
      return;
    }
    final displayValue = best.type == 'runs' && best.min > 0
        ? meters
        : bestLive;
    if (identical(best, _lastLiveMission) && displayValue == _lastLiveValue) {
      return;
    }
    _lastLiveMission = best;
    _lastLiveValue = displayValue;
    final text = switch (best.type) {
      'noPickup' => 'Ohne Requisite: $bestLive/${best.target} m',
      'ground' => 'Boden: $bestLive/${best.target} m',
      'ceiling' => 'Oben: $bestLive/${best.target} m',
      'collect' || 'pass' =>
        '${_missionUnits[best] ?? best.unitFor(_pickupNames)}: $bestLive/${best.target}'
            .trim(),
      'points' || 'debut' => 'Mission: $bestLive/${best.target} Pkt.',
      'runs' =>
        best.min > 0
            ? 'Mission: $meters/${best.min} m'
            : 'Mission: $bestLive/${best.target}',
      _ => 'Mission: $bestLive/${best.target} m',
    };
    if (text != _liveMission.value) _liveMission.value = text;
  }

  /// Checks touch pointers and hold keys without allocating a pressed-key Set.
  bool _isHolding() {
    final kb = HardwareKeyboard.instance;
    if (_resumeIgnoredKeys.isNotEmpty) {
      if (_resumeIgnoredKeys.contains(LogicalKeyboardKey.space) &&
          !kb.isLogicalKeyPressed(LogicalKeyboardKey.space)) {
        _resumeIgnoredKeys.remove(LogicalKeyboardKey.space);
      }
      if (_resumeIgnoredKeys.contains(LogicalKeyboardKey.arrowUp) &&
          !kb.isLogicalKeyPressed(LogicalKeyboardKey.arrowUp)) {
        _resumeIgnoredKeys.remove(LogicalKeyboardKey.arrowUp);
      }
      if (_resumeIgnoredKeys.contains(LogicalKeyboardKey.keyW) &&
          !kb.isLogicalKeyPressed(LogicalKeyboardKey.keyW)) {
        _resumeIgnoredKeys.remove(LogicalKeyboardKey.keyW);
      }
    }
    if (_activePointers.isNotEmpty) return true;
    return (kb.isLogicalKeyPressed(LogicalKeyboardKey.space) &&
            !_resumeIgnoredKeys.contains(LogicalKeyboardKey.space)) ||
        (kb.isLogicalKeyPressed(LogicalKeyboardKey.arrowUp) &&
            !_resumeIgnoredKeys.contains(LogicalKeyboardKey.arrowUp)) ||
        (kb.isLogicalKeyPressed(LogicalKeyboardKey.keyW) &&
            !_resumeIgnoredKeys.contains(LogicalKeyboardKey.keyW));
  }

  void _tick(Duration elapsed) {
    final dt = (elapsed - _lastFrame).inMicroseconds / 1e6;
    _lastFrame = elapsed;
    _perf?.step(dt);
    _game
      ..holding = _isHolding()
      ..update(dt);
    _recorder?.record(_game);
    _fx.update(dt, _game);
    _trail.update(dt, _game, _systemReducedMotion ? null : _art?.effect);
    _perf?.observe();
    if (_watch?.check(_game) case final made?) {
      _missionBanner.value = made;
      _bannerUntil = _game.time + 2.5;
    } else if (_missionBanner.value != null && _game.time > _bannerUntil) {
      _missionBanner.value = null;
    }
    _updateLiveMission(_game);
    _frame.tick();
    final score = _game.score, meters = _game.meters;
    if (score != _lastHudScore || meters != _lastHudMeters) {
      _lastHudScore = score;
      _lastHudMeters = meters;
      _hud.value = (score, meters);
    }
    // Let the curtain close before showing the result.
    if (_game.over && _game.sinceOver >= runnerCurtainEnd) {
      _ticker.stop();
      _sound.stopMusic();
      if (_perf case final perf?) {
        perf.finish(_wardrobe);
        _qualities.ran(perf.pace);
      }
      _perf = null;
      _finish(_run);
    }
  }

  /// The run as it ended, with its own server round; null when the server
  /// does not time it (no shared list, the demo).
  RunScore? _runScore() {
    final start = _start;
    if (start == null) return null;
    return RunScore(
      round: start,
      score: _game.score,
      meters: _game.meters,
      hitBy: _game.hitBy,
      missionStats: _game.missionStats,
      ghost: _recorder?.encode(crashed: _game.over),
      character: _runFigure,
    );
  }

  /// The best score of this visit's ranked runs (normal or weekly) that went
  /// to the server. The list ([_board]) knows a run only once its result is
  /// back, which a quick "Nochmal" does not wait for (and a result in the
  /// outbox may take long): the next run would break the old record once more.
  int _localBest = 0;

  /// Likewise the best ranked run of a week of the Wochenprobe.
  ({String week, int score})? _localWeeklyBest;

  /// The own best a normal run has to beat, as far as known.
  int? get _knownBest {
    final board = _board;
    return board == null ? null : max(board.own?.score ?? 0, _localBest);
  }

  /// The own best of [week] a ranked run has to beat; 0 for none yet.
  int _knownWeeklyBest(WeeklyChallenge week) {
    final local = _localWeeklyBest;
    return max(
      week.best?.score ?? 0,
      local != null && local.week == week.week ? local.score : 0,
    );
  }

  /// The score threshold whose crossing celebrates a new record during a run:
  /// all-time best for normal runs, null for weekly training, and the lower
  /// positive best of weekly and all-time for a ranked weekly run.
  int? _runBest(WeeklyPlay? weekly) {
    if (weekly == null) return _knownBest;
    if (!weekly.ranked) return null;
    final weekBest = _knownWeeklyBest(weekly.challenge);
    final allBest = _knownBest ?? 0;
    if (weekBest > 0 && allBest > 0) return min(weekBest, allBest);
    return weekBest > 0 ? weekBest : allBest;
  }

  /// Hold keys that were still down when the run ended. Their repeats must
  /// not press the focused button of the result ("Nochmal"): whoever still
  /// holds the space bar would skip the result and fly on at once.
  final _heldOver = <LogicalKeyboardKey>{};

  KeyEventResult _menuKey(FocusNode node, KeyEvent event) {
    if (_heldOver.isNotEmpty) {
      if (event is KeyRepeatEvent) {
        return _heldOver.contains(event.logicalKey)
            ? KeyEventResult.handled
            : KeyEventResult.ignored;
      }
      // Let go, or pressed afresh (its release went elsewhere): from now on
      // the key acts as usual.
      _heldOver.remove(event.logicalKey);
      if (event is KeyUpEvent) return KeyEventResult.ignored;
    }
    if (event is! KeyDownEvent ||
        _overlayActive ||
        _settingsOpen ||
        ModalRoute.of(context)?.isCurrent == false) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.keyR) {
      return _triggerMenuPrimaryRun();
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      final primary = FocusManager.instance.primaryFocus;
      // Only handle Enter here when focus is not on another specific button
      // or control (otherwise let that control handle Enter itself).
      if (primary == null ||
          primary == node ||
          primary == FocusScope.of(context)) {
        return _triggerMenuPrimaryRun();
      }
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _triggerMenuPrimaryRun() {
    if (_phase == _Phase.intro) {
      if (!_motion.ready) return KeyEventResult.ignored;
      _play();
      return KeyEventResult.handled;
    }
    if (_phase == _Phase.finished) {
      final weekly = _weeklyPlay;
      if (weekly == null) {
        if (!_motion.ready) return KeyEventResult.ignored;
        _play();
        return KeyEventResult.handled;
      }
      if (!weekly.ranked) {
        _trainAgain();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  Future<void> _finish(int run) async {
    _heldOver
      ..clear()
      ..addAll(
        HardwareKeyboard.instance.logicalKeysPressed.where(_holdKeys.contains),
      );
    setState(() {
      _phase = _Phase.finished;
      _line = curtainLine(
        _game.hitBy,
        _lines,
        obstacleCrashLines:
            _art?.crashLines(tall: _game.hitTall, gap: _game.hitGap) ??
            const {},
      );
    });
    // Fixed now, before anything is awaited: a quick "Nochmal" replaces
    // `_game` and `_start`, and this run must still be sent as it ended,
    // with its own round. The outbox sends it even when the next run plays.
    final score = _runScore();
    if (score == null) return;
    final outbox = runnerScoreOutbox(controller);
    final weekly = _weeklyPlay;
    if (weekly == null) {
      _localBest = max(_localBest, score.score);
    } else if (weekly.ranked) {
      final week = weekly.challenge.week;
      _localBest = max(_localBest, score.score);
      _localWeeklyBest = (
        week: week,
        score: max(_knownWeeklyBest(weekly.challenge), score.score),
      );
    }
    setState(() => _saving = true);
    try {
      final result = await outbox.send(score);
      if (result == null || !mounted) return;
      if (run != _run) {
        // Counted while the next run plays: its list is the newest so far.
        if (_phase == _Phase.playing) _board = result.leaderboard;
        _loadSoon(
          weekly: weekly != null,
          monthly: weekly == null || weekly.ranked,
        );
        return;
      }
      // Ranked weekly runs count for both the weekly and normal rankings;
      // training counts for neither.
      final weeklyImproved =
          weekly != null && weekly.ranked && (result.weekly?.improved ?? false);
      final personalImproved =
          (weekly == null || weekly.ranked) && result.improved;
      final anyImproved = weeklyImproved || personalImproved;
      // The fanfare, unless it already played when the record fell.
      if (anyImproved && !_fx.recordBroken) {
        _sound.play(RunnerSfx.record);
      } else if ((result.progress?.newCrates ?? 0) > 0) {
        _sound.play(RunnerSfx.reveal);
      }
      if (result.progress?.missions?.justCompletedAll ?? false) {
        _sound.play(RunnerSfx.jackpot);
      }
      setState(() {
        _improved = personalImproved;
        _weeklyResult = result.weekly;
        _progress = result.progress;
        if (result.progress?.missions case final m?) _missions = m;
        _board = result.leaderboard;
        _boardError = null;
      });
      // The run may have moved the own place in this month's list, in this
      // week's, or both, and may have earned crates/progress for the wardrobe.
      _loadSoon(
        weekly: weekly != null,
        monthly: weekly == null || weekly.ranked,
      );
    } catch (e) {
      if (kDebugMode) debugPrint('Bühnenlauf: Ergebnis nicht gesendet: $e');
      if (mounted && run == _run) {
        setState(() {
          _saveError = userMessage(e);
          _queued = outbox.waits(score);
        });
      }
    } finally {
      if (mounted && run == _run) setState(() => _saving = false);
      // Also without a connection: what an earlier run left to load.
      _restQuiet();
    }
  }

  /// Whether to name the keys in the pause: at a computer, or once one of
  /// them was pressed (a keyboard at a tablet).
  bool _keysUsed = false;
  bool get _keyboard =>
      _keysUsed ||
      switch (defaultTargetPlatform) {
        TargetPlatform.macOS ||
        TargetPlatform.windows ||
        TargetPlatform.linux => true,
        _ => false,
      };

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (event is KeyDownEvent) _keysUsed = true;
    if (key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.keyP) {
      if (_game.over || _settingsOpen) return KeyEventResult.ignored;
      if (event is KeyDownEvent) {
        if (_paused) {
          _startResumeCountdown();
        } else {
          _pauseRun();
        }
      }
      return KeyEventResult.handled;
    }
    if (!_holdKeys.contains(key)) return KeyEventResult.ignored;
    if (event is KeyDownEvent) {
      if (_paused) {
        _resumeIgnoredKeys.add(key);
        _startResumeCountdown();
      } else if (_resumeCountdown > 0) {
        _resumeIgnoredKeys.add(key);
      } else {
        _resumeIgnoredKeys.remove(key);
      }
    } else if (event is KeyUpEvent) {
      _resumeIgnoredKeys.remove(key);
    }
    return KeyEventResult.handled;
  }

  /// From the result back to the menu.
  void _toMenu() {
    if (!mounted || _phase != _Phase.finished) return;
    setState(() => _phase = _Phase.intro);
  }

  /// Ends a paused run without a result, after asking: like leaving the page
  /// with it, but into the menu. Not offered in a ranked attempt.
  Future<void> _leaveToMenu() async {
    if (_weeklyPlay?.ranked == true) return;
    final run = _run;
    if (!await _confirmLeaveRun(context)) return;
    if (!mounted || run != _run || _phase != _Phase.playing || _game.over) {
      return;
    }
    // Late replies to this run's start concern nobody any more.
    _run++;
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _ticker.stop();
    _sound.stopMusic();
    _perf?.finish(_wardrobe, end: 'quit');
    _perf = null;
    _missionBanner.value = null;
    setState(() {
      _phase = _Phase.intro;
      _paused = false;
      _resumeCountdown = 0;
    });
    _restQuiet();
  }

  /// Pauses an active run and asks before abandoning it (mobile back swipe,
  /// AppBar back button, or desktop NavigationRail switch).
  Future<bool> _confirmLeaveRun(BuildContext context) async {
    if (_phase != _Phase.playing || _game.over) return true;
    _pauseRun();
    final ranked = _weeklyPlay?.ranked == true;
    return confirmDestructive(
      context,
      title: ranked ? 'Wertungslauf abbrechen?' : 'Lauf abbrechen?',
      message: ranked
          ? 'Dieser Versuch der Wochenprobe wurde beim Start gezählt und geht beim Abbruch verloren.'
          : 'Dein aktueller Lauf wird abgebrochen und nicht gewertet.',
      confirmLabel: 'Abbrechen',
      cancelLabel: 'Weiterspielen',
    );
  }

  @override
  Widget build(BuildContext context) {
    final phone = runnerCoversRail(MediaQuery.sizeOf(context));
    final playing = _phase == _Phase.playing;
    final finished = _phase == _Phase.finished;
    // On a small phone or with large text "Zum Menü" keeps only its picture.
    final roomy =
        MediaQuery.sizeOf(context).width >= 360 && !StageText.isLarge(context);
    final scaffold = Scaffold(
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(kToolbarHeight),
        child: ExcludeFocus(
          excluding: playing,
          child: AppBar(
            title: finished
                ? const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Ergebnis'),
                  )
                : const Text('Bühnenlauf'),
            actions: [
              if (finished)
                if (roomy)
                  TextButton(
                    key: const ValueKey('runner-to-menu'),
                    onPressed: _toMenu,
                    child: const Text('Zum Menü'),
                  )
                else
                  IconButton(
                    key: const ValueKey('runner-to-menu'),
                    tooltip: 'Zum Menü',
                    icon: const Icon(Icons.home_outlined),
                    onPressed: _toMenu,
                  ),
              if (playing && !_game.over)
                IconButton(
                  key: const ValueKey('runner-pause-button'),
                  tooltip: _paused ? 'Fortsetzen' : 'Pause',
                  icon: Icon(_paused ? Icons.play_arrow : Icons.pause),
                  onPressed: () {
                    if (_paused) {
                      _startResumeCountdown();
                    } else {
                      _pauseRun();
                    }
                    _playFocus.requestFocus();
                  },
                ),
              IconButton(
                key: const ValueKey('runner-settings'),
                tooltip: 'Spieleinstellungen',
                icon: const Icon(Icons.settings_outlined),
                onPressed: _showSettings,
              ),
              ValueListenableBuilder(
                valueListenable: _sound.enabled,
                builder: (context, on, _) => IconButton(
                  key: const ValueKey('runner-sound'),
                  tooltip: on ? 'Ton aus' : 'Ton an',
                  isSelected: on,
                  icon: const Icon(Icons.volume_off_outlined),
                  selectedIcon: const Icon(Icons.volume_up_outlined),
                  onPressed: () {
                    _sound.setEnabled(!on);
                    if (playing) _playFocus.requestFocus();
                  },
                ),
              ),
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
      body: AnnotatedRegion(
        value: playing ? runnerBarsPlaying : runnerBarsDefault,
        child: playing
            ? _stage(context)
            : Listener(
                onPointerDown: (_) => _touched(1),
                onPointerUp: (_) => _touched(-1),
                onPointerCancel: (_) => _touched(-1),
                child: _rehearsing(context),
              ),
      ),
    );
    final guarded = DiscardGuard(
      dirty: playing && !_game.over,
      confirm: _confirmLeaveRun,
      child: playing
          ? Focus(
              key: const ValueKey('runner-play-keys'),
              focusNode: _playFocus,
              autofocus: true,
              onKeyEvent: _key,
              child: scaffold,
            )
          // Its own key: not the stage's focus node kept for the menu.
          : Focus(
              key: const ValueKey('runner-menu-keys'),
              skipTraversal: true,
              onKeyEvent: _menuKey,
              child: scaffold,
            ),
    );
    // On phones the game covers the section rail the route frame would
    // show beside it once the phone is turned (see [runnerCoversRail]).
    final controller = AppNavigationScope.controllerOf(context);
    final selection = AppNavigationScope.maybeOf(context);
    if (controller == null || selection == null) return guarded;
    return DesktopRouteFrame(
      controller: controller,
      selectedIndex: selection.value,
      enabled: !phone,
      child: guarded,
    );
  }

  /// Another training run on this week's course, with the newest ghosts;
  /// once the week is over the Wochenprobe shows the next one.
  void _trainAgain() {
    final last = _weeklyPlay;
    if (last == null) return;
    final week = _weekly?.week == last.challenge.week
        ? _weekly!
        : last.challenge;
    if (!week.currentAt(controller.now)) {
      unawaited(_openWeekly());
      return;
    }
    _play(WeeklyPlay(challenge: week));
  }

  /// The menu with the rehearsal of the next run behind it (browsers only).
  Widget _rehearsing(BuildContext context) => RunnerRehearsal.enabled
      ? RunnerRehearsalStage(
          rehearsal: _rehearsal,
          art: _art,
          reducedMotion: _systemReducedMotion,
          ghosts: _weeklyShown,
          child: _menuBody(context),
        )
      : _menuBody(context);

  /// The stage's painter, kept across rebuilds (its laid-out texts and
  /// shader stay); a new one only for another pixel ratio.
  StageRunnerPainter? _painter;
  StageRunnerPainter _stagePainter(double ratio) {
    final kept = _painter;
    if (kept != null && kept.pixelRatio == ratio) return kept;
    kept?.dispose();
    return _painter = StageRunnerPainter(
      () => _game,
      () => _fx,
      () => _art,
      _frame,
      () => _trail,
      pixelRatio: ratio,
      sceneryMotion: () => _sceneryMotion,
      reducedMotion: () => _systemReducedMotion,
      ghosts: () => _ghosts,
      ghostSkins: () => _ghostSkins,
    );
  }

  void _restartFromPause() {
    final weekly = _weeklyPlay;
    if (weekly != null && weekly.ranked) return;
    if (weekly != null) {
      _trainAgain();
    } else {
      _play();
    }
  }

  /// The stage got its size: the course is laid out to the picture's right
  /// edge at once. When the size changes during a run (a turned phone, a
  /// resized window), the run pauses until resumed. The game counts in
  /// stage heights, so the new size only scales the picture; nothing jumps.
  void _resized(Size size, double view) {
    _game.view = view;
    final last = _stageSize;
    _stageSize = size;
    if (last == null ||
        last == size ||
        _phase != _Phase.playing ||
        _game.over ||
        _paused) {
      return;
    }
    // Called while building: the pause shows in this very build.
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _resumeCountdown = 0;
    _paused = true;
    _activePointers.clear();
    _ticker.stop();
    if (_sound case final RunnerMusic music) music.pauseMusic();
  }

  /// Pauses a run in play (or cancels an active resume countdown), with its
  /// music; returns whether it transitioned into pause.
  bool _pauseRun() {
    if (_phase != _Phase.playing || _game.over || _paused) return false;
    _countdownTimer?.cancel();
    _countdownTimer = null;
    setState(() {
      _paused = true;
      _resumeCountdown = 0;
    });
    _activePointers.clear();
    _ticker.stop();
    if (_sound case final RunnerMusic music) music.pauseMusic();
    return true;
  }

  /// Starts the 3-2-1 countdown from pause without triggering lift on resume.
  void _startResumeCountdown() {
    if (!_paused || _settingsOpen || _phase != _Phase.playing || _game.over) {
      return;
    }
    _countdownTimer?.cancel();
    _activePointers.clear();
    _resumeIgnoredKeys.addAll(
      HardwareKeyboard.instance.logicalKeysPressed.where(_holdKeys.contains),
    );
    final step = StageRunnerScreen.resumeCountdownStep;
    if (step <= Duration.zero) {
      setState(() {
        _paused = false;
        _resumeCountdown = 0;
      });
      _finishResume();
      return;
    }
    setState(() {
      _paused = false;
      _resumeCountdown = 3;
    });
    _countdownTimer = Timer.periodic(step, (timer) {
      if (!mounted || _phase != _Phase.playing || _game.over || _paused) {
        timer.cancel();
        if (identical(_countdownTimer, timer)) _countdownTimer = null;
        return;
      }
      if (_resumeCountdown > 1) {
        setState(() => _resumeCountdown--);
      } else {
        timer.cancel();
        if (identical(_countdownTimer, timer)) _countdownTimer = null;
        _finishResume();
      }
    });
  }

  /// Runs on after the resume countdown, from the first fresh frame.
  void _finishResume() {
    if (!mounted || _phase != _Phase.playing || _game.over) return;
    if (_resumeCountdown != 0) setState(() => _resumeCountdown = 0);
    _activePointers.clear();
    _lastFrame = Duration.zero;
    _ticker.start();
    if (_sound case final RunnerMusic music) music.resumeMusic();
    _playFocus.requestFocus();
  }
}

/// Lightweight signal that marks the stage painter dirty without boxing or
/// comparing frame numbers every tick.
class _FrameSignal extends ChangeNotifier {
  void tick() => notifyListeners();
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../shared/layout/breakpoints.dart';
import '../../../../shared/widgets.dart';
import '../../../../shared/widgets/one_line_segmented_button.dart';
import '../../../scripts/ui/widgets/reader_sheet_frame.dart';
import '../../domain/planning/printouts.dart';
import '../../domain/planning/read_through.dart';
import '../../domain/planning/scene_plan.dart';
import '../../domain/planning/script_timeline.dart';
import '../../domain/planning/source_memo.dart';
import '../../domain/script_editor.dart';
import '../../domain/script_source.dart';
import 'planning_parts.dart';
import 'reading/reading_setup.dart';
import 'reading/script_speaker.dart';

part 'reading/reading_settings.dart';
part 'reading/reading_stage.dart';

/// Going through the play line by line, together or alone: the line that is
/// on stands large, the clock measures. In a browser the device can read it
/// aloud, with a voice of its own for every role.
class ReadThroughScreen extends StatefulWidget {
  const ReadThroughScreen({
    super.key,
    required this.editor,
    this.fromSceneId,
    this.fromBlockId,
    this.onOpenBlock,
    @visibleForTesting this.speaker,
    @visibleForTesting this.now,
  });
  final ScriptEditor editor;

  /// Where to begin; without both at the start of the play.
  final String? fromSceneId, fromBlockId;

  /// Called after the page was left for the line it stood at.
  final ValueChanged<String>? onOpenBlock;
  final ScriptSpeaker? speaker;
  final DateTime Function()? now;

  @override
  State<ReadThroughScreen> createState() => _ReadThroughScreenState();
}

class _ReadThroughScreenState extends State<ReadThroughScreen> {
  late final _setup = ReadingSetup.of(widget.editor.productionId);
  late final _speaker = widget.speaker ?? ScriptSpeaker.ofPlatform();
  late final _reader = LineReader(_speaker);
  late final _clock = ReadingClock(widget.now ?? DateTime.now);
  final _keys = FocusNode(debugLabel: 'read-through');
  final _memo = SourceMemo((source) => source.played);
  late ScriptSource _played;
  late Map<String, SourceRole> _roles;
  late List<ReadStep> _steps;
  late final _scroll = ScrollController();

  /// Beyond the last step the reading is over.
  int _at = 0;

  /// Goes on by itself, read aloud or silent.
  bool _runs = false;

  /// Waits at a line the readers speak themselves.
  bool _waits = false;

  /// The device refused to read; the reading goes on without it.
  bool _refused = false;
  Timer? _tick, _advance;

  bool get _over => _at >= _steps.length;
  ReadStep? get _step => _over ? null : _steps[_at];
  bool get _aloud => _setup.aloud && !_refused && _speaker.voices.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _read();
    _at = firstStep(
      _steps,
      _played,
      sceneId: widget.fromSceneId,
      blockId: widget.fromBlockId,
    );
    widget.editor.structure.addListener(_changed);
    _speaker.addListener(_voicesChanged);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_clock.running) _seconds.value++;
      // A word corrected meanwhile is not announced.
      _changed();
    });
  }

  /// Moves on with the clock, so that a second only builds the time anew.
  final _seconds = ValueNotifier(0);

  @override
  void dispose() {
    widget.editor.structure.removeListener(_changed);
    _speaker.removeListener(_voicesChanged);
    _tick?.cancel();
    _advance?.cancel();
    _reader.stop();
    if (widget.speaker == null) _speaker.dispose();
    _keys.dispose();
    _scroll.dispose();
    _seconds.dispose();
    super.dispose();
  }

  void _read() {
    _played = _memo.of(widget.editor.source);
    _roles = {for (final r in _played.roles) r.id: r};
    _steps = readSteps(_played, directions: _setup.directions);
  }

  /// The script changed meanwhile: stay with the line that is on.
  void _changed() {
    if (identical(_memo.of(widget.editor.source), _played)) return;
    setState(_readAgain);
  }

  void _readAgain() {
    final step = _step;
    _read();
    if (step == null) {
      _at = _steps.length;
      return;
    }
    final same = _steps.indexWhere(
      (s) => s.scene.id == step.scene.id && s.block?.id == step.block?.id,
    );
    _at = same >= 0
        ? same
        : firstStep(
            _steps,
            _played,
            sceneId: step.scene.id,
            blockId: step.block?.id,
          );
  }

  void _voicesChanged() {
    if (mounted) setState(() {});
  }

  // ------------------------------------------------------------ going on

  void _go(int index) {
    final to = index.clamp(0, _steps.length);
    if (to == _at) return;
    if (to > _at && _step != null) _clock.finished(_step!);
    setState(() {
      _at = to;
      if (_over) {
        _runs = false;
        _clock.pause();
      } else {
        _clock.enter(_step!.scene.id);
        // The first step on starts the clock.
        if (!_clock.running) _clock.start(_step!.scene.id);
      }
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _play();
  }

  void _next() => _go(_at + 1);
  void _back() => _go(_at - 1);

  void _toggleRun() {
    setState(() {
      _runs = !_runs;
      if (_runs) {
        if (_over) _at = 0;
        _clock.start(_step!.scene.id);
      } else {
        _clock.pause();
      }
    });
    _play();
  }

  void _toggleClock() => setState(() {
    if (_clock.running) {
      _clock.pause();
      _runs = false;
      _play();
    } else if (_step case final step?) {
      _clock.start(step.scene.id);
    }
  });

  /// Takes up the line that is on, or falls silent.
  void _play() {
    _advance?.cancel();
    _reader.stop();
    final step = _step;
    final waits =
        _runs &&
        step?.block?.kind == BlockKind.dialogue &&
        step!.block!.roles.any(_setup.mine.contains);
    if (waits != _waits) setState(() => _waits = waits);
    if (!_runs || step == null || waits) return;
    if (_aloud) {
      final parts = _partsOf(step);
      final done = ValueNotifier(false);
      void goOn() {
        if (done.value || !mounted) return;
        done.value = true;
        _after(const Duration(milliseconds: 250));
      }

      // Some browsers never tell the end of a line.
      _advance = Timer(
        step.estimate * (3 / _setup.speed) + const Duration(seconds: 10),
        goOn,
      );
      _reader.read(
        parts,
        speed: _setup.speed,
        onDone: (ok) {
          if (!mounted) return;
          if (ok) return goOn();
          setState(() => _refused = true);
          _play();
        },
      );
      return;
    }
    _after(
      step.isHeading
          ? const Duration(milliseconds: 1500)
          : step.estimate * (1 / _setup.speed),
    );
  }

  void _after(Duration time) {
    _advance?.cancel();
    _advance = Timer(time, () {
      if (mounted && _runs) _next();
    });
  }

  List<({String text, RoleVoice voice})> _partsOf(ReadStep step) {
    final voices = _speaker.voices.length;
    RoleVoice voice(String id) => _setup.voiceOf(id, _played.roles, voices);
    final block = step.block;
    if (block == null) {
      return [
        if (_setup.directions)
          (
            text: '${sceneLabel(step.scene)}. ${step.scene.title}',
            voice: voice(ReadingSetup.narrator),
          ),
      ];
    }
    return [
      for (final part in spokenParts(block, directions: _setup.directions))
        (
          text: part.text,
          voice: voice(
            part.aside
                ? ReadingSetup.narrator
                : block.roles.firstOrNull ?? ReadingSetup.narrator,
          ),
        ),
    ];
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.pageDown) {
      _next();
    } else if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.pageUp) {
      _back();
    } else if (key == LogicalKeyboardKey.home) {
      _go(0);
    } else if (key == LogicalKeyboardKey.escape) {
      Navigator.maybePop(context);
    } else if (event is KeyDownEvent &&
        // On a button these press it.
        node.hasPrimaryFocus &&
        (key == LogicalKeyboardKey.space || key == LogicalKeyboardKey.enter)) {
      _runs && !_waits && key == LogicalKeyboardKey.space
          ? _toggleRun()
          : _next();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // --------------------------------------------------------------- page

  Future<void> _openSettings() async {
    final ran = _runs;
    if (_runs) _toggleRun();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ReadingSettings(
        setup: _setup,
        speaker: _speaker,
        roles: _played.roles,
        speaking: {for (final s in _steps) ...?s.block?.roles},
      ),
    );
    _reader.stop();
    if (!mounted) return;
    setState(() {
      _refused = false;
      _readAgain();
    });
    if (ran && !_over) _toggleRun();
  }

  void _openTimes() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => ReaderSheetFrame(
      title: 'Gemessene Zeit',
      child: ListView(
        shrinkWrap: true,
        padding: ReaderSheetFrame.padding,
        children: [_Times(clock: _clock, played: _played)],
      ),
    ),
  );

  void _openInScript() {
    final step = _step;
    final id =
        step?.block?.id ??
        _played.blocks
            .where((b) => b.sceneId == step?.scene.id)
            .firstOrNull
            ?.id;
    if (id == null) return;
    Navigator.pop(context);
    widget.onOpenBlock!(id);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final step = _step;
    return Focus(
      focusNode: _keys,
      autofocus: true,
      onKeyEvent: _key,
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          leading: IconButton(
            tooltip: 'Leseprobe beenden',
            onPressed: () => Navigator.maybePop(context),
            icon: const Icon(Icons.close_rounded),
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Leseprobe',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              if (step != null)
                Text(
                  sceneName(step.scene),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          actions: [
            if (widget.onOpenBlock != null && step != null)
              IconButton(
                tooltip: 'Im Manuskript zeigen',
                onPressed: _openInScript,
                icon: const Icon(Icons.edit_note_rounded),
              ),
            IconButton(
              tooltip: 'Stimmen und Einstellungen',
              onPressed: _openSettings,
              icon: const Icon(Icons.tune_rounded),
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(3),
            child: ExcludeSemantics(
              child: LinearProgressIndicator(
                minHeight: 3,
                value: _steps.isEmpty ? 0 : _at / _steps.length,
                backgroundColor: scheme.onSurface.withValues(alpha: .08),
              ),
            ),
          ),
        ),
        body: _steps.isEmpty
            ? const Center(
                child: EmptyState(
                  icon: Icons.record_voice_over_outlined,
                  title: 'Noch nichts zu lesen',
                  message: 'Sobald eine Zeile Text dasteht, geht es los.',
                ),
              )
            : _over
            ? _finished(context)
            : _ReadingStage(
                steps: _steps,
                at: _at,
                roles: _roles,
                mine: _waits,
                scroll: _scroll,
                onGo: _go,
              ),
        bottomNavigationBar: _steps.isEmpty ? null : _bar(context),
      ),
    );
  }

  Widget _finished(BuildContext context) => ListView(
    padding: pagePaddingFor(context),
    children: [
      const EmptyState(
        icon: Icons.flag_outlined,
        title: 'Geschafft. Das war die letzte Zeile.',
      ),
      _Times(clock: _clock, played: _played),
    ],
  );

  static EdgeInsets pagePaddingFor(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final margin = StageSpace.pageForWidth(width);
    final side = ((width - Breakpoints.readableWidth) / 2).clamp(
      margin,
      double.infinity,
    );
    return EdgeInsets.fromLTRB(side, StageSpace.m, side, StageSpace.xl);
  }

  Widget _bar(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final large = StageText.isLarge(context);
    final narrow = MediaQuery.sizeOf(context).width < 480 || large;
    final run = _runs
        ? 'Anhalten'
        : _aloud
        ? 'Vorlesen'
        : 'Von selbst weiter';
    final time = ListenableBuilder(
      listenable: _seconds,
      builder: (context, _) => TextButton.icon(
        style: TextButton.styleFrom(
          foregroundColor: scheme.onSurface,
          minimumSize: const Size(44, 44),
          padding: const EdgeInsets.symmetric(horizontal: StageSpace.s),
        ),
        onPressed: _openTimes,
        icon: Icon(
          _clock.running ? Icons.timer_outlined : Icons.timer_off_outlined,
          size: 20,
        ),
        label: Text(
          clockTime(_clock.total),
          semanticsLabel: 'Gemessen: ${clockTime(_clock.total)}',
          style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
        ),
      ),
    );
    // Appears with the first step; the time runs from there on by itself.
    final pause = !_clock.running && _clock.total == Duration.zero
        ? null
        : IconButton(
            tooltip: _clock.running ? 'Zeit anhalten' : 'Zeit laufen lassen',
            onPressed: _over ? null : _toggleClock,
            icon: Icon(
              _clock.running ? Icons.pause_rounded : Icons.play_arrow_rounded,
            ),
          );
    final play = narrow
        ? IconButton.filledTonal(
            key: const ValueKey('read-run'),
            tooltip: run,
            style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: _toggleRun,
            icon: Icon(_runIcon),
          )
        : FilledButton.tonalIcon(
            key: const ValueKey('read-run'),
            onPressed: _toggleRun,
            icon: Icon(_runIcon),
            label: Text(run),
          );
    final back = IconButton.outlined(
      tooltip: 'Zurück',
      style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
      onPressed: _at == 0 ? null : _back,
      icon: const Icon(Icons.arrow_back_rounded),
    );
    final next = FilledButton(
      key: const ValueKey('read-next'),
      onPressed: _over ? () => Navigator.maybePop(context) : _next,
      child: Text(_over ? 'Fertig' : 'Weiter'),
    );
    return Material(
      color: theme.cardTheme.color,
      shape: Border(
        top: BorderSide(color: scheme.outlineVariant.withValues(alpha: .6)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: StageSpace.m,
            vertical: StageSpace.s,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_runs && _setup.aloud && !_aloud && _speaker.supported)
                Padding(
                  padding: const EdgeInsets.only(bottom: StageSpace.s),
                  child: Text(
                    _refused
                        ? 'Das Vorlesen hat nicht geklappt. Es geht stumm '
                              'weiter.'
                        : _noVoice,
                    style: StageText.note.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              if (large)
                Wrap(
                  spacing: StageSpace.s,
                  runSpacing: StageSpace.s,
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [time, ?pause, back, play, next],
                )
              else
                Row(
                  children: [
                    time,
                    ?pause,
                    const Spacer(),
                    play,
                    const SizedBox(width: StageSpace.s),
                    back,
                    const SizedBox(width: StageSpace.s),
                    next,
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  IconData get _runIcon => _runs
      ? Icons.stop_rounded
      : _aloud
      ? Icons.volume_up_outlined
      : Icons.slideshow_rounded;
}

const _noVoice =
    'Dieses Gerät hat keine eigene deutsche Stimme. Es geht stumm weiter.';

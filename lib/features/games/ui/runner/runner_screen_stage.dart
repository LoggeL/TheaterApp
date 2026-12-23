part of '../stage_runner_screen.dart';

/// Puts the numbers right above the playing field when the house has room
/// for them (tall pictures), else over its top edge, inside the safe area;
/// always [height] high, so they are their own relayout boundary.
class _HudLayout extends SingleChildLayoutDelegate {
  _HudLayout(this.pad, this.pixelRatio, this.height, {this.below = 0});
  final EdgeInsets pad;
  final double pixelRatio, height;

  /// How far below the numbers a further line goes.
  final double below;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.tight(
        Size(max(0, constraints.maxWidth - pad.horizontal - 40), height),
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) => Offset(
    pad.left + 20,
    max(pad.top + 4, stageLayout(size, pixelRatio).top - 52) + below,
  );

  @override
  bool shouldRelayout(_HudLayout old) =>
      old.pad != pad ||
      old.pixelRatio != pixelRatio ||
      old.height != height ||
      old.below != below;
}

/// The stage with the numbers over it.
extension _RunnerStage on _StageRunnerScreenState {
  /// The weekly line under the numbers: which run this is and how far the
  /// best of the week is ahead (or behind).
  String _weeklyHud(WeeklyPlay play, int score) {
    final mode = play.ranked
        ? 'Wertungslauf · Versuch ${play.attempt}/${play.challenge.max}'
        : 'Training';
    final top = play.challenge.leaderboard.firstOrNull;
    if (top == null) return mode;
    final gap = top.score - score;
    if (top.me) {
      return gap > 0
          ? '$mode · Bestwert: noch $gap'
          : gap == 0
          ? '$mode · gleichauf mit deinem Bestwert'
          : '$mode · ${-gap} über deinem Bestwert';
    }
    return gap > 0
        ? '$mode · ${top.name}: noch $gap'
        : gap == 0
        ? '$mode · gleichauf mit ${top.name}'
        : '$mode · ${-gap} vor ${top.name}';
  }

  /// The stage fills the whole area below the app bar, in every
  /// orientation, and all of it takes the touch, so a thumb anywhere flies.
  /// The numbers and the hint lie on the picture, inside the safe area.
  Widget _stage(BuildContext context) {
    final theme = Theme.of(context);
    final pad = MediaQuery.paddingOf(context);
    final ratio = MediaQuery.devicePixelRatioOf(context);
    // A sharp shadow: a blurred one costs Impeller an offscreen pass with a
    // blur each time the numbers change, several times a second.
    const shadow = [Shadow(color: Color(0xCC000000), offset: Offset(0, 1.5))];
    final number = theme.textTheme.titleLarge?.copyWith(
      color: const Color(0xFFFFF1D6),
      shadows: shadow,
    );
    final scaler = MediaQuery.textScalerOf(context);
    final weekly = _weeklyPlay;
    final missionRowTop = scaler.scale(weekly != null ? 58 : 38);
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        if (_paused || _resumeCountdown > 0) return;
        _activePointers.add(event.pointer);
        if (kIsWeb) {
          if (_sound case final RunnerMusic music) {
            music.resumeMusic();
          }
        }
      },
      onPointerUp: (event) => _activePointers.remove(event.pointer),
      onPointerCancel: (event) => _activePointers.remove(event.pointer),
      // Only the picture is built by its size. The numbers live outside the
      // LayoutBuilder: a rebuild inside it (each new number) would lay out
      // the builder again, and with it the page, which then repaints whole.
      child: Stack(
        children: [
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = constraints.biggest;
                _resized(size, stageLayout(size, ratio).view);
                return RepaintBoundary(
                  child: Semantics(
                    label: 'Bühnenlauf-Spielfläche',
                    hint: 'Gedrückt halten zum Steigen',
                    child: CustomPaint(
                      key: const ValueKey('runner-stage'),
                      size: Size.infinite,
                      painter: _stagePainter(ratio),
                    ),
                  ),
                );
              },
            ),
          ),
          // Layers of their own with a fixed size: new numbers lay out and
          // repaint only them, not the page with its app bar (and the rail
          // on wide screens).
          Positioned.fill(
            child: CustomSingleChildLayout(
              delegate: _HudLayout(pad, ratio, scaler.scale(36)),
              child: RepaintBoundary(
                key: const ValueKey('runner-hud'),
                child: ValueListenableBuilder(
                  valueListenable: _hud,
                  builder: (context, hud, _) => Row(
                    children: [
                      Expanded(
                        child: Text(
                          hud.$1 == 1 ? '1 Punkt' : '${hud.$1} Punkte',
                          maxLines: 1,
                          softWrap: false,
                          style: number,
                        ),
                      ),
                      Text(
                        '${hud.$2} m',
                        maxLines: 1,
                        softWrap: false,
                        style: number,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // The Wochenprobe's line right below the numbers, a layer of its
          // own like them.
          if (weekly != null)
            Positioned.fill(
              child: CustomSingleChildLayout(
                delegate: _HudLayout(
                  pad,
                  ratio,
                  scaler.scale(20),
                  below: scaler.scale(36),
                ),
                child: RepaintBoundary(
                  key: const ValueKey('runner-weekly-hud'),
                  child: ValueListenableBuilder(
                    valueListenable: _hud,
                    builder: (context, hud, _) => Text(
                      _weeklyHud(weekly, hud.$1),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: const Color(0xE6FFF1D6),
                        shadows: shadow,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          // Mission completion banner or compact live mission pill below the
          // numbers (and below the weekly line when active), never colliding
          // with score/metres.
          if (_missionsOn)
            Positioned.fill(
              child: CustomSingleChildLayout(
                delegate: _HudLayout(
                  pad,
                  ratio,
                  scaler.scale(30),
                  below: missionRowTop,
                ),
                child: RepaintBoundary(
                  child: ValueListenableBuilder(
                    valueListenable: _missionBanner,
                    builder: (context, made, _) => AnimatedSwitcher(
                      duration: _systemReducedMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 250),
                      child: made != null
                          ? Align(
                              key: ValueKey('banner-${made.slot}'),
                              alignment: AlignmentDirectional.centerStart,
                              child: MissionBanner(made, names: _pickupNames),
                            )
                          : ValueListenableBuilder(
                              key: const ValueKey('live-slot'),
                              valueListenable: _liveMission,
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.flag_outlined,
                                    size: 14,
                                    color: StageTheme.orange,
                                  ),
                                  SizedBox(width: 5),
                                ],
                              ),
                              builder: (context, live, icon) => live == null
                                  ? const SizedBox.shrink()
                                  : Align(
                                      alignment:
                                          AlignmentDirectional.centerStart,
                                      child: DecoratedBox(
                                        key: const ValueKey(
                                          'runner-mission-live',
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xB3151A17),
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 3,
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              icon!,
                                              // Smaller rather than cut: the
                                              // unit stands at the end.
                                              Flexible(
                                                child: FittedBox(
                                                  fit: BoxFit.scaleDown,
                                                  child: Text(
                                                    live,
                                                    maxLines: 1,
                                                    softWrap: false,
                                                    style: theme
                                                        .textTheme
                                                        .labelMedium
                                                        ?.copyWith(
                                                          color: const Color(
                                                            0xFFFFF1D6,
                                                          ),
                                                          shadows: shadow,
                                                        ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          if (_unrankedOffline && weekly?.ranked != true)
            Positioned.fill(
              child: CustomSingleChildLayout(
                delegate: _HudLayout(
                  pad,
                  ratio,
                  scaler.scale(24),
                  below: missionRowTop + (_missionsOn ? scaler.scale(32) : 0),
                ),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: DecoratedBox(
                    key: const ValueKey('runner-offline-warning'),
                    decoration: BoxDecoration(
                      color: const Color(0xCC5E1714),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      child: Text(
                        'Offline · zählt nicht für die Bestenliste',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: const Color(0xFFFFF1D6),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            left: pad.left + 20,
            right: pad.right + 20,
            bottom: pad.bottom + 10,
            child: RepaintBoundary(
              child: Text(
                'Halten zum Steigen',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: const Color(0xCCFFF1D6),
                  shadows: shadow,
                ),
              ),
            ),
          ),
          // Over everything. Laid out after the picture, so a pause that its
          // new size caused (see [_resized]) shows in the very same frame.
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (_paused) {
                  return _pauseOverlay(
                    context,
                    theme,
                    number,
                    shadow,
                    constraints,
                  );
                }
                if (_resumeCountdown > 0) {
                  return _countdownOverlay(context, theme, shadow);
                }
                return const SizedBox.shrink();
              },
            ),
          ),
        ],
      ),
    );
  }
}

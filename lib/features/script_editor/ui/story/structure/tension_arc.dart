import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../domain/planning/script_timeline.dart' show aboutTime;
import '../kit/kit.dart';
import 'arc_geometry.dart';
import 'arc_painter.dart';
import 'structure_plan.dart';

/// The arc of the play, to look at and to bend: drag a dot, or use the arrow
/// keys. Everything it does the list of scenes can do as well.
class TensionArc extends StatefulWidget {
  const TensionArc({
    super.key,
    required this.plan,
    required this.latest,
    required this.focus,
    this.scene,
    this.act,
    this.strand,
    required this.onScene,
    required this.onAct,
    required this.onLevel,
    required this.onMoveAct,
    required this.onOpen,
  });
  final StructurePlan plan;

  /// The play and the chosen scene as they are right now: keys may come
  /// faster than the arc is built anew.
  final ({StructurePlan plan, String? scene}) Function() latest;

  /// The arc has the keys while this has the focus.
  final FocusNode focus;

  /// What is chosen.
  final String? scene, act;

  /// Its steps stand below the arc.
  final StoryCard? strand;
  final ValueChanged<String> onScene, onAct;
  final void Function(ArcScene scene, int? level) onLevel;

  /// Lets an act begin with the scene at this place.
  final void Function(ArcAct act, int to) onMoveAct;

  /// Goes to the text of a scene.
  final ValueChanged<String> onOpen;

  /// Below this width the words of the levels take up too much of the arc.
  static const compact = 620.0;

  @override
  State<TensionArc> createState() => _TensionArcState();
}

class _TensionArcState extends State<TensionArc> {
  final _scroll = ScrollController();
  late ArcGeometry _geometry;

  /// Where the mouse is, and what is being dragged where to.
  int? _hover;
  bool _overDot = false, _overEdge = false;
  ({int scene, int? level})? _drag;
  ({ArcAct act, int to})? _shift;

  /// What the last press could begin to drag.
  int? _grip;
  ArcAct? _edge;

  StructurePlan get _plan => widget.plan;
  FocusNode get _focus => widget.focus;
  int? get _chosen => _plan.scene(widget.scene)?.index;

  @override
  void didUpdateWidget(TensionArc oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.plan != _plan) {
      _hover = null;
      // Somebody else may have moved the scene meanwhile, or taken it away.
      final before = oldWidget.plan.scenes;
      int? now(int? scene) => scene == null || scene >= before.length
          ? null
          : _plan.scene(before[scene].id)?.index;
      _grip = now(_grip);
      if (_drag case final drag?) {
        final scene = now(drag.scene);
        _drag = scene == null ? null : (scene: scene, level: drag.level);
      }
      if (_shift case final shift?) {
        final act = _plan.act(shift.act.card!.id), to = now(shift.to);
        _shift = act == null || to == null ? null : (act: act, to: to);
      }
    }
    if (oldWidget.scene != widget.scene) _reveal(widget.scene);
    if (oldWidget.act != widget.act) {
      if (_plan.act(widget.act) case final act? when act.length > 0) {
        _reveal(_plan.scenes[act.from].id, begin: true);
      }
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Scrolls sideways to a scene.
  void _reveal(String? id, {bool begin = false}) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final scene = _plan.scene(id)?.index;
        if (!mounted || scene == null || !_scroll.hasClients) return;
        final position = _scroll.position;
        if (position.maxScrollExtent <= 0) return;
        final from = _geometry.edges[scene], to = _geometry.edges[scene + 1];
        final view = position.viewportDimension;
        final target = begin
            ? from
            : from - 24 < position.pixels
            ? from - 24
            : to + 24 > position.pixels + view
            ? to + 24 - view
            : null;
        if (target == null) return;
        final goal = target.clamp(0.0, position.maxScrollExtent);
        if (MediaQuery.disableAnimationsOf(context)) {
          return _scroll.jumpTo(goal);
        }
        _scroll.animateTo(
          goal,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
        );
      });

  // --------------------------------------------------------------- Mouse

  bool _nearDot(Offset at, double reach, int scene) {
    if (scene >= _plan.scenes.length) return false;
    final dot = Offset(
      _geometry.centerOf(scene),
      _geometry.yOf(_plan.scenes[scene].level),
    );
    return (at - dot).distance <= reach;
  }

  /// The act whose beginning is at [at].
  ArcAct? _edgeAt(Offset at, double reach) {
    if (at.dy > _geometry.strip) return null;
    ArcAct? found;
    var best = reach;
    for (final act in _plan.realActs) {
      if (act.from == 0 || act.length == 0) continue;
      final away = (_geometry.edges[act.from] - at.dx).abs();
      if (away > best) continue;
      best = away;
      found = act;
    }
    return found;
  }

  static double _reach(PointerDeviceKind kind) =>
      kind == PointerDeviceKind.mouse ? 14 : 26;

  /// A finger only moves the dot it has chosen before; else one could not
  /// scroll past the arc without bending it.
  bool _takesDot(PointerDownEvent event) {
    final at = event.localPosition,
        mouse = event.kind == PointerDeviceKind.mouse;
    final scene = mouse ? _geometry.sceneAt(at.dx) : _chosen;
    if (scene == null || !_nearDot(at, _reach(event.kind), scene)) return false;
    _grip = scene;
    return true;
  }

  bool _takesEdge(PointerDownEvent event) {
    final act = _edgeAt(event.localPosition, _reach(event.kind));
    if (act == null) return false;
    _edge = act;
    return true;
  }

  void _hovered(PointerHoverEvent event) {
    final at = event.localPosition;
    final edge = _edgeAt(at, _reach(event.kind)) != null;
    final scene = at.dy < _geometry.strip ? null : _geometry.sceneAt(at.dx);
    final dot = scene != null && _nearDot(at, _reach(event.kind), scene);
    if (scene == _hover && dot == _overDot && edge == _overEdge) return;
    setState(() {
      _hover = scene;
      _overDot = dot;
      _overEdge = edge;
    });
  }

  void _left() => setState(() {
    _hover = null;
    _overDot = _overEdge = false;
  });

  void _tapped(TapUpDetails details) {
    final at = details.localPosition;
    _focus.requestFocus();
    final scene = _geometry.sceneAt(at.dx);
    if (at.dy < _geometry.strip) {
      final act = _plan.actAt(scene)?.card;
      if (act != null) return widget.onAct(act.id);
    }
    widget.onScene(_plan.scenes[scene].id);
  }

  void _dotStart() {
    final scene = _grip;
    if (scene == null || scene >= _plan.scenes.length) return;
    _focus.requestFocus();
    widget.onScene(_plan.scenes[scene].id);
    setState(() => _drag = (scene: scene, level: _plan.scenes[scene].level));
  }

  void _dotMove(DragUpdateDetails details) {
    final drag = _drag;
    if (drag == null) return;
    final level = _geometry.levelAt(details.localPosition.dy);
    if (level == drag.level) return;
    setState(() => _drag = (scene: drag.scene, level: level));
  }

  void _dotEnd() {
    final drag = _drag;
    if (drag == null) return;
    setState(() => _drag = null);
    widget.onLevel(_plan.scenes[drag.scene], drag.level);
  }

  void _edgeStart() {
    final act = _edge == null ? null : _plan.act(_edge!.card!.id);
    if (act != null) setState(() => _shift = (act: act, to: act.from));
  }

  void _edgeMove(DragUpdateDetails details) {
    final shift = _shift;
    if (shift == null) return;
    final room = _plan.roomOf(shift.act);
    final to = _geometry
        .beginAt(details.localPosition.dx)
        .clamp(room.first, math.max(room.first, room.last))
        .toInt();
    if (to != shift.to) setState(() => _shift = (act: shift.act, to: to));
  }

  void _edgeEnd() {
    final shift = _shift;
    if (shift == null) return;
    setState(() => _shift = null);
    if (shift.to != shift.act.from) widget.onMoveAct(shift.act, shift.to);
  }

  // ---------------------------------------------------------------- Keys

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    final (:plan, scene: id) = widget.latest();
    if (event is KeyUpEvent || plan.scenes.isEmpty) {
      return KeyEventResult.ignored;
    }
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isMetaPressed || keys.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final last = plan.scenes.length - 1;
    final scene = plan.scene(id), chosen = scene?.index;
    void go(int to) {
      final next = plan.scenes[to.clamp(0, last)];
      widget.onScene(next.id);
      announce(context, '${next.name}, ${_word(next.level)}');
    }

    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowLeft when keys.isShiftPressed:
        _nudge(plan, chosen, -1);
      case LogicalKeyboardKey.arrowRight when keys.isShiftPressed:
        _nudge(plan, chosen, 1);
      case LogicalKeyboardKey.arrowLeft:
        go((chosen ?? 1) - 1);
      case LogicalKeyboardKey.arrowRight:
        go((chosen ?? -1) + 1);
      case LogicalKeyboardKey.home:
        go(0);
      case LogicalKeyboardKey.end:
        go(last);
      case LogicalKeyboardKey.arrowUp:
        if (scene == null) return _first(go);
        if (scene.level != 5) _say(scene, (scene.level ?? 0) + 1);
      case LogicalKeyboardKey.arrowDown:
        if (scene == null) return _first(go);
        if (scene.level case final level?) {
          _say(scene, level == 1 ? null : level - 1);
        }
      case LogicalKeyboardKey.delete || LogicalKeyboardKey.backspace
          when scene != null:
        if (scene.level != null) _say(scene, null);
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter
          when scene != null:
        widget.onOpen(scene.id);
      default:
        final level = int.tryParse(event.character ?? '');
        if (scene == null || level == null || level < 1 || level > 5) {
          return KeyEventResult.ignored;
        }
        _say(scene, level);
    }
    return KeyEventResult.handled;
  }

  KeyEventResult _first(void Function(int) go) {
    go(0);
    return KeyEventResult.handled;
  }

  void _say(ArcScene scene, int? level) {
    widget.onLevel(scene, level);
    announce(context, _word(level));
  }

  /// Moves the beginning of the act the chosen scene is in.
  void _nudge(StructurePlan plan, int? scene, int by) {
    final act = plan.actAt(scene ?? 0);
    if (act == null || act.card == null) return;
    final room = plan.roomOf(act), to = act.from + by;
    if (to >= room.first && to <= room.last) widget.onMoveAct(act, to);
  }

  static String _word(int? level) =>
      choicesOf('level')[level == null ? '' : '$level']!;

  // --------------------------------------------------------------- Build

  List<int?>? _levels;
  List<List<StoryCard>>? _lanes;
  List<ArcSpan>? _spans;
  Object? _levelsFor, _lanesFor, _spansFor;

  /// The same list as long as nothing in it changes, so that only then the
  /// arc is painted anew.
  void _prepare() {
    final strand = widget.strand?.id;
    if (_levels == null || _levelsFor != (_plan, _drag)) {
      _levelsFor = (_plan, _drag);
      _levels = [
        for (final scene in _plan.scenes)
          _drag?.scene == scene.index ? _drag!.level : scene.level,
      ];
    }
    if (_lanes == null || _lanesFor != (_plan, strand)) {
      _lanesFor = (_plan, strand);
      _lanes = [
        for (final scene in _plan.scenes)
          [
            for (final beat in scene.beats)
              if (beat.strand == strand) beat,
          ],
      ];
    }
    if (_spans == null || _spansFor != (_plan, _shift)) {
      _spansFor = (_plan, _shift);
      final shift = _shift;
      final begins = [
        for (final act in _plan.acts)
          act.card != null && act.card!.id == shift?.act.card!.id
              ? shift!.to
              : act.from,
      ];
      _spans = [
        for (final (i, act) in _plan.acts.indexed)
          (
            id: act.card?.id,
            name: act.name,
            from: begins[i],
            to: i + 1 < begins.length ? begins[i + 1] : _plan.scenes.length,
          ),
      ];
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: _build);

  Widget _build(BuildContext context, BoxConstraints box) {
    _prepare();
    final compact =
        box.maxWidth < TensionArc.compact || StageText.isLarge(context);
    final look = ArcLook.of(
      context,
      scaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
    );
    final axis = compact ? 28.0 : _wordWidth(look) + StageSpace.m;
    final room = math.max(box.maxWidth - axis, 1.0);
    final geometry = _geometry = ArcGeometry(
      plan: _plan,
      width: math.max(room, _plan.scenes.length * (compact ? 28 : 12)),
      line: look.lineHeight,
      gap: compact ? 26 : 30,
      lanes: _lanes!
          .fold(0, (most, beats) => math.max(most, beats.length))
          .clamp(0, 3),
    );
    final arc = MouseRegion(
      cursor: _shift != null || _overEdge
          ? SystemMouseCursors.resizeColumn
          : _drag != null || _overDot
          ? SystemMouseCursors.resizeUpDown
          : SystemMouseCursors.click,
      onHover: _hovered,
      onExit: (_) => _left(),
      child: _gestures(
        ListenableBuilder(
          listenable: _focus,
          builder: (context, _) => CustomPaint(
            size: Size(geometry.width, geometry.height),
            painter: ArcPainter(
              plan: _plan,
              geometry: geometry,
              look: look,
              levels: _levels!,
              spans: _spans!,
              lanes: _lanes!,
              laneColor: widget.strand?.color ?? '',
              chosen: _drag?.scene ?? _chosen,
              act: widget.act,
              hover: _hover,
              focused: _focus.hasFocus && _byKeys,
              handles: !compact,
              grabbed: _shift?.act.card!.id,
              view: _scroll,
              onLevel: (scene, level) =>
                  widget.onLevel(_plan.scenes[scene], level),
              onFocus: (scene) => widget.onScene(_plan.scenes[scene].id),
            ),
          ),
        ),
      ),
    );
    return Focus(
      focusNode: _focus,
      onKeyEvent: _key,
      includeSemantics: false,
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: 'Spannungsbogen',
        child: RepaintBoundary(
          child: _framed(
            height: geometry.height,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: axis,
                  child: ExcludeSemantics(
                    child: _axis(geometry, look, words: !compact),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    controller: _scroll,
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: geometry.width,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [arc, ?_note(look)],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Shows where the keys go, also while no scene is chosen.
  Widget _framed({required double height, required Widget child}) => SizedBox(
    height: height,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(child: child),
        Positioned.fill(
          left: -StageSpace.s,
          right: -StageSpace.s,
          top: -StageSpace.xs,
          bottom: -StageSpace.xs,
          child: IgnorePointer(
            child: ListenableBuilder(
              listenable: _focus,
              builder: (context, _) => DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: _focus.hasFocus && _byKeys
                        ? Theme.of(
                            context,
                          ).colorScheme.primary.withValues(alpha: .55)
                        : Colors.transparent,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  static bool get _byKeys =>
      FocusManager.instance.highlightMode == FocusHighlightMode.traditional;

  Widget _gestures(Widget child) => RawGestureDetector(
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    gestures: {
      TapGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
            TapGestureRecognizer.new,
            (tap) => tap.onTapUp = _tapped,
          ),
      _DotDrag: GestureRecognizerFactoryWithHandlers<_DotDrag>(
        _DotDrag.new,
        (drag) => drag
          ..takes = _takesDot
          ..dragStartBehavior = DragStartBehavior.down
          ..onStart = ((_) => _dotStart())
          ..onUpdate = _dotMove
          ..onEnd = ((_) => _dotEnd())
          ..onCancel = (() => setState(() => _drag = null)),
      ),
      _EdgeDrag: GestureRecognizerFactoryWithHandlers<_EdgeDrag>(
        _EdgeDrag.new,
        (drag) => drag
          ..takes = _takesEdge
          ..dragStartBehavior = DragStartBehavior.down
          ..onStart = ((_) => _edgeStart())
          ..onUpdate = _edgeMove
          ..onEnd = ((_) => _edgeEnd())
          ..onCancel = (() => setState(() => _shift = null)),
      ),
    },
    child: child,
  );

  double _wordWidth(ArcLook look) {
    var widest = 0.0;
    for (final word in choicesOf('level').values) {
      final painter = TextPainter(
        text: TextSpan(text: word, style: look.small),
        textDirection: TextDirection.ltr,
        textScaler: look.scaler,
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    return widest.ceilToDouble();
  }

  Widget _axis(ArcGeometry geometry, ArcLook look, {required bool words}) =>
      Stack(
        children: [
          for (final MapEntry(key: level, value: word) in choicesOf(
            'level',
          ).entries)
            Positioned(
              left: 0,
              right: words ? StageSpace.m : null,
              top: geometry.yOf(int.tryParse(level)) - look.lineHeight / 2,
              height: look.lineHeight,
              child: words
                  ? Text(
                      word,
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      softWrap: false,
                      textScaler: look.scaler,
                      style: look.small.copyWith(color: look.quiet),
                    )
                  : Center(
                      child: level.isEmpty
                          ? Icon(
                              Icons.circle_outlined,
                              size: 10,
                              color: look.quiet,
                            )
                          : LevelBars(level, height: 12),
                    ),
            ),
        ],
      );

  /// What is under the mouse, or what letting go would write.
  Widget? _note(ArcLook look) {
    final shift = _shift;
    if (shift != null) {
      final scene = _plan.scenes[shift.to];
      return _Note(
        at: Offset(_geometry.edges[shift.to], _geometry.strip + 6),
        width: _geometry.width,
        below: true,
        title: '${shift.act.name} beginnt mit',
        lines: [scene.name],
      );
    }
    final at = _drag?.scene ?? _hover;
    if (at == null || at >= _plan.scenes.length) return null;
    final scene = _plan.scenes[at], level = _levels![at];
    return _Note(
      at: Offset(_geometry.centerOf(at), _geometry.yOf(level)),
      width: _geometry.width,
      below: _geometry.yOf(level) < 110,
      title: scene.name,
      lines: [
        [
          _word(level),
          if (scene.duration > Duration.zero) aboutTime(scene.duration),
        ].join(' · '),
        if (_drag == null)
          for (final beat in _lanes![at].take(3)) StoryBook.cardLabel(beat),
      ],
    );
  }
}

/// Only where [takes] says so; everything else stays for scrolling.
class _DotDrag extends VerticalDragGestureRecognizer {
  bool Function(PointerDownEvent event)? takes;
  @override
  bool isPointerAllowed(PointerEvent event) =>
      super.isPointerAllowed(event) &&
      event is PointerDownEvent &&
      (takes?.call(event) ?? false);

  /// Two fingers on a trackpad scroll the page.
  @override
  bool isPointerPanZoomAllowed(PointerPanZoomStartEvent event) => false;
}

class _EdgeDrag extends HorizontalDragGestureRecognizer {
  bool Function(PointerDownEvent event)? takes;
  @override
  bool isPointerAllowed(PointerEvent event) =>
      super.isPointerAllowed(event) &&
      event is PointerDownEvent &&
      (takes?.call(event) ?? false);

  /// Two fingers on a trackpad scroll the page.
  @override
  bool isPointerPanZoomAllowed(PointerPanZoomStartEvent event) => false;
}

/// A few words beside a place of the arc.
class _Note extends StatelessWidget {
  const _Note({
    required this.at,
    required this.width,
    required this.below,
    required this.title,
    required this.lines,
  });
  final Offset at;
  final double width;
  final bool below;
  final String title;
  final List<String> lines;

  static const _wide = 240.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Positioned(
      left: (at.dx - _wide / 2).clamp(0.0, math.max(0.0, width - _wide)),
      top: at.dy + (below ? 16 : -16),
      width: math.min(_wide, width),
      child: FractionalTranslation(
        translation: Offset(0, below ? 0 : -1),
        child: IgnorePointer(
          child: ExcludeSemantics(
            child: Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.inverseSurface,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: StageSpace.m,
                    vertical: StageSpace.s,
                  ),
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.3,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final (i, line) in [title, ...lines].indexed)
                          Text(
                            line,
                            maxLines: i == 0 ? 2 : 1,
                            overflow: TextOverflow.ellipsis,
                            style: (i == 0 ? StageText.chip : StageText.note)
                                .copyWith(color: scheme.onInverseSurface),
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
    );
  }
}

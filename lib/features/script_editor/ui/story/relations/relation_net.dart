import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../kit/kit.dart';
import 'net_scene.dart';
import 'relation_actions.dart';

/// The characters as a net: who is connected with whom, and how. One moves
/// about in it with a finger, the mouse or the keys; pulling a line from one
/// name to another connects them.
class RelationNet extends StatefulWidget {
  const RelationNet({
    super.key,
    required this.book,
    required this.bonds,
    this.shared,
    this.figure,
    this.bond,
    required this.memory,
    this.covered = 0,
    required this.onFigure,
    required this.onBond,
    required this.onNothing,
    required this.onConnect,
    required this.onDelete,
  });
  final StoryBook book;
  final List<Bond> bonds;

  /// Hints at those who are on stage together, when given.
  final SharedStage? shared;

  /// What is chosen; of a relation that is given, both ends stand out.
  final Figure? figure;
  final Bond? bond;
  final RelationsMemory memory;

  /// How much of the lower end is below something else.
  final double covered;
  final ValueChanged<Figure> onFigure;
  final ValueChanged<Bond> onBond;
  final VoidCallback onNothing;
  final void Function(Figure from, Figure to) onConnect;

  /// Del, while [bond] is chosen.
  final ValueChanged<Bond> onDelete;

  @override
  State<RelationNet> createState() => RelationNetState();
}

class RelationNetState extends State<RelationNet>
    with TickerProviderStateMixin {
  /// Below this names are too small to read; the net begins no smaller.
  static const _legible = .78;
  static const _largest = 2.5;

  late final _moving = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
    value: 1,
  );
  late final _viewing = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  )..addListener(_viewStep);

  /// The view has changed, or a line is being pulled.
  final _seen = _Tick(), _pulled = _Tick();

  NetScene? _scene;
  Size _size = Size.zero;

  /// Where everybody stood before they began to move, by their link.
  var _from = <String, Offset>{};

  NetView _view = (scale: 1, offset: Offset.zero);
  NetView _viewFrom = (scale: 1, offset: Offset.zero);
  NetView _viewTo = (scale: 1, offset: Offset.zero);

  /// Whether the view is still the one it takes by itself.
  bool _own = true;
  bool _placed = false;

  NetPull? _pull;
  Offset _down = Offset.zero;
  double _scaleBefore = 1;

  /// The place in the net that stays below the fingers.
  Offset _grip = Offset.zero;

  /// Whether the mouse is over a name or a line.
  final _over = ValueNotifier(false);

  final _focus = <String, FocusNode>{};

  /// Who gets the focus when one comes here with the keys.
  String? _entry;

  @override
  void initState() {
    super.initState();
    if (widget.memory.view case final view?) {
      _view = view;
      _own = false;
      _placed = true;
    }
  }

  @override
  void dispose() {
    _moving.dispose();
    _viewing.dispose();
    _seen.dispose();
    _pulled.dispose();
    _over.dispose();
    _scene?.dispose();
    for (final node in _focus.values) {
      node.dispose();
    }
    super.dispose();
  }

  bool get _still => MediaQuery.disableAnimationsOf(context);

  // ---------------------------------------------------------------- Places

  Offset _spotOf(int i) {
    final spot = _scene!.layout.spots[i];
    if (_moving.value == 1) return spot;
    final from = _from[_scene!.nodes[i].ref] ?? spot;
    return Offset.lerp(
      from,
      spot,
      Curves.easeInOutCubic.transform(_moving.value),
    )!;
  }

  /// What [_scene] was made for.
  Object? _madeFor;

  void _makeScene(BuildContext context, bool tall) {
    final made = (
      widget.book,
      widget.shared,
      widget.figure?.ref,
      widget.bond?.card.id,
      tall,
      MediaQuery.textScalerOf(context),
      Theme.of(context).brightness,
    );
    if (made == _madeFor) return;
    _madeFor = made;
    final old = _scene;
    final now = old == null
        ? const <String, Offset>{}
        : {for (final (i, node) in old.nodes.indexed) node.ref: _spotOf(i)};
    final scene = _scene = NetScene.of(
      context,
      book: widget.book,
      bonds: widget.bonds,
      shared: widget.shared,
      tall: tall,
      figure: widget.figure,
      bond: widget.bond,
      last: old,
    );
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      bool same(int? i) =>
          i == null ||
          i < scene.nodes.length && scene.nodes[i].ref == old.nodes[i].ref;
      // Somebody came or went while a line is being pulled.
      if (_pull case final pull? when !same(pull.from) || !same(pull.over)) {
        _pull = null;
      }
    }
    if (identical(old?.layout, scene.layout)) return;
    if (old == null || _still) {
      _moving.value = 1;
      return;
    }
    _from = now;
    final moves = scene.nodes.indexed.any(
      (e) => now[e.$2.ref] != null && now[e.$2.ref] != scene.layout.spots[e.$1],
    );
    if (moves) {
      // Not while building: those who listen are being built as well.
      _moving.value = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _moving.forward(from: 0);
      });
    }
  }

  Rect _boxOf(int i) {
    final size = _scene!.nodes[i].size;
    return Rect.fromCenter(
      center: _scene!.layout.spots[i],
      width: size.width,
      height: size.height,
    );
  }

  // ------------------------------------------------------------------ View

  Rect _onScreen(Rect rect, NetView view) => Rect.fromLTWH(
    rect.left * view.scale + view.offset.dx,
    rect.top * view.scale + view.offset.dy,
    rect.width * view.scale,
    rect.height * view.scale,
  );

  Offset _inNet(Offset point) => (point - _view.offset) / _view.scale;

  /// Without the strip at the bottom where the buttons stand: whoever one
  /// looks for is never behind them.
  Size get _room => Size(
    _size.width,
    _size.height > 360 ? _size.height - 44 - StageSpace.m : _size.height,
  );

  double _fit(Rect rect) => math.min(
    (_room.width - StageSpace.l * 2) / rect.width,
    (_room.height - StageSpace.l * 2) / rect.height,
  );

  NetView _around(Rect rect, double scale) =>
      (scale: scale, offset: _room.center(Offset.zero) - rect.center * scale);

  /// Everything, when it can be read then; else those who are connected, or
  /// the one who knows most.
  NetView _home() {
    final layout = _scene!.layout;
    for (final rect in [layout.bounds, layout.net]) {
      final scale = _fit(rect);
      if (scale >= _legible) return _around(rect, math.min(scale, 1.15));
    }
    final count = List.filled(_scene!.nodes.length, 0);
    for (final edge in _scene!.edges) {
      if (edge.bond == null) continue;
      count[edge.a]++;
      count[edge.b]++;
    }
    var most = 0;
    for (final (i, n) in count.indexed) {
      if (n > count[most]) most = i;
    }
    return _kept(_around(_boxOf(most), _legible));
  }

  /// [view] without empty space on one side while there is more to see on
  /// the other.
  NetView _kept(NetView view) {
    final all = _onScreen(_scene!.layout.bounds, view).inflate(StageSpace.l);
    double shift(double low, double high, double room) => high - low <= room
        ? (room - high - low) / 2
        : low > 0
        ? -low
        : high < room
        ? room - high
        : 0;
    return (
      scale: view.scale,
      offset:
          view.offset +
          Offset(
            shift(all.left, all.right, _room.width),
            shift(all.top, all.bottom, _room.height),
          ),
    );
  }

  /// The part of the place that nothing covers.
  Rect get _free => Rect.fromLTRB(
    StageSpace.l,
    StageSpace.l,
    _size.width - StageSpace.l,
    math.max(
      StageSpace.l + 60,
      (widget.covered == 0 ? _room.height : _size.height - widget.covered) -
          StageSpace.l,
    ),
  );

  /// [view] moved just so far that [rect] is seen.
  NetView _showing(NetView view, Rect rect) {
    final free = _free;
    final now = _onScreen(rect, view);
    double shift(double low, double high, double from, double to) =>
        high - low > to - from
        ? (from + to - low - high) / 2
        : low < from
        ? from - low
        : high > to
        ? to - high
        : 0;
    return (
      scale: view.scale,
      offset:
          view.offset +
          Offset(
            shift(now.left, now.right, free.left, free.right),
            shift(now.top, now.bottom, free.top, free.bottom),
          ),
    );
  }

  /// [view] with what is chosen in sight, together with those it is connected
  /// with; when they have no room, right in the middle of them.
  NetView _showingChosen(NetView view) {
    final chosen = [
      for (final (i, node) in _scene!.nodes.indexed)
        if (node.tone == NetTone.chosen ||
            node.tone == NetTone.near && widget.bond != null)
          i,
    ];
    if (chosen.isEmpty) return view;
    final rect = chosen.map(_boxOf).reduce((a, b) => a.expandToInclude(b));
    var all = rect;
    for (final (i, node) in _scene!.nodes.indexed) {
      if (node.tone == NetTone.near) all = all.expandToInclude(_boxOf(i));
    }
    final now = _onScreen(all, view), free = _free;
    if (now.width <= free.width && now.height <= free.height) {
      return _showing(view, all);
    }
    // Nothing moves as long as they are in sight anyway.
    if (widget.covered == 0) return _showing(view, rect);
    return (scale: view.scale, offset: free.center - rect.center * view.scale);
  }

  /// Only when one of these changes the view follows; else it would come back
  /// while one looks elsewhere.
  Object? _settledFor;

  void _settle({bool jump = false}) {
    final view = _own
        ? _home()
        : _viewing.isAnimating
        ? _viewTo
        : _view;
    _go(_showingChosen(view), jump: jump);
  }

  void _go(NetView view, {bool jump = false}) {
    if (_viewing.isAnimating && _same(view, _viewTo)) return;
    if (_same(view, _view)) {
      _viewing.stop();
      _keep();
      return;
    }
    if (jump || _still) {
      _viewing.stop();
      _view = view;
      _keep();
      return;
    }
    _viewFrom = _view;
    _viewTo = view;
    _viewing.forward(from: 0);
  }

  static bool _same(NetView a, NetView b) =>
      (a.scale - b.scale).abs() < 1e-4 &&
      (a.offset - b.offset).distanceSquared < .25;

  void _viewStep() {
    final t = Curves.easeOutCubic.transform(_viewing.value);
    _view = (
      scale: _viewFrom.scale + (_viewTo.scale - _viewFrom.scale) * t,
      offset: Offset.lerp(_viewFrom.offset, _viewTo.offset, t)!,
    );
    _keep();
    _seen();
  }

  void _keep() => widget.memory.view = _own ? null : _view;

  /// By hand: from now on the net stays where it is put.
  void _setView(NetView view) {
    _viewing.stop();
    _own = false;
    // Some of it always stays in sight.
    final all = _onScreen(_scene!.layout.bounds, view);
    final edge = math.min(96.0, _size.shortestSide / 3);
    final dx = all.right < edge
        ? edge - all.right
        : all.left > _size.width - edge
        ? _size.width - edge - all.left
        : 0.0;
    final dy = all.bottom < edge
        ? edge - all.bottom
        : all.top > _size.height - edge
        ? _size.height - edge - all.top
        : 0.0;
    _view = (scale: view.scale, offset: view.offset + Offset(dx, dy));
    _keep();
    _seen();
  }

  double get _smallest => math.min(_legible * .6, _fit(_scene!.layout.bounds));

  void _zoomAt(Offset point, double scale) {
    final to = scale.clamp(math.min<double>(_smallest, _view.scale), _largest);
    _setView((scale: to, offset: point - _inNet(point) * to));
  }

  void zoomIn() => _step(1.3);
  void zoomOut() => _step(1 / 1.3);

  void _step(double by) {
    final middle = Offset(_size.width / 2, (_size.height - widget.covered) / 2);
    final to = (_view.scale * by).clamp(
      math.min<double>(_smallest, _view.scale),
      _largest,
    );
    _own = false;
    _go((scale: to, offset: middle - _inNet(middle) * to));
  }

  /// The whole net, however small that makes the names.
  void showAll() {
    final bounds = _scene!.layout.bounds, scale = _fit(bounds);
    _own = scale >= _legible;
    _go(_around(bounds, math.min(scale, 1.15)));
  }

  /// Whether somebody is out of sight.
  bool get _hidesSome {
    final all = _onScreen(_scene!.layout.bounds, _view);
    return !(Offset.zero & _size).inflate(24).contains(all.topLeft) ||
        !(Offset.zero & _size).inflate(24).contains(all.bottomRight);
  }

  // -------------------------------------------------------------- Pointers

  /// Who is at [point] of the net, however small they are shown.
  int? _nodeAt(Offset point, {double air = 0}) {
    final least = 44 / _view.scale;
    int? found;
    var nearest = double.infinity;
    for (final (i, node) in _scene!.nodes.indexed) {
      final box = Rect.fromCenter(
        center: _spotOf(i),
        width: math.max(least, node.size.width) + air * 2,
        height: math.max(least, node.size.height) + air * 2,
      );
      if (!box.contains(point)) continue;
      final far = (box.center - point).distance;
      if (far < nearest) {
        nearest = far;
        found = i;
      }
    }
    return found;
  }

  Bond? _bondAt(Offset point, double reach) {
    Bond? found;
    var nearest = reach / _view.scale;
    for (final edge in _scene!.edges) {
      final bond = edge.bond;
      if (bond == null) continue;
      if (edge.place?.inflate(4).contains(point) ?? false) {
        if (edge.tone != NetTone.far) return bond;
      }
      final far = edge.line.distanceTo(point);
      if (far < nearest) {
        nearest = far;
        found = bond;
      }
    }
    return found;
  }

  void _tap(TapUpDetails details) {
    final point = _inNet(details.localPosition);
    if (_nodeAt(point) case final i?) return _choose(i);
    final bond = _bondAt(
      point,
      details.kind == PointerDeviceKind.touch ? 20 : 10,
    );
    bond == null ? widget.onNothing() : widget.onBond(bond);
  }

  void _choose(int i) {
    final node = _scene!.nodes[i];
    _entry = node.ref;
    _focus[node.ref]?.requestFocus();
    widget.onFigure(node.figure);
  }

  void _scaleStart(ScaleStartDetails details) {
    _viewing.stop();
    _scaleBefore = _view.scale;
    _grip = _inNet(details.localFocalPoint);
    _setPull(null);
    if (details.pointerCount != 1) return;
    if (_nodeAt(_inNet(_down)) case final i?) {
      _setPull(NetPull(i, _inNet(details.localFocalPoint)));
    }
  }

  void _scaleUpdate(ScaleUpdateDetails details) {
    if (_pull case final pull?) {
      if (details.pointerCount == 1) {
        final to = _inNet(details.localFocalPoint);
        final over = _nodeAt(to, air: 8);
        if (over != null && over != pull.over && over != pull.from) {
          HapticFeedback.selectionClick();
        }
        _setPull(NetPull(pull.from, to, over == pull.from ? null : over));
        return;
      }
      _setPull(null);
    }
    final scale = (_scaleBefore * details.scale).clamp(
      math.min<double>(_smallest, _scaleBefore),
      _largest,
    );
    _setView((scale: scale, offset: details.localFocalPoint - _grip * scale));
  }

  void _scaleEnd(ScaleEndDetails details) {
    final pull = _pull;
    _setPull(null);
    if (pull?.over case final over?) {
      final nodes = _scene!.nodes;
      widget.onConnect(nodes[pull!.from].figure, nodes[over].figure);
    }
  }

  void _setPull(NetPull? pull) {
    if (pull == null && _pull == null) return;
    _pull = pull;
    _pulled();
  }

  void _signal(PointerSignalEvent event) =>
      GestureBinding.instance.pointerSignalResolver.register(event, (event) {
        if (event is PointerScaleEvent) {
          _zoomAt(event.localPosition, _view.scale * event.scale);
        }
        if (event is! PointerScrollEvent) return;
        final keys = HardwareKeyboard.instance;
        // A wheel zooms, two fingers on a trackpad move.
        if (event.kind == PointerDeviceKind.trackpad &&
            !keys.isControlPressed &&
            !keys.isMetaPressed) {
          _setView((
            scale: _view.scale,
            offset: _view.offset - event.scrollDelta,
          ));
        } else {
          _zoomAt(
            event.localPosition,
            _view.scale * math.exp(-event.scrollDelta.dy / 400),
          );
        }
      });

  void _hover(PointerHoverEvent event) {
    final point = _inNet(event.localPosition);
    final over = _nodeAt(point) != null || _bondAt(point, 10) != null;
    _over.value = over;
  }

  // ------------------------------------------------------------------ Keys

  FocusNode _focusOf(String ref) =>
      _focus[ref] ??= FocusNode(debugLabel: ref)
        ..addListener(() => _focusChanged(ref));

  void _focusChanged(String ref) {
    if (!mounted || !_focus[ref]!.hasFocus) return;
    if (_entry != ref) setState(() => _entry = ref);
    final i = _scene!.nodes.indexWhere((node) => node.ref == ref);
    if (i < 0 ||
        FocusManager.instance.highlightMode == FocusHighlightMode.touch) {
      return;
    }
    final now = _viewing.isAnimating ? _viewTo : _view;
    final view = _showing(now, _boxOf(i));
    if (_same(view, now)) return;
    _own = false;
    _go(view);
  }

  KeyEventResult _key(int i, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isMetaPressed || keys.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final way = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => const Offset(-1, 0),
      LogicalKeyboardKey.arrowRight => const Offset(1, 0),
      LogicalKeyboardKey.arrowUp => const Offset(0, -1),
      LogicalKeyboardKey.arrowDown => const Offset(0, 1),
      _ => null,
    };
    if (way != null) {
      final next = _next(i, way);
      if (next != null) _focus[_scene!.nodes[next].ref]?.requestFocus();
      return KeyEventResult.handled;
    }
    if (event.character case '+' || '=') {
      zoomIn();
      return KeyEventResult.handled;
    }
    if (event.character == '-') {
      zoomOut();
      return KeyEventResult.handled;
    }
    if (event.character == '0') {
      showAll();
      return KeyEventResult.handled;
    }
    if (event is KeyRepeatEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.enter ||
          LogicalKeyboardKey.numpadEnter ||
          LogicalKeyboardKey.space:
        _choose(i);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.escape
          when widget.bond != null || widget.figure != null:
        widget.onNothing();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.delete || LogicalKeyboardKey.backspace:
        if (widget.bond case final bond?) widget.onDelete(bond);
        return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// The nearest one from [i] on that [way].
  int? _next(int i, Offset way) {
    final spots = _scene!.layout.spots;
    int? found;
    var least = double.infinity;
    for (final (k, spot) in spots.indexed) {
      final to = spot - spots[i];
      final ahead = to.dx * way.dx + to.dy * way.dy;
      final aside = (to.dx * way.dy - to.dy * way.dx).abs();
      if (ahead < 1 || aside > ahead * 2.6) continue;
      // Left and right one stays in the row, up and down takes the nearest.
      final cost = to.distance + aside * (way.dy == 0 ? 1.2 : .4);
      if (cost < least) {
        least = cost;
        found = k;
      }
    }
    return found;
  }

  // ----------------------------------------------------------------- Build

  final _names = <String, (Object, Widget)>{};

  Widget _name(int i, NetNode node, String said, bool entry) {
    final key = (
      node.figure.name,
      node.figure.inPlay,
      node.size,
      node.style,
      node.tone,
      node.oneLine,
      said,
      entry,
      i,
      Theme.of(context).brightness,
    );
    final kept = _names[node.ref];
    // Only those that look different now are built again.
    if (kept != null && kept.$1 == key) return kept.$2;
    final widget = _NetName(
      key: ValueKey(node.ref),
      node: node,
      said: said,
      focus: _focusOf(node.ref)..skipTraversal = !entry,
      onKey: (event) => _key(i, event),
      onTap: () => _choose(i),
    );
    _names[node.ref] = (key, widget);
    return widget;
  }

  /// What a screen reader says of somebody.
  List<String> _said() {
    final scene = _scene!;
    final known = List.generate(scene.nodes.length, (_) => <String>[]);
    for (final edge in scene.edges) {
      final bond = edge.bond;
      if (bond == null) continue;
      for (final (i, k) in [(edge.a, edge.b), (edge.b, edge.a)]) {
        final name = nameOf(scene.nodes[k].figure);
        known[i].add(bond.title.isEmpty ? name : '$name: ${bond.title}');
      }
    }
    return [
      for (final (i, node) in scene.nodes.indexed)
        [
          nameOf(node.figure),
          if (!node.figure.inPlay) 'noch keine Rolle',
          known[i].isEmpty ? 'noch ohne Beziehung' : known[i].join(', '),
        ].join('. '),
    ];
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = box.biggest;
      _makeScene(context, size.width < size.height * .95);
      final scene = _scene!;
      final resized = size != _size;
      _size = size;
      final settled = (
        scene.layout,
        size,
        widget.covered,
        widget.figure?.ref,
        widget.bond?.card.id,
      );
      if (!_placed || resized && _own) {
        _placed = true;
        _settle(jump: true);
      } else if (settled != _settledFor) {
        // After this frame: whoever listens is just being built.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _settle();
        });
      }
      _settledFor = settled;

      final refs = {for (final node in scene.nodes) node.ref};
      _names.removeWhere((ref, _) => !refs.contains(ref));
      final gone = [
        for (final ref in _focus.keys)
          if (!refs.contains(ref)) ref,
      ];
      for (final ref in gone) {
        final node = _focus.remove(ref)!;
        WidgetsBinding.instance.addPostFrameCallback((_) => node.dispose());
      }
      final entry = refs.contains(_entry)
          ? _entry
          : widget.figure?.ref ?? scene.nodes.first.ref;
      final said = _said();
      final theme = Theme.of(context), bounds = scene.layout.bounds;
      final net = RepaintBoundary(
        child: SizedBox.fromSize(
          size: bounds.size,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: NetPainter(
                    scene: scene,
                    spotOf: _spotOf,
                    wordsShown: () => _view.scale >= _legible * .9,
                    pull: () => _pull,
                    scheme: theme.colorScheme,
                    brightness: theme.brightness,
                    repaint: Listenable.merge([_moving, _pulled, _wordy]),
                  ),
                ),
              ),
              Positioned.fill(
                child: Semantics(
                  container: true,
                  explicitChildNodes: true,
                  label: 'Netz der Beziehungen',
                  child: Flow(
                    clipBehavior: Clip.none,
                    delegate: _NetFlow(this, scene, _moving),
                    children: [
                      for (final (i, node) in scene.nodes.indexed)
                        _name(i, node, said[i], node.ref == entry),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      return Stack(
        children: [
          Positioned.fill(
            child: ClipRect(
              child: ValueListenableBuilder(
                valueListenable: _over,
                builder: (context, over, child) => MouseRegion(
                  cursor: over ? SystemMouseCursors.click : MouseCursor.defer,
                  onHover: _hover,
                  child: child,
                ),
                child: Listener(
                  onPointerDown: (event) => _down = event.localPosition,
                  onPointerSignal: _signal,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTapUp: _tap,
                    onScaleStart: _scaleStart,
                    onScaleUpdate: _scaleUpdate,
                    onScaleEnd: _scaleEnd,
                    child: OverflowBox(
                      alignment: Alignment.topLeft,
                      minWidth: 0,
                      minHeight: 0,
                      maxWidth: double.infinity,
                      maxHeight: double.infinity,
                      child: ListenableBuilder(
                        listenable: _seen,
                        builder: (context, child) => Transform(
                          transform: Matrix4.identity()
                            ..translateByDouble(
                              _view.offset.dx + bounds.left * _view.scale,
                              _view.offset.dy + bounds.top * _view.scale,
                              0,
                              1,
                            )
                            ..scaleByDouble(_view.scale, _view.scale, 1, 1),
                          child: child,
                        ),
                        child: net,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (widget.covered == 0)
            PositionedDirectional(
              end: StageSpace.m,
              bottom: StageSpace.m,
              child: ListenableBuilder(
                listenable: _seen,
                builder: (context, _) => _ZoomButtons(
                  net: this,
                  full: size.width >= Breakpoints.compact || hasKeyboard,
                  hidesSome: _hidesSome,
                ),
              ),
            ),
        ],
      );
    },
  );

  /// Tells the painter when words come or go because of the size.
  late final _wordy = _Threshold(_seen, () => _view.scale >= _legible * .9);
}

class _Tick extends ChangeNotifier {
  void call() => notifyListeners();
}

/// Passes on only the news that [value] has changed.
class _Threshold extends Listenable {
  _Threshold(this._source, this._value);
  final Listenable _source;
  final bool Function() _value;
  final _look = <VoidCallback, VoidCallback>{};

  @override
  void addListener(VoidCallback listener) {
    var last = _value();
    void look() {
      final now = _value();
      if (now == last) return;
      last = now;
      listener();
    }

    _look[listener] = look;
    _source.addListener(look);
  }

  @override
  void removeListener(VoidCallback listener) {
    if (_look.remove(listener) case final look?) _source.removeListener(look);
  }
}

/// Puts every name where it stands, also on the way there.
class _NetFlow extends FlowDelegate {
  _NetFlow(this.net, this.scene, Listenable moving) : super(repaint: moving);
  final RelationNetState net;
  final NetScene scene;

  @override
  Size getSize(BoxConstraints constraints) => constraints.biggest;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      const BoxConstraints();

  @override
  void paintChildren(FlowPaintingContext context) {
    final origin = scene.layout.bounds.topLeft;
    for (var i = 0; i < context.childCount; i++) {
      final size = context.getChildSize(i)!;
      final at = net._spotOf(i) - origin - size.center(Offset.zero);
      context.paintChild(
        i,
        transform: Matrix4.translationValues(at.dx, at.dy, 0),
      );
    }
  }

  @override
  bool shouldRepaint(_NetFlow oldDelegate) =>
      !identical(scene, oldDelegate.scene);
}

/// A name in the net. Taps come from the net, which also knows how near is
/// near enough.
class _NetName extends StatelessWidget {
  const _NetName({
    super.key,
    required this.node,
    required this.said,
    required this.focus,
    required this.onKey,
    required this.onTap,
  });
  final NetNode node;
  final String said;
  final FocusNode focus;
  final KeyEventResult Function(KeyEvent event) onKey;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final chosen = node.tone == NetTone.chosen, far = node.tone == NetTone.far;
    final card = theme.cardTheme.color ?? scheme.surface;
    return Semantics(
      container: true,
      button: true,
      selected: chosen,
      label: said,
      onTapHint: chosen ? 'Bogen öffnen' : 'Beziehungen zeigen',
      onTap: onTap,
      excludeSemantics: true,
      child: Focus(
        focusNode: focus,
        includeSemantics: false,
        onKeyEvent: (_, event) => onKey(event),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 62, minHeight: 62),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: ListenableBuilder(
              listenable: focus,
              builder: (context, child) {
                final ring =
                    focus.hasFocus &&
                    FocusManager.instance.highlightMode ==
                        FocusHighlightMode.traditional;
                return Container(
                  width: node.size.width,
                  height: node.size.height,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  decoration: BoxDecoration(
                    color: chosen
                        ? StageTheme.selectedTint(theme.brightness)
                        : far || !node.figure.inPlay
                        ? scheme.surface
                        : card,
                    borderRadius: StageRadius.controlAll,
                    border: Border.all(
                      width: ring ? 2 : 1,
                      color: ring || chosen
                          ? scheme.primary
                          : scheme.outlineVariant.withValues(
                              alpha: far ? .6 : 1,
                            ),
                    ),
                  ),
                  child: child,
                );
              },
              child: Text(
                nameOf(node.figure),
                maxLines: node.oneLine ? 1 : 2,
                softWrap: !node.oneLine,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: node.style.copyWith(
                  color: chosen
                      ? StageTheme.onSelectedTint(theme.brightness)
                      : far
                      ? scheme.onSurfaceVariant
                      : scheme.onSurface,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Larger, smaller, everything. A phone zooms with two fingers and only gets
/// the way back to the whole.
class _ZoomButtons extends StatelessWidget {
  const _ZoomButtons({
    required this.net,
    required this.full,
    required this.hidesSome,
  });
  final RelationNetState net;
  final bool full, hidesSome;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    if (!full && !hidesSome) return const SizedBox.shrink();
    Widget button(IconData icon, String label, VoidCallback onTap) =>
        IconButton(
          constraints: const BoxConstraints.tightFor(width: 44, height: 44),
          padding: EdgeInsets.zero,
          iconSize: 20,
          color: scheme.onSurfaceVariant,
          tooltip: label,
          onPressed: onTap,
          icon: Icon(icon),
        );
    return Material(
      color: theme.cardTheme.color,
      shape: RoundedRectangleBorder(
        borderRadius: StageRadius.controlAll,
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (full) ...[
            button(Icons.add_rounded, 'Größer', net.zoomIn),
            button(Icons.remove_rounded, 'Kleiner', net.zoomOut),
          ],
          button(Icons.fit_screen_outlined, 'Alles zeigen', net.showAll),
        ],
      ),
    );
  }
}

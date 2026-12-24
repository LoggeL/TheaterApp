import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../domain/script_editor.dart';
import '../kit/kit.dart';
import 'event_row.dart';
import 'timeline_model.dart';

/// What happens in the world of the play, in its own order: before the
/// curtain, on stage and between the scenes. Everything is written right on
/// the line; Enter in a title makes the next event.
class TimelineView extends StatefulWidget {
  const TimelineView({super.key, required this.story});
  final StoryDesk story;

  /// The line with the time beside it is no wider than this.
  static const maxWidth = 900.0;

  /// From this width on there is room for the time before the line.
  static const wideFrom = 640.0;

  @override
  State<TimelineView> createState() => _TimelineViewState();
}

/// Where one was on the page. The view goes when another one takes its
/// place, but the desk stays.
class _Visit {
  /// Only what this character has part in.
  String? figure;

  /// The event at the top of the page, and how far above it that begins.
  String? event;
  double top = 0;
}

final _visits = Expando<_Visit>();

/// Of the row of an event, wherever it stands.
class _RowKey extends GlobalKey {
  const _RowKey(this.id) : super.constructor();
  final String id;
}

class _TimelineViewState extends State<TimelineView> implements TimelineHost {
  _Visit get _visit => _visits[desk] ??= _Visit();
  late final _scroll = ScrollController(
    initialScrollOffset: -_visit.top,
    keepScrollOffset: false,
  );
  final _nodes = <String, EventNodes>{};
  final _keys = <String, _RowKey>{};

  /// The rows as last built: one stays as it is while others change.
  final _built = <String, ({TimelineRow row, RowLooks looks, Widget widget})>{};
  final _dragging = ValueNotifier<Dragged?>(null);
  EdgeDraggingAutoScroller? _edge;

  /// Where the pointer is with it.
  Offset? _dragAt;

  /// The two halves of the list meet at this event, so that any can be shown
  /// without laying out all before it. Usually there is only one half.
  late String? _meeting = _visit.event;
  int _meetingAt = 0;
  static const _head = ValueKey('timeline-head');
  static const _list = ValueKey('timeline-list');

  /// The one with tools, and whether its text is opened although empty.
  String? _open;
  bool _describing = false;
  HeldTime? _held;

  /// The one a link has led to.
  String? _lit;
  Timer? _fade;

  /// Whether the page is in front.
  bool _shown = true;

  Timeline? _last;

  @override
  StoryDesk get desk => widget.story;
  @override
  ValueListenable<Dragged?> get dragging => _dragging;
  ScriptEditor get _editor => desk.editor;

  /// Whose events are shown; nobody's when that character is gone.
  Figure? _figureIn(StoryBook book) =>
      _visit.figure == null ? null : book.figure(_visit.figure!);
  String? get _figure => _figureIn(_editor.story)?.ref;

  Timeline _lineOf(StoryBook book) {
    final last = _last;
    if (last != null && identical(last.book, book)) return last;
    return _last = Timeline.of(book);
  }

  /// As the story is right now; what is on the screen may be a frame behind
  /// somebody who types fast.
  List<TimelineRow> get _rows {
    final book = _editor.story;
    return Timeline.of(book).rows(figure: _figureIn(book)?.ref, held: _held);
  }

  @override
  void initState() {
    super.initState();
    desk.event.addListener(_called);
  }

  @override
  void didUpdateWidget(TimelineView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.story == widget.story) return;
    oldWidget.story.event.removeListener(_called);
    desk.event.addListener(_called);
    _built.clear();
    _meeting = _open = _lit = _held = null;
    _called();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shown = TickerMode.valuesOf(context).enabled;
    _called();
  }

  @override
  void dispose() {
    desk.event.removeListener(_called);
    _fade?.cancel();
    _edge?.stopAutoScroll();
    _dragging.dispose();
    for (final nodes in _nodes.values) {
      nodes.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  // ------------------------------------------------------ Finding events

  /// Another page leads to an event.
  void _called() {
    if (!_shown || desk.event.value == null) return;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        final id = desk.event.value;
        if (!mounted || !_shown || id == null) return;
        // Taken, so that the same link works again.
        desk.event.value = null;
        final event = _editor.card(id);
        if (event == null || event.kind != CardKind.event) return;
        final figure = _figure;
        setState(() {
          if (figure != null &&
              !Timeline.of(_editor.story).concerns(event, figure)) {
            _visit.figure = null;
          }
          _lit = id;
        });
        _fade?.cancel();
        _fade = Timer(const Duration(milliseconds: 1800), () {
          if (mounted) setState(() => _lit = null);
        });
        _show(id);
        announce(context, StoryBook.cardLabel(event));
      })
      ..scheduleFrame();
  }

  /// Scrolls to an event, wherever it is, once the next frame stands.
  void _show(String id) {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (!mounted) return;
        final row = _keys[id]?.currentContext;
        if (row == null || !_laidOut(row.findRenderObject())) {
          if (!_scroll.hasClients) return;
          setState(() => _meeting = id);
          _place(-_scroll.position.viewportDimension * .3);
          return;
        }
        final still = MediaQuery.disableAnimationsOf(row);
        for (final policy in const [
          ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        ]) {
          Scrollable.ensureVisible(
            row,
            alignmentPolicy: policy,
            duration: still ? Duration.zero : const Duration(milliseconds: 160),
          );
        }
      })
      ..scheduleFrame();
  }

  void _place(double pixels) {
    _scroll.jumpTo(_scroll.offset); // Ends a running scroll.
    _scroll.position.correctPixels(pixels);
  }

  /// A row that is kept outside the list, for its caret, has no place in it.
  static bool _laidOut(RenderObject? box) {
    for (var o = box; o != null; o = o.parent) {
      final data = o.parentData;
      if (data is SliverMultiBoxAdaptorParentData) {
        return !data.keptAlive && data.layoutOffset != null;
      }
    }
    return false;
  }

  bool _scrolled(ScrollEndNotification notification) {
    if (notification.depth == 0) {
      WidgetsBinding.instance
        ..addPostFrameCallback((_) => _remember())
        ..scheduleFrame();
    }
    return false;
  }

  /// Notes what stands at the top, for coming back.
  void _remember() {
    if (!mounted || !_scroll.hasClients) return;
    _visit
      ..event = null
      ..top = 0;
    final position = _scroll.position;
    if (position.pixels <= position.minScrollExtent + 1) return;
    final view = position.context.notificationContext?.findRenderObject();
    var nearest = double.infinity;
    for (final MapEntry(key: id, value: key) in _keys.entries) {
      final box = key.currentContext?.findRenderObject();
      if (box is! RenderBox || !_laidOut(box)) continue;
      final top = box.localToGlobal(Offset.zero, ancestor: view).dy;
      if (top + box.size.height > 0 && top < nearest) {
        nearest = top;
        _visit
          ..event = id
          ..top = top;
      }
    }
  }

  void _filter(String? figure) {
    setState(() {
      _visit.figure = figure;
      _meeting = _held = null;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _pickFilter() async {
    final figure = await pickRef(
      context,
      _editor.story,
      selected: _figure ?? '',
      kinds: const {RefKind.figure},
      title: 'Was hat wer erlebt?',
      none: 'Alle Figuren',
    );
    if (figure != null && mounted) _filter(figure.isEmpty ? null : figure);
  }

  // ------------------------------------------------------------- Writing

  @override
  EventNodes nodesOf(String id) => _nodes[id] ??= () {
    final nodes = EventNodes(id);
    nodes.time.addListener(() => _hold(id, nodes.time.hasFocus));
    return nodes;
  }();

  void _forget(Timeline line) {
    if (_nodes.length + _keys.length <= line.events.length * 2) return;
    final there = {for (final event in line.events) event.id};
    _keys.removeWhere((id, _) => !there.contains(id));
    _built.removeWhere((id, _) => !there.contains(id));
    final gone = [
      for (final id in _nodes.keys)
        if (!there.contains(id)) id,
    ];
    if (gone.isEmpty) return;
    final nodes = [for (final id in gone) _nodes.remove(id)!];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final node in nodes) {
        node.dispose();
      }
    });
  }

  @override
  void open(String id) {
    if (_open == id) return;
    setState(() {
      _open = id;
      _describing = false;
    });
  }

  /// Puts the caret into the title of [id], or of its time.
  void _write(String id, {bool time = false}) {
    open(id);
    _show(id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _editor.card(id) == null) return;
      // Waits for a row that is not there yet.
      final nodes = nodesOf(id);
      (time ? nodes.time : nodes.title).requestFocus();
    });
  }

  @override
  void add({String? before, String? after}) {
    if (before != null) {
      final events = _editor.story.events;
      final at = events.indexWhere((e) => e.id == before);
      after = at < 1 ? null : events[at - 1].id;
    }
    _write(_editor.insertEvent(after: after, links: [?_figure]));
  }

  void _addLast() => add(after: _editor.story.events.lastOrNull?.id);

  @override
  void next(String id) {
    final rows = _rows, at = rows.indexWhere((r) => r.event.id == id);
    if (at < 0) return;
    // Nothing on it: the list is finished.
    if (rows[at].isBlank(_figure)) {
      nodesOf(id).title.unfocus();
      _editor.deleteCard(id);
      return;
    }
    final next = rows.elementAtOrNull(at + 1);
    if (next != null && next.isBlank(_figure)) return _write(next.event.id);
    add(after: id);
  }

  @override
  bool removeBlank(String id) {
    final rows = _rows, at = rows.indexWhere((r) => r.event.id == id);
    if (at < 0 || !rows[at].isBlank(_figure)) return false;
    _editor.deleteCard(id);
    if (at > 0) _write(rows[at - 1].event.id);
    return true;
  }

  @override
  void delete(String id) {
    _editor.deleteCard(id);
    showUndo(ScaffoldMessenger.of(context), _editor, 'Ereignis gelöscht');
  }

  @override
  void describe(String id) {
    setState(() {
      _open = id;
      _describing = true;
    });
    nodesOf(id).text.requestFocus();
  }

  @override
  Future<void> pickFigures(String id) async {
    final was = _editor.card(id)?.links ?? const <String>[];
    final links = await pickRefs(
      context,
      _editor.story,
      selected: was,
      kinds: const {RefKind.figure},
      title: 'Wer hat damit zu tun?',
    );
    final now = _editor.card(id)?.links;
    if (links == null || now == null) return;
    _editor.updateCard(id, {'links': withPicked(now, was: was, picked: links)});
  }

  @override
  Future<void> pickScene(String id) async {
    final ref = await pickRef(
      context,
      _editor.story,
      kinds: const {RefKind.scene},
      title: 'In welcher Szene sieht man es?',
    );
    final scene = ref == null ? null : _editor.story.place(ref)?.scene;
    if (scene != null) _editor.updateCard(id, {'scene': scene.id});
  }

  // --------------------------------------------------------------- Times

  void _hold(String id, bool writes) {
    if (!mounted || (!writes && _held?.first != id)) return;
    if (writes && _held?.first == id) return;
    final row = !writes
        ? null
        : _rows.where((r) => r.event.id == id).firstOrNull;
    setState(
      () => _held = row == null ? null : (first: id, ids: [...row.together]),
    );
  }

  @override
  void writeTime(String id, String text) {
    final was = _editor.card(id)?['when'].trim() ?? '';
    final held = _held;
    final ids = [
      id,
      if (held?.first == id)
        for (final other in held!.ids)
          // Somebody may have given it another one meanwhile.
          if (other != id && _editor.card(other)?['when'].trim() == was) other,
    ];
    if (ids.length == 1) return _editor.updateCard(id, {'when': text});
    _editor.together(() {
      for (final id in ids) {
        _editor.updateCard(id, {'when': text});
      }
    });
  }

  @override
  void ownTime(String id) {
    setState(() => _held = (first: id, ids: [id]));
    _write(id, time: true);
  }

  @override
  void sameTime(String id) {
    final rows = _rows, at = rows.indexWhere((r) => r.event.id == id);
    if (at < 1) return;
    _editor.updateCard(id, {'when': Timeline.timeOf(rows[at - 1].event)});
  }

  // --------------------------------------------------------------- Order

  @override
  ({bool first, bool last, bool follows, bool later}) placeOf(String id) {
    final rows = _rows, at = rows.indexWhere((r) => r.event.id == id);
    if (at < 0) return (first: true, last: true, follows: false, later: false);
    final before = at == 0 ? '' : Timeline.timeOf(rows[at - 1].event);
    return (
      first: at == 0,
      last: at == rows.length - 1,
      follows: !rows[at].opens,
      later: before.isNotEmpty && Timeline.timeOf(rows[at].event) != before,
    );
  }

  void _moved(String id) {
    _show(id);
    final rows = _rows, at = rows.indexWhere((r) => r.event.id == id);
    if (at >= 0) announce(context, 'An Stelle ${at + 1} von ${rows.length}');
  }

  /// Past the next one that is shown, and with it past those a filter hides
  /// in between.
  @override
  void step(String id, int by) {
    final rows = _rows, from = rows.indexWhere((r) => r.event.id == id);
    final target = from + by < 0 ? null : rows.elementAtOrNull(from + by);
    if (from < 0 || target == null) return;
    _keepFocus();
    final other = target.event.id;
    if (_editor.placeEvent(
      id,
      after: by > 0 ? other : null,
      before: by > 0 ? null : other,
    )) {
      _moved(id);
    }
  }

  @override
  Future<void> moveTo(String id) async {
    final ref = await pickRef(
      context,
      _editor.story,
      kinds: const {RefKind.event},
      title: 'Hinter welches Ereignis?',
      none: 'Ganz an den Anfang',
      without: {cardRef(id)},
    );
    if (ref == null || !mounted || _editor.card(id) == null) return;
    final after = ref.isEmpty ? null : _editor.story.place(ref)?.card?.id;
    if (_editor.placeEvent(id, after: after)) _moved(id);
  }

  /// With a screen reader the browser moves the field to another place in the
  /// page and takes the caret away from it: this gives it back.
  void _keepFocus() {
    final focus = FocusManager.instance.primaryFocus;
    if (!kIsWeb ||
        !SemanticsBinding.instance.semanticsEnabled ||
        focus == null ||
        focus is FocusScopeNode) {
      return;
    }
    Timer(const Duration(milliseconds: 80), () {
      focus.unfocus();
      Timer(const Duration(milliseconds: 50), () {
        if (mounted && focus.context?.mounted == true) focus.requestFocus();
      });
    });
  }

  @override
  void dragStart(String id) =>
      _dragging.value = (id: id, to: null, before: false);

  @override
  void dragMove(Offset position) {
    _dragAt = position;
    _aim();
    final view = _scroll.hasClients
        ? _scroll.position.context.notificationContext
        : null;
    final state = view == null ? null : Scrollable.maybeOf(view);
    if (state == null) return;
    if (_edge?.scrollable != state) {
      _edge = EdgeDraggingAutoScroller(
        state,
        velocityScalar: 40,
        // Goes on while the pointer rests at the edge.
        onScrollViewScrolled: () {
          if (_dragAt case final at?) dragMove(at);
        },
      );
    }
    _edge!.startAutoScrollIfNecessary(
      Rect.fromCenter(center: position, width: 1, height: 120),
    );
  }

  /// Finds the row under the pointer, or the nearest one; nothing when the
  /// pointer has left the page. The page scrolls below a pointer that rests,
  /// so this asks the rows where they are instead of waiting for them to be
  /// entered.
  void _aim() {
    final dragged = _dragging.value, at = _dragAt;
    final view = _scroll.hasClients
        ? _scroll.position.context.notificationContext?.findRenderObject()
        : null;
    if (dragged == null || at == null || view is! RenderBox) return;
    Rect place(RenderBox box) => box.localToGlobal(Offset.zero) & box.size;
    ({String? to, bool before}) aim = (to: null, before: false);
    if (place(view).inflate(StageSpace.xxl).contains(at)) {
      var nearest = double.infinity;
      for (final MapEntry(key: id, value: key) in _keys.entries) {
        final box = key.currentContext?.findRenderObject();
        if (box is! RenderBox || !_laidOut(box)) continue;
        final row = place(box);
        final away = math.max(row.top - at.dy, at.dy - row.bottom);
        if (away >= nearest) continue;
        nearest = away;
        aim = (to: id, before: at.dy < row.center.dy);
      }
    }
    _dragging.value = (
      id: dragged.id,
      to: aim.to == dragged.id ? null : aim.to,
      before: aim.before,
    );
  }

  @override
  void dragEnd() {
    _edge?.stopAutoScroll();
    if (!mounted) return;
    _aim();
    final dragged = _dragging.value;
    _dragAt = null;
    _dragging.value = null;
    if (dragged case (:final id, :final to?, :final before)) {
      if (_editor.placeEvent(
        id,
        after: before ? null : to,
        before: before ? to : null,
      )) {
        _moved(id);
      }
    }
  }

  void _adopt() {
    final count = _editor.adoptScenes();
    if (count == 0) return;
    showUndo(
      ScaffoldMessenger.of(context),
      _editor,
      '${Fmt.count(count, 'Ereignis', 'Ereignisse')} angelegt',
    );
  }

  // ------------------------------------------------------------ The page

  Widget _row(TimelineRow row, RowRoom room, {required bool first}) {
    final id = row.event.id;
    final looks = (
      room: room,
      first: first,
      open: _open == id,
      describing: _open == id && _describing,
      timing: _held?.first == id,
      lit: _lit == id,
    );
    final built = _built[id];
    if (built != null && built.looks == looks && built.row.same(row)) {
      return built.widget;
    }
    final widget = EventRow(
      key: _keys[id] ??= _RowKey(id),
      row: row,
      looks: looks,
      host: this,
    );
    _built[id] = (row: row, looks: looks, widget: widget);
    return widget;
  }

  @override
  Widget build(BuildContext context) => Actions(
    actions: {
      UndoTextIntent: CallbackAction<UndoTextIntent>(
        onInvoke: (_) => _editor.undo(),
      ),
      RedoTextIntent: CallbackAction<RedoTextIntent>(
        onInvoke: (_) => _editor.redo(),
      ),
    },
    child: StoryBuilder(
      editor: _editor,
      builder: (context, book) {
        final line = _lineOf(book);
        _forget(line);
        if (line.events.isEmpty) {
          return _Empty(
            scenes: line.missing.length,
            onAdd: _addLast,
            onAdopt: _adopt,
          );
        }
        return LayoutBuilder(
          builder: (context, box) => _page(context, line, box.maxWidth),
        );
      },
    ),
  );

  Widget _page(BuildContext context, Timeline line, double width) {
    final room = StageText.isLarge(context)
        ? RowRoom.stacked
        : width >= TimelineView.wideFrom
        ? RowRoom.wide
        : RowRoom.narrow;
    // The dot and the menu bring their own margin with them.
    final margin = room == RowRoom.wide ? StageSpace.l : StageSpace.xs;
    final side = math.max(margin, (width - TimelineView.maxWidth) / 2);
    final figure = _figureIn(line.book);
    final rows = line.rows(figure: figure?.ref, held: _held);

    final found = rows.indexWhere((r) => r.event.id == _meeting);
    if (found >= 0) _meetingAt = found;
    final split = _meeting != null;
    final at = split ? math.min(_meetingAt, rows.length) : 0;
    final places = {for (final (i, row) in rows.indexed) row.event.id: i};

    Widget half(int count, int Function(int i) index, {Key? key}) =>
        SliverPadding(
          key: key,
          padding: EdgeInsets.symmetric(horizontal: side),
          sliver: SliverList.builder(
            itemCount: count,
            itemBuilder: (context, i) =>
                _row(rows[index(i)], room, first: index(i) == 0),
            findChildIndexCallback: (key) {
              final place = places[(key as _RowKey).id];
              if (place == null) return null;
              final i = index(place);
              return i < 0 || i >= count ? null : i;
            },
          ),
        );

    return NotificationListener<ScrollEndNotification>(
      onNotification: _scrolled,
      child: CustomScrollView(
        controller: _scroll,
        center: split ? _list : _head,
        slivers: [
          SliverPadding(
            key: _head,
            padding: EdgeInsets.fromLTRB(
              math.max(side + InlineField.inset, StageSpace.l),
              StageSpace.s,
              math.max(side + InlineField.inset, StageSpace.l),
              StageSpace.l,
            ),
            sliver: SliverToBoxAdapter(
              child: _Head(
                room: room,
                line: line,
                figure: figure,
                count: rows.length,
                onFilter: _pickFilter,
                onAll: () => _filter(null),
                onAdopt: _adopt,
              ),
            ),
          ),
          if (split) half(at, (i) => at - 1 - i),
          half(rows.length - at, (i) => at + i, key: _list),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, 0, side, StageSpace.xxl * 2),
            sliver: SliverToBoxAdapter(
              child: _Foot(
                room: room,
                figure: figure,
                empty: rows.isEmpty,
                onAdd: _addLast,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// How much there is, whose story is shown, and the scenes still to come.
class _Head extends StatelessWidget {
  const _Head({
    required this.room,
    required this.line,
    required this.figure,
    required this.count,
    required this.onFilter,
    required this.onAll,
    required this.onAdopt,
  });
  final RowRoom room;
  final Timeline line;
  final Figure? figure;
  final int count;
  final VoidCallback onFilter, onAll, onAdopt;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final events = Fmt.count(count, 'Ereignis', 'Ereignisse');
    final scenes = line.missing.length;
    final name = figure == null
        ? null
        : line.book.place(figure!.ref)?.label ?? figure!.name;
    final adopt = scenes == 0 || figure != null
        ? null
        : Tooltip(
            message: 'Legt für jede ein Ereignis an, an ihrer Stelle',
            child: TextButton(
              onPressed: onAdopt,
              child: Text('${Fmt.count(scenes, 'Szene', 'Szenen')} übernehmen'),
            ),
          );
    final filter = name == null
        ? ActionChip(
            avatar: Icon(
              Icons.person_search_outlined,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
            label: const Text('Nach Figur'),
            onPressed: onFilter,
          )
        : InputChip(
            label: Text(name),
            tooltip: 'Andere Figur wählen',
            selected: true,
            onPressed: onFilter,
            onDeleted: onAll,
            deleteButtonTooltipMessage: 'Alle Ereignisse zeigen',
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: StageSpace.l,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    name == null ? events : '$events mit $name',
                    style: StageText.section.copyWith(color: scheme.onSurface),
                  ),
                ),
                if (figure == null && line.onStage > 0)
                  Text(
                    [
                      line.onStage == count
                          ? 'Alle auf der Bühne zu sehen'
                          : '${line.onStage} davon auf der Bühne zu sehen',
                      if (line.detours > 0)
                        '${line.detours} nicht in der Reihenfolge des Stücks',
                    ].join(' · '),
                    style: quiet,
                  ),
              ],
            ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: StageSpace.s,
              // Whatever has a frame stands at the edge.
              children: room == RowRoom.wide
                  ? [?adopt, filter]
                  : [filter, ?adopt],
            ),
          ],
        ),
        const KeyHint(
          'Enter: nächstes Ereignis · Alt+Pfeil hoch/runter: verschieben',
        ),
      ],
    );
  }
}

/// The end of the line: makes a new event.
class _Foot extends StatelessWidget {
  const _Foot({
    required this.room,
    required this.figure,
    required this.empty,
    required this.onAdd,
  });
  final RowRoom room;
  final Figure? figure;

  /// Nothing is shown above it.
  final bool empty;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final name = figure?.name ?? '';
    final button = CustomPaint(
      painter: empty
          ? null
          : LinePainter(
              x: room.line,
              to: StageSpace.l + 12,
              color: scheme.outlineVariant,
            ),
      child: Padding(
        padding: EdgeInsets.only(top: StageSpace.l, left: room.time),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Material(
            borderRadius: StageRadius.controlAll,
            color: Colors.transparent,
            child: InkWell(
              key: const ValueKey('timeline-add'),
              borderRadius: StageRadius.controlAll,
              onTap: onAdd,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: RowRoom.dot,
                      child: Icon(
                        Icons.add_circle_outline_rounded,
                        size: 20,
                        color: scheme.primary,
                      ),
                    ),
                    const SizedBox(width: StageSpace.s),
                    Flexible(
                      child: Text(
                        name.isEmpty
                            ? 'Ereignis anlegen'
                            : 'Ereignis mit $name anlegen',
                        style: StageText.button.copyWith(color: scheme.primary),
                      ),
                    ),
                    const SizedBox(width: StageSpace.m),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (!empty) return button;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.only(
            left: room.time + RowRoom.dot + StageSpace.s,
            right: StageSpace.l,
          ),
          child: Text(
            '${name.isEmpty ? 'Diese Figur' : name} kommt hier noch nicht vor. '
            'Was hat sie geprägt, bevor das Stück beginnt?',
            style: StoryField.textStyle.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        button,
      ],
    );
  }
}

/// Nothing yet: what the line is good for, and two ways to begin.
class _Empty extends StatelessWidget {
  const _Empty({
    required this.scenes,
    required this.onAdd,
    required this.onAdopt,
  });

  /// How many can be taken over.
  final int scenes;
  final VoidCallback onAdd, onAdopt;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(StageSpace.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.history_rounded, size: 32, color: scheme.primary),
              const SizedBox(height: StageSpace.m),
              WholeText(
                'Was ist geschehen, bevor der Vorhang aufgeht, und was '
                'zwischen den Szenen?',
                textAlign: TextAlign.center,
                style: StoryField.textStyle.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: StageSpace.l),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: StageSpace.s,
                runSpacing: StageSpace.s,
                children: [
                  OutlinedButton(
                    onPressed: onAdd,
                    child: const Text('Ereignis anlegen'),
                  ),
                  if (scenes > 0)
                    TextButton(
                      onPressed: onAdopt,
                      child: Text(
                        '${Fmt.count(scenes, 'Szene', 'Szenen')} übernehmen',
                        textAlign: TextAlign.center,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

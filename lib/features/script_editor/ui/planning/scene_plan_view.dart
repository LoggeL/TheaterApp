import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../shared/feedback.dart';
import '../../../../shared/widgets.dart';
import '../../../scripts/ui/widgets/reader_sheet_frame.dart';
import '../../domain/planning/scene_plan.dart';
import '../../domain/planning/script_timeline.dart';
import '../../domain/planning/source_memo.dart';
import '../../domain/script_editor.dart';
import '../../domain/script_source.dart';
import '../undo_message.dart';
import 'notes_panel.dart';
import 'planning_parts.dart';

part 'scene_card.dart';

/// The play as cards, one per scene: title, place, content and how far it is
/// are written right on the card. Drag them into another order, or put them
/// aside. Works before a single line is written: Enter in a title makes the
/// next scene.
class ScenePlanView extends StatefulWidget {
  const ScenePlanView({
    super.key,
    required this.editor,
    this.onOpenBlock,
    this.onOpenScene,
  });
  final ScriptEditor editor;
  final ValueChanged<String>? onOpenBlock, onOpenScene;

  /// Cards become no narrower than this before a column goes.
  static const _cardWidth = 300.0;
  static const _gap = StageSpace.l;

  static int columnsFor(BuildContext context, double width) {
    final card = MediaQuery.textScalerOf(context).scale(_cardWidth);
    return ((width + _gap) / (card + _gap)).floor().clamp(1, 4);
  }

  @override
  State<ScenePlanView> createState() => _ScenePlanViewState();
}

typedef _Built = ({
  PlanCard card,
  (bool, bool, bool, bool) looks,
  Widget widget,
});

class _ScenePlanViewState extends State<ScenePlanView> {
  final _scroll = ScrollController();
  final _titles = <String, FocusNode>{};
  final _cards = <String, GlobalKey>{};

  /// The scene whose title takes the caret as soon as its card is there.
  String? _wanted;
  final _dragging = ValueNotifier<String?>(null);
  EdgeDraggingAutoScroller? _edge;

  ScriptEditor get _editor => widget.editor;

  final _memo = SourceMemo(ScenePlan.of, notes: true);

  /// As the script is right now; what is on the screen may be a frame behind
  /// somebody who types fast.
  ScenePlan get _plan => _memo.of(_editor.source);
  PlanCard? _cardOf(String id) => [
    ..._plan.played,
    ..._plan.parked,
  ].where((c) => c.scene.id == id).firstOrNull;

  /// The cards as last built: one stays as it is while others change.
  final _built = <String, _Built>{};

  @override
  void didUpdateWidget(ScenePlanView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.editor != widget.editor) _built.clear();
  }

  @override
  void dispose() {
    _edge?.stopAutoScroll();
    _dragging.dispose();
    for (final node in _titles.values) {
      node.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  FocusNode _titleOf(String id) =>
      _titles[id] ??= FocusNode(debugLabel: 'scene title $id');

  void _forget(ScenePlan plan) {
    final there = {
      for (final c in plan.played) c.scene.id,
      for (final c in plan.parked) c.scene.id,
    };
    if (_titles.length + _cards.length <= there.length * 2) return;
    final gone = [
      for (final id in _titles.keys)
        if (!there.contains(id)) id,
    ];
    _cards.removeWhere((id, _) => !there.contains(id));
    _built.removeWhere((id, _) => !there.contains(id));
    if (gone.isEmpty) return;
    final nodes = [for (final id in gone) _titles.remove(id)!];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final node in nodes) {
        node.dispose();
      }
    });
  }

  /// Puts the caret into the title of [id] once the card stands.
  void _write(String id) {
    _wanted = id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _wanted != id) return;
      _wanted = null;
      _titleOf(id).requestFocus();
      _show(id);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _show(String id) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final card = _cards[id]?.currentContext;
      if (card == null || !card.mounted) return;
      final still = MediaQuery.disableAnimationsOf(card);
      for (final policy in const [
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ]) {
        Scrollable.ensureVisible(
          card,
          alignmentPolicy: policy,
          duration: still ? Duration.zero : const Duration(milliseconds: 160),
        );
      }
    });
  }

  void _add({String? after}) => _write(_editor.insertScene(after: after));

  /// Enter in the title of a scene: on to the next empty card or a new one.
  /// On a card without anything on it the list is finished instead.
  void _next(String id) {
    final plan = _plan;
    if (_cardOf(id)?.isBlank ?? true) {
      _titleOf(id).unfocus();
      _editor.deleteScene(id);
      return;
    }
    final index = plan.played.indexWhere((c) => c.scene.id == id);
    if (index < 0) {
      _titleOf(id).nextFocus();
      return;
    }
    final next = plan.played.elementAtOrNull(index + 1);
    if (next != null && next.isBlank) return _write(next.scene.id);
    _add(after: id);
  }

  /// Backspace on an empty card takes it away.
  void _removeBlank(String id) {
    final plan = _plan, card = _cardOf(id);
    if (card == null || !card.isBlank) return;
    final cards = card.scene.parked ? plan.parked : plan.played;
    final index = cards.indexWhere((c) => c.scene.id == id);
    final before = cards.elementAtOrNull(index - 1);
    _editor.deleteScene(id);
    if (index > 0 && before != null) _write(before.scene.id);
  }

  /// Puts [id] after [after], or at the beginning; out of the store as well.
  void _place(SourceScene scene, {String? after}) {
    if (after == scene.id) return;
    if (scene.parked) {
      _editor.unparkScene(scene.id, after: after);
    } else {
      _editor.moveScene(scene.id, after: after);
    }
    _show(scene.id);
  }

  void _step(ScenePlan plan, PlanCard card, int by) {
    final scenes = plan.played;
    final from = scenes.indexWhere((c) => c.scene.id == card.scene.id);
    final to = from + by;
    if (from < 0 || to < 0 || to >= scenes.length) return;
    final after = by > 0 ? to : to - 1;
    _keepFocus();
    _place(card.scene, after: after < 0 ? null : scenes[after].scene.id);
    announce(context, 'An Stelle ${to + 1} von ${scenes.length}');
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

  Future<void> _moveTo(ScenePlan plan, PlanCard card) async {
    final others = [
      for (final c in plan.played)
        if (c.scene.id != card.scene.id) c.scene,
    ];
    final after = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => ReaderSheetFrame(
        title: 'Wohin damit?',
        subtitle: sceneName(card.scene),
        child: ListView(
          shrinkWrap: true,
          padding: ReaderSheetFrame.padding,
          children: [
            RowSheet(
              leading: false,
              children: [
                SheetRow(
                  title: 'An den Anfang',
                  onTap: () => Navigator.pop(sheet, ''),
                ),
                for (final scene in others)
                  SheetRow(
                    title: 'Hinter ${sceneName(scene)}',
                    onTap: () => Navigator.pop(sheet, scene.id),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
    if (after == null || !mounted) return;
    _place(card.scene, after: after.isEmpty ? null : after);
  }

  Future<void> _delete(PlanCard card) async {
    final scene = card.scene;
    if (card.blocks > 0) {
      final sure = await confirmDestructive(
        context,
        title: '${sceneName(scene)} löschen?',
        message:
            '${Fmt.count(card.blocks, 'Zeile geht', 'Zeilen gehen')} mit. '
            'In der Ablage bliebe die Szene erhalten, ohne mitzuzählen.',
        confirmLabel: 'Löschen',
      );
      if (!sure || !mounted) return;
    }
    _editor.deleteScene(scene.id);
    showUndo(ScaffoldMessenger.of(context), _editor, 'Szene gelöscht');
  }

  void _park(PlanCard card) {
    _editor.parkScene(card.scene.id);
    showUndo(ScaffoldMessenger.of(context), _editor, 'In die Ablage gelegt');
  }

  void _act(String id, _CardAction action) {
    final plan = _plan, card = _cardOf(id);
    if (card == null) return;
    switch (action) {
      case _CardAction.open:
        widget.onOpenScene?.call(id);
      case _CardAction.add:
        _add(after: id);
      case _CardAction.earlier:
        _step(plan, card, -1);
      case _CardAction.later:
        _step(plan, card, 1);
      case _CardAction.moveTo:
        _moveTo(plan, card);
      case _CardAction.note:
        showNoteSheet(
          context,
          editor: _editor,
          on: NoteTarget.scene,
          target: id,
        );
      case _CardAction.park:
        _park(card);
      case _CardAction.fetch:
        _place(card.scene, after: plan.played.lastOrNull?.scene.id);
      case _CardAction.delete:
        _delete(card);
    }
  }

  void _dragged(Offset position) {
    final scrollable = _scroll.hasClients
        ? _scroll.position.context.notificationContext
        : null;
    final state = scrollable == null ? null : Scrollable.maybeOf(scrollable);
    if (state == null) return;
    if (_edge?.scrollable != state) {
      _edge = EdgeDraggingAutoScroller(state, velocityScalar: 30);
    }
    _edge!.startAutoScrollIfNecessary(
      Rect.fromCenter(center: position, width: 1, height: 120),
    );
  }

  void _dropped() {
    _edge?.stopAutoScroll();
    _dragging.value = null;
  }

  Widget _card(ScenePlan plan, PlanCard card, {required bool sideways}) {
    final id = card.scene.id;
    final first = plan.played.firstOrNull?.scene.id == id;
    final last = plan.played.lastOrNull?.scene.id == id;
    final looks = (sideways, first, last, widget.onOpenScene != null);
    final built = _built[id];
    if (built != null && built.looks == looks && built.card.same(card)) {
      return built.widget;
    }
    final view = _SceneCard(
      key: _cards[id] ??= GlobalKey(debugLabel: 'scene card $id'),
      card: card,
      editor: _editor,
      title: _titleOf(id),
      sideways: sideways,
      dragging: _dragging,
      canOpen: widget.onOpenScene != null,
      isFirst: first,
      isLast: last,
      onAction: (action) => _act(id, action),
      onEnter: () => _next(id),
      onRemoveBlank: () => _removeBlank(id),
      onDragStart: () => _dragging.value = id,
      onDragMove: _dragged,
      onDragEnd: _dropped,
      onDrop: (dragged, {required bool before}) =>
          _dropAt(dragged, id, before: before),
    );
    _built[id] = (card: card, looks: looks, widget: view);
    return view;
  }

  void _dropAt(String id, String targetId, {required bool before}) {
    final plan = _plan, moved = _cardOf(id), target = _cardOf(targetId);
    if (moved == null || target == null || id == targetId) return;
    if (target.scene.parked) {
      if (!moved.scene.parked) _park(moved);
      return;
    }
    if (!before) return _place(moved.scene, after: target.scene.id);
    String? after;
    for (final card in plan.played) {
      if (card.scene.id == target.scene.id) break;
      if (card.scene.id != id) after = card.scene.id;
    }
    _place(moved.scene, after: after);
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
    child: SourceBuilder(
      editor: _editor,
      make: _memo.of,
      notes: true,
      builder: (context, plan) {
        _forget(plan);
        return LayoutBuilder(
          builder: (context, box) => _page(context, plan, box.maxWidth),
        );
      },
    ),
  );

  Widget _page(BuildContext context, ScenePlan plan, double width) {
    final margin = StageSpace.pageForWidth(width);
    final room = (width - 2 * margin).clamp(0.0, 1360.0);
    final side = (width - room) / 2;
    final columns = ScenePlanView.columnsFor(context, room);
    final cards = plan.played, parked = plan.parked;
    // The last cell makes a new scene.
    final cells = cards.length + 1;
    final rows = (cells / columns).ceil();
    return CustomScrollView(
      controller: _scroll,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, StageSpace.l, side, StageSpace.l),
          sliver: SliverToBoxAdapter(
            child: _PlanHead(plan: plan, onRenumber: _editor.renumberScenes),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: side),
          sliver: SliverList.builder(
            itemCount: rows,
            itemBuilder: (context, row) => _Row(
              columns: columns,
              children: [
                for (
                  var i = row * columns;
                  i < (row + 1) * columns && i < cells;
                  i++
                )
                  if (i < cards.length)
                    _card(plan, cards[i], sideways: columns > 1)
                  else
                    _AddCard(
                      first: cards.isEmpty,
                      onAdd: () => _add(after: cards.lastOrNull?.scene.id),
                      onDrop: (id) {
                        final last = cards.lastOrNull;
                        if (last != null) {
                          _dropAt(id, last.scene.id, before: false);
                        }
                      },
                    ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, StageSpace.s, side, 0),
          sliver: SliverToBoxAdapter(
            child: _StoreHead(
              count: parked.length,
              dragging: _dragging,
              isParked: (id) => parked.any((c) => c.scene.id == id),
              onDrop: (id) {
                final card = cards.where((c) => c.scene.id == id).firstOrNull;
                if (card != null) _park(card);
              },
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 0, side, StageSpace.xxl),
          sliver: SliverList.builder(
            itemCount: (parked.length / columns).ceil(),
            itemBuilder: (context, row) => _Row(
              columns: columns,
              children: [
                for (final card in parked.skip(row * columns).take(columns))
                  _card(plan, card, sideways: columns > 1),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Cards beside each other, all as high as the highest.
class _Row extends StatelessWidget {
  const _Row({required this.columns, required this.children});
  final int columns;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: ScenePlanView._gap),
    child: columns == 1
        ? children.single
        : IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < columns; i++) ...[
                  if (i > 0) const SizedBox(width: ScenePlanView._gap),
                  Expanded(
                    child: i < children.length
                        ? children[i]
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
  );
}

/// How long the play is and how far its scenes are.
class _PlanHead extends StatelessWidget {
  const _PlanHead({required this.plan, required this.onRenumber});
  final ScenePlan plan;
  final VoidCallback onRenumber;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final time = plan.duration > Duration.zero
        ? ' · ${aboutTime(plan.duration)}'
        : '';
    final title = Semantics(
      header: true,
      child: Text(
        plan.played.isEmpty
            ? 'Szenenplan'
            : '${Fmt.count(plan.played.length, 'Szene', 'Szenen')}$time',
        style: StageText.section.copyWith(color: scheme.onSurface),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (plan.inSequence)
          title
        else
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: StageSpace.s,
            children: [
              title,
              Tooltip(
                message: 'Nummeriert die Szenen von 1 an durch',
                child: TextButton(
                  onPressed: onRenumber,
                  child: const Text('Neu nummerieren'),
                ),
              ),
            ],
          ),
        const SizedBox(height: StageSpace.xs),
        if (plan.played.isEmpty)
          Text(
            'Leg eine Karte je Szene an und schreib darauf, was passiert. '
            'Den Text brauchst du dafür noch nicht.',
            style: quiet,
          )
        else
          Wrap(
            spacing: StageSpace.l,
            runSpacing: StageSpace.xs,
            children: [
              for (final status in SceneStatus.values.reversed)
                if (plan.withStatus(status) case final count when count > 0)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: status.tone(theme.brightness),
                        ),
                        child: const SizedBox.square(dimension: 8),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '$count ${switch (status) {
                          SceneStatus.done => 'fertig',
                          SceneStatus.none => 'ohne Stand',
                          _ => status.label,
                        }}',
                        style: quiet,
                      ),
                    ],
                  ),
            ],
          ),
        if (plan.played.where((c) => c.duration > Duration.zero).length > 1)
          Padding(
            padding: const EdgeInsets.only(top: StageSpace.m),
            child: _Lengths(plan: plan),
          ),
        if (hasKeyboard && MediaQuery.sizeOf(context).width >= 600)
          Padding(
            padding: const EdgeInsets.only(top: StageSpace.s),
            child: Text(
              'Enter im Titel: nächste Szene · $commandKey+Enter: neue Szene '
              'aus jedem Feld · Alt+Pfeil hoch/runter: verschieben',
              style: quiet,
            ),
          ),
      ],
    );
  }
}

/// The scenes as long as they play, so that one that has become too long
/// shows at a glance.
class _Lengths extends StatelessWidget {
  const _Lengths({required this.plan});
  final ScenePlan plan;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return ExcludeSemantics(
      child: SizedBox(
        height: 14,
        child: Row(
          children: [
            for (final (i, card)
                in plan.played.where((c) => c.duration.inSeconds > 0).indexed)
              Expanded(
                flex: card.duration.inSeconds,
                child: Tooltip(
                  message:
                      '${sceneName(card.scene)}: '
                      '${playingTime(card.duration)}',
                  child: Padding(
                    padding: EdgeInsets.only(left: i == 0 ? 0 : 2),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: card.scene.status.tone(brightness),
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The last card: makes a new scene, and takes one dropped at the end.
class _AddCard extends StatelessWidget {
  const _AddCard({
    required this.first,
    required this.onAdd,
    required this.onDrop,
  });
  final bool first;
  final VoidCallback onAdd;
  final ValueChanged<String> onDrop;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DragTarget<String>(
      onAcceptWithDetails: (details) => onDrop(details.data),
      builder: (context, dragged, _) => Material(
        color: dragged.isEmpty
            ? Colors.transparent
            : scheme.primary.withValues(alpha: .08),
        shape: RoundedRectangleBorder(
          borderRadius: StageRadius.sheetAll,
          side: BorderSide(
            color: dragged.isEmpty ? scheme.outlineVariant : scheme.primary,
            width: dragged.isEmpty ? 1 : 2,
          ),
        ),
        child: InkWell(
          key: const ValueKey('plan-add'),
          borderRadius: StageRadius.sheetAll,
          onTap: onAdd,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 72),
            child: Padding(
              padding: const EdgeInsets.all(StageSpace.l),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add_rounded, color: scheme.primary),
                  const SizedBox(width: StageSpace.s),
                  Flexible(
                    child: Text(
                      first ? 'Erste Szene anlegen' : 'Szene anlegen',
                      style: StageText.button.copyWith(color: scheme.primary),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The heading of what is put aside; a scene dropped here goes there.
class _StoreHead extends StatelessWidget {
  const _StoreHead({
    required this.count,
    required this.dragging,
    required this.isParked,
    required this.onDrop,
  });
  final int count;
  final ValueNotifier<String?> dragging;
  final bool Function(String id) isParked;
  final ValueChanged<String> onDrop;

  @override
  Widget build(BuildContext context) => DragTarget<String>(
    onWillAcceptWithDetails: (details) => !isParked(details.data),
    onAcceptWithDetails: (details) => onDrop(details.data),
    builder: (context, over, _) => ValueListenableBuilder(
      valueListenable: dragging,
      builder: (context, dragged, _) {
        final scheme = Theme.of(context).colorScheme;
        final waits = dragged != null && !isParked(dragged);
        if (count == 0 && !waits) return const SizedBox.shrink();
        return Container(
          padding: const EdgeInsets.fromLTRB(
            StageSpace.m,
            StageSpace.m,
            StageSpace.m,
            StageSpace.m,
          ),
          margin: const EdgeInsets.only(bottom: StageSpace.m),
          decoration: BoxDecoration(
            borderRadius: StageRadius.sheetAll,
            color: over.isEmpty
                ? scheme.onSurface.withValues(alpha: .04)
                : scheme.primary.withValues(alpha: .1),
            border: Border.all(
              color: waits ? scheme.primary : Colors.transparent,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.inventory_2_outlined,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: StageSpace.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        count == 0 ? 'Ablage' : 'Ablage $count',
                        style: StageText.rowStrong.copyWith(
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    Text(
                      waits
                          ? 'Hier ablegen, um die Szene herauszunehmen'
                          : 'Gestrichenes bleibt hier erhalten. Es zählt nicht '
                                'mit und wird nicht veröffentlicht.',
                      style: StageText.note.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

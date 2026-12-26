import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../../../shared/feedback.dart';
import '../../../scripts/ui/widgets/reader_sheet_frame.dart';
import '../../domain/free/free_text.dart' show firstWords;
import '../../domain/planning/scene_plan.dart';
import '../../domain/planning/script_timeline.dart';
import '../../domain/planning/source_memo.dart';
import '../../domain/script_editor.dart';
import '../../domain/script_source.dart';
import '../../domain/story/scene_order.dart';
import '../../state/scene_sharing.dart';
import '../story/kit/kit.dart';
import '../story/kit/kit_menu.dart' show KitPill;
import '../workspace/page_count.dart';
import 'notes_panel.dart';
import 'planning_parts.dart';
import 'scene_act_head.dart';
import 'scene_sheet.dart';
import 'scene_story.dart';

part 'scene_card.dart';
part 'scene_plan_head.dart';

/// The play as cards, one per scene: title, place, content and how far it is
/// are written right on the card. Drag them into another order, or put them
/// aside. Works before a single line is written: Enter in a title makes the
/// next scene.
///
/// With a [story] the acts divide the plan, a card names the strands of its
/// scene, and its sheet opens below it: one at a time, as it takes the whole
/// width, and it stays open until it is closed or another one is.
class ScenePlanView extends StatefulWidget {
  const ScenePlanView({
    super.key,
    required this.editor,
    this.onOpenBlock,
    this.onOpenScene,
    this.story,
    this.sharing,
    this.onShare,
    this.pages,
  });
  final ScriptEditor editor;
  final ValueChanged<String>? onOpenBlock, onOpenScene;

  /// Of the same [editor]; without it the plan knows only the script.
  final StoryDesk? story;

  /// Who else reads single scenes.
  final SceneSharing? sharing;

  /// Lets others read a scene; null when that is not up to the member.
  final ValueChanged<String>? onShare;

  /// How long the scenes are on paper.
  final PageCount? pages;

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

typedef _Looks = ({
  bool sideways,
  bool first,
  bool last,
  bool canOpen,
  bool open,
  bool beginsAct,
  bool acts,
  bool canShare,
  SceneReaders readers,
  bool changed,
  String? length,
  SceneStory? story,
});

typedef _Built = ({PlanCard card, _Looks looks, Widget widget});

/// Everything the page shows, read out of the script at once.
class _Play {
  _Play(this.plan, this.book, this.parts)
    : cards = {
        for (final card in [...plan.played, ...plan.parked])
          card.scene.id: card,
      },
      stories = book == null
          ? const {}
          : storiesOf(book, [...plan.played, ...plan.parked]);
  final ScenePlan plan;
  final StoryBook? book;

  /// Without the part before the first act where nothing is played there.
  final List<PlayPart> parts;
  final Map<String, PlanCard> cards;
  final Map<String, SceneStory> stories;
}

/// One line of the plan.
sealed class _Line {}

class _ActLine extends _Line {
  _ActLine(this.part, this.number);
  final PlayPart part;
  final int number;
}

class _CardLine extends _Line {
  _CardLine(this.cards, {this.add});
  final List<PlanCard> cards;

  /// Where the last cell puts a new scene; null when there is none.
  final SceneSlot? add;
}

class _SheetLine extends _Line {
  _SheetLine(this.card, this.column);
  final PlanCard card;
  final int column;
}

class _ScenePlanViewState extends State<ScenePlanView> {
  final _scroll = ScrollController();
  final _titles = <String, FocusNode>{}, _actTitles = <String, FocusNode>{};
  final _cards = <String, GlobalKey>{}, _actHeads = <String, GlobalKey>{};

  /// The scene whose title takes the caret as soon as its card is there.
  String? _wanted;
  final _dragging = ValueNotifier<String?>(null);
  EdgeDraggingAutoScroller? _edge;

  /// The scene whose sheet is open.
  String? _open;
  GlobalKey<SceneSheetState> _sheet = GlobalKey();

  /// The strand or character whose scenes are shown alone, and those scenes.
  /// One that was there stays until another choice is made: nothing one works
  /// on disappears, and a new scene is there as well.
  String? _only;
  final _shown = <String>{};

  ScriptEditor get _editor => widget.editor;

  final _memo = SourceMemo(ScenePlan.of, notes: true);
  final _books = SourceMemo(StoryBook.of, cards: true);

  /// As the script is right now; what is on the screen may be a frame behind
  /// somebody who types fast.
  ScenePlan get _plan => _memo.of(_editor.source);
  StoryBook get _book => _books.of(_editor.source);
  PlanCard? _cardOf(String id) => [
    ..._plan.played,
    ..._plan.parked,
  ].where((c) => c.scene.id == id).firstOrNull;

  static List<PlayPart> _partsOf(StoryBook book) {
    final parts = partsOf(book);
    return parts.length > 1 && parts.first.scenes.isEmpty
        ? parts.sublist(1)
        : parts;
  }

  _Play _read(ScriptSource source) {
    final plan = _memo.of(source);
    if (widget.story == null) {
      return _Play(plan, null, [
        PlayPart(null, [for (final card in plan.played) card.scene.id]),
      ]);
    }
    final book = _books.of(source);
    return _Play(plan, book, _partsOf(book));
  }

  /// The cards as last built: one stays as it is while others change.
  final _built = <String, _Built>{};

  /// The scenes of each line as it was laid out last, down to the shelf.
  List<List<String>> _laid = const [];

  @override
  void initState() {
    super.initState();
    widget.story?.scene.addListener(_leadSoon);
    _leadSoon();
  }

  @override
  void didUpdateWidget(ScenePlanView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.editor != widget.editor) _built.clear();
    if (oldWidget.story == widget.story) return;
    oldWidget.story?.scene.removeListener(_leadSoon);
    widget.story?.scene.addListener(_leadSoon);
    _leadSoon();
  }

  @override
  void dispose() {
    widget.story?.scene.removeListener(_leadSoon);
    _edge?.stopAutoScroll();
    _dragging.dispose();
    for (final node in [..._titles.values, ..._actTitles.values]) {
      node.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  FocusNode _titleOf(String id) =>
      _titles[id] ??= FocusNode(debugLabel: 'scene title $id');
  FocusNode _actTitleOf(String id) =>
      _actTitles[id] ??= FocusNode(debugLabel: 'act title $id');

  void _forget(_Play play) {
    final there = {
      ...play.cards.keys,
      for (final part in play.parts) ?part.act?.id,
    };
    final known =
        _titles.length + _cards.length + _actTitles.length + _actHeads.length;
    if (known <= there.length * 2) return;
    _cards.removeWhere((id, _) => !there.contains(id));
    _actHeads.removeWhere((id, _) => !there.contains(id));
    _built.removeWhere((id, _) => !there.contains(id));
    final nodes = [
      for (final titles in [_titles, _actTitles])
        for (final id in titles.keys.toList())
          if (!there.contains(id)) titles.remove(id)!,
    ];
    if (nodes.isEmpty) return;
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

  /// Goes to the scene the desk asks for, once the plan is in front.
  void _leadSoon() {
    if (widget.story?.scene.value == null) return;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        final wanted = widget.story?.scene;
        final id = wanted?.value;
        if (!mounted || id == null) return;
        wanted!.value = null;
        if (_cardOf(id) == null) return;
        if (_only != null && !_shown.contains(id)) _limit(null);
        _seek(id);
      })
      ..scheduleFrame();
  }

  /// Shows the card of [id], also one so far away that it is not built: from
  /// line to line it is less and less of a guess where that is.
  void _seek(String id, [int tries = 12]) => WidgetsBinding.instance
    ..addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final position = _scroll.position;
      // The shelf always builds its first card, though it is far away.
      bool isNear(String id) {
        final card = _cards[id]?.currentContext?.findRenderObject();
        if (card == null) return false;
        final top = RenderAbstractViewport.of(card).getOffsetToReveal(card, 0);
        return (top.offset - position.pixels).abs() <
            position.viewportDimension * 1.5;
      }

      if (isNear(id)) return _show(id);
      final at = _laid.indexWhere((line) => line.contains(id));
      if (at < 0 || tries == 0) return;
      final built = [
        for (final (i, line) in _laid.indexed)
          if (line.any(isNear)) i,
      ];
      final all = position.maxScrollExtent + position.viewportDimension;
      final height = all / math.max(1, _laid.length);
      final by = built.isEmpty
          ? at * height - position.pixels
          : at < built.first
          ? math.min((at - built.first) * height, -height)
          : math.max((at - built.last) * height, height);
      position.jumpTo(
        (position.pixels + by).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
      );
      _seek(id, tries - 1);
    })
    ..scheduleFrame();

  // --------------------------------------------------------------- Order

  void _add(SceneSlot at) {
    final id = _editor.addScene(at);
    _shown.add(id);
    _write(id);
  }

  /// Right behind a scene, in its act; behind all for one put aside.
  SceneSlot _behind(String id) {
    final parts = _partsOf(_book);
    for (final part in parts) {
      if (part.scenes.contains(id)) return (act: part.act?.id, after: id);
    }
    return _endOf(parts.last);
  }

  SceneSlot _endOf(PlayPart part) =>
      (act: part.act?.id, after: part.scenes.lastOrNull);

  /// Right before a scene, in its act.
  SceneSlot _inFrontOf(PlayPart part, String id) {
    final at = part.scenes.indexOf(id);
    return (act: part.act?.id, after: at > 0 ? part.scenes[at - 1] : null);
  }

  /// Nothing is written on the card, and nothing planned or noted for it: only
  /// then it can go without a question.
  bool _isBlank(PlanCard card) =>
      card.isBlank && card.notes == 0 && !_book.isPlanned(card.scene.id);

  /// Enter in the title of a scene: on to the next empty card or a new one.
  /// On a card without anything on it the list is finished instead.
  void _next(String id) {
    final plan = _plan, card = _cardOf(id);
    if (card == null || _isBlank(card)) {
      _titleOf(id).unfocus();
      _editor.removeScene(id);
      return;
    }
    final index = plan.played.indexWhere((c) => c.scene.id == id);
    if (index < 0) {
      _titleOf(id).nextFocus();
      return;
    }
    final next = plan.played.elementAtOrNull(index + 1);
    if (next != null && _isBlank(next)) {
      _shown.add(next.scene.id);
      return _write(next.scene.id);
    }
    _add(_behind(id));
  }

  /// Backspace on an empty card takes it away.
  void _removeBlank(String id) {
    final plan = _plan, card = _cardOf(id);
    if (card == null || !_isBlank(card)) return;
    final cards = card.scene.parked ? plan.parked : plan.played;
    final index = cards.indexWhere((c) => c.scene.id == id);
    final before = index > 0 ? cards[index - 1].scene.id : null;
    _editor.removeScene(id);
    if (before != null) _write(before);
  }

  void _place(String id, SceneSlot to) {
    if (to.after == id) return;
    _editor.placeScene(id, to);
    _show(id);
  }

  /// Where a scene goes with one step up or down. The beginning of an act is
  /// a step of its own: first out of the act, then past the next scene.
  SceneSlot? _beside(String id, int by) {
    final parts = _partsOf(_book);
    final at = parts.indexWhere((part) => part.scenes.contains(id));
    if (at < 0) return null;
    final part = parts[at];
    // While only some scenes are shown, past the next one that is.
    final seen = [
      for (final scene in part.scenes)
        if (_only == null || scene == id || _shown.contains(scene)) scene,
    ];
    final next = seen.indexOf(id) + by;
    if (by < 0) {
      if (next >= 0) return _inFrontOf(part, seen[next]);
      return at == 0 ? null : _endOf(parts[at - 1]);
    }
    if (next < seen.length) return (act: part.act?.id, after: seen[next]);
    final after = parts.elementAtOrNull(at + 1);
    return after == null ? null : (act: after.act?.id, after: null);
  }

  void _step(String id, int by) {
    final from = _behind(id), to = _beside(id, by);
    if (to == null) return;
    _keepFocus();
    _place(id, to);
    final scenes = _plan.played;
    final place = scenes.indexWhere((c) => c.scene.id == id) + 1;
    announce(
      context,
      [
        'An Stelle $place von ${scenes.length}',
        if (to.act != from.act) 'jetzt ${_actPhrase(to.act)}',
      ].join(', '),
    );
  }

  /// „in Akt 2, Stillstand“
  String _actPhrase(String? act) {
    if (act == null) return 'vor dem ersten Akt';
    final acts = _book.acts;
    return 'in ${_actName(acts.indexWhere((a) => a.id == act) + 1, acts)}';
  }

  static String _actName(int number, List<StoryCard> acts) {
    final title = acts[number - 1].title.trim();
    return title.isEmpty ? 'Akt $number' : 'Akt $number, $title';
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

  Future<void> _moveTo(PlanCard card) async {
    final book = _book, moved = card.scene;
    final rows = <(String, SceneSlot)>[];
    for (final (i, part) in _partsOf(book).indexed) {
      final act = part.act;
      rows.add((
        i == 0
            ? 'An den Anfang'
            : 'An den Anfang von ${_actName(book.acts.indexOf(act!) + 1, book.acts)}',
        (act: act?.id, after: null),
      ));
      for (final id in part.scenes) {
        if (id == moved.id) continue;
        rows.add((
          'Hinter ${sceneName(book.scene(id)!)}',
          (act: act?.id, after: id),
        ));
      }
    }
    final to = await showModalBottomSheet<SceneSlot>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => ReaderSheetFrame(
        title: 'Wohin damit?',
        subtitle: sceneName(moved),
        child: ListView(
          shrinkWrap: true,
          padding: ReaderSheetFrame.padding,
          children: [
            RowSheet(
              leading: false,
              children: [
                for (final (title, slot) in rows)
                  SheetRow(
                    title: title,
                    onTap: () => Navigator.pop(sheet, slot),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
    if (to != null && mounted) _place(moved.id, to);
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
    _editor.removeScene(scene.id);
    showUndo(ScaffoldMessenger.of(context), _editor, 'Szene gelöscht');
  }

  void _park(String id) {
    _editor.shelveScene(id);
    showUndo(ScaffoldMessenger.of(context), _editor, 'In die Ablage gelegt');
  }

  void _act(String id, _CardAction action) {
    final card = _cardOf(id);
    if (card == null) return;
    switch (action) {
      case _CardAction.open:
        widget.onOpenScene?.call(id);
      case _CardAction.sheet:
        _toggle(id);
      case _CardAction.write:
        _toggle(id, write: true);
      case _CardAction.add:
        _add(_behind(id));
      case _CardAction.earlier:
        _step(id, -1);
      case _CardAction.later:
        _step(id, 1);
      case _CardAction.moveTo:
        _moveTo(card);
      case _CardAction.note:
        showNoteSheet(
          context,
          editor: _editor,
          on: NoteTarget.scene,
          target: id,
        );
      case _CardAction.share:
        widget.onShare?.call(id);
      case _CardAction.beginAct:
        _beginAct(id);
      case _CardAction.renameAct:
        if (_actFrom(id) case final act?) _actTitleOf(act.id).requestFocus();
      case _CardAction.removeAct:
        if (_actFrom(id) case final act?) _removeAct(act);
      case _CardAction.park:
        _park(id);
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

  void _dropAt(String id, String targetId, {required bool before}) {
    final moved = _cardOf(id), target = _cardOf(targetId);
    if (moved == null || target == null || id == targetId) return;
    if (target.scene.parked) {
      if (!moved.scene.parked) _park(id);
      return;
    }
    if (!before) return _place(id, _behind(targetId));
    final part = _partsOf(
      _book,
    ).firstWhere((part) => part.scenes.contains(targetId));
    part.scenes.remove(id);
    _place(id, _inFrontOf(part, targetId));
  }

  // ---------------------------------------------------------------- Acts

  /// The act that begins with a scene.
  StoryCard? _actFrom(String id) => _partsOf(
    _book,
  ).where((part) => part.scenes.firstOrNull == id).firstOrNull?.act;

  /// It is named where it stands.
  void _beginAct(String scene) {
    final id = _editor.addAct(scene: scene);
    _actTitleOf(id).requestFocus();
  }

  void _removeAct(StoryCard act) {
    _editor.deleteCard(act.id);
    showUndo(
      ScaffoldMessenger.of(context),
      _editor,
      'Akt entfernt, seine Szenen bleiben',
    );
  }

  /// Enter in the name of an act: on to its first scene.
  void _enterAct(String id) {
    final part = _partsOf(_book).where((p) => p.act?.id == id).firstOrNull;
    if (part == null) return;
    final first = part.scenes.firstOrNull;
    first == null ? _add((act: id, after: null)) : _write(first);
  }

  List<DeskAction> _actActions(StoryCard act) {
    final parts = partsOf(_book);
    final at = parts.indexWhere((part) => part.act?.id == act.id);
    if (at < 0) return const [];
    final before = parts[at - 1], first = parts[at].scenes.firstOrNull;
    final last = before.scenes.lastOrNull;
    return [
      DeskAction(
        Icons.edit_outlined,
        'Umbenennen',
        () => _actTitleOf(act.id).requestFocus(),
      ),
      DeskAction(
        Icons.arrow_upward_rounded,
        'Eine Szene früher beginnen',
        last == null ? null : () => _place(last, (act: act.id, after: null)),
      ),
      DeskAction(
        Icons.arrow_downward_rounded,
        'Eine Szene später beginnen',
        first == null ? null : () => _place(first, _endOf(before)),
      ),
      if (widget.story != null)
        DeskAction(
          Icons.show_chart_rounded,
          'Im Aufbau zeigen',
          () => widget.story?.open(cardRef(act.id)),
        ),
      DeskAction(
        Icons.delete_outline_rounded,
        'Akt entfernen',
        () => _removeAct(act),
        destructive: true,
      ),
    ];
  }

  // --------------------------------------------------- Sheet and choice

  /// Opens the sheet of a scene, or closes it. With [write] the caret goes
  /// along, into the sheet and back to the title.
  void _toggle(String id, {bool write = false}) {
    if (widget.story == null) return;
    final opens = _open != id;
    setState(() {
      _open = opens ? id : null;
      if (opens) _sheet = GlobalKey();
    });
    if (!opens) {
      if (write) _titleOf(id).requestFocus();
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _open != id) return;
      if (write) _sheet.currentState?.begin();
      _reveal(id);
    });
  }

  /// Scrolls so far that the open sheet is seen, but no further than to its
  /// card.
  void _reveal(String id) {
    final card = _cards[id]?.currentContext?.findRenderObject();
    final sheet = _sheet.currentContext?.findRenderObject();
    if (card == null || sheet == null || !_scroll.hasClients) return _show(id);
    final position = _scroll.position;
    final viewport = RenderAbstractViewport.of(card);
    final top = viewport.getOffsetToReveal(card, 0).offset - StageSpace.s;
    final bottom = viewport.getOffsetToReveal(sheet, 1).offset + StageSpace.l;
    final to = math
        .min(top, math.max(position.pixels, bottom))
        .clamp(position.minScrollExtent, position.maxScrollExtent);
    if ((to - position.pixels).abs() < 1) return;
    if (MediaQuery.disableAnimationsOf(context)) return position.jumpTo(to);
    position.animateTo(
      to,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  KeyEventResult _sheetKey(PlanCard card, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      _toggle(card.scene.id, write: true);
      return KeyEventResult.handled;
    }
    return _cardKey(
      event,
      parked: card.scene.parked,
      sheet: true,
      act: (action) => _act(card.scene.id, action),
    );
  }

  Future<void> _choose() async {
    final ref = await pickRef(
      context,
      _book,
      selected: _only ?? '',
      kinds: const {RefKind.strand, RefKind.figure},
      title: 'Nur Szenen mit …',
      none: 'Alle Szenen',
    );
    if (ref != null && mounted) _limit(ref.isEmpty ? null : ref);
  }

  void _limit(String? ref) => setState(() {
    _only = ref;
    _shown.clear();
  });

  // --------------------------------------------------------------- Build

  Widget _card(
    _Play play,
    PlanCard card, {
    required bool sideways,
    bool first = false,
    bool last = false,
    bool beginsAct = false,
  }) {
    final id = card.scene.id;
    final looks = (
      sideways: sideways,
      first: first,
      last: last,
      canOpen: widget.onOpenScene != null,
      open: _open == id,
      beginsAct: beginsAct,
      acts: _editor.hasStory,
      canShare: widget.onShare != null,
      readers: widget.sharing?.readersOf(id) ?? SceneReaders.author,
      changed: widget.sharing?.isChanged(id) ?? false,
      length: widget.pages?.lengthOf(id),
      story: play.stories[id],
    );
    final built = _built[id];
    if (built != null && built.looks == looks && built.card.same(card)) {
      return built.widget;
    }
    final view = _SceneCard(
      key: _cards[id] ??= GlobalKey(debugLabel: 'scene card $id'),
      card: card,
      editor: _editor,
      title: _titleOf(id),
      looks: looks,
      dragging: _dragging,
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
    child: ListenableBuilder(
      listenable: Listenable.merge([
        widget.sharing,
        // Behind the manuscript the plan rests and catches up when called.
        if (TickerMode.valuesOf(context).enabled) widget.pages,
      ]),
      builder: (context, _) => SourceBuilder(
        editor: _editor,
        make: _read,
        notes: true,
        cards: widget.story != null,
        builder: (context, play) {
          _forget(play);
          return LayoutBuilder(
            builder: (context, box) => _page(context, play, box.maxWidth),
          );
        },
      ),
    ),
  );

  /// [cards] in rows of [columns], with the open sheet below its card.
  Iterable<_Line> _rows(
    List<PlanCard> cards,
    int columns, {
    SceneSlot? add,
  }) sync* {
    final cells = cards.length + (add == null ? 0 : 1);
    for (var from = 0; from < cells; from += columns) {
      final row = cards.skip(from).take(columns).toList();
      yield _CardLine(row, add: from + columns >= cells ? add : null);
      final open = row.indexWhere((card) => card.scene.id == _open);
      if (open >= 0) yield _SheetLine(row[open], open);
    }
  }

  Widget _page(BuildContext context, _Play play, double width) {
    final margin = StageSpace.pageForWidth(width);
    final room = (width - 2 * margin).clamp(0.0, 1360.0);
    final side = (width - room) / 2;
    final columns = ScenePlanView.columnsFor(context, room);
    final plan = play.plan, book = play.book;
    if (play.cards.isEmpty && (book?.acts.isEmpty ?? true)) {
      _laid = const [];
      return StoryEmpty(
        icon: Icons.curtains_outlined,
        text:
            'Leg für jede Szene eine Karte an und schreib darauf, was '
            'passiert. Den Text brauchst du dafür noch nicht.',
        action: 'Erste Szene anlegen',
        onAction: () => _add(_endOf(_partsOf(_book).last)),
      );
    }

    final only = _only == null ? null : book?.place(_only!);
    if (only != null) {
      _shown.addAll(
        scenesWith(book!, [...plan.played, ...plan.parked], only.ref),
      );
    }
    bool isShown(String id) => only == null || _shown.contains(id);

    final lines = <_Line>[], begins = <String>{};
    var acts = 0;
    String? first, last;
    for (final part in play.parts) {
      final act = part.act;
      if (act != null) acts++;
      final scenes = part.scenes.where(isShown).toList();
      if (only != null && scenes.isEmpty) continue;
      if (act != null) {
        lines.add(_ActLine(part, acts));
        if (scenes.isNotEmpty && scenes.first == part.scenes.first) {
          begins.add(scenes.first);
        }
      }
      lines.addAll(
        _rows(
          [for (final id in scenes) play.cards[id]!],
          columns,
          add: only == null && part == play.parts.last ? _endOf(part) : null,
        ),
      );
      if (scenes.isEmpty) continue;
      // Past an empty act there is still a way.
      if (part == play.parts.first) first = scenes.first;
      last = part == play.parts.last ? scenes.last : null;
    }
    final parked = [
      for (final card in plan.parked)
        if (isShown(card.scene.id)) card,
    ];
    final stored = _rows(parked, columns).toList();
    _laid = [
      for (final line in [...lines, ...stored])
        if (line is _CardLine) [for (final card in line.cards) card.scene.id],
    ];

    Widget line(BuildContext context, _Line line) => switch (line) {
      _ActLine(:final part, :final number) => Padding(
        padding: EdgeInsets.only(
          top: line == lines.first ? 0 : StageSpace.s,
          bottom: ScenePlanView._gap,
        ),
        child: _actHead(play, part, number),
      ),
      _CardLine(:final cards, :final add) => _Row(
        columns: columns,
        children: [
          for (final card in cards)
            _card(
              play,
              card,
              sideways: columns > 1,
              first: card.scene.id == first,
              last: card.scene.id == last,
              beginsAct: begins.contains(card.scene.id),
            ),
          if (add != null)
            _AddCard(
              first: plan.played.isEmpty,
              onAdd: () => _add(_endOf(_partsOf(_book).last)),
              onDrop: (id) => _place(id, _endOf(_partsOf(_book).last)),
            ),
        ],
      ),
      _SheetLine(:final card, :final column) => Padding(
        padding: const EdgeInsets.only(bottom: ScenePlanView._gap),
        child: SceneSheet(
          key: _sheet,
          desk: widget.story!,
          book: book!,
          card: card,
          notch: () {
            final cell = (room + ScenePlanView._gap) / columns;
            return cell * column + (cell - ScenePlanView._gap) / 2;
          }(),
          strand: only?.card?.id,
          onClose: () => _toggle(card.scene.id, write: hasKeyboard),
          onKey: (_, event) => _sheetKey(card, event),
        ),
      ),
    };

    return CustomScrollView(
      controller: _scroll,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, StageSpace.l, side, StageSpace.l),
          sliver: SliverToBoxAdapter(
            child: _PlanHead(
              plan: plan,
              onRenumber: _editor.renumberScenes,
              hasStory: book != null,
              begins: begins,
              only: only,
              isShown: isShown,
              onChoose: _choose,
              onAll: () => _limit(null),
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: side),
          sliver: SliverList.builder(
            itemCount: lines.length,
            itemBuilder: (context, i) => line(context, lines[i]),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, StageSpace.s, side, 0),
          sliver: SliverToBoxAdapter(
            child: _StoreHead(
              count: parked.length,
              dragging: _dragging,
              isParked: (id) => play.cards[id]?.scene.parked ?? false,
              onDrop: _park,
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 0, side, StageSpace.xxl),
          sliver: SliverList.builder(
            itemCount: stored.length,
            itemBuilder: (context, i) => line(context, stored[i]),
          ),
        ),
      ],
    );
  }

  Widget _actHead(_Play play, PlayPart part, int number) {
    final act = part.act!, id = act.id;
    return ActHead(
      key: _actHeads[id] ??= GlobalKey(debugLabel: 'act $id'),
      act: act,
      number: number,
      scenes: part.scenes.length,
      duration: part.scenes.fold(
        Duration.zero,
        (sum, scene) => sum + play.cards[scene]!.duration,
      ),
      title: _actTitleOf(id),
      onTitle: (text) => _editor.updateCard(id, {'title': text}),
      onEnter: () => _enterAct(id),
      items: () => _actActions(act),
      onDrop: (scene) => _place(scene, (act: id, after: null)),
      // The last one has the card that adds a scene right below.
      onAdd: part.scenes.isEmpty && part != play.parts.last
          ? () => _add((act: id, after: null))
          : null,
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

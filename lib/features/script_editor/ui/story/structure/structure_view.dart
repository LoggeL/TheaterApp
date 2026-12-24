import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../domain/planning/script_timeline.dart' show aboutTime;
import '../../../domain/planning/source_memo.dart';
import '../../../domain/story/structures.dart';
import '../kit/kit.dart';
import 'act_list.dart';
import 'arc_head.dart';
import 'scene_panel.dart';
import 'structure_plan.dart';
import 'structure_sheet.dart';
import 'tension_arc.dart';

/// Where one was, for coming back from the strands or the timeline.
class _Memory {
  String? scene, strand;
}

final _memories = Expando<_Memory>();

/// The acts and the arc of the play: how tense it is from scene to scene,
/// what the chosen one does for it, and below it the acts with their scenes.
class StructureView extends StatefulWidget {
  const StructureView({super.key, required this.story});
  final StoryDesk story;

  /// From here on the arc stays in place, with the acts and the chosen scene
  /// side by side below it.
  static const _wide = 900.0, _high = 620.0;

  @override
  State<StructureView> createState() => _StructureViewState();
}

class _StructureViewState extends State<StructureView> {
  final _memo = SourceMemo(StructurePlan.of, cards: true);
  final _scroll = ScrollController();
  final _sliver = GlobalKey();
  final _arcFocus = FocusNode(debugLabel: 'tension arc');
  final _entryKeys = <String, GlobalKey>{};
  final _titles = <String, FocusNode>{};
  final _rows = <String, ({Object looks, Widget row})>{};

  /// The scene that is open as a page of its own, on narrow screens.
  final _page = ValueNotifier<String?>(null);

  /// What a jump to an act is for, so that a later one stops it.
  int _jump = 0;

  StoryDesk get _desk => widget.story;
  _Memory get _memory => _memories[_desk] ??= _Memory();
  StructurePlan get _plan => _memo.of(_desk.editor.source);

  @override
  void initState() {
    super.initState();
    _desk.act.addListener(_actChosen);
    if (_desk.act.value case final id?) unawaited(_show('act-$id'));
  }

  @override
  void didUpdateWidget(StructureView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.story == _desk) return;
    oldWidget.story.act.removeListener(_actChosen);
    _desk.act.addListener(_actChosen);
    _rows.clear();
  }

  @override
  void dispose() {
    _desk.act.removeListener(_actChosen);
    _scroll.dispose();
    _page.dispose();
    _arcFocus.dispose();
    for (final node in _titles.values) {
      node.dispose();
    }
    super.dispose();
  }

  // ------------------------------------------------------------ Choosing

  void _choose(String scene) {
    _desk.act.value = null;
    if (_memory.scene != scene) setState(() => _memory.scene = scene);
  }

  void _openPage(String scene) {
    _choose(scene);
    _page.value = scene;
  }

  void _actChosen() {
    setState(() {});
    if (_desk.act.value case final id?) unawaited(_show('act-$id'));
  }

  /// Scrolls to an entry of the list. What is out of sight is not built, so
  /// this looks for it step by step.
  Future<void> _show(String entry) async {
    final jump = ++_jump;
    for (var tries = 0; tries < 60; tries++) {
      WidgetsBinding.instance.scheduleFrame();
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || jump != _jump || !_scroll.hasClients) return;
      if (_entryKeys[entry]?.currentContext case final there?
          when there.mounted) {
        await Scrollable.ensureVisible(
          there,
          alignment: .04,
          duration: MediaQuery.disableAnimationsOf(there)
              ? Duration.zero
              : const Duration(milliseconds: 160),
        );
        return;
      }
      final target = _keysNow.indexOf(entry);
      final sliver = _sliver.currentContext?.findRenderObject();
      if (target < 0 || sliver is! RenderSliverMultiBoxAdaptor) return;
      final first = sliver.firstChild, position = _scroll.position;
      final back = first != null && sliver.indexOf(first) > target;
      final to =
          (position.pixels + (back ? -.8 : .8) * position.viewportDimension)
              .clamp(position.minScrollExtent, position.maxScrollExtent);
      if (to == position.pixels) return;
      _scroll.jumpTo(to);
    }
  }

  // ------------------------------------------------------------- Writing

  void _setLevel(ArcScene scene, int? level) {
    if (level == scene.level) return;
    _desk.editor.writeSceneSheet(scene.id, {
      'level': level == null ? '' : '$level',
    });
  }

  void _undoable(String message) =>
      showUndo(ScaffoldMessenger.of(context), _desk.editor, message);

  /// Begins an act with [scene] and puts the caret into its name.
  void _addAct(String scene) {
    final id = _desk.editor.addAct(scene: scene);
    _page.value = null;
    _desk.act.value = id;
    final title = _titleOf(id);
    unawaited(
      _show('act-$id').then((_) {
        if (mounted && title.context != null) title.requestFocus();
      }),
    );
  }

  /// Asks which scene a new act begins with.
  Future<void> _askAct() async {
    final plan = _plan;
    if (plan.scenes.length == 1 && plan.realActs.isEmpty) {
      return _addAct(plan.scenes.first.id);
    }
    final ref = await _pickScene('Womit beginnt der neue Akt?', free: true);
    if (ref != null) _addAct(ref);
  }

  Future<void> _askFirstScene(StoryCard act) async {
    final scene = await _pickScene(
      'Womit beginnt „${StoryBook.cardLabel(act)}“?',
      free: true,
      selected: act.scene,
    );
    if (scene == null) return;
    _desk.editor.updateCard(act.id, {'scene': scene});
    _desk.act.value = act.id;
    unawaited(_show('act-${act.id}'));
  }

  /// The id of a played scene; with [free] none an act begins with already.
  Future<String?> _pickScene(
    String title, {
    bool free = false,
    String? selected,
  }) async {
    final plan = _plan;
    final ref = await pickRef(
      context,
      plan.book,
      kinds: {RefKind.scene},
      title: title,
      selected: selected == null ? null : sceneRef(selected),
      without: {
        if (free)
          for (final act in plan.realActs)
            if (act.card!.scene != selected) sceneRef(act.card!.scene),
      },
    );
    if (ref == null || !mounted) return null;
    return _desk.editor.story.place(ref)?.scene?.id;
  }

  void _moveAct(ArcAct act, int to) {
    final plan = _plan;
    if (to < 0 || to >= plan.scenes.length || to == act.from) return;
    final scene = plan.scenes[to];
    _desk.editor.updateCard(act.card!.id, {'scene': scene.id});
    announce(context, '${act.name} beginnt jetzt mit ${scene.name}');
  }

  void _deleteAct(StoryCard act) {
    _desk.editor.deleteCard(act.id);
    _undoable('Akt entfernt, seine Szenen bleiben');
  }

  FocusNode _titleOf(String act) =>
      _titles[act] ??= FocusNode(debugLabel: 'act $act');

  Future<void> _askStructure() async {
    final editor = _desk.editor;
    final pick = await pickStructure(context, _plan.book);
    if (pick == null || !mounted) return;
    final (:structure, :choice) = pick;
    switch (choice) {
      case StructureChoice.remove:
        editor.writeConcept({'structure': ''});
        _undoable('Vorlage entfernt. Schritte und Akte bleiben.');
      case StructureChoice.compare:
        editor.writeConcept({'structure': structure.id});
        _undoable(
          '„${structure.name}“ gewählt. Schritte und Akte bleiben, wie sie '
          'sind.',
        );
      case StructureChoice.use:
        final before = editor.story;
        final strand = applyStructure(editor, structure);
        final after = editor.story;
        setState(() => _memory.strand = strand);
        _undoable(
          _added(
            structure,
            steps: after.beats.length - before.beats.length,
            acts: after.acts.length - before.acts.length,
            strand: StoryBook.cardLabel(after.card(strand)!),
          ),
        );
    }
  }

  static String _added(
    StoryStructure structure, {
    required int steps,
    required int acts,
    required String strand,
  }) {
    final what = [
      if (steps > 0) '${Fmt.count(steps, 'Schritt', 'Schritte')} in „$strand“',
      if (acts > 0) Fmt.count(acts, 'Akt', 'Akte'),
    ].join(' und ');
    return what.isEmpty
        ? '„${structure.name}“ gewählt. Die Schritte gab es schon.'
        : '„${structure.name}“: $what angelegt';
  }

  Future<void> _placeStep(StoryCard beat) async {
    final scene = await _pickScene(
      'Wo geschieht „${StoryBook.cardLabel(beat)}“?',
    );
    if (scene == null) return;
    _desk.editor.placeBeat(beat.id, scene: scene);
    _choose(scene);
  }

  void _sceneFrom(StoryCard beat) {
    final scene = _desk.editor.sceneFromBeat(
      beat.id,
      after: _plan.placeFor(beat),
    );
    _choose(scene);
    _undoable('Szene „${StoryBook.cardLabel(beat)}“ angelegt');
  }

  /// A play that has only steps so far gets a scene for each, and the acts of
  /// its structure.
  void _scenesFrom(List<StoryCard> beats) {
    final editor = _desk.editor, structure = _plan.structure;
    final acts = editor.together(() {
      String? last;
      for (final beat in beats) {
        last = editor.sceneFromBeat(beat.id, after: last);
      }
      final before = editor.story.acts.length;
      if (structure != null) addActs(editor, structure);
      return editor.story.acts.length - before;
    });
    final what = [
      Fmt.count(beats.length, 'Szene', 'Szenen'),
      if (acts > 0) Fmt.count(acts, 'Akt', 'Akte'),
    ].join(' und ');
    _undoable('$what angelegt');
  }

  // --------------------------------------------------------------- Build

  /// The strand below the arc: the one chosen here, else the main one; null
  /// when none is to be seen.
  StoryCard? _strandOf(StructurePlan plan) => switch (_memory.strand) {
    '' => null,
    final id? when plan.book.card(id)?.kind == CardKind.strand =>
      plan.book.card(id),
    _ => plan.mainStrand,
  };

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: _layout);

  Widget _layout(BuildContext context, BoxConstraints box) {
    final large = StageText.isLarge(context);
    final roomy =
        box.maxWidth >= StructureView._wide &&
        box.maxHeight >= StructureView._high &&
        !large;
    if (roomy) {
      return StoryBuilder(
        editor: _desk.editor,
        builder: (context, _) => _roomy(context, _plan, box.maxWidth),
      );
    }
    return StorySplit(
      desk: _desk,
      selected: _page,
      pageTitle: 'Aufbau',
      find: (book, id) => switch (book.scene(id)) {
        final scene? when !scene.parked => scene.id,
        _ => null,
      },
      // A page of its own at any width: beside the list there is no room for
      // the arc. From the width where all of it fits, the page closes.
      splitAt: box.maxWidth < StructureView._wide
          ? StructureView._wide
          : double.infinity,
      list: (context, _, _) => _narrow(context, _plan, box.maxWidth),
      detail: (context, _, id) =>
          StoryScroll(children: [?_panel(_plan, _plan.scene(id))]),
    );
  }

  /// Nothing to put in order yet.
  static bool _isBare(StructurePlan plan) =>
      plan.scenes.isEmpty &&
      plan.structure == null &&
      plan.book.beats.isEmpty &&
      plan.book.acts.isEmpty;

  Widget _roomy(BuildContext context, StructurePlan plan, double width) {
    if (_isBare(plan)) return _bare(context);
    final side = ((width - 1360) / 2).clamp(StageSpace.xl, double.infinity);
    final scene = plan.scene(_memory.scene) ?? plan.scenes.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(side, StageSpace.s, side, StageSpace.m),
          child: _arc(context, plan, scene),
        ),
        Divider(height: 1, color: Theme.of(context).dividerTheme.color),
        Expanded(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: side - StageSpace.xl),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _list(plan, scene, page: false)),
                if (scene != null) ...[
                  VerticalDivider(
                    width: 1,
                    color: Theme.of(context).dividerTheme.color,
                  ),
                  SizedBox(
                    width: (width * .36).clamp(340.0, 480.0),
                    child: FocusTraversalGroup(
                      child: SingleChildScrollView(
                        key: ValueKey(scene.id),
                        padding: const EdgeInsets.fromLTRB(
                          StageSpace.xl,
                          StageSpace.l,
                          StageSpace.xl,
                          StageSpace.xxl,
                        ),
                        child: _panel(plan, scene),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _narrow(BuildContext context, StructurePlan plan, double width) =>
      _isBare(plan)
      ? _bare(context)
      : _list(plan, plan.scene(_memory.scene), page: true, width: width);

  /// The acts with their scenes; on narrow screens below the arc and the
  /// chosen scene.
  Widget _list(
    StructurePlan plan,
    ArcScene? scene, {
    required bool page,
    double? width,
  }) {
    final margin = width == null
        ? StageSpace.xl
        : ((width - Breakpoints.wideWidth) / 2).clamp(
            StageSpace.pageForWidth(width),
            double.infinity,
          );
    final entries = _entries(plan, scene, page: page);
    _keysNow = [for (final entry in entries) entry.key];
    return FocusTraversalGroup(
      child: NotificationListener<UserScrollNotification>(
        onNotification: (note) {
          // Whoever goes on reading is done with the act.
          if (note.metrics.axis == Axis.vertical &&
              note.direction != ScrollDirection.idle &&
              _desk.act.value != null) {
            _jump++;
            _desk.act.value = null;
          }
          return false;
        },
        child: CustomScrollView(
          controller: _scroll,
          slivers: [
            if (page)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(margin, StageSpace.s, margin, 0),
                sliver: SliverToBoxAdapter(
                  child: Builder(
                    builder: (context) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _arc(context, plan, scene),
                        const SizedBox(height: StageSpace.l),
                        if (scene != null)
                          _panel(plan, scene)!
                        else if (plan.hasLevels)
                          _quiet(
                            context,
                            'Tippe eine Szene an, um zu sehen, was sie für '
                            'das Stück leistet.',
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                margin,
                StageSpace.s,
                margin,
                StageSpace.xxl * 2,
              ),
              sliver: ActSliver(
                key: _sliver,
                entries: entries,
                keys: _entryKeys,
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<String> _keysNow = const [];

  Widget _quiet(BuildContext context, String text) => Text(
    text,
    style: StageText.note.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );

  List<ActEntry> _entries(
    StructurePlan plan,
    ArcScene? chosen, {
    required bool page,
  }) {
    final strand = _strandOf(plan);
    final loose = plan.looseBeats(_memory.strand == '' ? null : strand?.id);
    ActEntry row(int index) {
      final scene = plan.scenes[index];
      return (
        key: 'scene-${scene.id}',
        build: () => _row(scene, strand, scene.id == chosen?.id, page: page),
      );
    }

    return [
      if (plan.scenes.isNotEmpty)
        (
          key: 'acts',
          build: () => StorySection(
            'Akte',
            top: page ? StageSpace.xl : StageSpace.s,
            count: plan.realActs.isEmpty ? null : plan.realActs.length,
            action: 'Akt anlegen',
            onAction: _askAct,
            note: plan.realActs.isEmpty && plan.lostActs.isEmpty
                ? 'Noch läuft das Stück ohne Akte durch. Sag, mit welcher '
                      'Szene einer beginnt, und er reicht bis zum nächsten.'
                : null,
          ),
        ),
      if (plan.acts.isEmpty)
        for (var i = 0; i < plan.scenes.length; i++) row(i),
      for (final act in plan.acts) ...[
        act.card == null
            ? (key: 'before', build: () => _before(plan, act))
            : (
                key: 'act-${act.card!.id}',
                build: () => _act(plan, act.card!, act),
              ),
        for (var i = act.from; i < act.to; i++) row(i),
      ],
      if (plan.lostActs.isNotEmpty) ...[
        (
          key: 'lost',
          build: () => const StorySection(
            'Akte ohne Platz',
            note: 'Die Szene, mit der sie begannen, wird nicht mehr gespielt.',
          ),
        ),
        for (final act in plan.lostActs)
          (key: 'act-${act.id}', build: () => _act(plan, act, null)),
      ],
      if (loose.isNotEmpty) ...[
        (
          key: 'loose',
          build: () => StorySection(
            plan.scenes.isEmpty ? 'Schritte' : 'Schritte ohne Szene',
            count: loose.length,
            note: plan.scenes.isEmpty
                ? 'Tippe einen an, um eine Szene daraus zu machen.'
                : 'Tippe einen an und wähle die Szene, in der er geschieht.',
          ),
        ),
        for (final beat in loose)
          (key: 'step-${beat.id}', build: () => _looseStep(plan, beat)),
      ],
    ];
  }

  /// The row of a scene, the same one as long as nothing on it changes.
  Widget _row(
    ArcScene scene,
    StoryCard? strand,
    bool chosen, {
    required bool page,
  }) {
    final beats = [
      for (final beat in scene.beats)
        if (beat.strand == strand?.id) beat,
    ];
    final looks = (
      scene.scene.number,
      scene.scene.title,
      scene.index,
      scene.level,
      strand?.color,
      [for (final b in beats) '${b.id}/${b['step']}/${b.title}'].join('\n'),
      chosen,
      page,
    );
    final kept = _rows[scene.id];
    if (kept != null && kept.looks == looks) return kept.row;
    final id = scene.id;
    final row = SceneRow(
      scene: scene,
      beats: beats,
      color: strand?.color ?? '',
      chosen: chosen,
      onTap: () => page ? _openPage(id) : _choose(id),
      onLevel: (level) {
        if (_plan.scene(id) case final now?) _setLevel(now, level);
      },
    );
    _rows[scene.id] = (looks: looks, row: row);
    return row;
  }

  Widget _before(StructurePlan plan, ArcAct act) => Padding(
    padding: const EdgeInsets.only(top: StageSpace.m),
    child: Builder(
      builder: (context) => Wrap(
        spacing: StageSpace.m,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _quiet(
            context,
            ['Vor dem ersten Akt', plan.rangeOf(act)].join(' · '),
          ),
          TextButton(
            onPressed: () => _moveAct(plan.realActs.first, 0),
            child: Text('Zu „${plan.realActs.first.name}“ nehmen'),
          ),
        ],
      ),
    ),
  );

  /// [act] is null when its first scene is not played.
  Widget _act(StructurePlan plan, StoryCard card, ArcAct? act) {
    final room = act == null ? null : plan.roomOf(act);
    return ActHead(
      card: card,
      number: act?.number,
      facts: act == null
          ? ''
          : [
              plan.rangeOf(act),
              if (act.duration > Duration.zero) aboutTime(act.duration),
            ].join(' · '),
      titleFocus: _titleOf(card.id),
      chosen: _desk.act.value == card.id,
      problem: act != null
          ? null
          : plan.book.scene(card.scene) == null
          ? 'Die erste Szene gibt es nicht mehr.'
          : 'Die erste Szene liegt in der Ablage.',
      onPick: () => _askFirstScene(card),
      onField: (field, text) => _desk.editor.updateCard(card.id, {field: text}),
      actions: () => [
        if (act != null) ...[
          DeskAction(
            Icons.arrow_upward_rounded,
            'Eine Szene früher beginnen',
            act.from > room!.first ? () => _moveAct(act, act.from - 1) : null,
          ),
          DeskAction(
            Icons.arrow_downward_rounded,
            'Eine Szene später beginnen',
            act.from < room.last ? () => _moveAct(act, act.from + 1) : null,
          ),
        ],
        if (plan.scenes.isNotEmpty)
          DeskAction(
            Icons.curtains_outlined,
            'Erste Szene wählen …',
            () => _askFirstScene(card),
          ),
        DeskAction(
          Icons.delete_outline_rounded,
          'Akt entfernen',
          () => _deleteAct(card),
          destructive: true,
        ),
      ],
    );
  }

  Widget _looseStep(StructurePlan plan, StoryCard beat) => LooseStep(
    beat: beat,
    color: plan.book.card(beat.strand)?.color ?? '',
    hint: plan.scenes.isEmpty ? 'Szene daraus machen' : 'Szene wählen',
    onPlace: () => plan.scenes.isEmpty ? _sceneFrom(beat) : _placeStep(beat),
    actions: () => [
      if (plan.scenes.isNotEmpty)
        DeskAction(
          Icons.curtains_outlined,
          'Szene wählen …',
          () => _placeStep(beat),
        ),
      DeskAction(
        Icons.add_rounded,
        'Szene daraus machen',
        () => _sceneFrom(beat),
      ),
      DeskAction(
        Icons.timeline_rounded,
        'Bei den Strängen zeigen',
        () => _desk.open(cardRef(beat.id)),
      ),
      DeskAction(Icons.delete_outline_rounded, 'Löschen', () {
        _desk.editor.deleteCard(beat.id);
        _undoable('Schritt gelöscht');
      }, destructive: true),
    ],
  );

  Widget? _panel(StructurePlan plan, ArcScene? scene) => scene == null
      ? null
      : ScenePanel(
          key: ValueKey(scene.id),
          desk: _desk,
          plan: plan,
          scene: scene,
          strand: _strandOf(plan)?.id,
          onLevel: _setLevel,
          onAct: (scene) => _addAct(scene.id),
        );

  /// No scenes, no steps, no acts: two ways to begin.
  Widget _bare(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(StageSpace.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.show_chart_rounded, size: 32, color: scheme.primary),
              const SizedBox(height: StageSpace.m),
              WholeText(
                'Hier siehst du, wie sich dein Stück aufbaut. Eine Vorlage '
                'gibt dir ein Gerüst, oder du beginnst mit deinen Szenen.',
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
                    onPressed: _askStructure,
                    child: const Text('Vorlage wählen'),
                  ),
                  TextButton(
                    onPressed: () => _desk.show(StoryArea.scenes),
                    child: const Text('Szenen anlegen'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The arc with its name and what can be shown in it.
  Widget _arc(BuildContext context, StructurePlan plan, ArcScene? chosen) {
    final strand = _strandOf(plan), structure = plan.structure;
    final pills = Wrap(
      spacing: StageSpace.s,
      children: [
        if (plan.book.strands.isNotEmpty)
          StrandButton(
            strands: plan.book.strands,
            shown: strand,
            onChanged: (id) => setState(() => _memory.strand = id),
          ),
        StructureButton(name: structure?.name, onTap: _askStructure),
      ],
    );
    final loose = strand == null ? const [] : plan.looseBeats(strand.id);
    return LayoutBuilder(
      builder: (context, box) {
        final beside = box.maxWidth >= 620 && !StageText.isLarge(context);
        final head = Semantics(
          header: true,
          child: Text(
            'Spannungsbogen',
            style: StageText.section.copyWith(
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        );
        final rest = plan.scenes.isEmpty || loose.isEmpty
            ? null
            : TextButton(
                style: beside
                    ? null
                    : TextButton.styleFrom(padding: EdgeInsets.zero),
                onPressed: () => _show('loose'),
                child: Text(
                  '${Fmt.count(loose.length, 'Schritt', 'Schritte')} noch '
                  'ohne Szene',
                ),
              );
        // What the lines mean stands beside the name, or below the arc where
        // that is what one came for.
        final inLine = beside && box.maxWidth >= 1100;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (beside)
              Row(
                children: [
                  head,
                  const SizedBox(width: StageSpace.xl),
                  Expanded(
                    child: inLine
                        ? ArcLegend(plan: plan, arc: _arcFocus)
                        : const SizedBox(),
                  ),
                  if (inLine) ?rest,
                  const SizedBox(width: StageSpace.s),
                  pills,
                ],
              )
            else ...[
              const SizedBox(height: StageSpace.s),
              head,
              pills,
            ],
            const SizedBox(height: StageSpace.s),
            if (plan.scenes.isEmpty)
              _emptyArc(context, plan)
            else
              TensionArc(
                plan: plan,
                latest: () => (plan: _plan, scene: _memory.scene ?? chosen?.id),
                focus: _arcFocus,
                scene: chosen?.id,
                act: _desk.act.value,
                strand: strand,
                onScene: _choose,
                onAct: (id) => _desk.act.value = id,
                onLevel: _setLevel,
                onMoveAct: _moveAct,
                onOpen: _desk.openScene,
              ),
            if (!inLine && plan.scenes.isNotEmpty) ...[
              const SizedBox(height: StageSpace.s),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: StageSpace.l,
                children: [
                  ArcLegend(plan: plan, arc: _arcFocus),
                  ?rest,
                ],
              ),
            ],
          ],
        );
      },
    );
  }

  /// Without scenes the structure shows where it leads.
  Widget _emptyArc(BuildContext context, StructurePlan plan) {
    final loose = plan.looseBeats(
      _memory.strand == '' ? null : _strandOf(plan)?.id,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (plan.structure case final structure?)
          SizedBox(height: 120, child: StructureCurve(structure)),
        const SizedBox(height: StageSpace.m),
        _quiet(
          context,
          'Sobald es Szenen gibt, siehst du hier, wie gespannt sie sind.',
        ),
        const SizedBox(height: StageSpace.s),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: StageSpace.s,
          runSpacing: StageSpace.s,
          children: [
            if (loose.length > 1)
              OutlinedButton(
                onPressed: () => _scenesFrom(loose),
                child: const Text(
                  'Aus den Schritten Szenen machen',
                  textAlign: TextAlign.center,
                ),
              ),
            TextButton(
              onPressed: () => _desk.show(StoryArea.scenes),
              child: const Text('Szenen anlegen'),
            ),
          ],
        ),
      ],
    );
  }
}

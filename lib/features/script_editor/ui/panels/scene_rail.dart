import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/format.dart';
import '../../../scripts/domain/scene_sharing.dart' show SceneReaders;
import '../../domain/free/free_text.dart' show firstWords, isOnPage;
import '../../domain/planning/script_timeline.dart' show aboutTime, playingTime;
import '../../domain/script_source.dart';
import '../../domain/script_statistics.dart' show spokenWords;
import '../../domain/story/scene_order.dart';
import '../actions/line_actions.dart';
import '../watch.dart';
import '../workspace/workbench.dart';
import 'panel_parts.dart';

/// All scenes one below the other: where one is, how long they are, who is in
/// them. Dragging changes their order.
class SceneRail extends StatefulWidget {
  const SceneRail({
    super.key,
    required this.bench,
    required this.reading,
    this.onOpened,
    this.head = true,
  });
  final Workbench bench;

  /// The scene in view.
  final ValueNotifier<String?> reading;

  /// After a scene was opened, for a sheet to close.
  final VoidCallback? onOpened;
  final bool head;

  @override
  State<SceneRail> createState() => _SceneRailState();
}

class _SceneRailState extends State<SceneRail> {
  final _scroll = ScrollController();
  final _shown = <String, GlobalKey>{};
  bool _shelfOpen = false;

  Workbench get _bench => widget.bench;
  late final _changes = Listenable.merge([
    _bench.desk.order,
    _bench.desk.headings,
    _bench.insight,
  ]);

  @override
  void initState() {
    super.initState();
    widget.reading.addListener(_follow);
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow());
  }

  @override
  void dispose() {
    widget.reading.removeListener(_follow);
    _scroll.dispose();
    super.dispose();
  }

  /// Keeps the scene one reads in sight.
  void _follow() {
    if (!mounted || !_scroll.hasClients) return;
    final id = widget.reading.value;
    final scenes = _played;
    final index = scenes.indexWhere((s) => s.id == id);
    if (index < 0) return;
    final item = _shown[id]?.currentContext;
    if (item != null) {
      Scrollable.ensureVisible(
        item,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
      Scrollable.ensureVisible(
        item,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    } else {
      final position = _scroll.position;
      _scroll.jumpTo(
        (position.maxScrollExtent * index / scenes.length).clamp(
          0,
          position.maxScrollExtent,
        ),
      );
    }
  }

  List<SourceScene> get _played => [
    for (final scene in _bench.desk.scenes)
      if (!scene.parked) scene,
  ];

  void _open(String id) {
    widget.onOpened?.call();
    _bench.openScene(id);
  }

  void _move(int from, int to) {
    final scenes = _played;
    final moved = scenes.removeAt(from);
    _bench.editor.orderScene(
      moved.id,
      after: to == 0 ? null : scenes[to - 1].id,
    );
  }

  @override
  Widget build(BuildContext context) => Watch(
    on: _changes,
    what: () => [
      aboutTime(_bench.insight.statistics.duration),
      ..._bench.desk.scenes,
    ],
    builder: (context) {
      final scenes = _played, shelf = _bench.desk.shelf;
      final total = _bench.insight.statistics.duration;
      _shown.removeWhere((id, _) => _bench.desk.scene(id) == null);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.head)
            PanelHead(
              'Szenen',
              note: scenes.isEmpty
                  ? null
                  : '${scenes.length == 1 ? '1 Szene' : '${scenes.length} Szenen'}'
                        ', ${aboutTime(total)}',
              actions: [
                IconButton(
                  tooltip: 'Neue Szene am Ende',
                  onPressed: () {
                    widget.onOpened?.call();
                    _bench.desk.addScene();
                  },
                  icon: const Icon(Icons.add_rounded),
                ),
              ],
            ),
          Expanded(
            child: CustomScrollView(
              controller: _scroll,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: StageSpace.s,
                    vertical: StageSpace.xs,
                  ),
                  sliver: SliverReorderableList(
                    itemCount: scenes.length,
                    onReorderItem: _move,
                    proxyDecorator: (child, _, _) => Material(
                      elevation: 4,
                      borderRadius: StageRadius.controlAll,
                      child: child,
                    ),
                    itemBuilder: (context, i) {
                      final scene = scenes[i];
                      final item = _SceneItem(
                        key: _shown[scene.id] ??= GlobalKey(),
                        bench: _bench,
                        scene: scene,
                        reading: widget.reading,
                        onTap: () => _open(scene.id),
                      );
                      return _bench.desk.touchKeyboard
                          ? ReorderableDelayedDragStartListener(
                              key: ValueKey(scene.id),
                              index: i,
                              child: item,
                            )
                          : ReorderableDragStartListener(
                              key: ValueKey(scene.id),
                              index: i,
                              child: item,
                            );
                    },
                  ),
                ),
                if (scenes.isEmpty)
                  const SliverToBoxAdapter(
                    child: PanelNote('Noch keine Szene.'),
                  ),
                if (shelf.isNotEmpty) ..._shelf(context, shelf),
                const SliverToBoxAdapter(child: SizedBox(height: 24)),
              ],
            ),
          ),
        ],
      );
    },
  );

  List<Widget> _shelf(BuildContext context, List<SourceScene> shelf) {
    final quiet = Theme.of(context).colorScheme.onSurfaceVariant;
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            StageSpace.s,
            StageSpace.s,
            StageSpace.s,
            0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Divider(),
              Semantics(
                container: true,
                button: true,
                expanded: _shelfOpen,
                child: InkWell(
                  borderRadius: StageRadius.controlAll,
                  onTap: () => setState(() => _shelfOpen = !_shelfOpen),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: StageSpace.s,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.inventory_2_outlined,
                            size: 18,
                            color: quiet,
                          ),
                          const SizedBox(width: StageSpace.s),
                          Expanded(
                            child: Text(
                              'Ablage (${shelf.length})',
                              style: StageText.button.copyWith(color: quiet),
                            ),
                          ),
                          Icon(
                            _shelfOpen ? Icons.expand_less : Icons.expand_more,
                            color: quiet,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (_shelfOpen)
                for (final scene in shelf)
                  _SceneItem(
                    bench: _bench,
                    scene: scene,
                    reading: widget.reading,
                    onTap: () => _open(scene.id),
                  ),
            ],
          ),
        ),
      ),
    ];
  }
}

class _SceneItem extends StatefulWidget {
  const _SceneItem({
    super.key,
    required this.bench,
    required this.scene,
    required this.reading,
    required this.onTap,
  });
  final Workbench bench;
  final SourceScene scene;

  /// The scene one is in.
  final ValueListenable<String?> reading;
  final VoidCallback onTap;

  @override
  State<_SceneItem> createState() => _SceneItemState();
}

class _SceneItemState extends State<_SceneItem> {
  Workbench get bench => widget.bench;
  SourceScene get scene => widget.scene;
  late final _changes = Listenable.merge([
    bench.desk.headings,
    bench.insight,
    bench.pages,
    widget.reading,
  ]);

  bool get _here => scene.id == widget.reading.value;
  SceneReaders get _readers =>
      bench.desk.sharing?.readersOf(scene.id) ?? SceneReaders.author;
  bool get _changed => bench.desk.sharing?.isChanged(scene.id) ?? false;
  int get _remarks => bench.desk.remarksOn(scene.id);

  /// The free text; [scene] may have an older one.
  String get _draft => bench.desk.editor.draft(scene.id).value;

  /// How it is called, else how it begins; put in order, it still does.
  String get _title {
    if (scene.title.isNotEmpty) return scene.title;
    final desk = bench.desk, draft = _draft;
    if (!desk.freely || desk.hasFreeText(scene.id)) return firstWords(draft);
    final lines = desk
        .linesBeneath(scene.id)
        .map(desk.block)
        .nonNulls
        .where(isOnPage);
    return firstWords(lines.firstOrNull?.text ?? '');
  }

  /// How long it plays and who is in it.
  String get _facts {
    final counted = bench.insight.scene(scene.id);
    final names = [
      for (final id in counted?.linesByRole.keys ?? const <String>[])
        ?bench.desk.role(id)?.name,
    ];
    return [
      if (scene.parked && scene.isFree)
        Fmt.count(spokenWords(_draft), 'Wort', 'Wörter')
      else if (scene.parked)
        Fmt.count(bench.desk.linesBeneath(scene.id).length, 'Zeile', 'Zeilen')
      else if (counted == null || counted.lines == 0)
        'Noch kein Text'
      else ...[
        ?bench.pages.lengthOf(scene.id),
        playingTime(counted.duration),
      ],
      if (_changed) 'seit Freigabe geändert',
      if (names.isNotEmpty) names.join(', '),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) => Watch(
    on: _changes,
    what: () => [
      _here,
      _title,
      _facts,
      bench.desk.notesOn(scene.id),
      _readers,
      _remarks,
    ],
    builder: _item,
  );

  Widget _item(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final here = _here, title = _title, facts = _facts;
    final notes = bench.desk.notesOn(scene.id);
    final ground = here ? StageTheme.selectedTint(theme.brightness) : null;
    return MergeSemantics(
      child: Semantics(
        selected: here,
        child: Material(
          color: ground ?? Colors.transparent,
          borderRadius: StageRadius.controlAll,
          child: InkWell(
            borderRadius: StageRadius.controlAll,
            onTap: widget.onTap,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(8, 6, 0, 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 26),
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2, right: 6),
                      child: Text(
                        scene.number,
                        textAlign: TextAlign.end,
                        style: StageText.button.copyWith(
                          fontSize: 14,
                          color: here
                              ? StageTheme.accentText(
                                  StageTheme.orange,
                                  theme.brightness,
                                )
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 1),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title.isEmpty ? 'Ohne Titel' : title,
                            maxLines: StageText.isLarge(context) ? 4 : 2,
                            overflow: TextOverflow.ellipsis,
                            style: StageText.button.copyWith(
                              fontWeight: here
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: title.isEmpty
                                  ? scheme.onSurfaceVariant
                                  : scheme.onSurface,
                            ),
                          ),
                          Text(
                            facts,
                            maxLines: StageText.isLarge(context) ? 6 : 2,
                            overflow: TextOverflow.ellipsis,
                            style: StageText.note.copyWith(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_readers != SceneReaders.author)
                    Padding(
                      padding: const EdgeInsets.only(top: 3, left: 4),
                      child: Icon(
                        Icons.group_outlined,
                        key: ValueKey('scene-shared-${scene.id}'),
                        size: 16,
                        semanticLabel: 'Freigegeben: ${_readers.label}',
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  if (_remarks > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 3, left: 4),
                      child: Icon(
                        Icons.rate_review_outlined,
                        size: 16,
                        semanticLabel: 'Mit Anmerkung',
                        color: StageTheme.amberTone.of(theme.brightness),
                      ),
                    ),
                  if (notes > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 3, left: 4),
                      child: Icon(
                        Icons.sticky_note_2_outlined,
                        size: 16,
                        semanticLabel: 'Mit Randnotiz',
                        color: StageTheme.amberTone.of(theme.brightness),
                      ),
                    ),
                  SizedBox(
                    width: 40,
                    height: 40,
                    child: MoreButton(
                      title: bench.desk.sceneName(scene),
                      touch: bench.desk.touchKeyboard,
                      tooltip: 'Mehr zu ${bench.desk.sceneName(scene)}',
                      actions: () =>
                          sceneActions(context, bench.desk, scene.id),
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

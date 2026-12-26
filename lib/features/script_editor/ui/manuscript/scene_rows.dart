import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/widgets/whole_words.dart';
import '../desk/writing_desk.dart';
import '../free/free_scene_head.dart';
import '../line_look.dart';
import '../watch.dart';
import 'row_marks.dart';
import 'row_pointer.dart';
import 'writing_field.dart';

/// All that the heading of a scene shows.
typedef _Head = ({
  bool writing,
  String number,
  String title,
  String setting,
  int notes,
  int remarks,

  /// Who else writes on the page below.
  String presence,

  /// Written freely.
  bool free,

  /// How it is written can be chosen.
  bool choice,

  /// There is something to put in order.
  bool written,
});

/// The heading of a scene; its title is written like any other line.
class SceneRow extends StatefulWidget {
  const SceneRow({
    super.key,
    required this.desk,
    required this.pointer,
    required this.id,
  });
  final WritingDesk desk;
  final RowPointer pointer;
  final String id;

  @override
  State<SceneRow> createState() => _SceneRowState();
}

class _SceneRowState extends State<SceneRow>
    with AutomaticKeepAliveClientMixin {
  final _text = GlobalKey();
  WritingDesk get _desk => widget.desk;
  late final _page = Listenable.merge([
    _desk,
    _desk.headings,
    _desk.editor,
    _desk.editor.draft(widget.id),
  ]);
  late _Head _state = _look();

  @override
  bool get wantKeepAlive => _state.writing;

  @override
  void initState() {
    super.initState();
    _page.addListener(_changed);
  }

  @override
  void dispose() {
    _page.removeListener(_changed);
    super.dispose();
  }

  _Head _look() {
    final scene = _desk.scene(widget.id);
    final writing =
        !_desk.adrift && _desk.place == WritingPlace(widget.id, LinePart.title);
    return (
      writing: writing,
      number: scene == null
          ? ''
          : scene.parked
          ? 'In der Ablage'
          : scene.number.isEmpty
          ? 'Szene'
          : _desk.sceneName(scene),
      // The field shows what is typed by itself.
      title: writing ? '' : scene?.title ?? '',
      setting: scene?.setting ?? '',
      notes: _desk.notesOn(widget.id),
      remarks: _desk.remarksOn(widget.id),
      presence: _desk.editor.others
          .where((other) => other.blockId == widget.id)
          .map((other) => other.name)
          .join(', '),
      free: _desk.isSheet(widget.id),
      choice: _desk.freely && !_desk.quiet,
      written: _desk.hasFreeText(widget.id),
    );
  }

  void _changed() {
    final now = _look();
    if (now == _state) return;
    setState(() => _state = now);
    updateKeepAlive();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final look = ManuscriptStyle.of(context), metrics = look.metrics;
    final (
      :writing,
      :number,
      :title,
      :setting,
      :notes,
      :remarks,
      :presence,
      :free,
      :choice,
      :written,
    ) = _state;
    final quiet = look.scheme.onSurfaceVariant;
    // A page written freely needs no title: without one the text follows.
    final untitled = free && !writing && title.trim().isEmpty;
    final Widget heading = writing
        ? KeyedSubtree(
            key: _text,
            child: WritingSpot(
              desk: _desk,
              part: LinePart.title,
              hint: 'Titel der Szene',
            ),
          )
        : MouseRegion(
            cursor: SystemMouseCursors.text,
            child: RestingText(
              title.isEmpty ? 'Ohne Titel' : title,
              key: _text,
              style: title.isEmpty
                  ? look.title.copyWith(color: quiet)
                  : look.title,
            ),
          );
    final place = FreeHeadPlace.of(
      look,
      number,
      untitled: untitled,
      choice: choice,
      written: written,
    );
    final row = RowPointerRegion(
      pointer: widget.pointer,
      row: PageRow(RowKind.scene, widget.id),
      textKey: _text,
      child: Stack(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              metrics.margin,
              place.below,
              metrics.margin,
              untitled && setting.isEmpty ? 0 : 12,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ExcludeSemantics(
                  excluding: !writing,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!untitled) heading,
                      if (setting.isNotEmpty) ...[
                        const SizedBox(height: StageSpace.xs),
                        Text(
                          setting,
                          style: StageText.note.copyWith(color: quiet),
                        ),
                      ],
                    ],
                  ),
                ),
                if (free && _desk.structureStatus != null)
                  Listener(
                    onPointerDown: widget.pointer.claim,
                    child: _desk.structureStatus!(context, widget.id),
                  ),
              ],
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: FreeSceneHead(
              desk: _desk,
              pointer: widget.pointer,
              id: widget.id,
              number: number,
              alone: writing,
              untitled: untitled,
              choice: choice,
              written: written,
              place: place,
              marks: notes > 0 || remarks > 0 || presence.isNotEmpty
                  ? RowMarks(
                      desk: _desk,
                      notes: notes,
                      remarks: remarks,
                      presence: presence,
                      wide: true,
                    )
                  : null,
            ),
          ),
        ],
      ),
    );
    if (writing) return row;
    return Semantics(
      container: true,
      header: true,
      explicitChildNodes: true,
      label: [
        number,
        if (title.isNotEmpty) title else if (!free) 'ohne Titel',
        if (setting.isNotEmpty) setting,
        ...marksSpoken(notes: 0, remarks: remarks),
        if (presence.isNotEmpty) '$presence schreibt hier',
      ].join(', '),
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Titel ändern'): () =>
            _desk.write(WritingPlace(widget.id, LinePart.title)),
      },
      child: row,
    );
  }
}

/// Stands where a scene has no line yet.
class VacantRow extends StatelessWidget {
  const VacantRow({super.key, required this.desk, required this.id});
  final WritingDesk desk;
  final String id;

  @override
  Widget build(BuildContext context) {
    final look = ManuscriptStyle.of(context), metrics = look.metrics;
    return Semantics(
      button: true,
      child: InkWell(
        canRequestFocus: false,
        onTap: () => desk.addLine(id),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            metrics.textStart,
            10,
            metrics.margin,
            10,
          ),
          child: Text(
            'Noch leer. Hier losschreiben.',
            textScaler: look.scaler,
            style: look.spoken.copyWith(color: look.scheme.onSurfaceVariant),
          ),
        ),
      ),
    );
  }
}

/// The name of the play and how much of it there is.
class CoverRow extends StatelessWidget {
  const CoverRow({
    super.key,
    required this.title,
    required this.summary,
    required this.listenable,
  });
  final String title;

  /// Built anew with [listenable], after pauses in typing.
  final String Function() summary;
  final Listenable listenable;

  @override
  Widget build(BuildContext context) {
    final look = ManuscriptStyle.of(context), metrics = look.metrics;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        metrics.margin,
        metrics.stacked ? StageSpace.l : 40,
        metrics.margin,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: WholeText(
              title,
              style: StageText.page.copyWith(color: look.scheme.onSurface),
            ),
          ),
          const SizedBox(height: StageSpace.xs),
          ListenableBuilder(
            listenable: listenable,
            builder: (context, _) => Text(
              summary(),
              style: StageText.note.copyWith(
                color: look.scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Below the last scene: room to go on, and the ways to do so.
class TailRow extends StatelessWidget {
  const TailRow({super.key, required this.desk});
  final WritingDesk desk;

  void _goOn() {
    final scene = desk.scenes.where((s) => !s.parked).lastOrNull;
    if (scene == null) return desk.addScene();
    if (desk.isSheet(scene.id)) {
      return desk.write(WritingPlace(scene.id, LinePart.sheet));
    }
    final last = desk.linesOf(scene.id).lastOrNull;
    if (last != null && (desk.block(last)?.text.isEmpty ?? false)) {
      desk.write(WritingPlace(last));
    } else {
      desk.addLine(scene.id);
    }
  }

  /// What one goes on with is written freely.
  bool get _free => switch (desk.scenes.where((s) => !s.parked).lastOrNull) {
    null => false,
    final scene => desk.isSheet(scene.id),
  };

  @override
  Widget build(BuildContext context) => Watch(
    on: Listenable.merge([desk.order, desk.headings]),
    what: () => [_free],
    builder: _build,
  );

  Widget _build(BuildContext context) {
    final look = ManuscriptStyle.of(context), metrics = look.metrics;
    final free = _free;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: _goOn,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          (free ? metrics.margin : metrics.textStart) - StageSpace.m,
          StageSpace.l,
          metrics.margin,
          desk.shelf.isEmpty ? 160 : StageSpace.xxl,
        ),
        child: Wrap(
          spacing: StageSpace.s,
          children: [
            // On a page written freely there are none to add.
            if (!free)
              TextButton.icon(
                style: _quiet(look),
                onPressed: _goOn,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Zeile'),
              ),
            TextButton.icon(
              style: _quiet(look),
              onPressed: desk.addScene,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Szene'),
            ),
          ],
        ),
      ),
    );
  }

  static ButtonStyle _quiet(ManuscriptLook look) => TextButton.styleFrom(
    minimumSize: const Size(44, 44),
    padding: const EdgeInsets.symmetric(horizontal: StageSpace.m),
    foregroundColor: look.scheme.onSurfaceVariant,
  );
}

/// Opens and closes the scenes put aside.
class ShelfRow extends StatelessWidget {
  const ShelfRow({super.key, required this.desk});
  final WritingDesk desk;

  @override
  Widget build(BuildContext context) {
    final look = ManuscriptStyle.of(context), metrics = look.metrics;
    return ListenableBuilder(
      listenable: Listenable.merge([desk.order, desk.headings]),
      builder: (context, _) {
        final count = desk.shelf.length, open = desk.shelfOpen;
        return Padding(
          padding: EdgeInsets.fromLTRB(
            metrics.margin - StageSpace.m,
            0,
            metrics.margin - StageSpace.m,
            open ? 0 : 120,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Divider(),
              Semantics(
                container: true,
                button: true,
                expanded: open,
                child: InkWell(
                  canRequestFocus: false,
                  borderRadius: StageRadius.controlAll,
                  onTap: () => desk.shelfOpen = !open,
                  child: Padding(
                    padding: const EdgeInsets.all(StageSpace.m),
                    child: Row(
                      children: [
                        Icon(
                          Icons.inventory_2_outlined,
                          size: 20,
                          color: look.scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: StageSpace.m),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Ablage',
                                style: StageText.section.copyWith(
                                  color: look.scheme.onSurface,
                                ),
                              ),
                              Text(
                                '${count == 1 ? '1 Szene' : '$count Szenen'}. '
                                'Zählt nicht mit und wird nicht '
                                'veröffentlicht.',
                                style: StageText.note.copyWith(
                                  color: look.scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          open ? Icons.expand_less : Icons.expand_more,
                          color: look.scheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

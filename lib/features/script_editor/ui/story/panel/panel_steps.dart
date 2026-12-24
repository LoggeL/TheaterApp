import 'dart:async';

import 'package:flutter/material.dart';

import '../../../domain/script_editor.dart';
import '../capture/strand_choice.dart';
import '../kit/kit.dart';
import 'scene_story.dart';

/// Space beside the text of the panel, and from its edge to what stands
/// behind a dot, a tick or a sign.
const panelSide = StageSpace.l, panelIndent = 48.0;

/// What is to be told in the scene, strand by strand: ticked off, written on
/// right here, and added.
class StepsHere extends StatefulWidget {
  const StepsHere({
    super.key,
    required this.editor,
    required this.view,
    required this.onOpen,
  });
  final ScriptEditor editor;
  final SceneStory view;

  /// Gets the link of a strand or step.
  final ValueChanged<String> onOpen;

  @override
  State<StepsHere> createState() => _StepsHereState();
}

class _StepsHereState extends State<StepsHere> {
  /// The strand a new step is begun in; null while none is.
  StrandPick? _adding;
  bool _others = false;

  ScriptEditor get _editor => widget.editor;
  SceneStory get _view => widget.view;

  void _begin([String? strand]) => setState(
    () => _adding = strand == null
        ? StrandPick.likely(_editor.story, _view.scene.id)
        : StrandPick(strand),
  );

  void _delete(StoryCard step) {
    _editor.deleteCard(step.id);
    showUndo(ScaffoldMessenger.of(context), _editor, 'Schritt gelöscht');
  }

  void _takeOut(StoryCard step) {
    _editor.placeBeat(step.id, scene: '');
    showUndo(
      ScaffoldMessenger.of(context),
      _editor,
      'Schritt aus der Szene genommen',
    );
  }

  @override
  Widget build(BuildContext context) {
    final strands = _view.strands, others = _view.others;
    final open = [
      for (final strand in strands)
        for (final step in strand.steps)
          if (!step.done) step,
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (strands.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: panelSide),
            child: SectionHead(
              'Zu erzählen',
              count: open.isEmpty ? null : open.length,
            ),
          ),
        for (final here in strands)
          Column(
            key: ValueKey(here.strand?.id ?? ''),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Without strands there is nothing to tell apart.
              if (here.strand != null || strands.length > 1)
                _StrandRow(here: here, onOpen: widget.onOpen),
              for (final step in here.steps)
                Kept(
                  key: ValueKey(step.id),
                  value: step,
                  builder: (_) => _StepRow(
                    step: step,
                    editor: _editor,
                    onOpen: widget.onOpen,
                    onEnter: () => _begin(step.strand),
                    onTakeOut: _takeOut,
                    onDelete: _delete,
                  ),
                ),
              const SizedBox(height: StageSpace.xs),
            ],
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: panelSide),
          child: _adding == null
              ? Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: AddChip(
                    'Schritt',
                    said: 'Schritt hinzufügen',
                    tooltip: 'Was ist hier zu erzählen?',
                    onTap: _begin,
                  ),
                )
              : NewStep(
                  editor: _editor,
                  sceneId: _view.scene.id,
                  strand: _adding!,
                  onClose: () => setState(() => _adding = null),
                ),
        ),
        if (others.isNotEmpty) ...[
          _OthersRow(
            count: others.length,
            open: _others,
            onTap: () => setState(() => _others = !_others),
          ),
          if (_others)
            for (final here in others)
              _StrandRow(
                key: ValueKey(here.strand!.id),
                here: here,
                onOpen: widget.onOpen,
              ),
        ],
      ],
    );
  }
}

/// The name of a strand, and where it comes from and goes to.
class _StrandRow extends StatelessWidget {
  const _StrandRow({super.key, required this.here, required this.onOpen});
  final StrandHere here;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final strand = here.strand;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(panelSide, 12, panelSide, 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: panelIndent - panelSide,
              child: Align(
                alignment: AlignmentDirectional.topStart,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(5, 3, 0, 0),
                  child: strand == null ? null : StoryDot(strand.color),
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strand == null
                        ? 'Ohne Strang'
                        : StoryBook.cardLabel(strand),
                    style: StageText.chip.copyWith(color: scheme.onSurface),
                  ),
                  if (here.course.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        here.course,
                        style: StageText.note.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (strand == null) return row;
    return Semantics(
      container: true,
      button: true,
      hint: 'Strang zeigen',
      child: InkWell(onTap: () => onOpen(cardRef(strand.id)), child: row),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.step,
    required this.editor,
    required this.onOpen,
    required this.onEnter,
    required this.onTakeOut,
    required this.onDelete,
  });
  final StoryCard step;
  final ScriptEditor editor;
  final ValueChanged<String> onOpen;
  final VoidCallback onEnter;
  final ValueChanged<StoryCard> onTakeOut, onDelete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final large = StageText.isLarge(context);
    final label = StoryBook.cardLabel(step), done = step.done;
    final word = beatSteps[step['step']], text = step.text.trim();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: panelSide - 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Tooltip(
            message: done ? 'Erzählt' : 'Als erzählt abhaken',
            excludeFromSemantics: true,
            child: DoneBox(
              done: done,
              label: 'Erzählt: $label',
              onChanged: (done) => editor.updateCard(step.id, {'done': done}),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  StoryField(
                    'title',
                    kind: CardKind.beat,
                    label: 'Schritt',
                    caption: false,
                    hint: 'Was passiert?',
                    value: step.title,
                    style: StoryField.textStyle.copyWith(
                      fontWeight: FontWeight.w500,
                      color: done ? scheme.onSurfaceVariant : null,
                    ),
                    onChanged: (text) =>
                        editor.updateCard(step.id, {'title': text}),
                    onEnter: onEnter,
                  ),
                  if (word != null || text.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: StageSpace.s),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            if (word != null)
                              TextSpan(
                                text: text.isEmpty ? word : '$word. ',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            TextSpan(text: text),
                          ],
                        ),
                        maxLines: large ? null : 4,
                        overflow: large ? null : TextOverflow.ellipsis,
                        style: StageText.note.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          MoreMenu(
            tooltip: 'Mehr zu „$label“',
            items: () => [
              DeskAction(
                Icons.timeline_rounded,
                'Bei den Strängen zeigen',
                () => onOpen(cardRef(step.id)),
              ),
              DeskAction(
                Icons.output_rounded,
                'Aus der Szene nehmen',
                () => onTakeOut(step),
              ),
              DeskAction(
                Icons.delete_outline_rounded,
                'Löschen',
                () => onDelete(step),
                destructive: true,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Opens the strands that have nothing to tell in this scene.
class _OthersRow extends StatelessWidget {
  const _OthersRow({
    required this.count,
    required this.open,
    required this.onTap,
  });
  final int count;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Semantics(
      container: true,
      button: true,
      expanded: open,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: panelSide),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    count == 1
                        ? 'Ein Strang ruht hier'
                        : '$count Stränge ruhen hier',
                    style: StageText.note.copyWith(color: color),
                  ),
                ),
                Icon(
                  open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                  size: 20,
                  color: color,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Writes a new step into the scene. Enter adds it and goes on with the next;
/// what is written when one turns to something else is added as well.
class NewStep extends StatefulWidget {
  const NewStep({
    super.key,
    required this.editor,
    required this.sceneId,
    required this.strand,
    required this.onClose,
  });
  final ScriptEditor editor;
  final String sceneId;
  final StrandPick strand;
  final VoidCallback onClose;

  @override
  State<NewStep> createState() => _NewStepState();
}

class _NewStepState extends State<NewStep> {
  final _field = FocusNode(debugLabel: 'new step');
  late StrandPick _strand = widget.strand;
  String _title = '';
  ModalRoute<Object?>? _route;

  @override
  void initState() {
    super.initState();
    _field.requestFocus();
  }

  @override
  void didUpdateWidget(NewStep oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Enter in another step: on in its strand.
    if (oldWidget.strand != widget.strand) {
      _strand = widget.strand;
      _field.requestFocus();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    // The whole panel was closed. Nothing can change while it goes.
    if (_title.trim().isNotEmpty) {
      final add = _adding();
      scheduleMicrotask(add);
    }
    _field.dispose();
    super.dispose();
  }

  VoidCallback _adding() {
    final editor = widget.editor, scene = widget.sceneId;
    final title = _title.trim(), strand = _strand;
    return () => editor.together(
      () => editor.addBeat(
        strand: strand.take(editor),
        scene: scene,
        title: title,
      ),
    );
  }

  /// Returns whether there was anything to add.
  bool _add() {
    if (_title.trim().isEmpty) return false;
    final before = {for (final s in widget.editor.story.strands) s.id};
    _adding()();
    announce(context, 'Schritt hinzugefügt');
    setState(() {
      _title = '';
      if (_strand.name == null) return;
      // The next one goes into the same new strand.
      final added = widget.editor.story.strands
          .where((strand) => !before.contains(strand.id))
          .firstOrNull;
      _strand = StrandPick(added?.id ?? '');
    });
    return true;
  }

  void _enter() {
    if (_add()) {
      _field.requestFocus();
    } else {
      widget.onClose();
    }
  }

  void _left(bool focused) {
    // A dialog or menu above is part of it.
    if (focused ||
        !mounted ||
        (_route?.isActive ?? true) && !(_route?.isCurrent ?? true)) {
      return;
    }
    _add();
    widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: _left,
      child: TextFieldTapRegion(
        child: Padding(
          padding: const EdgeInsets.only(top: StageSpace.xs),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StoryField(
                'title',
                kind: CardKind.beat,
                label: 'Neuer Schritt',
                caption: false,
                hint: 'Was ist hier zu erzählen?',
                value: _title,
                focusNode: _field,
                onChanged: (text) => _title = text,
                onEnter: _enter,
              ),
              StrandChoice(
                book: widget.editor.story,
                value: _strand,
                onChanged: (strand) => setState(() => _strand = strand),
                onEnter: _enter,
              ),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                  onPressed: () {
                    _add();
                    widget.onClose();
                  },
                  child: const Text('Fertig'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../../domain/planning/script_timeline.dart' show aboutTime;
import '../kit/kit.dart';
import 'structure_plan.dart';

/// What the chosen scene does for the play: its tension, what it is after,
/// where it turns, and the steps told in it.
class ScenePanel extends StatefulWidget {
  const ScenePanel({
    super.key,
    required this.desk,
    required this.plan,
    required this.scene,
    this.strand,
    required this.onLevel,
    required this.onAct,
  });
  final StoryDesk desk;
  final StructurePlan plan;
  final ArcScene scene;

  /// The strand a new step belongs to.
  final String? strand;
  final void Function(ArcScene scene, int? level) onLevel;

  /// Lets a new act begin here.
  final void Function(ArcScene scene) onAct;

  @override
  State<ScenePanel> createState() => _ScenePanelState();
}

class _ScenePanelState extends State<ScenePanel> {
  /// Of the step just added; it is there to be written in.
  final _freshFocus = FocusNode(debugLabel: 'new step');
  String? _fresh;

  ArcScene get _scene => widget.scene;

  @override
  void dispose() {
    _freshFocus.dispose();
    super.dispose();
  }

  Future<void> _addStep() async {
    final editor = widget.desk.editor, book = widget.plan.book;
    var chosen = '';
    if (book.looseBeats.isNotEmpty) {
      final here = {for (final beat in _scene.beats) beat.id};
      final ref = await pickRef(
        context,
        book,
        kinds: {RefKind.beat},
        title: 'Welcher Schritt geschieht hier?',
        none: 'Neuer Schritt',
        // Only those that wait for a scene.
        without: {
          for (final beat in book.beats)
            if (here.contains(beat.id) || !book.looseBeats.contains(beat))
              cardRef(beat.id),
        },
      );
      if (ref == null || !mounted) return;
      chosen = ref;
    }
    if (chosen.isNotEmpty) {
      final beat = editor.story.place(chosen)?.card;
      if (beat != null) editor.placeBeat(beat.id, scene: _scene.id);
      return;
    }
    final id = editor.addBeat(strand: widget.strand ?? '', scene: _scene.id);
    setState(() => _fresh = id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _freshFocus.requestFocus();
    });
  }

  void _open() => goFrom(context, () => widget.desk.openScene(_scene.id));

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final editor = widget.desk.editor, plan = widget.plan, scene = _scene;
    final sheet = plan.book.sheetOf(scene.id), act = plan.actAt(scene.index);
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final expected = scene.expected, summary = scene.scene.summary.trim();
    final begins = act?.card != null && act!.from == scene.index;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StoryPageHead(
          eyebrow: [
            if (plan.acts.isNotEmpty) ?act?.name,
            if (scene.duration > Duration.zero) aboutTime(scene.duration),
          ].join(' · ').ifBlank('Szene'),
          title: scene.name,
          below: Wrap(
            spacing: StageSpace.s,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ChoiceMenu(
                field: 'level',
                value: scene.choice,
                onChanged: (value) =>
                    widget.onLevel(scene, int.tryParse(value)),
              ),
              TextButton(onPressed: _open, child: const Text('Zum Text')),
            ],
          ),
        ),
        if (expected != null)
          Padding(
            padding: const EdgeInsets.only(bottom: StageSpace.m),
            child: Text(
              'Die Vorlage „${plan.structure!.name}“ sähe hier '
              '„${choicesOf('level')['${expected.round()}']}“ vor.',
              style: quiet,
            ),
          ),
        if (summary.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: StageSpace.l),
            child: Text(
              summary,
              style: StoryField.textStyle.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        QuietFields(
          key: ValueKey(scene.id),
          kind: CardKind.scene,
          always: const {'goal', 'turn'},
          hints: sceneQuestions,
          valueOf: (field) => sheet?[field] ?? '',
          onChanged: (field, text) =>
              editor.writeSceneSheet(scene.id, {field: text}),
        ),
        StorySection(
          'Schritte',
          count: scene.beats.isEmpty ? null : scene.beats.length,
          children: [
            for (final beat in scene.beats) _step(context, beat),
            Align(
              alignment: Alignment.centerLeft,
              child: AddChip(
                'Schritt',
                said: 'Schritt hinzufügen',
                tooltip: 'Was hier für die Geschichte geschieht',
                onTap: _addStep,
              ),
            ),
          ],
        ),
        if (!begins)
          Padding(
            padding: const EdgeInsets.only(top: StageSpace.l),
            child: Align(
              alignment: Alignment.centerLeft,
              child: AddChip(
                'Akt ab hier',
                said: 'Neuen Akt mit dieser Szene beginnen',
                onTap: () => widget.onAct(scene),
              ),
            ),
          ),
      ],
    );
  }

  Widget _step(BuildContext context, StoryCard beat) {
    final editor = widget.desk.editor;
    final strand = widget.plan.book.card(beat.strand);
    final name = StoryBook.cardLabel(beat);
    return Row(
      key: ValueKey(beat.id),
      children: [
        Tooltip(
          message: [
            ?beatSteps[beat['step']],
            if (strand != null) StoryBook.cardLabel(strand),
          ].join(' · '),
          excludeFromSemantics: true,
          child: SizedBox(
            width: StageSpace.xl,
            child: Align(
              alignment: Alignment.centerLeft,
              child: StepMark(beat, color: strand?.color ?? ''),
            ),
          ),
        ),
        Expanded(
          child: StoryField(
            'title',
            caption: false,
            value: beat.title,
            label: 'Schritt',
            about: strand == null ? null : StoryBook.cardLabel(strand),
            hint: 'Was passiert?',
            focusNode: beat.id == _fresh ? _freshFocus : null,
            onChanged: (text) => editor.updateCard(beat.id, {'title': text}),
          ),
        ),
        MoreMenu(
          tooltip: 'Mehr zu $name',
          items: () => [
            DeskAction(
              Icons.timeline_rounded,
              'Bei den Strängen zeigen',
              () => openRef(context, widget.desk, cardRef(beat.id)),
            ),
            DeskAction(Icons.output_rounded, 'Aus der Szene nehmen', () {
              editor.placeBeat(beat.id, scene: '');
              showUndo(
                ScaffoldMessenger.of(context),
                editor,
                '„$name“ hat keine Szene mehr',
              );
            }),
            DeskAction(Icons.delete_outline_rounded, 'Löschen', () {
              editor.deleteCard(beat.id);
              showUndo(
                ScaffoldMessenger.of(context),
                editor,
                'Schritt gelöscht',
              );
            }, destructive: true),
          ],
        ),
      ],
    );
  }
}

/// A step of a strand in its colour; what turns the play has corners. Says
/// nothing to a screen reader.
class StepMark extends StatelessWidget {
  const StepMark(this.beat, {super.key, required this.color});
  final StoryCard beat;

  /// The `color` of the strand.
  final String color;

  @override
  Widget build(BuildContext context) =>
      beat['step'] == 'turn' || beat['step'] == 'climax'
      ? Transform.rotate(
          angle: .785398,
          child: SizedBox.square(
            dimension: 9,
            child: ColoredBox(
              color: StoryColor.of(color).mark(Theme.of(context).brightness),
            ),
          ),
        )
      : StoryDot(color, size: 9);
}

extension on String {
  String ifBlank(String other) => isEmpty ? other : this;
}

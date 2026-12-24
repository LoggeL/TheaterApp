import 'package:flutter/material.dart';

import '../kit/kit.dart';
import 'grid_marks.dart';
import 'step_sheet.dart';
import 'strand_actions.dart';
import 'strand_map.dart';

/// All there is to say about one strand, and its steps in the order they are
/// played.
class StrandSheet extends StatelessWidget {
  const StrandSheet({
    super.key,
    required this.desk,
    required this.map,
    required this.strand,
  });
  final StoryDesk desk;
  final StrandMap map;
  final StoryCard strand;

  @override
  Widget build(BuildContext context) {
    final editor = desk.editor, book = map.book, id = strand.id;
    final actions = StrandActions(context, desk);
    void write(String field, Object value) =>
        editor.updateCard(id, {field: value});
    final notes = [
      for (final page in book.pagesFor(cardRef(id))) cardRef(page.id),
    ];
    final figures = [
      for (final ref in strand.links)
        if (book.figure(ref) != null) ref,
    ];
    final others = [
      for (final ref in strand.links)
        if (book.figure(ref) == null) ref,
      ...notes,
    ];
    final steps = map.stepsOf(id);
    return StoryScroll(
      children: [
        StoryPageHead(
          eyebrow: 'Strang',
          title: strand.title,
          titleHint: 'Name des Strangs',
          onTitle: (text) => write('title', text),
          actions: [
            MoreMenu(
              tooltip: 'Mehr zu ${StoryBook.cardLabel(strand)}',
              items: () => actions.ofStrand(map, strand),
            ),
            if (isBeside(context)) SheetClose(desk: desk),
          ],
          below: Wrap(
            spacing: StageSpace.s,
            children: [
              ColorMenu(
                named: true,
                label: 'Farbe des Strangs',
                value: strand.color,
                onChanged: (value) => write('color', value),
              ),
              ChoiceMenu(
                field: 'weight',
                kind: CardKind.strand,
                value: strand['weight'],
                onChanged: (value) => write('weight', value),
              ),
            ],
          ),
        ),
        StoryField(
          'question',
          kind: CardKind.strand,
          value: strand['question'],
          hint: 'Was will man bis zum Schluss wissen?',
          onChanged: (text) => write('question', text),
        ),
        const SizedBox(height: StageSpace.s),
        StoryField(
          'text',
          kind: CardKind.strand,
          value: strand.text,
          hint: 'Worum geht es, in ein paar Sätzen?',
          minLines: 2,
          onChanged: (text) => write('text', text),
        ),
        const SizedBox(height: StageSpace.s),
        QuietFields(
          kind: CardKind.strand,
          hints: const {
            'stakes': 'Was geht verloren, wenn es schiefgeht?',
            'conflict': 'Wer oder was steht dagegen?',
            'outcome': 'Wie geht es aus?',
          },
          valueOf: (field) => strand[field],
          onChanged: write,
        ),
        StorySection(
          'Beteiligte Figuren',
          children: [
            RefChips(
              desk: desk,
              book: book,
              refs: figures,
              onRemove: (ref) => editor.unlink(id, ref),
              onAdd: () async {
                final links = await pickRefs(
                  context,
                  book,
                  selected: strand.links,
                  kinds: const {RefKind.figure},
                  title: 'Wen betrifft es?',
                );
                final now = editor.card(id)?.links;
                if (links == null || now == null) return;
                write(
                  'links',
                  withPicked(now, was: strand.links, picked: links),
                );
              },
              addLabel: 'Figur',
            ),
          ],
        ),
        if (others.isNotEmpty)
          StorySection(
            'Dazu',
            children: [
              RefChips(
                desk: desk,
                book: book,
                without: cardRef(id),
                refs: others,
              ),
            ],
          ),
        StorySection(
          'Schritte',
          count: steps.isEmpty ? null : steps.length,
          children: [
            for (final beat in steps)
              _StepLine(
                key: ValueKey(beat.id),
                map: map,
                beat: beat,
                onTell: () => actions.tell(beat.id),
                onOpen: () => openRef(context, desk, cardRef(beat.id)),
              ),
            _QuickStep(
              onAdd: (text) => editor.addBeat(strand: id, title: text),
            ),
          ],
        ),
      ],
    );
  }
}

/// A step in the list of its strand.
class _StepLine extends StatelessWidget {
  const _StepLine({
    super.key,
    required this.map,
    required this.beat,
    required this.onTell,
    required this.onOpen,
  });
  final StrandMap map;
  final StoryCard beat;
  final VoidCallback onTell, onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final title = StoryBook.cardLabel(beat);
    final scene = map.placeOf(beat.id)?.scene ?? '';
    final note = [
      scene.isEmpty ? 'Noch ohne Szene' : shortScene(map.book.scene(scene)!),
      ?beatSteps[beat['step']],
    ].join(' · ');
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Transform.translate(
          offset: const Offset(-9, 0),
          child: ToldMark(told: beat.done, title: title, onTap: onTell),
        ),
        Expanded(
          child: Transform.translate(
            offset: const Offset(-9, 0),
            child: Semantics(
              container: true,
              button: true,
              label: '$title, $note',
              onTap: onOpen,
              excludeSemantics: true,
              child: InkWell(
                borderRadius: StageRadius.controlAll,
                onTap: onOpen,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: StageText.row.copyWith(
                            fontSize: 15,
                            color: beat.done
                                ? scheme.onSurfaceVariant
                                : scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          note,
                          style: StageText.note.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Adds one step after the other: Enter keeps the caret for the next.
class _QuickStep extends StatefulWidget {
  const _QuickStep({required this.onAdd});
  final ValueChanged<String> onAdd;

  @override
  State<_QuickStep> createState() => _QuickStepState();
}

class _QuickStepState extends State<_QuickStep> {
  late final FocusNode _focus = FocusNode(debugLabel: 'quick step')
    ..addListener(() {
      if (_focus.hasFocus) return;
      _add();
      if (mounted) setState(() => _open = false);
    });
  bool _open = false;
  String _text = '';

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _add() {
    final text = _text.trim();
    if (text.isEmpty) return;
    setState(() => _text = '');
    widget.onAdd(text);
  }

  @override
  Widget build(BuildContext context) => !_open
      ? Align(
          alignment: AlignmentDirectional.centerStart,
          child: AddChip(
            'Schritt',
            said: 'Neuer Schritt',
            onTap: () {
              setState(() => _open = true);
              _focus.requestFocus();
            },
          ),
        )
      : Padding(
          padding: const EdgeInsets.symmetric(vertical: StageSpace.xs),
          child: FieldFrame(
            focus: _focus,
            child: InlineField(
              value: _text,
              label: 'Neuer Schritt',
              hint: 'Was passiert als Nächstes?',
              style: StageText.row.copyWith(
                fontSize: 15,
                color: Theme.of(context).colorScheme.onSurface,
              ),
              focusNode: _focus,
              maxLength: cardFieldLimit('title'),
              onChanged: (text) => setState(() => _text = text),
              onEnter: () => _text.trim().isEmpty ? _focus.unfocus() : _add(),
            ),
          ),
        );
}

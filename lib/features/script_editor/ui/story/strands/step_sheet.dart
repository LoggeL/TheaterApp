import 'package:flutter/material.dart';

import '../kit/kit.dart';
import 'strand_actions.dart';
import 'strand_map.dart';

/// Whether a sheet stands beside the grid, not on a page of its own.
bool isBeside(BuildContext context) =>
    context.findAncestorWidgetOfExactType<StorySplit>() != null;

/// All there is to say about one step.
class StepSheet extends StatelessWidget {
  const StepSheet({
    super.key,
    required this.desk,
    required this.map,
    required this.beat,
  });
  final StoryDesk desk;
  final StrandMap map;
  final StoryCard beat;

  @override
  Widget build(BuildContext context) {
    final editor = desk.editor, book = map.book, id = beat.id;
    final actions = StrandActions(context, desk);
    final own = cardRef(id);
    void write(String field, Object value) =>
        editor.updateCard(id, {field: value});
    final strand = book.card(beat.strand), scene = book.scene(beat.scene);
    // Notes may link here as well as the other way round.
    final refs = [
      ...beat.links,
      for (final page in book.pagesFor(own)) cardRef(page.id),
    ];
    return StoryScroll(
      children: [
        StoryPageHead(
          eyebrow: 'Schritt',
          title: beat.title,
          titleHint: 'Was passiert?',
          onTitle: (text) => write('title', text),
          actions: [
            MoreMenu(
              tooltip: 'Mehr zu ${StoryBook.cardLabel(beat)}',
              items: () => actions.ofStep(map, beat),
            ),
            if (isBeside(context)) SheetClose(desk: desk),
          ],
          below: Wrap(
            spacing: StageSpace.s,
            children: [
              ChoiceMenu(
                field: 'step',
                value: beat['step'],
                onChanged: (value) => write('step', value),
              ),
              _ToldPill(told: beat.done, onTap: () => actions.tell(id)),
            ],
          ),
        ),
        StoryField(
          'text',
          kind: CardKind.beat,
          label: 'Genauer',
          value: beat.text,
          hint: 'Wie geht es zu, und was ist danach anders?',
          minLines: 3,
          onChanged: (text) => write('text', text),
        ),
        const SizedBox(height: StageSpace.l),
        _Caption('Strang'),
        RefChips(
          desk: desk,
          book: book,
          refs: [if (strand != null) cardRef(strand.id)],
          onRemove: (_) => actions.place(id, strand: ''),
          onAdd: book.strands.isEmpty ? null : () => actions.pickStrand(id),
          addLabel: strand == null ? 'Strang wählen' : 'Anderer Strang',
        ),
        const SizedBox(height: StageSpace.s),
        _Caption('Szene'),
        Wrap(
          spacing: StageSpace.s,
          children: [
            // With nothing in it, it would still push the next one aside.
            if (scene != null || book.scenes.isNotEmpty)
              RefChips(
                desk: desk,
                book: book,
                refs: [if (scene != null) sceneRef(scene.id)],
                onRemove: (_) => editor.placeBeat(id, scene: ''),
                onAdd: book.scenes.isEmpty ? null : () => actions.pickScene(id),
                addLabel: scene == null ? 'Szene wählen' : 'Andere Szene',
              ),
            if (scene == null)
              AddChip(
                'Szene daraus machen',
                tooltip: 'Titel und Text werden zu einer neuen Szene',
                onTap: () => actions.makeScene(id),
              ),
          ],
        ),
        StorySection(
          'Figuren und Notizen',
          children: [
            RefChips(
              desk: desk,
              book: book,
              without: own,
              refs: refs,
              onRemove: (ref) {
                if (beat.links.any((link) => book.samePlace(link, ref))) {
                  return editor.unlink(id, ref);
                }
                if (book.place(ref)?.card case final page?) {
                  editor.unlink(page.id, own);
                }
              },
              onAdd: () async {
                final links = await pickRefs(
                  context,
                  book,
                  selected: beat.links,
                  kinds: const {RefKind.figure, RefKind.page},
                  title: 'Wer ist dabei?',
                );
                final now = editor.card(id)?.links;
                if (links == null || now == null) return;
                write('links', withPicked(now, was: beat.links, picked: links));
              },
              addLabel: 'Figur oder Notiz',
            ),
          ],
        ),
      ],
    );
  }
}

class _Caption extends StatelessWidget {
  const _Caption(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: StoryField.captionStyle.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

/// Puts the sheet beside the grid away.
class SheetClose extends StatelessWidget {
  const SheetClose({super.key, required this.desk});
  final StoryDesk desk;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Schließen',
    constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
    onPressed: () => desk.beat.value = desk.strand.value = null,
    icon: Icon(
      Icons.close_rounded,
      size: 20,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

/// The check mark of a step in words.
class _ToldPill extends StatelessWidget {
  const _ToldPill({required this.told, required this.onTap});
  final bool told;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      checked: told,
      label: 'Erzählt',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: StageRadius.controlAll,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Container(
            constraints: const BoxConstraints(minHeight: 32, minWidth: 44),
            padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
            decoration: BoxDecoration(
              color: told ? scheme.onSurface.withValues(alpha: .06) : null,
              borderRadius: StageRadius.controlAll,
              border: Border.all(
                color: told ? Colors.transparent : scheme.outlineVariant,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                DoneMark(told, size: 16),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    told ? 'Erzählt' : 'Noch nicht erzählt',
                    style: StageText.chip.copyWith(
                      fontWeight: FontWeight.w500,
                      color: told ? scheme.onSurface : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../kit/kit.dart';
import 'relation_actions.dart';

/// What somebody is to the others, and they to them: one row each, then who
/// is on stage with them although nothing is said about the two.
class FigureBonds extends StatelessWidget {
  const FigureBonds({
    super.key,
    required this.desk,
    required this.book,
    required this.figure,
    required this.bonds,
    this.shared,
  });
  final StoryDesk desk;
  final StoryBook book;
  final Figure figure;

  /// All of them; the others are left out.
  final List<Bond> bonds;
  final SharedStage? shared;

  @override
  Widget build(BuildContext context) {
    final name = nameOf(figure);
    final own = [
      for (final bond in bonds)
        if (bond.has(figure)) bond,
    ];
    final known = {for (final bond in own) bond.other(figure).ref};
    final partners = shared?.partnersOf(figure.ref) ?? const <(String, int)>[];
    final others = [
      for (final (ref, count) in partners)
        if (!known.contains(ref))
          if (book.figure(ref) case final other?) (other, count),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final bond in own)
          BondRow(
            key: ValueKey(bond.card.id),
            bond: bond,
            from: figure,
            onTap: () => desk.relation.value = bond.card.id,
            onDelete: () => deleteBond(context, desk, bond),
          ),
        if (own.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: StageSpace.s),
            child: Text(
              'Wie steht $name zu den anderen?',
              style: StoryField.textStyle.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        const SizedBox(height: StageSpace.s),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: AddChip(
            'Verbinden mit …',
            said: '$name verbinden mit',
            onTap: () => askToConnect(context, desk, from: figure.ref),
          ),
        ),
        if (others.isNotEmpty) ...[
          const SizedBox(height: StageSpace.l),
          Text(
            'Zusammen auf der Bühne, noch ohne Beziehung',
            style: StoryField.captionStyle.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          Wrap(
            spacing: StageSpace.s,
            children: [
              for (final (other, count) in others.take(5))
                AddChip(
                  '${nameOf(other)} · ${scenesWord(count)}',
                  said:
                      '$name mit ${nameOf(other)} verbinden, '
                      '${scenesWord(count)} zusammen',
                  onTap: () => connect(desk, figure.ref, other.ref),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// One relation as [from] has it: the other name, what they are, and how each
/// sees the other. Opens it; Del takes it away.
class BondRow extends StatelessWidget {
  const BondRow({
    super.key,
    required this.bond,
    required this.from,
    required this.onTap,
    required this.onDelete,
  });
  final Bond bond;
  final Figure from;
  final VoidCallback onTap, onDelete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final other = bond.other(from);
    final views = [
      // First what one is to the others, then the other way round.
      for (final to in [other, from])
        if (bond.card[bond.viewOf(to)].trim() case final text
            when text.isNotEmpty)
          (nameOf(to), text),
    ];
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.delete): onDelete,
        const SingleActivator(LogicalKeyboardKey.backspace): onDelete,
      },
      child: Semantics(
        container: true,
        button: true,
        child: InkWell(
          borderRadius: StageRadius.controlAll,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Stack(
              children: [
                PositionedDirectional(
                  start: 0,
                  top: StageSpace.m,
                  bottom: StageSpace.m,
                  child: StoryStripe(bond.card.color),
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(
                    StageSpace.l,
                    10,
                    StageSpace.s,
                    10,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: StageSpace.s,
                        crossAxisAlignment: WrapCrossAlignment.end,
                        children: [
                          WholeText(
                            nameOf(other),
                            style: StageText.rowStrong.copyWith(
                              color: scheme.onSurface,
                            ),
                          ),
                          if (bond.title.isNotEmpty)
                            WholeText(
                              bond.title,
                              style: StageText.row.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                      if (views.isEmpty && bond.title.isEmpty)
                        Text(
                          'Noch nichts beschrieben',
                          style: StageText.note.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      for (final (name, text) in views)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: 'Für $name: ',
                                  style: TextStyle(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                TextSpan(text: text),
                              ],
                            ),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: StageText.note.copyWith(
                              fontSize: 14,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                    ],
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

/// Beside the net while nobody is chosen: how it works, and pairs that are
/// on stage together with nothing said about them.
class RelationsOverview extends StatelessWidget {
  const RelationsOverview({
    super.key,
    required this.desk,
    required this.book,
    required this.bonds,
    this.shared,
    required this.net,
  });
  final StoryDesk desk;
  final StoryBook book;
  final List<Bond> bonds;
  final SharedStage? shared;

  /// Whether the net is shown, not the list.
  final bool net;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    final known = {
      for (final bond in bonds) ...[
        (bond.first.ref, bond.second.ref),
        (bond.second.ref, bond.first.ref),
      ],
    };
    final pairs = <(Figure, Figure, int)>[];
    final seen = <String>{};
    for (final figure in book.figures) {
      seen.add(figure.ref);
      final partners = shared?.partnersOf(figure.ref);
      for (final (ref, count) in partners ?? const <(String, int)>[]) {
        if (seen.contains(ref) || known.contains((figure.ref, ref))) continue;
        // Once in one scene says little.
        if (count < 2) continue;
        pairs.add((figure, book.figure(ref)!, count));
      }
    }
    // Sorting keeps no order by itself; the cast list decides between equals.
    final place = {for (final (i, p) in pairs.indexed) p: i};
    pairs.sort((a, b) {
      final count = b.$3.compareTo(a.$3);
      return count != 0 ? count : place[a]!.compareTo(place[b]!);
    });
    return StoryScroll(
      children: [
        const StoryPageHead(title: 'Wer steht wie zu wem?'),
        Text(
          [
            'Wähle eine Figur, dann siehst du, was sie den anderen ist und '
                'die anderen ihr.',
            if (net) ...[
              'Zieh von einer Figur zur anderen, um die beiden zu verbinden.',
              if (hasKeyboard)
                'Mit den Pfeiltasten gehst du von Figur zu Figur, Enter wählt.',
            ],
          ].join('\n\n'),
          style: StoryField.textStyle.copyWith(color: color),
        ),
        const SizedBox(height: StageSpace.l),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton(
            onPressed: () => askToConnect(context, desk),
            child: const Text('Zwei Figuren verbinden'),
          ),
        ),
        if (pairs.isNotEmpty)
          StorySection(
            'Noch offen',
            note: 'Diese stehen zusammen auf der Bühne, ohne Beziehung.',
            children: [
              Wrap(
                spacing: StageSpace.s,
                children: [
                  for (final (a, b, count) in pairs.take(6))
                    AddChip(
                      '${nameOf(a)} und ${nameOf(b)} · ${scenesWord(count)}',
                      said:
                          '${nameOf(a)} mit ${nameOf(b)} verbinden, '
                          '${scenesWord(count)} zusammen',
                      onTap: () => connect(desk, a.ref, b.ref),
                    ),
                ],
              ),
            ],
          ),
      ],
    );
  }
}

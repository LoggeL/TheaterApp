import 'package:flutter/material.dart';

import '../kit/kit.dart';
import 'figure_panel.dart';
import 'relation_actions.dart';

/// The same as the net in words: everybody, and below each name whom they
/// are connected with. On a phone the rest opens right there.
class RelationList extends StatelessWidget {
  const RelationList({
    super.key,
    required this.desk,
    required this.book,
    required this.bonds,
    this.shared,
    this.figure,
    required this.inPlace,
    required this.onFigure,
  });
  final StoryDesk desk;
  final StoryBook book;
  final List<Bond> bonds;
  final SharedStage? shared;
  final Figure? figure;

  /// Whether a row opens below itself; else what is chosen stands beside.
  final bool inPlace;
  final ValueChanged<Figure?> onFigure;

  static String _summary(Figure figure, List<Bond> bonds) {
    if (bonds.isEmpty) return 'Noch ohne Beziehung';
    String said(Bond bond) {
      final name = nameOf(bond.other(figure));
      return bond.title.isEmpty ? name : '$name: ${bond.title}';
    }

    const few = 3;
    return [
      ...bonds.take(few).map(said),
      if (bonds.length > few) 'und ${bonds.length - few} weitere',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final of = Map<Figure, List<Bond>>.identity();
    for (final bond in bonds) {
      (of[bond.first] ??= []).add(bond);
      (of[bond.second] ??= []).add(bond);
    }
    final figures = book.figures;
    final index = {for (final (i, f) in figures.indexed) f.ref: i};
    return LayoutBuilder(
      builder: (context, box) {
        final side = StageSpace.pageForWidth(box.maxWidth);
        final spare = (box.maxWidth - Breakpoints.readableWidth) / 2;
        return CustomScrollView(
          slivers: [
            SliverRowSheet.builder(
              leading: false,
              padding: EdgeInsets.fromLTRB(
                spare > side ? spare : side,
                StageSpace.xs,
                spare > side ? spare : side,
                StageSpace.xxl * 2,
              ),
              itemCount: figures.length,
              indexOfKey: (key) =>
                  key is ValueKey<String> ? index[key.value] : null,
              itemBuilder: (context, i) {
                final person = figures[i];
                final own = of[person] ?? const <Bond>[];
                final chosen = identical(person, figure);
                final open = inPlace && chosen;
                final row = SheetRow(
                  title: nameOf(person),
                  strong: true,
                  subtitle: open ? null : _summary(person, own),
                  selected: !inPlace && chosen,
                  expanded: inPlace ? open : null,
                  trailing: inPlace
                      ? Icon(
                          open
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          size: 22,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        )
                      : const SizedBox.shrink(),
                  onTap: () => onFigure(open ? null : person),
                );
                return KeyedSubtree(
                  key: ValueKey(person.ref),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      row,
                      if (open)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            StageSpace.l,
                            0,
                            StageSpace.l,
                            StageSpace.m,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              FigureBonds(
                                desk: desk,
                                book: book,
                                figure: person,
                                bonds: own,
                                shared: shared,
                              ),
                              Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: SheetLink(
                                  desk: desk,
                                  figure: person,
                                  flush: true,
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
          ],
        );
      },
    );
  }
}

/// The way to everything else about somebody.
class SheetLink extends StatelessWidget {
  const SheetLink({
    super.key,
    required this.desk,
    required this.figure,
    this.flush = false,
  });
  final StoryDesk desk;
  final Figure figure;

  /// Below other text, with which it begins at the same edge.
  final bool flush;

  @override
  Widget build(BuildContext context) => TextButton(
    style: TextButton.styleFrom(
      minimumSize: const Size(44, 44),
      padding: EdgeInsets.only(
        left: flush ? 0 : StageSpace.s,
        right: StageSpace.s,
      ),
    ),
    onPressed: () => openRef(context, desk, figure.ref),
    child: Text('Zum Bogen', semanticsLabel: 'Zum Bogen: ${nameOf(figure)}'),
  );
}

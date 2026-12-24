import 'package:flutter/material.dart';

import '../kit/kit.dart';
import 'figure_list.dart';
import 'figure_sheet.dart';
import 'figures_memory.dart';
import 'played_cast.dart';

/// The characters, one sheet each: who they are, what they are tied to, and
/// all their lines.
class FiguresView extends StatefulWidget {
  const FiguresView({super.key, required this.story});
  final StoryDesk story;

  @override
  State<FiguresView> createState() => _FiguresViewState();
}

class _FiguresViewState extends State<FiguresView> {
  final _cast = PlayedCastMemo();

  /// Who stands there while nobody has been chosen: the first of the list,
  /// and the same one from then on.
  String? _first(StoryBook book) {
    final memory = FiguresMemory.of(widget.story);
    final known = memory.first == null ? null : book.figure(memory.first!);
    final figure =
        known ??
        memory.sort
            .apply(book.figures.where((f) => f.inPlay), _cast.of(book.source))
            .firstOrNull ??
        book.figures.firstOrNull;
    return memory.first = figure?.ref;
  }

  @override
  Widget build(BuildContext context) => StorySplit(
    desk: widget.story,
    selected: widget.story.figure,
    pageTitle: 'Figuren',
    first: _first,
    empty: (context) => StoryEmpty(
      icon: Icons.theater_comedy_outlined,
      text: widget.story.editor.opens(StoryArea.figures)
          ? 'Leg links die erste Figur an, oder schreib im Manuskript '
                'drauflos: Neue Namen kommen von selbst dazu.'
          : 'Schreib im Manuskript drauflos: Neue Namen kommen von selbst '
                'dazu.',
    ),
    list: (context, book, shown) => FigureList(
      story: widget.story,
      book: book,
      cast: _cast.of(book.source),
      shown: shown,
    ),
    detail: (context, book, ref) => FigureSheet(
      story: widget.story,
      book: book,
      figure: book.figure(ref)!,
      cast: _cast.of(book.source),
    ),
  );
}

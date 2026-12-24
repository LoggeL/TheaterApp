import 'package:flutter/material.dart';

import 'area_pages.dart';
import 'figures/figures_view.dart';
import 'relations/relations_view.dart';
import 'story_desk.dart';
import 'wishes/wish_cast_view.dart';

/// Everybody in the play: their sheets, what they are to each other, and who
/// might play them.
class FiguresPage extends StatelessWidget {
  const FiguresPage({super.key, required this.story});
  final StoryDesk story;

  @override
  Widget build(BuildContext context) => AreaPages(
    shown: story.figuresArea,
    areas: {
      StoryArea.figures: 'Bögen',
      if (story.has(StoryArea.relations)) StoryArea.relations: 'Beziehungen',
      if (story.has(StoryArea.wishes)) StoryArea.wishes: 'Wunschbesetzung',
    },
    builder: (area) => switch (area) {
      StoryArea.relations => RelationsView(story: story),
      StoryArea.wishes => WishCastView(story: story),
      _ => FiguresView(story: story),
    },
  );
}

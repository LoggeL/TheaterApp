import 'package:flutter/material.dart';

import 'area_pages.dart';
import 'story_desk.dart';
import 'strands/strands_view.dart';
import 'structure/structure_view.dart';
import 'timeline/timeline_view.dart';

/// The plot: its strands across the scenes, its acts, and the time in which it
/// happens.
class PlotPage extends StatelessWidget {
  const PlotPage({super.key, required this.story});
  final StoryDesk story;

  @override
  Widget build(BuildContext context) => AreaPages(
    shown: story.plotArea,
    areas: {
      if (story.has(StoryArea.strands)) StoryArea.strands: 'Stränge',
      if (story.has(StoryArea.structure)) StoryArea.structure: 'Aufbau',
      if (story.has(StoryArea.timeline)) StoryArea.timeline: 'Zeitleiste',
    },
    builder: (area) => switch (area) {
      StoryArea.structure => StructureView(story: story),
      StoryArea.timeline => TimelineView(story: story),
      _ => StrandsView(story: story),
    },
  );
}

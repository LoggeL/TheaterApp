import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/widgets/one_line_segmented_button.dart';
import '../workspace/kept_pages.dart';
import '../workspace/tab_line.dart';
import 'story_desk.dart';

/// Pages of the story that share a place in the editor, with a switch above
/// them.
class AreaPages extends StatelessWidget {
  const AreaPages({
    super.key,
    required this.shown,
    required this.areas,
    required this.builder,
  });

  /// Of the desk, so that a link can lead to any of them.
  final ValueNotifier<StoryArea> shown;
  final Map<StoryArea, String> areas;
  final Widget Function(StoryArea area) builder;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: shown,
    builder: (context, area, _) => Column(
      children: [
        // With a single one there is nothing to switch.
        if (areas.length > 1)
          Padding(
            padding: const EdgeInsets.all(StageSpace.m),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              // Three equal parts would have to make large letters small again.
              child: StageText.isLarge(context)
                  ? TabLine(
                      tabs: [
                        for (final MapEntry(key: area, value: label)
                            in areas.entries)
                          LineTab(area, label),
                      ],
                      chosen: area,
                      onChosen: (area) => shown.value = area,
                      all: 'Alle Seiten',
                    )
                  : OneLineSegmentedButton<StoryArea>(
                      showSelectedIcon: false,
                      segments: [
                        for (final MapEntry(key: area, value: label)
                            in areas.entries)
                          ButtonSegment(value: area, label: Text(label)),
                      ],
                      selected: {area},
                      onSelectionChanged: (s) => shown.value = s.single,
                    ),
            ),
          ),
        Expanded(
          child: KeptPages(
            pages: areas.keys,
            shown: area,
            builder: (_, area) => builder(area),
          ),
        ),
      ],
    ),
  );
}

import 'package:flutter/material.dart';

import '../kit/kit.dart';
import 'panel_steps.dart' show panelIndent, panelSide;
import 'scene_story.dart';

/// The pages of the notebook about the scene and those in it.
class PagesHere extends StatefulWidget {
  const PagesHere({
    super.key,
    required this.pages,
    required this.onOpen,
    required this.onAdd,
  });
  final List<PageHere> pages;

  /// Gets the link of a page.
  final ValueChanged<String> onOpen;
  final VoidCallback onAdd;

  @override
  State<PagesHere> createState() => _PagesHereState();
}

class _PagesHereState extends State<PagesHere> {
  bool _all = false;

  /// So many at first: a leading character is on many pages.
  static const _few = 5;

  @override
  Widget build(BuildContext context) {
    final pages = widget.pages;
    final shown = _all || pages.length <= _few + 1
        ? pages
        : pages.take(_few).toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (pages.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: panelSide),
            child: SectionHead('Notizen', count: pages.length),
          ),
        for (final here in shown)
          Kept(
            key: ValueKey(here.page.id),
            value: (here.page, here.about),
            builder: (context) => _row(context, here),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: panelSide),
          child: Wrap(
            spacing: StageSpace.s,
            children: [
              AddChip(
                'Gedanke',
                said: 'Gedanke festhalten',
                tooltip: hasKeyboard
                    ? 'Gedanke festhalten ($commandKey+J)'
                    : null,
                onTap: widget.onAdd,
              ),
              if (shown.length < pages.length)
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                  onPressed: () => setState(() => _all = true),
                  child: Text('${pages.length - shown.length} weitere zeigen'),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, PageHere here) {
    final scheme = Theme.of(context).colorScheme;
    final large = StageText.isLarge(context);
    final page = here.page, label = StoryBook.cardLabel(page);
    final place = StoryPlace(ref: cardRef(page.id), label: label, card: page);
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    // Without a title the text itself stands above.
    final excerpt = page.title.trim().isEmpty
        ? page.text.trim().split('\n').skip(1).join(' ').trim()
        : page.text.trim().replaceAll(RegExp(r'\s*\n\s*'), ' · ');
    return Semantics(
      container: true,
      button: true,
      child: InkWell(
        onTap: () => widget.onOpen(cardRef(page.id)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: panelSide,
              vertical: StageSpace.s,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: panelIndent - panelSide,
                  child: Align(
                    alignment: AlignmentDirectional.topStart,
                    child: PlaceMark(place, size: 20),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        maxLines: large ? null : 3,
                        overflow: large ? null : TextOverflow.ellipsis,
                        style: StageText.button.copyWith(
                          fontWeight: FontWeight.w500,
                          color: scheme.onSurface,
                        ),
                      ),
                      if (excerpt.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            excerpt,
                            maxLines: large ? 5 : 3,
                            overflow: TextOverflow.ellipsis,
                            style: quiet,
                          ),
                        ),
                      if (here.about.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            'Zu ${here.about}',
                            style: quiet.copyWith(fontStyle: FontStyle.italic),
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

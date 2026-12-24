import 'package:flutter/material.dart';

import '../../domain/planning/script_timeline.dart';
import '../story/kit/kit.dart';

/// The line between two acts in the plan: its name to write on, how many
/// scenes it has and how long they take. A scene dropped here opens the act.
class ActHead extends StatelessWidget {
  const ActHead({
    super.key,
    required this.act,
    required this.number,
    required this.scenes,
    required this.duration,
    required this.title,
    required this.onTitle,
    required this.onEnter,
    required this.items,
    required this.onDrop,
    this.onAdd,
  });
  final StoryCard act;

  /// Which act of the play it is, from 1 on.
  final int number;
  final int scenes;
  final Duration duration;
  final FocusNode title;
  final ValueChanged<String> onTitle;
  final VoidCallback onEnter;
  final List<DeskAction> Function() items;
  final ValueChanged<String> onDrop;

  /// Adds its first scene, where there is no other way to.
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final facts = scenes == 0
        ? 'Noch ohne Szene'
        : [
            Fmt.count(scenes, 'Szene', 'Szenen'),
            if (duration > Duration.zero) aboutTime(duration),
          ].join(' · ');
    final eyebrow = Semantics(
      header: true,
      label: 'Akt $number, $facts',
      excludeSemantics: true,
      child: Text(
        'AKT $number',
        style: StageText.small.copyWith(
          letterSpacing: .8,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
    final name = StoryField(
      'title',
      kind: CardKind.act,
      caption: false,
      label: 'Name von Akt $number',
      hint: 'Name des Akts',
      value: act.title,
      focusNode: title,
      style: StageText.section,
      onChanged: onTitle,
      onEnter: onEnter,
    );
    final add = onAdd == null
        ? null
        : AddChip('Szene', said: 'Szene in Akt $number anlegen', onTap: onAdd);
    final menu = MoreMenu(tooltip: 'Mehr zu Akt $number', items: items);
    return DragTarget<String>(
      onAcceptWithDetails: (details) => onDrop(details.data),
      builder: (context, over, _) => DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: over.isEmpty ? scheme.outlineVariant : scheme.primary,
              width: over.isEmpty ? 1 : 3,
            ),
          ),
        ),
        child: LayoutBuilder(
          builder: (context, box) {
            if (box.maxWidth >= 560 && !StageText.isLarge(context)) {
              return Row(
                children: [
                  eyebrow,
                  const SizedBox(width: StageSpace.l),
                  Expanded(child: name),
                  const SizedBox(width: StageSpace.l),
                  if (add != null) ...[
                    add,
                    const SizedBox(width: StageSpace.m),
                  ],
                  Text(facts, style: quiet),
                  menu,
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: StageSpace.m,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          eyebrow,
                          ExcludeSemantics(child: Text(facts, style: quiet)),
                        ],
                      ),
                      name,
                      if (add != null)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: add,
                        ),
                    ],
                  ),
                ),
                menu,
              ],
            );
          },
        ),
      ),
    );
  }
}

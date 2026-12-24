import 'package:flutter/material.dart';

import '../../../../../app/theme/stage_tokens.dart';
import '../../../domain/story/story_book.dart';
import '../story_desk.dart';
import 'story_color.dart';
import 'story_split.dart' show openRef;

/// The sign of what a link leads to.
IconData placeIcon(StoryPlace place) {
  if (place.figure != null) return Icons.person_outline_rounded;
  if (place.scene != null) return Icons.curtains_outlined;
  return switch (place.card!.kind) {
    CardKind.concept => Icons.lightbulb_outline_rounded,
    CardKind.page => switch (place.card!.state) {
      'question' => Icons.help_outline_rounded,
      'task' => Icons.task_alt_rounded,
      _ => Icons.sticky_note_2_outlined,
    },
    CardKind.scene => Icons.curtains_outlined,
    CardKind.strand => Icons.timeline_rounded,
    CardKind.beat => Icons.adjust_rounded,
    CardKind.act => Icons.flag_outlined,
    CardKind.relation => Icons.sync_alt_rounded,
    CardKind.event => Icons.history_rounded,
    CardKind.figure || CardKind.other => Icons.link_rounded,
  };
}

/// What a link leads to, in one word: „Figur“.
String placeWord(StoryPlace place) {
  if (place.figure != null) return 'Figur';
  if (place.scene != null) return 'Szene';
  return switch (place.card!.kind) {
    CardKind.concept => 'Stoff',
    CardKind.page => 'Notiz',
    CardKind.scene => 'Szene',
    CardKind.strand => 'Strang',
    CardKind.beat => 'Schritt',
    CardKind.act => 'Akt',
    CardKind.relation => 'Beziehung',
    CardKind.event => 'Ereignis',
    CardKind.figure || CardKind.other => 'Eintrag',
  };
}

/// The sign before a name: the dot of a strand in its colour, else an icon.
class PlaceMark extends StatelessWidget {
  const PlaceMark(this.place, {super.key, this.size = 16});
  final StoryPlace place;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: Center(
      child: place.card?.kind == CardKind.strand
          ? StoryDot(place.card!.color, size: size * .65)
          : Icon(
              placeIcon(place),
              size: size,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
    ),
  );
}

const _chipHeight = 32.0;

/// What a finger needs.
const _target = 44.0;

/// A link to a character, a scene or a card. Tapped it leads there; the cross
/// takes the link away.
class RefChip extends StatelessWidget {
  const RefChip({super.key, required this.place, this.onTap, this.onRemove});

  /// From [StoryBook.place].
  final StoryPlace place;
  final VoidCallback? onTap, onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final face = Padding(
      padding: const EdgeInsets.symmetric(
        vertical: (_target - _chipHeight) / 2,
      ),
      child: Container(
        constraints: const BoxConstraints(minHeight: _chipHeight, minWidth: 44),
        decoration: BoxDecoration(
          color: scheme.onSurface.withValues(alpha: .06),
          borderRadius: StageRadius.controlAll,
        ),
        padding: EdgeInsets.fromLTRB(10, 6, onRemove == null ? 12 : 32, 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            PlaceMark(place),
            const SizedBox(width: 6),
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 260),
                child: Text(
                  place.label,
                  maxLines: StageText.isLarge(context) ? null : 1,
                  overflow: StageText.isLarge(context)
                      ? null
                      : TextOverflow.ellipsis,
                  style: StageText.chip.copyWith(
                    fontWeight: FontWeight.w500,
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return Stack(
      children: [
        Semantics(
          container: true,
          button: onTap != null,
          label: '${placeWord(place)}: ${place.label}',
          onTap: onTap,
          excludeSemantics: true,
          child: InkWell(
            borderRadius: StageRadius.controlAll,
            onTap: onTap,
            child: face,
          ),
        ),
        if (onRemove != null)
          // As large as a finger, though the cross stands close to the name.
          PositionedDirectional(
            end: 0,
            top: 0,
            bottom: 0,
            width: _target,
            child: Tooltip(
              message: 'Verknüpfung lösen',
              excludeFromSemantics: true,
              child: Semantics(
                container: true,
                button: true,
                label: 'Verknüpfung mit ${place.label} lösen',
                onTap: onRemove,
                excludeSemantics: true,
                child: InkWell(
                  borderRadius: StageRadius.controlAll,
                  onTap: onRemove,
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(end: 10),
                      child: Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: scheme.onSurfaceVariant,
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

/// Links in a row, each to where it leads. One that leads nowhere any more is
/// left out, and so is the second of two to the same.
class RefChips extends StatelessWidget {
  const RefChips({
    super.key,
    required this.desk,
    required this.book,
    required this.refs,
    this.onRemove,
    this.onAdd,
    this.addLabel = 'Verknüpfen',
    this.without,
  });
  final StoryDesk desk;
  final StoryBook book;

  /// `role:…`, `scene:…` or `card:…`, as in `links`.
  final List<String> refs;

  /// Takes away the link it gets, as it stands in [refs]; without it there is
  /// no cross.
  final ValueChanged<String>? onRemove;

  /// Shows a chip at the end that adds links, usually with [pickRefs].
  final VoidCallback? onAdd;
  final String addLabel;

  /// Not shown: the page the chips are on.
  final String? without;

  @override
  Widget build(BuildContext context) {
    final places = <String, (String, StoryPlace)>{};
    final own = without == null ? null : book.place(without!)?.ref;
    for (final ref in refs) {
      final place = book.place(ref);
      if (place == null || place.ref == own) continue;
      places.putIfAbsent(place.ref, () => (ref, place));
    }
    if (places.isEmpty && onAdd == null) return const SizedBox.shrink();
    return Wrap(
      spacing: StageSpace.s,
      children: [
        for (final (ref, place) in places.values)
          RefChip(
            key: ValueKey(place.ref),
            place: place,
            onTap: () => openRef(context, desk, place.ref),
            onRemove: onRemove == null ? null : () => onRemove!(ref),
          ),
        if (onAdd != null) AddChip(addLabel, onTap: onAdd),
      ],
    );
  }
}

/// A quiet chip that adds something: „+ Geheimnis“, „+ Schritt“.
class AddChip extends StatelessWidget {
  const AddChip(
    this.label, {
    super.key,
    required this.onTap,
    this.tooltip,
    this.said,
  });
  final String label;
  final VoidCallback? onTap;

  /// Seen while the mouse rests on it, and read out as a hint.
  final String? tooltip;

  /// Read out instead of [label] where that is only a noun.
  final String? said;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final chip = Semantics(
      container: true,
      button: true,
      enabled: onTap != null,
      label: said ?? label,
      hint: tooltip,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: StageRadius.controlAll,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: (_target - _chipHeight) / 2,
          ),
          child: Container(
            constraints: const BoxConstraints(
              minHeight: _chipHeight,
              minWidth: _target,
            ),
            decoration: BoxDecoration(
              borderRadius: StageRadius.controlAll,
              border: Border.all(color: scheme.outlineVariant),
            ),
            padding: const EdgeInsets.fromLTRB(8, 5, 12, 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.add_rounded, size: 16, color: scheme.primary),
                const SizedBox(width: StageSpace.xs),
                Flexible(
                  child: Text(
                    label,
                    style: StageText.chip.copyWith(
                      fontWeight: FontWeight.w500,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return tooltip == null
        ? chip
        : Tooltip(message: tooltip, excludeFromSemantics: true, child: chip);
  }
}

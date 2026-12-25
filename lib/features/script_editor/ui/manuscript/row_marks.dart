import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../desk/writing_desk.dart';

/// One colour per person who writes along.
Color presenceColor(String name) => const [
  StageTheme.green,
  StageTheme.violet,
  Color(0xFF4D8792),
  StageTheme.amber,
][name.codeUnits.fold(0, (sum, unit) => sum + unit) % 4];

/// First letters of a person on their colour.
class PresenceDot extends StatelessWidget {
  const PresenceDot(this.name, {super.key, this.size = 24});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: StageTheme.legible(presenceColor(name), Colors.white),
      shape: BoxShape.circle,
    ),
    child: Text(
      name.isEmpty ? '?' : name.characters.first.toUpperCase(),
      textScaler: TextScaler.noScaling,
      style: TextStyle(
        fontSize: size * .5,
        height: 1,
        fontWeight: FontWeight.w700,
        color: Colors.white,
      ),
    ),
  );
}

/// 'Randnotiz' and 'Anmerkungen von Reviewern', as a line has them.
List<String> marksSpoken({required int notes, required int remarks}) => [
  if (notes > 0) notes == 1 ? '1 Randnotiz' : '$notes Randnotizen',
  if (remarks > 0)
    remarks == 1
        ? '1 Anmerkung von Reviewern'
        : '$remarks Anmerkungen von Reviewern',
];

/// What stands in the margin of a line: open notes, remarks of reviewers, and
/// who else writes here.
class RowMarks extends StatelessWidget {
  const RowMarks({
    super.key,
    required this.desk,
    required this.notes,
    this.remarks = 0,
    required this.presence,
    this.height = 24,
    this.wide = false,
  });
  final WritingDesk desk;
  final int notes, remarks;

  /// Names of the others, empty without any.
  final String presence;
  final double height;

  /// Names people in full; for a line of its own.
  final bool wide;

  @override
  Widget build(BuildContext context) {
    if (notes == 0 && remarks == 0 && presence.isEmpty) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final amber = StageTheme.amberTone.of(theme.brightness);
    Widget mark(IconData icon, String message) => Tooltip(
      message: message,
      excludeFromSemantics: true,
      child: InkResponse(
        canRequestFocus: false,
        excludeFromSemantics: true,
        radius: 20,
        onTap: () => desk.onShowNotes?.call(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Icon(icon, size: 18, color: amber),
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) => SizedBox(
        height: wide ? null : height,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!wide) const SizedBox(width: 2),
            if (notes > 0)
              mark(
                Icons.sticky_note_2_outlined,
                marksSpoken(notes: notes, remarks: 0).single,
              ),
            if (remarks > 0)
              mark(
                Icons.rate_review_outlined,
                marksSpoken(notes: 0, remarks: remarks).single,
              ),
            if (presence.isNotEmpty)
              Flexible(
                child: Tooltip(
                  message: '$presence schreibt hier',
                  excludeFromSemantics: true,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PresenceDot(presence, size: 20),
                      if (wide || constraints.maxWidth > 130) ...[
                        const SizedBox(width: StageSpace.xs),
                        Flexible(
                          child: Text(
                            presence,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: StageText.small.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

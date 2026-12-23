import 'package:flutter/material.dart';

import '../../app/theme/stage_tokens.dart';
import 'row_sheet.dart';
import 'whole_words.dart';

/// A switch as a row of a [RowSheet], in the type and spacing of a
/// [SheetRow] and like it without [icon] at large text sizes on a phone. The
/// whole row toggles.
class SwitchRow extends StatelessWidget {
  const SwitchRow({
    super.key,
    this.tileKey,
    this.icon,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
    this.first = false,
    this.last = false,
  });
  final Key? tileKey;
  final IconData? icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  /// Whether the row touches the rounded top or bottom of its sheet.
  final bool first, last;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const corner = Radius.circular(StageRadius.sheet);
    final icon = rowsWithoutIcons(context) ? null : this.icon;
    Widget whole(Widget child) => WholeWords(
      texts: [
        (title, StageText.row),
        if (subtitle != null) (subtitle!, StageText.note),
      ],
      child: child,
    );
    return ListTileTheme.merge(
      horizontalTitleGap: StageSpace.m,
      minTileHeight: 64,
      minVerticalPadding: 10,
      child: SwitchListTile(
        key: tileKey,
        // Desktop browsers would move the title out of line.
        visualDensity: VisualDensity.standard,
        contentPadding: EdgeInsets.fromLTRB(
          icon == null ? StageSpace.l : StageSpace.m,
          0,
          StageSpace.m,
          0,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: first ? corner : Radius.zero,
            bottom: last ? corner : Radius.zero,
          ),
        ),
        secondary: icon == null ? null : IconBlock(icon),
        title: whole(
          Text(title, style: StageText.row.copyWith(color: scheme.onSurface)),
        ),
        subtitle: subtitle == null
            ? null
            : whole(
                Text(
                  subtitle!,
                  style: StageText.note.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
        value: value,
        onChanged: onChanged,
      ),
    );
  }
}

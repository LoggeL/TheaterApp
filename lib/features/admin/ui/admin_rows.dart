import 'package:flutter/material.dart';

import '../../../shared/widgets.dart';
import '../../rehearsal/ui/whole_words.dart';

/// One entry of [AdminRows].
class AdminRow {
  const AdminRow({
    required this.icon,
    required this.title,
    this.subtitle,
    this.subtitleColor,
    this.strong = false,
    this.trailing,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? subtitleColor;
  final bool strong;

  /// In place of the chevron, below the text at large text sizes.
  final Widget? trailing;
  final VoidCallback onTap;
}

/// Entries of the hub on one sheet. At large text sizes on a phone they
/// leave out their icons, so that long words keep to one line.
class AdminRows extends StatelessWidget {
  const AdminRows(this.rows, {super.key});
  final List<AdminRow> rows;

  /// The side padding of a row and what its chevron takes.
  static const _around = 2 * StageSpace.m + 22 + StageSpace.s;

  @override
  Widget build(BuildContext context) {
    final icons = !rowsWithoutIcons(context);
    return RowSheet(
      leading: icons,
      children: [
        for (final row in rows)
          WholeWords(
            texts: [
              (row.title, row.strong ? StageText.rowStrong : StageText.row),
              if (row.subtitle != null) (row.subtitle!, StageText.note),
            ],
            inset:
                _around +
                (icons ? SheetRow.leadingSize + StageSpace.m : StageSpace.xs),
            child: SheetRow(
              icon: icons ? row.icon : null,
              title: row.title,
              titleMaxLines: null,
              strong: row.strong,
              subtitle: row.subtitle,
              subtitleColor: row.subtitleColor,
              trailing: row.trailing,
              stackTrailing: row.trailing != null,
              onTap: row.onTap,
            ),
          ),
      ],
    );
  }
}

/// Four equal tiles that create something new: one line, or two by two
/// where a label would not fit.
class CreateTiles extends StatelessWidget {
  const CreateTiles(this.tiles, {super.key});
  final List<AdminRow> tiles;

  static const _side = 6.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final cell =
          (constraints.maxWidth - (tiles.length - 1) * StageSpace.s) /
          tiles.length;
      final single = WholeWords.labelsFit(context, cell - 2 * _side, [
        for (final tile in tiles) tile.title,
      ], StageText.small);
      final perRow = single ? tiles.length : 2;
      return Column(
        children: [
          for (var i = 0; i < tiles.length; i += perRow) ...[
            if (i > 0) const SizedBox(height: StageSpace.s),
            Row(
              children: [
                for (var j = i; j < i + perRow; j++) ...[
                  if (j > i) const SizedBox(width: StageSpace.s),
                  Expanded(child: _tile(context, tiles[j])),
                ],
              ],
            ),
          ],
        ],
      );
    },
  );

  Widget _tile(BuildContext context, AdminRow tile) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      button: true,
      label: '${tile.title} anlegen',
      excludeSemantics: true,
      onTap: tile.onTap,
      child: Material(
        color: theme.cardTheme.color ?? theme.colorScheme.surface,
        borderRadius: StageRadius.sheetAll,
        child: InkWell(
          borderRadius: StageRadius.sheetAll,
          onTap: tile.onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: _side,
              vertical: StageSpace.m,
            ),
            child: Column(
              children: [
                Icon(tile.icon, size: 24, color: theme.colorScheme.primary),
                const SizedBox(height: 6),
                WholeWords(
                  texts: [(tile.title, StageText.small)],
                  child: Text(
                    tile.title,
                    textAlign: TextAlign.center,
                    style: StageText.small.copyWith(
                      color: theme.colorScheme.onSurface,
                    ),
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

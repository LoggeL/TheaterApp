import 'package:flutter/material.dart';

import '../../app/theme/stage_tokens.dart';
import '../layout/breakpoints.dart';
import 'page_header.dart';
import 'row_sheet.dart';

/// One entry of a [TileGroup].
class GroupTile {
  const GroupTile({
    required this.icon,
    required this.title,
    this.subtitle,
    this.subtitleColor,
    this.onTap,
    this.trailing,
    this.key,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? subtitleColor;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Key? key;
}

/// Related navigation entries under an optional title, on one [RowSheet].
/// Keeps settings-like lists calm and consistent.
class TileGroup extends StatelessWidget {
  const TileGroup({super.key, this.title, required this.tiles});
  final String? title;
  final List<GroupTile> tiles;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (title != null) SectionHead(title!, top: 0),
      RowSheet(
        children: [
          for (final t in tiles)
            SheetRow(
              key: t.key,
              icon: t.icon,
              title: t.title,
              titleMaxLines: null,
              subtitle: t.subtitle,
              subtitleColor: t.subtitleColor,
              trailing:
                  t.trailing ??
                  Icon(
                    Icons.chevron_right,
                    size: 22,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
              onTap: t.onTap,
            ),
        ],
      ),
    ],
  );
}

/// Lays out groups in one column on phones and two on wide screens.
class ResponsiveGroups extends StatelessWidget {
  const ResponsiveGroups({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      Widget column(List<Widget> items) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, c) in items.indexed) ...[
            if (i > 0) const SizedBox(height: StageSpace.xl),
            c,
          ],
        ],
      );
      if (constraints.maxWidth < Breakpoints.responsiveGroups) {
        return column(children);
      }
      // Fill the shorter column next; tile groups are weighed by entries.
      final left = <Widget>[], right = <Widget>[];
      var leftWeight = 0, rightWeight = 0;
      for (final child in children) {
        final weight = child is TileGroup ? child.tiles.length + 1 : 3;
        if (leftWeight <= rightWeight) {
          left.add(child);
          leftWeight += weight;
        } else {
          right.add(child);
          rightWeight += weight;
        }
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: column(left)),
          const SizedBox(width: StageSpace.xl),
          Expanded(child: column(right)),
        ],
      );
    },
  );
}

import 'package:flutter/material.dart';

import '../../actions/line_actions.dart' show DeskAction;
import 'kit_menu.dart';

/// The „more“ button of a card, a row or a page. [items] are asked for when
/// the menu opens; one without `run` is greyed out, and destructive ones come
/// last, set apart.
class MoreMenu extends StatelessWidget {
  const MoreMenu({
    super.key,
    required this.tooltip,
    required this.items,
    this.icon = Icons.more_vert_rounded,
  });

  /// Also read out, so it says what of: „Mehr zu Marta“.
  final String tooltip;
  final List<DeskAction> Function() items;
  final IconData icon;

  @override
  Widget build(BuildContext context) => KitMenuButton(
    label: tooltip,
    tooltip: tooltip,
    entries: () => [
      for (final item in items())
        KitMenuEntry(
          item.label,
          item.run,
          mark: Icon(item.icon),
          keys: item.keys,
          chosen: item.checked ? true : null,
          destructive: item.destructive,
        ),
    ],
    child: Icon(
      icon,
      size: 20,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

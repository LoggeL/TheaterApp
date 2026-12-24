import 'package:flutter/material.dart';

import '../kit/kit.dart';

/// Whether a step has been told in the text; tapped, it is, or no longer.
class ToldMark extends StatelessWidget {
  const ToldMark({
    super.key,
    required this.told,
    required this.title,
    required this.onTap,
  });
  final bool told;
  final String title;

  /// Null while there is nothing to tick off.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final mark = Container(
      width: 44,
      height: 44,
      alignment: Alignment.topLeft,
      padding: const EdgeInsets.fromLTRB(9, 10, 0, 0),
      child: DoneMark(told, size: 18, pale: true),
    );
    if (onTap == null) return ExcludeSemantics(child: mark);
    return Tooltip(
      message: told ? 'Erzählt' : 'Als erzählt abhaken',
      excludeFromSemantics: true,
      child: Semantics(
        container: true,
        checked: told,
        label: 'Erzählt: $title',
        onTap: onTap,
        excludeSemantics: true,
        child: InkResponse(
          radius: 18,
          canRequestFocus: false,
          onTap: onTap,
          child: mark,
        ),
      ),
    );
  }
}

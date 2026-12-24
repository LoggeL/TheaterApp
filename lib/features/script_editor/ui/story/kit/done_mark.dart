import 'package:flutter/material.dart';

import '../../../../../app/theme/stage_theme.dart';

/// Whether something is told or done, the same on every page: a green tick,
/// or an open circle. The words are for what is around it.
class DoneMark extends StatelessWidget {
  const DoneMark(this.done, {super.key, this.size = 20, this.pale = false});
  final bool done;
  final double size;

  /// Where many stand side by side and nothing asks for them.
  final bool pale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Icon(
      done ? Icons.check_circle_rounded : Icons.circle_outlined,
      size: size,
      color: done
          ? StageTheme.greenTone.of(theme.brightness)
          : theme.colorScheme.onSurfaceVariant.withValues(
              alpha: pale ? .65 : 1,
            ),
    );
  }
}

/// The same to be ticked, 44 wide and high.
class DoneBox extends StatelessWidget {
  const DoneBox({
    super.key,
    required this.done,
    required this.label,
    required this.onChanged,
  });
  final bool done;

  /// What a screen reader calls it: „Erzählt: Die Panne“.
  final String label;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    checked: done,
    label: label,
    onTap: () => onChanged(!done),
    excludeSemantics: true,
    child: InkResponse(
      radius: 20,
      onTap: () => onChanged(!done),
      child: SizedBox.square(
        dimension: 44,
        child: Center(child: DoneMark(done)),
      ),
    ),
  );
}

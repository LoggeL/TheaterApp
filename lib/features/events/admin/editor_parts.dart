import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../app/theme/stage_tokens.dart';

/// Small parts the editors share on top of `EditorPage`.

/// The label of a required field: its name with a star that is seen, while
/// screen readers say „Pflichtfeld“.
class RequiredLabel extends StatelessWidget {
  const RequiredLabel(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(child: Text(text, overflow: TextOverflow.ellipsis)),
      const Text(' *', semanticsLabel: 'Pflichtfeld'),
    ],
  );
}

/// A setting that opens a picker, as part of a `RowSheet`: a small label
/// with the [value] below it.
class ValueCell extends StatelessWidget {
  const ValueCell({
    super.key,
    required this.label,
    required this.value,
    this.invalid = false,
    this.onTap,
    this.radius = BorderRadius.zero,
  });
  final String label, value;
  final bool invalid;

  /// Without it the value is only shown.
  final VoidCallback? onTap;

  /// Corners of the sheet this cell touches, for its ink.
  final BorderRadius radius;

  /// The corners of the first and the last cell of a sheet.
  static const top = BorderRadius.vertical(
    top: Radius.circular(StageRadius.sheet),
  );
  static const bottom = BorderRadius.vertical(
    bottom: Radius.circular(StageRadius.sheet),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 64),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: StageSpace.l,
          vertical: 10,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: StageText.row.copyWith(
                color: invalid
                    ? StageTheme.redTone.of(theme.brightness)
                    : scheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
    return MergeSemantics(
      child: onTap == null
          ? content
          : Semantics(
              button: true,
              child: InkWell(
                borderRadius: radius,
                onTap: onTap,
                child: content,
              ),
            ),
    );
  }
}

/// A dangerous action at the end of an editor, apart from its fields; goes
/// on a `RowSheet` without leading icons.
class DangerRow extends StatelessWidget {
  const DangerRow({
    super.key,
    required this.label,
    required this.onPressed,
    this.danger = true,
  });
  final String label;
  final VoidCallback? onPressed;

  /// Red; off for the one that takes a dangerous action back.
  final bool danger;
  @override
  Widget build(BuildContext context) => TextButton(
    style: TextButton.styleFrom(
      foregroundColor: danger
          ? StageTheme.redTone.of(Theme.of(context).brightness)
          : null,
      minimumSize: const Size.fromHeight(48),
      padding: const EdgeInsets.symmetric(horizontal: StageSpace.l),
      alignment: AlignmentDirectional.centerStart,
      shape: const RoundedRectangleBorder(borderRadius: StageRadius.sheetAll),
    ),
    onPressed: onPressed,
    child: Text(label),
  );
}

/// The first words of a longer [text], for the value of a collapsed row;
/// [empty] when there is none.
String excerpt(String text, {String empty = 'Keine', int length = 60}) {
  final flat = text.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (flat.isEmpty) return empty;
  if (flat.length <= length) return flat;
  final cut = flat.substring(0, length);
  final space = cut.lastIndexOf(' ');
  return '${space > length ~/ 2 ? cut.substring(0, space) : cut} …';
}

/// Shows how much fits into a field only once it is nearly full, instead of
/// a count below every field.
Widget? nearLimitCounter(
  BuildContext context, {
  required int currentLength,
  required bool isFocused,
  required int? maxLength,
}) => maxLength == null || currentLength < maxLength * .8
    ? null
    : Text(
        '$currentLength/$maxLength',
        semanticsLabel: '$currentLength von $maxLength Zeichen',
      );

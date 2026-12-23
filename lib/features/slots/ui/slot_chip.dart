import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../shared/widgets.dart';
import '../domain/slot_pool.dart';
import 'slot_format.dart';

/// "frei", "2 frei", "voll" or "vorbei".
String slotState(TimeSlot slot, DateTime now) => slot.startedAt(now)
    ? 'vorbei'
    : slot.full
    ? 'voll'
    : slot.capacity == 1
    ? 'frei'
    : '${slot.free} frei';

/// The times of one day side by side, as many in a line as fit.
class SlotChips extends StatelessWidget {
  const SlotChips({
    super.key,
    required this.slots,
    required this.mineId,
    required this.selectedId,
    required this.now,
    required this.onTap,
  });
  final List<TimeSlot> slots;
  final String? mineId, selectedId;
  final DateTime now;
  final ValueChanged<TimeSlot>? onTap;

  /// Room for "10:15" with the state below it, at the normal text size.
  static const double _minWidth = 80;
  static const double _gap = StageSpace.s;

  @override
  Widget build(BuildContext context) {
    final least = MediaQuery.textScalerOf(context).scale(_minWidth);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final perLine = ((width + _gap) / (least + _gap)).floor().clamp(1, 8);
        final each = ((width - _gap * (perLine - 1)) / perLine).floorToDouble();
        return Wrap(
          spacing: _gap,
          runSpacing: _gap,
          children: [
            for (final slot in slots)
              SizedBox(
                width: each,
                child: _SlotChip(
                  slot: slot,
                  state: slot.id == mineId ? 'deine' : slotState(slot, now),
                  mine: slot.id == mineId,
                  available: !slot.startedAt(now) && !slot.full,
                  selected: slot.id == selectedId,
                  onTap: onTap == null ? null : () => onTap!(slot),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _SlotChip extends StatelessWidget {
  const _SlotChip({
    required this.slot,
    required this.state,
    required this.mine,
    required this.available,
    required this.selected,
    required this.onTap,
  });
  final TimeSlot slot;
  final String state;
  final bool mine, available, selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (:fill, foreground: green) = StageTheme.tintedLabel(
      StageTheme.greenTone.of(theme.brightness),
      theme.brightness,
    );
    final (background, foreground, note) = selected
        ? (
            StageTheme.selectedTint(theme.brightness),
            scheme.onSurface,
            scheme.onSurface,
          )
        : mine
        ? (fill, green, green)
        : available
        ? (
            theme.cardTheme.color ?? scheme.surface,
            scheme.onSurface,
            StageTheme.greenTone.of(theme.brightness),
          )
        : (
            Colors.transparent,
            scheme.onSurfaceVariant,
            scheme.onSurfaceVariant,
          );
    final border = selected
        ? BorderSide(color: scheme.primary, width: 1.5)
        : mine
        ? BorderSide(color: green, width: 1.5)
        : BorderSide(color: scheme.outlineVariant);
    return Semantics(
      container: true,
      button: true,
      enabled: onTap != null,
      selected: selected,
      label: [
        '${slotTime(slot)} Uhr',
        if (mine) 'deine Buchung',
        '${slot.booked} von ${slot.capacity} Plätzen belegt',
        if (!mine) state,
      ].join(', '),
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: background,
        shape: RoundedRectangleBorder(
          borderRadius: StageRadius.controlAll,
          side: border,
        ),
        child: InkWell(
          borderRadius: StageRadius.controlAll,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    Fmt.time(slot.startsAt),
                    style: StageText.rowStrong.copyWith(color: foreground),
                  ),
                  Text(state, style: StageText.small.copyWith(color: note)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../../shared/widgets.dart';

/// One slot of the pool being edited.
class DraftSlot {
  const DraftSlot(
    this.start,
    this.end,
    this.capacity, {
    this.id,
    this.booked = 0,
  });

  /// Set for a slot the server knows already.
  final String? id;
  final DateTime start, end;
  final int capacity, booked;
}

/// The slots of a pool day by day; one day at a time lists its slots.
class DraftSlotDays extends StatelessWidget {
  const DraftSlotDays({
    super.key,
    required this.slots,
    required this.openDay,
    required this.onOpen,
    required this.onRemove,
  });

  /// In the order they take place.
  final List<DraftSlot> slots;
  final DateTime? openDay;

  /// The day tapped, or null when it closes again.
  final ValueChanged<DateTime?> onOpen;
  final ValueChanged<DraftSlot>? onRemove;

  static String _summary(List<DraftSlot> slots) {
    final booked = slots.fold(0, (sum, s) => sum + s.booked);
    return [
      '${Fmt.time(slots.first.start)}–${Fmt.time(slots.last.end)}',
      '${slots.length} Zeitfenster',
      if (booked > 0) '$booked gebucht',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final days = <DateTime, List<DraftSlot>>{};
    for (final slot in slots) {
      (days[DateUtils.dateOnly(slot.start)] ??= []).add(slot);
    }
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return RowSheet(
      children: [
        for (final MapEntry(key: day, value: slots) in days.entries) ...[
          SheetRow(
            icon: Icons.calendar_today_outlined,
            title: Fmt.weekdayDate.format(day),
            subtitle: _summary(slots),
            expanded: day == openDay,
            trailing: Icon(
              day == openDay ? Icons.expand_less : Icons.expand_more,
              color: muted,
            ),
            onTap: () => onOpen(day == openDay ? null : day),
          ),
          if (day == openDay)
            for (final slot in slots)
              SheetRow(
                key: ObjectKey(slot),
                leading: const SizedBox(width: SheetRow.leadingSize),
                title: '${Fmt.time(slot.start)}–${Fmt.time(slot.end)}',
                subtitle: slot.booked > 0
                    ? '${slot.booked} von ${slot.capacity} gebucht'
                    : Fmt.count(slot.capacity, 'Platz', 'Plätze'),
                trailing: slot.booked > 0
                    ? const Tooltip(
                        message: 'Gebuchte Zeitfenster bleiben erhalten',
                        child: Icon(Icons.lock_outline),
                      )
                    : IconButton(
                        tooltip: 'Zeitfenster entfernen',
                        onPressed: onRemove == null
                            ? null
                            : () => onRemove!(slot),
                        icon: const Icon(Icons.close),
                      ),
              ),
        ],
      ],
    );
  }
}

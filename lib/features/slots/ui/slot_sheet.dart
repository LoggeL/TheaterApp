import 'package:flutter/material.dart';

import '../../../shared/widgets.dart';
import '../domain/slot_pool.dart';
import 'slot_format.dart';

/// What was chosen in [showSlotSheet].
sealed class SlotChoice {
  const SlotChoice();
}

class SlotAssign extends SlotChoice {
  const SlotAssign();
}

class SlotRemove extends SlotChoice {
  const SlotRemove(this.personId, this.name);
  final int personId;
  final String name;
}

class SlotBook extends SlotChoice {
  const SlotBook();
}

class SlotCancel extends SlotChoice {
  const SlotCancel();
}

/// One time of a pool for those who manage it: who is booked, adding and
/// removing people, and the own booking.
Future<SlotChoice?> showSlotSheet(
  BuildContext context,
  TimeSlot slot, {
  required bool mine,
  required bool canBook,
  required bool hasBooking,
  required bool canCancel,
  required bool canAssign,
}) => showModalBottomSheet<SlotChoice>(
  context: context,
  isScrollControlled: true,
  builder: (context) {
    void choose(SlotChoice choice) => Navigator.pop(context, choice);
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .8,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(
            StageSpace.l,
            0,
            StageSpace.l,
            StageSpace.l,
          ),
          children: [
            Semantics(
              header: true,
              child: WholeText(
                slotLabel(slot),
                style: StageText.section.copyWith(color: scheme.onSurface),
              ),
            ),
            Text(
              '${slot.booked} von ${slot.capacity} '
              '${slot.capacity == 1 ? 'Platz' : 'Plätzen'} belegt',
              style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: StageSpace.m),
            RowSheet(
              children: [
                for (final p in slot.people)
                  SheetRow(
                    icon: Icons.person_outline,
                    title: p.name,
                    trailing: IconButton(
                      tooltip: '${p.name} entfernen',
                      onPressed: () => choose(SlotRemove(p.personId, p.name)),
                      icon: const Icon(Icons.close),
                    ),
                  ),
                if (canAssign)
                  SheetRow(
                    icon: Icons.person_add_alt,
                    title: 'Person zuweisen',
                    onTap: () => choose(const SlotAssign()),
                  ),
                if (slot.people.isEmpty && !canAssign)
                  const SheetRow(
                    icon: Icons.person_off_outlined,
                    title: 'Niemand eingetragen',
                  ),
              ],
            ),
            if (mine && canCancel || canBook) ...[
              const SizedBox(height: StageSpace.m),
              if (mine)
                OutlinedButton(
                  onPressed: () => choose(const SlotCancel()),
                  child: const Text('Freigeben'),
                )
              else
                FilledButton(
                  onPressed: () => choose(const SlotBook()),
                  child: Text(
                    hasBooking ? 'Selbst hierhin umbuchen' : 'Selbst buchen',
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  },
);

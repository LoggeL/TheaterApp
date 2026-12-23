import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/widgets/row_sheet.dart';
import 'slot_pools_screen.dart';

/// Shown on events created from a booked slot instead of the response choice.
class SlotEventNotice extends StatelessWidget {
  const SlotEventNotice({
    super.key,
    required this.controller,
    required this.event,
  });
  final AppController controller;
  final TheaterEvent event;
  @override
  Widget build(BuildContext context) => RowSheet(
    children: [
      SheetRow(
        icon: Icons.edit_calendar_outlined,
        title: 'Über den Terminfinder gebucht',
        titleMaxLines: null,
        subtitle: event.response == 'yes'
            ? 'Du bist für dieses Zeitfenster eingetragen. Umbuchen oder '
                  'freigeben kannst du im Terminfinder.'
            : 'Dieser Termin gilt nur für die gebuchten Personen. '
                  'Änderungen laufen über den Terminfinder.',
      ),
      SheetRow(
        icon: Icons.arrow_forward,
        title: 'Terminfinder öffnen',
        onTap: () => openSlotPool(context, controller, event.slotPoolId!),
      ),
    ],
  );
}

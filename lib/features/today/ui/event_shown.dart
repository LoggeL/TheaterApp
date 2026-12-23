import '../../../core/models.dart';
import '../../../shared/widgets.dart';

/// Everything a row or card shows of [event] or needs to answer it, for
/// [KeptPart]. How many others come is not part of it.
Object eventShown(TheaterEvent event) => (
  (event.id, event.title, event.kind, event.place, event.time),
  (event.startsAt, event.endsAt, event.expectedArrivalAt),
  (event.response, event.declineReason, event.implicitYes, event.autoAccept),
  (event.cancelledAt, event.cancelReason, event.locked, event.slotPoolId),
  event.addressedToMe,
);

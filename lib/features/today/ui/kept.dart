import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../../core/models.dart';

/// Hands out the same widget again while what it shows stays the same.
///
/// The shell passes every change of the controller down to the start page,
/// also those that concern another part or none at all (a preference, the
/// progress of a sync). Flutter leaves out a subtree whose widget is the same
/// instance, so only the parts with something new are built.
class Kept {
  List<Object?>? _shows;
  Widget? _widget;

  /// The widget for [shows], the values it depends on; [build] only runs when
  /// one of them changed. Values are compared with `==`: list the shown
  /// fields rather than models that are parsed anew with every sync.
  Widget call(List<Object?> shows, Widget Function() build) {
    final kept = _widget;
    if (kept != null && listEquals(shows, _shows)) return kept;
    _shows = shows;
    return _widget = build();
  }
}

/// Everything a row or card shows of [event] or needs to answer it, for
/// [Kept]. How many others come is not part of it.
Object eventShown(TheaterEvent event) => (
  (event.id, event.title, event.kind, event.place, event.time),
  (event.startsAt, event.endsAt, event.expectedArrivalAt),
  (event.response, event.declineReason, event.implicitYes, event.autoAccept),
  (event.cancelledAt, event.cancelReason, event.locked, event.slotPoolId),
  event.addressedToMe,
);

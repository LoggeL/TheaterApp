import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../domain/implicit_attendance.dart';
import 'event_details_api.dart';

/// The invitees of an event by response, as every place of the
/// Probenleitung counts and lists them.
class ResponseGroups {
  const ResponseGroups._(this._groups, this.automatic, this._arrivals);

  /// The invitees of [event], from [details] where the server sent them and
  /// computed on the device otherwise. The snapshot stays the source of the
  /// answers: it is refreshed far more often than the details, which could
  /// show a stale one.
  factory ResponseGroups.of(
    AppController controller,
    TheaterEvent event, {
    EventDetails? details,
  }) {
    final responses = readJsonMap(controller.memberAttendanceByEvent[event.id]);
    final arrivals = readJsonMap(controller.arrivalsByEvent[event.id]);
    final invited = details?.invitedIds?.toSet();
    final ensembles = invited == null
        ? controller.ensemblesOf(event.productionIds)
        : const <List<int>>[];
    // Auto-accepted events: who has not answered attends implicitly, unless
    // an absence covers the day (then they count as declined).
    final implicit = implicitAttendees(controller, event), automatic = <int>{};
    final groups = {for (final s in statuses) s: <TheaterMember>[]};
    for (final m in controller.members) {
      if (!m.active) continue;
      final isInvited =
          invited?.contains(m.id) ??
          m.inAudience(event.roleIds, event.personIds, ensembles);
      if (!isInvited) continue;
      final status = textValue(responses['${m.id}'], 'open');
      if (status != 'open' && groups.containsKey(status)) {
        groups[status]!.add(m);
      } else if (!event.autoAccept) {
        groups['open']!.add(m);
      } else if (implicit.contains(m.id)) {
        groups['yes']!.add(m);
        automatic.add(m.id);
      } else {
        groups['no']!.add(m);
      }
    }
    final names = {
      for (final people in groups.values)
        for (final m in people) m.id: m.name.toLowerCase(),
    };
    int byName(TheaterMember a, TheaterMember b) =>
        names[a.id]!.compareTo(names[b.id]!);
    for (final people in groups.values) {
      people.sort(byName);
    }
    final times = {
      for (final m in groups['late']!)
        m.id: dateValue(arrivals['${m.id}'])?.toLocal(),
    };
    // Late arrivals in the order they will turn up, unknown times last.
    groups['late']!.sort((a, b) {
      final x = times[a.id], y = times[b.id];
      if (x == null || y == null) {
        return x == y ? byName(a, b) : (x == null ? 1 : -1);
      }
      final order = x.compareTo(y);
      return order == 0 ? byName(a, b) : order;
    });
    return ResponseGroups._(groups, automatic, times);
  }

  static const statuses = ['yes', 'late', 'no', 'open'];

  final Map<String, List<TheaterMember>> _groups;
  final Map<int, DateTime?> _arrivals;

  /// Those of "yes" who attend implicitly (auto-accepted events).
  final Set<int> automatic;

  List<TheaterMember> operator [](String status) => _groups[status]!;
  int count(String status) => _groups[status]!.length;
  int get total => _groups.values.fold(0, (sum, people) => sum + people.length);

  /// When someone who comes later will arrive, if they said so.
  DateTime? arrivalOf(int memberId) => _arrivals[memberId];
}

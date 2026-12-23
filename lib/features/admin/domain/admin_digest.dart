import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../casting/domain/casting.dart';
import '../../events/domain/event_dates.dart';
import '../../events/domain/event_selectors.dart';
import '../../rehearsal/data/response_groups.dart';
import '../../slots/domain/slot_pool.dart';

/// Event kinds whose scenes are planned in advance.
const _scenePlanningKinds = {'rehearsal', 'dress'};

/// Whether [event] is a rehearsal linked to a production, i.e. one whose
/// scenes are planned.
bool plansScenes(TheaterEvent event) =>
    _scenePlanningKinds.contains(event.kind) &&
    (event.productionId?.isNotEmpty ?? false);

/// The first of [upcoming] that is a rehearsal linked to a production, i.e.
/// the event "Szenen planen" prepares; null when there is none.
TheaterEvent? nextScenePlanningEvent(Iterable<TheaterEvent> upcoming) =>
    upcoming.where(plansScenes).firstOrNull;

/// How close the next event is: this decides what its card offers first.
enum EventPhase { ahead, today, running }

/// What is waiting for the leaders, in the order it is listed.
enum AdminTaskKind {
  registrations,
  attendance,
  responses,
  scenes,
  slots,
  poll,
  casting,
}

/// One line of "Zu erledigen".
class AdminTask {
  const AdminTask(
    this.kind, {
    this.count = 0,
    this.event,
    this.pool,
    this.poll,
    this.production,
    this.scenesMissing = false,
  });
  final AdminTaskKind kind;

  /// People or roles it is about.
  final int count;
  final TheaterEvent? event;
  final SlotPool? pool;
  final Poll? poll;
  final ProductionCast? production;

  /// For [AdminTaskKind.responses]: the scenes are not planned either. One
  /// line per event says both.
  final bool scenesMissing;
}

/// What the hub shows, picked once per change of the data so that the screen
/// only lays it out. Everything comes from the snapshot: no extra requests.
class AdminDigest {
  const AdminDigest._({
    required this.next,
    required this.phase,
    required this.groups,
    required this.rehearsal,
    required this.tasks,
    required this.upcomingCount,
    required this.openPools,
    required this.withoutSlot,
    required this.openPolls,
    required this.activePeople,
  });

  /// From this long before the start on, recording who is there comes first.
  static const attendanceLead = Duration(hours: 3);

  /// Open answers and unplanned scenes are only named for this near future.
  static const taskWindow = Duration(days: 7);

  /// The server adopts the commitments this long after the end if nobody
  /// recorded anything.
  static const autoCheckin = Duration(hours: 24);

  /// Polls are named once their deadline is this close.
  static const pollWindow = Duration(hours: 48);

  /// The next event that takes place, without booked time slots, and its
  /// invitees by response.
  final TheaterEvent? next;
  final EventPhase phase;
  final ResponseGroups? groups;

  /// The rehearsal "Szenen planen" prepares.
  final TheaterEvent? rehearsal;
  final List<AdminTask> tasks;
  final int upcomingCount, openPools, withoutSlot, openPolls, activePeople;

  static final _cache = Expando<_CachedDigest>('adminDigest');

  factory AdminDigest.of(AppController controller) {
    final now = controller.now;
    final cached = _cache[controller];
    if (cached != null && cached.matches(controller, now)) return cached.digest;

    final local = now.toLocal();
    // Texts such as "morgen" hold until midnight at most.
    var validUntil = DateTime(local.year, local.month, local.day + 1);
    void consider(DateTime? time) {
      if (time != null && time.isAfter(now) && time.isBefore(validUntil)) {
        validUntil = time;
      }
    }

    final tasks = <AdminTask>[];
    final registrations = controller.openRegistrationCount;
    if (registrations > 0) {
      tasks.add(AdminTask(AdminTaskKind.registrations, count: registrations));
    }

    for (final e in controller.events) {
      final start = e.startsAt, end = e.endsAt ?? start;
      if (start == null || end == null || e.cancelled) continue;
      consider(start);
      consider(start.subtract(attendanceLead));
      consider(start.subtract(taskWindow));
      consider(end);
      consider(end.add(autoCheckin));
      if (eventIsPast(e, now) &&
          end.add(autoCheckin).isAfter(now) &&
          !e.fromSlotPool &&
          e.kind != 'social' &&
          !_recorded(controller, e)) {
        tasks.add(AdminTask(AdminTaskKind.attendance, event: e));
      }
    }

    final upcoming = [
      for (final e in upcomingEvents(controller, now))
        if (!e.fromSlotPool && !e.cancelled) e,
    ];
    final next = upcoming.firstOrNull;
    final rehearsal = nextScenePlanningEvent(upcoming);
    final soon = now.add(taskWindow);
    bool isSoon(TheaterEvent e) =>
        e.startsAt != null && !e.startsAt!.isAfter(soon);
    final unplanned =
        rehearsal != null && rehearsal.sceneIds.isEmpty && isSoon(rehearsal);
    final nextGroups = next == null
        ? null
        : ResponseGroups.of(controller, next);
    var scenesNamed = false;
    for (final e in upcoming) {
      if (!isSoon(e) || e.autoAccept || !controller.canRespondTo(e)) continue;
      final groups = identical(e, next)
          ? nextGroups!
          : ResponseGroups.of(controller, e);
      final open = groups.count('open');
      if (open == 0) continue;
      final both = unplanned && identical(e, rehearsal);
      scenesNamed = scenesNamed || both;
      tasks.add(
        AdminTask(
          AdminTaskKind.responses,
          count: open,
          event: e,
          scenesMissing: both,
        ),
      );
    }
    if (unplanned && !scenesNamed) {
      tasks.add(AdminTask(AdminTaskKind.scenes, event: rehearsal));
    }

    var openPools = 0, withoutSlot = 0;
    for (final pool in slotPoolsOf(controller)) {
      if (pool.closed || pool.finishedAt(now)) continue;
      openPools++;
      for (final slot in pool.slots) {
        consider(slot.startsAt);
      }
      final missing = _withoutSlot(controller, pool);
      withoutSlot += missing;
      if (missing > 0) {
        tasks.add(AdminTask(AdminTaskKind.slots, count: missing, pool: pool));
      }
    }

    var openPolls = 0;
    for (final poll in controller.polls) {
      final closesAt = poll.closesAt;
      consider(closesAt);
      consider(closesAt?.subtract(pollWindow));
      if (poll.isClosedAt(now)) continue;
      openPolls++;
      final eligible = poll.eligibleCount, votes = poll.eligibleVotes;
      if (closesAt == null ||
          closesAt.isAfter(now.add(pollWindow)) ||
          eligible == null ||
          votes == null ||
          votes >= eligible) {
        continue;
      }
      tasks.add(
        AdminTask(AdminTaskKind.poll, count: eligible - votes, poll: poll),
      );
    }

    final active = {
      for (final p in controller.activeProductions)
        // Nobody is cast while the play is still being written.
        if (!p.scriptDraft) p.id,
    };
    for (final record in controller.productionRecords) {
      if (!active.contains(record['id'])) continue;
      final cast = ProductionCast.fromRecord(record);
      final open = cast.roles.length - cast.castCount;
      if (open > 0) {
        tasks.add(
          AdminTask(AdminTaskKind.casting, count: open, production: cast),
        );
      }
    }

    final digest = AdminDigest._(
      next: next,
      phase: next == null ? EventPhase.ahead : _phaseOf(next, now),
      groups: nextGroups,
      rehearsal: rehearsal,
      // Listed by kind; within one kind the order above stays.
      tasks: List.unmodifiable([
        for (final kind in AdminTaskKind.values)
          for (final task in tasks)
            if (task.kind == kind) task,
      ]),
      upcomingCount: upcoming.length,
      openPools: openPools,
      withoutSlot: withoutSlot,
      openPolls: openPolls,
      activePeople: controller.members.where((m) => m.active).length,
    );
    _cache[controller] = _CachedDigest(
      version: controller.dataVersion,
      outboxLength: controller.outbox.length,
      userId: controller.user?.id,
      validFrom: now,
      validUntil: validUntil,
      digest: digest,
    );
    return digest;
  }

  static EventPhase _phaseOf(TheaterEvent event, DateTime now) {
    final start = event.startsAt;
    if (start == null) return EventPhase.ahead;
    if (eventIsRunning(event, now)) return EventPhase.running;
    return start.subtract(attendanceLead).isAfter(now)
        ? EventPhase.ahead
        : EventPhase.today;
  }

  static bool _recorded(AppController controller, TheaterEvent event) =>
      readJsonMap(
        controller.checkinsByEvent[event.id],
      ).values.any((present) => present != null);

  /// Invited active people who have not booked a slot of [pool] yet, as its
  /// page counts them.
  static int _withoutSlot(AppController controller, SlotPool pool) {
    final booked = {
      for (final slot in pool.slots)
        for (final person in slot.people) person.personId,
    };
    final ensembles = controller.ensemblesOf(pool.productionIds);
    return controller.members
        .where(
          (m) =>
              m.active &&
              !booked.contains(m.id) &&
              m.inAudience(pool.roleIds, pool.personIds, ensembles),
        )
        .length;
  }
}

class _CachedDigest {
  const _CachedDigest({
    required this.version,
    required this.outboxLength,
    required this.userId,
    required this.validFrom,
    required this.validUntil,
    required this.digest,
  });
  final int version, outboxLength;
  final String? userId;
  final DateTime validFrom, validUntil;
  final AdminDigest digest;

  bool matches(AppController controller, DateTime now) =>
      version == controller.dataVersion &&
      outboxLength == controller.outbox.length &&
      userId == controller.user?.id &&
      !now.isBefore(validFrom) &&
      now.isBefore(validUntil);
}

import '../../../../core/app_controller.dart';
import '../../../../shared/widgets.dart';
import '../../../polls/ui/widgets/poll_list.dart';
import '../../../slots/domain/slot_pool.dart';
import '../../../slots/ui/slot_format.dart';
import 'message_list.dart';

/// Where a Terminfinder the member is invited to stands.
enum SlotState { waiting, booked, full, closed }

/// One Terminfinder as the Post tab shows it.
class SlotEntry {
  SlotEntry._(this.pool, DateTime now)
    : state = pool.myBooking != null
          ? SlotState.booked
          : pool.closed || pool.finishedAt(now)
          ? SlotState.closed
          : pool.hasFreeSlotAt(now)
          ? SlotState.waiting
          : SlotState.full;

  final SlotPool pool;
  final SlotState state;

  late final String info = switch (state) {
    SlotState.waiting => slotPoolRange(pool),
    SlotState.booked => switch (pool.mySlot) {
      final slot? => 'Deine Zeit: ${slotLabel(slot)}',
      null => 'Zeit gewählt',
    },
    SlotState.full => 'Zurzeit ist jede Zeit vergeben',
    SlotState.closed => 'Beendet',
  };
}

/// Something the member still has to answer, whatever kind it is.
class PostTask {
  PostTask.form(MessageEntry entry)
    : this._(entry, entry.id, entry.formTitle, 'Formular', entry.formDeadline);
  PostTask.poll(PollEntry entry)
    : this._(
        entry,
        entry.poll.id,
        entry.poll.title,
        'Abstimmung',
        entry.deadline,
      );
  PostTask.slot(SlotEntry entry)
    : this._(
        entry,
        entry.pool.id,
        entry.pool.title,
        'Terminfinder',
        entry.info,
      );
  PostTask._(this.entry, this.id, this.title, String kind, String detail)
    : info = detail.isEmpty ? kind : '$kind · $detail';

  /// The [MessageEntry], [PollEntry] or [SlotEntry] behind it.
  final Object entry;
  final String id, title, info;

  DateTime? _due(DateTime now) => switch (entry) {
    final MessageEntry form => form.formClosesAt,
    final PollEntry poll => poll.poll.closesAt,
    final SlotEntry slot =>
      slot.pool.slots
          .where((s) => !s.startedAt(now) && !s.full)
          .firstOrNull
          ?.startsAt,
    _ => null,
  };
}

/// Everything the Post tab shows, derived once per data state and until a
/// poll, a time to choose or the day ends.
class PostDigest {
  PostDigest._(this.messages, this.polls, this._pools, this._until, this._now);

  factory PostDigest.of(AppController controller) {
    final messages = MessageDigest.of(controller);
    final polls = PollDigest.of(controller);
    final pools = slotPoolsOf(controller);
    final now = controller.now;
    final known = _digests[controller];
    if (known != null &&
        identical(known.messages, messages) &&
        identical(known.polls, polls) &&
        identical(known._pools, pools) &&
        (known._until == null || now.isBefore(known._until))) {
      return known;
    }
    DateTime? until;
    final invited = [
      for (final pool in pools)
        if (invitedToSlotPool(controller, pool)) pool,
    ];
    for (final slot in invited.expand((pool) => pool.slots)) {
      if (!slot.startedAt(now) &&
          (until == null || slot.startsAt.isBefore(until))) {
        until = slot.startsAt;
      }
    }
    return _digests[controller] = PostDigest._(
      messages,
      polls,
      pools,
      until,
      now,
    ).._add(invited);
  }

  static final _digests = Expando<PostDigest>('postDigest');

  final MessageDigest messages;
  final PollDigest polls;
  final List<SlotPool> _pools;
  final DateTime? _until;
  final DateTime _now;

  /// Terminfinder that wait for a choice, and all others the member is
  /// invited to.
  final slotsWaiting = <SlotEntry>[], slotsDone = <SlotEntry>[];

  void _add(List<SlotPool> invited) {
    for (final pool in invited) {
      final entry = SlotEntry._(pool, _now);
      (entry.state == SlotState.waiting ? slotsWaiting : slotsDone).add(entry);
    }
  }

  bool get hasSlots => slotsWaiting.isNotEmpty || slotsDone.isNotEmpty;
  bool get isEmpty => tasks.isEmpty && messages.entries.isEmpty;

  /// What waits for an answer, the nearest deadline first and what has none
  /// at the end.
  late final List<PostTask> tasks = () {
    final due = [
      for (final task in [
        ...messages.formsOpen.map(PostTask.form),
        ...polls.waiting.map(PostTask.poll),
        ...slotsWaiting.map(PostTask.slot),
      ])
        (task: task, at: task._due(_now)),
    ];
    final dated = due.where((t) => t.at != null).toList()
      ..sort((a, b) => a.at!.compareTo(b.at!));
    return [
      for (final t in dated) t.task,
      for (final t in due)
        if (t.at == null) t.task,
    ];
  }();

  /// "2 zu beantworten · 1 ungelesen" below the title.
  late final String summary = switch ((tasks.length, messages.unread)) {
    (0, 0) => 'Nachrichten der Theaterleitung',
    (0, final unread) => Fmt.count(
      unread,
      'ungelesene Mitteilung',
      'ungelesene Mitteilungen',
    ),
    (final tasks, 0) => '$tasks zu beantworten',
    (final tasks, final unread) => '$tasks zu beantworten · $unread ungelesen',
  };
}

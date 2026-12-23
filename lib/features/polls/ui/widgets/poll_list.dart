import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../core/app_controller.dart';
import '../../../../core/models.dart';
import '../../../../shared/navigation.dart';
import '../../../../shared/widgets.dart';
import '../../domain/poll_selectors.dart';
import '../poll_detail_screen.dart';

/// Where a poll stands for the member.
enum PollState { waiting, voted, forOthers, closed }

/// One poll as the lists show it.
class PollEntry {
  PollEntry._(AppController controller, this.poll, this._now)
    : state = poll.isClosedAt(_now)
          ? PollState.closed
          : poll.hasVoted
          ? PollState.voted
          : pollAddressesUser(controller, poll)
          ? PollState.waiting
          : PollState.forOthers;

  final DateTime _now;
  final Poll poll;
  final PollState state;

  /// "bis heute, 18:00", "bis Mi. 30. Dez., 18:00"; empty without a deadline
  /// and once the poll has ended.
  late final String deadline = switch (poll.closesAt?.toLocal()) {
    final end? when state != PollState.closed => 'bis ${_day(end)}',
    _ => '',
  };

  late final String info = [
    poll.privacyLabel,
    poll.voteCountLabel,
    if (deadline.isNotEmpty) deadline,
  ].join(' · ');

  String _day(DateTime end) {
    final today = _now.toLocal();
    final days = DateTime.utc(
      end.year,
      end.month,
      end.day,
    ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
    final day = switch (days) {
      0 => 'heute',
      1 => 'morgen',
      _ => Fmt.shortDate.format(end),
    };
    return '$day, ${Fmt.time(end)}';
  }
}

/// The member's polls by what they ask for, derived once per data state and
/// until the next deadline passes.
class PollDigest {
  PollDigest._(this._user, this._version, this._from, this._until);

  factory PollDigest.of(AppController controller) {
    final now = controller.now;
    final known = _digests[controller];
    if (known != null &&
        known._version == controller.dataVersion &&
        identical(known._user, controller.user) &&
        !now.isBefore(known._from) &&
        now.isBefore(known._until)) {
      return known;
    }
    final today = now.toLocal();
    var until = DateTime(today.year, today.month, today.day + 1);
    for (final poll in controller.polls) {
      final end = poll.closesAt;
      if (end != null && end.isAfter(now) && end.isBefore(until)) until = end;
    }
    final digest = PollDigest._(
      controller.user,
      controller.dataVersion,
      now,
      until,
    );
    for (final poll in controller.polls) {
      final entry = PollEntry._(controller, poll, now);
      (switch (entry.state) {
        PollState.waiting => digest.waiting,
        PollState.voted || PollState.forOthers => digest.running,
        PollState.closed => digest.closed,
      }).add(entry);
    }
    digest.waiting.sort(_byDeadline);
    digest.running.sort(_byDeadline);
    return _digests[controller] = digest;
  }

  static final _digests = Expando<PollDigest>('pollDigest');

  static int _byDeadline(PollEntry a, PollEntry b) {
    final x = a.poll.closesAt, y = b.poll.closesAt;
    if (x == null || y == null) return x == null ? (y == null ? 0 : 1) : -1;
    return x.compareTo(y);
  }

  final AppUser? _user;
  final int _version;
  final DateTime _from, _until;

  /// Open polls the member still has to answer, the most urgent first.
  final waiting = <PollEntry>[];

  /// Open polls that are answered or meant for others.
  final running = <PollEntry>[];
  final closed = <PollEntry>[];

  /// [waiting] before [running].
  late final List<PollEntry> open = [...waiting, ...running];

  bool get isEmpty => waiting.isEmpty && running.isEmpty && closed.isEmpty;
}

/// One poll in a list: the question, how it runs and where the member stands.
class PollRow extends StatelessWidget {
  const PollRow({super.key, required this.controller, required this.entry});
  final AppController controller;
  final PollEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final quiet = scheme.onSurfaceVariant;
    final voted = entry.poll.hasVoted;
    final green = StageTheme.accentText(StageTheme.green, theme.brightness);
    final (state, icon, color) = switch (entry.state) {
      PollState.waiting => (
        'Noch nicht abgestimmt',
        Icons.how_to_vote_outlined,
        scheme.primary,
      ),
      PollState.voted => ('Abgestimmt', Icons.check, green),
      PollState.forOthers => ('Nicht an dich', Icons.poll_outlined, quiet),
      PollState.closed => (
        voted ? 'Abgestimmt' : null,
        Icons.poll_outlined,
        voted ? green : quiet,
      ),
    };
    return SheetRow(
      icon: icon,
      iconColor: entry.state == PollState.closed ? quiet : color,
      title: entry.poll.title,
      titleMaxLines: 3,
      strong: entry.state == PollState.waiting,
      subtitleWidget: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(entry.info, style: StageText.note.copyWith(color: quiet)),
          if (state != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(state, style: StageText.small.copyWith(color: color)),
            ),
        ],
      ),
      onTap: () => openPage(
        context,
        PollDetailScreen(controller: controller, pollId: entry.poll.id),
      ),
    );
  }
}

/// The slivers of one group of polls: a heading and a lazily built sheet.
List<Widget> pollSectionSlivers(
  AppController controller,
  String title,
  List<PollEntry> entries, {
  required double margin,
  double top = StageSpace.xl,
}) => [
  if (entries.isNotEmpty) ...[
    SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: margin),
      sliver: SliverToBoxAdapter(child: SectionHead(title, top: top)),
    ),
    SliverRowSheet.builder(
      padding: EdgeInsets.symmetric(horizontal: margin),
      itemCount: entries.length,
      itemBuilder: (context, i) => PollRow(
        key: ValueKey('poll-${entries[i].poll.id}'),
        controller: controller,
        entry: entries[i],
      ),
    ),
  ],
];

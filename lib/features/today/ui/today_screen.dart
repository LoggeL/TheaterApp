import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/platform/pwa_install_card.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/layout/breakpoints.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../events/events.dart';
import '../../messages/ui/messages_screen.dart';
import '../../messages/ui/post_filter.dart';
import '../../polls/ui/polls_screen.dart';
import '../../scripts/domain/scene_numbers.dart';
import '../../scripts/ui/production_card.dart';
import '../../slots/ui/slot_format.dart';
import '../domain/today_digest.dart';
import 'event_shown.dart';
import 'next_event_card.dart';
import 'today_tasks.dart';

/// The start page: the next event with its answer, then only what waits for
/// the person, then the events after it.
///
/// It builds with every change of the controller but hands out the same
/// widgets for all parts whose content stayed the same, see [Kept].
class TodayScreen extends StatefulWidget {
  const TodayScreen({
    super.key,
    required this.controller,
    required this.onPlan,
    required this.onScripts,
    this.onMessages,
    this.onForms,
    this.onPolls,
  });
  final AppController controller;
  final VoidCallback onPlan, onScripts;

  /// Switches to the messages tab; without it the list opens as a page.
  final VoidCallback? onMessages;

  /// Switches to the open forms in the messages tab; without it the list
  /// opens as a page.
  final VoidCallback? onForms;

  /// Switches to the polls in the messages tab; without it the list opens
  /// as a page.
  final VoidCallback? onPolls;

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  final _header = KeptPart(),
      _top = KeptPart(),
      _tasks = KeptPart(),
      _later = KeptPart();
  final _page = KeptPart();
  Widget? _shown;

  /// A multiple-choice poll voted in from here. It stays for further ticks
  /// until the person is done with it.
  String? _pinnedPoll;

  /// Runs out when the digest does, so that the page turns with the day and
  /// with every event that begins or ends.
  Timer? _expiry;
  late final AppLifecycleListener _lifecycle;
  DateTime? _validUntil;

  AppController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    // Timers stand still while the device sleeps.
    _lifecycle = AppLifecycleListener(
      onResume: () {
        final until = _validUntil;
        if (until != null && !_controller.now.isBefore(until)) setState(() {});
      },
    );
  }

  @override
  void dispose() {
    _expiry?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  void _expireAt(DateTime until, DateTime now) {
    _expiry?.cancel();
    final left = until.difference(now) + const Duration(seconds: 1);
    _expiry = Timer(left.isNegative ? const Duration(seconds: 1) : left, () {
      if (mounted) setState(() {});
    });
  }

  void _openMessages() => widget.onMessages != null
      ? widget.onMessages!()
      : openPage(context, MessagesScreen(controller: _controller));

  void _openForms() => widget.onForms != null
      ? widget.onForms!()
      : openPage(
          context,
          MessagesScreen(controller: _controller, filter: PostFilter.forms),
        );

  void _openPolls() => widget.onPolls != null
      ? widget.onPolls!()
      : openPage(context, PollsScreen(controller: _controller));

  @override
  Widget build(BuildContext context) {
    // Also builds when the page is shown again: reading on in a script moves
    // the place without a notification.
    final visible = TickerMode.valuesOf(context).enabled;
    final shown = _shown;
    if (!visible && shown != null) {
      _expiry?.cancel();
      return shown;
    }
    final now = _controller.now;
    final digest = TodayDigest.from(_controller);
    _validUntil = digest.validUntil;
    _expireAt(digest.validUntil, now);

    final day = now.toLocal();
    final name = _controller.user?.firstName ?? '';
    final header = _header([
      name,
    ], () => StageHeader(name.isEmpty ? 'Hallo.' : 'Hallo, $name.'));
    final date = Fmt.weekdayDate.format(day);

    // On a new device there is nothing to show before the first sync.
    if (_controller.lastSync == null && !_controller.isDemo) {
      final error = _controller.error;
      final waiting =
          _controller.firstSyncPending.value ||
          _controller.isRefreshing ||
          _controller.busy;
      if (error != null || waiting) {
        return _shown = _page(
          [header, date, error],
          () => _layout(
            header,
            date,
            top: error == null
                ? const LoadingRows()
                : LoadError(
                    message: error,
                    onRetry: () =>
                        refreshWithFeedback(this.context, _controller),
                  ),
          ),
        );
      }
    }

    final top = _topPart(digest);
    final tasks = _taskPart(digest);
    final later = digest.laterEvents.isEmpty
        ? null
        : _later(
            [
              digest.validUntil,
              for (final e in digest.laterEvents) eventShown(e),
            ],
            () => _Upcoming(
              events: digest.laterEvents,
              controller: _controller,
              onPlan: () => widget.onPlan(),
            ),
          );
    final install = !_controller.isDemo;
    return _shown = _page(
      [header, date, top, tasks, later, install],
      () => _layout(
        header,
        date,
        top: top,
        tasks: tasks,
        later: later,
        install: install,
      ),
    );
  }

  /// The next event, above it one that is called off at short notice.
  Widget _topPart(TodayDigest digest) {
    final next = digest.next, off = digest.calledOff;
    final production = digest.scriptProduction;
    final label = production == null ? null : _scriptLabel(digest, production);
    final waiting =
        next != null &&
        _controller.isOffline &&
        _controller.responsePending(next.id);
    final archive =
        production == null && _controller.archivedProductions.isNotEmpty;
    return _top(
      [
        digest.validUntil,
        next == null ? null : eventShown(next),
        off == null ? null : eventShown(off),
        digest.nextOpen,
        waiting,
        production?.id,
        production?.title,
        digest.scriptSceneId,
        label,
        archive,
      ],
      () => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (off != null) ...[
            NoticeBar(
              '${relativeDay(off.startsAt!, digest.now)} fällt aus: '
              '${off.title}',
              detail: off.cancelReason.isEmpty ? null : off.cancelReason,
              icon: Icons.event_busy_outlined,
              tone: NoticeTone.error,
              onTap: () => openEvent(context, _controller, off.id),
            ),
            const SizedBox(height: StageSpace.m),
          ],
          if (next != null)
            NextEventCard(
              event: next,
              controller: _controller,
              now: digest.now,
              open: digest.nextOpen,
              waiting: waiting,
              scriptLabel: label,
              onScript: () => _openScript(digest),
            )
          else ...[
            const EmptyRow(
              'Kein Termin geplant.',
              icon: Icons.event_available_outlined,
            ),
            if (production != null)
              RowSheet(
                children: [
                  SheetRow(
                    icon: Icons.menu_book_outlined,
                    title: production.title,
                    subtitle: label,
                    onTap: () => _openScript(digest),
                  ),
                ],
              )
            else if (archive)
              RowSheet(
                children: [
                  SheetRow(
                    icon: Icons.menu_book_outlined,
                    title: 'Drehbücher',
                    subtitle: 'Ältere Stücke nachlesen',
                    onTap: () => widget.onScripts(),
                  ),
                ],
              ),
          ],
        ],
      ),
    );
  }

  /// What the way into the script says: the scenes to rehearse, else where
  /// the person stopped reading.
  String _scriptLabel(TodayDigest digest, Production production) {
    final scenes = scenesLabel(
      _controller.scripts[production.id],
      digest.scriptEvent?.sceneIds ?? const [],
      numbers: production.sceneNumbers,
    );
    if (scenes != null) return 'Drehbuch · $scenes';
    final label = readLabel(
      _controller,
      production.id,
      unread: 'Drehbuch öffnen',
    );
    // The play of the event itself, or a list row with the play as title.
    return digest.scriptEvent != null || digest.next == null
        ? label
        : '$label · ${production.title}';
  }

  Future<void> _openScript(TodayDigest digest) => openScript(
    context,
    _controller,
    digest.scriptProduction!.id,
    sceneId: digest.scriptSceneId,
  );

  Widget _taskPart(TodayDigest digest) {
    final pinned = _pinnedPoll == null
        ? null
        : _controller.polls
              .where(
                (p) =>
                    p.id == _pinnedPoll &&
                    p.allowMultiple &&
                    !p.isClosedAt(digest.now),
              )
              .firstOrNull;
    final poll = pinned ?? digest.pollsToVote.firstOrNull;
    final polls =
        digest.pollsToVote.length +
        (pinned != null && !digest.pollsToVote.any((p) => p.id == pinned.id)
            ? 1
            : 0);
    final queued =
        poll != null &&
        poll.allowMultiple &&
        _controller.outbox.any(
          (action) =>
              !action.failed &&
              action.payload['action'] == 'poll.vote' &&
              action.payload['pollId'] == poll.id,
        );
    return _tasks(
      [
        digest.validUntil,
        for (final e in digest.openResponses) eventShown(e),
        digest.moreOpenResponses,
        for (final m in digest.unread) (m['id'], m['title'], m['body']),
        for (final m in digest.openForms) (m['id'], TodayTasks.formTitle(m)),
        for (final p in digest.slotPools) (p.id, p.title, slotPoolRange(p)),
        digest.registrations,
        polls,
        queued,
        if (poll != null) ...[
          (poll.id, poll.title, poll.closesAt, poll.privacyLabel),
          (poll.allowMultiple, poll.hasVoted),
          for (final o in poll.options)
            (o.id, o.label, o.votes, poll.selectedOptionIds.contains(o.id)),
        ],
      ],
      () => TodayTasks(
        digest: digest,
        poll: poll,
        polls: polls,
        pollQueued: queued,
        controller: _controller,
        onPlan: () => widget.onPlan(),
        onMessages: _openMessages,
        onForms: _openForms,
        onPolls: _openPolls,
        onMultiVote: (id) => setState(() => _pinnedPoll = id),
        onPollDone: () => setState(() => _pinnedPoll = null),
      ),
    );
  }

  /// The parts below each other; in wide windows the events on the left and
  /// the tasks beside them.
  Widget _layout(
    Widget header,
    String date, {
    required Widget top,
    Widget? tasks,
    Widget? later,
    bool install = false,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final wide =
          tasks != null &&
          width >= Breakpoints.todayTwoColumn &&
          MediaQuery.textScalerOf(context).scale(20) <= 27;
      final maxWidth = wide ? Breakpoints.wideWidth : Breakpoints.readableWidth;
      final side = math.max(
        StageSpace.pageForWidth(width),
        (width - maxWidth) / 2,
      );
      final events = [top, ?later];
      final rest = [?tasks, if (install) const PwaInstallCard(homeHint: true)];
      return StagePage(
        header: header,
        side: side,
        child: RefreshIndicator(
          onRefresh: () => refreshWithFeedback(context, _controller),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(side, 0, side, StageSpace.xxl),
            children: [
              StageSubtitle(date),
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 6,
                      child: Column(
                        key: const ValueKey('today-primary-column'),
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: events,
                      ),
                    ),
                    const SizedBox(width: StageSpace.xl),
                    Expanded(
                      flex: 5,
                      child: Column(
                        key: const ValueKey('today-secondary-column'),
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: rest,
                      ),
                    ),
                  ],
                )
              else ...[
                top,
                if (tasks != null) const SizedBox(height: StageSpace.xl),
                ...rest,
                ?later,
              ],
            ],
          ),
        ),
      );
    },
  );
}

/// "Demnächst": the events after the next one.
class _Upcoming extends StatefulWidget {
  const _Upcoming({
    required this.events,
    required this.controller,
    required this.onPlan,
  });
  final List<TheaterEvent> events;
  final AppController controller;
  final VoidCallback onPlan;
  @override
  State<_Upcoming> createState() => _UpcomingState();
}

class _UpcomingState extends State<_Upcoming> {
  String? _answering;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionHead('Demnächst', action: 'Alle Termine', onAction: widget.onPlan),
      RowSheet(
        children: [
          for (final event in widget.events)
            EventRow(
              key: ValueKey('today-later-${event.id}'),
              event: event,
              controller: widget.controller,
              answering: event.id == _answering,
              onAnswer: () => setState(() => _answering = event.id),
            ),
        ],
      ),
    ],
  );
}

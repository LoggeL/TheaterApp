import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../accounts/ui/accounts_admin_screen.dart';
import '../../events/events.dart';
import '../../forms/ui/form_response_screen.dart';
import '../../messages/ui/message_detail_screen.dart';
import '../../slots/ui/slot_format.dart';
import '../../slots/ui/slot_pools_screen.dart';
import '../domain/today_digest.dart';
import 'poll_task.dart';

/// "Zu erledigen": everything besides the next event that waits for the
/// person, on one sheet. Events come one row each, everything else one row
/// per kind; a kind with a single item leads straight to it.
///
/// One item at a time is open to be answered in place: at first the topmost,
/// after an answer the next one.
class TodayTasks extends StatefulWidget {
  const TodayTasks({
    super.key,
    required this.digest,
    required this.poll,
    required this.polls,
    required this.pollQueued,
    required this.controller,
    required this.onPlan,
    required this.onMessages,
    required this.onForms,
    required this.onPolls,
    required this.onMultiVote,
    required this.onPollDone,
  });
  final TodayDigest digest;

  /// The poll to show, see [PollTask.poll].
  final Poll? poll;

  /// How many polls wait for a vote, [poll] included.
  final int polls;

  /// A vote in [poll] waits to be sent.
  final bool pollQueued;
  final AppController controller;
  final VoidCallback onPlan, onMessages, onForms, onPolls;
  final ValueChanged<String> onMultiVote;
  final VoidCallback onPollDone;

  /// The unread messages listed as such: one with an open form shows as that
  /// form only.
  static List<JsonMap> messagesOf(TodayDigest digest) => [
    for (final m in digest.unread)
      if (!digest.openForms.contains(m)) m,
  ];

  static String formTitle(JsonMap message) {
    final title = textValue(readJsonMap(message['form'])['title']);
    return title.isEmpty ? textValue(message['title']) : title;
  }

  @override
  State<TodayTasks> createState() => _TodayTasksState();
}

class _TodayTasksState extends State<TodayTasks> {
  static const _none = '', _poll = '#poll';

  /// The event or [_poll] the person opened, [_none] once they closed it;
  /// null for the topmost one.
  String? _open;

  /// The item last shown open. Another one that opens without a tap has moved
  /// up where the person just tapped, see [SettleTaps].
  String? _shown;
  bool _settle = false;

  void _show(String open, String item) => setState(() {
    _open = open;
    _shown = item;
    _settle = false;
  });

  AppController get _controller => widget.controller;

  /// The item open now. One that has been answered is gone from the list,
  /// then the topmost follows.
  String _opened(List<TheaterEvent> events) {
    final open = _open;
    if (open == _none ||
        (open == _poll && widget.poll != null) ||
        events.any((e) => e.id == open)) {
      return open!;
    }
    return events.firstOrNull?.id ?? _poll;
  }

  /// The message as it is now; the row may show an older copy.
  JsonMap _current(JsonMap message) => _controller.messages.firstWhere(
    (m) => m['id'] == message['id'],
    orElse: () => message,
  );

  void _openMessage(JsonMap message) => openPage(
    context,
    MessageDetailScreen(controller: _controller, message: _current(message)),
  );

  Future<void> _openForm(JsonMap message) async {
    // First read what it is about, the form is attached there.
    if (widget.digest.unread.contains(message)) return _openMessage(message);
    await openPage(
      context,
      FormResponseScreen(
        controller: _controller,
        messageId: textValue(message['id']),
      ),
    );
    if (mounted) await refreshWithFeedback(context, _controller);
  }

  @override
  Widget build(BuildContext context) {
    final digest = widget.digest;
    final events = digest.openResponses, more = digest.moreOpenResponses;
    final messages = TodayTasks.messagesOf(digest);
    final forms = digest.openForms, pools = digest.slotPools;
    final poll = widget.poll, polls = widget.polls;
    final registrations = digest.registrations;
    final opened = _opened(events), pollItem = '$_poll-${poll?.id}';
    final shown = opened == _poll ? pollItem : opened;
    if (_shown != shown) {
      _settle = _shown != null;
      _shown = shown;
    }
    final rows = [
      for (final event in events)
        SettleTaps(
          key: ValueKey('today-open-${event.id}'),
          settle: event.id == opened && _settle,
          child: EventRow(
            event: event,
            controller: _controller,
            answering: event.id == opened,
            onAnswer: () => _show(event.id, event.id),
          ),
        ),
      if (more > 0)
        SheetRow(
          key: const ValueKey('today-open-more'),
          icon: Icons.calendar_month_outlined,
          title: Fmt.count(
            more,
            'weitere Rückmeldung',
            'weitere Rückmeldungen',
          ),
          subtitle: 'Bei den Terminen beantworten',
          onTap: widget.onPlan,
        ),
      if (messages.length == 1)
        SheetRow(
          key: ValueKey('today-unread-${messages.single['id']}'),
          icon: Icons.chat_bubble_outline,
          title: textValue(messages.single['title']),
          strong: true,
          subtitleWidget: _Preview(
            _snippet(messages.single['body'], 'Neue Mitteilung'),
          ),
          onTap: () => _openMessage(messages.single),
        )
      else if (messages.isNotEmpty)
        SheetRow(
          key: const ValueKey('today-unread'),
          icon: Icons.chat_bubble_outline,
          title: '${messages.length} ungelesene Mitteilungen',
          strong: true,
          subtitleWidget: _Preview(
            messages.take(3).map((m) => textValue(m['title'])).join(' · '),
          ),
          onTap: widget.onMessages,
        ),
      if (pools.length == 1)
        SheetRow(
          key: ValueKey('today-slots-${pools.single.id}'),
          icon: Icons.edit_calendar_outlined,
          title: pools.single.title,
          strong: true,
          subtitle: 'Zeitfenster wählen · ${slotPoolRange(pools.single)}',
          onTap: () => openSlotPool(context, _controller, pools.single.id),
        )
      else if (pools.isNotEmpty)
        SheetRow(
          key: const ValueKey('today-slots'),
          icon: Icons.edit_calendar_outlined,
          title: '${pools.length}-mal Zeitfenster wählen',
          strong: true,
          subtitleWidget: _Preview(pools.map((p) => p.title).join(' · ')),
          onTap: () =>
              openPage(context, SlotPoolsScreen(controller: _controller)),
        ),
      if (forms.length == 1)
        SheetRow(
          key: ValueKey('today-form-${forms.single['id']}'),
          icon: Icons.description_outlined,
          title: TodayTasks.formTitle(forms.single),
          strong: true,
          subtitle: 'Formular ausfüllen',
          onTap: () => _openForm(forms.single),
        )
      else if (forms.isNotEmpty)
        SheetRow(
          key: const ValueKey('today-forms'),
          icon: Icons.description_outlined,
          title: '${forms.length} offene Formulare',
          strong: true,
          subtitleWidget: _Preview(
            forms.take(3).map(TodayTasks.formTitle).join(' · '),
          ),
          onTap: widget.onForms,
        ),
      if (poll != null)
        SettleTaps(
          key: ValueKey('today-poll-${poll.id}'),
          settle: opened == _poll && _settle,
          child: PollTask(
            poll: poll,
            count: polls,
            queued: widget.pollQueued,
            controller: _controller,
            open: opened == _poll,
            onToggle: () =>
                opened == _poll ? _show(_none, _none) : _show(_poll, pollItem),
            onAllPolls: widget.onPolls,
            onMultiVote: () => widget.onMultiVote(poll.id),
            onDone: widget.onPollDone,
          ),
        ),
      if (registrations > 0)
        SheetRow(
          key: const ValueKey('today-registrations'),
          icon: Icons.how_to_reg_outlined,
          title: Fmt.count(
            registrations,
            'neue Registrierung',
            'neue Registrierungen',
          ),
          strong: true,
          subtitle: 'Prüfen und mit einer Person verknüpfen',
          onTap: () => openPage(
            context,
            // Waiting registrations stand on top of the list.
            AccountsAdminScreen(controller: _controller),
          ),
        ),
    ];
    if (rows.isEmpty) {
      return const EmptyRow('Alles erledigt. Vorhang auf.', icon: Icons.check);
    }
    final count =
        events.length +
        more +
        messages.length +
        pools.length +
        forms.length +
        polls +
        registrations;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHead('Zu erledigen', count: count, top: 0),
        RowSheet(children: rows),
      ],
    );
  }
}

/// The beginning of a message on one line; laying out all of a long one for
/// a single visible line would be a waste.
String _snippet(Object? body, String fallback) {
  final text = textValue(body);
  final start = (text.length > 160 ? text.substring(0, 160) : text)
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return start.isEmpty ? fallback : start;
}

/// A second line that ends with an ellipsis instead of wrapping.
class _Preview extends StatelessWidget {
  const _Preview(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Text(
    text,
    maxLines: StageText.isLarge(context) ? 2 : 1,
    overflow: TextOverflow.ellipsis,
    style: StageText.note.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

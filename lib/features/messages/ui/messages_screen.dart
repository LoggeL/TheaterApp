import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../shared/feedback.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../polls/ui/widgets/list_page.dart';
import '../../polls/ui/widgets/poll_updates.dart';
import 'message_composer_screen.dart';
import 'post_filter.dart';
import 'widgets/message_list.dart';
import 'widgets/post_digest.dart';
import 'widgets/post_rows.dart';

/// Short, relative time of a message or push, e.g. "Heute, 18:30".
String messageTime(DateTime date, DateTime now) {
  final local = date.toLocal(), today = now.toLocal();
  final days = daysAgo(local, today), time = Fmt.time(local);
  if (days == 0) return 'Heute, $time';
  if (days == 1) return 'Gestern, $time';
  if (days > 1 && days < 7) return '${_weekdays[local.weekday - 1]}, $time';
  return (local.year == today.year ? Fmt.dayMonth : Fmt.dayMonthYear).format(
    local,
  );
}

const _weekdays = [
  'Montag',
  'Dienstag',
  'Mittwoch',
  'Donnerstag',
  'Freitag',
  'Samstag',
  'Sonntag',
];

/// "Alle als gelesen markieren", for the head of a list with unread messages.
class ReadAllButton extends StatelessWidget {
  const ReadAllButton({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Alle als gelesen markieren',
    onPressed: () async {
      try {
        await controller.performAction({'action': 'message.readAll'});
      } catch (e) {
        if (context.mounted) showProblem(context, e);
      }
    },
    icon: const Icon(Icons.done_all),
  );
}

/// The messages and what came with them: with a [head] the Post tab in one of
/// its filters, without it a page of its own with only the messages.
class MessagesScreen extends StatefulWidget {
  const MessagesScreen({
    super.key,
    required this.controller,
    this.head,
    this.filter = PostFilter.all,
    this.floatingActionButton,
  });
  final AppController controller;

  /// The tab's header and filters, in place of the page's own app bar.
  final Widget? head;

  /// What the tab shows; the polls have a list of their own.
  final PostFilter filter;

  /// The tab's button, in place of the page's own.
  final Widget? floatingActionButton;
  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen> {
  /// So many of the open tasks show at once; the messages stay in reach.
  static const _shownTasks = 4;

  PostFilter _ownFilter = PostFilter.all;
  bool _allTasks = false;

  @override
  Widget build(BuildContext context) => PollUpdates(
    controller: widget.controller,
    builder: (context, _) {
      final digest = PostDigest.of(widget.controller);
      final filter = widget.head == null ? _ownFilter : widget.filter;
      return Kept(
        value: (
          digest,
          filter,
          _allTasks,
          widget.head,
          widget.floatingActionButton,
        ),
        builder: (context) => _page(context, digest, filter),
      );
    },
  );

  Widget _page(BuildContext context, PostDigest digest, PostFilter filter) {
    final c = widget.controller, messages = digest.messages;
    final slivers = switch (filter) {
      PostFilter.unread => _messages(messages, messages.unreadOnly),
      PostFilter.forms => _forms(messages),
      PostFilter.slots => _slots(digest),
      _ when widget.head == null => _messages(messages, messages.all),
      _ => _everything(digest),
    };
    if (widget.head != null) {
      return ListPage(
        controller: c,
        head: widget.head,
        floatingActionButton: widget.floatingActionButton,
        slivers: slivers,
      );
    }
    return ListPage(
      controller: c,
      appBar: AppBar(
        title: const Text('Mitteilungen'),
        actions: [if (messages.unread > 0) ReadAllButton(controller: c)],
      ),
      head: messages.entries.isEmpty
          ? null
          : FilterChips(
              options: [
                const FilterOption(PostFilter.all, 'Alle'),
                FilterOption(
                  PostFilter.unread,
                  'Ungelesen',
                  count: messages.unread,
                ),
                FilterOption(
                  PostFilter.forms,
                  'Formulare',
                  count: messages.formsOpen.length,
                ),
              ],
              selected: filter,
              onSelected: (value) => setState(() => _ownFilter = value),
            ),
      floatingActionButton: messages.admin
          ? FloatingActionButton.extended(
              tooltip: 'Mitteilung schreiben',
              onPressed: () =>
                  openPage(context, MessageComposerScreen(controller: c)),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Schreiben'),
            )
          : null,
      slivers: slivers,
    );
  }

  /// What waits for an answer, then the messages.
  List<Widget> _everything(PostDigest digest) {
    if (digest.isEmpty) {
      return [
        ListBox(
          child: FirstSyncPlaceholder(
            controller: widget.controller,
            child: _nothing(digest.messages),
          ),
        ),
      ];
    }
    final tasks = digest.tasks;
    // One more than fits would only trade a row for a button.
    final all = _allTasks || tasks.length <= _shownTasks + 1;
    return [
      ListSection(
        title: 'Wartet auf dich',
        count: tasks.length,
        entries: all ? tasks : tasks.sublist(0, _shownTasks),
        row: (task) => PostTaskRow(
          key: ValueKey('task-${task.id}'),
          controller: widget.controller,
          task: task,
        ),
      ),
      if (!all)
        ListBox(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () => setState(() => _allTasks = true),
              child: Text('Alle ${tasks.length} zeigen'),
            ),
          ),
        ),
      if (digest.messages.entries.isNotEmpty)
        ..._messages(digest.messages, digest.messages.all),
    ];
  }

  Widget _nothing(MessageDigest messages) => EmptyState(
    icon: Icons.chat_bubble_outline,
    title: 'Noch keine Mitteilungen',
    message: messages.admin
        ? 'Schreib dem Ensemble eine Nachricht. Sie bleibt hier zum Nachlesen.'
        : 'Nachrichten der Theaterleitung findest du hier.',
  );

  List<Widget> _messages(
    MessageDigest messages,
    List<MessageSection> sections,
  ) => [
    if (messages.entries.isEmpty)
      ListBox(
        child: FirstSyncPlaceholder(
          controller: widget.controller,
          child: _nothing(messages),
        ),
      )
    else if (sections.isEmpty)
      const ListBox(
        child: EmptyState(
          icon: Icons.mark_email_read_outlined,
          title: 'Alles gelesen',
          message: 'Du bist auf dem neuesten Stand.',
        ),
      ),
    for (final section in sections)
      ListSection(
        title: section.title,
        entries: section.entries,
        row: (entry) => MessageRow(
          key: ValueKey('message-${entry.id}'),
          controller: widget.controller,
          entry: entry,
          admin: messages.admin,
        ),
      ),
  ];

  List<Widget> _forms(MessageDigest messages) {
    Widget row(MessageEntry entry) => FormRow(
      key: ValueKey('form-${entry.id}'),
      controller: widget.controller,
      entry: entry,
    );
    return [
      if (messages.formsOpen.isEmpty)
        const ListBox(
          child: Padding(
            padding: EdgeInsets.only(top: StageSpace.m),
            child: EmptyRow('Keine offenen Formulare', icon: Icons.task_alt),
          ),
        ),
      ListSection(
        title: 'Wartet auf dich',
        count: messages.formsOpen.length,
        entries: messages.formsOpen,
        row: row,
      ),
      ListSection(title: 'Erledigt', entries: messages.formsDone, row: row),
      ListSection(
        title: 'Nicht an dich',
        entries: messages.formsForOthers,
        row: row,
      ),
    ];
  }

  List<Widget> _slots(PostDigest digest) {
    Widget row(SlotEntry entry) => SlotRow(
      key: ValueKey('slots-${entry.pool.id}'),
      controller: widget.controller,
      entry: entry,
    );
    return [
      if (digest.slotsWaiting.isEmpty)
        const ListBox(
          child: Padding(
            padding: EdgeInsets.only(top: StageSpace.m),
            child: EmptyRow('Keine Zeit zu wählen', icon: Icons.task_alt),
          ),
        ),
      ListSection(
        title: 'Wartet auf dich',
        count: digest.slotsWaiting.length,
        entries: digest.slotsWaiting,
        row: row,
      ),
      ListSection(title: 'Erledigt', entries: digest.slotsDone, row: row),
    ];
  }
}

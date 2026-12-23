import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../polls/ui/poll_editor_screen.dart';
import '../../polls/ui/polls_screen.dart';
import '../../polls/ui/widgets/list_page.dart';
import '../../polls/ui/widgets/poll_updates.dart';
import 'message_composer_screen.dart';
import 'messages_screen.dart';
import 'post_filter.dart';
import 'push_admin_screen.dart';
import 'widgets/post_digest.dart';

/// The Post tab of the app shell: messages, polls, forms and Terminfinder in
/// one place. What still waits for an answer comes first, then the messages;
/// a filter shows one kind with everything that is done.
class CommunicationScreen extends StatefulWidget {
  const CommunicationScreen({
    super.key,
    required this.controller,
    this.showPolls,
  });
  final AppController controller;

  /// The shell's switch for links from elsewhere: true opens the polls, false
  /// leaves them. Follows the filter chosen here.
  final ValueNotifier<bool>? showPolls;
  @override
  State<CommunicationScreen> createState() => _CommunicationScreenState();
}

class _CommunicationScreenState extends State<CommunicationScreen> {
  late ValueNotifier<PostFilter> _filter = postFilterOf(widget.controller);

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(CommunicationScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.showPolls == widget.showPolls &&
        oldWidget.controller == widget.controller) {
      return;
    }
    oldWidget.showPolls?.removeListener(_followShell);
    _filter.removeListener(_changed);
    _filter = postFilterOf(widget.controller);
    _listen();
  }

  @override
  void dispose() {
    widget.showPolls?.removeListener(_followShell);
    _filter.removeListener(_changed);
    super.dispose();
  }

  void _listen() {
    _followShell();
    widget.showPolls?.addListener(_followShell);
    _filter.addListener(_changed);
  }

  void _followShell() {
    final polls = widget.showPolls?.value;
    if (polls == null || polls == (_filter.value == PostFilter.polls)) return;
    _filter.value = polls ? PostFilter.polls : PostFilter.all;
  }

  void _changed() {
    widget.showPolls?.value = _filter.value == PostFilter.polls;
    setState(() {});
  }

  /// One entry point for everything admins can send to the ensemble.
  Future<void> _create() async {
    final c = widget.controller;
    final screen = await showModalBottomSheet<Widget>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Mitteilung'),
              subtitle: const Text('Bleibt im Reiter zum Nachlesen'),
              onTap: () =>
                  Navigator.pop(context, MessageComposerScreen(controller: c)),
            ),
            ListTile(
              leading: const Icon(Icons.notifications_active_outlined),
              title: const Text('Push senden'),
              subtitle: const Text('Kurzer Hinweis, wird nicht gespeichert'),
              onTap: () =>
                  Navigator.pop(context, PushAdminScreen(controller: c)),
            ),
            ListTile(
              leading: const Icon(Icons.poll_outlined),
              title: const Text('Abstimmung'),
              subtitle: const Text('Eine Frage an das Ensemble'),
              onTap: () =>
                  Navigator.pop(context, PollEditorScreen(controller: c)),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (screen != null && mounted) await openPage(context, screen);
  }

  // The shell rebuilds its tabs with every change of the controller; the
  // parts below listen for themselves.
  @override
  Widget build(BuildContext context) {
    final c = widget.controller, filter = _filter.value;
    final admin = c.user?.isAdmin == true;
    return Kept(
      value: (c, filter, admin),
      builder: (_) {
        final head = _PostHead(
          controller: c,
          filter: filter,
          onFilter: (value) => _filter.value = value,
        );
        final create = admin
            ? FloatingActionButton.extended(
                tooltip: 'Neu erstellen',
                onPressed: _create,
                icon: const Icon(Icons.add),
                label: const Text('Neu'),
              )
            : null;
        return filter == PostFilter.polls
            ? PollsScreen(
                controller: c,
                head: head,
                floatingActionButton: create,
              )
            : MessagesScreen(
                controller: c,
                filter: filter,
                head: head,
                floatingActionButton: create,
              );
      },
    );
  }
}

/// Title, summary and the one row of filters.
class _PostHead extends StatelessWidget {
  const _PostHead({
    required this.controller,
    required this.filter,
    required this.onFilter,
  });
  final AppController controller;
  final PostFilter filter;
  final ValueChanged<PostFilter> onFilter;

  @override
  Widget build(BuildContext context) => PollUpdates(
    controller: controller,
    builder: (context, _) {
      final digest = PostDigest.of(controller);
      final messages = digest.messages;
      return Kept(
        value: (digest, filter),
        builder: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StageHeader(
              'Post.',
              subtitle: digest.summary,
              actions: [
                if (messages.unread > 0) ReadAllButton(controller: controller),
              ],
            ),
            const SizedBox(height: StageSpace.s),
            FilterChips(
              options: [
                const FilterOption(PostFilter.all, 'Alle'),
                FilterOption(
                  PostFilter.unread,
                  'Ungelesen',
                  count: messages.unread,
                ),
                FilterOption(
                  PostFilter.polls,
                  'Abstimmungen',
                  count: digest.polls.waiting.length,
                ),
                FilterOption(
                  PostFilter.forms,
                  'Formulare',
                  count: messages.formsOpen.length,
                ),
                if (digest.hasSlots || filter == PostFilter.slots)
                  FilterOption(
                    PostFilter.slots,
                    'Terminfinder',
                    count: digest.slotsWaiting.length,
                  ),
              ],
              selected: filter,
              onSelected: onFilter,
            ),
          ],
        ),
      );
    },
  );
}

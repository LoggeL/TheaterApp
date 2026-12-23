import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../polls/ui/poll_editor_screen.dart';
import '../../polls/ui/polls_screen.dart';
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
  const CommunicationScreen({super.key, required this.controller});
  final AppController controller;
  @override
  State<CommunicationScreen> createState() => _CommunicationScreenState();
}

class _CommunicationScreenState extends State<CommunicationScreen> {
  late ValueNotifier<PostFilter> _filter = postFilterOf(widget.controller);

  @override
  void initState() {
    super.initState();
    _filter.addListener(_changed);
  }

  @override
  void didUpdateWidget(CommunicationScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    _filter.removeListener(_changed);
    _filter = postFilterOf(widget.controller)..addListener(_changed);
  }

  @override
  void dispose() {
    _filter.removeListener(_changed);
    super.dispose();
  }

  void _changed() => setState(() {});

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
              subtitle: const Text('Bleibt im Reiter „Post“ zum Nachlesen'),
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
    return Kept(
      value: (c, filter),
      builder: (context) {
        final filters = _PostFilters(
          controller: c,
          filter: filter,
          onFilter: (value) => _filter.value = value,
        );
        return StagePage(
          header: _PostHeader(controller: c, onCreate: _create),
          side: listMargin(context),
          child: filter == PostFilter.polls
              ? PollsScreen(controller: c, head: filters)
              : MessagesScreen(controller: c, filter: filter, head: filters),
        );
      },
    );
  }
}

/// The title and what admins can create.
class _PostHeader extends StatelessWidget {
  const _PostHeader({required this.controller, required this.onCreate});
  final AppController controller;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) => PollUpdates(
    controller: controller,
    builder: (context, _) {
      final messages = PostDigest.of(controller).messages;
      final unread = messages.unread > 0, admin = messages.admin;
      return Kept(
        value: (unread, admin),
        builder: (context) => StageHeader(
          'Post.',
          actions: [
            if (unread) ReadAllButton(controller: controller),
            if (admin)
              IconButton(
                tooltip: 'Neu erstellen',
                onPressed: onCreate,
                icon: const Icon(Icons.add),
              ),
          ],
        ),
      );
    },
  );
}

/// How much is waiting, and the one row of filters.
class _PostFilters extends StatelessWidget {
  const _PostFilters({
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
      final messages = digest.messages, summary = digest.summary;
      return Kept(
        value: (digest, filter),
        builder: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StageSubtitle(summary),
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

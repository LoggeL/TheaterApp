import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import 'poll_editor_screen.dart';
import 'widgets/list_page.dart';
import 'widgets/poll_list.dart';
import 'widgets/poll_updates.dart';

/// All polls, first those that wait for the member's vote. With a [head] a
/// filter of the Post tab, without it a page of its own.
class PollsScreen extends StatelessWidget {
  const PollsScreen({
    super.key,
    required this.controller,
    this.head,
    this.floatingActionButton,
  });
  final AppController controller;

  /// The tab's header and filters, in place of the page's own app bar.
  final Widget? head;

  /// The tab's button, in place of the page's own.
  final Widget? floatingActionButton;

  @override
  Widget build(BuildContext context) => PollUpdates(
    controller: controller,
    builder: (context, _) {
      final digest = PollDigest.of(controller);
      return Kept(
        value: (digest, head, floatingActionButton),
        builder: (context) => _page(context, digest),
      );
    },
  );

  Widget _page(BuildContext context, PollDigest digest) {
    Widget row(PollEntry entry) => PollRow(
      key: ValueKey('poll-${entry.poll.id}'),
      controller: controller,
      entry: entry,
    );
    return ListPage(
      controller: controller,
      appBar: head == null ? AppBar(title: const Text('Abstimmungen')) : null,
      head: head,
      floatingActionButton: head != null
          ? floatingActionButton
          : controller.user?.isAdmin == true
          ? FloatingActionButton.extended(
              tooltip: 'Abstimmung erstellen',
              onPressed: () =>
                  openPage(context, PollEditorScreen(controller: controller)),
              icon: const Icon(Icons.add),
              label: const Text('Neue Abstimmung'),
            )
          : null,
      slivers: [
        if (digest.isEmpty)
          ListBox(
            child: FirstSyncPlaceholder(
              controller: controller,
              child: const EmptyState(
                icon: Icons.poll_outlined,
                title: 'Noch keine Abstimmungen',
                message: 'Offene Fragen an euer Ensemble erscheinen hier.',
              ),
            ),
          ),
        ListSection(
          title: 'Wartet auf dich',
          count: digest.waiting.length,
          entries: digest.waiting,
          row: row,
        ),
        ListSection(title: 'Läuft noch', entries: digest.running, row: row),
        ListSection(title: 'Beendet', entries: digest.closed, row: row),
      ],
    );
  }
}

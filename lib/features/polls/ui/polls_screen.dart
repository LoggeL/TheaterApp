import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../shared/feedback.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import 'poll_editor_screen.dart';
import 'widgets/poll_list.dart';
import 'widgets/poll_updates.dart';

class PollsScreen extends StatelessWidget {
  const PollsScreen({
    super.key,
    required this.controller,
    this.embedded = false,
    this.switcher,
    this.floatingActionButton,
  });
  final AppController controller;

  /// Shown as the Abstimmungen segment of the Mitteilungen tab: no app bar,
  /// the tab's header and [switcher] on top.
  final bool embedded;

  /// Shown below the header, e.g. to switch back to the messages.
  final Widget? switcher;

  /// Replaces the own create button, e.g. by the shared one of the tab.
  final Widget? floatingActionButton;

  @override
  Widget build(BuildContext context) => PollUpdates(
    controller: controller,
    builder: (context, _) {
      final c = controller, digest = PollDigest.of(c);
      final waiting = digest.waiting.length;
      final margin = StageSpace.page(context);
      return Scaffold(
        appBar: embedded ? null : AppBar(title: const Text('Abstimmungen')),
        floatingActionButton:
            floatingActionButton ??
            (c.user?.isAdmin == true
                ? FloatingActionButton.extended(
                    tooltip: 'Abstimmung erstellen',
                    onPressed: () =>
                        openPage(context, PollEditorScreen(controller: c)),
                    icon: const Icon(Icons.add),
                    label: const Text('Neue Abstimmung'),
                  )
                : null),
        body: RefreshIndicator(
          onRefresh: () => refreshWithFeedback(context, c),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverPadding(
                    padding: EdgeInsets.symmetric(horizontal: margin),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (embedded)
                            StageHeader(
                              'Mitteilungen.',
                              subtitle: waiting == 0
                                  ? 'Fragen an das Ensemble'
                                  : waiting == 1
                                  ? '1 offene Abstimmung für dich'
                                  : '$waiting offene Abstimmungen für dich',
                            ),
                          const SizedBox(height: StageSpace.s),
                          ?switcher,
                          if (digest.isEmpty)
                            const EmptyState(
                              icon: Icons.poll_outlined,
                              title: 'Noch keine Abstimmungen',
                              message:
                                  'Offene Fragen an euer Ensemble erscheinen hier.',
                            ),
                        ],
                      ),
                    ),
                  ),
                  ...pollSectionSlivers(
                    c,
                    'Offen',
                    digest.open,
                    margin: margin,
                    top: embedded ? StageSpace.xl : 0,
                  ),
                  ...pollSectionSlivers(
                    c,
                    'Abgeschlossen',
                    digest.closed,
                    margin: margin,
                    top: embedded || digest.open.isNotEmpty ? StageSpace.xl : 0,
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 96)),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

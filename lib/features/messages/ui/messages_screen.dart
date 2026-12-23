import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../shared/feedback.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/one_line_segmented_button.dart';
import '../../../shared/widgets/visible_listenable_builder.dart';
import 'message_composer_screen.dart';
import 'widgets/message_list.dart';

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

class MessagesScreen extends StatefulWidget {
  const MessagesScreen({
    super.key,
    required this.controller,
    this.embedded = false,
    this.switcher,
    this.floatingActionButton,
  });
  final AppController controller;

  /// Shown as a main tab below the app bar instead of as its own page.
  final bool embedded;

  /// Shown below the header, e.g. to switch to the polls.
  final Widget? switcher;

  /// Replaces the own compose button, e.g. by the shared one of the tab.
  final Widget? floatingActionButton;
  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

enum _MessageFilter { all, unread, openForms }

class _MessagesScreenState extends State<MessagesScreen> {
  _MessageFilter _filter = _MessageFilter.all;

  Future<void> _readAll() async {
    try {
      await widget.controller.performAction({'action': 'message.readAll'});
    } catch (e) {
      if (mounted) showProblem(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => VisibleListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final c = widget.controller, digest = MessageDigest.of(c);
      final admin = digest.admin;
      final unread = digest.unread, forms = digest.openForms;
      final sections = switch (_filter) {
        _MessageFilter.all => digest.all,
        _MessageFilter.unread => digest.unreadOnly,
        _MessageFilter.openForms => digest.withOpenForm,
      };
      final readAll = IconButton(
        tooltip: 'Alle als gelesen markieren',
        onPressed: _readAll,
        icon: const Icon(Icons.done_all),
      );
      final margin = StageSpace.page(context);
      return Scaffold(
        appBar: widget.embedded
            ? null
            : AppBar(
                title: const Text('Mitteilungen'),
                actions: [if (unread > 0) readAll],
              ),
        floatingActionButton:
            widget.floatingActionButton ??
            (admin
                ? FloatingActionButton.extended(
                    tooltip: 'Mitteilung schreiben',
                    onPressed: () =>
                        openPage(context, MessageComposerScreen(controller: c)),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Schreiben'),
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
                          if (widget.embedded)
                            StageHeader(
                              'Mitteilungen.',
                              subtitle: unread > 0
                                  ? Fmt.count(
                                      unread,
                                      'ungelesene Mitteilung',
                                      'ungelesene Mitteilungen',
                                    )
                                  : forms > 0
                                  ? Fmt.count(
                                      forms,
                                      'offenes Formular',
                                      'offene Formulare',
                                    )
                                  : 'Nachrichten der Theaterleitung',
                              actions: [if (unread > 0) readAll],
                            ),
                          const SizedBox(height: StageSpace.s),
                          if (widget.switcher != null) ...[
                            widget.switcher!,
                            const SizedBox(height: StageSpace.m),
                          ],
                          if (digest.entries.isNotEmpty)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: OneLineSegmentedButton<_MessageFilter>(
                                segments: [
                                  const ButtonSegment(
                                    value: _MessageFilter.all,
                                    label: Text('Alle'),
                                  ),
                                  ButtonSegment(
                                    value: _MessageFilter.unread,
                                    label: Text(
                                      unread == 0
                                          ? 'Ungelesen'
                                          : 'Ungelesen · $unread',
                                    ),
                                  ),
                                  ButtonSegment(
                                    value: _MessageFilter.openForms,
                                    tooltip: 'Offene Formulare',
                                    label: Text(
                                      forms == 0
                                          ? 'Formulare'
                                          : 'Formulare · $forms',
                                    ),
                                  ),
                                ],
                                selected: {_filter},
                                showSelectedIcon: false,
                                onSelectionChanged: (s) =>
                                    setState(() => _filter = s.single),
                              ),
                            ),
                          if (digest.entries.isEmpty)
                            EmptyState(
                              icon: Icons.chat_bubble_outline,
                              title: 'Noch keine Mitteilungen',
                              message: admin
                                  ? 'Schreib dem Ensemble eine Nachricht. Sie bleibt hier zum Nachlesen.'
                                  : 'Nachrichten der Theaterleitung findest du hier.',
                            )
                          else if (sections.isEmpty)
                            _filter == _MessageFilter.openForms
                                ? const EmptyState(
                                    icon: Icons.description_outlined,
                                    title: 'Keine offenen Formulare',
                                    message:
                                        'Du hast alle Formulare abgegeben.',
                                  )
                                : const EmptyState(
                                    icon: Icons.mark_email_read_outlined,
                                    title: 'Alles gelesen',
                                    message: 'Du bist auf dem neuesten Stand.',
                                  ),
                        ],
                      ),
                    ),
                  ),
                  ...messageSectionSlivers(
                    c,
                    sections,
                    admin: admin,
                    margin: margin,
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

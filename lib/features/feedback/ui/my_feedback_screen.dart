import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../shared/feedback.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../me/ui/widgets/page_list.dart';
import '../../messages/ui/messages_screen.dart' show messageTime;
import '../data/feedback_api.dart';
import '../domain/feedback_ticket.dart';
import 'feedback_pills.dart';
import 'feedback_row.dart';
import 'feedback_ticket_screen.dart';

/// The member's own feedback with status and answers of the Theaterleitung.
class MyFeedbackScreen extends StatefulWidget {
  const MyFeedbackScreen({super.key, required this.controller});
  final AppController controller;
  @override
  State<MyFeedbackScreen> createState() => _MyFeedbackScreenState();
}

class _MyFeedbackScreenState extends State<MyFeedbackScreen> {
  List<FeedbackTicket>? _tickets;
  Object? _loadError;
  bool _loading = true;

  AppController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!feedbackTicketsAvailable(controller)) {
      setState(() => _loading = false);
      return;
    }
    setState(() => _loading = true);
    try {
      final tickets = await loadOwnFeedback(controller);
      if (!mounted) return;
      setState(() {
        _tickets = tickets;
        _loadError = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_tickets != null) showProblem(context, e);
      setState(() => _loadError = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _open(FeedbackTicket ticket) async {
    await openPage<void>(
      context,
      FeedbackTicketScreen(
        controller: controller,
        ticketId: ticket.id,
        initial: ticket,
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final supported = feedbackTicketsAvailable(controller);
    final tickets = _tickets;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mein Feedback'),
        actions: [
          if (supported)
            IconButton(
              tooltip: 'Aktualisieren',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      body: PageSlivers(
        onRefresh: _load,
        slivers: (margin) => [
          if (tickets == null || tickets.isEmpty)
            SliverPadding(
              padding: margin,
              sliver: SliverToBoxAdapter(child: _placeholder(tickets)),
            )
          else
            SliverRowSheet.builder(
              padding: margin,
              itemCount: tickets.length,
              itemBuilder: (context, i) => _row(tickets[i]),
            ),
        ],
      ),
    );
  }

  Widget _placeholder(List<FeedbackTicket>? tickets) {
    if (!feedbackTicketsAvailable(controller)) {
      return const EmptyState(
        icon: Icons.update,
        title: 'Noch nicht verfügbar',
        message:
            'Dein Feedback kommt weiterhin an. Antworten und den '
            'Verlauf zeigt die App, sobald der Server aktualisiert ist.',
      );
    }
    if (tickets != null) {
      return const EmptyState(
        icon: Icons.feedback_outlined,
        title: 'Noch kein Feedback',
        message:
            'Was du unter „Feedback geben“ schickst, erscheint hier '
            'mit den Antworten der Theaterleitung.',
      );
    }
    if (_loadError case final error?) {
      return LoadError(
        title: 'Feedback nicht geladen',
        message: userMessage(error),
        onRetry: _loading ? null : _load,
      );
    }
    return const LoadingRows();
  }

  Widget _row(FeedbackTicket ticket) {
    final at = ticket.lastActivityAt;
    final answer = ticket.lastAdminMessage;
    return FeedbackRow(
      key: ValueKey('my-feedback-${ticket.id}'),
      ticket: ticket,
      strong: ticket.unread > 0,
      quote: answer == null ? null : 'Antwort: ${answer.text}',
      lines: [
        [
          if (at != null) messageTime(at, controller.now),
          ticket.messages.length == 1
              ? '1 Nachricht'
              : '${ticket.messages.length} Nachrichten',
        ].join(' · '),
      ],
      pills: [
        feedbackStatusPill(ticket, admin: false),
        if (ticket.unread > 0)
          StatePill(
            ticket.unread == 1
                ? 'Neue Antwort'
                : '${ticket.unread} neue Antworten',
            color: StageTheme.violet,
            icon: Icons.mark_unread_chat_alt_outlined,
          ),
      ],
      onTap: () => _open(ticket),
    );
  }
}

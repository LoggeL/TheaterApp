import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../shared/feedback.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/one_line_segmented_button.dart';
import '../../../shared/widgets/visible_listenable_builder.dart';
import '../../me/ui/widgets/page_list.dart';
import '../data/feedback_api.dart';
import '../domain/feedback_ticket.dart';
import 'feedback_category_icon.dart';
import 'feedback_ticket_screen.dart';
import 'my_feedback_screen.dart';

/// Lets a member send an idea, a bug report or anything else about the app
/// to the admins, and leads to their earlier feedback with the answers.
class FeedbackFormScreen extends StatefulWidget {
  const FeedbackFormScreen({super.key, required this.controller});
  final AppController controller;
  @override
  State<FeedbackFormScreen> createState() => _FeedbackFormScreenState();
}

class _FeedbackFormScreenState extends State<FeedbackFormScreen> {
  final _message = TextEditingController();
  String _category = 'idea';
  bool _busy = false, _sent = false;
  String? _error, _sentTicketId;

  /// Own tickets with an unread answer; null until loaded (or unsupported).
  int? _unread;

  AppController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _loadUnread();
  }

  Future<void> _loadUnread() async {
    if (!feedbackTicketsAvailable(controller)) return;
    try {
      final tickets = await loadOwnFeedback(controller);
      if (mounted) {
        setState(() => _unread = tickets.where((t) => t.unread > 0).length);
      }
    } catch (_) {
      // Only the hint on the link is missing; the list itself reports errors.
    }
  }

  Future<void> _openMine() async {
    await openPage<void>(context, MyFeedbackScreen(controller: controller));
    if (mounted) await _loadUnread();
  }

  Future<void> _openSentTicket() async {
    final ticketId = _sentTicketId;
    if (ticketId == null) return;
    await openPage<void>(
      context,
      FeedbackTicketScreen(controller: controller, ticketId: ticketId),
    );
    if (mounted) await _loadUnread();
  }

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  String get _text => _message.text.trim();

  bool get _canSend =>
      !_busy &&
      !controller.isOffline &&
      _text.isNotEmpty &&
      _text.length <= feedbackMaxLength;

  Future<void> _send() async {
    if (!_canSend) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ticketId = await submitFeedback(
        controller,
        message: _text,
        category: _category,
      );
      if (!mounted) return;
      setState(() {
        _sent = true;
        _sentTicketId = ticketId.isEmpty ? null : ticketId;
        _message.clear();
      });
    } catch (e) {
      if (mounted) setState(() => _error = userMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  (bool, bool) get _typedState => (_text.isNotEmpty, _canSend);
  (bool, bool)? _shown;

  /// Rebuilds the page only when typing starts or ends a draft, makes sending
  /// possible or not, or answers an error.
  void _typed() {
    if (_error != null || _typedState != _shown) setState(() => _error = null);
  }

  void _again() => setState(() {
    _sent = false;
    _sentTicketId = null;
    _category = 'idea';
  });

  @override
  Widget build(BuildContext context) => VisibleListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      _shown = _typedState;
      return DiscardGuard(
        dirty: !_busy && _text.isNotEmpty,
        child: Scaffold(
          appBar: AppBar(title: const Text('Feedback geben')),
          body: Column(
            children: [
              Expanded(
                child: PageList(
                  // The thanks start at the top again.
                  key: ValueKey(_sent),
                  children: _sent ? _thanks() : _form(context),
                ),
              ),
              if (_sent)
                BottomActionBar(
                  action: FilledButton(
                    onPressed: () => Navigator.maybePop(context),
                    child: const Text('Fertig'),
                  ),
                )
              else
                BottomActionBar(
                  message: controller.isOffline ? 'Offline' : null,
                  detail: controller.isOffline
                      ? 'Zum Senden wird eine Verbindung zum Server benötigt.'
                      : null,
                  action: FilledButton.icon(
                    onPressed: _canSend ? _send : null,
                    icon: const Icon(Icons.send_outlined),
                    label: Text(_busy ? 'Wird gesendet …' : 'Feedback senden'),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );

  List<Widget> _thanks() {
    final tickets = feedbackTicketsAvailable(controller);
    return [
      EmptyState(
        icon: Icons.check_circle_outline,
        title: 'Danke für dein Feedback!',
        message: tickets
            ? 'Es ist bei der Theaterleitung angekommen. Ihre Antwort '
                  'findest du unter „Mein Feedback“.'
            : 'Es ist bei der Theaterleitung angekommen und wird dort '
                  'gelesen.',
      ),
      RowSheet(
        children: [
          if (tickets && _sentTicketId != null)
            SheetRow(
              key: const ValueKey('feedback-open-ticket'),
              icon: Icons.chat_bubble_outline,
              title: 'Feedback ansehen',
              onTap: _openSentTicket,
            ),
          if (tickets)
            SheetRow(
              icon: Icons.forum_outlined,
              title: 'Mein Feedback',
              onTap: _openMine,
            ),
          SheetRow(
            icon: Icons.add_comment_outlined,
            title: 'Weiteres Feedback senden',
            onTap: _again,
          ),
        ],
      ),
    ];
  }

  List<Widget> _form(BuildContext context) => [
    if (_error != null) ...[
      NoticeBar(_error!, icon: Icons.error_outline, tone: NoticeTone.error),
      const SizedBox(height: StageSpace.l),
    ],
    RowSheet(children: [_myFeedbackLink(context)]),
    const SectionHead('Worum geht es?'),
    OneLineSegmentedButton<String>(
      key: const ValueKey('feedback-category'),
      showSelectedIcon: false,
      segments: [
        for (final category in feedbackCategories)
          ButtonSegment(
            value: category,
            label: Text(feedbackCategoryLabel(category)),
            icon: Icon(feedbackCategoryIcon(category)),
          ),
      ],
      selected: {_category},
      onSelectionChanged: _busy
          ? null
          : (value) => setState(() => _category = value.single),
    ),
    const SizedBox(height: StageSpace.l),
    TextField(
      key: const ValueKey('feedback-message'),
      controller: _message,
      enabled: !_busy,
      decoration: InputDecoration(
        labelText: 'Deine Nachricht',
        alignLabelWithHint: true,
        hintMaxLines: 3,
        hintText: switch (_category) {
          'bug' => 'Was ist passiert, und was hast du davor gemacht?',
          'idea' => 'Was würde dir die Arbeit mit der App erleichtern?',
          _ => 'Was möchtest du der Theaterleitung mitteilen?',
        },
      ),
      minLines: 5,
      maxLines: 12,
      maxLength: feedbackMaxLength,
      textCapitalization: TextCapitalization.sentences,
      onChanged: (_) => _typed(),
    ),
    const PageNote(
      'Die Theaterleitung sieht deine Nachricht mit deinem Namen und kann dir '
      'antworten. Mitgesendet werden auch die App-Version und die Plattform '
      '(Android, iOS oder Web), damit Fehler leichter nachvollziehbar sind.',
    ),
  ];

  Widget _myFeedbackLink(BuildContext context) {
    final unread = _unread ?? 0;
    return SheetRow(
      key: const ValueKey('my-feedback-link'),
      icon: Icons.forum_outlined,
      title: 'Mein Feedback',
      subtitle: !feedbackTicketsAvailable(controller)
          ? 'Antworten der Theaterleitung gibt es nach dem nächsten '
                'Server-Update.'
          : unread == 1
          ? '1 neue Antwort der Theaterleitung'
          : unread > 1
          ? '$unread Feedbacks mit neuer Antwort'
          : 'Dein bisheriges Feedback mit Status und Antworten',
      subtitleColor: unread > 0 ? Theme.of(context).colorScheme.primary : null,
      onTap: _openMine,
    );
  }
}

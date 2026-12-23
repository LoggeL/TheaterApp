import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../shared/feedback.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../messages/ui/messages_screen.dart' show messageTime;
import '../data/feedback_api.dart';
import '../domain/feedback_ticket.dart';
import 'feedback_pills.dart';
import 'feedback_row.dart';
import 'feedback_ticket_screen.dart';

/// All members' feedback tickets for the admins, filtered by status and
/// kind; new and unanswered ones are marked.
class FeedbackAdminScreen extends StatefulWidget {
  const FeedbackAdminScreen({super.key, required this.controller});
  final AppController controller;
  @override
  State<FeedbackAdminScreen> createState() => _FeedbackAdminScreenState();
}

class _FeedbackAdminScreenState extends State<FeedbackAdminScreen> {
  // The last loaded list stays visible while a reload runs.
  final _search = TextEditingController();
  List<FeedbackTicket>? _entries;
  Object? _loadError;
  bool _loading = true;
  FeedbackStatus? _status = FeedbackStatus.open;
  String? _category;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _matchesSearch(FeedbackTicket entry, String query) {
    if (query.isEmpty) return true;
    if (entry.message.toLowerCase().contains(query)) return true;
    if (entry.authorName.toLowerCase().contains(query)) return true;
    if (entry.appVersion.toLowerCase().contains(query)) return true;
    return entry.messages.any(
      (m) =>
          m.text.toLowerCase().contains(query) ||
          m.authorName.toLowerCase().contains(query),
    );
  }

  void _clearSearch() {
    _search.clear();
    setState(() => _query = '');
  }

  Future<void> _load() {
    setState(() => _loading = true);
    return _fetch();
  }

  /// Loads the list; a failure keeps the previous entries and is reported.
  Future<void> _fetch() async {
    try {
      final entries = await loadFeedback(widget.controller);
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _loadError = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_entries != null) showProblem(context, e);
      setState(() => _loadError = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _open(FeedbackTicket ticket) async {
    await openPage<void>(
      context,
      FeedbackTicketScreen(
        controller: widget.controller,
        ticketId: ticket.id,
        admin: true,
        initial: ticket,
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    final query = _query.trim().toLowerCase();
    final ofKind = [
      for (final e in entries ?? const <FeedbackTicket>[])
        if ((_category == null || e.category == _category) &&
            _matchesSearch(e, query))
          e,
    ];
    int count(FeedbackStatus status) =>
        ofKind.where((e) => e.status == status).length;
    final fresh = ofKind.where((e) => e.isNew).length;
    final shown = [
      for (final e in ofKind)
        if (_status == null || e.status == _status) e,
    ];
    return AdminScaffold(
      controller: widget.controller,
      title: 'Feedback',
      actions: [
        IconButton(
          tooltip: 'Aktualisieren',
          onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
      body: (context) => PageSlivers(
        onRefresh: _load,
        slivers: (margin) {
          Widget box(Widget child, {double bottom = StageSpace.m}) =>
              SliverPadding(
                padding: margin + EdgeInsets.only(bottom: bottom),
                sliver: SliverToBoxAdapter(child: child),
              );
          if (entries == null) {
            return [
              box(
                _loadError == null
                    ? const LoadingRows()
                    : LoadError(
                        title: 'Feedback nicht geladen',
                        message: userMessage(_loadError!),
                        onRetry: _loading ? null : _load,
                      ),
              ),
            ];
          }
          return [
            box(
              SearchField(
                key: const ValueKey('feedback-admin-search'),
                controller: _search,
                hint: 'Nach Text oder Person suchen',
                onChanged: (value) => setState(() => _query = value),
              ),
              bottom: StageSpace.s,
            ),
            SliverToBoxAdapter(
              child: FilterChips<FeedbackStatus?>(
                scroll: true,
                padding: margin,
                options: [
                  for (final (value, label) in const [
                    (FeedbackStatus.open, 'Offen'),
                    (FeedbackStatus.answered, 'Wartet auf Rückmeldung'),
                    (FeedbackStatus.closed, 'Geschlossen'),
                  ])
                    FilterOption(value, label, count: count(value)),
                  FilterOption(null, 'Alle', count: ofKind.length),
                ],
                selected: _status,
                onSelected: (value) => setState(() => _status = value),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.only(
                top: FilterChips.runSpacing(context),
                bottom: StageSpace.m,
              ),
              sliver: SliverToBoxAdapter(
                child: FilterChips<String?>(
                  scroll: true,
                  padding: margin,
                  options: [
                    const FilterOption(null, 'Alle Arten'),
                    for (final category in feedbackCategories)
                      FilterOption(category, feedbackCategoryLabel(category)),
                  ],
                  selected: _category,
                  onSelected: (value) => setState(() => _category = value),
                ),
              ),
            ),
            if (fresh > 0)
              box(
                NoticeBar(
                  fresh == 1
                      ? '1 neues Feedback ist noch unbeantwortet.'
                      : '$fresh neue Feedbacks sind noch unbeantwortet.',
                  icon: Icons.fiber_new_outlined,
                ),
              ),
            if (shown.isEmpty)
              box(_empty(any: entries.isNotEmpty))
            else
              SliverRowSheet.builder(
                padding: margin,
                itemCount: shown.length,
                itemBuilder: (context, i) => _row(shown[i]),
              ),
          ];
        },
      ),
    );
  }

  Widget _empty({required bool any}) {
    final query = _query.trim();
    if (!any) {
      return const EmptyState(
        icon: Icons.feedback_outlined,
        title: 'Noch kein Feedback',
        message:
            'Was Mitglieder unter „Ich“ › „Feedback geben“ senden, erscheint '
            'hier.',
      );
    }
    if (query.isNotEmpty) {
      return EmptyState(
        icon: Icons.search_off_outlined,
        title: 'Keine Treffer',
        message: 'Kein Feedback passt zu „$query“.',
        action: OutlinedButton(
          onPressed: _clearSearch,
          child: const Text('Suche zurücksetzen'),
        ),
      );
    }
    final open = _status == FeedbackStatus.open;
    return EmptyState(
      icon: Icons.feedback_outlined,
      title: open ? 'Alles beantwortet' : 'Nichts in dieser Ansicht',
      message: open
          ? 'Kein Feedback wartet auf eine Antwort.'
          : 'Wähle oben eine andere Ansicht.',
    );
  }

  Widget _row(FeedbackTicket entry) {
    final date = entry.lastActivityAt;
    final answer = entry.lastAdminMessage;
    final last = entry.messages.lastOrNull;
    return FeedbackRow(
      key: ValueKey('feedback-${entry.id}'),
      ticket: entry,
      strong: entry.status == FeedbackStatus.open,
      quote: entry.messages.length > 1 && last != null && !last.fromAdmin
          ? 'Zuletzt: ${last.text}'
          : null,
      lines: [
        [
          entry.authorName.isEmpty ? 'Unbekannt' : entry.authorName,
          if (date != null) messageTime(date, widget.controller.now),
        ].join(' · '),
        [
          entry.messages.length == 1
              ? '1 Nachricht'
              : '${entry.messages.length} Nachrichten',
          if (answer != null)
            'Antwort von ${answer.authorName.isEmpty ? 'Theaterleitung' : answer.authorName}',
          if (entry.appVersion.isNotEmpty) 'Version ${entry.appVersion}',
          if (entry.platform.isNotEmpty) feedbackPlatformLabel(entry.platform),
        ].join(' · '),
      ],
      pills: [
        feedbackStatusPill(entry, admin: true),
        feedbackCategoryPill(context, entry.category),
      ],
      onTap: () => _open(entry),
    );
  }
}

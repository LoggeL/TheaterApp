import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/layout/breakpoints.dart';
import '../../../shared/nudges.dart';
import '../../../shared/widgets.dart';
import '../../casting/domain/casting.dart' show normalizeName;
import '../../events/domain/event_types.dart';
import '../../events/domain/rsvp_status.dart';
import '../../events/ui/event_style.dart';
import '../data/event_details_api.dart';
import '../data/response_groups.dart';
import '../domain/implicit_attendance.dart';
import 'event_line.dart';
import 'person_row.dart';
import 'remind_open.dart';
import 'whole_words.dart';

String memberResponseLabel(AppController c, TheaterEvent event, int memberId) {
  final eventId = event.id;
  final status = textValue(
    readJsonMap(c.memberAttendanceByEvent[eventId])[memberId.toString()],
    'open',
  );
  // Auto-accepted events: nobody owes an answer. Without an own one the
  // person attends implicitly, or counts as declined because an absence
  // covers the day (as in effectiveResponses).
  if (event.autoAccept && !hasResponse(status)) {
    return implicitAttendees(c, event).contains(memberId)
        ? 'Eingeplant'
        : RsvpStatus.fromWire('no').label;
  }
  final arrival = dateValue(
    readJsonMap(c.arrivalsByEvent[eventId])[memberId.toString()],
  );
  return status == 'late'
      ? 'Später · ${arrival == null ? 'Uhrzeit offen' : Fmt.time(arrival.toLocal())}'
      : RsvpStatus.fromWire(status).label;
}

/// How the implicit attendees of an auto-accepted [event] are reminded: the
/// server pushes "Du bist eingeplant" two days ahead, or right away for
/// events created or moved later, but never below two hours before the start.
/// Null when no such push goes out (other events, locked, no push set up).
String? plannedReminderNote(AppController c, TheaterEvent event) {
  final start = event.startsAt;
  if (!event.autoAccept ||
      event.locked ||
      start == null ||
      !c.pushConfigured ||
      !c.canRespondTo(event)) {
    return null;
  }
  final until = start.difference(c.now);
  if (until > const Duration(hours: 48)) {
    return 'Eingeplante werden zwei Tage vorher automatisch erinnert.';
  }
  return until > const Duration(hours: 2)
      ? 'Eingeplante wurden automatisch erinnert.'
      : null;
}

IconData _responseIcon(String status) => switch (status) {
  'yes' => Icons.thumb_up_alt,
  'late' => Icons.schedule,
  'no' => Icons.thumb_down_alt,
  _ => Icons.help_outline,
};

/// Who still has to answer, who is not coming and who is: the invitees of
/// one event by response, the open ones first.
class ResponsesView extends StatefulWidget {
  const ResponsesView({
    super.key,
    required this.controller,
    required this.event,
    this.initialFilter,
    this.showTitle = true,
    this.next = const [],
  });
  final AppController controller;
  final TheaterEvent event;

  /// The response shown at first; everyone when null.
  final String? initialFilter;

  /// Whether the event's title heads the page.
  final bool showTitle;

  /// Rows below the people that lead on to the next step.
  final List<Widget> next;

  @override
  State<ResponsesView> createState() => _ResponsesViewState();
}

class _ResponsesViewState extends State<ResponsesView> {
  /// Reading order on phones: what needs attention comes first.
  static const _stacked = ['open', 'no', 'late', 'yes'];

  /// Order of the filters and of the columns on wide screens.
  static const _columns = ['open', 'yes', 'late', 'no'];

  late String? _filter =
      widget.initialFilter == 'open' && widget.event.autoAccept
      ? null
      : widget.initialFilter;
  final Set<String> _collapsed = {};
  final _search = TextEditingController();
  String _query = '';
  bool _busy = false;

  /// Reasons, absences and the invitees from the server; null until loaded
  /// and in the demo, offline or on failure (the snapshot view stays).
  EventDetails? _details;

  // Grouping everyone and sorting is remembered: typing and folding rebuild
  // the page far more often than its data changes.
  (int, EventDetails?)? _groupedFor;
  late ResponseGroups _groups;
  final _haystack = <int, String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (widget.controller.isDemo) return;
    try {
      final details = await EventDetailsApi(
        widget.controller,
      ).load(widget.event.id);
      if (mounted) setState(() => _details = details);
    } catch (_) {
      // Keep showing what the snapshot knows.
    }
  }

  Future<void> _refresh() async {
    await Future.wait([
      refreshWithFeedback(context, widget.controller),
      _load(),
    ]);
  }

  TheaterEvent get _event =>
      widget.controller.eventById(widget.event.id) ?? widget.event;

  void _group(TheaterEvent event) {
    final key = (widget.controller.dataVersion, _details);
    if (key == _groupedFor) return;
    _groupedFor = key;
    _groups = ResponseGroups.of(widget.controller, event, details: _details);
    _haystack.clear();
  }

  List<TheaterMember> _matching(String status) {
    final words = normalizeName(_query).split(' ')
      ..removeWhere((w) => w.isEmpty);
    final people = _groups[status];
    if (words.isEmpty) return people;
    return [
      for (final m in people)
        if (words.every(
          (_haystack[m.id] ??= normalizeName(
            '${m.name} ${widget.controller.roleNames(m.roleIds)}',
          )).contains,
        ))
          m,
    ];
  }

  Future<void> _remind(TheaterEvent event) => remindOpenPeople(
    context,
    widget.controller,
    event,
    _groups['open'],
    onSending: (sending) {
      if (!mounted) return;
      setState(() => _busy = sending);
      if (!sending) unawaited(_load());
    },
  );

  @override
  Widget build(BuildContext context) {
    final event = _event;
    _group(event);
    return LayoutBuilder(
      builder: (context, constraints) {
        // The four groups side by side where there is room for them.
        final columns =
            _filter == null &&
            constraints.maxWidth >= Breakpoints.editorTwoColumn;
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: columns
                  ? Breakpoints.wideWidth
                  : Breakpoints.readableWidth,
            ),
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: _slivers(context, event, columns: columns),
              ),
            ),
          ),
        );
      },
    );
  }

  List<Widget> _slivers(
    BuildContext context,
    TheaterEvent event, {
    required bool columns,
  }) {
    final side = EdgeInsets.symmetric(horizontal: StageSpace.page(context));
    Widget box(Widget child, {double bottom = StageSpace.m}) => SliverPadding(
      padding: side.copyWith(bottom: bottom),
      sliver: SliverToBoxAdapter(child: child),
    );
    // Nobody owes an answer on auto-accepted events: no "open" group.
    List<String> known(List<String> order) => event.autoAccept
        ? [
            for (final s in order)
              if (s != 'open') s,
          ]
        : order;
    final total = _groups.total;
    final searching = _query.trim().isNotEmpty;
    final people = {
      for (final s in ResponseGroups.statuses)
        s: searching ? _matching(s) : _groups[s],
    };
    final visible = _filter != null
        ? [_filter!]
        : columns && !searching
        ? known(_columns)
        : [
            for (final s in known(columns ? _columns : _stacked))
              if (people[s]!.isNotEmpty || s == 'open' && !searching) s,
          ];
    final found = visible.any((s) => people[s]!.isNotEmpty);
    return [
      const SliverToBoxAdapter(child: SizedBox(height: StageSpace.s)),
      box(
        _Head(
          controller: widget.controller,
          event: event,
          groups: _groups,
          showTitle: widget.showTitle,
        ),
      ),
      if (total > 0)
        SliverPadding(
          padding: const EdgeInsets.only(bottom: StageSpace.s),
          sliver: SliverToBoxAdapter(
            child: FilterChips<String?>(
              scroll: true,
              padding: side,
              options: [
                FilterOption(null, 'Alle', count: total),
                for (final s in known(_columns))
                  FilterOption(
                    s,
                    RsvpStatus.fromWire(s).label,
                    count: _groups.count(s),
                  ),
              ],
              selected: _filter,
              onSelected: (status) => setState(() {
                _filter = status;
                _collapsed.remove(status);
              }),
            ),
          ),
        ),
      if (total >= AdminListPage.searchFrom || searching)
        box(
          SearchField(
            controller: _search,
            hint: 'Name oder Rolle suchen',
            onChanged: (value) => setState(() => _query = value),
          ),
        ),
      if (total == 0)
        box(
          const EmptyState(
            icon: Icons.groups_outlined,
            title: 'Niemand eingeladen',
            message: 'Für diesen Termin ist noch kein Publikum ausgewählt.',
          ),
        )
      else if (searching && !found)
        box(EmptyRow('Keine Treffer für „${_query.trim()}“.'))
      else if (columns)
        SliverPadding(
          padding: side.copyWith(bottom: StageSpace.m),
          sliver: SliverCrossAxisGroup(
            slivers: [
              for (final (i, s) in visible.indexed) ...[
                if (i > 0)
                  const SliverConstrainedCrossAxis(
                    maxExtent: StageSpace.m,
                    sliver: SliverToBoxAdapter(),
                  ),
                SliverCrossAxisExpanded(
                  flex: 1,
                  sliver: _section(context, event, s, people[s]!),
                ),
              ],
            ],
          ),
        )
      else
        for (final s in visible)
          SliverPadding(
            padding: side.copyWith(bottom: StageSpace.m),
            sliver: _section(context, event, s, people[s]!),
          ),
      if (widget.next.isNotEmpty)
        box(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionHead('Weiter planen', top: StageSpace.m),
              RowSheet(
                leading: !rowsWithoutIcons(context),
                children: widget.next,
              ),
            ],
          ),
          bottom: StageSpace.xxl,
        )
      else
        const SliverToBoxAdapter(child: SizedBox(height: StageSpace.xl)),
    ];
  }

  /// One response group on its own sheet: the head that folds it, for the
  /// open ones the reminder, then the people, built as they scroll into view.
  Widget _section(
    BuildContext context,
    TheaterEvent event,
    String status,
    List<TheaterMember> people,
  ) {
    final controller = widget.controller;
    final expanded = !_collapsed.contains(status);
    final last = _details?.lastRemindedAt ?? event.lastRemindedAt;
    final remindable =
        status == 'open' &&
        _groups.count('open') > 0 &&
        canRemindOpen(controller, event);
    final above = <Widget>[
      _SectionRow(
        status: status,
        count: people.length,
        expanded: expanded,
        onTap: () => setState(
          () => expanded ? _collapsed.add(status) : _collapsed.remove(status),
        ),
      ),
      if (remindable || (status == 'open' && last != null))
        _RemindRow(
          open: remindable ? _groups.count('open') : 0,
          lastReminded: last == null
              ? null
              : lastRemindedLabel(
                  last,
                  _details?.lastRemindedAt != null
                      ? _details!.remindCount
                      : event.remindCount,
                  controller.now,
                ),
          onRemind: _busy || remindedJustNow(controller, event, last)
              ? null
              : () => _remind(event),
        ),
      if (expanded && people.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: StageSpace.l),
          child: status == 'open'
              ? EmptyRow(
                  'Alle haben sich zurückgemeldet.',
                  icon: Icons.check,
                  iconColor: Theme.of(context).colorScheme.secondary,
                )
              : const EmptyRow('Niemand.'),
        ),
    ];
    return SliverRowSheet.builder(
      key: ValueKey('responses-$status'),
      itemCount: above.length + (expanded ? people.length : 0),
      itemBuilder: (context, i) {
        if (i < above.length) return above[i];
        final m = people[i - above.length];
        final arrival = _groups.arrivalOf(m.id);
        return ResponsePersonRow(
          controller: controller,
          member: m,
          status: status,
          detail: status == 'late'
              ? arrival == null
                    ? 'Uhrzeit offen'
                    : 'ab ${Fmt.time(arrival)} Uhr'
              : null,
          reason: status == 'no' ? _details?.reasons[m.id] : null,
          absent: _details?.absentIds.contains(m.id) ?? false,
          automatic: _groups.automatic.contains(m.id),
        );
      },
    );
  }
}

/// The event, the share of each response in the invited audience and what
/// is special about its answers.
class _Head extends StatelessWidget {
  const _Head({
    required this.controller,
    required this.event,
    required this.groups,
    required this.showTitle,
  });
  final AppController controller;
  final TheaterEvent event;
  final ResponseGroups groups;
  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final total = groups.total, automatic = groups.automatic.length;
    final open = groups.count('open'), declined = groups.count('no');
    final attending = groups.count('yes') + groups.count('late');
    final order = [
      for (final s in ResponseGroups.statuses)
        if (s != 'open' || !event.autoAccept) s,
    ];
    final note = plannedReminderNote(controller, event);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showTitle) ...[
          WholeWords(
            texts: [(event.title, StageText.detail)],
            child: Text(
              event.title,
              style: cancelledTitle(
                event,
                StageText.detail.copyWith(color: scheme.onSurface),
              ),
            ),
          ),
          const SizedBox(height: StageSpace.xs),
        ],
        Text(
          '${eventTypeLabel(event.kind)} · '
          '${eventMomentLong(event, controller.now)}',
          style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
        ),
        if (event.cancelled) ...[
          const SizedBox(height: StageSpace.m),
          const NoticeBar(
            'Dieser Termin ist abgesagt.',
            icon: Icons.event_busy_outlined,
            tone: NoticeTone.error,
          ),
        ] else if (event.locked) ...[
          const SizedBox(height: StageSpace.m),
          const NoticeBar(
            'Rückmeldungen sind geschlossen.',
            icon: Icons.lock_outline,
            tone: NoticeTone.neutral,
          ),
        ],
        const SizedBox(height: StageSpace.m),
        Semantics(
          label: [
            for (final s in order)
              '${groups.count(s)} ${RsvpStatus.fromWire(s).label}',
            if (automatic > 0) 'davon $automatic automatisch',
          ].join(', '),
          child: CustomPaint(
            size: const Size(double.infinity, 10),
            painter: _SharePainter([
              for (final s in order)
                if (s == 'yes') ...[
                  (groups.count('yes') - automatic, _color('yes', dark, 1)),
                  // The implicit share is drawn lighter.
                  (automatic, _color('yes', dark, .6)),
                ] else
                  (groups.count(s), _color(s, dark, s == 'open' ? .35 : 1)),
            ], empty: scheme.surfaceContainerHighest),
          ),
        ),
        const SizedBox(height: StageSpace.s),
        Text(
          total == 0
              ? 'Noch niemand eingeladen'
              : event.autoAccept
              ? [
                  '$attending dabei${automatic > 0 ? ', davon $automatic automatisch' : ''}',
                  if (declined > 0) '$declined abgesagt',
                ].join(' · ')
              : '${total - open} von $total haben sich zurückgemeldet',
          style: theme.textTheme.bodyMedium,
        ),
        if (note != null && total > 0) ...[
          const SizedBox(height: StageSpace.xs),
          Text(
            note,
            style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }

  static Color _color(String status, bool dark, double alpha) =>
      responseColor(status, dark: dark).withValues(alpha: alpha);
}

/// The shares side by side. Each is the same plain rounded rectangle as the
/// sheets and buttons: a shape of its own (or a clip) would make WebKit
/// compile another shader and stall the page when it first appears.
class _SharePainter extends CustomPainter {
  const _SharePainter(this.shares, {required this.empty});
  final List<(int, Color)> shares;
  final Color empty;

  static const _gap = 2.0, _corner = Radius.circular(3);

  @override
  void paint(Canvas canvas, Size size) {
    void draw(double x, double width, Color color) => canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(x, 0, width, size.height), _corner),
      Paint()..color = color,
    );
    final parts = [
      for (final share in shares)
        if (share.$1 > 0) share,
    ];
    if (parts.isEmpty) return draw(0, size.width, empty);
    final total = parts.fold(0, (sum, part) => sum + part.$1);
    final room = size.width - _gap * (parts.length - 1);
    var x = 0.0;
    for (final (count, color) in parts) {
      final width = room * count / total;
      draw(x, width, color);
      x += width + _gap;
    }
  }

  @override
  bool shouldRepaint(_SharePainter oldDelegate) =>
      empty != oldDelegate.empty || !listEquals(shares, oldDelegate.shares);
}

/// The head of a response group; tapping folds the group.
class _SectionRow extends StatelessWidget {
  const _SectionRow({
    required this.status,
    required this.count,
    required this.expanded,
    required this.onTap,
  });
  final String status;
  final int count;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = responseColor(
      status,
      dark: Theme.of(context).brightness == Brightness.dark,
    );
    final title = status == 'open'
        ? 'Noch keine Rückmeldung'
        : RsvpStatus.fromWire(status).label;
    final large = rowsWithoutIcons(context);
    return WholeWords(
      texts: [(title, StageText.rowStrong)],
      inset: large ? 110 : 160,
      child: SheetRow(
        leading: large
            ? null
            : Icon(_responseIcon(status), size: 22, color: color),
        title: title,
        titleMaxLines: null,
        strong: true,
        expanded: expanded,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            StatePill('$count', color: color),
            const SizedBox(width: StageSpace.xs),
            Icon(
              expanded ? Icons.expand_less : Icons.expand_more,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ],
        ),
        onTap: onTap,
      ),
    );
  }
}

/// The reminder for everyone without an answer, right below their heading.
class _RemindRow extends StatelessWidget {
  const _RemindRow({
    required this.open,
    required this.lastReminded,
    required this.onRemind,
  });

  /// People who can be reminded now; 0 hides the button.
  final int open;

  /// "Zuletzt erinnert: …" once anyone reminded the open people.
  final String? lastReminded;
  final VoidCallback? onRemind;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(StageSpace.m),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (open > 0)
          FilledButton.tonalIcon(
            key: const ValueKey('responses-remind'),
            onPressed: onRemind,
            icon: const Icon(Icons.notifications_active_outlined),
            label: Text(open == 1 ? 'Erinnern' : 'Alle $open erinnern'),
          ),
        if (lastReminded != null)
          Padding(
            padding: EdgeInsets.only(top: open > 0 ? StageSpace.s : 0),
            child: Text(
              lastReminded!,
              style: StageText.note.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    ),
  );
}

/// One invitee with their roles and what they said about the event.
class ResponsePersonRow extends StatelessWidget {
  const ResponsePersonRow({
    super.key,
    required this.controller,
    required this.member,
    required this.status,
    this.detail,
    this.reason,
    this.absent = false,
    this.automatic = false,
  });
  final AppController controller;
  final TheaterMember member;
  final String status;

  /// The arrival of someone who comes later; [reason] of a decline.
  final String? detail, reason;

  /// Whether they reported an absence for the day, and whether they attend
  /// implicitly (auto-accepted events).
  final bool absent, automatic;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = StageText.note.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final loud = StageText.note.copyWith(
      color: responseColor(status, dark: theme.brightness == Brightness.dark),
      fontWeight: FontWeight.w700,
    );
    final roles = controller.roleNames(member.roleIds);
    final notes = [
      if (detail != null) Text(detail!, style: loud),
      if (automatic) Text('automatisch', style: loud),
      if (reason != null) Text('Grund: $reason', style: loud),
      if (absent) Text('Abwesend gemeldet', style: loud),
      if (roles.isNotEmpty) Text(roles, style: quiet),
    ];
    return WholeWords(
      texts: [(member.name, StageText.row), (roles, StageText.note)],
      inset: SheetRow.textEdge() + StageSpace.m,
      child: SheetRow(
        leading: PersonAvatar(controller: controller, member: member),
        title: member.name,
        subtitleWidget: notes.isEmpty
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: notes,
              ),
      ),
    );
  }
}

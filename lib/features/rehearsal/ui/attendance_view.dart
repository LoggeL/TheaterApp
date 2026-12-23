import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/layout/breakpoints.dart';
import '../../../shared/widgets.dart';
import '../../casting/domain/casting.dart' show normalizeName;
import '../../events/domain/event_types.dart';
import 'attendance_draft.dart';
import 'event_line.dart';
import 'person_row.dart';
import 'whole_words.dart';

enum AttendanceFilter { all, unrecorded, present, absent }

/// Records who is there: one row per invitee with "Da" and "Fehlt". The
/// marks live in the [draft]; [AttendanceBar] saves them.
class AttendanceView extends StatefulWidget {
  const AttendanceView({
    super.key,
    required this.controller,
    required this.draft,
    required this.onScenes,
    this.showTitle = true,
  });
  final AppController controller;
  final AttendanceDraft draft;

  /// Saves what is marked and opens the scenes that can be played with it.
  final VoidCallback onScenes;

  /// Whether the event's title heads the page.
  final bool showTitle;

  @override
  State<AttendanceView> createState() => _AttendanceViewState();
}

class _AttendanceViewState extends State<AttendanceView> {
  final _search = TextEditingController();
  String _query = '';
  AttendanceFilter _filter = AttendanceFilter.all;

  /// The people shown. Chosen when the filter, the search or the invitees
  /// change, not while marking: under "Nicht erfasst" a row would otherwise
  /// vanish with the tap and the next tap hit the wrong person.
  List<TheaterMember> _visible = const [];

  /// The list as built last; the same widget again leaves its rows alone.
  Widget? _rows;
  (List<TheaterMember>, bool, bool, bool)? _rowsFor;

  @override
  void initState() {
    super.initState();
    widget.draft.people.addListener(_peopleChanged);
    _select();
  }

  @override
  void didUpdateWidget(AttendanceView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.draft != widget.draft) {
      oldWidget.draft.people.removeListener(_peopleChanged);
      widget.draft.people.addListener(_peopleChanged);
      _select();
    }
  }

  @override
  void dispose() {
    widget.draft.people.removeListener(_peopleChanged);
    _search.dispose();
    super.dispose();
  }

  void _peopleChanged() => setState(_select);

  void _select() {
    final words = normalizeName(_query).split(' ')
      ..removeWhere((w) => w.isEmpty);
    bool shown(TheaterMember m) {
      final present = widget.draft.markOf(m.id).value.present;
      if (!switch (_filter) {
        AttendanceFilter.all => true,
        AttendanceFilter.unrecorded => present == null,
        AttendanceFilter.present => present == true,
        AttendanceFilter.absent => present == false,
      }) {
        return false;
      }
      if (words.isEmpty) return true;
      final text = normalizeName(
        '${m.name} ${widget.controller.roleNames(m.roleIds)}',
      );
      return words.every(text.contains);
    }

    _visible = [
      for (final m in widget.draft.people.value)
        if (shown(m)) m,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final event = widget.draft.event;
    final people = widget.draft.people.value;
    final side = EdgeInsets.symmetric(horizontal: StageSpace.page(context));
    Widget box(Widget child, {double bottom = StageSpace.m}) => SliverPadding(
      padding: side.copyWith(bottom: bottom),
      sliver: SliverToBoxAdapter(child: child),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= Breakpoints.editorTwoColumn;
        final width = columns
            ? (constraints.maxWidth.clamp(0, Breakpoints.wideWidth)) / 2
            : constraints.maxWidth;
        // Below this the buttons leave too little room for a surname.
        final stacked = StageText.isLarge(context) || width < 356;
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: columns
                  ? Breakpoints.wideWidth
                  : Breakpoints.readableWidth,
            ),
            child: RefreshIndicator(
              onRefresh: () async {
                await refreshWithFeedback(context, widget.controller);
                if (mounted) setState(_select);
              },
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  const SliverToBoxAdapter(
                    child: SizedBox(height: StageSpace.s),
                  ),
                  box(_head(context, event)),
                  if (people.isNotEmpty && !event.cancelled)
                    box(_MarkCommitted(draft: widget.draft)),
                  if (people.isNotEmpty)
                    box(
                      SearchField(
                        controller: _search,
                        hint: 'Name oder Rolle suchen',
                        onChanged: (value) => setState(() {
                          _query = value;
                          _select();
                        }),
                      ),
                    ),
                  if (people.isNotEmpty)
                    SliverPadding(
                      padding: const EdgeInsets.only(bottom: StageSpace.s),
                      sliver: SliverToBoxAdapter(child: _filters(side)),
                    ),
                  if (people.isEmpty)
                    box(
                      const EmptyState(
                        icon: Icons.groups_outlined,
                        title: 'Niemand eingeladen',
                        message:
                            'Für diesen Termin ist noch kein Publikum ausgewählt.',
                      ),
                    )
                  else if (_visible.isEmpty)
                    box(
                      EmptyRow(
                        _query.trim().isNotEmpty
                            ? 'Keine Treffer für „${_query.trim()}“.'
                            : 'Niemand in diesem Filter.',
                      ),
                    )
                  else
                    SliverPadding(
                      padding: side,
                      sliver: _list(
                        columns: columns,
                        stacked: stacked,
                        locked: event.cancelled,
                      ),
                    ),
                  box(
                    Padding(
                      padding: const EdgeInsets.only(top: StageSpace.l),
                      child: ValueListenableBuilder(
                        valueListenable: widget.draft.totals,
                        builder: (context, totals, _) => _PageButton(
                          OutlinedButton.icon(
                            onPressed: totals.saving ? null : widget.onScenes,
                            icon: const Icon(Icons.playlist_add_check),
                            label: Text(
                              totals.unsaved == 0
                                  ? 'Spielbare Szenen ansehen'
                                  : 'Speichern und Szenen ansehen',
                            ),
                          ),
                        ),
                      ),
                    ),
                    bottom: StageSpace.xl,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _head(BuildContext context, TheaterEvent event) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showTitle) ...[
          WholeWords(
            texts: [(event.title, StageText.detail)],
            child: Text(
              event.title,
              style: StageText.detail.copyWith(color: scheme.onSurface),
            ),
          ),
          const SizedBox(height: StageSpace.xs),
        ],
        Text(
          '${eventTypeLabel(event.kind)} · '
          '${eventMomentLong(event, widget.controller.now)}',
          style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
        ),
        if (event.cancelled)
          const Padding(
            padding: EdgeInsets.only(top: StageSpace.m),
            child: NoticeBar(
              'Dieser Termin ist abgesagt.',
              detail: 'Für abgesagte Termine wird keine Anwesenheit erfasst.',
              icon: Icons.event_busy_outlined,
              tone: NoticeTone.error,
            ),
          ),
        ValueListenableBuilder(
          valueListenable: widget.draft.totals,
          builder: (context, totals, _) => totals.adopted
              ? const Padding(
                  padding: EdgeInsets.only(top: StageSpace.m),
                  child: NoticeBar(
                    'Aus den Zusagen übernommen. Bitte prüfen.',
                    key: ValueKey('attendance-auto'),
                    detail:
                        'Niemand hat erfasst: Die Zusagen gelten automatisch als da. Korrigieren geht jederzeit.',
                    icon: Icons.info_outline,
                    tone: NoticeTone.neutral,
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  /// One line that swipes sideways: its height stays the same whatever the
  /// numbers, so the list below never moves while marking.
  Widget _filters(EdgeInsets padding) => ValueListenableBuilder(
    valueListenable: widget.draft.totals,
    builder: (context, totals, _) => FilterChips<AttendanceFilter>(
      scroll: true,
      padding: padding,
      options: [
        FilterOption(AttendanceFilter.all, 'Alle', count: totals.people),
        FilterOption(
          AttendanceFilter.unrecorded,
          'Nicht erfasst',
          count: totals.unrecorded,
        ),
        FilterOption(AttendanceFilter.present, 'Da', count: totals.here),
        FilterOption(AttendanceFilter.absent, 'Fehlt', count: totals.away),
      ],
      selected: _filter,
      onSelected: (filter) => setState(() {
        _filter = filter;
        _select();
      }),
    ),
  );

  Widget _list({
    required bool columns,
    required bool stacked,
    required bool locked,
  }) {
    // Lists compare by identity: a new choice of people is a new list.
    final key = (_visible, columns, stacked, locked);
    if (_rows != null && key == _rowsFor) return _rows!;
    _rowsFor = key;
    final visible = _visible;
    Widget sheet(int from, int to) => SliverRowSheet.builder(
      itemCount: to - from,
      itemBuilder: (context, i) {
        final member = visible[from + i];
        return AttendanceRow(
          key: ValueKey('attendance-${member.id}'),
          controller: widget.controller,
          member: member,
          mark: widget.draft.markOf(member.id),
          stacked: stacked,
          onChanged: locked
              ? null
              : (value) => widget.draft.mark(member.id, value),
        );
      },
    );
    if (!columns || visible.length < 2) {
      return _rows = sheet(0, visible.length);
    }
    // Two sheets side by side, read down the left one first.
    final half = (visible.length + 1) ~/ 2;
    return _rows = SliverCrossAxisGroup(
      slivers: [
        SliverCrossAxisExpanded(flex: 1, sliver: sheet(0, half)),
        const SliverConstrainedCrossAxis(
          maxExtent: StageSpace.l,
          sliver: SliverToBoxAdapter(),
        ),
        SliverCrossAxisExpanded(flex: 1, sliver: sheet(half, visible.length)),
      ],
    );
  }
}

/// Records everyone who said yes in one go, then offers to take it back. It
/// keeps its place while marking, so that the list does not move.
class _MarkCommitted extends StatelessWidget {
  const _MarkCommitted({required this.draft});
  final AttendanceDraft draft;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: draft.totals,
    builder: (context, totals, _) {
      if (totals.committed == 0) return const SizedBox.shrink();
      final undo = totals.toMark == 0 && totals.undoable > 0;
      return _PageButton(
        FilledButton.tonalIcon(
          key: const ValueKey('attendance-committed'),
          onPressed: undo
              ? draft.undoCommitted
              : totals.toMark == 0
              ? null
              : draft.markCommitted,
          icon: Icon(undo ? Icons.undo : Icons.done_all),
          label: Text(
            undo
                ? totals.undoable == 1
                      ? '1 als da markiert · Rückgängig'
                      : '${totals.undoable} als da markiert · Rückgängig'
                : switch (totals.toMark) {
                    0 => 'Alle Zugesagten sind erfasst',
                    1 => '1 zugesagte Person als da markieren',
                    final n => '$n Zugesagte als da markieren',
                  },
          ),
        ),
      );
    },
  );
}

/// A button as wide as the page on phones, no wider than its text needs on
/// large screens.
class _PageButton extends StatelessWidget {
  const _PageButton(this.child);
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      MediaQuery.sizeOf(context).width < Breakpoints.compact
      ? SizedBox(width: double.infinity, child: child)
      : Align(alignment: AlignmentDirectional.centerStart, child: child);
}

/// One invitee with their answer and the choice "Da" or "Fehlt". Tapping
/// the selected choice again takes the record back.
class AttendanceRow extends StatelessWidget {
  const AttendanceRow({
    super.key,
    required this.controller,
    required this.member,
    required this.mark,
    required this.stacked,
    required this.onChanged,
  });
  final AppController controller;
  final TheaterMember member;
  final ValueListenable<AttendanceMark> mark;

  /// The choice goes below the name instead of beside it.
  final bool stacked;
  final ValueChanged<bool?>? onChanged;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: mark,
    builder: (context, mark, _) => _AttendanceRowContent(row: this, mark: mark),
  );
}

class _AttendanceRowContent extends StatelessWidget {
  const _AttendanceRowContent({required this.row, required this.mark});
  final AttendanceRow row;
  final AttendanceMark mark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onChanged = row.onChanged;
    MarkButton button(bool value, AccentTone tone) => MarkButton(
      label: value ? 'Da' : 'Fehlt',
      name: row.member.name,
      tone: tone,
      selected: mark.present == value,
      onTap: onChanged == null
          ? null
          : () => onChanged(mark.present == value ? null : value),
    );
    final here = button(true, StageTheme.greenTone);
    final away = button(false, StageTheme.redTone);
    return WholeWords(
      texts: [(row.member.name, StageText.row), (mark.note, StageText.note)],
      inset: SheetRow.textEdge() + StageSpace.m,
      child: SheetRow(
        leading: PersonAvatar(controller: row.controller, member: row.member),
        title: row.member.name,
        subtitleWidget: Row(
          children: [
            Flexible(
              child: Text(
                mark.note,
                style: StageText.note.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            // A dot instead of words, with its place kept free: the row
            // keeps its height when marked, whatever the note.
            const SizedBox(width: 6),
            SizedBox(
              width: 7,
              child: mark.unsaved
                  ? Icon(
                      Icons.circle,
                      size: 7,
                      color: theme.colorScheme.primary,
                      semanticLabel: 'nicht gespeichert',
                    )
                  : null,
            ),
          ],
        ),
        trailing: row.stacked
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  here,
                  const SizedBox(width: StageSpace.s),
                  away,
                ],
              ),
        below: row.stacked
            ? Row(
                children: [
                  Expanded(child: here),
                  const SizedBox(width: StageSpace.s),
                  Expanded(child: away),
                ],
              )
            : null,
      ),
    );
  }
}

/// One of the two choices of an [AttendanceRow], 44 high.
class MarkButton extends StatelessWidget {
  const MarkButton({
    super.key,
    required this.label,
    required this.name,
    required this.tone,
    required this.selected,
    required this.onTap,
  });
  final String label, name;
  final AccentTone tone;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final foreground = selected
        ? theme.brightness == Brightness.dark
              ? StageTheme.ink
              : Colors.white
        : scheme.onSurfaceVariant;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      enabled: onTap != null,
      label: '$label, $name',
      excludeSemantics: true,
      onTap: onTap,
      child: Ink(
        // As thick as the border of the other state: nothing moves on a tap.
        padding: EdgeInsets.all(selected ? 1 : 0),
        decoration: BoxDecoration(
          color: selected ? tone.of(theme.brightness) : null,
          borderRadius: StageRadius.controlAll,
          border: selected ? null : Border.all(color: scheme.outlineVariant),
        ),
        child: InkWell(
          borderRadius: StageRadius.controlAll,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 50, minHeight: 42),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: StageSpace.m),
                child: Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  style: StageText.button.copyWith(color: foreground),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Stays at the bottom while scrolling: the sums and the save action.
class AttendanceBar extends StatelessWidget {
  const AttendanceBar({super.key, required this.draft, required this.onSave});
  final AttendanceDraft draft;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: draft.totals,
    builder: (context, totals, _) {
      final unsaved = totals.unsaved;
      return BottomActionBar(
        key: const ValueKey('attendance-save-bar'),
        maxWidth: MediaQuery.sizeOf(context).width >= Breakpoints.wideWidth
            ? Breakpoints.wideWidth
            : Breakpoints.readableWidth,
        message:
            '${totals.here} da · ${totals.away == 1 ? '1 fehlt' : '${totals.away} fehlen'} · '
            '${totals.unrecorded} nicht erfasst',
        detail: totals.saving
            ? 'Wird gespeichert …'
            : unsaved == 1
            ? '1 Änderung noch nicht gespeichert'
            : unsaved > 1
            ? '$unsaved Änderungen noch nicht gespeichert'
            : totals.queued
            ? 'Auf diesem Gerät vorgemerkt'
            : 'Alles gespeichert',
        action: FilledButton(
          onPressed: totals.saving || unsaved == 0 ? null : onSave,
          child: const Text('Speichern'),
        ),
      );
    },
  );
}

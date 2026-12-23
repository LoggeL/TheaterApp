import 'package:flutter/material.dart';

import '../../app/theme/stage_tokens.dart';
import '../../core/app_controller.dart';
import '../../features/casting/domain/casting.dart' show normalizeName;
import '../feedback.dart';
import '../layout/breakpoints.dart';
import 'admin_page.dart';
import 'empty_state.dart';
import 'filter_chips.dart';
import 'load_state.dart';
import 'notice_bar.dart';
import 'page_header.dart';
import 'row_sheet.dart';
import 'whole_words.dart';

/// One filter of an [AdminListPage]; without a [test] it shows everything.
class ListFilter<T> {
  const ListFilter(this.label, [this.test]);
  final String label;
  final bool Function(T item)? test;
}

/// A management list: search, one row of filters with counts, lazily built
/// rows on shared sheets, and the same empty, loading and error states
/// everywhere.
///
/// The page owns the search text and the selected filter. [items] come
/// sorted; pass the same list object while nothing changed, then neither the
/// counts nor the search run again.
class AdminListPage<T> extends StatefulWidget {
  const AdminListPage({
    super.key,
    required this.controller,
    required this.title,
    required this.items,
    required this.row,
    this.permission,
    this.searchText,
    this.searchHint = 'Suchen',
    this.filters = const [],
    this.initialFilter = 0,
    this.moreFilters,
    this.moreFiltersActive = 0,
    this.total,
    this.onResetMore,
    this.sectionOf,
    this.leadingRows = true,
    this.header = const [],
    this.footer = const [],
    this.createLabel,
    this.createIcon = Icons.add,
    this.onCreate,
    required this.emptyTitle,
    this.emptyMessage = '',
    this.emptyIcon = Icons.inbox_outlined,
    this.loading = false,
    this.error,
    this.onRetry,
    this.staleNote,
    this.onRefresh,
    this.actions,
  });
  final AppController controller;
  final String title;

  /// Null while loading for the first time.
  final List<T>? items;

  /// Usually a [SheetRow]; give it a key when the order can change.
  final Widget Function(BuildContext context, T item) row;

  /// See [AdminScaffold.permission].
  final String? permission;

  /// What the search looks through; without it there is no search. The field
  /// appears from [searchFrom] entries on.
  final String Function(T item)? searchText;
  final String searchHint;
  final List<ListFilter<T>> filters;
  final int initialFilter;

  /// Opens a sheet with further filters. The caller applies them to [items]
  /// and tells how many are active; [onResetMore] clears them.
  final VoidCallback? moreFilters, onResetMore;
  final int moreFiltersActive;

  /// How many entries there are before the caller's own filters; the length
  /// of [items] when not set.
  final int? total;

  /// Heading above the entries that share it, e.g. their month. Entries of a
  /// section have to follow each other.
  final String Function(T item)? sectionOf;

  /// See [RowSheet.leading].
  final bool leadingRows;

  /// Widgets above the search and below the list.
  final List<Widget> header, footer;

  /// The create action: a floating button on phones, in the app bar on wide
  /// screens, and in the empty state.
  final String? createLabel;
  final IconData createIcon;
  final VoidCallback? onCreate;

  /// While there are no entries at all, e.g. "Noch keine Formulare".
  final String emptyTitle, emptyMessage;
  final IconData emptyIcon;
  final bool loading;
  final String? error;
  final VoidCallback? onRetry;

  /// Offline, e.g. "Stand von 18:42".
  final String? staleNote;

  /// See [AdminPage.onRefresh].
  final Future<void> Function()? onRefresh;
  final List<Widget>? actions;

  static const int searchFrom = 10;

  @override
  State<AdminListPage<T>> createState() => _AdminListPageState<T>();
}

class _AdminListPageState<T> extends State<AdminListPage<T>> {
  final _search = TextEditingController();
  String _query = '';
  late int _filter = widget.initialFilter;

  // Remembered per list of items: the page rebuilds far more often than its
  // data changes.
  List<T>? _countedFor;
  List<int> _counts = const [];
  List<String>? _haystack;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _reset() {
    _search.clear();
    setState(() {
      _query = '';
      _filter = widget.initialFilter;
    });
    if (widget.moreFiltersActive > 0) widget.onResetMore?.call();
  }

  void _prepare(List<T> items) {
    if (identical(items, _countedFor) &&
        _counts.length == widget.filters.length) {
      return;
    }
    _countedFor = items;
    _haystack = null;
    _counts = [
      for (final filter in widget.filters)
        filter.test == null ? items.length : items.where(filter.test!).length,
    ];
  }

  /// What the selected filter keeps; null for all.
  bool Function(T item)? get _test =>
      _filter < widget.filters.length ? widget.filters[_filter].test : null;

  List<T> _visible(List<T> items) {
    final test = _test;
    final words = normalizeName(_query).split(' ')
      ..removeWhere((w) => w.isEmpty);
    if (test == null && words.isEmpty) return items;
    final haystack = words.isEmpty
        ? null
        : _haystack ??= [
            for (final item in items) normalizeName(widget.searchText!(item)),
          ];
    return [
      for (final (i, item) in items.indexed)
        if ((test == null || test(item)) &&
            (haystack == null || words.every(haystack[i].contains)))
          item,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= Breakpoints.rail;
    final create = widget.onCreate != null && widget.createLabel != null;
    return AdminScaffold(
      controller: widget.controller,
      title: widget.title,
      permission: widget.permission,
      actions: [
        ...?widget.actions,
        if (create && wide)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: StageSpace.l),
            child: FilledButton.icon(
              onPressed: widget.onCreate,
              icon: Icon(widget.createIcon),
              label: Text(widget.createLabel!),
            ),
          ),
      ],
      floatingActionButton: create && !wide ? _createButton(context) : null,
      body: (context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: Breakpoints.readableWidth,
          ),
          child: RefreshIndicator(
            onRefresh:
                widget.onRefresh ??
                () => refreshWithFeedback(context, widget.controller),
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: _slivers(context, room: create && !wide),
            ),
          ),
        ),
      ),
    );
  }

  /// With its label as long as that leaves part of the list beside it free.
  Widget _createButton(BuildContext context) {
    final label = widget.createLabel!;
    const around = 72.0;
    final room = MediaQuery.sizeOf(context).width * .75 - around;
    return StageText.isLarge(context) &&
            !WholeWords.labelsFit(context, room, [label], StageText.button)
        ? FloatingActionButton(
            onPressed: widget.onCreate,
            child: Icon(widget.createIcon, semanticLabel: label),
          )
        : FloatingActionButton.extended(
            onPressed: widget.onCreate,
            icon: Icon(widget.createIcon),
            label: Text(label),
          );
  }

  List<Widget> _slivers(BuildContext context, {required bool room}) {
    final side = StageSpace.page(context);
    final inset = EdgeInsets.symmetric(horizontal: side);
    Widget box(Widget child, {double bottom = StageSpace.m}) => SliverPadding(
      padding: inset.copyWith(bottom: bottom),
      sliver: SliverToBoxAdapter(child: child),
    );
    final all = widget.items;
    if (all != null) _prepare(all);
    final shown = all == null ? const <Never>[] : _visible(all);
    final total = widget.total ?? all?.length ?? 0;
    // Also while the caller's filters leave nothing: the way out of them.
    final any = total > 0 || widget.moreFiltersActive > 0;
    final narrowed =
        _query.trim().isNotEmpty ||
        // „Alle“ narrows nothing, even where the page starts with less.
        (_filter != widget.initialFilter && _test != null) ||
        widget.moreFiltersActive > 0;
    return [
      const SliverToBoxAdapter(child: SizedBox(height: StageSpace.s)),
      for (final child in widget.header) box(child),
      if (widget.staleNote != null)
        box(
          NoticeBar(
            widget.staleNote!,
            icon: Icons.cloud_off_outlined,
            tone: NoticeTone.neutral,
          ),
        ),
      if (all != null && widget.error != null)
        box(
          NoticeBar(
            widget.error!,
            icon: Icons.error_outline,
            tone: NoticeTone.error,
            actionLabel: widget.onRetry == null ? null : 'Erneut versuchen',
            onAction: widget.onRetry,
          ),
        ),
      if (all != null &&
          widget.searchText != null &&
          (total >= AdminListPage.searchFrom || _query.isNotEmpty))
        box(
          SearchField(
            controller: _search,
            hint: widget.searchHint,
            onChanged: (value) => setState(() => _query = value),
          ),
        ),
      if (all != null &&
          any &&
          (widget.filters.length > 1 || widget.moreFilters != null))
        SliverPadding(
          padding: const EdgeInsets.only(bottom: StageSpace.s),
          sliver: SliverToBoxAdapter(
            child: FilterChips<int>(
              scroll: true,
              padding: inset,
              options: [
                for (final (i, filter) in widget.filters.indexed)
                  FilterOption(i, filter.label, count: _counts[i]),
              ],
              selected: _filter,
              onSelected: (i) => setState(() => _filter = i),
              trailing: widget.moreFilters == null
                  ? null
                  : ActionChip(
                      avatar: const Icon(Icons.tune, size: 18),
                      label: Text(
                        widget.moreFiltersActive == 0
                            ? 'Filter'
                            : 'Filter (${widget.moreFiltersActive})',
                      ),
                      onPressed: widget.moreFilters,
                    ),
            ),
          ),
        ),
      if (all == null)
        box(
          widget.error != null && !widget.loading
              ? LoadError(message: widget.error!, onRetry: widget.onRetry)
              : LoadingRows(count: 5, leading: widget.leadingRows),
        )
      else if (shown.isEmpty)
        box(_empty(narrowed: narrowed && any))
      else ...[
        if (narrowed)
          box(
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${shown.length} von $total',
                    style: StageText.note.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _reset,
                  child: const Text('Zurücksetzen'),
                ),
              ],
            ),
            bottom: 0,
          ),
        ..._sheets(shown, inset),
      ],
      for (final child in widget.footer)
        SliverPadding(
          padding: inset.copyWith(top: StageSpace.l),
          sliver: SliverToBoxAdapter(child: child),
        ),
      // Room below the last row for the create button.
      SliverToBoxAdapter(
        child: SizedBox(
          height:
              (room ? 96 : StageSpace.xxl) +
              MediaQuery.paddingOf(context).bottom,
        ),
      ),
    ];
  }

  Iterable<Widget> _sheets(List<T> shown, EdgeInsets inset) sync* {
    SliverRowSheet sheet(int from, int to) => SliverRowSheet.builder(
      padding: inset,
      leading: widget.leadingRows,
      itemCount: to - from,
      itemBuilder: (context, i) => widget.row(context, shown[from + i]),
    );
    final sectionOf = widget.sectionOf;
    if (sectionOf == null) {
      yield sheet(0, shown.length);
      return;
    }
    var from = 0;
    while (from < shown.length) {
      final title = sectionOf(shown[from]);
      var to = from + 1;
      while (to < shown.length && sectionOf(shown[to]) == title) {
        to++;
      }
      yield SliverPadding(
        padding: inset,
        sliver: SliverToBoxAdapter(
          child: SectionHead(title, top: from == 0 ? StageSpace.s : 24),
        ),
      );
      yield sheet(from, to);
      from = to;
    }
  }

  Widget _empty({required bool narrowed}) {
    if (narrowed) {
      final query = _query.trim();
      return EmptyState(
        icon: Icons.search_off,
        title: query.isEmpty
            ? 'Nichts gefunden'
            : 'Nichts gefunden für „$query“',
        action: OutlinedButton(
          onPressed: _reset,
          child: const Text('Zurücksetzen'),
        ),
      );
    }
    return EmptyState(
      icon: widget.emptyIcon,
      title: widget.emptyTitle,
      message: widget.emptyMessage,
      action: widget.onCreate == null || widget.createLabel == null
          ? null
          : FilledButton(
              onPressed: widget.onCreate,
              child: Text(widget.createLabel!),
            ),
    );
  }
}

/// The search field above a list, with a button to clear it.
class SearchField extends StatelessWidget {
  const SearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.autofocus = false,
  });
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final bool autofocus;
  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    autofocus: autofocus,
    textInputAction: TextInputAction.search,
    onChanged: onChanged,
    decoration: InputDecoration(
      hintText: hint,
      prefixIcon: const Icon(Icons.search),
      suffixIcon: ValueListenableBuilder(
        valueListenable: controller,
        builder: (context, value, _) => value.text.isEmpty
            ? const SizedBox.shrink()
            : IconButton(
                tooltip: 'Suche löschen',
                icon: const Icon(Icons.close),
                onPressed: () {
                  controller.clear();
                  onChanged('');
                },
              ),
      ),
    ),
  );
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../domain/planning/note_list.dart';
import '../../../domain/planning/source_memo.dart';
import '../../../domain/script_editor.dart';
import '../../../domain/story/story_search.dart';
import '../../planning/notes_panel.dart' show lineLabel;
import '../kit/kit.dart';
import 'folder_choice.dart';
import 'group_head.dart';
import 'notebook.dart';
import 'page_groups.dart';
import 'page_row.dart';

/// The pages of the notebook by folder, what a search finds in them, and the
/// notes pinned to the text.
class NotebookList extends StatefulWidget {
  const NotebookList({
    super.key,
    required this.notebook,
    required this.book,
    required this.shown,
    required this.wide,
  });
  final Notebook notebook;
  final StoryBook book;

  /// The page beside the list; null where rows open one.
  final String? shown;
  final bool wide;

  @override
  State<NotebookList> createState() => NotebookListState();
}

/// A line of the list, by what tells it from the others.
sealed class _Line {
  const _Line(this.id);
  final String id;
}

class _HeadLine extends _Line {
  _HeadLine(this.group, this.count, {required this.folded})
    : super('head ${group.id}');
  final PageGroup group;
  final int count;
  final bool folded;
}

class _PageLine extends _Line {
  _PageLine(this.page, {this.group, this.hit}) : super('page ${page.id}');
  final StoryCard page;
  final PageGroup? group;
  final StoryHit? hit;
}

class _NoteLine extends _Line {
  _NoteLine(this.note, this.place) : super('note ${note.note.id}');
  final PlacedNote note;
  final String place;
}

class _WordLine extends _Line {
  const _WordLine(this.text) : super('words');
  final String text;
}

typedef _Built = ({StoryCard page, Object looks, Widget widget});

class NotebookListState extends State<NotebookList> {
  final _scroll = ScrollController();
  final _search = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'notebook search');
  final _rows = <String, FocusNode>{};
  final _dragging = ValueNotifier<String?>(null);
  EdgeDraggingAutoScroller? _edge;

  /// Rows as last built: one stays as it is while others change.
  final _built = <String, _Built>{};
  List<_Line> _lines = const [];

  Notebook get _notebook => widget.notebook;
  ScriptEditor get _editor => _notebook.editor;

  static const _textId = 'text';

  @override
  void initState() {
    super.initState();
    _notebook.addListener(_changed);
    _editor.notes.addListener(_changed);
    _dragging.addListener(_dragEnded);
    _arrange();
    _revealSoon();
  }

  @override
  void didUpdateWidget(NotebookList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.notebook != widget.notebook) {
      oldWidget.notebook
        ..removeListener(_changed)
        ..editor.notes.removeListener(_changed);
      _notebook.addListener(_changed);
      _editor.notes.addListener(_changed);
      _built.clear();
    }
    _arrange();
    if (oldWidget.shown != widget.shown) _revealSoon();
  }

  @override
  void dispose() {
    _notebook.removeListener(_changed);
    _editor.notes.removeListener(_changed);
    _edge?.stopAutoScroll();
    // Not thrown away: a page on its way is let go after this.
    _dragging.removeListener(_dragEnded);
    for (final node in _rows.values) {
      node.dispose();
    }
    _search.dispose();
    _searchFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (_notebook.query.isEmpty && _search.text.isNotEmpty) _search.clear();
    setState(_arrange);
  }

  // ------------------------------------------------------- What is listed

  late final _notes = SourceMemo(
    (source) => (
      open: arrangeNotes(source),
      done: arrangeNotes(source, done: true),
      roles: {for (final role in source.roles) role.id: role},
    ),
    notes: true,
  );

  ({StoryBook book, String query, List<StoryHit> hits})? _found;

  List<StoryHit> _hits(String query) {
    final last = _found;
    if (last != null && last.query == query && last.book == widget.book) {
      return last.hits;
    }
    final hits = searchStory(widget.book, query, kinds: const {CardKind.page});
    _found = (book: widget.book, query: query, hits: hits);
    return hits;
  }

  /// With the one that has no word yet, where it can be seen.
  List<StoryCard> get _pages => [
    if (widget.wide) ?_notebook.blank,
    ...widget.book.pages,
  ];

  String get _state => _notebook.state;

  void _arrange() {
    final query = _notebook.query.trim();
    final lines = <_Line>[];
    if (query.isNotEmpty) {
      for (final hit in _hits(query)) {
        final id = hit.ref.substring(hit.ref.indexOf(':') + 1);
        if (widget.book.card(id) case final page?) {
          lines.add(_PageLine(page, hit: hit));
        }
      }
    } else {
      final groups = PageGroup.of(_pages, state: _state);
      // One pile needs no name.
      final plain =
          groups.length == 1 &&
          groups.single.folder == '' &&
          _margin('').isEmpty;
      for (final group in groups) {
        final named = group.title.isNotEmpty && !plain;
        final folded = named && _notebook.isFolded(group.id);
        if (named) {
          lines.add(_HeadLine(group, group.pages.length, folded: folded));
        }
        if (!folded) {
          for (final page in group.pages) {
            lines.add(_PageLine(page, group: group));
          }
        }
      }
      if (_state.isNotEmpty && lines.firstOrNull is! _PageLine) {
        lines.insert(
          0,
          _WordLine(
            _state == 'question' ? 'Alles beantwortet.' : 'Alles abgehakt.',
          ),
        );
      }
    }
    if (_state.isEmpty || query.isNotEmpty) {
      final notes = _margin(query);
      if (notes.isNotEmpty) {
        final group = PageGroup(_textId, 'Am Text', const []);
        final folded = query.isEmpty && _notebook.isFolded(_textId);
        lines.add(_HeadLine(group, notes.length, folded: folded));
        if (!folded) lines.addAll(notes);
      }
    }
    if (lines.isEmpty && query.isNotEmpty) {
      lines.add(const _WordLine('Nichts gefunden.'));
    }
    _lines = lines;
    _forget();
  }

  /// The notes in the margin, in the order of the play. They are kept there;
  /// here is only the way to them. A search also finds those that are done.
  List<_NoteLine> _margin(String query) {
    if (_editor.source.notes.isEmpty) return const [];
    final notes = _notes.of(_editor.source), last = _marginOf;
    if (last != null && last.query == query && identical(last.of, notes.open)) {
      return last.lines;
    }
    final words = query.split(RegExp(r'\s+'));
    final lines = [
      for (final group in [...notes.open, if (query.isNotEmpty) ...notes.done])
        for (final note in group.notes)
          if (query.isEmpty ||
              words.every((word) => marksOf(note.note.text, word).isNotEmpty))
            _NoteLine(
              note,
              [
                group.title,
                if (note.block case final block?)
                  lineLabel(block, notes.roles, length: 40)
                else if (note.role case final role?)
                  role.name,
              ].join(' · '),
            ),
    ];
    _marginOf = (of: notes.open, query: query, lines: lines);
    return lines;
  }

  ({Object of, String query, List<_NoteLine> lines})? _marginOf;

  void _forget() {
    if (_rows.length + _built.length < 400) return;
    final there = {for (final line in _lines) line.id};
    _built.removeWhere((id, _) => !there.contains('page $id'));
    final gone = [
      for (final MapEntry(:key, :value) in _rows.entries)
        if (!there.contains(key) && value.context == null) key,
    ];
    for (final id in gone) {
      _rows.remove(id)!.dispose();
    }
  }

  // ------------------------------------------------------ Going through it

  FocusNode _nodeOf(String line) =>
      _rows[line] ??= FocusNode(debugLabel: 'notebook $line');

  /// The page that is shown is in the list and in sight.
  void _revealSoon() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final id = widget.shown;
    if (!mounted || id == null) return;
    if (!_lines.any((line) => line.id == 'page $id') &&
        _notebook.query.isEmpty) {
      final group = PageGroup.of(
        _pages,
        state: _state,
      ).where((g) => g.pages.any((page) => page.id == id)).firstOrNull;
      if (group == null) {
        // It is another kind of page than the list is about.
        if (_notebook.page(id) != null) _notebook.state = '';
        return;
      }
      _notebook.fold(group.id, false);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _show('page $id'));
    WidgetsBinding.instance.scheduleFrame();
  });

  void _show(String line, {bool again = true}) {
    if (!mounted || !_scroll.hasClients) return;
    final row = _rows[line]?.context;
    if (row == null) {
      final at = _lines.indexWhere((l) => l.id == line);
      if (at < 0 || !again) return;
      // Too far away to be built: about there, then exactly.
      final position = _scroll.position;
      final whole = position.maxScrollExtent + position.viewportDimension;
      _scroll.jumpTo(
        (whole * at / _lines.length - position.viewportDimension / 2).clamp(
          0.0,
          position.maxScrollExtent,
        ),
      );
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _show(line, again: false),
      );
      return;
    }
    for (final policy in const [
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    ]) {
      Scrollable.ensureVisible(row, alignmentPolicy: policy);
    }
  }

  void _open(String id) => _notebook.desk.page.value = id;

  /// Puts the caret into the search.
  void search() => _searchFocus.requestFocus();

  /// Gives the keys to the row of the page that is shown, or to the first.
  void enter() =>
      _go(_lines.any((line) => line.id == 'page ${widget.shown}') ? 0 : 1);

  /// To the next page of the list. Beside it that is shown at once.
  void _go(int by) {
    final pages = _lines.whereType<_PageLine>().toList();
    if (pages.isEmpty) return;
    final focused = pages.indexWhere(
      (line) => _rows[line.id]?.hasPrimaryFocus ?? false,
    );
    final from = focused >= 0
        ? focused
        : pages.indexWhere((line) => line.page.id == widget.shown);
    final to = from < 0
        ? (by > 0 ? 0 : pages.length - 1)
        : (from + by).clamp(0, pages.length - 1);
    _focusOn(pages[to].page.id);
  }

  void _focusOn(String id) {
    if (widget.wide) _open(id);
    _nodeOf('page $id').requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _show('page $id');
      final node = _nodeOf('page $id');
      if (!node.hasFocus) node.requestFocus();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  String? get _focused => _lines
      .whereType<_PageLine>()
      .where((line) => _rows[line.id]?.hasPrimaryFocus ?? false)
      .firstOrNull
      ?.page
      .id;

  /// Keys of the list; those of a text field are its own.
  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance, key = event.logicalKey;
    if (keys.isControlPressed || keys.isMetaPressed || keys.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    final up = key == LogicalKeyboardKey.arrowUp;
    final down = key == LogicalKeyboardKey.arrowDown;
    if (_searchFocus.hasFocus) {
      if (down && !keys.isAltPressed) {
        enter();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.escape && _search.text.isNotEmpty) {
        _notebook.query = '';
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    final id = _focused;
    if (id == null) return KeyEventResult.ignored;
    if (up || down) {
      keys.isAltPressed ? _step(id, up ? -1 : 1) : _go(up ? -1 : 1);
      return KeyEventResult.handled;
    }
    if (keys.isAltPressed) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      _notebook.write(id);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.backspace) {
      if (event is KeyDownEvent) _delete(id);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // --------------------------------------------------- What a page can do

  PageGroup? _groupOf(String id) => _lines
      .whereType<_PageLine>()
      .where((line) => line.page.id == id)
      .firstOrNull
      ?.group;

  /// The group a page would step into from [group], beyond its end.
  PageGroup? _beside(PageGroup group, int by) {
    final folders = [
      for (final group in PageGroup.of(widget.book.pages, state: _state))
        if (group.folder != null) group,
    ];
    final at = folders.indexWhere((g) => g.id == group.id);
    return at < 0 || at + by < 0 ? null : folders.elementAtOrNull(at + by);
  }

  bool _canStep(String id, int by) {
    final group = _groupOf(id);
    if (group == null || _editor.card(id) == null) return false;
    final to = group.pages.indexWhere((page) => page.id == id) + by;
    return to >= 0 && to < group.pages.length || _beside(group, by) != null;
  }

  /// One place up or down, at the end of a folder into the next one.
  void _step(String id, int by) {
    if (!_canStep(id, by)) return;
    var group = _groupOf(id)!;
    final to = group.pages.indexWhere((page) => page.id == id) + by;
    final int place;
    if (to >= 0 && to < group.pages.length) {
      final after = by > 0 ? to : to - 1;
      _notebook.place(
        id,
        group,
        after: after < 0 ? null : group.pages[after].id,
      );
      place = to + 1;
    } else {
      group = _beside(group, by)!;
      _notebook
        ..fold(group.id, false)
        ..place(id, group, after: by < 0 ? group.pages.lastOrNull?.id : null);
      place = by < 0 ? group.pages.length + 1 : 1;
    }
    announce(
      context,
      group.title.isEmpty
          ? 'An Stelle $place'
          : '${group.title}, an Stelle $place',
    );
    _keepFocus(id);
  }

  /// Another place in the list is another widget for the framework.
  void _keepFocus(String id) {
    if (!(_rows['page $id']?.hasFocus ?? false)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _nodeOf('page $id').requestFocus();
      _show('page $id');
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  Future<void> _file(String id) async {
    final page = _editor.card(id);
    if (page == null) return;
    final folder = await pickFolder(
      context,
      page: StoryBook.cardLabel(page),
      current: folderOf(page),
      folders: allFolders(widget.book.pages),
    );
    if (folder == null || !mounted) return;
    final to = _notebook.folderNamed(folder);
    if (to == folderOf(page)) return;
    _notebook.change(id, {'folder': to});
    announce(
      context,
      to.isEmpty ? 'Liegt jetzt in keiner Mappe' : 'Liegt jetzt in $to',
    );
  }

  void _delete(String id) {
    if (_editor.card(id) == null) return;
    final pages = [for (final line in _lines.whereType<_PageLine>()) line.page];
    final at = pages.indexWhere((page) => page.id == id);
    final next =
        pages.elementAtOrNull(at + 1) ??
        (at > 0 ? pages.elementAtOrNull(at - 1) : null);
    final focused = _focused == id;
    if (widget.shown == id) _notebook.desk.page.value = next?.id;
    _editor.deleteCard(id);
    if (focused && next != null) _focusOn(next.id);
    showUndo(ScaffoldMessenger.of(context), _editor, 'Notiz gelöscht');
  }

  List<DeskAction> _actions(String id) {
    final page = _notebook.page(id);
    if (page == null) return const [];
    final there = _editor.card(id) != null;
    final movable = _groupOf(id) != null && there;
    return [
      DeskAction(
        page.pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
        page.pinned ? 'Nicht mehr anheften' : 'Anheften',
        () => _notebook.change(id, {'pinned': !page.pinned}),
      ),
      if (page.state.isNotEmpty)
        DeskAction(
          page.done
              ? Icons.radio_button_unchecked_rounded
              : Icons.check_circle_outline_rounded,
          page.done ? 'Wieder öffnen' : 'Abhaken',
          () => _notebook.change(id, {'done': !page.done}),
        ),
      DeskAction(
        Icons.drive_file_move_outlined,
        'In eine Mappe legen …',
        there ? () => _file(id) : null,
      ),
      if (movable) ...[
        DeskAction(
          Icons.arrow_upward_rounded,
          'Nach oben',
          _canStep(id, -1) ? () => _step(id, -1) : null,
          keys: hasKeyboard ? 'Alt+Pfeil hoch' : null,
        ),
        DeskAction(
          Icons.arrow_downward_rounded,
          'Nach unten',
          _canStep(id, 1) ? () => _step(id, 1) : null,
          keys: hasKeyboard ? 'Alt+Pfeil runter' : null,
        ),
      ],
      DeskAction(
        Icons.delete_outline_rounded,
        'Löschen',
        there ? () => _delete(id) : null,
        destructive: true,
      ),
    ];
  }

  // ----------------------------------------------------------- By dragging

  /// The list goes on scrolling while a page is held at its edge.
  void _dragged(Offset position) {
    final list = _scroll.hasClients
        ? _scroll.position.context.notificationContext
        : null;
    final state = list == null ? null : Scrollable.maybeOf(list);
    if (state == null) return;
    _held = Rect.fromCenter(center: position, width: 1, height: 96);
    if (_edge?.scrollable != state) {
      _edge = EdgeDraggingAutoScroller(
        state,
        velocityScalar: 60,
        onScrollViewScrolled: () {
          if (_held case final held?) _edge?.startAutoScrollIfNecessary(held);
        },
      );
    }
    _edge!.startAutoScrollIfNecessary(_held!);
  }

  Rect? _held;

  void _dragEnded() {
    if (_dragging.value != null) return;
    _held = null;
    _edge?.stopAutoScroll();
  }

  void _dropAt(String id, String target, {required bool before}) {
    final group = _groupOf(target);
    if (group == null || id == target) return;
    final others = [
      for (final page in group.pages)
        if (page.id != id) page.id,
    ];
    final at = others.indexOf(target) - (before ? 1 : 0);
    _notebook.place(id, group, after: at < 0 ? null : others[at]);
  }

  // ---------------------------------------------------------------- Build

  @override
  Widget build(BuildContext context) {
    final large = StageText.isLarge(context);
    final index = {for (final (i, line) in _lines.indexed) line.id: i};
    final list = SliverPadding(
      padding: EdgeInsets.fromLTRB(
        StageSpace.s,
        0,
        StageSpace.s,
        // The last row can be scrolled out from under the button.
        widget.wide ? StageSpace.xl : 96,
      ),
      sliver: SliverList.builder(
        itemCount: _lines.length,
        findChildIndexCallback: (key) =>
            key is ValueKey<String> ? index[key.value] : null,
        itemBuilder: (context, i) => KeyedSubtree(
          key: ValueKey(_lines[i].id),
          child: _line(context, _lines[i]),
        ),
      ),
    );
    final head = _head(context);
    final body = large
        ? CustomScrollView(
            controller: _scroll,
            slivers: [
              SliverToBoxAdapter(child: head),
              list,
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              head,
              Expanded(
                child: CustomScrollView(controller: _scroll, slivers: [list]),
              ),
            ],
          );
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _key,
      child: body,
    );
  }

  Widget _head(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    int open(String state) => widget.book.pages
        .where((page) => page.state == state && !page.done)
        .length;
    final kinds = {for (final page in widget.book.pages) page.state};
    final add = switch (_state) {
      'question' => 'Neue Frage',
      'task' => 'Neue Aufgabe',
      _ => 'Neue Notiz',
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        StageSpace.l,
        StageSpace.l,
        StageSpace.l,
        StageSpace.s,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _search,
                  focusNode: _searchFocus,
                  textInputAction: TextInputAction.search,
                  onChanged: (text) => _notebook.query = text,
                  onEditingComplete: () {
                    final first = _lines.whereType<_PageLine>().firstOrNull;
                    if (first != null && _search.text.trim().isNotEmpty) {
                      _open(first.page.id);
                    }
                  },
                  style: StageText.row.copyWith(fontSize: 15),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: StageText.isLarge(context)
                        ? 'Suchen'
                        : 'Im Notizbuch suchen',
                    hintMaxLines: 1,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    prefixIconConstraints: const BoxConstraints(minWidth: 40),
                    suffixIconConstraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                    suffixIcon: _notebook.query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Suche löschen',
                            onPressed: () => _notebook.query = '',
                            icon: const Icon(Icons.close_rounded, size: 20),
                          ),
                  ),
                ),
              ),
              const SizedBox(width: StageSpace.s),
              IconButton.filled(
                tooltip: hasKeyboard ? '$add ($commandKey+Enter)' : add,
                style: IconButton.styleFrom(
                  minimumSize: const Size.square(44),
                  shape: const RoundedRectangleBorder(
                    borderRadius: StageRadius.controlAll,
                  ),
                  backgroundColor: scheme.primary,
                  foregroundColor: scheme.onPrimary,
                ),
                onPressed: _notebook.begin,
                icon: const Icon(Icons.add_rounded, size: 22),
              ),
            ],
          ),
          if (_notebook.query.isEmpty &&
              (kinds.contains('question') || kinds.contains('task')))
            Padding(
              padding: const EdgeInsets.only(top: StageSpace.s),
              child: FilterChips<String>(
                options: [
                  const FilterOption('', 'Alles'),
                  if (kinds.contains('question'))
                    FilterOption(
                      'question',
                      'Offene Fragen',
                      count: open('question'),
                    ),
                  if (kinds.contains('task'))
                    FilterOption('task', 'Aufgaben', count: open('task')),
                ],
                selected: _state,
                onSelected: (state) => _notebook.state = state,
              ),
            ),
        ],
      ),
    );
  }

  Widget _line(BuildContext context, _Line line) => switch (line) {
    _HeadLine(:final group, :final count, :final folded) => GroupHead(
      notebook: _notebook,
      group: group,
      count: count,
      folded: folded,
      dragging: group.folder == null && group.id != PageGroup.pinnedId
          ? null
          : _dragging,
    ),
    _PageLine() => _page(line),
    _NoteLine() => _MarginRow(
      line: line,
      query: _notebook.query,
      onOpen: _wayTo(line.note),
    ),
    _WordLine(:final text) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: StageSpace.s),
      child: EmptyRow(text),
    ),
  };

  Widget _page(_PageLine line) {
    final _PageLine(:page, :group, :hit) = line;
    final id = page.id;
    final where = hit?.where ?? (group?.folder == null ? folderOf(page) : '');
    final looks = (id == widget.shown, group == null, where, widget.wide);
    final built = _built[id];
    if (hit == null &&
        built != null &&
        built.looks == looks &&
        identical(built.page, page)) {
      return built.widget;
    }
    final row = PageRow(
      page: page,
      hit: hit,
      where: where,
      selected: id == widget.shown,
      focusNode: _nodeOf(line.id),
      snippetLines: widget.wide ? 1 : 2,
      // Beside the page the row keeps the keys, to go on from there.
      onOpen: () => widget.wide && hasKeyboard ? _focusOn(id) : _open(id),
      onTick: (done) => _notebook.change(id, {'done': done}),
      actions: () => _actions(id),
      dragging: group == null ? null : _dragging,
      onDragMove: _dragged,
      onDrop: (dragged, {required bool before}) =>
          _dropAt(dragged, id, before: before),
    );
    if (hit == null) _built[id] = (page: page, looks: looks, widget: row);
    return row;
  }

  VoidCallback? _wayTo(PlacedNote note) {
    final desk = _notebook.desk;
    if (note.block case final block?) return () => desk.openBlock(block.id);
    if (note.scene case final scene?) return () => desk.openScene(scene.id);
    if (note.role case final role?) return () => desk.open(roleRef(role.id));
    return null;
  }
}

/// A note in the margin of the script, with the way to its place.
class _MarginRow extends StatelessWidget {
  const _MarginRow({
    required this.line,
    required this.query,
    required this.onOpen,
  });
  final _NoteLine line;
  final String query;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final note = line.note.note, large = StageText.isLarge(context);
    final text = note.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    final style = StageText.row.copyWith(
      fontSize: 15,
      height: 1.3,
      color: note.done ? scheme.onSurfaceVariant : scheme.onSurface,
      decoration: note.done ? TextDecoration.lineThrough : null,
    );
    return Semantics(
      container: true,
      button: onOpen != null,
      hint: onOpen == null ? null : 'Zur Stelle',
      child: InkWell(
        borderRadius: StageRadius.controlAll,
        onTap: onOpen,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: rowGutter,
                height: 36,
                child: Icon(
                  Icons.format_quote_rounded,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      MarkedText(
                        text,
                        query.trim().isEmpty ? const [] : marksOf(text, query),
                        style: style,
                        maxLines: large ? 5 : 2,
                      ),
                      Text(
                        line.place,
                        maxLines: large ? 3 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: StageText.note.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: StageSpace.s),
            ],
          ),
        ),
      ),
    );
  }
}

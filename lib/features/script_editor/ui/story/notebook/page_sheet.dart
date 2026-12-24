import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../domain/script_editor.dart';
import '../kit/kit.dart';
import 'folder_choice.dart';
import 'notebook.dart';
import 'notebook_keys.dart';
import 'page_groups.dart';
import 'page_row.dart' show PageTick;
import 'page_uses.dart';
import 'paper_field.dart';

/// A page to write on. What it is stands small above; from the title on there
/// is only paper.
class PageSheet extends StatefulWidget {
  const PageSheet({
    super.key,
    required this.notebook,
    required this.book,
    required this.id,
    required this.wide,
  });
  final Notebook notebook;
  final StoryBook book;
  final String id;

  /// The list stands beside it.
  final bool wide;

  @override
  State<PageSheet> createState() => _PageSheetState();
}

class _PageSheetState extends State<PageSheet> {
  late final PaperText _title, _text;
  final _titleField = GlobalKey<PaperFieldState>();
  final _textField = GlobalKey<PaperFieldState>();
  final _titleFocus = FocusNode(debugLabel: 'page title');
  final _textFocus = FocusNode(debugLabel: 'page text');
  final _scroll = ScrollController();
  late final Notebook _notebook = widget.notebook;
  late final String _id = widget.id;
  bool _shown = false;

  ScriptEditor get _editor => _notebook.editor;

  @override
  void initState() {
    super.initState();
    final page = _notebook.page(_id);
    _title = PaperText(text: page?.title);
    _text = PaperText(text: page?.text);
    _notebook.addListener(_changed);
    // One's own choice in the text ends where one writes elsewhere.
    _titleFocus.addListener(() {
      if (_titleFocus.hasFocus && !_text.selection.isCollapsed) {
        _text.selection = TextSelection.collapsed(
          offset: _text.selection.extentOffset,
        );
      }
    });
    _takeCaret();
    if (_notebook.query.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showFound());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shown = TickerMode.valuesOf(context).enabled;
    if (shown == _shown) return;
    _shown = shown;
    shown ? _notebook.arrive(_id) : _notebook.leave(_id);
  }

  @override
  void dispose() {
    _notebook.removeListener(_changed);
    if (_shown) _notebook.leave(_id);
    _title.dispose();
    _text.dispose();
    _titleFocus.dispose();
    _textFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    setState(() {});
    _takeCaret();
  }

  void _takeCaret() {
    if (!_notebook.takesCaret(_id)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _textFocus.requestFocus();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _showFound() {
    if (!mounted || _textFocus.hasFocus) return;
    if (_text.marks.firstOrNull case final mark?) {
      _textField.currentState?.show(mark.start);
    }
  }

  void _write(String field, String text, {bool once = false}) =>
      _notebook.change(_id, {field: text}, once: once);

  void _toText([int? offset]) {
    _textFocus.requestFocus();
    _text.selection = TextSelection.collapsed(
      offset: offset ?? _text.text.length,
    );
  }

  /// The arrow keys lead from the title into the text and back.
  KeyEventResult _key(FocusNode node, KeyEvent event) {
    final keys = HardwareKeyboard.instance;
    if (event is KeyUpEvent ||
        keys.isShiftPressed ||
        keys.isAltPressed ||
        keys.isControlPressed ||
        keys.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown &&
        _titleFocus.hasFocus &&
        (_titleField.currentState?.isOnLastLine ?? false)) {
      _toText(0);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp &&
        _textFocus.hasFocus &&
        (_textField.currentState?.isOnFirstLine ?? false)) {
      _titleFocus.requestFocus();
      _title.selection = TextSelection.collapsed(offset: _title.text.length);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _delete() {
    final messenger = ScaffoldMessenger.of(context), editor = _editor;
    // Before the page is gone, so that the message stands on the next one.
    _notebook.desk.page.value = widget.wide ? _notebook.beside(_id) : null;
    if (editor.card(_id) == null) return;
    editor.deleteCard(_id);
    showUndo(messenger, editor, 'Notiz gelöscht');
  }

  Future<void> _link() async {
    final was = _notebook.page(_id)?.links ?? const <String>[];
    final links = await pickRefs(
      context,
      _editor.story,
      selected: was,
      without: {cardRef(_id)},
    );
    if (links == null || !mounted) return;
    final now = _notebook.page(_id)?.links ?? const <String>[];
    _notebook.change(_id, {'links': withPicked(now, was: was, picked: links)});
  }

  void _unlink(String link) => _notebook.change(_id, {
    'links': [
      for (final other in _notebook.page(_id)?.links ?? const <String>[])
        if (!widget.book.samePlace(other, link)) other,
    ],
  });

  @override
  Widget build(BuildContext context) {
    final page = _notebook.page(_id);
    if (page == null) return const SizedBox.shrink();
    return NotebookKeys(
      notebook: _notebook,
      child: LayoutBuilder(
        builder: (context, box) => _paper(context, page, box.maxWidth),
      ),
    );
  }

  static const _measure = 680.0;

  Widget _paper(BuildContext context, StoryCard page, double width) {
    final scheme = Theme.of(context).colorScheme;
    final least = StageSpace.pageForWidth(width);
    final free = (width - _measure) / 2;
    final side = free > least ? free : least;
    final margin = EdgeInsets.symmetric(horizontal: side);
    final titleStyle = StageText.detail.copyWith(color: scheme.onSurface);
    final textStyle = StageText.row.copyWith(
      fontSize: 17,
      height: 1.6,
      fontWeight: FontWeight.w400,
      color: scheme.onSurface,
    );
    // A sheet with room begins further down.
    final tight = StageText.isLarge(context) || width < _measure;
    final question = page.state == 'question', task = page.state == 'task';
    // The caret stays in the text while one uses what stands above it.
    return TextFieldTapRegion(
      child: CustomScrollView(
        controller: _scroll,
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: margin.copyWith(top: StageSpace.s),
              child: _head(context, page, width - 2 * side),
            ),
          ),
          SliverToBoxAdapter(
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onKeyEvent: _key,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: margin.copyWith(
                      top: tight ? StageSpace.s : StageSpace.xl,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (page.state.isNotEmpty)
                          // Its sign, not its place, begins where the text
                          // does.
                          Transform.translate(
                            offset: const Offset(-12, 0),
                            child: PageTick(
                              page,
                              onChanged: (done) =>
                                  _notebook.change(_id, {'done': done}),
                            ),
                          ),
                        Expanded(
                          child: Transform.translate(
                            offset: Offset(page.state.isEmpty ? 0 : -12, 0),
                            child: MediaQuery.withClampedTextScaling(
                              maxScaleFactor: 1.34,
                              child: PaperField(
                                key: _titleField,
                                text: _title,
                                value: page.title,
                                onChanged: (text, {once = false}) =>
                                    _write('title', text, once: once),
                                focusNode: _titleFocus,
                                label: 'Titel der Notiz',
                                hint: 'Titel',
                                style: titleStyle,
                                query: _notebook.query,
                                maxLength: cardFieldLimit('title'),
                                onEnter: () => _toText(0),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Its boxes can be hit in the margin.
                  Padding(
                    padding: margin,
                    child: PaperField(
                      key: _textField,
                      text: _text,
                      value: page.text,
                      onChanged: (text, {once = false}) =>
                          _write('text', text, once: once),
                      focusNode: _textFocus,
                      label: 'Text der Notiz',
                      hint: question
                          ? 'Was weißt du schon?'
                          : task
                          ? 'Was gehört dazu? „[] “ macht ein Kästchen.'
                          : 'Schreib einfach los.',
                      style: textStyle,
                      query: _notebook.query,
                      lines: true,
                      maxLength: cardFieldLimit('text'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // The rest of the paper: below the last line one writes on.
          SliverFillRemaining(
            hasScrollBody: false,
            child: MouseRegion(
              cursor: SystemMouseCursors.text,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTap: _toText,
                child: const SizedBox(height: 160, width: double.infinity),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// From this width on there is room for a button in words.
  static const _roomy = 510.0;

  Widget _head(BuildContext context, StoryCard page, double width) {
    final scheme = Theme.of(context).colorScheme;
    final large = StageText.isLarge(context);
    final roomy = !large && width >= _roomy;
    String chosen() => _text.selection.isValid
        ? _text.selection.textInside(_text.text).trim()
        : '';
    final kinds = [
      FolderMenu(
        value: folderOf(page),
        folders: () => allFolders(_editor.story.pages),
        onChanged: (name) =>
            _notebook.change(_id, {'folder': _notebook.folderNamed(name)}),
      ),
      ChoiceMenu(
        field: 'state',
        kind: CardKind.page,
        value: page.state,
        onChanged: (state) => _notebook.change(_id, {
          'state': state,
          // A note cannot be done.
          if (state.isEmpty) 'done': false,
        }),
      ),
    ];
    final links = RefChips(
      desk: _notebook.desk,
      book: widget.book,
      refs: page.links,
      without: cardRef(_id),
      onRemove: _unlink,
      onAdd: _link,
    );
    final buttons = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (roomy) ...[
          UseMenu(notebook: _notebook, id: _id, chosen: chosen),
          const SizedBox(width: StageSpace.xs),
        ],
        ColorMenu(
          label: 'Farbe der Notiz',
          value: page.color,
          onChanged: (color) => _notebook.change(_id, {
            // Grey is how a page looks without one.
            'color': color == StoryColor.grey.name ? '' : color,
          }),
        ),
        IconButton(
          tooltip: page.pinned ? 'Nicht mehr anheften' : 'Anheften',
          isSelected: page.pinned,
          onPressed: () => _notebook.change(_id, {'pinned': !page.pinned}),
          icon: Icon(
            Icons.push_pin_outlined,
            size: 20,
            color: scheme.onSurfaceVariant,
          ),
          selectedIcon: Icon(
            Icons.push_pin_rounded,
            size: 20,
            color: scheme.primary,
          ),
        ),
        MoreMenu(
          tooltip: 'Mehr zur Notiz',
          items: () => [
            if (!roomy) ...useActions(context, _notebook, _id, part: chosen()),
            DeskAction(
              Icons.edit_outlined,
              'Neue Notiz',
              _notebook.begin,
              keys: hasKeyboard ? '$commandKey+Enter' : null,
            ),
            DeskAction(
              Icons.delete_outline_rounded,
              'Löschen',
              _editor.card(_id) == null ? null : _delete,
              destructive: true,
            ),
          ],
        ),
      ],
    );
    if (large) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: StageSpace.s,
            runSpacing: StageSpace.xs,
            children: kinds,
          ),
          buttons,
          links,
        ],
      );
    }
    // Without a link everything fits on one line.
    final apart =
        !roomy || page.links.any((ref) => widget.book.place(ref) != null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Wrap(
                spacing: StageSpace.s,
                children: [...kinds, if (!apart) links],
              ),
            ),
            buttons,
          ],
        ),
        if (apart) links,
      ],
    );
  }
}

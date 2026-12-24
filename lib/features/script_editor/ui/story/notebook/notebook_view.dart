import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../kit/kit.dart';
import 'notebook.dart';
import 'notebook_keys.dart';
import 'notebook_list.dart';
import 'page_groups.dart';
import 'page_sheet.dart';

/// The notebook: everything that has no place in the play yet.
class NotebookView extends StatefulWidget {
  const NotebookView({super.key, required this.story});
  final StoryDesk story;

  @override
  State<NotebookView> createState() => _NotebookViewState();
}

class _NotebookViewState extends State<NotebookView> {
  late Notebook _notebook;
  late bool _empty;

  /// Has the keys while nothing else in the notebook does.
  final _focus = FocusNode(debugLabel: 'notebook', skipTraversal: true);
  final _list = GlobalKey<NotebookListState>();
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    _begin();
  }

  @override
  void didUpdateWidget(NotebookView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.story == widget.story) return;
    _end();
    _begin();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shown = TickerMode.valuesOf(context).enabled;
    if (shown && !_shown) _takeKeysSoon();
    _shown = shown;
  }

  @override
  void dispose() {
    _end();
    _focus.dispose();
    super.dispose();
  }

  void _begin() {
    _notebook = Notebook(widget.story)..addListener(_look);
    _notebook.editor.cards.addListener(_look);
    _notebook.editor.notes.addListener(_look);
    _empty = _isEmpty;
  }

  void _end() {
    _notebook.editor.cards.removeListener(_look);
    _notebook.editor.notes.removeListener(_look);
    _notebook.dispose();
  }

  bool get _isEmpty {
    final source = _notebook.editor.source;
    return _notebook.blank == null &&
        source.notes.isEmpty &&
        !source.cards.any((card) => card.kind == CardKind.page);
  }

  void _look() {
    final empty = _isEmpty;
    if (empty != _empty) setState(() => _empty = empty);
  }

  /// Keys reach the notebook as soon as it is in front, before anything in it
  /// was touched.
  void _takeKeysSoon() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted ||
        !hasKeyboard ||
        !(ModalRoute.isCurrentOf(context) ?? true)) {
      return;
    }
    final now = FocusManager.instance.primaryFocus;
    if (now == null || _focus.ancestors.contains(now)) _focus.requestFocus();
  });

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance, key = event.logicalKey;
    final list = _list.currentState;
    if (list == null) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.keyF &&
        (keys.isControlPressed || keys.isMetaPressed) &&
        !keys.isShiftPressed &&
        !keys.isAltPressed) {
      list.search();
      return KeyEventResult.handled;
    }
    if (_focus.hasPrimaryFocus &&
        (key == LogicalKeyboardKey.arrowDown ||
            key == LogicalKeyboardKey.arrowUp)) {
      list.enter();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  static const _splitAt = 760.0;

  Widget _emptyPage(BuildContext context) => StoryEmpty(
    icon: Icons.edit_note_rounded,
    text: 'Hier ist Platz für alles, was noch keinen hat.',
    action: 'Erste Notiz schreiben',
    onAction: _notebook.begin,
  );

  @override
  Widget build(BuildContext context) => NotebookKeys(
    notebook: _notebook,
    child: Focus(
      focusNode: _focus,
      includeSemantics: false,
      onKeyEvent: _key,
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = !_empty && box.maxWidth >= _splitAt;
          return StorySplit(
            desk: widget.story,
            selected: widget.story.page,
            pageTitle: 'Notizbuch',
            // Nothing to stand side by side yet.
            splitAt: _empty ? double.infinity : _splitAt,
            find: (book, id) => _notebook.page(id)?.id,
            first: (book) =>
                PageGroup.of(book.pages).expand((g) => g.pages).firstOrNull?.id,
            empty: _emptyPage,
            list: (context, book, shown) => _empty
                ? _emptyPage(context)
                : NotebookList(
                    key: _list,
                    notebook: _notebook,
                    book: book,
                    shown: shown,
                    wide: wide,
                  ),
            detail: (context, book, id) =>
                PageSheet(notebook: _notebook, book: book, id: id, wide: wide),
          );
        },
      ),
    ),
  );
}

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../../shared/navigation.dart';
import '../../../../../shared/widgets.dart';
import '../../desk/writing_desk.dart' show appleKeys;
import '../../planning/planning_parts.dart' show commandKey;
import '../story_desk.dart';
import '../story_undo.dart';
import 'story_builder.dart';

/// Goes to where a link leads. A page that lies over the editor on a narrow
/// screen shows it itself when it belongs there, and else makes way. Returns
/// false when it is gone.
bool openRef(BuildContext context, StoryDesk desk, String ref) {
  final page = _PageScope.of(context);
  final before = page?._selected.value;
  if (!desk.open(ref)) return false;
  if (page != null && page._selected.value == before && !page._shows(ref)) {
    page.close();
  }
  return true;
}

/// Runs [go], which leads to another part of the editor
/// (`desk.openBlock(id)`, `desk.show(area)`). On a narrow screen the page
/// [context] is on closes first, as it would cover where [go] leads.
void goFrom(BuildContext context, VoidCallback go) {
  _PageScope.of(context)?.close();
  go();
}

/// A list with what is chosen in it beside it; on a narrow screen only the
/// list, and a page of its own for the rest. Keeps both up to date, so they
/// need no [StoryBuilder] of their own.
///
/// To choose, set [selected]: a row does the same as a link from another
/// page. The page opens as soon as the view is in front, never above another
/// one or a dialog. Going back sets [selected] to null.
class StorySplit extends StatefulWidget {
  const StorySplit({
    super.key,
    required this.desk,
    required this.selected,
    required this.list,
    required this.detail,
    required this.pageTitle,
    this.find = findChosen,
    this.first,
    this.empty,
    this.splitAt = 760,
    this.listWidth = 300,
  });
  final StoryDesk desk;

  /// Of the desk: `desk.figure` holds a link, the others the id of a card.
  final ValueNotifier<String?> selected;

  /// [shown] is what stands beside the list, for its row to stand out; null
  /// where the rows open a page.
  final Widget Function(BuildContext context, StoryBook book, String? shown)
  list;

  /// Has the key of [id], so nothing of the one before is left in it.
  final Widget Function(BuildContext context, StoryBook book, String id) detail;

  /// Heads the page on a narrow screen with where one is: „Figuren“. The name
  /// is for [detail] to show.
  final String pageTitle;

  /// What [selected] is called now, null when it is gone.
  final String? Function(StoryBook book, String id) find;

  /// What stands beside the list while nothing is chosen.
  final String? Function(StoryBook book)? first;

  /// Stands there when that is nothing.
  final WidgetBuilder? empty;

  /// The width from which both have room.
  final double splitAt;
  final double listWidth;

  /// The link a character is known by now, or the id of a card that is there.
  static String? findChosen(StoryBook book, String id) =>
      book.figure(id)?.ref ?? book.card(id)?.id;

  @override
  State<StorySplit> createState() => _StorySplitState();
}

class _StorySplitState extends State<StorySplit> {
  /// The list keeps its place when the window gets narrower.
  final _list = GlobalKey();
  bool _wide = false, _front = false, _opening = false;

  /// What stands beside the view in the window.
  double _aside = 0;
  _SplitPageState? _page;

  StoryBook get _book => StoryBook.of(widget.desk.editor.source);

  @override
  void initState() {
    super.initState();
    widget.selected.addListener(_changed);
  }

  @override
  void didUpdateWidget(StorySplit oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected == widget.selected) return;
    oldWidget.selected.removeListener(_changed);
    widget.selected.addListener(_changed);
  }

  @override
  void dispose() {
    widget.selected.removeListener(_changed);
    if (_page case final page?) {
      WidgetsBinding.instance.addPostFrameCallback((_) => page.remove());
    }
    super.dispose();
  }

  void _changed() => setState(() {});

  /// Opens or closes the page, once the frame shows how much room there is.
  void _lookSoon() =>
      WidgetsBinding.instance.addPostFrameCallback((_) => _look());

  void _look() {
    if (!mounted) return;
    if (_wide) return _page?.makeRoom();
    final id = widget.selected.value;
    if (!_front || _opening || id == null) return;
    if (widget.find(_book, id) case final found?) _open(found);
  }

  Future<void> _open(String id) async {
    _opening = true;
    await openPage<void>(context, _SplitPage(split: this, first: id));
    _opening = false;
    final page = _page;
    _page = null;
    if (!mounted) return;
    // Else the same row would not open again. With room for both the choice
    // stays, it now stands beside the list; so does one made on leaving.
    if (page != null &&
        !page._madeRoom &&
        widget.selected.value == page._chosen) {
      widget.selected.value = null;
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) => _Front(
    onChanged: (front) {
      _front = front;
      _lookSoon();
    },
    child: LayoutBuilder(builder: _layout),
  );

  Widget _layout(BuildContext context, BoxConstraints box) {
    _wide = box.maxWidth >= widget.splitAt;
    _aside = MediaQuery.sizeOf(context).width - box.maxWidth;
    _lookSoon();
    return StoryBuilder(
      editor: widget.desk.editor,
      builder: (context, book) {
        final wide = _wide, chosen = widget.selected.value;
        final shown = !wide
            ? null
            : (chosen == null ? null : widget.find(book, chosen)) ??
                  widget.first?.call(book);
        final list = FocusTraversalGroup(
          key: _list,
          child: widget.list(context, book, shown),
        );
        if (!wide) return list;
        final least = widget.listWidth;
        final most = math.max(least, box.maxWidth * .4);
        final width = MediaQuery.textScalerOf(
          context,
        ).scale(least).clamp(least, most);
        // The same tree with nothing beside the list, so that it keeps its
        // place and what is being written.
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: math.min(width, box.maxWidth), child: list),
            if (width < box.maxWidth)
              VerticalDivider(
                width: 1,
                color: Theme.of(context).dividerTheme.color,
              ),
            Expanded(
              child: shown == null
                  ? widget.empty?.call(context) ?? const SizedBox.shrink()
                  : FocusTraversalGroup(
                      key: ValueKey(shown),
                      child: widget.detail(context, book, shown),
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// Tells whether the view is in front: no other view, page or dialog above
/// it. A widget of its own, so that a menu does not build the view anew.
class _Front extends StatelessWidget {
  const _Front({required this.onChanged, required this.child});
  final ValueChanged<bool> onChanged;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    onChanged(
      TickerMode.valuesOf(context).enabled &&
          (ModalRoute.isCurrentOf(context) ?? true),
    );
    return child;
  }
}

/// What is chosen, on a page of its own. Follows the choice when that moves
/// on, and closes when it is gone.
class _SplitPage extends StatefulWidget {
  const _SplitPage({required this.split, required this.first});
  final _StorySplitState split;
  final String first;

  @override
  State<_SplitPage> createState() => _SplitPageState();
}

class _SplitPageState extends State<_SplitPage> {
  /// As the view was built last; it may go before the page does.
  late StorySplit _last;
  StorySplit get _split =>
      widget.split.mounted ? _last = widget.split.widget : _last;
  late final ValueNotifier<String?> _selected;
  late String _id = widget.first;

  /// The choice it was opened for, in the words of [_selected].
  String? _chosen;
  Route<Object?>? _route;

  /// Closed because both have room now, not by going back.
  bool _madeRoom = false;

  @override
  void initState() {
    super.initState();
    widget.split._page = this;
    _selected = _split.selected;
    _chosen = _selected.value;
    _selected.addListener(_changed);
    FocusManager.instance.addLateKeyEventHandler(_key);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    // The view below is not laid out while this page covers it, so it does
    // not see the window grow.
    final split = widget.split;
    if (MediaQuery.sizeOf(context).width - split._aside >= _split.splitAt) {
      WidgetsBinding.instance.addPostFrameCallback((_) => makeRoom());
    }
  }

  @override
  void dispose() {
    FocusManager.instance.removeLateKeyEventHandler(_key);
    _selected.removeListener(_changed);
    super.dispose();
  }

  /// The keys of the editor that work on every page: its own do not reach up
  /// here. What a field has done with a key comes first.
  KeyEventResult _key(KeyEvent event) {
    final keys = HardwareKeyboard.instance;
    if (event is! KeyDownEvent ||
        _route?.isCurrent != true ||
        keys.isAltPressed ||
        keys.isControlPressed == appleKeys ||
        keys.isMetaPressed != appleKeys) {
      return KeyEventResult.ignored;
    }
    final desk = _split.desk, shift = keys.isShiftPressed;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.keyJ when !shift:
        desk.capture();
      case LogicalKeyboardKey.keyK || LogicalKeyboardKey.keyF when !shift:
        desk.jump();
      case LogicalKeyboardKey.keyZ when focusedField == null:
        shift ? desk.redo() : desk.undo();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _changed() {
    final id = _selected.value;
    // On its way out the next choice is for the list.
    if (_route?.isActive == false) return;
    if (id == null) return close();
    final found = _split.find(StoryBook.of(_split.desk.editor.source), id);
    if (found == null) return;
    setState(() {
      _chosen = id;
      _id = found;
    });
  }

  bool _shows(String ref) =>
      StoryBook.of(_split.desk.editor.source).samePlace(ref, _id) ||
      ref == cardRef(_id);

  /// As if one went back.
  void close() {
    final route = _route;
    if (!mounted || route == null || !route.isActive) return;
    route.isCurrent ? Navigator.pop(context) : remove();
  }

  void makeRoom() {
    _madeRoom = true;
    remove();
  }

  /// At once, also from under a dialog.
  void remove() {
    final route = _route;
    if (route != null && route.isActive) route.navigator?.removeRoute(route);
  }

  @override
  Widget build(BuildContext context) {
    final editor = _split.desk.editor;
    return _PageScope(
      page: this,
      // The editor does the same for the pages it holds itself.
      child: StoryUndo(
        story: _split.desk,
        child: Scaffold(
          appBar: AppBar(
            title: Text(_split.pageTitle),
            actions: [
              // The bar of the editor is out of reach here.
              ListenableBuilder(
                listenable: editor,
                builder: (context, _) => IconButton(
                  tooltip: 'Rückgängig ($commandKey+Z)',
                  onPressed: editor.canUndo ? _split.desk.undo : null,
                  icon: const Icon(Icons.undo_rounded),
                ),
              ),
              IconButton(
                tooltip: 'Gedanke festhalten ($commandKey+J)',
                onPressed: _split.desk.capture,
                icon: const Icon(Icons.lightbulb_outline_rounded),
              ),
              const SizedBox(width: StageSpace.xs),
            ],
          ),
          body: SafeArea(
            top: false,
            child: StoryBuilder(
              editor: editor,
              builder: (context, book) {
                final id = _split.find(book, _id);
                if (id == null) {
                  WidgetsBinding.instance.addPostFrameCallback((_) => close());
                  return const SizedBox.shrink();
                }
                return KeyedSubtree(
                  key: ValueKey(id),
                  child: _split.detail(context, book, id),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _PageScope extends InheritedWidget {
  const _PageScope({required this.page, required super.child});
  final _SplitPageState page;

  static _SplitPageState? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_PageScope>()?.page;

  @override
  bool updateShouldNotify(_PageScope oldWidget) => page != oldWidget.page;
}

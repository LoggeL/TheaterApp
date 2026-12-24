import 'package:flutter/widgets.dart';

import '../../../domain/script_editor.dart';
import '../../../domain/script_ids.dart';
import '../../../domain/story/story_book.dart';
import '../../../domain/story/story_edits.dart';
import '../../../domain/story/story_rank.dart';
import '../story_desk.dart';
import 'page_groups.dart';

/// What the list of the notebook shows and what is done with its pages.
class Notebook extends ChangeNotifier {
  Notebook(this.desk);
  final StoryDesk desk;
  ScriptEditor get editor => desk.editor;

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  // ------------------------------------------------------------- The list

  /// Only pages of this `state`; empty for all, also once there is none left
  /// of it.
  String get state =>
      _state.isEmpty || editor.story.pages.any((page) => page.state == _state)
      ? _state
      : '';
  String _state = '';
  set state(String value) {
    if (value == _state) return;
    _state = value;
    notifyListeners();
  }

  String get query => _query;
  String _query = '';
  set query(String value) {
    if (value == _query) return;
    _query = value;
    notifyListeners();
  }

  /// Groups that are not as they begin: what is done is folded, all others
  /// are open.
  final _turned = <String>{};
  bool isFolded(String group) =>
      _turned.contains(group) != (group == PageGroup.doneId);
  void fold(String group, bool folded) {
    if (isFolded(group) == folded) return;
    _turned.remove(group) || _turned.add(group);
    notifyListeners();
  }

  // ------------------------------------------------------------ New pages

  /// The page begun last, as long as one is on it. It only becomes a card
  /// with the first letter: a page nobody wrote on leaves nothing behind, not
  /// even in the undo.
  StoryCard? _begun;

  /// The same while nothing is written on it.
  StoryCard? get blank => switch (_begun) {
    final page? when editor.card(page.id) == null => page,
    _ => null,
  };

  /// The page that wants the caret as soon as it is there.
  String? _wanted;
  bool takesCaret(String id) {
    if (_wanted != id) return false;
    _wanted = null;
    return true;
  }

  /// Puts the caret on a page and shows it.
  void write(String id) {
    _wanted = id;
    desk.page.value = id;
    notifyListeners();
  }

  /// Begins a page, in the list one is looking at.
  void begin({String? folder}) {
    _query = '';
    final fields = {'folder': folder ?? '', 'state': state};
    // Nobody needs two empty ones.
    final open = blank;
    final id = open != null && open.id == desk.page.value
        ? open.id
        : newScriptId();
    if (id != open?.id || folder != null) {
      _begun = StoryCard.of(CardKind.page, id: id, fields: fields);
    }
    if (folder != null) _turned.remove(PageGroup.folderId(folder));
    write(id);
  }

  /// A page as it is right now, also one without a word yet.
  StoryCard? page(String id) => switch (editor.card(id)) {
    final card? => card.kind == CardKind.page ? card : null,
    null => _begun?.id == id ? _begun : null,
  };

  static bool isBlank(StoryCard page) =>
      page.title.trim().isEmpty && page.text.trim().isEmpty;

  /// Changes a page. [once] makes it a step of undo of its own, where typing
  /// goes on in the last one.
  void change(String id, Map<String, Object?> fields, {bool once = false}) {
    if (editor.card(id) != null) {
      return once
          ? editor.together(() => editor.updateCard(id, fields))
          : editor.updateCard(id, fields);
    }
    final begun = _begun;
    if (begun == null || begun.id != id) return;
    final now = StoryCard.of(
      CardKind.page,
      id: id,
      fields: {...begun.fields, ...fields},
    );
    if (isBlank(now)) {
      _begun = now;
      return notifyListeners();
    }
    editor.addCard(
      CardKind.page,
      id: id,
      fields: {...now.fields, 'order': rankAfter(editor.story.pages, null)},
    );
  }

  /// How many sheets show a page; it may move from beside the list to a page
  /// of its own.
  final _open = <String, int>{};
  void arrive(String id) => _open[id] = (_open[id] ?? 0) + 1;

  /// An empty page goes when it is left.
  void leave(String id) {
    final left = (_open[id] ?? 1) - 1;
    left > 0 ? _open[id] = left : _open.remove(id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed || _open.containsKey(id)) return;
      final begun = _begun?.id == id, now = page(id);
      if (begun) _begun = null;
      if (now == null || !isBlank(now)) return;
      if (desk.page.value == id) desk.page.value = null;
      if (editor.card(id) != null) editor.deleteCard(id);
      notifyListeners();
    });
  }

  /// The page to show once [id] is gone: the next in the list, or the last.
  String? beside(String id) {
    final all = [
      for (final group in PageGroup.of(editor.story.pages, state: state))
        for (final page in group.pages) page.id,
    ];
    final at = all.indexOf(id);
    return at < 0
        ? null
        : all.elementAtOrNull(at + 1) ?? (at > 0 ? all[at - 1] : null);
  }

  // -------------------------------------------------------- Putting in order

  /// Puts a page behind [after] in a group, or first; it takes over what the
  /// group stands for.
  void place(String id, PageGroup group, {String? after}) {
    final page = editor.card(id);
    if (page == null || after == id) return;
    final at = group.pages.indexWhere((p) => p.id == id);
    if (at >= 0 && after == (at == 0 ? null : group.pages[at - 1].id)) return;
    final folder = group.folder;
    final set = <String, Object?>{
      if (folder != null && folderOf(page) != folder) 'folder': folder,
      if (folder != null && page.pinned) 'pinned': false,
      if (group.id == PageGroup.pinnedId && !page.pinned) 'pinned': true,
    };
    editor.together(() {
      if (set.isNotEmpty) editor.updateCard(id, set);
      editor.moveCard(id, group.pages, after: after);
    });
  }

  /// The folder [name] means: one that is there under almost the same name,
  /// or '' for the pages that have none.
  String folderNamed(String name) {
    final plain = plainText(name, line: true).trim();
    if (plain.toLowerCase() == PageGroup.shelfTitle.toLowerCase()) return '';
    return allFolders(
          editor.story.pages,
        ).where((f) => f.toLowerCase() == plain.toLowerCase()).firstOrNull ??
        plain;
  }

  /// Puts all pages of a folder into another one, '' for none, as one step of
  /// undo.
  void moveFolder(String folder, String to) {
    if (to == folder) return;
    final pages = editor.story.pages;
    // Under its new name it stays as it is.
    if (isFolded(PageGroup.folderId(folder)) &&
        !pages.any((page) => folderOf(page) == to)) {
      _turned.add(PageGroup.folderId(to));
    }
    editor.together(() {
      for (final page in pages) {
        if (folderOf(page) == folder) {
          editor.updateCard(page.id, {'folder': to});
        }
      }
    });
  }
}

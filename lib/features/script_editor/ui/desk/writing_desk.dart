import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show MenuItemButton, SubmenuButton;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../domain/free/free_text.dart';
import '../../domain/script_checks.dart' as domain show sceneName;
import '../../domain/script_editor.dart';
import '../../domain/script_source.dart';
import '../../domain/story/scene_order.dart';
import '../../domain/story/story_edits.dart';
import '../../state/scene_sharing.dart' show SceneSharing;
import '../line_look.dart';
import 'find_state.dart';
import 'line_menu.dart';
import 'line_text.dart';

part 'desk_input.dart';
part 'desk_keys.dart';
part 'desk_lines.dart';
part 'desk_sheet.dart';

/// What the manuscript shows, one below the other.
enum RowKind {
  /// The title of the play.
  cover,

  /// The heading of a scene.
  scene,

  /// One line of text.
  line,

  /// In place of the lines of a scene that has none.
  vacant,

  /// In place of the lines of a scene that is written freely.
  sheet,

  /// Below the last scene.
  tail,

  /// Opens and closes the scenes put aside.
  shelf,
}

/// One row of the manuscript; [id] is that of its scene or block.
@immutable
class PageRow {
  const PageRow(this.kind, [this.id = '']);
  final RowKind kind;
  final String id;

  /// Whether the caret can go there.
  bool get writable => switch (kind) {
    RowKind.scene || RowKind.line || RowKind.sheet => true,
    _ => false,
  };

  @override
  bool operator ==(Object other) =>
      other is PageRow && other.kind == kind && other.id == id;
  @override
  int get hashCode => Object.hash(kind, id);
  @override
  String toString() => '${kind.name}:$id';
}

/// The text the caret is in.
@immutable
class WritingPlace {
  const WritingPlace(this.id, [this.part = LinePart.text]);

  /// Of the block, or of the scene for [LinePart.title] and
  /// [LinePart.sheet].
  final String id;
  final LinePart part;

  PageRow get row => PageRow(switch (part) {
    LinePart.title => RowKind.scene,
    LinePart.sheet => RowKind.sheet,
    LinePart.text || LinePart.role => RowKind.line,
  }, id);

  @override
  bool operator ==(Object other) =>
      other is WritingPlace && other.id == id && other.part == part;
  @override
  int get hashCode => Object.hash(id, part);
}

/// What the desk needs from the page that shows it.
abstract interface class DeskPage {
  /// [text] as it is set on the page; the caller disposes it.
  TextPainter lay(String text, LinePart part, BlockKind? kind);

  /// Where the text of [part] begins, from the left of the page.
  double startOf(LinePart part, BlockKind? kind);

  /// [text], which is that of [place], as it stands on the page; the caller
  /// disposes it.
  LaidText laid(WritingPlace place, String text, BlockKind? kind);

  /// Brings [row] into view, moving as little as possible; of a page written
  /// freely the place at [offset].
  void show(PageRow row, {int? offset});

  /// The free text of a scene changes from [old] to [now] by another hand:
  /// what one looks at stays where it is, the [caret] above all.
  void hold(String sceneId, String old, String now, {int? caret});

  /// Scrolls about one page; [then] gets the row now at the height of [from],
  /// and how far below its beginning that is.
  void turnPage(
    int direction,
    PageRow from,
    void Function(PageRow row, double y) then,
  );

  /// Another page or a dialog lies above.
  bool get covered;
}

/// A „(“ that made the line [id] a direction. When more follows its „)“ it
/// only belonged to what is said: the line is again what it was before.
class _Bracket {
  _Bracket(this.id, this.kind, this.roles);
  final String id;
  final BlockKind kind;
  final List<String> roles;

  /// The text at the moment it was closed.
  String? closed;
  bool space = false;
}

class _Signal extends ChangeNotifier {
  void call() => notifyListeners();
}

/// Everything about writing that is not the script itself: where the caret
/// is, which lines are chosen, which menu is open, and what each key does.
///
/// There is a single text field. It moves from line to line together with
/// its focus and its connection to the keyboard, so that neither is lost and
/// nothing typed in between goes astray: the text belongs to [place] from the
/// moment it changes, not from the next frame on.
///
/// Listeners hear when [place] or [chosen] changes, not while typing.
class WritingDesk extends ChangeNotifier {
  WritingDesk(this.editor, {bool touch = false, this._freely = false})
    : text = LineTextController(
        hidden: touch ? LineTextController.forKeyboards : '',
      ),
      touchKeyboard = touch {
    field = FocusNode(
      debugLabel: 'script line',
      onKeyEvent: _onFieldKey,
      skipTraversal: true,
    )..addListener(_onFieldFocus);
    page = FocusNode(debugLabel: 'script page', onKeyEvent: _onPageKey);
    text.addListener(_onText);
    editor.structure.addListener(_onStructure);
    editor.notes.addListener(_onNotes);
    _arrange();
    _countNotes();
  }

  final ScriptEditor editor;

  /// The keyboard may be one on the screen.
  final bool touchKeyboard;
  final LineTextController text;

  /// The focus of the text field, and of the page while lines are chosen.
  late final FocusNode field, page;
  final fieldKey = GlobalKey(debugLabel: 'script line field');
  late final formatter = DeskFormatter(this);

  /// Where the line being written stands, for the menus beside it.
  final link = LayerLink();

  /// What is searched for.
  late final find = FindState(this);

  DeskPage? view;

  /// Text of several lines was pasted at [after] (the start of the scene
  /// when null).
  void Function(String text, {required String sceneId, String? after})? onPaste;

  /// A note is to be pinned to a block or scene.
  void Function(String id)? onNote;

  /// The notes in the margin are asked for.
  VoidCallback? onShowNotes;

  /// Somebody is to read a scene, or no longer; null when that is not up to
  /// the member.
  void Function(String sceneId)? onShare;

  /// The free text of a scene is to be put in order.
  Future<void> Function(BuildContext context, String sceneId)? onStructure;

  /// How far that is, for the head of the scene; it keeps itself up to date
  /// and takes no room while nothing is going on.
  Widget Function(BuildContext context, String sceneId)? structureStatus;

  /// Text with several scenes was pasted into a page written freely: whether
  /// it is to be spread over as many; null leaves it out.
  Future<bool?> Function(List<({String title, String text})> scenes)? onScenes;

  /// One of the ways to write was chosen for this play.
  void Function(bool freely)? onPrefer;

  /// Who else reads single scenes, and what they remarked; null where that
  /// does not exist.
  SceneSharing? get sharing => _sharing;
  SceneSharing? _sharing;
  set sharing(SceneSharing? sharing) {
    if (sharing == _sharing) return;
    _sharing?.removeListener(_headings.call);
    _sharing = sharing?..addListener(_headings.call);
    _headings();
  }

  /// Something worth telling, with undo if it can be undone.
  void Function(String message, {bool undoable})? onNotice;

  /// Undo or redo changed something: the line [id], or since [before] nothing
  /// that is in a line. True when it is shown somewhere else than where one
  /// is writing; [show] puts the caret there, once the page is in front.
  bool Function(ScriptSource before, String? id, VoidCallback show)? onTravel;

  /// Escape left the line being written.
  VoidCallback? onLeave;

  /// Escape was pressed with nothing left to leave.
  VoidCallback? onEscape;

  // ---------------------------------------------------------------- Rows

  List<PageRow> _rows = const [];
  Map<PageRow, int> _index = const {};
  Map<String, SourceScene> _scenes = const {};
  Map<String, SourceRole> _roles = const {};
  List<String> _sceneOrder = const [];
  Map<String, List<String>> _lines = const {};
  Map<String, String> _sceneOf = const {};
  final _order = _Signal();
  final _headings = _Signal();
  bool _shelfOpen = false;

  /// Scenes may be written freely. Without that only those are that already
  /// have a free text.
  bool get freely => _freely;
  bool _freely;
  set freely(bool freely) {
    if (freely == _freely) return;
    _freely = freely;
    _restack();
  }

  /// A play without anything yet begins on a blank page.
  bool get beginsFreely => _freely && _begins;
  bool _begins = true;

  /// Which way to write was chosen last in this play, null for none.
  bool? get prefersFree => _prefers;
  bool? _prefers;
  set prefersFree(bool? freely) {
    if (freely == _prefers) return;
    _prefers = freely;
    _restack();
  }

  /// Nothing but the page is wanted: no choices beside the scenes.
  bool get quiet => _quiet;
  bool _quiet = false;
  set quiet(bool quiet) {
    if (quiet == _quiet) return;
    _quiet = quiet;
    _headings();
  }

  /// The scenes that stand on the page without lines.
  Set<String> _sheets = const {};

  /// Scenes with lines that are shown as free text. Not before that changes
  /// is it part of the script.
  final _opened = <String>{};

  /// Of those with lines: all of the free text was deleted just now.
  final _emptied = <String>{};

  /// Scenes without a line that are to be written in lines nevertheless.
  final _lined = <String>{};

  /// What [_opened] scenes say, for the script it was read from.
  ({ScriptSource source, String id, String text})? _drawing;

  /// The rows from top to bottom.
  List<PageRow> get rows => _rows;
  int? indexOf(PageRow row) => _index[row];

  /// Rows came, went or moved.
  Listenable get order => _order;

  /// Names, numbers, titles or notes changed, or who reads a scene.
  Listenable get headings => _headings;

  SourceScene? scene(String id) => _scenes[id];
  Iterable<SourceScene> get scenes => _sceneOrder.map((id) => _scenes[id]!);
  Iterable<SourceRole> get roles => _roles.values;
  SourceRole? role(String id) => _roles[id];
  SourceBlock? block(String id) => editor.block(id).value;

  /// The lines of a scene, in order; none while it is written freely.
  List<String> linesOf(String sceneId) =>
      _sheets.contains(sceneId) ? const [] : linesBeneath(sceneId);

  /// The lines it has, also when its free text stands for them.
  List<String> linesBeneath(String sceneId) => _lines[sceneId] ?? const [];
  String? sceneOf(String blockId) => _sceneOf[blockId];

  /// The names that speak, as they stand in front of the text.
  String speakers(SourceBlock block) =>
      block.roles.map((id) => _roles[id]?.name ?? id).join(', ');

  bool get shelfOpen => _shelfOpen;
  set shelfOpen(bool open) {
    if (open == _shelfOpen) return;
    _shelfOpen = open;
    _arrange();
    _order();
  }

  /// Scenes put aside, which are not played.
  List<SourceScene> get shelf => [
    for (final scene in scenes)
      if (scene.parked) scene,
  ];

  void _arrange() {
    final source = editor.source;
    _roles = {for (final role in source.roles) role.id: role};
    _scenes = {for (final scene in source.scenes) scene.id: scene};
    _sceneOrder = [for (final scene in source.scenes) scene.id];
    final lines = <String, List<String>>{}, sceneOf = <String, String>{};
    for (final block in source.blocks) {
      (lines[block.sceneId] ??= []).add(block.id);
      sceneOf[block.id] = block.sceneId;
    }
    _lines = lines;
    _sceneOf = sceneOf;
    _sortSheets(source);
    List<PageRow> rowsOf(SourceScene scene) => [
      PageRow(RowKind.scene, scene.id),
      if (_sheets.contains(scene.id))
        PageRow(RowKind.sheet, scene.id)
      else if (lines[scene.id] case final ids? when ids.isNotEmpty)
        for (final id in ids) PageRow(RowKind.line, id)
      else
        PageRow(RowKind.vacant, scene.id),
    ];
    final parked = [
      for (final scene in source.scenes)
        if (scene.parked) scene,
    ];
    _rows = [
      const PageRow(RowKind.cover),
      for (final scene in source.scenes)
        if (!scene.parked) ...rowsOf(scene),
      const PageRow(RowKind.tail),
      if (parked.isNotEmpty) ...[
        const PageRow(RowKind.shelf),
        if (_shelfOpen)
          for (final scene in parked) ...rowsOf(scene),
      ],
    ];
    _index = {for (final (i, row) in _rows.indexed) row: i};
  }

  bool _adrift = false;

  /// The line being written is out of sight and nowhere built: the page keeps
  /// the field until it is back.
  bool get adrift => _adrift;
  set adrift(bool value) {
    if (value == _adrift) return;
    _adrift = value;
    notifyListeners();
  }

  /// How many notes that are not done are pinned to a block or scene.
  int notesOn(String id) => _noted[id] ?? 0;
  Map<String, int> _noted = const {};

  /// Open remarks of reviewers on a line or scene.
  int remarksOn(String id) => _sharing?.remarksOn(id) ?? 0;

  void _countNotes() {
    final noted = <String, int>{};
    for (final note in editor.source.notes) {
      if (note.done || note.on == NoteTarget.role) continue;
      noted[note.target] = (noted[note.target] ?? 0) + 1;
    }
    _noted = noted;
  }

  void _onNotes() {
    _countNotes();
    _headings();
  }

  void _onStructure() {
    final before = _rows, at = _index[_place?.row];
    _forgetSheets();
    _arrange();
    if (at != null && !_index.containsKey(_place!.row)) {
      _besideLoss = _nearest(before, at);
    }
    if (!listEquals(before, _rows)) _order();
    _headings();
    // Lines that are gone are no longer chosen.
    if (_chosen.any((id) => !_sceneOf.containsKey(id))) {
      _chosen.removeWhere((id) => !_sceneOf.containsKey(id));
      notifyListeners();
    }
    if (_place?.part == LinePart.title) _pull();
    if (sheetId case final id? when !_scenes.containsKey(id)) {
      // A page that was still blank says nothing when it goes.
      _lineGone(_place!);
    }
    if (at != null && !_index.containsKey(_place!.row)) _otherWay(_place!);
  }

  /// Rows, headings and what is written, after the desk itself decided how a
  /// scene is to stand on the page.
  void _restack() {
    final before = _rows;
    _arrange();
    if (!listEquals(before, _rows)) _order();
    _headings();
  }

  // ------------------------------------------------------------- Writing

  WritingPlace? _place;

  /// Where the caret is; null while no line is written.
  WritingPlace? get place => _place;

  /// The block being written, if it is one.
  String? get lineId => switch (_place) {
    WritingPlace(:final id, part: LinePart.text || LinePart.role) => id,
    _ => null,
  };

  /// The scene whose free text is being written.
  String? get sheetId => switch (_place) {
    WritingPlace(:final id, part: LinePart.sheet) => id,
    _ => null,
  };

  final menu = ValueNotifier<LineMenu?>(null);
  Listenable? _watched;

  /// The text as of the last change that was passed on.
  String _seen = '';

  /// Set while the desk itself changes the text.
  bool _setting = false;

  /// Set while what was typed is passed on.
  bool _passing = false;

  /// A step is being taken back.
  bool _undoing = false;

  /// The free text shown is that of the lines and nowhere kept so far.
  bool _drawn = false;

  /// The page written freely that was left last, and where the caret was.
  (WritingPlace, int)? _rested;

  /// Where the caret was in each of them when it was left.
  final _carets = <String, int>{};

  /// The scene whose text was taken from under the caret as a whole, and what
  /// it said: that may stand in its lines now.
  (String, String)? _taken;

  /// A typed „/…“ that is not yet part of the script.
  bool _command = false;

  /// The space people type after „ROMEO:“ has nothing to separate.
  bool _dropSpace = false;

  /// The new line whose speaker is only proposed so far.
  String? _proposedIn;

  /// The typed bracket that made a line a direction.
  _Bracket? _bracket;

  /// The scene had no title when the caret came to it.
  bool _untitled = false;

  /// Keeps the caret in its column over several arrows up or down.
  double? _column;

  /// Kinds are tried out with Tab: who spoke before is kept.
  final _spoke = <String, List<String>>{};

  /// What stands at [place]; null when that is gone.
  String? textOf(WritingPlace place) => _textAt(place);

  String? _textAt(WritingPlace place) => switch (place.part) {
    LinePart.text => block(place.id)?.text,
    LinePart.title => _scenes[place.id]?.title,
    LinePart.sheet =>
      _scenes.containsKey(place.id) ? _sheetText(place.id) : null,
    LinePart.role => switch (block(place.id)) {
      null => null,
      final block => speakers(block),
    },
  };

  BlockKind? get kind => switch (lineId) {
    null => null,
    final id => block(id)?.kind,
  };

  void _setText(
    String line, {
    required int offset,
    int? base,
    TextAffinity affinity = TextAffinity.downstream,
  }) {
    _setting = true;
    _seen = line;
    text.setLine(line, offset: offset, base: base, affinity: affinity);
    _setting = false;
  }

  /// Puts the caret into [place], at the end of its text or at [offset]; the
  /// text from [base] on is selected.
  void write(
    WritingPlace place, {
    int? offset,
    int? base,
    TextAffinity affinity = TextAffinity.downstream,
    bool show = true,
  }) {
    if (_instead(place, offset) case (final other, final at)?) {
      return write(
        other,
        offset: at,
        base: base == null ? null : _instead(place, base)!.$2,
        show: show,
      );
    }
    if (!_index.containsKey(place.row)) {
      // Put aside and out of sight, or not arranged yet.
      if (_scenes[_sceneOf[place.id] ?? place.id]?.parked ?? false) {
        shelfOpen = true;
      } else {
        _onStructure();
      }
      if (!_index.containsKey(place.row)) return;
    }
    if (_textAt(place) == null) return;
    final moved = place != _place;
    if (moved) _leave();
    // Leaving the name may have written the text beside it.
    final line = _textAt(place);
    if (line == null) return;
    if (moved) {
      _untitled =
          place.part == LinePart.title && line.isEmpty && !isSheet(place.id);
    }
    _place = place;
    _column = null;
    text.tabs = place.part == LinePart.sheet;
    if (moved) text.mark(const []);
    _drawn = place.part == LinePart.sheet && _isDrawn(place.id);
    _setText(
      line,
      offset: offset ?? line.length,
      base: base,
      affinity: affinity,
    );
    _watched?.removeListener(_pull);
    _watched = switch (place.part) {
      LinePart.title => null,
      // Shown from its lines, it changes with them.
      LinePart.sheet when _drawn => Listenable.merge([
        editor.draft(place.id),
        editor,
      ]),
      LinePart.sheet => editor.draft(place.id),
      LinePart.text || LinePart.role => editor.block(place.id),
    }?..addListener(_pull);
    editor.setEditing(lineId ?? sheetId);
    _chosen.clear();
    _anchor = _head = null;
    if (place.part == LinePart.role) _offerRoles();
    if (!field.hasFocus) field.requestFocus();
    if (show) view?.show(place.row);
    notifyListeners();
  }

  /// Selects from [base] to [extent] in the text being written.
  void select(int base, int extent) {
    if (_place == null) return;
    _column = null;
    _setText(text.line, offset: extent, base: base);
  }

  /// Ends what was open in the line left behind.
  void _leave() {
    _watched?.removeListener(_pull);
    _watched = null;
    final place = _place;
    if (place == null) return;
    if (_command) {
      // An unfinished command was meant as text after all.
      editor.updateBlock(place.id, text: text.line);
    }
    _command = _dropSpace = false;
    _proposedIn = null;
    _bracket = null;
    menu.value = null;
    _rested = place.part == LinePart.sheet ? (place, text.extent) : null;
    if (_rested != null && text.line.isNotEmpty) {
      _carets[place.id] = text.extent;
    }
    if (_emptied.contains(place.id)) _soon(() => _returnLines(place.id));
    if (place.part == LinePart.role) {
      // Written out in full, a known name counts without Enter as well, and
      // a sentence is not lost.
      final known = _known(text.line);
      if (known != null && known.id != block(place.id)?.roles.singleOrNull) {
        editor.updateBlock(place.id, roles: [known.id]);
      } else if (_sentenceBeside) {
        editor.updateBlock(
          place.id,
          text: text.line.trim(),
          kind: BlockKind.direction,
          roles: const [],
        );
      }
    }
    _place = null;
  }

  /// Leaves the line: no caret on the page.
  void rest() {
    if (_place == null) return;
    _leave();
    _setText('', offset: 0);
    editor.setEditing(null);
    if (field.hasFocus) field.unfocus();
    notifyListeners();
  }

  /// The script changed under the caret: by undo, by a decision, or by
  /// somebody else.
  void _pull() {
    final place = _place;
    if (place == null || _setting) return;
    final now = _textAt(place);
    if (now == null) {
      _lineGone(place);
      return;
    }
    if (place.part == LinePart.role || now == text.line) return;
    if (_command) {
      // Nothing typed since is in the script, and the rest is as it was.
      if (text.collapsed && now == text.line.substring(text.extent)) return;
      _command = false;
      menu.value = null;
    }
    // A letter in the making would be torn apart. Keyboards on the screen
    // compose whole words, all the time.
    if (text.composing && (_passing || !touchKeyboard)) return;
    _bracket = null;
    final old = text.line;
    final sheet = place.part == LinePart.sheet;
    final moved = sheet ? movedCaret : movedOffset;
    if (sheet) {
      _drawn = _isDrawn(place.id);
      if (now.isEmpty) {
        _taken = (place.id, old);
        _carets[place.id] = text.extent;
      }
      view?.hold(place.id, old, now, caret: text.extent);
    }
    _setText(
      now,
      offset: moved(old, now, text.extent),
      base: text.collapsed ? null : moved(old, now, text.base),
    );
  }

  /// The line was deleted by somebody else while written in.
  void _lineGone(WritingPlace place) {
    // The order of the rows is announced after the line itself.
    scheduleMicrotask(() {
      if (_disposed || _place != place || _textAt(place) != null) return;
      final next = _besideLoss;
      _besideLoss = null;
      _command = false;
      // First, or a name typed beside the lost line would still be set.
      _setText('', offset: 0);
      _leave();
      if (next != null) {
        write(_placeOf(next));
      } else {
        rest();
        // The keys go on working, to undo further above all.
        if (!touchKeyboard) page.requestFocus();
      }
    });
  }

  /// The place the caret takes when its line is gone.
  PageRow? _besideLoss;

  /// The line closest to the lost one at [index] of [before] that is still
  /// there: the next of its scene, the one above, then any.
  PageRow? _nearest(List<PageRow> before, int index) {
    bool stays(PageRow row) =>
        (row.kind == RowKind.line || row.kind == RowKind.sheet) &&
        _index.containsKey(row);
    final below = before
        .skip(index + 1)
        .takeWhile((row) => row.kind == RowKind.line);
    return below.where(stays).firstOrNull ??
        before.take(index).toList().reversed.where(stays).firstOrNull ??
        before.skip(index).where(stays).firstOrNull;
  }

  static WritingPlace _placeOf(PageRow row) =>
      WritingPlace(row.id, switch (row.kind) {
        RowKind.scene => LinePart.title,
        RowKind.sheet => LinePart.sheet,
        _ => LinePart.text,
      });

  void _onFieldFocus() {
    if (field.hasFocus || _place == null) return;
    // Where the focus went is known once the change is complete.
    scheduleMicrotask(() {
      if (_disposed || field.hasFocus || _place == null) return;
      if (view?.covered ?? false) return;
      final now = FocusManager.instance.primaryFocus;
      if (_inMenu(now)) {
        FocusManager.instance.addListener(_afterMenu);
        return;
      }
      if ((now == null || now is FocusScopeNode) && !touchKeyboard) {
        // A window in the background gets the focus back by itself. Lost to
        // nothing else, it returns: the keys must never go nowhere. On a
        // phone the keyboard was closed.
        final app = WidgetsBinding.instance.lifecycleState;
        if (app == null || app == AppLifecycleState.resumed) {
          field.requestFocus();
        }
        return;
      }
      _leave();
      _setText('', offset: 0);
      editor.setEditing(null);
      notifyListeners();
    });
  }

  /// The entries of a menu take the focus as the pointer passes over them.
  static bool _inMenu(FocusNode? node) {
    final context = node?.context;
    return context?.findAncestorWidgetOfExactType<MenuItemButton>() != null ||
        context?.findAncestorWidgetOfExactType<SubmenuButton>() != null;
  }

  /// It was only borrowed: the caret is back once the menu is closed.
  void _afterMenu() {
    final now = FocusManager.instance.primaryFocus;
    if (_inMenu(now)) return;
    FocusManager.instance.removeListener(_afterMenu);
    if (_disposed || _place == null || field.hasFocus) return;
    if (now == null || now is FocusScopeNode) {
      if (!(view?.covered ?? false)) field.requestFocus();
    } else {
      _onFieldFocus();
    }
  }

  /// Takes the focus back after the window or a dialog had it.
  void refocus() {
    if (_place != null && !field.hasFocus) field.requestFocus();
  }

  // ----------------------------------------------------------- Selection

  /// The chosen lines, in no particular order.
  final _chosen = <String>{};
  String? _anchor, _head;
  Set<String> get chosen => _chosen;
  bool isChosen(String id) => _chosen.contains(id);

  /// The chosen lines from top to bottom, or the one being written.
  List<String> get subject {
    if (_chosen.isEmpty) return [?lineId];
    return [
      for (final row in _rows)
        if (row.kind == RowKind.line && _chosen.contains(row.id)) row.id,
    ];
  }

  // -------------------------------------------------------------------

  /// For the extensions; `notifyListeners` is protected.
  void _tell() => notifyListeners();

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    FocusManager.instance.removeListener(_afterMenu);
    _watched?.removeListener(_pull);
    _sharing?.removeListener(_headings.call);
    editor.structure.removeListener(_onStructure);
    editor.notes.removeListener(_onNotes);
    text.dispose();
    field.dispose();
    page.dispose();
    menu.dispose();
    find.dispose();
    _order.dispose();
    _headings.dispose();
    super.dispose();
  }
}

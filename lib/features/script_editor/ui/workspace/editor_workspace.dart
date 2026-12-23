import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../../../../core/app_controller.dart';
import '../../../../shared/feedback.dart';
import '../../../../shared/format.dart';
import '../../../../shared/layout/breakpoints.dart';
import '../../../../shared/navigation.dart';
import '../../../../shared/widgets/notice_bar.dart';
import '../../../scripts/ui/writing_actions.dart' show deleteDraft;
import '../../domain/planning/script_timeline.dart' show aboutTime;
import '../../domain/script_editor.dart';
import '../../domain/script_source.dart';
import '../actions/edit_dialogs.dart' as edit;
import '../actions/line_actions.dart';
import '../dialogs/jump_palette.dart';
import '../dialogs/keys_help.dart';
import '../dialogs/paste_preview.dart';
import '../dialogs/publish_dialog.dart';
import '../dialogs/role_matrix.dart';
import '../dialogs/text_conflicts_dialog.dart';
import '../line_look.dart';
import '../manuscript/manuscript_list.dart';
import '../manuscript/manuscript_view.dart';
import '../panels/scene_rail.dart';
import '../panels/side_column.dart';
import '../planning/planning.dart';
import '../planning/planning_parts.dart' show commandKey;
import '../undo_message.dart';
import 'choice_bar.dart';
import 'find_bar.dart';
import 'keyboard_bar.dart';
import 'start_page.dart';
import 'top_bar.dart';
import 'workbench.dart';

/// The whole editor around an open script: the manuscript in the middle, the
/// scenes on its left, everything about the play on its right.
class EditorWorkspace extends StatefulWidget {
  const EditorWorkspace({
    super.key,
    required this.editor,
    required this.title,
    this.controller,
    this.blockId,
  });
  final ScriptEditor editor;
  final String title;

  /// Without it there is no casting; for tests and previews.
  final AppController? controller;

  /// The line to begin at.
  final String? blockId;

  /// From here on the scenes stand beside the manuscript, and with [both] the
  /// column on the right as well.
  static const wide = Breakpoints.rail;
  static const both = 1240.0;

  /// The column takes all its tabs, with a count behind one.
  static const rail = 268.0, side = 360.0;

  @override
  State<EditorWorkspace> createState() => _EditorWorkspaceState();
}

class _EditorWorkspaceState extends State<EditorWorkspace>
    implements Workbench {
  @override
  late final WritingDesk desk;
  @override
  final list = ManuscriptListController();
  @override
  late final ScriptInsight insight;
  @override
  ScriptEditor get editor => widget.editor;
  @override
  String get title => widget.title;
  @override
  AppController? get controller => widget.controller;

  final _scope = FocusScopeNode(debugLabel: 'script editor');
  final _reading = ValueNotifier<String?>(null);
  final _findBar = GlobalKey<FindBarState>();
  EditorView _view = EditorView.write;
  final _visited = {EditorView.write};

  /// Null as long as the width decides.
  bool? _railOpen, _sideOpen;
  SideTab _tab = SideTab.roles;

  /// Nothing but the page.
  bool _quiet = false;
  bool _finding = false;

  /// Where the caret was when the manuscript was left for another view.
  ({WritingPlace place, int offset})? _left;

  /// What is written while the play is empty.
  final _first = TextEditingController();

  bool get _empty => desk.scenes.isEmpty;

  @override
  void initState() {
    super.initState();
    final touch = switch (defaultTargetPlatform) {
      TargetPlatform.android || TargetPlatform.iOS => true,
      _ => false,
    };
    // A screen reader would read the hidden start of each line.
    final reader = WidgetsBinding
        .instance
        .platformDispatcher
        .accessibilityFeatures
        .accessibleNavigation;
    desk = WritingDesk(editor, touch: touch && !reader)
      ..onPaste = _paste
      ..onNote = _note
      ..onShowNotes = (() => _openSide(SideTab.notes))
      ..onNotice = _notice
      // Nobody should have to press it twice to get everything back.
      ..onLeave = (() => _quiet ? _setQuiet(false) : null)
      ..onEscape = _escape;
    _wasEmpty = _empty;
    insight = ScriptInsight(editor);
    list.scroll.addListener(_read);
    desk.addListener(_read);
    desk.order.addListener(_arranged);
    _first.addListener(_firstWritten);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _read();
      if (widget.blockId case final id? when desk.block(id) != null) {
        openBlock(id);
      }
    });
  }

  @override
  void dispose() {
    desk.order.removeListener(_arranged);
    desk.removeListener(_read);
    list.dispose();
    insight.dispose();
    desk.dispose();
    _scope.dispose();
    _reading.dispose();
    _first.dispose();
    super.dispose();
  }

  // ----------------------------------------------------------- Following

  bool _wasEmpty = false;

  void _arranged() {
    final begun = _wasEmpty && !_empty;
    if (_empty != _wasEmpty) setState(() => _wasEmpty = _empty);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _read();
      // The first page took its field, and with it the focus, along.
      if (begun &&
          desk.place == null &&
          !desk.touchKeyboard &&
          !(desk.view?.covered ?? false)) {
        desk.page.requestFocus();
      }
    });
  }

  /// The scene one is in: that of the line being written while it is in
  /// view, else the one in the upper part of the page.
  void _read() {
    final place = desk.place;
    if (place != null) {
      final span = list.span(place.row);
      if (span != null && span.bottom > 0 && span.top < list.height) {
        _reading.value = desk.sceneOf(place.id) ?? place.id;
        return;
      }
    }
    final row = list.at(list.height * .25);
    if (row == null) return;
    _reading.value = switch (row.kind) {
      RowKind.line => desk.sceneOf(row.id),
      RowKind.scene || RowKind.vacant => row.id,
      RowKind.cover => desk.scenes.firstOrNull?.id,
      _ => desk.scenes.where((s) => !s.parked).lastOrNull?.id,
    };
  }

  void _notice(String message, {bool undoable = false}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (undoable) return showUndo(messenger, editor, message, undo: desk.undo);
    messenger.removeCurrentSnackBar();
    showDone(context, message);
  }

  // ------------------------------------------------------------- Leading

  void _show(EditorView view) {
    if (view == _view) return;
    if (_view == EditorView.write) {
      final place = desk.place;
      _left = place == null ? null : (place: place, offset: desk.text.extent);
      desk.rest();
      desk.clearChoice();
    }
    setState(() {
      _view = view;
      _visited.add(view);
    });
    _scope.requestFocus();
    if (view == EditorView.write) {
      if (_left case final left?) {
        _left = null;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !desk.touchKeyboard) {
            desk.write(left.place, offset: left.offset);
          }
        });
      }
    }
  }

  /// Runs [act] once the manuscript is laid out.
  void _inManuscript(VoidCallback act) {
    if (_view == EditorView.write) return act();
    _left = null;
    _show(EditorView.write);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) act();
    });
  }

  void _goTo(PageRow row, WritingPlace place) => _inManuscript(() {
    if (desk.indexOf(row) == null) desk.shelfOpen = true;
    if (desk.indexOf(row) == null) return;
    list.jumpTo(row, alignment: row.kind == RowKind.scene ? .04 : .25);
    // The keyboard of a phone would cover what one wants to see.
    desk.touchKeyboard ? desk.rest() : desk.write(place, show: false);
    // Until the page is laid out the list still knows the old place.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _read();
    });
  });

  @override
  void openBlock(String id) =>
      _goTo(PageRow(RowKind.line, id), WritingPlace(id));

  @override
  void openScene(String id) {
    final first = desk.linesOf(id).firstOrNull;
    _goTo(
      PageRow(RowKind.scene, id),
      first == null ? WritingPlace(id, LinePart.title) : WritingPlace(first),
    );
  }

  @override
  void openRole(String id) {
    final lines = [
      for (final row in desk.rows)
        if (row.kind == RowKind.line) row.id,
    ];
    final from = desk.subject.lastOrNull ?? list.at(list.height * .25)?.id;
    final at = from == null ? -1 : lines.indexOf(from);
    bool speaks(String line) => desk.block(line)?.roles.contains(id) ?? false;
    final next =
        lines.skip(at + 1).where(speaks).firstOrNull ??
        lines.where(speaks).firstOrNull;
    if (next != null) openBlock(next);
  }

  // ------------------------------------------------------------- Columns

  bool _railIn(double width) =>
      width >= EditorWorkspace.wide && (_railOpen ?? true) && !_quiet;
  bool _sideIn(double width) =>
      width >= EditorWorkspace.wide &&
      (_sideOpen ?? width >= EditorWorkspace.both) &&
      !_quiet;

  void _toggleRail() {
    final width = MediaQuery.sizeOf(context).width;
    if (width < EditorWorkspace.wide) return _railSheet();
    final open = !_railIn(width);
    setState(() {
      _railOpen = open;
      if (open && width < EditorWorkspace.both) _sideOpen = false;
    });
  }

  void _toggleSide() {
    final width = MediaQuery.sizeOf(context).width;
    if (width < EditorWorkspace.wide) return _sideSheet();
    _setSide(!_sideIn(width));
  }

  void _setSide(bool open) => setState(() {
    _sideOpen = open;
    if (open && MediaQuery.sizeOf(context).width < EditorWorkspace.both) {
      _railOpen = false;
    }
  });

  void _openSide(SideTab tab) {
    setState(() {
      _tab = tab;
      _quiet = false;
    });
    if (MediaQuery.sizeOf(context).width < EditorWorkspace.wide) {
      _sideSheet();
    } else {
      _setSide(true);
    }
  }

  Future<void> _sheet(Widget Function(BuildContext context) builder) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (context) => SizedBox(
          height: MediaQuery.sizeOf(context).height * .82,
          child: builder(context),
        ),
      );

  void _railSheet() => _sheet(
    (context) => SceneRail(
      bench: this,
      reading: _reading,
      onOpened: () => Navigator.pop(context),
    ),
  );

  void _sideSheet() => _sheet(
    (context) => StatefulBuilder(
      builder: (context, rebuild) => SideColumn(
        bench: this,
        tab: _tab,
        onTab: (tab) {
          _tab = tab;
          rebuild(() {});
        },
        onOpened: () => Navigator.pop(context),
      ),
    ),
  );

  // ------------------------------------------------------------- Actions

  void _escape() {
    if (_finding) return _closeFind();
    if (_quiet) _setQuiet(false);
  }

  void _setQuiet(bool quiet) {
    if (_view != EditorView.write) _show(EditorView.write);
    setState(() => _quiet = quiet);
    if (quiet) {
      _notice('Mit Esc kommt alles zurück');
    } else {
      ScaffoldMessenger.of(context).removeCurrentSnackBar();
    }
  }

  void _find([String text = '']) => _inManuscript(() {
    // A chosen word is what one looks for.
    final chosen = desk.place == null || desk.text.collapsed
        ? ''
        : desk.text.line.substring(desk.text.start, desk.text.end);
    final from =
        desk.lineId ??
        desk.subject.firstOrNull ??
        list.at(list.height * .1)?.id;
    setState(() => _finding = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _findBar.currentState?.begin(text.isEmpty ? chosen : text, from: from);
    });
  });

  void _closeFind() {
    final hit = desk.find.hit;
    desk.find.close();
    setState(() => _finding = false);
    if (hit != null && !desk.touchKeyboard && desk.block(hit.blockId) != null) {
      desk.write(WritingPlace(hit.blockId), base: hit.start, offset: hit.end);
    } else {
      _scope.requestFocus();
      desk.refocus();
    }
  }

  void _jump() =>
      showJumpPalette(context, this, actions: _actions(), onFind: _find);

  Future<void> _paste(
    String text, {
    required String sceneId,
    String? after,
  }) async {
    final place = desk.place;
    final choice = await showPastePreview(
      context,
      editor,
      text: text,
      intoLine: place != null && place.id == after,
    );
    if (!mounted) return;
    switch (choice) {
      case null:
        break;
      case PasteAsLine(:final text):
        desk.pasteAsLine(text);
      case PasteParsed(:final parsed):
        final ids = editor.insertParsed(parsed, sceneId: sceneId, after: after);
        _pasted(ids);
    }
  }

  void _pasted(List<String> ids) {
    if (ids.lastOrNull case final last? when desk.block(last) != null) {
      openBlock(last);
    }
    _notice(
      '${Fmt.count(ids.length, 'Zeile', 'Zeilen')} eingefügt',
      undoable: true,
    );
  }

  /// From the menu: below the line one is in, or as the first text.
  Future<void> _pasteSomewhere() async {
    final after = desk.subject.lastOrNull;
    final scene = after == null
        ? _reading.value ?? desk.scenes.lastOrNull?.id
        : desk.sceneOf(after);
    if (scene != null) {
      return _paste(
        '',
        sceneId: scene,
        after: after ?? desk.linesOf(scene).lastOrNull,
      );
    }
    final choice = await showPastePreview(context, editor);
    if (!mounted || choice is! PasteParsed) return;
    final ids = editor.together(
      () => editor.insertParsed(choice.parsed, sceneId: editor.insertScene()),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _pasted(ids);
    });
  }

  /// Leaves the first page, with its title or with a line that was begun
  /// there. What is typed until the manuscript stands comes along.
  void _start() {
    if (!_empty) return;
    final title = desk.speaksIn(_first.text) ? '' : _first.text.trim();
    if (title.isNotEmpty) _first.clear();
    final scene = editor.insertScene(title: title);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final typed = _first.text;
      _first.clear();
      desk.addLine(scene);
      unawaited(desk.type(typed));
    });
  }

  void _firstWritten() {
    if (_empty && desk.speaksIn(_first.text)) _start();
  }

  void _note([String? id]) {
    final target = id ?? desk.subject.firstOrNull ?? desk.place?.id;
    if (target == null) return _openSide(SideTab.notes);
    final scene = desk.scene(target);
    edit.addNote(
      context,
      desk,
      on: scene == null ? NoteTarget.block : NoteTarget.scene,
      target: target,
      title: scene == null
          ? 'Randnotiz zur Zeile'
          : 'Randnotiz zu ${desk.sceneName(scene)}',
    );
  }

  Future<void> _publish() async {
    final edition = await showPublishDialog(context, this);
    if (edition != null && mounted) {
      _notice('Ausgabe ${edition.edition} ist veröffentlicht');
    }
  }

  Future<void> _delete(AppController controller) async {
    final page = Navigator.of(context);
    if (await deleteDraft(context, controller, editor.productionId) &&
        mounted) {
      page.pop();
    }
  }

  void _readThrough() {
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    openPage<void>(
      context,
      ReadThroughScreen(
        editor: editor,
        fromBlockId: desk.subject.firstOrNull,
        fromSceneId: desk.subject.isEmpty ? _reading.value : null,
        onOpenBlock: openBlock,
      ),
      fullscreen: true,
    );
  }

  List<DeskAction> _actions() {
    final wide = MediaQuery.sizeOf(context).width >= EditorWorkspace.wide;
    final writing = _view == EditorView.write;
    final publishable = editor.publishable;
    return [
      if (!wide)
        DeskAction(
          Icons.publish_rounded,
          'Veröffentlichen …',
          publishable && !_empty ? _publish : null,
        ),
      DeskAction(
        Icons.redo_rounded,
        'Wiederholen',
        editor.canRedo ? desk.redo : null,
        keys: '$commandKey+Umschalt+Z',
      ),
      if (writing)
        DeskAction(
          Icons.search_rounded,
          'Suchen und ersetzen',
          _find,
          keys: '$commandKey+F',
        ),
      DeskAction(
        Icons.near_me_outlined,
        'Springen …',
        _jump,
        keys: '$commandKey+K',
      ),
      if (writing && !_empty)
        DeskAction(
          Icons.fullscreen_rounded,
          'Nur schreiben',
          () => _setQuiet(!_quiet),
        ),
      DeskAction(
        Icons.content_paste_rounded,
        'Text einfügen …',
        _pasteSomewhere,
      ),
      DeskAction(
        Icons.sticky_note_2_outlined,
        'Randnotiz …',
        _empty ? null : _note,
        keys: '$commandKey+Umschalt+M',
      ),
      DeskAction(
        Icons.grid_on_rounded,
        'Rollenmatrix',
        _empty ? null : () => showRoleMatrix(context, this),
      ),
      DeskAction(
        Icons.format_list_numbered_rounded,
        'Szenen neu nummerieren',
        _empty
            ? null
            : () {
                editor.renumberScenes();
                _notice('Szenen neu nummeriert', undoable: true);
              },
      ),
      DeskAction(
        Icons.record_voice_over_outlined,
        'Leseprobe',
        _empty ? null : _readThrough,
      ),
      DeskAction(
        Icons.print_outlined,
        'Drucken …',
        _empty
            ? null
            : () => showPrintSheet(
                context,
                editor: editor,
                title: title,
                subtitle:
                    controller?.productionById(editor.productionId)?.subtitle ??
                    '',
              ),
      ),
      if (!desk.touchKeyboard)
        DeskAction(
          Icons.keyboard_outlined,
          'Tasten',
          () => showKeysHelp(context),
        ),
      if (controller case final controller?
          when editor.history?.canDelete ?? false)
        DeskAction(
          Icons.delete_outline_rounded,
          'Entwurf löschen …',
          () => _delete(controller),
          destructive: true,
        ),
    ];
  }

  /// Keys for the whole page. They come here after the line being written.
  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (!_finding && !_quiet) return KeyEventResult.ignored;
      _escape();
      return KeyEventResult.handled;
    }
    final command =
        !keys.isAltPressed &&
        (appleKeys
            ? keys.isMetaPressed && !keys.isControlPressed
            : keys.isControlPressed && !keys.isMetaPressed);
    if (!command) return KeyEventResult.ignored;
    final shift = keys.isShiftPressed;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.keyF when !shift:
        _find();
      case LogicalKeyboardKey.keyK when !shift:
        _jump();
      case LogicalKeyboardKey.keyM when shift:
        _note();
      case LogicalKeyboardKey.keyS when !shift:
        // Instead of the browser's own dialog.
        unawaited(editor.flush());
      case LogicalKeyboardKey.keyZ when !_inField:
        shift ? desk.redo() : desk.undo();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// Another text field undoes by itself. That of the first page has nothing
  /// to undo while it is empty.
  bool get _inField {
    final field = FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<EditableText>();
    return field != null && !(_empty && field.controller.text.isEmpty);
  }

  // --------------------------------------------------------------- Build

  String _summary() {
    final scenes = desk.scenes.where((s) => !s.parked).length;
    return [
      Fmt.count(scenes, 'Szene', 'Szenen'),
      if (desk.roles.isNotEmpty)
        Fmt.count(desk.roles.length, 'Rolle', 'Rollen'),
      if (insight.statistics.duration > Duration.zero)
        aboutTime(insight.statistics.duration),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= EditorWorkspace.wide;
    final writing = _view == EditorView.write;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final hairline = BorderSide(
      color: scheme.outlineVariant.withValues(alpha: .6),
    );
    final page = FocusScope(
      node: _scope,
      autofocus: true,
      onKeyEvent: _key,
      child: Scaffold(
        backgroundColor: scheme.surface,
        body: Column(
          children: [
            if (!_quiet)
              TopBar(
                bench: this,
                view: _view,
                onView: _show,
                wide: wide,
                railOpen: _railIn(size.width),
                sideOpen: _sideIn(size.width),
                onRail: _toggleRail,
                onSide: _toggleSide,
                onFind: _find,
                onPublish: _empty ? null : _publish,
                actions: _actions,
                showViews: !keyboard && size.height > 480,
              ),
            _Notices(bench: this),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (writing && _railIn(size.width))
                    SizedBox(
                      width: EditorWorkspace.rail,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: BorderDirectional(end: hairline),
                        ),
                        child: SceneRail(bench: this, reading: _reading),
                      ),
                    ),
                  Expanded(child: _middle(wide)),
                  if (writing && _sideIn(size.width))
                    SizedBox(
                      width: EditorWorkspace.side,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: BorderDirectional(start: hairline),
                        ),
                        child: SideColumn(
                          bench: this,
                          tab: _tab,
                          onTab: (tab) => setState(() => _tab = tab),
                          onClose: () => _setSide(false),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (writing && desk.touchKeyboard)
              SafeArea(top: false, child: KeyboardBar(desk: desk)),
          ],
        ),
      ),
    );
    if (size.width < Breakpoints.compact) return page;
    // Messages do not lie across the whole page.
    return Theme(
      data: theme.copyWith(
        snackBarTheme: theme.snackBarTheme.copyWith(width: 440),
      ),
      child: page,
    );
  }

  Widget _middle(bool wide) => Stack(
    children: [
      for (final view in EditorView.values)
        if (_visited.contains(view))
          Positioned.fill(
            key: ValueKey(view),
            // Left as it was, scrolled where it was.
            child: Offstage(
              offstage: view != _view,
              child: TickerMode(
                enabled: view == _view,
                child: ExcludeFocus(
                  excluding: view != _view,
                  child: switch (view) {
                    EditorView.write => _manuscript(),
                    EditorView.plan => ScenePlanView(
                      editor: editor,
                      onOpenBlock: openBlock,
                      onOpenScene: openScene,
                    ),
                    EditorView.characters => CharactersView(
                      editor: editor,
                      onOpenBlock: openBlock,
                      onOpenScene: openScene,
                    ),
                  },
                ),
              ),
            ),
          ),
    ],
  );

  Widget _manuscript() => _empty
      ? StartPage(
          title: title,
          first: _first,
          onStart: _start,
          onPaste: _pasteSomewhere,
          autofocus: !desk.touchKeyboard,
        )
      : Column(
          children: [
            if (_finding)
              FindBar(key: _findBar, desk: desk, onClose: _closeFind),
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ManuscriptView(
                      desk: desk,
                      list: list,
                      title: title,
                      summary: _summary,
                      summaryChanged: Listenable.merge([
                        insight,
                        desk.order,
                        desk.headings,
                      ]),
                      rolesBelow: desk.touchKeyboard,
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Center(
                      heightFactor: 1,
                      child: ChoiceBar(desk: desk),
                    ),
                  ),
                  if (_quiet)
                    Positioned(
                      top: MediaQuery.paddingOf(context).top + StageSpace.s,
                      right: StageSpace.s,
                      child: IconButton(
                        tooltip: 'Alles wieder zeigen (Esc)',
                        onPressed: () => _setQuiet(false),
                        icon: const Icon(Icons.fullscreen_exit_rounded),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
}

/// What stands in the way of saving, below the bar at the top.
class _Notices extends StatelessWidget {
  const _Notices({required this.bench});
  final Workbench bench;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: bench.editor,
    builder: (context, _) {
      final editor = bench.editor;
      final conflicts = editor.conflicts, texts = editor.textConflicts;
      final failed = editor.saveState == SaveState.failed;
      final deleted = editor.history?.isDeleted ?? false;
      final bars = [
        if (editor.problem case final problem?)
          NoticeBar(
            userMessage(problem),
            icon: Icons.error_outline_rounded,
            tone: NoticeTone.error,
            actionLabel: deleted
                ? 'Alles kopieren'
                : failed
                ? 'Erneut versuchen'
                : 'Verstanden',
            onAction: deleted
                ? bench.desk.copyAll
                : failed
                ? editor.flush
                : editor.dismissProblem,
          ),
        if (conflicts.isNotEmpty)
          NoticeBar(
            conflicts.length == 1
                ? 'Eine Zeile wurde gleichzeitig geändert.'
                : '${conflicts.length} Zeilen wurden gleichzeitig geändert.',
            icon: Icons.call_split_rounded,
            actionLabel: 'Zeigen',
            onAction: () => bench.openBlock(conflicts.first.id),
          ),
        if (texts.isNotEmpty)
          TextConflictsBar(
            texts: texts,
            onOpen: () => showTextConflicts(context, editor),
          ),
      ];
      return Column(
        children: [
          for (final bar in bars)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                StageSpace.m,
                StageSpace.s,
                StageSpace.m,
                0,
              ),
              child: bar,
            ),
        ],
      );
    },
  );
}

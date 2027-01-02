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
import '../../../scripts/data/script_writing.dart' show ScriptWriting;
import '../../../scripts/ui/writing_actions.dart' show deleteDraft;
import '../../data/scene_structuring.dart';
import '../../domain/planning/scene_plan.dart' show sceneLabel, sceneNumbers;
import '../../domain/planning/script_timeline.dart' show aboutTime;
import '../../domain/script_checks.dart' show freeScenes;
import '../../domain/script_editor.dart';
import '../../domain/script_source.dart';
import '../../state/page_format_store.dart';
import '../../state/page_marks_store.dart';
import '../../state/scene_sharing.dart';
import '../../state/scene_structure.dart';
import '../../state/story_ai.dart';
import '../actions/edit_dialogs.dart' as edit;
import '../actions/line_actions.dart';
import '../ai/story_ai_flow.dart';
import '../dialogs/jump_palette.dart';
import '../dialogs/keys_help.dart';
import '../dialogs/overview_screen.dart';
import '../dialogs/paste_preview.dart';
import '../dialogs/publish_dialog.dart';
import '../dialogs/text_conflicts_dialog.dart';
import '../free/free_paste.dart';
import '../free/free_sheet.dart';
import '../free/structure_flow.dart';
import '../line_look.dart';
import '../manuscript/manuscript_list.dart';
import '../manuscript/manuscript_view.dart';
import '../panels/scene_rail.dart';
import '../panels/side_column.dart';
import '../planning/planning.dart';
import '../planning/planning_parts.dart' show commandKey;
import '../story/capture/capture_dialog.dart';
import '../story/concept/concept_view.dart';
import '../story/figures_page.dart';
import '../story/notebook/notebook_view.dart';
import '../story/plot_page.dart';
import '../story/sharing/share_scenes_page.dart';
import '../story/story_desk.dart';
import '../story/story_undo.dart';
import '../undo_message.dart';
import 'choice_bar.dart';
import 'find_bar.dart';
import 'kept_pages.dart';
import 'keyboard_bar.dart';
import 'page_count.dart';
import 'page_sheet.dart';
import 'start_page.dart';
import 'top_bar.dart';
import 'undo_trail.dart';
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
    this.offset = 0,
    this.begin = false,
    this.freely,
    this.prefersFree,
    this.onPrefersFree,
    this.onSheet,
    this.area,
    this.onArea,
    @visibleForTesting this.storyAi,
  });
  final ScriptEditor editor;
  final String title;

  /// Without it there is no casting; for tests and previews.
  final AppController? controller;

  /// The line to begin at, or the scene written freely, there at [offset].
  final String? blockId;
  final int offset;

  /// Whether scenes can be written freely; null asks the [controller].
  final bool? freely;

  /// Which way to write was chosen last on this device; [onPrefersFree] hears
  /// of it, to keep it.
  final bool? prefersFree;
  final ValueChanged<bool>? onPrefersFree;

  /// Hears in the pauses, and at the end, where in a scene written freely one
  /// is at work, to go on there the next time; null for a line.
  final ValueChanged<({String sceneId, int offset})?>? onSheet;

  /// Goes straight into the first line instead of asking how to begin; for a
  /// play nobody has written anything in yet.
  final bool begin;

  /// Where one was at work last, to go on there as long as the play has
  /// nothing but plans; null is the manuscript. [onArea] hears of every
  /// change, to keep it.
  final StoryArea? area;
  final ValueChanged<StoryArea?>? onArea;

  /// Injected in tests; in the app created when the server supports `storyAi`.
  final StoryAi? storyAi;

  /// From here on the scenes stand beside the manuscript, and with [both] the
  /// column on the right as well.
  static const wide = Breakpoints.rail;
  static const both = 1240.0;

  static const rail = 268.0;

  /// The column on the right takes all its tabs, with a count behind one, but
  /// leaves the page what it needs for the names to stand beside the text.
  static double sideFor(double window) =>
      (window - rail - 624).clamp(360.0, 400.0);

  @override
  State<EditorWorkspace> createState() => _EditorWorkspaceState();
}

class _EditorWorkspaceState extends State<EditorWorkspace>
    implements Workbench {
  @override
  late final WritingDesk desk;
  late final SceneStructuring structuring;
  @override
  final list = ManuscriptListController();
  @override
  late final ScriptInsight insight;
  @override
  late final PageCount pages;
  @override
  ScriptEditor get editor => widget.editor;
  @override
  String get title => widget.title;
  @override
  AppController? get controller => widget.controller;
  @override
  late final StoryDesk story;
  @override
  ValueListenable<String?> get reading => _reading;

  /// Null where single scenes cannot be shared.
  SceneSharing? _sharing;

  /// Null where the server does not support on-demand AI assistance.
  StoryAi? _ai;
  bool _ownsAi = false;
  StoryAiFlow? _aiFlow;

  final _scope = FocusScopeNode(debugLabel: 'script editor');
  final _reading = ValueNotifier<String?>(null);
  final _findBar = GlobalKey<FindBarState>();

  /// Where it began.
  late final EditorView _home;
  late EditorView _view;

  /// The pages that links led away from, the last one at the end: the way
  /// back.
  final _trail = <({StoryArea? area, String? chosen})>[];

  /// Null as long as the width decides. An empty play opens without them.
  bool? _railOpen, _sideOpen;
  late SideTab _tab =
      editor.source.cards.isEmpty || !SideTab.story.isOpen(_access)
      ? SideTab.roles
      : SideTab.story;

  /// The column as a sheet, where there is no room beside the page.
  bool _sideUp = false;

  /// Nothing but the page.
  bool _quiet = false;
  bool _finding = false;

  /// Where the caret was when the manuscript was left for another view.
  ({WritingPlace place, int offset})? _left;

  /// What is written while the play is empty.
  final _first = TextEditingController();

  bool get _empty => desk.scenes.isEmpty;

  /// What of the story is shared with the member.
  StoryAccess get _access => editor.access.value;

  @override
  void initState() {
    super.initState();
    if (widget.begin && editor.source.scenes.isEmpty) editor.insertScene();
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
    desk =
        WritingDesk(
            editor,
            touch: touch && !reader,
            freely: widget.freely ?? controller?.writesFreely ?? false,
          )
          ..prefersFree = widget.prefersFree
          ..onPrefer = widget.onPrefersFree
          ..onPaste = _paste
          ..onScenes = _pasteScenes
          ..onNote = _note
          ..onShowNotes = (() => _openSide(SideTab.notes))
          ..onNotice = _notice
          // Nobody should have to press it twice to get everything back.
          ..onLeave = (() => _quiet ? _setQuiet(false) : null)
          ..onTravel = _travelled
          ..onEscape = _escape;
    structuring = SceneStructuring(
      context,
      editor,
      controller: controller,
      isHere: () => _view == EditorView.write,
      onDone: _structured,
    );
    desk
      ..onStructure = ((_, id) => structuring.start(id))
      ..structureStatus = ((_, id) => structuring.statusOf(id));
    structuring.runs?.addListener(_makeRoom);
    if (controller case final controller? when controller.sharesScenes) {
      desk.sharing = _sharing = SceneSharing(controller, editor);
      _mayShare();
    }
    if (widget.storyAi case final injected?) {
      _ai = injected;
      _ownsAi = false;
    } else if (controller case final controller? when controller.hasStoryAi) {
      _ai = StoryAi(controller, editor);
      _ownsAi = true;
    }
    if (_ai case final ai?) {
      _aiFlow = StoryAiFlow(
        page: context,
        bench: this,
        ai: ai,
        openSheet: _openSheet,
        isForeground: () =>
            mounted && !_quiet && (ModalRoute.of(context)?.isCurrent ?? true),
        onClosed: () => unawaited(_keepKeys()),
      );
    }
    _wasEmpty = _empty;
    insight = ScriptInsight(editor)..addListener(_tellSheet);
    pages = PageCount(
      insight,
      format: PageFormatStore(),
      marks: PageMarksStore(),
    );
    if (insight.bare) _railOpen = _sideOpen = false;
    story = StoryDesk(
      editor: editor,
      title: title,
      controller: controller,
      openBlock: openBlock,
      openScene: openScene,
      show: _follow,
      capture: _capture,
      jump: _jump,
      undo: desk.undo,
      redo: desk.redo,
    );
    final start = widget.blockId == null && _onlyPlans
        // In place of the first page, which is for a play with nothing yet.
        ? switch (widget.area) {
            final area? when story.has(area) => area,
            _ => _empty ? _newest : null,
          }
        : null;
    _choosePages();
    if (start != null) story.choose(start);
    _home = _view = start == null ? EditorView.write : EditorView.of(start);
    _told = start;
    editor.access.addListener(_shared);
    story.figuresArea.addListener(_tellArea);
    story.plotArea.addListener(_tellArea);
    FocusManager.instance.addEarlyKeyEventHandler(_viewKey);
    list.scroll.addListener(_scrolled);
    desk.addListener(_read);
    desk.order.addListener(_arranged);
    _first.addListener(_firstWritten);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _read();
      if (widget.blockId case final id? when desk.block(id) != null) {
        openBlock(id);
      } else if (widget.blockId case final id? when desk.isSheet(id)) {
        _openSheet(id, widget.offset);
      } else if (widget.begin) {
        _begin();
      }
    });
  }

  /// Puts the caret into the first line, which may be there from last time.
  void _begin() {
    final scene = desk.scenes.firstOrNull?.id;
    if (scene == null) return;
    if (desk.isSheet(scene)) {
      return desk.write(WritingPlace(scene, LinePart.sheet));
    }
    final line = desk.linesOf(scene).firstOrNull;
    if (line == null) return desk.addLine(scene);
    final block = desk.block(line)!;
    desk.write(
      WritingPlace(
        line,
        block.kind == BlockKind.dialogue && block.roles.isEmpty
            ? LinePart.role
            : LinePart.text,
      ),
    );
  }

  void _structured() {
    // The keyboard would cover what one wants to see now.
    if (desk.touchKeyboard) {
      desk.rest();
      // Closing the preview is about to give the focus back.
      desk.field.unfocus();
    }
    _notice('Szene gegliedert', undoable: true);
  }

  /// The scenes that are being put in order, and how far that is.
  Map<String, StructureState> _runs = const {};

  /// What the head of a scene says about that takes its room above it: the
  /// text below stays where it is, or else that one is writing.
  void _makeRoom() {
    final before = _runs;
    _runs = {
      for (final scene in desk.scenes)
        if (structuring.runs!.run(scene.id) case final run?)
          scene.id: run.state,
    };
    final id = {
      ..._runs.keys,
      ...before.keys,
    }.where((id) => _runs[id] != before[id]).firstOrNull;
    if (id == null) return;
    final sheet = PageRow(RowKind.sheet, id), writing = desk.place?.row;
    final begins = _runs[id] == StructureState.running;
    final other = writing != null && writing != sheet && !begins;
    if (other && list.visible.any((v) => v.row == writing)) {
      list.pin(writing);
    } else {
      list.pin(sheet);
    }
  }

  void _tellSheet() {
    if (desk.place == null) return;
    widget.onSheet?.call(switch (desk.sheetId) {
      null => null,
      final id => (sceneId: id, offset: desk.text.extent),
    });
  }

  @override
  void dispose() {
    _tellSheet();
    FocusManager.instance.removeEarlyKeyEventHandler(_viewKey);
    editor.access.removeListener(_shared);
    desk.order.removeListener(_arranged);
    desk.removeListener(_read);
    list.dispose();
    pages
      ..dispose()
      ..format.dispose()
      ..marks.dispose();
    insight.dispose();
    story.dispose();
    structuring.runs?.removeListener(_makeRoom);
    structuring.dispose();
    desk.dispose();
    _aiFlow?.dispose();
    if (_ownsAi) _ai?.dispose();
    _sharing?.dispose();
    _scope.dispose();
    _reading.dispose();
    _first.dispose();
    super.dispose();
  }

  // ----------------------------------------------------------- Following

  /// More or less of the story is shared from now on: leaves what is not.
  void _shared() {
    if (!mounted) return;
    _mayShare();
    _choosePages();
    _trail.removeWhere((at) => at.area != null && !story.has(at.area!));
    if (!_tab.isOpen(_access)) _tab = SideTab.roles;
    if (!_view.isOpen(_access)) _show(EditorView.write);
    setState(() {});
  }

  void _mayShare() =>
      desk.onShare = _sharing != null && _access.isOwner ? _shareScene : null;

  void _shareScene(String id) => _share(controller!, _sharing!, sceneId: id);

  Future<void> _share(
    AppController controller,
    SceneSharing sharing, {
    String? sceneId,
  }) => showSharing(
    context,
    controller,
    sharing: sharing,
    title: title,
    sceneId: sceneId,
    onOpen: openScene,
  );

  /// Where several pages share a view, one of those there are.
  void _choosePages() {
    for (final shown in [story.figuresArea, story.plotArea]) {
      if (story.has(shown.value)) continue;
      final view = EditorView.of(shown.value);
      if (view.areasFor(_access).firstOrNull case final area?) {
        shown.value = area;
      }
    }
  }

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

  /// Where the rows stand is only known after the frame.
  void _scrolled() {
    _read();
    if (_reads) return;
    _reads = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _reads = false;
      if (mounted) _read();
    });
  }

  bool _reads = false;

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
      RowKind.scene || RowKind.vacant || RowKind.sheet => row.id,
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

  /// The page of the story in front; null is the manuscript.
  StoryArea? get _area => switch (_view) {
    EditorView.write => null,
    EditorView.plan => StoryArea.scenes,
    EditorView.characters => story.figuresArea.value,
    EditorView.strands => story.plotArea.value,
    EditorView.notebook => StoryArea.notebook,
    EditorView.concept => StoryArea.concept,
  };

  /// What [EditorWorkspace.onArea] heard last.
  StoryArea? _told;

  void _tellArea() {
    if (_area == _told) return;
    _told = _area;
    widget.onArea?.call(_told);
  }

  /// Planned, but nothing written yet.
  bool get _onlyPlans {
    final script = editor.source;
    return (script.cards.isNotEmpty || script.roles.isNotEmpty) &&
        script.blocks.every((b) => b.text.trim().isEmpty) &&
        !script.scenes.any((scene) => scene.isFree);
  }

  /// The page of the card that was added last.
  StoryArea? get _newest => editor.source.cards.reversed
      .map((card) => areaOf(card.kind))
      .nonNulls
      .where(story.has)
      .firstOrNull;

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
      if (view != EditorView.write) desk.quiet = _quiet = false;
    });
    _tellArea();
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

  /// Goes to a view of one's own accord: no way back is kept.
  void _choose(EditorView view) {
    _uncover();
    if (_trail.isNotEmpty) setState(_trail.clear);
    _show(view);
  }

  /// Follows a link to a page of the story.
  void _follow(StoryArea area) {
    final same = area == _area;
    // On the page one is on, a sheet above it shows the next one itself.
    _uncover(pages: !same);
    if (same) return;
    _keepWay();
    _show(EditorView.of(area));
  }

  /// Closes what lies above the editor and would cover where a link leads:
  /// dialogs and, with [pages], also whole pages.
  void _uncover({bool pages = true}) {
    // Not of this state: it would be built anew with every dialog.
    final context = _scope.context;
    final own = context == null ? null : ModalRoute.of(context);
    if (own == null || !own.isActive || own.isCurrent) return;
    own.navigator!.popUntil(
      (route) => route == own || !pages && route is PageRoute,
    );
  }

  /// What is chosen on a page, where it opens on one of its own when there is
  /// little room.
  ValueNotifier<String?>? _chosenOn(StoryArea? area) => switch (area) {
    StoryArea.figures => story.figure,
    StoryArea.relations => story.relation,
    StoryArea.notebook => story.page,
    _ => null,
  };

  /// Remembers where a link leads away from.
  void _keepWay() {
    final area = _area;
    setState(
      () => _trail
        ..removeWhere((at) => at.area == area)
        ..add((area: area, chosen: _chosenOn(area)?.value)),
    );
  }

  /// Back on a phone and in the browser: what covers the page goes, then the
  /// way of the links is gone back, then to where one began.
  bool get _canGoBack =>
      _quiet ||
      _finding && _view == EditorView.write ||
      _trail.isNotEmpty ||
      _view != _home;

  void _goBack() {
    if (_quiet) return _setQuiet(false);
    if (_finding && _view == EditorView.write) return _closeFind();
    if (_trail.isEmpty) return _show(_home);
    final (:area, :chosen) = _trail.last;
    setState(_trail.removeLast);
    if (area == null) return _show(EditorView.write);
    if (chosen != null) _chosenOn(area)!.value = chosen;
    _show(EditorView.of(area));
    story.choose(area);
  }

  /// After undo and redo: leads to what changed, unless it is in sight. A
  /// scene written freely is a single [line].
  bool _travelled(ScriptSource before, String? line, VoidCallback show) {
    if (line != null) {
      if (_view == EditorView.write) return false;
      !desk.touchKeyboard
          ? _inManuscript(show)
          : desk.scene(line) == null
          ? openBlock(line)
          : openScene(line);
      return true;
    }
    final change = StoryChange.between(before, editor.source);
    if (change == null) return false;
    final area = _area, scene = change.scene;
    if (area == null) {
      if (change.inScript) return false;
      final width = MediaQuery.sizeOf(context).width;
      if (change.beside &&
          _tab == SideTab.story &&
          (_sideUp || _sideIn(width)) &&
          scene != null &&
          desk.scene(scene) != null) {
        if (scene == _reading.value) return false;
        openScene(scene);
        return true;
      }
    } else if (area != change.area && change.isSeenOn(area)) {
      return false;
    }
    if (change.area == StoryArea.scenes) story.scene.value = scene;
    final ref = change.ref;
    if (ref == null || !story.open(ref)) story.show(change.area);
    return true;
  }

  /// Runs [act] once the manuscript is laid out.
  void _inManuscript(VoidCallback act) {
    if (_view == EditorView.write) return act();
    _keepWay();
    _left = null;
    _show(EditorView.write);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) act();
    });
  }

  void _goTo(PageRow row, WritingPlace place, {int? offset}) =>
      _inManuscript(() {
        if (desk.indexOf(row) == null) desk.shelfOpen = true;
        if (desk.indexOf(row) == null) return;
        list.jumpTo(row, alignment: row.kind == RowKind.scene ? .04 : .25);
        // The keyboard of a phone would cover what one wants to see.
        if (desk.touchKeyboard) {
          desk.rest();
        } else {
          desk.write(place, offset: offset, show: false);
        }
        // Deep in a long page its beginning does not help.
        if (row.kind == RowKind.sheet) desk.view?.show(row, offset: offset);
        // Until the page is laid out the list still knows the old place.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _read();
        });
      });

  @override
  void openBlock(String id) {
    final scene = desk.sceneOf(id);
    if (scene != null && desk.isSheet(scene)) {
      return _openSheet(scene, desk.offsetBeneath(id) ?? 0);
    }
    _uncover();
    _goTo(PageRow(RowKind.line, id), WritingPlace(id));
  }

  void _openSheet(String scene, int offset) {
    _uncover();
    final place = WritingPlace(scene, LinePart.sheet);
    _goTo(place.row, place, offset: offset);
  }

  @override
  void openScene(String id) {
    _uncover();
    if (desk.isSheet(id)) {
      return _goTo(
        PageRow(RowKind.scene, id),
        WritingPlace(id, LinePart.sheet),
        offset: 0,
      );
    }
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

  /// The column stands beside the manuscript, and only there.
  void _openSide(SideTab tab) {
    final wide = MediaQuery.sizeOf(context).width >= EditorWorkspace.wide;
    if (wide && _view != EditorView.write) {
      return _inManuscript(() => _openSide(tab));
    }
    setState(() {
      _tab = tab;
      desk.quiet = _quiet = false;
    });
    wide ? _setSide(true) : _sideSheet();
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

  /// Closes the sheet of [context], if the way it opened has not done so.
  void _closeSheet(BuildContext context) {
    if (context.mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
      Navigator.pop(context);
    }
  }

  void _railSheet() => _sheet(
    (context) => SceneRail(
      bench: this,
      reading: _reading,
      onOpened: () => _closeSheet(context),
    ),
  );

  void _sideSheet() {
    _sideUp = true;
    final sheet = _sheet(
      (context) => StatefulBuilder(
        builder: (context, rebuild) => SideColumn(
          bench: this,
          tab: _tab,
          onTab: (tab) {
            _tab = tab;
            rebuild(() {});
          },
          onOpened: () => _closeSheet(context),
        ),
      ),
    );
    unawaited(sheet.whenComplete(() => _sideUp = false));
  }

  // ------------------------------------------------------------- Actions

  void _escape() {
    if (_finding) return _closeFind();
    if (_quiet) _setQuiet(false);
  }

  void _setQuiet(bool quiet) {
    if (_view != EditorView.write) _show(EditorView.write);
    setState(() => desk.quiet = _quiet = quiet);
    if (quiet) {
      _notice('Mit Esc kommt alles zurück');
    } else {
      ScaffoldMessenger.of(context).removeCurrentSnackBar();
    }
  }

  void _find([String text = '']) {
    _uncover();
    _inManuscript(() => _findFrom(text));
  }

  void _findFrom(String text) {
    // A chosen word is what one looks for.
    final chosen = desk.place == null || desk.text.collapsed
        ? ''
        : desk.text.line.substring(desk.text.start, desk.text.end);
    final row = list.at(list.height * .1);
    final from = switch (desk.sheetId) {
      final scene? => (id: scene, offset: desk.text.start),
      null => switch (desk.lineId ?? desk.subject.firstOrNull ?? row?.id) {
        final id? => (id: id, offset: _offsetAt(row, list.height * .1)),
        null => null,
      },
    };
    setState(() => _finding = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _findBar.currentState?.begin(text.isEmpty ? chosen : text, from: from);
    });
  }

  /// How far into the free text of [row] the height [y] of the page is; 0 in
  /// any other row.
  int _offsetAt(PageRow? row, double y) {
    if (row?.kind != RowKind.sheet) return 0;
    final place = WritingPlace(row!.id, LinePart.sheet);
    final span = list.span(row), said = desk.textOf(place);
    final laid = said == null ? null : desk.view?.laid(place, said, null);
    if (span == null || laid == null) return 0;
    final at = laid.at(Offset(0, y - span.top - FreeSheet.above)).offset;
    laid.dispose();
    return at;
  }

  void _closeFind() {
    final hit = desk.find.hit;
    desk.find.close();
    setState(() => _finding = false);
    final place = hit == null
        ? null
        : hit.blockId.isEmpty
        ? WritingPlace(hit.sceneId, LinePart.sheet)
        : WritingPlace(hit.blockId);
    if (place != null &&
        !desk.touchKeyboard &&
        desk.textOf(place) != null &&
        (place.part == LinePart.sheet || desk.block(place.id) != null)) {
      desk.write(place, base: hit!.start, offset: hit.end, show: false);
      if (desk.place case final now?) {
        desk.view?.show(
          now.row,
          offset: desk.sheetId == null ? null : desk.text.extent,
        );
      }
    } else {
      _scope.requestFocus();
      desk.refocus();
    }
  }

  Future<void> _jump() async {
    await showJumpPalette(
      context,
      this,
      view: _view,
      onView: _choose,
      actions: [
        ...?_shareWays?.call(),
        for (final action in _actions())
          if (action.run != _jump) action,
      ],
      onFind: _find,
    );
    await _keepKeys();
  }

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

  /// Text with several scenes came into one that is written freely.
  Future<bool?> _pasteScenes(List<({String title, String text})> scenes) async {
    final spread = await showPasteScenes(context, scenes);
    if (mounted) desk.refocus();
    return spread;
  }

  /// From the menu, into a scene that is written freely.
  Future<void> _pasteOnSheet(String scene) async {
    String? text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } catch (_) {
      // Not allowed: the browser does it only by itself.
    }
    if (!mounted || !desk.isSheet(scene)) return;
    if (desk.sheetId != scene) {
      desk.write(WritingPlace(scene, LinePart.sheet));
    }
    if (text != null && text.isNotEmpty) return desk.insertText(text);
    _notice(
      desk.touchKeyboard
          ? 'Halte das Blatt gedrückt und wähle „Einfügen“.'
          : 'Füge den Text mit $commandKey+V ein.',
    );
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
    if (scene != null && desk.isSheet(scene)) return _pasteOnSheet(scene);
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
    if (desk.beginsFreely) return _startFreely();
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

  /// The first letter already stands on the page.
  void _startFreely() {
    final scene = editor.insertScene();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // The one that only led here is not meant.
      final typed = _first.text == '\n' ? '' : _first.text;
      _first.clear();
      desk.write(WritingPlace(scene, LinePart.sheet));
      if (typed.isNotEmpty) desk.insertText(typed);
    });
  }

  void _firstWritten() {
    if (!_empty) return;
    final written = _first.value;
    if (desk.beginsFreely
        // An accent still waits for its letter.
        ? written.text.isNotEmpty && written.composing.isCollapsed
        : desk.speaksIn(written.text)) {
      _start();
    }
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

  /// A thought that belongs nowhere yet, with the scene one is in.
  bool get _aiAllowed => _ai != null && _ai!.allowed;

  Future<void> _openAi() async {
    await _aiFlow?.open();
  }

  Future<void> _capture() async {
    if (!_access.hasStory) return;
    await captureThought(
      context,
      story,
      sceneId: _view == EditorView.write ? _reading.value : null,
    );
    await _keepKeys();
  }

  /// In a browser the field of a sheet takes the focus of the whole window
  /// along when it goes and no other field asks for it, a moment later than
  /// the sheet itself. Without it no key would arrive here any more.
  Future<void> _keepKeys() async {
    for (var frame = 0; frame < 4; frame++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
      if (!_scope.hasFocus) _scope.requestFocus();
    }
  }

  /// What others see of a private play is up to its owner.
  bool get _mayPublish =>
      _access.isOwner ||
      switch (controller?.productionById(editor.productionId)) {
        final play? => !play.scriptSecret && !play.scriptPrivate,
        null => true,
      };

  /// The ways to let others read, for whoever the play belongs to; null where
  /// there is only the one to publish it. Both say who reads what afterwards.
  List<DeskAction> Function()? get _shareWays =>
      switch ((controller, _sharing)) {
        (final controller?, final sharing?) when _access.isOwner => () => [
          DeskAction(
            Icons.group_add_outlined,
            'Szenen freigeben …',
            () => _share(controller, sharing),
            note: editor.isDraft
                ? 'Reviewer oder alle in der App lesen nur die Szenen, die '
                      'du auswählst.'
                : 'Reviewer oder alle in der App lesen den neuen Text der '
                      'Szenen, die du auswählst.',
          ),
          DeskAction(
            Icons.publish_rounded,
            controller.canPublishPartial
                ? 'Veröffentlichen …'
                : 'Ganzes Stück veröffentlichen …',
            editor.publishable && !_empty ? _publish : null,
            note: _empty
                ? 'Dafür braucht es zuerst eine Szene.'
                : !editor.publishable
                ? _published
                : !controller.canPublishPartial
                ? 'Alle in der App lesen danach das ganze Stück.'
                : editor.isDraft
                ? 'Das Ensemble liest ausgewählte Szenen oder das ganze '
                      'Stück als Drehbuch – inkl. Text lernen und Besetzung.'
                : editor.isPartiallyPublished &&
                      editor.publishedSceneCount > 0 &&
                      editor.publishedSceneCount < editor.playableSceneCount
                ? '${editor.publishedSceneCount} von '
                      '${editor.playableSceneCount} Szenen veröffentlicht. '
                      'Weitere Szenen oder Änderungen veröffentlichen.'
                : 'Änderungen oder weitere Szenen für das Ensemble '
                      'veröffentlichen.',
          ),
        ],
        _ => null,
      };

  /// How it stands when there is nothing to publish: what is written freely
  /// has to be put in order first.
  String get _published {
    final source = editor.source, free = freeScenes(source);
    return switch (free) {
      [] => 'Alle in der App lesen es schon so, wie es jetzt dasteht.',
      [final scene] =>
        'Veröffentlicht. Der freie Text von ${sceneLabel(scene)} ist noch '
            'nicht dabei.',
      _ =>
        'Veröffentlicht. Der freie Text der Szenen '
            '${sceneNumbers(free, source.scenes)} ist noch nicht dabei.',
    };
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

  /// The page of the line being written, else of what is being read.
  int? _pageHere() {
    if (_view != EditorView.write) return null;
    if (desk.place case final place?) {
      final inText =
          place.part == LinePart.text || place.part == LinePart.sheet;
      return pages.pageAt(place.row, inText ? desk.text.extent : 0);
    }
    final y = list.height * .25, row = list.at(y);
    return row == null ? null : pages.pageAt(row, _offsetAt(row, y));
  }

  Future<void> _showPages() async {
    await showPageSheet(
      context,
      pages: pages,
      insight: insight,
      here: _pageHere,
    );
    await _keepKeys();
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

  void _print() => showPrintSheet(
    context,
    editor: editor,
    title: title,
    subtitle: controller?.productionById(editor.productionId)?.subtitle ?? '',
    memberName: (id) => controller?.memberById(int.tryParse(id) ?? -1)?.name,
    ensemble: ensembleReader(editor, controller),
  );

  List<DeskAction> _actions() {
    final wide = MediaQuery.sizeOf(context).width >= EditorWorkspace.wide;
    final writing = _view == EditorView.write;
    final publishable = editor.publishable, bare = (insight..catchUp()).bare;
    return [
      if (!wide && _mayPublish && !bare && _shareWays == null)
        DeskAction(
          Icons.publish_rounded,
          'Veröffentlichen …',
          publishable && !_empty ? _publish : null,
        ),
      if (!bare)
        DeskAction(
          Icons.redo_rounded,
          'Wiederholen',
          editor.canRedo ? desk.redo : null,
          keys: '$commandKey+Umschalt+Z',
        ),
      if (writing && !bare)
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
      if (_access.hasStory)
        DeskAction(
          Icons.lightbulb_outline_rounded,
          'Gedanke festhalten …',
          _capture,
          keys: '$commandKey+J',
        ),
      if (_aiAllowed)
        DeskAction(Icons.auto_awesome_outlined, 'KI-Hilfe …', _openAi),
      DeskAction(
        Icons.grid_on_rounded,
        'Übersicht',
        _empty ? null : () => showOverview(context, this),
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
        'Drucken & Exportieren …',
        // The plans can be printed before anything is written.
        _empty && editor.source.cards.isEmpty ? null : _print,
      ),
      if (!desk.touchKeyboard)
        DeskAction(
          Icons.keyboard_outlined,
          'Tasten',
          () => showKeysHelp(
            context,
            area: _area,
            access: _access,
            freely: desk.freely,
          ),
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
        // Elsewhere one looks for something in the plans.
        _view == EditorView.write ? _find() : _jump();
      case LogicalKeyboardKey.keyK when !shift:
        _jump();
      case LogicalKeyboardKey.keyJ when !shift:
        _capture();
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

  /// The keys of the views, before any field or grid gets them: with Alt held
  /// a number still is a letter to write.
  KeyEventResult _viewKey(KeyEvent event) {
    if (event is! KeyDownEvent || !_scope.hasFocus) {
      return KeyEventResult.ignored;
    }
    final view = _viewFor(event.logicalKey);
    if (view == null) return KeyEventResult.ignored;
    _choose(view);
    return KeyEventResult.handled;
  }

  /// The view whose number is pressed with [viewKey].
  EditorView? _viewFor(LogicalKeyboardKey key) {
    final at = const [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit5,
      LogicalKeyboardKey.digit6,
    ].indexOf(key);
    if (at < 0) return null;
    final keys = HardwareKeyboard.instance;
    final held =
        !keys.isShiftPressed &&
        !keys.isMetaPressed &&
        keys.isControlPressed == appleKeys &&
        keys.isAltPressed != appleKeys;
    if (!held) return null;
    final view = EditorView.values[at];
    return view.isOpen(_access) ? view : null;
  }

  /// Another text field undoes by itself. That of the first page has nothing
  /// to undo while it is empty.
  bool get _inField => switch (focusedField) {
    null => false,
    final field =>
      !writesInScript(field) && !(_empty && field.controller.text.isEmpty),
  };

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
    final editing = FocusScope(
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
                onView: _choose,
                wide: wide,
                railOpen: _railIn(size.width),
                sideOpen: _sideIn(size.width),
                onRail: _toggleRail,
                onSide: _toggleSide,
                onFind: _find,
                onCapture: _access.hasStory ? _capture : null,
                onAi: _aiAllowed ? _openAi : null,
                aiRunning: _aiAllowed ? _ai!.running : null,
                onPublish: _empty ? null : _publish,
                mayPublish: _mayPublish,
                shareWays: _shareWays,
                onPages: _showPages,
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
                  Expanded(child: _middle()),
                  if (writing && _sideIn(size.width))
                    SizedBox(
                      width: EditorWorkspace.sideFor(size.width),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: BorderDirectional(start: hairline),
                        ),
                        child: SideColumn(
                          key: _sharedKey,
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
    // An iPhone goes back with a swipe out of the editor, or not at all.
    final swipes = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    final page = PopScope<Object?>(
      canPop: swipes || !_canGoBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goBack();
      },
      child: editing,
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

  Widget _middle() => KeptPages(
    pages: EditorView.openFor(_access),
    shown: _view,
    builder: (_, view) => view == EditorView.write
        // Undoes by itself, with the caret where the change was.
        ? _manuscript()
        : StoryUndo(key: _sharedKey, story: story, child: _page(view)),
  );

  /// The pages begin anew when the story comes or goes.
  Key get _sharedKey => ValueKey(_access.hasStory);

  Widget _page(EditorView view) => switch (view) {
    EditorView.write => _manuscript(),
    EditorView.plan => ScenePlanView(
      editor: editor,
      // Without what the story says about them it is a plan of the scenes.
      story: _access.hasStory ? story : null,
      onOpenBlock: openBlock,
      onOpenScene: openScene,
      sharing: _sharing,
      onShare: desk.onShare,
      pages: pages,
    ),
    EditorView.characters => FiguresPage(story: story),
    EditorView.strands => PlotPage(story: story),
    EditorView.notebook => NotebookView(story: story),
    EditorView.concept => ConceptView(story: story),
  };

  Widget _manuscript() => _empty
      ? StartPage(
          title: title,
          story: story,
          first: _first,
          onStart: _start,
          onCapture: _capture,
          onPaste: _pasteSomewhere,
          autofocus: !desk.touchKeyboard,
          freely: desk.beginsFreely,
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
                      pages: pages,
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

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/deferred_part.dart';
import '../../../app/shell/app_navigation.dart';
import '../../../app/shell/app_section.dart';
import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/layout/breakpoints.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/one_line_segmented_button.dart';
import '../../casting/ui/production_overview_screen.dart';
import '../data/comments_repository.dart';
import '../data/reader_preferences.dart';
import '../data/script_pdf_exporter.dart' deferred as pdf;
import '../data/script_writing.dart';
import '../domain/cue_category.dart';
import '../domain/cue_list.dart';
import '../domain/reader_entries.dart';
import '../domain/reader_mode.dart';
import '../domain/script_filter.dart';
import '../domain/script_roles.dart';
import '../state/live_focus_controller.dart';
import 'annotations/cue_comments_screen.dart';
import 'annotations/live_line_screen.dart';
import 'annotations/private_note_editor.dart';
import 'cue_list_screen.dart';
import 'line_learning_screen.dart';
import 'open_editor.dart';
import 'widgets/cue_card.dart';
import 'widgets/reader_list.dart';
import 'widgets/reader_sheet_frame.dart';
import 'widgets/reader_style.dart';
import 'widgets/scene_heading.dart';
import 'widgets/watch_builder.dart';
import 'writing_actions.dart';

part 'reader/reader_annotations.dart';
part 'reader/reader_app_bar.dart';
part 'reader/reader_desktop.dart';
part 'reader/reader_editing.dart';
part 'reader/reader_live.dart';
part 'reader/reader_memo.dart';
part 'reader/reader_navigation.dart';
part 'reader/reader_settings.dart';
part 'reader/reader_sheets.dart';
part 'reader/reader_text.dart';
part 'reader/reader_toolbars.dart';

/// The PDF tools are only needed here and load on first use.
final _pdf = DeferredPart(pdf.loadLibrary);

class ScriptReaderScreen extends StatefulWidget {
  const ScriptReaderScreen({
    super.key,
    required this.controller,
    required this.productionId,
    this.initialSceneId,
    this.initialCueId,
  });
  final AppController controller;
  final String productionId;
  final String? initialSceneId, initialCueId;

  @override
  State<ScriptReaderScreen> createState() => _ScriptReaderScreenState();
}

/// Width of the text and of what lines up with it.
const double _textWidth = 800;

/// The view filters that automatic jumps may widen, kept for undo.
typedef _ViewFilters = ({
  ReaderMode mode,
  Set<String> categories,
  bool showDirections,
  bool showTechnical,
});

/// The scene shown in the title bar (and highlighted on desktops).
typedef _VisibleScene = ({String? id, String label});

/// What decides how the rows look and how high they are. When it changes, the
/// list is built anew at the place in view (see [_ReaderNavigation._listStart]).
typedef _ListLayout = ({
  List<ReaderEntry> entries,
  ReaderCast cast,
  bool actorNames,
  double fontScale,
  TextScaler textScaler,
  double width,
  bool stage,
  bool desktop,
});

/// What can change on a cue without the rest of the text: only the cards
/// concerned rebuild.
typedef _CueMarks = ({
  bool active,
  bool hidden,
  bool bookmarked,
  bool hasNote,
  int comments,
});

/// A bookmark, a note or an uncovered line changed.
class _MarksNotifier extends ChangeNotifier {
  void changed() => notifyListeners();
}

/// The reader's stage theme per app theme, derived once.
final _stageThemes = Expando<ThemeData>('stage reader theme');

class _ScriptReaderScreenState extends State<ScriptReaderScreen>
    with WidgetsBindingObserver {
  final _listControl = ReaderListController();
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  Timer? _saveTimer;

  /// The last cue in view, written at most every [_cueSaveInterval].
  String? _pendingCueId;

  /// The member who opened the reader; their place is never saved into
  /// another account that signed in meanwhile.
  String? _readerId;

  /// The production's script stamp last seen (see [_stampChanged]).
  String? _stamp;
  static const _cueSaveInterval = Duration(seconds: 5);
  Timer? _searchTimer;
  late final LiveFocusController _live;
  late final CommentsRepository _comments;
  ScriptDocument? _document;
  List<ReaderEntry> _entries = [];
  Map<String, int> _cueIndices = {};
  List<ScriptCue> _searchResults = [];
  Set<String> _bookmarks = {};
  String _role = '';
  Set<String> _roles = {};
  late ReaderCast _cast;
  final Set<String> _revealed = {};
  final _marks = _MarksNotifier();

  /// Everything a cue card watches (see [_CueMarks]).
  late final Listenable _cardChanges;

  /// The current text list with everything it was built from.
  ({_ListLayout layout, String query, Widget list})? _list;
  Set<String> _categories = {'direction'};
  Map<String, int> _categoryContext = {};
  JsonMap _notes = {};
  bool _assignedRoles = true;
  bool _own(ScriptCue cue) => _cast.ownsLine(cue);
  bool get _hasRoles => _roles.isNotEmpty;
  String? _sceneParticipation(String sceneId) =>
      switch (_cast.lineCount(sceneId)) {
        null => null,
        0 => SceneHeading.silentLabel,
        1 => '1 eigener Einsatz',
        final count => '$count eigene Einsätze',
      };

  ReaderMode _mode = ReaderMode.read;
  String? _activeCueId;
  String? _firstVisibleCueId;
  String? _loadError;

  /// Changes while scrolling; only the widgets showing it rebuild.
  final _scene = ValueNotifier<_VisibleScene>((id: null, label: ''));
  String? get _visibleSceneId => _scene.value.id;
  String? _pinnedSceneId, _pinnedAtCueId;
  bool _autoScrolling = false;

  /// Where the text list begins when it is built (see [_prepareStart]), and
  /// whether it still has to report the cues there.
  ({int index, double alignment})? _start;
  bool _starting = false;
  double _fontScale = 1;
  int _contextLines = 2;
  int _searchResultIndex = 0;
  bool _showActorNames = false;
  bool _showDirections = true;
  bool _showTechnical = true;
  bool _loading = true;
  bool _searching = false;
  bool _printing = false;

  /// A change of the script made here is on its way.
  bool _writing = false;
  bool _hintDismissed = false;

  bool get _stage => _mode == ReaderMode.stage;
  String get _title =>
      widget.controller.productionById(widget.productionId)?.title ??
      'Drehbuch';

  /// False once another account took over; the reader closes shortly after.
  bool get _sameMember => widget.controller.user?.id == _readerId;

  /// Lets the part files rebuild; `setState` is protected.
  void _update(VoidCallback change) => setState(change);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final saved = ReaderPreferences.read(
      widget.controller.preferences,
      widget.productionId,
    );
    _role = saved.role;
    _roles = saved.roles;
    _assignedRoles = saved.assignedRoles;
    _notes = saved.notes;
    _categories = saved.categories;
    _categoryContext = saved.categoryContext;
    _mode = saved.mode;
    _fontScale = saved.fontScale;
    _contextLines = saved.contextLines;
    _showActorNames = saved.showActorNames;
    _showDirections = saved.showDirections;
    _showTechnical = saved.showTechnical;
    _bookmarks = saved.bookmarks;
    _activeCueId = widget.initialCueId ?? saved.lastCueId;
    _live = LiveFocusController(
      controller: widget.controller,
      productionId: widget.productionId,
      revision: () => _document?.revision,
      knowsCue: (cueId) =>
          _document?.hasFixedIds == true &&
          _document!.cues.any((cue) => cue.id == cueId),
      onUnknownCue: _fetchFollowed,
      onFollow: _followFocus,
      onPublishFailed: _notice,
    );
    _comments = CommentsRepository(
      controller: widget.controller,
      productionId: widget.productionId,
    );
    _cardChanges = Listenable.merge([_marks, _live, _comments]);
    _listControl.moved.addListener(_onPositionsChanged);
    _readerId = widget.controller.user?.id;
    _stamp = widget.controller.scriptStamp(widget.productionId);
    widget.controller.addListener(_stampChanged);
    _document = widget.controller.scripts[widget.productionId];
    _loading = _document == null;
    _resolveCast();
    _rebuildEntries();
    if (_document != null) _prepareStart();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (_document == null) {
        _load();
      } else {
        // The stored script shows at once; whether the server has a newer
        // one is checked once the page is in place.
        _finishStart();
        await routeTransitionDone(context);
        if (mounted) _checkForUpdate();
      }
      _comments.ensureLoaded();
    });
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _saveCue();
    widget.controller.removeListener(_stampChanged);
    _scene.dispose();
    _searchTimer?.cancel();
    _live.dispose();
    _comments.dispose();
    _marks.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _listControl.moved.removeListener(_onPositionsChanged);
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// A sync while the reader is open can bring a new revision or version
  /// (a cached snapshot at app start is the usual case): check once more,
  /// or comments and live focus would refer to an outdated version.
  void _stampChanged() {
    if (!mounted || !_sameMember || _document == null) return;
    final stamp = widget.controller.scriptStamp(widget.productionId);
    if (stamp == null || stamp == _stamp) return;
    _stamp = stamp;
    _checkForUpdate();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _live.setForeground(state == AppLifecycleState.resumed);
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _saveCue();
    }
  }

  /// The focus is on a line this device does not have yet: a new version.
  Future<void> _fetchFollowed() async {
    if (widget.controller.productionById(widget.productionId)?.isAppScript !=
        true) {
      return;
    }
    await widget.controller.loadScript(widget.productionId);
    if (mounted) {
      _replaceDocument(widget.controller.scripts[widget.productionId]);
    }
  }

  Future<void> _followFocus(String? cueId) async {
    if (cueId != null) {
      await _jumpToCue(cueId);
    } else {
      _activeCueId = null;
    }
  }

  /// Stores a reader setting. Settings only the reader shows pass
  /// [notify] false, so changing them does not rebuild the app below.
  Future<void> _preference(
    String key,
    Object? value, {
    bool notify = true,
  }) async {
    try {
      await widget.controller.setPreference(
        ReaderPreferences.key(widget.productionId, key),
        value,
        notify: notify,
      );
    } catch (_) {
      if (mounted) _notice('Die Einstellung konnte nicht gespeichert werden.');
    }
  }

  /// Loads the script when there is none yet, or its newest version.
  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      await widget.controller.loadScript(widget.productionId);
      if (!mounted) return;
      final loaded = widget.controller.scripts[widget.productionId];
      final first = _document == null;
      if (!first) _replaceDocument(loaded);
      setState(() {
        _loading = false;
        if (loaded == null) {
          _loadError =
              widget.controller.error ??
              'Das Drehbuch konnte nicht geladen werden.';
        } else if (first) {
          _document = loaded;
          _resolveCast();
          _rebuildEntries();
          _prepareStart();
        }
      });
      if (first && loaded != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _finishStart());
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = 'Verbindung fehlgeschlagen. Bitte erneut versuchen.';
        });
      }
    }
  }

  /// Fetches the script again only if it changed on the server, without a
  /// progress bar.
  Future<void> _checkForUpdate() async {
    try {
      await widget.controller.loadScript(widget.productionId, ifChanged: true);
    } catch (_) {
      return;
    }
    if (!mounted) return;
    _replaceDocument(widget.controller.scripts[widget.productionId]);
  }

  /// A new version replaces the text in place, keeping the cue at the top in
  /// view.
  void _replaceDocument(ScriptDocument? loaded) {
    if (loaded == null || identical(loaded, _document)) return;
    setState(() {
      _document = loaded;
      _resolveCast();
      _rebuildEntries();
    });
  }

  void _rebuildEntries() {
    final doc = _document;
    if (doc == null) return;
    final cues = visibleScriptCues(
      doc,
      roles: _roles,
      cast: _cast,
      mode: _mode == ReaderMode.cues ? 'technical' : _mode.code,
      technicalFullText: _mode == ReaderMode.technical,
      categories: _categories,
      categoryContext: _categoryContext,
      contextLines: _contextLines,
      showDirections: _showDirections,
      showTechnical: _showTechnical || _mode.technicalFocus,
    );
    final entries = readerEntries(
      doc,
      cues,
      keepHeadings: _mode == ReaderMode.cues
          ? const []
          : doc.scenes.where((scene) => _cast.isSilent(scene.id)),
    );
    _entries = entries;
    _cueIndices = {
      for (var i = 0; i < entries.length; i++)
        if (entries[i].cue != null) entries[i].cue!.id: i,
    };
  }

  /// Stores the last cue in view (see [_onPositionsChanged]), silently.
  void _saveCue() {
    _saveTimer?.cancel();
    _saveTimer = null;
    final cueId = _pendingCueId;
    _pendingCueId = null;
    if (cueId != null) _saveLastCue(cueId);
  }

  void _saveLastCue(String cueId) {
    if (!_sameMember) return;
    if (widget.controller.preferences[ReaderPreferences.key(
          widget.productionId,
          'lastCueId',
        )] ==
        cueId) {
      return;
    }
    _preference('lastCueId', cueId, notify: false);
  }

  Future<void> _persistView() async {
    await _preference('mode', _mode.code, notify: false);
    await _preference('categories', _categories.toList(), notify: false);
    await _preference('showDirections', _showDirections, notify: false);
    await _preference('showTechnical', _showTechnical, notify: false);
  }

  void _notice(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  void _toggleBookmark(String cueId) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_bookmarks.add(cueId)) _bookmarks.remove(cueId);
    });
    _marks.changed();
    _preference('bookmarks', _bookmarks.toList(), notify: false);
  }

  void _resolveCast() {
    final doc = _document;
    if (doc == null) return;
    if (_assignedRoles) {
      _roles = assignedRoleIds(doc.roles, widget.controller.user?.personId);
      _role = _roles.firstOrNull ?? '';
    }
    _cast = ReaderCast(doc, _roles);
  }

  void _changeMode(ReaderMode mode) {
    setState(() {
      _mode = mode;
      _revealed.clear();
      if (mode.technicalFocus) {
        _showTechnical = true;
        _categories.addAll(cueCategories.keys);
      }
      _rebuildEntries();
    });
    _preference('mode', mode.code, notify: false);
    _preference('categories', _categories.toList(), notify: false);
    if (mode.needsRoles && !_hasRoles) _showRoles();
  }

  bool _desktopReader(BuildContext context, double width) =>
      width >= Breakpoints.readerDesktop &&
      MediaQuery.textScalerOf(context).scale(16) <= 22 &&
      _fontScale <= 1.5;

  ScriptCue? get _currentCue =>
      _document?.cues
          .where((c) => c.id == (_activeCueId ?? _firstVisibleCueId))
          .firstOrNull ??
      _document?.cues.where((c) => c.kind == 'dialogue').firstOrNull;

  ThemeData _readerTheme(ThemeData parent) {
    if (!_stage) return parent;
    const stageSurface = Color(0xFF151719);
    final dark = StageTheme.build(Brightness.dark);
    return _stageThemes[dark] ??= dark.copyWith(
      colorScheme: dark.colorScheme.copyWith(surface: stageSurface),
      scaffoldBackgroundColor: stageSurface,
      appBarTheme: dark.appBarTheme.copyWith(backgroundColor: stageSurface),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final desktopHeader =
        width >= Breakpoints.extendedRail && _desktopReader(context, width);
    final readerTheme = _readerTheme(Theme.of(context));
    return Theme(
      data: readerTheme,
      child: Builder(
        builder: (context) => DesktopRouteFrame(
          controller: widget.controller,
          selectedIndex: AppSection.scripts.index,
          enabled: !_stage,
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(
                LogicalKeyboardKey.keyF,
                control: true,
              ): () =>
                  _setSearching(true),
              const SingleActivator(LogicalKeyboardKey.keyF, meta: true): () =>
                  _setSearching(true),
              const SingleActivator(LogicalKeyboardKey.escape): () {
                if (_searching) _setSearching(false);
              },
            },
            child: Focus(
              autofocus: true,
              child: LayoutBuilder(
                builder: (context, constraints) => _buildPage(
                  context,
                  readerTheme,
                  desktop: _desktopReader(context, constraints.maxWidth),
                  desktopHeader: desktopHeader,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Two bars around the text: title, search and menu above; scenes, role,
  /// mode and settings below, or right under the title on [desktop]s.
  Widget _buildPage(
    BuildContext context,
    ThemeData readerTheme, {
    required bool desktop,
    required bool desktopHeader,
  }) => Scaffold(
    backgroundColor: readerTheme.scaffoldBackgroundColor,
    appBar: _buildAppBar(context, readerTheme, desktopHeader),
    body: Column(
      children: [
        if (_searching) _buildSearch(context),
        if (_document != null && desktop) _buildDesktopToolbar(context),
        _buildLiveBanner(),
        if (_document != null &&
            !_hintDismissed &&
            widget.controller.preferences[ReaderPreferences
                    .hintCueActionsKey] !=
                true &&
            !desktop)
          _buildCueHint(),
        if (_document?.stale == true)
          _notices(
            const NoticeBar(
              'Gespeicherte Fassung · Aktualisierung zurzeit nicht möglich',
              icon: Icons.cloud_off_outlined,
              tone: NoticeTone.neutral,
            ),
          ),
        if ((_loading || _writing) && _document != null)
          const LinearProgressIndicator(minHeight: 2),
        Expanded(child: _buildAdaptiveContent(context)),
      ],
    ),
    bottomNavigationBar: _document == null || desktop
        ? null
        : _buildBottomBar(context),
  );
}

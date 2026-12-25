part of '../script_reader_screen.dart';

/// Which cue is in view, and jumping to cues and scenes.
extension _ReaderNavigation on _ScriptReaderScreenState {
  /// Lets the text list begin at the requested scene or cue, else at the last
  /// place read, so that it is built once and right there. A place the current
  /// view hides is left to [_finishStart].
  void _prepareStart() {
    _start = null;
    final wanted = widget.initialCueId == null ? widget.initialSceneId : null;
    final index = wanted == null
        ? _cueIndices[_activeCueId]
        : _sceneIndex(wanted);
    if (index == null) return;
    final entry = _entries[index];
    final sceneId = entry.cue?.sceneId ?? entry.scene!.id;
    _start = (index: index, alignment: wanted == null ? .08 : .02);
    _starting = true;
    _pinnedSceneId = sceneId;
    _scene.value = (id: sceneId, label: sceneTitle(_document!, sceneId));
  }

  /// Once the page is in place: remembers a requested cue as the last place
  /// read, or jumps to a place that needs a wider view.
  void _finishStart() {
    final cueId = _activeCueId;
    final wanted = widget.initialCueId == null ? widget.initialSceneId : null;
    if (_start != null) {
      if (wanted == null && cueId != null) _saveLastCue(cueId);
    } else if (wanted != null) {
      _jumpToScene(wanted, animate: false);
    } else if (cueId != null) {
      _jumpToCue(cueId, animate: false);
    }
  }

  /// Where a newly built list begins: at the row that was on top of the last
  /// one, so that another mode, text size, width or version of the script
  /// does not lose the place; the first list begins at [_start].
  ({int index, double alignment}) get _listStart {
    final before = _list?.layout.entries;
    int? row;
    var edge = 0.0;
    if (before != null) {
      for (final position in _listControl.positions) {
        if (position.index >= before.length ||
            position.itemTrailingEdge <= 0 ||
            position.itemLeadingEdge >= 1) {
          continue;
        }
        if (row == null || position.index < row) {
          row = position.index;
          edge = position.itemLeadingEdge;
        }
      }
    }
    if (row == null) return _start ?? (index: 0, alignment: 0);
    return (index: _rowOf(before![row]), alignment: edge < 0 ? 0 : edge);
  }

  /// The row that shows [entry], or the next one in the script when the
  /// current view hides it.
  int _rowOf(ReaderEntry entry) {
    final cue = entry.cue, scene = entry.scene;
    final row = cue != null ? _cueIndices[cue.id] : _sceneIndex(scene!.id);
    if (row != null) return row;
    final next = _entries.indexWhere(
      (other) => cue != null
          ? (other.cue?.ordinal ?? -1) >= cue.ordinal
          : (other.scene?.ordinal ?? -1) >= scene!.ordinal,
    );
    return next < 0 ? _entries.length - 1 : next;
  }

  void _onPositionsChanged() {
    // Runs on every scroll frame: find the first visible cue and whether the
    // pinned scene is still visible in a single allocation-free pass.
    var minCueIndex = -1;
    ScriptCue? firstCue;
    var pinnedVisible = false;
    final pinned = _pinnedSceneId;
    final count = _entries.length;
    for (final position in _listControl.positions) {
      if (position.itemTrailingEdge <= 0 || position.itemLeadingEdge >= 1) {
        continue;
      }
      final idx = position.index;
      if (idx < 0 || idx >= count) continue;
      final entry = _entries[idx];
      if (pinned != null &&
          !pinnedVisible &&
          (entry.cue?.sceneId ?? entry.scene?.id) == pinned) {
        pinnedVisible = true;
      }
      final entryCue = entry.cue;
      if (entryCue != null && (minCueIndex < 0 || idx < minCueIndex)) {
        minCueIndex = idx;
        firstCue = entryCue;
      }
    }
    final cue = firstCue;
    if (cue == null || _firstVisibleCueId == cue.id) return;
    _firstVisibleCueId = cue.id;
    // The first report after building the list at the start place.
    final starting = _starting;
    if (starting) {
      _starting = false;
      _pinnedAtCueId = cue.id;
    }
    // After a jump the target scene stays highlighted, even when the list
    // cannot scroll it to the top, until the member scrolls on.
    if (_pinnedSceneId != null && !_autoScrolling && cue.id != _pinnedAtCueId) {
      _pinnedSceneId = null;
    }
    final sceneId = _pinnedSceneId != null && pinnedVisible
        ? _pinnedSceneId!
        : cue.sceneId;
    final label = sceneTitle(_document!, sceneId);
    if (mounted) _scene.value = (id: sceneId, label: label);
    // The cue the list was opened at stays the last place read, not the one
    // above it.
    if (starting) return;
    _pendingCueId = cue.id;
    _saveTimer ??= Timer(_ScriptReaderScreenState._cueSaveInterval, _saveCue);
  }

  _ViewFilters _viewFilters() => (
    mode: _mode,
    categories: Set.of(_categories),
    showDirections: _showDirections,
    showTechnical: _showTechnical,
  );

  /// Tells the member that a jump widened the view, with an undo.
  void _announceReveal(_ViewFilters before) {
    if (!mounted) return;
    final message = before.mode != _mode
        ? 'Ansicht auf „${_mode.label}“ umgestellt, damit die Textstelle sichtbar ist'
        : 'Weitere Hinweise eingeblendet, damit die Textstelle sichtbar ist';
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    showDone(
      context,
      message,
      actionLabel: 'Rückgängig',
      onAction: () => _restoreView(before),
      forPage: true,
    );
  }

  Future<void> _restoreView(_ViewFilters view) async {
    if (!mounted) return;
    _update(() {
      _mode = view.mode;
      _categories = Set.of(view.categories);
      _showDirections = view.showDirections;
      _showTechnical = view.showTechnical;
      _revealed.clear();
      _rebuildEntries();
    });
    await _persistView();
  }

  Future<void> _jumpToCue(String cueId, {bool animate = true}) async {
    if (!mounted) return;
    if (!_cueIndices.containsKey(cueId)) {
      final cue = _document?.cues.where((cue) => cue.id == cueId).firstOrNull;
      if (cue == null || !isReadableCue(cue)) {
        _notice('Diese Textstelle ist in dieser Fassung nicht vorhanden.');
        return;
      }
      final before = _viewFilters();
      _update(() {
        _mode = ReaderMode.read;
        if (cue.kind == 'direction') _showDirections = true;
        if (cue.isTechnical) _showTechnical = true;
        if (cue.kind != 'dialogue') _categories.add(cueCategory(cue));
        _rebuildEntries();
      });
      await _persistView();
      _announceReveal(before);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
    final index = _cueIndices[cueId];
    if (index == null) {
      _notice('Diese Textstelle ist in dieser Fassung nicht vorhanden.');
      return;
    }
    final sceneId = _document!.cues
        .firstWhere((cue) => cue.id == cueId)
        .sceneId;
    _activeCueId = cueId;
    _scene.value = (id: sceneId, label: _scene.value.label);
    await _scrollTo(index, alignment: 0.08, animate: animate);
    _pendingCueId = null;
    _saveLastCue(cueId);
  }

  /// The cues for the crew; the one tapped there shows in the text.
  Future<void> _showCueList() async {
    final id = widget.productionId, controller = widget.controller;
    final cueId = await openPage<String>(
      context,
      CueListScreen(
        title: _title,
        document: () => controller.scripts[id],
        changes: controller,
        nearCueId: _firstVisibleCueId ?? _activeCueId,
        kind: ReaderPreferences.read(controller.preferences, id).cueKind,
        onKind: (kind) => _preference('cueKind', kind, notify: false),
        editing: _cueEditing,
      ),
    );
    if (cueId == null || !mounted) return;
    // The list may have been of a newer version already.
    _replaceDocument(controller.scripts[id]);
    await _jumpToCue(cueId);
  }

  /// The row of the heading of [sceneId], null when the view hides it.
  int? _sceneIndex(String sceneId) {
    final index = _entries.indexWhere((entry) => entry.scene?.id == sceneId);
    return index < 0 ? null : index;
  }

  /// Scrolls to a scene. The reading mode changes only when the scene has
  /// nothing to show in the current one.
  Future<void> _jumpToScene(String sceneId, {bool animate = true}) async {
    var index = _sceneIndex(sceneId);
    if (index == null && _mode != ReaderMode.read) {
      final before = _viewFilters();
      _update(() {
        _mode = ReaderMode.read;
        _revealed.clear();
        _rebuildEntries();
      });
      await _preference('mode', _mode.code, notify: false);
      _announceReveal(before);
      await WidgetsBinding.instance.endOfFrame;
      index = _sceneIndex(sceneId);
    }
    if (!mounted || index == null) return;
    _scene.value = (id: sceneId, label: sceneTitle(_document!, sceneId));
    await _scrollTo(index, alignment: 0.02, animate: animate);
  }

  /// Scrolls to [index] and keeps the scene of that entry highlighted.
  Future<void> _scrollTo(
    int index, {
    required double alignment,
    bool animate = true,
  }) async {
    if (!mounted || !_listControl.isAttached) return;
    final entry = _entries[index];
    _pinnedSceneId = entry.cue?.sceneId ?? entry.scene?.id;
    _autoScrolling = true;
    try {
      if (animate && !MediaQuery.disableAnimationsOf(context)) {
        await _listControl.scrollTo(
          index,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          alignment: alignment,
        );
      } else {
        _listControl.jumpTo(index, alignment: alignment);
      }
      await WidgetsBinding.instance.endOfFrame;
    } finally {
      _autoScrolling = false;
      _pinnedAtCueId = _firstVisibleCueId;
    }
  }
}

part of '../script_reader_screen.dart';

/// Which cue is in view, and jumping to cues and scenes.
extension _ReaderNavigation on _ScriptReaderScreenState {
  /// Scrolls to the requested scene or cue, else to the last place read.
  void _jumpToStart() {
    if (widget.initialCueId == null && widget.initialSceneId != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _jumpToScene(widget.initialSceneId!, animate: false),
      );
    } else if (_activeCueId != null) {
      final destination = _activeCueId!;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _jumpToCue(destination, animate: false),
      );
    }
  }

  void _onPositionsChanged() {
    // Runs on every scroll frame: find the first visible cue and whether the
    // pinned scene is still visible in a single allocation-free pass.
    var minCueIndex = -1;
    ScriptCue? firstCue;
    var pinnedVisible = false;
    final pinned = _pinnedSceneId;
    final count = _entries.length;
    for (final position in _positions.itemPositions.value) {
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
    _update(() => _activeCueId = cueId);
    _scene.value = (id: sceneId, label: _scene.value.label);
    await _scrollTo(index, alignment: 0.08, animate: animate);
    _pendingCueId = null;
    _saveLastCue(cueId);
  }

  /// Scrolls to a scene. The reading mode changes only when the scene has
  /// nothing to show in the current one.
  Future<void> _jumpToScene(String sceneId, {bool animate = true}) async {
    int sceneIndex() =>
        _entries.indexWhere((entry) => entry.scene?.id == sceneId);
    var index = sceneIndex();
    if (index < 0 && _mode != ReaderMode.read) {
      final before = _viewFilters();
      _update(() {
        _mode = ReaderMode.read;
        _revealed.clear();
        _rebuildEntries();
      });
      await _preference('mode', _mode.code, notify: false);
      _announceReveal(before);
      await WidgetsBinding.instance.endOfFrame;
      index = sceneIndex();
    }
    if (!mounted || index < 0) return;
    _scene.value = (id: sceneId, label: sceneTitle(_document!, sceneId));
    await _scrollTo(index, alignment: 0.02, animate: animate);
  }

  /// Scrolls to [index] and keeps the scene of that entry highlighted.
  Future<void> _scrollTo(
    int index, {
    required double alignment,
    bool animate = true,
  }) async {
    if (!mounted || !_itemScroll.isAttached) return;
    final entry = _entries[index];
    _pinnedSceneId = entry.cue?.sceneId ?? entry.scene?.id;
    _autoScrolling = true;
    try {
      if (animate && !MediaQuery.disableAnimationsOf(context)) {
        await _itemScroll.scrollTo(
          index: index,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          alignment: alignment,
        );
      } else {
        _itemScroll.jumpTo(index: index, alignment: alignment);
      }
      await WidgetsBinding.instance.endOfFrame;
    } finally {
      _autoScrolling = false;
      _pinnedAtCueId = _firstVisibleCueId;
    }
  }
}

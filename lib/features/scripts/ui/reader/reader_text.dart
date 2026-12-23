part of '../script_reader_screen.dart';

/// The text itself, or why there is none.
extension _ReaderText on _ScriptReaderScreenState {
  Widget _buildContent(BuildContext context) {
    if (_loading && _document == null) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 20),
            Text('Das Drehbuch wird vorbereitet …'),
          ],
        ),
      );
    }
    if (_document == null && _mayBegin) {
      final begun = _mayEdit;
      return Center(
        child: SingleChildScrollView(
          child: EmptyState(
            icon: Icons.edit_document,
            title: begun
                ? 'Dieses Drehbuch ist noch ein Entwurf.'
                : 'Dieses Stück hat noch kein Drehbuch.',
            message: begun
                ? 'Lesen lässt es sich, sobald es zum ersten Mal '
                      'veröffentlicht ist.'
                : 'Bis du es veröffentlichst, sehen es nur alle, die '
                      'Drehbücher bearbeiten.',
            action: FilledButton.icon(
              onPressed: () => _openEditor(null),
              icon: const Icon(Icons.edit_outlined),
              label: Text(begun ? 'Im Editor öffnen' : 'Drehbuch schreiben'),
            ),
          ),
        ),
      );
    }
    if (_document == null) {
      return Center(
        child: SingleChildScrollView(
          child: EmptyState(
            icon: Icons.cloud_off_rounded,
            title: 'Noch kein Drehbuch auf dem Gerät.',
            message:
                _loadError ??
                'Öffne dieses Stück einmal mit Internetverbindung, um es offline zu lesen.',
            action: FilledButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh),
              label: const Text('Erneut versuchen'),
            ),
          ),
        ),
      );
    }
    if (_entries.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          child: EmptyState(
            icon: Icons.filter_alt_off_outlined,
            title: 'Hier ist es gerade still.',
            message:
                'Für diese Auswahl sind keine Textstellen vorhanden. Passe deine Rolle oder die Leseeinstellungen an.',
            action: OutlinedButton(
              onPressed: _showSettings,
              child: const Text('Einstellungen öffnen'),
            ),
          ),
        ),
      );
    }
    final width = MediaQuery.sizeOf(context).width;
    return _buildList((
      entries: _entries,
      cast: _cast,
      actorNames: _showActorNames,
      fontScale: _fontScale * (_stage ? 1.2 : 1),
      textScaler: MediaQuery.textScalerOf(context),
      width: width,
      stage: _stage,
      desktop: _desktopReader(context, width),
    ));
  }

  /// The same list as long as nothing it shows changed: a bar, a banner or a
  /// setting that rebuilds the reader leaves the text alone. What changes on
  /// single cues comes through [_cardChanges].
  Widget _buildList(_ListLayout layout) {
    final query = _searchController.text.trim();
    final last = _list, sameLayout = last?.layout == layout;
    if (last != null && sameLayout && last.query == query) return last.list;
    final start = _listStart;
    // Rows are kept, so that a jump does not rebuild the ones in view.
    final rows = <int, Widget>{};
    final list = ReaderList(
      key: sameLayout ? last!.list.key : UniqueKey(),
      initialIndex: start.index,
      initialAlignment: start.alignment,
      controller: _listControl,
      itemCount: _entries.length,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 36),
      itemBuilder: (context, index) =>
          rows[index] ??= _buildEntry(layout.entries[index], layout, query),
    );
    _list = (layout: layout, query: query, list: list);
    return list;
  }

  Widget _buildEntry(ReaderEntry entry, _ListLayout layout, String query) {
    if (entry.scene case final scene?) {
      return SceneHeading(
        key: ValueKey('scene-${scene.id}'),
        scene: scene,
        silent: _cast.isSilent(scene.id),
      );
    }
    final cue = entry.cue!;
    final own = _own(cue);
    final marked =
        own ||
        _cast.silentCueIds.contains(cue.id) ||
        _cast.directionCueIds.contains(cue.id);
    final speaker = layout.actorNames ? _cast.speakerLabel(cue) : null;
    return WatchBuilder(
      key: ValueKey(cue.id),
      listenable: _cardChanges,
      select: () => _marksOf(cue, own: own),
      builder: (context, marks) => CueCard(
        cue: cue,
        speakerLabel: speaker,
        own: marked,
        changed: _document!.isChanged(cue),
        hidden: marks.hidden,
        hasNote: marks.hasNote,
        commentCount: marks.comments,
        active: marks.active,
        bookmarked: marks.bookmarked,
        fontScale: layout.fontScale,
        dark: layout.stage,
        query: query,
        showActionsButton: layout.desktop,
        onTap: () => _tapCue(cue),
        onBookmark: () => _toggleBookmark(cue.id),
        onActions: () => _showCueActions(cue),
        onNote: () => _editNote(cue),
        onComments: () => _showComments(cue),
      ),
    );
  }

  _CueMarks _marksOf(ScriptCue cue, {required bool own}) => (
    active: cue.id == _live.activeCueId,
    hidden: own && _mode == ReaderMode.practice && !_revealed.contains(cue.id),
    bookmarked: _bookmarks.contains(cue.id),
    hasNote: _notes.containsKey(cue.id),
    comments: _comments.countFor(cue.id),
  );

  /// Remembers [cue] as the current place, uncovers it when learning and
  /// shares it when directing.
  void _tapCue(ScriptCue cue) {
    _activeCueId = cue.id;
    if (_mode == ReaderMode.practice && _own(cue)) {
      if (!_revealed.add(cue.id)) _revealed.remove(cue.id);
      _marks.changed();
    }
    _pendingCueId = null;
    _saveLastCue(cue.id);
    if (_live.directing) _live.publish(cue.id);
  }
}

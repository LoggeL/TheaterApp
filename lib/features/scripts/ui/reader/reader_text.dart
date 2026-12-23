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
    final desktop = _desktopReader(context, MediaQuery.sizeOf(context).width);
    final start = _listStart;
    return ScrollablePositionedList.builder(
      initialScrollIndex: start.index,
      initialAlignment: start.alignment,
      itemScrollController: _itemScroll,
      itemPositionsListener: _positions,
      itemCount: _entries.length,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 36),
      minCacheExtent: 600,
      itemBuilder: (context, index) {
        final entry = _entries[index];
        if (entry.scene != null) {
          return SceneHeading(
            key: ValueKey('scene-${entry.scene!.id}'),
            scene: entry.scene!,
            silent: _cast.isSilent(entry.scene!.id),
          );
        }
        final cue = entry.cue!;
        final own = _own(cue);
        return CueCard(
          key: ValueKey(cue.id),
          cue: cue,
          speakerLabel: _showActorNames ? _cast.speakerLabel(cue) : null,
          own:
              own ||
              _cast.silentCueIds.contains(cue.id) ||
              _cast.directionCueIds.contains(cue.id),
          hidden:
              _mode == ReaderMode.practice &&
              own &&
              !_revealed.contains(cue.id),
          hasNote: _notes.containsKey(cue.id),
          commentCount: _comments.countFor(cue.id),
          active: cue.id == _live.activeCueId,
          bookmarked: _bookmarks.contains(cue.id),
          fontScale: _fontScale * (_stage ? 1.2 : 1),
          dark: _stage,
          query: _searchController.text.trim(),
          showActionsButton: desktop,
          onTap: () {
            _update(() {
              _activeCueId = cue.id;
              if (_mode == ReaderMode.practice && _own(cue)) {
                if (!_revealed.add(cue.id)) _revealed.remove(cue.id);
              }
            });
            _pendingCueId = null;
            _saveLastCue(cue.id);
            if (_live.directing) _live.publish(cue.id);
          },
          onBookmark: () => _toggleBookmark(cue.id),
          onActions: () => _showCueActions(cue),
          onNote: () => _editNote(cue),
          onComments: () => _showComments(cue),
        );
      },
    );
  }
}

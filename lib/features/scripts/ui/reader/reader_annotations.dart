part of '../script_reader_screen.dart';

/// Private notes, comments and the actions of a single cue.
extension _ReaderAnnotations on _ScriptReaderScreenState {
  Future<void> _saveNotes() => _preference('notes', _notes);

  /// Opens the note editor for [cue]. Deleting offers an undo.
  Future<void> _editNote(ScriptCue cue) async {
    final previous = _notes[cue.id];
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) =>
          PrivateNoteEditor(initialText: textValue(jsonMap(previous)['text'])),
    );
    if (result == null || !mounted) return;
    _update(() {
      if (result.isEmpty) {
        _notes.remove(cue.id);
      } else {
        _notes[cue.id] = {
          'text': result,
          'revision': _document!.revision,
          'sceneId': cue.sceneId,
          'role': cue.role,
        };
      }
    });
    _marks.changed();
    await _saveNotes();
    if (!mounted || result.isNotEmpty || previous == null) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final controller = widget.controller, id = widget.productionId;
    showDone(
      context,
      'Notiz gelöscht',
      actionLabel: 'Rückgängig',
      onAction: () {
        if (mounted) return _restoreNote(cue.id, previous);
        // The reader was closed meanwhile.
        final key = ReaderPreferences.key(id, 'notes');
        final notes = jsonMap(controller.preferences[key]);
        controller
            .setPreference(key, {...notes, cue.id: previous})
            .catchError((_) {});
      },
    );
  }

  void _restoreNote(String cueId, Object? note) {
    _update(() => _notes[cueId] = note);
    _marks.changed();
    _saveNotes();
  }

  void _showComments(ScriptCue cue) => openPage(
    context,
    CueCommentsScreen(
      controller: widget.controller,
      document: _document!,
      cue: cue,
      repository: _comments,
    ),
  );

  void _showCueActions(ScriptCue cue) {
    final comments = _comments.countFor(cue.id);
    final bookmarked = _bookmarks.contains(cue.id);
    final hidden = _marksOf(cue, own: _own(cue)).hidden;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) {
        VoidCallback then(VoidCallback action) => () {
          Navigator.pop(sheet);
          action();
        };
        return ReaderSheetFrame(
          title: cue.role.isEmpty ? 'Textstelle' : cue.role,
          subtitle: hidden ? '' : cue.text,
          subtitleMaxLines: 2,
          header: _document!.isChanged(cue)
              ? Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: StatePill(
                    'In Ausgabe ${_document!.edition} geändert',
                    color: StageTheme.neutralTone.of(
                      Theme.of(sheet).brightness,
                    ),
                    icon: Icons.edit_outlined,
                  ),
                )
              : null,
          child: SingleChildScrollView(
            padding: ReaderSheetFrame.padding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                RowSheet(
                  children: [
                    SheetRow(
                      icon: Icons.edit_note,
                      title: _notes.containsKey(cue.id)
                          ? 'Private Notiz bearbeiten'
                          : 'Private Notiz',
                      onTap: then(() => _editNote(cue)),
                    ),
                    SheetRow(
                      icon: Icons.chat_bubble_outline,
                      title: 'Kommentare',
                      subtitle: comments == 0
                          ? null
                          : Fmt.count(comments, 'Kommentar', 'Kommentare'),
                      onTap: then(() => _showComments(cue)),
                    ),
                    SheetRow(
                      icon: bookmarked
                          ? Icons.bookmark_remove_outlined
                          : Icons.bookmark_add_outlined,
                      title: bookmarked
                          ? 'Lesezeichen entfernen'
                          : 'Lesezeichen setzen',
                      trailing: const SizedBox.shrink(),
                      onTap: then(() => _toggleBookmark(cue.id)),
                    ),
                    SheetRow(
                      icon: Icons.copy_rounded,
                      title: 'Text kopieren',
                      trailing: const SizedBox.shrink(),
                      onTap: then(() {
                        Clipboard.setData(
                          ClipboardData(
                            text:
                                '${cue.role.isEmpty ? '' : '${cue.role}: '}${cue.text}'
                                    .trim(),
                          ),
                        );
                        _notice('Text kopiert.');
                      }),
                    ),
                  ],
                ),
                ..._editRows(cue, covered: hidden, then: then),
              ],
            ),
          ),
        );
      },
    );
  }
}

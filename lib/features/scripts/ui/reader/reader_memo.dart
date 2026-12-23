part of '../script_reader_screen.dart';

/// The bookmarks and private notes of the play in one sheet.
extension _ReaderMemo on _ScriptReaderScreenState {
  /// Opens on [notes] or bookmarks; when not given, on what there is.
  void _showMemo({bool? notes}) {
    var showNotes = notes ?? (_bookmarks.isEmpty && _notes.isNotEmpty);
    // The last deleted note, kept for the undo inside the open sheet.
    MapEntry<String, Object?>? deleted;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, update) => ReaderSheetFrame(
          title: 'Merkzettel',
          tall: true,
          header: OneLineSegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: false, label: Text('Lesezeichen')),
              ButtonSegment(value: true, label: Text('Private Notizen')),
            ],
            selected: {showNotes},
            onSelectionChanged: (selected) =>
                update(() => showNotes = selected.single),
          ),
          child: CustomScrollView(
            key: ValueKey(showNotes),
            slivers: showNotes
                ? _noteSlivers(
                    sheet,
                    deleted: deleted,
                    onDelete: (id) {
                      update(() => deleted = MapEntry(id, _notes[id]));
                      _update(() => _notes.remove(id));
                      _marks.changed();
                      _saveNotes();
                    },
                    onUndo: () {
                      final entry = deleted!;
                      update(() => deleted = null);
                      _restoreNote(entry.key, entry.value);
                    },
                  )
                : _bookmarkSlivers(
                    sheet,
                    onRemove: (id) {
                      _toggleBookmark(id);
                      update(() {});
                    },
                  ),
          ),
        ),
      ),
    );
  }

  /// What refers to a line stays valid as long as the line exists.
  bool get _fixedIds => _document?.hasFixedIds == true;

  /// [ids] by scene, each scene on its own sheet of rows, then the ones that
  /// have no place in this version.
  List<Widget> _memoGroups(
    Iterable<String> ids,
    Widget Function(String id, ScriptCue? cue) row,
  ) {
    final grouped = groupByScene(_document, ids);
    Widget section(String title, List<Widget> rows) => SliverPadding(
      padding: const EdgeInsets.fromLTRB(
        StageSpace.l,
        0,
        StageSpace.l,
        StageSpace.l,
      ),
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(child: SectionHead(title, top: 0)),
          SliverRowSheet.builder(
            itemCount: rows.length,
            itemBuilder: (_, i) => rows[i],
          ),
        ],
      ),
    );
    return [
      for (final group in grouped.groups)
        section(group.title, [for (final cue in group.cues) row(cue.id, cue)]),
      if (grouped.orphans.isNotEmpty)
        section(_fixedIds ? 'Gestrichene Zeilen' : 'Andere Fassung', [
          for (final id in grouped.orphans) row(id, null),
        ]),
    ];
  }

  Widget _memoLine(Widget child) => SliverPadding(
    padding: const EdgeInsets.fromLTRB(
      StageSpace.l,
      0,
      StageSpace.l,
      StageSpace.l,
    ),
    sliver: SliverToBoxAdapter(child: child),
  );

  List<Widget> _bookmarkSlivers(
    BuildContext sheet, {
    required ValueChanged<String> onRemove,
  }) => [
    if (_bookmarks.isEmpty)
      _memoLine(
        const EmptyRow(
          'Noch keine Lesezeichen. Halte eine Textstelle gedrückt, um eines zu setzen.',
          icon: Icons.bookmark_border_rounded,
        ),
      ),
    ..._memoGroups(
      _bookmarks,
      (id, cue) => SheetRow(
        icon: Icons.bookmark_outline,
        title: cue == null
            ? 'Nicht mehr zugeordnet'
            : cue.role.isEmpty
            ? 'Textstelle'
            : cue.role,
        subtitleWidget: _memoText(
          cue?.text ??
              (_fixedIds
                  ? 'Die Zeile steht nicht mehr im Drehbuch.'
                  : 'Die Textstelle fehlt in dieser Fassung.'),
        ),
        trailing: IconButton(
          tooltip: 'Lesezeichen entfernen',
          icon: const Icon(Icons.close),
          onPressed: () => onRemove(id),
        ),
        onTap: cue == null
            ? null
            : () {
                Navigator.pop(sheet);
                _jumpToCue(id);
              },
      ),
    ),
  ];

  Widget _memoText(String text) => Builder(
    builder: (context) => Text(
      text,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: StageText.note.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );

  List<Widget> _noteSlivers(
    BuildContext sheet, {
    required MapEntry<String, Object?>? deleted,
    required ValueChanged<String> onDelete,
    required VoidCallback onUndo,
  }) {
    final doc = _document;
    final current = _currentCue;
    void edit(ScriptCue cue) {
      Navigator.pop(sheet);
      _editNote(cue);
    }

    return [
      if (deleted != null)
        _memoLine(
          NoticeBar(
            'Notiz gelöscht',
            tone: NoticeTone.neutral,
            actionLabel: 'Rückgängig',
            onAction: onUndo,
          ),
        ),
      if (current != null)
        _memoLine(
          RowSheet(
            children: [
              SheetRow(
                icon: Icons.add,
                title: 'Notiz an aktueller Textstelle',
                subtitle: 'Nur auf diesem Gerät gespeichert',
                onTap: () => edit(current),
              ),
            ],
          ),
        ),
      if (_notes.isEmpty)
        _memoLine(const EmptyRow('Noch keine Notizen.', icon: Icons.edit_note)),
      ..._memoGroups(_notes.keys, (id, cue) {
        final note = jsonMap(_notes[id]);
        final older =
            doc != null && !doc.hasFixedIds && note['revision'] != doc.revision;
        return SheetRow(
          icon: cue == null ? Icons.link_off : Icons.edit_note,
          title: textValue(note['text']),
          titleMaxLines: 3,
          subtitle: switch ([
            if (cue == null)
              _fixedIds
                  ? 'Die Zeile wurde gestrichen'
                  : 'Nicht zugeordnet: andere Fassung',
            if (cue != null && cue.role.isNotEmpty) cue.role,
            if (cue != null && older) 'Aus älterer Fassung',
          ]) {
            [] => null,
            final parts => parts.join(' · '),
          },
          onTap: cue == null
              ? null
              : () {
                  Navigator.pop(sheet);
                  _jumpToCue(cue.id);
                },
          stackTrailing: true,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (cue != null)
                IconButton(
                  tooltip: 'Notiz bearbeiten',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => edit(cue),
                ),
              IconButton(
                tooltip: cue == null
                    ? 'Verwaiste Notiz löschen'
                    : 'Notiz löschen',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => onDelete(id),
              ),
            ],
          ),
        );
      }),
    ];
  }
}

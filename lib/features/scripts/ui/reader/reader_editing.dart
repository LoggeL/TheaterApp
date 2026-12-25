part of '../script_reader_screen.dart';

/// Changing the script from the reader, for those with the right to write it,
/// and its cues for the crew.
extension _ReaderEditing on _ScriptReaderScreenState {
  bool get _mayEdit => widget.controller.canEditScript(widget.productionId);
  bool get _mayEditCues => widget.controller.canEditCues(widget.productionId);

  /// There is nothing to read, but the member can write it.
  bool get _mayBegin =>
      widget.controller.canStartScript(widget.productionId) ||
      _mayEdit &&
          widget.controller.productionById(widget.productionId)!.isUnpublished;

  /// Whether [cue] is a line of the script itself: microphone cues are worked
  /// out when it is published.
  static bool _isWritten(ScriptCue cue) => isReadableCue(cue) && !cue.isAutoMic;

  bool get _isWrittenHere => switch (_currentCue) {
    final cue? => _isWritten(cue),
    null => false,
  };

  /// The part of the cue sheet for those who write the script or its cues;
  /// empty for everybody else.
  List<Widget> _editRows(
    ScriptCue cue, {
    required bool covered,
    required VoidCallback Function(VoidCallback) then,
  }) {
    final c = widget.controller;
    if (!_mayEdit && !_mayEditCues) {
      final legacy =
          c.canEditScripts &&
          c.productionById(widget.productionId)?.isLegacyScript == true;
      return [
        if (legacy)
          Padding(
            padding: const EdgeInsets.only(top: StageSpace.l),
            child: NoticeBar(
              'Zum Bearbeiten muss das Stück erst in die App übernommen werden.',
              detail: c.user?.isAdmin == true
                  ? 'Im Adminbereich unter „Produktionen & Besetzung“.'
                  : 'Das macht die Theaterleitung.',
              icon: Icons.edit_off_outlined,
              tone: NoticeTone.neutral,
            ),
          ),
      ];
    }
    final online = !c.isOffline;
    final text = _mayEdit, written = _isWritten(cue);
    VoidCallback? live(VoidCallback action) =>
        online && !_writing ? then(action) : null;
    return [
      const SectionHead('Drehbuch'),
      RowSheet(
        children: [
          if (written) ...[
            if (text || cue.isWrittenCue)
              SheetRow(
                icon: Icons.edit_outlined,
                title: text ? 'Zeile bearbeiten' : 'Cue ändern',
                subtitle: online ? null : 'Nur mit Verbindung',
                onTap: live(() => _editLine(cue)),
              ),
            SheetRow(
              icon: Icons.add_rounded,
              title: 'Cue eintragen',
              subtitle: online ? null : 'Nur mit Verbindung',
              onTap: live(() => _addCue(cue, covered: covered)),
            ),
            if (text ? cue.kind != 'dialogue' : cue.isWrittenCue)
              SheetRow(
                icon: Icons.delete_outline,
                title: cue.kind == 'direction'
                    ? 'Regieanweisung löschen'
                    : 'Cue löschen',
                subtitle: online ? null : 'Nur mit Verbindung',
                trailing: const SizedBox.shrink(),
                onTap: live(() => _deleteCue(cue)),
              ),
          ] else
            const SheetRow(
              icon: Icons.auto_awesome_outlined,
              title: 'Automatischer Cue',
              subtitle:
                  'Entsteht beim Veröffentlichen aus den Mikrofonen der Rollen.',
            ),
          if (text)
            SheetRow(
              icon: Icons.edit_document,
              title: 'Im Editor öffnen',
              onTap: then(() => _openEditor(written ? cue.id : null)),
            ),
        ],
      ),
    ];
  }

  /// Opens the editor; what was published there shows on the way back.
  Future<void> _openEditor(String? cueId) async {
    final c = widget.controller;
    if (_document == null) {
      await writeScript(context, c, widget.productionId);
      // Once it is published there is something to read.
      if (mounted) await c.refresh(silent: true);
      if (mounted && !_mayBegin) await _load();
      return;
    }
    await openScriptEditor(context, c, widget.productionId, blockId: cueId);
    if (!mounted) return;
    await c.loadScript(widget.productionId);
    if (mounted) _replaceDocument(c.scripts[widget.productionId]);
  }

  Future<void> _editLine(ScriptCue cue) => _writeLine(cue, adding: false);
  Future<void> _addCue(ScriptCue beside, {required bool covered}) =>
      _writeLine(beside, adding: true, covered: covered);

  /// What the cue list offers for its rows, if anything.
  CueEditing? get _cueEditing => _mayEditCues
      ? (
          ready: () => !widget.controller.isOffline && !_writing,
          change: (cue) => _writeLine(cue, adding: false, inList: true),
          add: (beside) => _writeLine(beside, adding: true, inList: true),
          delete: _deleteCue,
        )
      : null;

  /// Returns the id of the line once it is saved. The [inList] shows every
  /// cue, whatever the view here hides.
  Future<String?> _writeLine(
    ScriptCue cue, {
    required bool adding,
    bool covered = false,
    bool inList = false,
  }) async {
    final saved = await openPage<String>(
      context,
      LiveLineScreen(
        controller: widget.controller,
        document: _document!,
        cue: cue,
        adding: adding,
        covered: covered,
      ),
    );
    if (saved == null || !mounted) return null;
    await _reloadWritten();
    if (!mounted) return saved;
    final done = adding
        ? 'Cue eingetragen'
        : inList || !_mayEdit
        ? 'Cue geändert'
        : 'Zeile geändert';
    inList ? _notice('$done.') : _sayWritten(saved, done);
    return saved;
  }

  /// Shows what was just written: the snapshot learns of it with the next
  /// sync only.
  Future<void> _reloadWritten() async {
    final before = _document?.revision;
    _update(() => _writing = true);
    // A second time when a fetch from before the change was still running.
    for (var i = 0; i < 2 && _document?.revision == before; i++) {
      await widget.controller.loadScript(widget.productionId);
      if (!mounted) return;
      _replaceDocument(widget.controller.scripts[widget.productionId]);
    }
    _update(() => _writing = false);
  }

  /// Confirms the change to the line [cueId]. When the view hides it, says so
  /// and offers to show it.
  void _sayWritten(String cueId, String done) {
    final cue = _document?.cues.where((c) => c.id == cueId).firstOrNull;
    if (cue == null || _cueIndices.containsKey(cueId)) return _notice('$done.');
    final category = cueCategory(cue);
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    showDone(
      context,
      cue.kind == 'dialogue' || _categories.contains(category)
          ? '$done. Die Ansicht „${_mode.label}“ zeigt die Stelle nicht.'
          : '$done. „${cueCategoryInfo(category).label}“ ist in deiner Ansicht '
                'ausgeblendet.',
      actionLabel: 'Einblenden',
      onAction: () => _showWritten(cueId, category),
      forPage: true,
    );
  }

  /// Switches the category on; another view only when that is not enough.
  Future<void> _showWritten(String cueId, String category) async {
    if (!mounted) return;
    if (cueCategories.containsKey(category) &&
        !_categories.contains(category)) {
      _update(() => _showCategory(category, true));
      await _persistView();
    }
    if (mounted) await _jumpToCue(cueId);
  }

  Future<void> _deleteCue(ScriptCue cue) async {
    if (_writing) return;
    final live = LiveScript(widget.controller, widget.productionId);
    final above = _document!.cues
        .takeWhile((c) => c.id != cue.id)
        .where((c) => c.sceneId == cue.sceneId && _isWritten(c))
        .lastOrNull
        ?.id;
    _update(() => _writing = true);
    try {
      final outcome = await live.delete(cue.id);
      if (!mounted) return;
      await _reloadWritten();
      if (!mounted) return;
      if (outcome != LiveOutcome.saved &&
          _document!.cues.any((c) => c.id == cue.id)) {
        return _notice(
          live.cuesOnly
              ? 'Der Cue ließ sich nicht löschen. Versuch es gleich noch '
                    'einmal.'
              : 'In der Arbeitsfassung ist die Stelle schon gestrichen. Sie '
                    'fällt mit der nächsten Ausgabe weg.',
        );
      }
      final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
      showDone(
        context,
        cue.kind == 'direction' ? 'Regieanweisung gelöscht' : 'Cue gelöscht',
        actionLabel: outcome == LiveOutcome.saved ? 'Rückgängig' : null,
        onAction: () => _restoreCue(live, cue, above, messenger),
      );
    } catch (error) {
      if (mounted) _notice(userMessage(error));
    } finally {
      if (mounted) _update(() => _writing = false);
    }
  }

  /// Puts a deleted cue back where it was, under its old id; also when the
  /// reader was closed meanwhile.
  Future<void> _restoreCue(
    LiveScript live,
    ScriptCue cue,
    String? above,
    ScaffoldMessengerState messenger,
  ) async {
    if (_writing) return;
    if (mounted) _update(() => _writing = true);
    try {
      final outcome = await live.restore(cue, above);
      if (outcome != LiveOutcome.saved) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text(
                'Die Stelle bleibt gelöscht. Ihre Szene oder Rolle gibt es '
                'nicht mehr.',
              ),
            ),
          );
      } else if (mounted) {
        await _reloadWritten();
      } else {
        await live.controller.loadScript(live.productionId);
      }
    } catch (error) {
      messenger.hideCurrentSnackBar();
      showActionMessage(
        messenger,
        userMessage(error),
        actionLabel: 'Erneut versuchen',
        onAction: () => _restoreCue(live, cue, above, messenger),
      );
    } finally {
      if (mounted) _update(() => _writing = false);
    }
  }
}

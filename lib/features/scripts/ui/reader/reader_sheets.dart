part of '../script_reader_screen.dart';

/// How the roles sheet picks the highlighted roles.
enum _RolePreset { assigned, all, custom }

/// Scenes, role and mode, printing and refreshing the version.
extension _ReaderSheets on _ScriptReaderScreenState {
  void _showScenes() {
    final doc = _document;
    if (doc == null) return;
    final readable = {
      for (final cue in doc.cues)
        if (isReadableCue(cue)) cue.sceneId,
    };
    final scroll = ScrollController();
    final here = GlobalKey();
    final current = doc.scenes.indexWhere((s) => s.id == _visibleSceneId);
    // The list opens at the scene in view. Its row may not be built yet: the
    // average height of the others leads close enough to it.
    void reveal(int tries) => WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!scroll.hasClients) return;
      final row = here.currentContext;
      if (row != null) {
        Scrollable.ensureVisible(row, alignment: .3);
      } else if (tries > 0) {
        final list = scroll.position;
        final whole = list.maxScrollExtent + list.viewportDimension;
        list.jumpTo(
          math.min(
            whole * math.max(0, current - 1) / doc.scenes.length,
            list.maxScrollExtent,
          ),
        );
        reveal(tries - 1);
      }
    });
    if (current > 0) reveal(3);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => ReaderSheetFrame(
        title: 'Szenen',
        subtitle: Fmt.count(doc.scenes.length, 'Szene', 'Szenen'),
        child: CustomScrollView(
          controller: scroll,
          shrinkWrap: true,
          slivers: [
            SliverRowSheet.builder(
              padding: ReaderSheetFrame.padding,
              itemCount: doc.scenes.length,
              itemBuilder: (context, index) {
                final scene = doc.scenes[index];
                final own = _sceneParticipation(scene.id);
                return SheetRow(
                  key: index == current ? here : null,
                  leading: _SceneNumber(
                    scene.number ?? '${index + 1}',
                    own: own != null,
                  ),
                  title: scene.title,
                  subtitle: own,
                  subtitleColor: readerAccentText(context),
                  selected: scene.id == _visibleSceneId,
                  onTap: own == null && !readable.contains(scene.id)
                      ? null
                      : () {
                          Navigator.pop(sheet);
                          _jumpToScene(scene.id);
                        },
                );
              },
            ),
          ],
        ),
      ),
    ).whenComplete(scroll.dispose);
  }

  static IconData _modeIcon(ReaderMode mode) => switch (mode) {
    ReaderMode.read => Icons.menu_book_outlined,
    ReaderMode.practice => Icons.visibility_off_outlined,
    ReaderMode.actor => Icons.person_outline,
    ReaderMode.technical => Icons.tune_rounded,
    ReaderMode.cues => Icons.light_mode_outlined,
    ReaderMode.stage => Icons.theater_comedy_outlined,
  };

  /// Whose lines stand out, and how the text is shown.
  void _showView() {
    final doc = _document;
    if (doc == null) return;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => ReaderSheetFrame(
        title: 'Rolle und Ansicht',
        child: ListView(
          shrinkWrap: true,
          padding: ReaderSheetFrame.padding,
          children: [
            RowSheet(
              children: [
                SheetRow(
                  icon: Icons.person_search_outlined,
                  title: _hasRoles
                      ? roleNames(_roles, doc.roles).join(', ')
                      : 'Rolle wählen',
                  subtitle: _hasRoles
                      ? 'Im Text hervorgehoben · Rollen ändern'
                      : 'Deine Einsätze werden im Text hervorgehoben',
                  onTap: () {
                    Navigator.pop(sheet);
                    _showRoles();
                  },
                ),
              ],
            ),
            const SectionHead('Ansicht'),
            RowSheet(
              children: [
                for (final mode in ReaderMode.values)
                  SheetRow(
                    key: ValueKey('reader-view-${mode.code}'),
                    icon: _modeIcon(mode),
                    title: mode.label,
                    subtitle: mode.description,
                    checked: mode == _mode,
                    selected: mode == _mode,
                    trailing: mode == _mode
                        ? const Icon(Icons.check_rounded, size: 22)
                        : const SizedBox.shrink(),
                    onTap: () {
                      Navigator.pop(sheet);
                      _changeMode(mode);
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showRoles() async {
    final doc = _document;
    if (doc == null) return;
    final assignedIds = assignedRoleIds(
      doc.roles,
      widget.controller.user?.personId,
    );
    final chosen = Set<String>.from(_roles);
    var assigned = _assignedRoles;
    var preset = _assignedRoles && assignedIds.isNotEmpty
        ? _RolePreset.assigned
        : chosen.isEmpty
        ? _RolePreset.all
        : _RolePreset.custom;
    bool matches(String id, ScriptRole role) =>
        id.toUpperCase() == role.id.toUpperCase() ||
        id.toUpperCase() == role.name.toUpperCase();
    final result = await showModalBottomSheet<Set<String>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, update) {
          void choosePreset(_RolePreset? value) => update(() {
            if (value == null) return;
            preset = value;
            switch (value) {
              case _RolePreset.assigned:
                assigned = true;
                chosen
                  ..clear()
                  ..addAll(assignedIds);
              case _RolePreset.all:
                assigned = false;
                chosen.clear();
              case _RolePreset.custom:
                assigned = false;
            }
          });
          return ReaderSheetFrame(
            title: 'Rollen auswählen',
            subtitle: 'Deine Rollen werden im Text hervorgehoben.',
            footer: FilledButton(
              onPressed: () => Navigator.pop(sheet, chosen),
              child: const Text('Übernehmen'),
            ),
            child: ListView(
              shrinkWrap: true,
              padding: ReaderSheetFrame.padding.copyWith(bottom: 0),
              children: [
                RadioGroup<_RolePreset>(
                  groupValue: preset,
                  onChanged: choosePreset,
                  child: RowSheet(
                    leading: false,
                    children: [
                      RadioListTile(
                        value: _RolePreset.assigned,
                        enabled: assignedIds.isNotEmpty,
                        title: const Text('Mir zugewiesen'),
                        subtitle: Text(
                          assignedIds.isEmpty
                              ? 'Dir ist in diesem Stück noch keine Rolle zugewiesen. Wähle sie unten selbst aus.'
                              : roleNames(assignedIds, doc.roles).join(', '),
                        ),
                      ),
                      const RadioListTile(
                        value: _RolePreset.all,
                        title: Text('Alle ohne Hervorhebung'),
                      ),
                      const RadioListTile(
                        value: _RolePreset.custom,
                        title: Text('Eigene Auswahl'),
                      ),
                    ],
                  ),
                ),
                const SectionHead('Rollen'),
                RowSheet(
                  leading: false,
                  children: [
                    for (final role in doc.roles)
                      CheckboxListTile(
                        value: chosen.any((r) => matches(r, role)),
                        title: Text(role.name),
                        subtitle: role.actor.isEmpty ? null : Text(role.actor),
                        onChanged: (value) => update(() {
                          assigned = false;
                          chosen.removeWhere((r) => matches(r, role));
                          if (value == true) chosen.add(role.id);
                          preset = chosen.isEmpty
                              ? _RolePreset.all
                              : _RolePreset.custom;
                        }),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
    if (result == null || !mounted) return;
    _update(() {
      _roles = result;
      _role = result.firstOrNull ?? '';
      _assignedRoles = assigned;
      _resolveCast();
      _revealed.clear();
      if (!_hasRoles && _mode.needsRoles) _mode = ReaderMode.read;
      _rebuildEntries();
    });
    _preference('roles', result.toList());
    _preference('role', _role);
    _preference('assignedRoles', assigned);
    _preference('mode', _mode.code);
  }

  /// Loads the newest version and says what happened.
  Future<void> _refreshScript() async {
    final before = _document?.revision;
    await _load();
    if (!mounted) return;
    final doc = _document;
    if (doc == null) return;
    final failed =
        _loadError != null || doc.stale || widget.controller.error != null;
    _notice(
      failed
          ? 'Aktualisierung fehlgeschlagen – gespeicherte Fassung bleibt lesbar'
          : doc.revision != before
          ? 'Neue Fassung geladen'
          : 'Du hast bereits die aktuelle Fassung',
    );
  }

  Future<void> _exportPdf() async {
    final doc = _document;
    if (doc == null || _printing) return;
    _pdf.prepare();
    final full = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => ReaderSheetFrame(
        title: 'Drucken / PDF',
        subtitle: 'Was soll ins PDF?',
        child: SingleChildScrollView(
          padding: ReaderSheetFrame.padding,
          child: RowSheet(
            children: [
              SheetRow(
                icon: Icons.description_outlined,
                title: 'Ganzes Drehbuch',
                onTap: () => Navigator.pop(sheet, true),
              ),
              SheetRow(
                icon: Icons.filter_alt_outlined,
                title: 'Aktuelle Auswahl',
                subtitle: 'Mit deinen Rollen- und Kategoriefiltern',
                onTap: () => Navigator.pop(sheet, false),
              ),
            ],
          ),
        ),
      ),
    );
    if (full == null || !mounted || !await _pdf.ensure(context)) return;
    if (!mounted || _printing) return;
    _update(() => _printing = true);
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    messenger.showSnackBar(
      const SnackBar(
        content: Text('PDF wird erstellt …'),
        duration: Duration(minutes: 1),
      ),
    );
    final names = roleNames(_roles, doc.roles);
    try {
      await pdf.exportScriptPdf(
        title: _title,
        entries: full
            ? readerEntries(doc, doc.cues.where(isReadableCue))
            : _entries,
        footer: switch (names.length) {
          0 => 'Alle Rollen',
          1 => 'Rolle: ${names.single}',
          _ => 'Rollen: ${names.join(', ')}',
        },
        isOwn: _own,
      );
      messenger.hideCurrentSnackBar();
    } catch (_) {
      messenger.hideCurrentSnackBar();
      _notice(
        'Das PDF konnte nicht erstellt werden. Bitte versuche es erneut.',
      );
    } finally {
      if (mounted) _update(() => _printing = false);
    }
  }
}

/// The number of a scene; tinted when the member has something to do in it.
class _SceneNumber extends StatelessWidget {
  const _SceneNumber(this.number, {required this.own});
  final String number;
  final bool own;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (:fill, :foreground) = StageTheme.tintedLabel(
      own ? readerAccent : theme.colorScheme.onSurfaceVariant,
      theme.brightness,
      alpha: own ? .16 : .08,
    );
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: StageRadius.controlAll,
        ),
        child: SizedBox.square(
          dimension: SheetRow.leadingSize,
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                number,
                style: StageText.button.copyWith(color: foreground),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

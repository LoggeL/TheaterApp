part of '../script_reader_screen.dart';

/// Search, the bar for role, mode and scenes, and the banners above the text.
extension _ReaderToolbars on _ScriptReaderScreenState {
  void _setSearching(bool open) {
    _update(() => _searching = open);
    if (open) {
      _searchFocus.requestFocus();
    } else {
      _searchTimer?.cancel();
      _searchController.clear();
      _search('');
    }
  }

  void _search(String query) {
    final needle = query.toLowerCase().trim();
    _update(() {
      _searchResults = needle.isEmpty
          ? []
          : (_document?.cues ?? <ScriptCue>[])
                .where(
                  (cue) =>
                      isReadableCue(cue) &&
                      '${cue.role} ${cue.text}'.toLowerCase().contains(needle),
                )
                .toList();
      _searchResultIndex = 0;
    });
    if (_searchResults.isNotEmpty) _jumpToCue(_searchResults.first.id);
  }

  void _nextSearchResult(int delta) {
    if (_searchResults.isEmpty) return;
    _update(
      () => _searchResultIndex =
          (_searchResultIndex + delta) % _searchResults.length,
    );
    _jumpToCue(_searchResults[_searchResultIndex].id);
  }

  Widget _buildSearch(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
    child: Row(
      children: [
        Expanded(
          child: TextField(
            controller: _searchController,
            focusNode: _searchFocus,
            onChanged: (query) {
              _searchTimer?.cancel();
              _searchTimer = Timer(
                const Duration(milliseconds: 180),
                () => _search(query),
              );
            },
            textInputAction: TextInputAction.search,
            // Enter moves to the next hit and keeps the field focused.
            onEditingComplete: () {},
            onSubmitted: (query) {
              if (_searchTimer?.isActive == true) {
                _searchTimer!.cancel();
                _search(query);
              } else {
                _nextSearchResult(1);
              }
            },
            decoration: InputDecoration(
              hintText: 'Text oder Rolle suchen',
              prefixIcon: const Icon(Icons.search),
              suffixText: _searchController.text.isEmpty
                  ? null
                  : _searchResults.isEmpty
                  ? '0 Treffer'
                  : '${_searchResultIndex + 1}/${_searchResults.length}',
              isDense: true,
            ),
          ),
        ),
        IconButton(
          tooltip: 'Vorheriger Treffer',
          onPressed: _searchResults.isEmpty
              ? null
              : () => _nextSearchResult(-1),
          icon: const Icon(Icons.keyboard_arrow_up),
        ),
        IconButton(
          tooltip: 'Nächster Treffer',
          onPressed: _searchResults.isEmpty ? null : () => _nextSearchResult(1),
          icon: const Icon(Icons.keyboard_arrow_down),
        ),
      ],
    ),
  );

  String get _rolesLabel => roleLabel(_roles, _document?.roles ?? const []);

  /// Desktops have room for everything in one bar below the title.
  Widget _buildDesktopToolbar(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      StageSpace.xl,
      StageSpace.s,
      StageSpace.l,
      StageSpace.m,
    ),
    child: Row(
      children: [
        Expanded(
          child: Wrap(
            spacing: StageSpace.s,
            runSpacing: StageSpace.s,
            children: [
              for (final mode in ReaderMode.values)
                Tooltip(
                  message: mode.description,
                  child: ChoiceChip(
                    key: ValueKey('reader-mode-${mode.code}'),
                    label: Text(mode.label),
                    selected: _mode == mode,
                    onSelected: (_) => _changeMode(mode),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: StageSpace.l),
        TextButton.icon(
          onPressed: _showRoles,
          icon: const Icon(Icons.person_outline, size: 18),
          label: Text(_hasRoles ? _rolesLabel : 'Rolle wählen'),
        ),
        if (_hasRoles) ..._ownCueButtons(),
        _settingsButton(),
      ],
    ),
  );

  List<Widget> _ownCueButtons() => [
    IconButton(
      tooltip: 'Voriger Einsatz',
      onPressed: () => _jumpOwn(-1),
      icon: const Icon(Icons.skip_previous_rounded),
    ),
    IconButton(
      tooltip: 'Nächster Einsatz',
      onPressed: () => _jumpOwn(1),
      icon: const Icon(Icons.skip_next_rounded),
    ),
  ];

  Widget _settingsButton() => IconButton(
    tooltip: 'Leseeinstellungen',
    onPressed: _showSettings,
    icon: const Icon(Icons.text_fields_rounded),
  );

  void _jumpOwn(int direction) {
    // If the directions are hidden, jump to the marked scene heading instead.
    final visibleActions = {
      for (final entry in _entries)
        if (_cast.silentCueIds.contains(entry.cue?.id)) entry.cue!.sceneId,
    };
    final stops = <int>[];
    for (final (index, entry) in _entries.indexed) {
      final cue = entry.cue;
      if (cue != null) {
        if (_own(cue) || _cast.silentCueIds.contains(cue.id)) stops.add(index);
      } else if (_cast.isSilent(entry.scene!.id) &&
          !visibleActions.contains(entry.scene!.id)) {
        stops.add(index);
      }
    }
    if (stops.isEmpty) {
      if (_hasRoles) {
        _notice('In dieser Ansicht gibt es keine Einsätze deiner Rollen.');
      } else {
        _showRoles();
      }
      return;
    }
    final current =
        _cueIndices[_firstVisibleCueId] ??
        _entries.indexWhere((e) => e.scene?.id == _visibleSceneId);
    final target = direction > 0
        ? stops.firstWhere((i) => i > current, orElse: () => stops.first)
        : stops.lastWhere((i) => i < current, orElse: () => stops.last);
    final entry = _entries[target];
    if (entry.cue != null) {
      _jumpToCue(entry.cue!.id);
    } else {
      _jumpToScene(entry.scene!.id);
    }
  }

  /// The lower of the two bars on phones and tablets.
  Widget _buildBottomBar(BuildContext context) {
    final theme = Theme.of(context);
    final scenes = IconButton(
      tooltip: 'Szenen',
      onPressed: _showScenes,
      icon: const Icon(Icons.format_list_bulleted_rounded),
    );
    return Material(
      color: _stage ? theme.colorScheme.surface : theme.cardTheme.color,
      shape: Border(
        top: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: .6),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Align(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _textWidth),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: StageSpace.xs,
                vertical: StageSpace.xs,
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // Large text needs the whole width of a phone.
                  final stacked =
                      StageText.isLarge(context) && constraints.maxWidth < 480;
                  final view = Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: StageSpace.xs,
                    ),
                    child: _buildViewButton(context),
                  );
                  final row = Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      scenes,
                      if (_hasRoles) ..._ownCueButtons(),
                      if (!stacked)
                        Expanded(child: Center(heightFactor: 1, child: view)),
                      _settingsButton(),
                    ],
                  );
                  if (!stacked) return row;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [view, row],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// „Lena · Lesen“: what the reader highlights and how it shows the text.
  /// Breaks between the two rather than cutting one off.
  Widget _buildViewButton(BuildContext context) {
    final theme = Theme.of(context);
    final mode = _mode.label.replaceAll(' ', '\u00a0');
    return Tooltip(
      message: 'Rolle und Ansicht',
      child: OutlinedButton(
        key: const ValueKey('reader-view'),
        onPressed: _showView,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.fromLTRB(
            StageSpace.m,
            StageSpace.xs,
            StageSpace.s,
            StageSpace.xs,
          ),
          textStyle: theme.textTheme.labelLarge?.merge(StageText.chip),
          foregroundColor: theme.colorScheme.onSurface,
          side: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                _hasRoles
                    ? '$_rolesLabel\u00a0· $mode'
                    : _mode == ReaderMode.read
                    ? 'Rolle wählen'
                    : mode,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(width: StageSpace.xs),
            const Icon(Icons.expand_more_rounded, size: 18),
          ],
        ),
      ),
    );
  }

  Widget _buildLiveBanner() => WatchBuilder(
    listenable: _live,
    select: () => (
      active: _live.active,
      directing: _live.directing,
      waiting: _live.focus?.cueId == null,
      error: _live.error,
    ),
    builder: (context, live) {
      if (!live.active) return const SizedBox.shrink();
      return _notices(
        NoticeBar(
          live.error ??
              (widget.controller.isDemo
                  ? 'Demo-Fokus · nur dieses Gerät'
                  : live.directing
                  ? 'Du führst · Text antippen, um den Fokus zu teilen'
                  : live.waiting
                  ? 'Warte auf den gemeinsamen Fokus'
                  : 'Du folgst dem gemeinsamen Fokus'),
          icon: live.directing ? Icons.cell_tower : Icons.sync,
          actionLabel: 'Beenden',
          onAction: _live.stop,
        ),
      );
    },
  );

  /// The place for a notice between the bars and the text.
  Widget _notices(Widget notice) => Center(
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: _textWidth),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          StageSpace.l,
          0,
          StageSpace.l,
          StageSpace.s,
        ),
        child: notice,
      ),
    ),
  );

  /// A one-time hint on phones, where the cue actions hide behind a long
  /// press.
  Widget _buildCueHint() => _notices(
    NoticeBar(
      'Tipp: Halte eine Textstelle gedrückt – für Notiz, Kommentar, Lesezeichen und Kopieren.',
      icon: Icons.touch_app_outlined,
      actionLabel: 'Verstanden',
      onAction: () {
        _update(() => _hintDismissed = true);
        widget.controller
            .setPreference(ReaderPreferences.hintCueActionsKey, true)
            .catchError((_) {});
      },
    ),
  );
}

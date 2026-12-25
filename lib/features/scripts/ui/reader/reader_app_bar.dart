part of '../script_reader_screen.dart';

/// The upper of the reader's two bars: the title with the current scene, the
/// search, the bookmarks and notes, and the menu.
extension _ReaderAppBar on _ScriptReaderScreenState {
  PreferredSizeWidget _buildAppBar(
    BuildContext context,
    ThemeData readerTheme,
    bool desktopHeader,
  ) => AppBar(
    titleSpacing: 0,
    title: ValueListenableBuilder(
      valueListenable: _scene,
      builder: (context, scene, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: desktopHeader ? 20 : 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (scene.label.isNotEmpty)
            Text(
              scene.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: readerTheme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    ),
    actions: [
      if (desktopHeader && _document != null) ...[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.offline_pin_outlined,
                size: 18,
                color: readerTheme.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Text(
                'Offline verfügbar',
                style: readerTheme.textTheme.labelMedium,
              ),
            ],
          ),
        ),
        TextButton.icon(
          key: const ValueKey('reader-desktop-pdf'),
          onPressed: _printing ? null : _exportPdf,
          icon: const Icon(Icons.picture_as_pdf_outlined, size: 20),
          label: Text(_printing ? 'PDF wird erstellt …' : 'PDF'),
        ),
        const SizedBox(width: 8),
      ],
      IconButton(
        tooltip: 'Im Drehbuch suchen',
        onPressed: () => _setSearching(!_searching),
        icon: Icon(
          _searching ? Icons.search_off_rounded : Icons.search_rounded,
        ),
      ),
      IconButton(
        tooltip: 'Merkzettel',
        onPressed: _document == null ? null : _showMemo,
        icon: Icon(
          _bookmarks.isEmpty && _notes.isEmpty
              ? Icons.bookmark_border_rounded
              : Icons.bookmark_rounded,
        ),
      ),
      PopupMenuButton<String>(
        tooltip: 'Weitere Aktionen',
        onSelected: (value) {
          switch (value) {
            case 'learn':
              openPage(
                context,
                LineLearningScreen(
                  controller: widget.controller,
                  productionId: widget.productionId,
                ),
              );
            case 'export':
              _exportPdf();
            case 'refresh':
              _refreshScript();
            case 'cues':
              _showCueList();
            case 'focus':
              _showLive();
            case 'edit':
              _openEditor(_isWrittenHere ? _currentCue?.id : null);
            case 'casting':
              openPage(
                context,
                ProductionOverviewScreen(
                  controller: widget.controller,
                  productionId: widget.productionId,
                ),
              );
          }
        },
        itemBuilder: (_) => [
          PopupMenuItem(
            value: 'learn',
            enabled: _document != null,
            child: const Text('Text lernen'),
          ),
          if (_document case final document? when hasWrittenCues(document))
            const PopupMenuItem(value: 'cues', child: Text('Cue-Liste')),
          PopupMenuItem(
            value: 'focus',
            enabled: _document != null,
            child: const Text('Gemeinsamer Fokus'),
          ),
          PopupMenuItem(
            value: 'export',
            enabled: _document != null && !_printing,
            child: Text(_printing ? 'PDF wird erstellt …' : 'Drucken / PDF'),
          ),
          const PopupMenuItem(
            value: 'refresh',
            child: Text('Fassung aktualisieren'),
          ),
          if (_mayEdit)
            const PopupMenuItem(
              value: 'edit',
              child: Text('Drehbuch bearbeiten'),
            ),
          const PopupMenuItem(
            value: 'casting',
            child: Text('Besetzung & Team'),
          ),
        ],
      ),
    ],
  );
}

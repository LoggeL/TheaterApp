part of '../script_reader_screen.dart';

/// The sheet for the shared live focus (following or directing).
extension _ReaderLive on _ScriptReaderScreenState {
  void _showLive() {
    unawaited(_live.refresh());
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => ListenableBuilder(
        listenable: _live,
        builder: (sheet, _) {
          final focus = _live.focus;
          return ReaderSheetFrame(
            title: 'Ein gemeinsamer Fokus',
            subtitle: widget.controller.isDemo
                ? 'Die Demo zeigt den Fokus auf diesem Gerät. Für mehrere Geräte verbinde dich mit eurem Server.'
                : focus?.source == 'skript' && _document?.hasFixedIds != true
                ? 'Mit dem Skript-Browser verbunden. Folge der gemeinsamen Textstelle.'
                : 'Folge derselben Textstelle auf Handy, Tablet und in der Web-App.',
            footer: FilledButton(
              onPressed: () => Navigator.pop(sheet),
              child: const Text('Zurück zum Stück'),
            ),
            child: ListView(
              shrinkWrap: true,
              padding: ReaderSheetFrame.padding.copyWith(bottom: 0),
              children: [
                if (_live.error != null && focus != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: StageSpace.m),
                    child: NoticeBar(
                      _live.error!,
                      icon: Icons.cloud_off_outlined,
                      tone: NoticeTone.error,
                    ),
                  ),
                RowSheet(
                  leading: false,
                  children: [
                    SwitchListTile(
                      title: const Text('Der Regie folgen'),
                      subtitle: Text(
                        focus == null
                            ? _live.error ?? 'Verbindung wird aufgebaut …'
                            : 'Automatisch zur gemeinsamen Textstelle springen',
                      ),
                      value: _live.following,
                      onChanged: focus == null ? null : _live.setFollowing,
                    ),
                    if (_live.canDirect)
                      SwitchListTile(
                        title: const Text('Regie übernehmen'),
                        subtitle: const Text(
                          'Angetippte Textstellen mit allen folgenden Geräten teilen',
                        ),
                        value: _live.directing,
                        onChanged: _live.setDirecting,
                      ),
                  ],
                ),
                if (_live.canDirect && focus?.cueId != null)
                  TextButton.icon(
                    onPressed: () async {
                      try {
                        await _live.clear();
                      } catch (_) {
                        _notice('Der Fokus konnte nicht aufgehoben werden.');
                      }
                    },
                    icon: const Icon(Icons.location_disabled),
                    label: const Text('Gemeinsamen Fokus aufheben'),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

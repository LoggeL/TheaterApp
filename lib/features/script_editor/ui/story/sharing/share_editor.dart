import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../../data/api_client.dart';
import '../../../../../shared/feedback.dart';
import '../../../../../shared/widgets.dart';
import '../../../../scripts/data/story_sharing.dart';
import '../../../../scripts/ui/widgets/reader_sheet_frame.dart'
    show SheetTileTheme;
import '../../../domain/story/story_access.dart';
import 'shared_areas.dart';
import 'sharing_frame.dart';

/// What one person sees of the story and whether they write along. Nothing
/// is sent before „Speichern“.
class ShareEditor extends StatefulWidget {
  const ShareEditor({
    super.key,
    required this.person,
    required this.saved,
    required this.isDraft,
    required this.send,
    required this.onRefused,
    required this.onClose,
  });
  final StoryReader person;

  /// What they see now; empty for somebody new.
  final StoryAccess saved;

  /// Nobody has published the play yet: who writes along sees its text, too.
  final bool isDraft;

  /// Changes the share; without areas it takes it back. The page goes once
  /// that is done.
  final Future<void> Function(Set<StoryArea> areas, {required bool writes})
  send;

  /// The server did not take a change: what is shown may be out of date.
  final void Function(String message) onRefused;
  final VoidCallback onClose;

  @override
  State<ShareEditor> createState() => _ShareEditorState();
}

class _ShareEditorState extends State<ShareEditor> {
  late var _areas = {...widget.saved.areas};
  late bool _writes = widget.saved.writes && widget.person.editor;
  final _scroll = ScrollController();
  bool _busy = false;
  String? _error;

  /// What went on or off along with the last choice.
  String? _along;

  String get _name => widget.person.name;
  bool get _isNew => widget.saved.isEmpty;
  bool get _changed =>
      !setEquals(_areas, widget.saved.areas) ||
      _areas.isNotEmpty && _writes != widget.saved.writes;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(ShareEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The right to edit scripts was taken from them meanwhile.
    if (!widget.person.editor) _writes = false;
  }

  void _choose(Set<StoryArea> areas, {StoryArea? by, bool? writes}) {
    final added = areas.difference(_areas), gone = _areas.difference(areas);
    String names(Set<StoryArea> all) => Fmt.listed([
      for (final area in StoryArea.values)
        if (area != by && all.contains(area)) area.label,
    ]);
    setState(() {
      _error = null;
      _along = by == null && writes == null
          ? null
          : names(added).isNotEmpty
          ? 'Jetzt auch an: ${names(added)}.'
          : names(gone).isNotEmpty
          ? 'Jetzt auch aus: ${names(gone)}.'
          : null;
      _areas = areas;
      _writes = writes ?? _writes;
    });
  }

  void _toggle(StoryArea area, bool on) => _choose(
    on
        ? withNeeds({..._areas, area}, writes: _writes)
        : withoutArea(_areas, area, writes: _writes),
    by: area,
  );

  Future<void> _send(Set<StoryArea> areas, {required bool writes}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.send(areas, writes: writes);
    } catch (error) {
      if (!mounted) return;
      final message = sharingProblem(error, sent: true);
      setState(() => _error = message);
      // It stands above everything else, where even the largest text has room.
      if (_scroll.hasClients) {
        _scroll.animateTo(0, duration: Durations.medium2, curve: Curves.ease);
      }
      if (error is ApiException && !error.retryable) widget.onRefused(message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _takeBack() async {
    final alsoText = widget.isDraft && widget.saved.writes;
    final confirmed = await confirmDestructive(
      context,
      title: 'Freigabe zurücknehmen?',
      message: alsoText
          ? '$_name sieht danach nichts mehr von der Story und auch das Stück '
                'nicht mehr, solange es nicht veröffentlicht ist.'
          : '$_name sieht danach nichts mehr von der Story.',
      confirmLabel: 'Zurücknehmen',
    );
    if (confirmed && mounted) await _send(const {}, writes: false);
  }

  Future<void> _leave() async {
    if (_busy) return;
    if (_changed && !await confirmDiscardChanges(context)) return;
    if (mounted) widget.onClose();
  }

  String get _state => _areas.isEmpty
      ? 'Kein Bereich gewählt'
      : _areas.length == StoryArea.values.length
      ? 'Sieht die ganze Story'
      : 'Sieht ${_areas.length} von ${StoryArea.values.length} Bereichen';

  /// The label as it reads after „mit“.
  static String _withMit(StoryArea area) =>
      area == StoryArea.strands ? 'Strängen' : area.label;

  /// Why the switch of [area] moves others.
  String? _needs(StoryArea area) {
    final needed = area.needs(writes: _writes);
    return needed.isEmpty
        ? null
        : 'Nur zusammen mit ${Fmt.listed([for (final a in StoryArea.values)
            if (needed.contains(a)) _withMit(a)])}';
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _leave();
    },
    child: SharingFrame(
      title: _name,
      subtitle: _isNew ? 'Sieht bisher nichts von der Story' : null,
      onBack: _busy ? null : _leave,
      footer: _footer(),
      child: ListView(
        controller: _scroll,
        padding: SharingFrame.inset.copyWith(bottom: StageSpace.xl),
        children: [
          if (_error case final error?) ...[
            Semantics(
              liveRegion: true,
              child: NoticeBar(
                error,
                key: const ValueKey('share-error'),
                icon: Icons.error_outline_rounded,
                tone: NoticeTone.error,
              ),
            ),
            const SizedBox(height: StageSpace.l),
          ],
          _mode(),
          if (!widget.person.editor)
            PageNote(
              '$_name darf keine Drehbücher bearbeiten und kann deshalb nur '
              'lesen. Das Recht „Drehbuch bearbeiten“ vergibt ein Admin.',
            ),
          if (_writes && widget.isDraft) ...[
            const SizedBox(height: StageSpace.s),
            NoticeBar(
              'Das Stück ist noch nicht veröffentlicht. Als Co-Autor sieht '
              '$_name auch den Drehbuchtext.',
              icon: Icons.visibility_outlined,
            ),
          ],
          const SectionHead('Bereiche'),
          _choices(),
          if (_isNew)
            PageNote(
              '$_name bekommt eine Mitteilung, sobald du speicherst. Der Titel '
              'des Stücks steht nicht darin.',
            )
          else ...[
            const SizedBox(height: StageSpace.l),
            Center(
              child: TextButton.icon(
                key: const ValueKey('share-take-back'),
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
                onPressed: _busy ? null : _takeBack,
                icon: const Icon(Icons.person_remove_outlined),
                label: const Text('Freigabe zurücknehmen'),
              ),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _mode() => SheetTileTheme(
    child: RadioGroup<bool>(
      groupValue: _writes,
      onChanged: (writes) {
        if (_busy || writes == null || writes == _writes) return;
        _choose(withNeeds(_areas, writes: writes), writes: writes);
      },
      child: RowSheet(
        leading: false,
        children: [
          const RadioListTile<bool>(
            key: ValueKey('share-reads'),
            value: false,
            title: Text('Liest'),
            subtitle: Text('Sieht die gewählten Bereiche, ändert nichts'),
          ),
          RadioListTile<bool>(
            key: const ValueKey('share-writes'),
            value: true,
            enabled: widget.person.editor,
            title: const Text('Schreibt mit (Co-Autor)'),
            subtitle: const Text('Sieht und ändert die gewählten Bereiche'),
          ),
        ],
      ),
    ),
  );

  Widget _choices() {
    final all = _areas.length == StoryArea.values.length;
    return RowSheet(
      leading: false,
      children: [
        SwitchRow(
          tileKey: const ValueKey('share-all'),
          title: 'Alles',
          value: all,
          first: true,
          onChanged: _busy
              ? null
              : (on) => _choose(on ? {...StoryArea.values} : {}),
        ),
        for (final area in StoryArea.values)
          SwitchRow(
            tileKey: ValueKey('share-area-${area.name}'),
            title: area.label,
            subtitle: _needs(area),
            value: _areas.contains(area),
            last: area == StoryArea.values.last,
            onChanged: _busy ? null : (on) => _toggle(area, on),
          ),
      ],
    );
  }

  Widget _footer() => BottomActionBar(
    message: _busy
        ? 'Wird gespeichert …'
        : _error != null
        ? 'Nicht gespeichert'
        : _state,
    detail: _busy || _error != null
        ? null
        : _areas.isEmpty && !_isNew
        ? 'Soll $_name nichts mehr sehen, nimm die Freigabe zurück.'
        : _along,
    action: FilledButton(
      key: const ValueKey('share-save'),
      onPressed: _busy || !_changed || _areas.isEmpty
          ? null
          : () => _send(_areas, writes: _writes),
      child: const Text('Speichern'),
    ),
  );
}

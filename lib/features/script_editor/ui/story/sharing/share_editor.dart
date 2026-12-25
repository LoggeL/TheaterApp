import 'package:flutter/material.dart';

import '../../../../../shared/feedback.dart';
import '../../../../../shared/widgets.dart';
import '../../../../scripts/data/story_sharing.dart';
import '../../../../scripts/ui/widgets/reader_sheet_frame.dart'
    show SheetTileTheme;
import '../../../domain/story/story_access.dart';
import 'scene_choice.dart';
import 'sharable_scenes.dart';
import 'shared_areas.dart';
import 'sharing_frame.dart';

/// What one person gets to see, and as whom. Nothing is sent before
/// „Speichern“.
class ShareEditor extends StatefulWidget {
  const ShareEditor({
    super.key,
    required this.person,
    required this.saved,
    this.scenes,
    this.shares,
    required this.isSecret,
    this.isPrivate = false,
    required this.send,
    required this.onRefused,
    required this.onClose,
  });
  final StoryReader person;

  /// What they see now; empty for somebody new.
  final StoryShare saved;

  /// What there is to choose from; null at a server that only shares areas of
  /// the story.
  final SharableScenes? scenes;

  /// Knows since when the scenes read as they are shared.
  final StoryShares? shares;

  /// Until it is published, only who writes along sees the script, too.
  final bool isSecret;

  /// Published, but only who writes along sees what is written since.
  final bool isPrivate;

  /// Changes the share; an empty one takes it back. The page goes once that
  /// is done.
  final Future<void> Function(StoryShare share) send;

  /// The server did not take a change: what is shown may be out of date.
  final void Function(String message) onRefused;
  final VoidCallback onClose;

  @override
  State<ShareEditor> createState() => _ShareEditorState();
}

class _ShareEditorState extends State<ShareEditor> with SharingPage {
  late var _areas = {...widget.saved.areas};
  late var _mode = _allowed(widget.saved.mode);

  /// Without those that lie aside.
  late var _scenes = _there(widget.saved.scenes);

  /// What went on or off along with the last choice.
  String? _along;

  String get _name => widget.person.name;
  bool get _isNew => widget.saved.isEmpty;
  bool get _writes => _mode == ShareMode.write;

  /// Only those who may edit scripts can write along.
  ShareMode _allowed(ShareMode mode) =>
      mode == ShareMode.write && !widget.person.editor
      ? ShareMode.review
      : mode;

  Set<String> _there(Set<String> scenes) =>
      widget.scenes?.ids.intersection(scenes) ?? {};

  /// Of what they have, what lies aside. It stays with the others, and goes
  /// with the last of them.
  Set<String> get _aside => _mode.hasScenes && _scenes.isNotEmpty
      ? widget.scenes?.aside.intersection(widget.saved.scenes) ?? {}
      : {};

  /// As it would be sent.
  StoryShare get _share => StoryShare(
    mode: _mode,
    areas: _areas,
    scenes: {..._scenes, ..._aside},
  ).fitting;

  /// Nothing is left of what they had: that is taken back, not saved. Whoever
  /// is to see it as somebody else only has nothing chosen yet.
  bool get _takesBack =>
      !_isNew && _share.isEmpty && _mode == _allowed(widget.saved.mode);

  /// What they no longer see then.
  String get _whatGoes =>
      widget.scenes == null || widget.saved.writes ? 'von der Story' : 'davon';

  bool get _changed {
    final before = widget.saved.fitting, now = _share;
    if (now.isEmpty) return !before.isEmpty;
    final there = widget.scenes;
    return now !=
        before.copyWith(
          // Without those that are gone.
          scenes: there == null
              ? {}
              : before.scenes.intersection({...there.ids, ...there.aside}),
        );
  }

  @override
  void refused(String message) => widget.onRefused(message);

  @override
  void didUpdateWidget(ShareEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The right to edit scripts was taken from them meanwhile, or a scene
    // was deleted.
    _mode = _allowed(_mode);
    if (widget.scenes != null) _scenes = _there(_scenes);
  }

  void _choose(Set<StoryArea> areas, {StoryArea? by, ShareMode? mode}) {
    final added = areas.difference(_areas), gone = _areas.difference(areas);
    String names(Set<StoryArea> all) => Fmt.listed([
      for (final area in StoryArea.values)
        if (area != by && all.contains(area)) area.label,
    ]);
    setState(() {
      error = null;
      _along = by == null && mode == null
          ? null
          : names(added).isNotEmpty
          ? 'Jetzt auch an: ${names(added)}.'
          : names(gone).isNotEmpty
          ? 'Jetzt auch aus: ${names(gone)}.'
          : null;
      _areas = areas;
      _mode = mode ?? _mode;
    });
  }

  void _toggle(StoryArea area, bool on) => _choose(
    on
        ? withNeeds({..._areas, area}, writes: _writes)
        : withoutArea(_areas, area, writes: _writes),
    by: area,
  );

  Future<void> _send(StoryShare share) => run(() => widget.send(share));

  Future<void> _takeBack() async {
    final alsoText = widget.isSecret && widget.saved.writes;
    final confirmed = await confirmDestructive(
      context,
      title: 'Freigabe zurücknehmen?',
      message: [
        alsoText
            ? '$_name sieht danach nichts mehr $_whatGoes und auch das Drehbuch '
                  'nicht mehr, solange es nicht veröffentlicht ist.'
            : widget.isPrivate && widget.saved.writes
            ? '$_name sieht danach nichts mehr $_whatGoes und schreibt nicht '
                  'mehr am Drehbuch mit.'
            : '$_name sieht danach nichts mehr $_whatGoes.',
        if (widget.scenes != null && widget.saved.mode == ShareMode.review)
          'Die Anmerkungen bleiben bei dir.',
      ].join(' '),
      confirmLabel: 'Zurücknehmen',
    );
    if (confirmed && mounted) {
      await _send(StoryShare(mode: widget.saved.mode));
    }
  }

  void _leave() => leave(widget.onClose, written: _changed);

  /// What is chosen, in words.
  String get _state => widget.scenes == null
      ? _areasState
      : _share.isEmpty
      ? _writes
            ? 'Kein Bereich gewählt'
            : _isNew
            ? 'Noch nichts gewählt'
            : 'Nichts gewählt'
      : [
          if (_writes) 'Ganzer Text',
          sharedPartsText(
            scenes: _writes ? 0 : _scenes.length,
            areas: _share.areas,
          ),
        ].join(' · ');

  /// What somebody who had a share still needs to have one as [_mode].
  String get _missing => switch (_mode) {
    ShareMode.cast => 'Wähle mindestens eine Szene.',
    ShareMode.review when widget.scenes != null =>
      'Wähle mindestens eine Szene oder einen Bereich.',
    _ => 'Wähle mindestens einen Bereich.',
  };

  String get _areasState => _areas.isEmpty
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
      subtitle: !_isNew
          ? null
          : widget.scenes == null
          ? 'Sieht bisher nichts von der Story'
          : 'Sieht bisher nichts',
      onBack: busy ? null : _leave,
      footer: _footer(),
      child: ListView(
        controller: scroll,
        padding: SharingFrame.inset.copyWith(bottom: StageSpace.xl),
        children: [
          ...problem(),
          _modes(),
          if (!widget.person.editor)
            PageNote(
              '$_name darf keine Drehbücher bearbeiten und kann deshalb '
              '${widget.scenes == null ? 'nur lesen' : 'nicht mitschreiben'}. '
              'Das Recht „Drehbuch bearbeiten“ vergibt ein Admin.',
            ),
          if (_writes && widget.isSecret) ...[
            const SizedBox(height: StageSpace.s),
            NoticeBar(
              'Das Drehbuch ist noch nicht veröffentlicht. Als Co-Autor sieht '
              '$_name auch seinen Text.',
              icon: Icons.visibility_outlined,
            ),
          ],
          if (widget.scenes case final scenes? when _mode.hasScenes) ...[
            const SectionHead('Szenen'),
            SceneChoice(
              scenes: scenes,
              chosen: _scenes,
              plays: widget.person.plays,
              shares: widget.shares,
              onChanged: busy
                  ? null
                  : (chosen) => setState(() {
                      error = null;
                      _along = null;
                      _scenes = chosen;
                    }),
            ),
            if (_aside.length case final aside when aside > 0)
              PageNote(
                aside == 1
                    ? 'Dazu kommt 1 Szene aus der Ablage. Zu lesen ist sie '
                          'erst, wenn sie wieder im Stück steht.'
                    : 'Dazu kommen $aside Szenen aus der Ablage. Zu lesen '
                          'sind sie erst, wenn sie wieder im Stück stehen.',
              ),
            const PageNote(
              'Eine neu freigegebene Szene liest man so, wie sie jetzt ist. '
              'Änderst du sie später, gibst du einen neuen Stand frei.',
            ),
          ],
          if (_mode.hasAreas) ...[const SectionHead('Bereiche'), _choices()],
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
                onPressed: busy ? null : _takeBack,
                icon: const Icon(Icons.person_remove_outlined),
                label: const Text('Freigabe zurücknehmen'),
              ),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _modes() {
    RadioListTile<ShareMode> option(
      String key,
      ShareMode mode,
      String title,
      String what,
    ) => RadioListTile(
      key: ValueKey(key),
      value: mode,
      enabled: _allowed(mode) == mode,
      title: Text(title),
      subtitle: Text(what),
    );
    return SheetTileTheme(
      child: RadioGroup<ShareMode>(
        groupValue: _mode,
        onChanged: (mode) {
          if (busy || mode == null || mode == _mode) return;
          _choose(
            withNeeds(_areas, writes: mode == ShareMode.write),
            mode: mode,
          );
        },
        child: RowSheet(
          leading: false,
          children: widget.scenes == null
              ? [
                  option(
                    'share-reads',
                    ShareMode.review,
                    'Liest',
                    'Sieht die gewählten Bereiche, ändert nichts',
                  ),
                  option(
                    'share-writes',
                    ShareMode.write,
                    'Schreibt mit (Co-Autor)',
                    'Sieht und ändert die gewählten Bereiche',
                  ),
                ]
              : [
                  option(
                    'share-cast',
                    ShareMode.cast,
                    'Schauspieler',
                    'Liest die gewählten Szenen, sonst nichts',
                  ),
                  option(
                    'share-reads',
                    ShareMode.review,
                    'Reviewer',
                    'Liest Szenen und Bereiche und schreibt dir Anmerkungen '
                        'zu den Szenen',
                  ),
                  option(
                    'share-writes',
                    ShareMode.write,
                    'Co-Autor',
                    'Schreibt am ganzen Text mit und an den gewählten '
                        'Bereichen',
                  ),
                ],
        ),
      ),
    );
  }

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
          onChanged: busy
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
            onChanged: busy ? null : (on) => _toggle(area, on),
          ),
      ],
    );
  }

  Widget _footer() => BottomActionBar(
    message: busy
        ? 'Wird gespeichert …'
        : error != null
        ? 'Nicht gespeichert'
        : _state,
    detail: busy || error != null
        ? null
        : _takesBack
        ? '$_name sieht dann nichts mehr $_whatGoes.'
        : _share.isEmpty && !_isNew
        ? _missing
        : _along,
    // Stays after an error, to try it again.
    action: _takesBack
        ? FilledButton(
            key: const ValueKey('share-take-back-all'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: busy ? null : _takeBack,
            child: const Text('Zurücknehmen'),
          )
        : FilledButton(
            key: const ValueKey('share-save'),
            onPressed: busy || !_changed || _share.isEmpty
                ? null
                : () => _send(_share),
            child: const Text('Speichern'),
          ),
  );
}

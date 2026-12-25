import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../../core/app_controller.dart';
import '../../../../../data/api_client.dart';
import '../../../../../shared/feedback.dart';
import '../../../../../shared/navigation.dart';
import '../../../../../shared/widgets.dart';
import '../../../../scripts/data/story_sharing.dart';
import '../../../../scripts/domain/cue_list.dart';
import '../../../../scripts/domain/script_roles.dart';
import '../../../../scripts/ui/cue_list_screen.dart';
import '../../../../scripts/ui/widgets/reader_sheet_frame.dart';
import '../../../../scripts/ui/widgets/scene_heading.dart';
import '../../../domain/script_ids.dart';
import '../../../domain/story/story_dossier.dart';
import 'remark_dialog.dart';
import 'shared_dossier.dart';
import 'shared_scenes_view.dart';
import 'sharing_frame.dart';

/// What somebody shares of their story, to be read: scenes, areas of the
/// story or both. What the story says always comes from the server and is
/// gone with the page; the scenes can be read without a connection.
class SharedStoryScreen extends StatefulWidget {
  const SharedStoryScreen({
    super.key,
    required this.controller,
    required this.story,
  });
  final AppController controller;

  /// As the list of plays knows it.
  final SharedStory story;

  @override
  State<SharedStoryScreen> createState() => _SharedStoryScreenState();
}

class _SharedStoryScreenState extends State<SharedStoryScreen> {
  final _scenesView = GlobalKey<SharedScenesViewState>();
  late var _story = widget.story;
  SharedStoryText? _text;
  StoryDossier? _dossier;
  List<StoryRemark> _remarks = const [];
  Object? _error;
  bool _loading = false;

  /// What the member wants to see where there are both.
  bool _wantsScenes = true;

  /// The owner has taken it back, or their account is gone.
  bool _gone = false;

  String get _id => widget.story.productionId;
  bool get _hasScenes => _text?.scenes != null;

  /// The member reads it like everybody else by now.
  bool get _isPublished => switch (widget.controller.productionById(_id)) {
    final play? => play.isAppScript && !play.isUnpublished,
    null => false,
  };
  bool get _hasAreas => _story.access.areas.isNotEmpty;
  bool get _showsScenes => _hasScenes && (_wantsScenes || !_hasAreas);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      if (_text == null) await _showKept();
      final text = await widget.controller.sharedStory(_id);
      if (!mounted) return;
      setState(() {
        _show(text);
        _dossier = _hasAreas || !_hasScenes ? sharedDossier(text) : null;
        _error = null;
        _gone = false;
      });
    } catch (error) {
      if (!mounted) return;
      final asked = _text != null && !_text!.isKept;
      setState(() {
        _gone = error is ApiException && error.code == 'not_shared';
        if (_gone) {
          _text = null;
          _dossier = null;
          _remarks = const [];
        }
        _error = error;
      });
      // What is still there can be read on.
      if (asked && !_gone) showProblem(context, sharingProblem(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// The copy on this device, until the server has answered.
  Future<void> _showKept() async {
    SharedStoryText? kept;
    try {
      kept = await widget.controller.keptStory(_id);
    } catch (_) {
      // Then only the server has it.
    }
    if (kept != null && mounted) setState(() => _show(kept!));
  }

  void _show(SharedStoryText text) {
    _text = text;
    _story = text.story;
    _remarks = text.remarks;
  }

  void _retry() {
    setState(() => _error = null);
    _load();
  }

  Future<void> _remark(RemarkPlace place) async {
    final (:scene, :cue, :remark) = place;
    // The same id when it is sent again: it may have arrived the first time.
    final id = remark?.id ?? newScriptId();
    await showRemarkDialog(
      context,
      place: [
        'Szene ${scene.shownNumber}',
        if (cue != null && cue.role.isNotEmpty) cue.role,
      ].join(' · '),
      quote: cue?.text ?? remark?.quote ?? '',
      remark: remark,
      send: (text) async {
        final saved = await _told(
          () => widget.controller.saveRemark(
            _id,
            StoryRemark(
              id: id,
              sceneId: remark?.sceneId ?? scene.id,
              blockId: remark == null ? cue?.id : remark.blockId,
              text: text,
            ),
          ),
        );
        _put(id, saved);
      },
      delete: remark == null
          ? null
          : () async {
              await _told(() => widget.controller.deleteRemark(_id, id));
              _put(id, null);
            },
    );
  }

  /// Looks what is still shared when the server refuses a remark. The dialog
  /// keeps the text meanwhile.
  Future<T> _told<T>(Future<T> Function() work) async {
    try {
      return await work();
    } on ApiException catch (error) {
      if (!error.retryable && mounted) unawaited(_load());
      rethrow;
    }
  }

  void _put(String id, StoryRemark? remark) {
    if (!mounted) return;
    final known = _remarks.any((r) => r.id == id);
    setState(
      () => _remarks = [
        for (final old in _remarks)
          if (old.id != id) old else ?remark,
        if (!known) ?remark,
      ],
    );
  }

  Future<void> _chooseScene() async {
    final scenes = _text!.scenes!.document.scenes;
    final cast = ReaderCast(_text!.scenes!.document, _text!.myRoleIds);
    final chosen = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => ReaderSheetFrame(
        title: 'Szenen',
        child: SingleChildScrollView(
          padding: ReaderSheetFrame.padding,
          child: RowSheet(
            leading: false,
            children: [
              for (final scene in scenes)
                SheetRow(
                  key: ValueKey('to-scene-${scene.id}'),
                  title: sharedSceneName(scene),
                  subtitle: switch (cast.lineCount(scene.id)) {
                    null => null,
                    0 => SceneHeading.silentLabel,
                    final count =>
                      '${Fmt.count(count, 'Zeile', 'Zeilen')} von dir',
                  },
                  trailing: const SizedBox.shrink(),
                  onTap: () => Navigator.pop(context, scene.id),
                ),
            ],
          ),
        ),
      ),
    );
    if (chosen != null) _scenesView.currentState?.show(chosen);
  }

  /// The cues of the shared scenes and of no others.
  Future<void> _showCues() async {
    final chosen = await openPage<String>(
      context,
      CueListScreen(
        title: _story.title,
        document: () => _text?.scenes?.document,
        selection: true,
      ),
    );
    if (chosen != null) _scenesView.currentState?.showCue(chosen);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_story.title),
      actions: [
        if (_showsScenes && _text!.scenes!.document.scenes.length > 1)
          IconButton(
            tooltip: 'Zu einer Szene',
            onPressed: _chooseScene,
            icon: const Icon(Icons.format_list_numbered_rounded),
          ),
        // Pages cannot be pulled with a mouse.
        IconButton(
          tooltip: 'Aktualisieren',
          onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh_rounded),
        ),
        if (_showsScenes && hasWrittenCues(_text!.scenes!.document))
          PopupMenuButton<VoidCallback>(
            tooltip: 'Weitere Aktionen',
            onSelected: (action) => action(),
            itemBuilder: (_) => [
              PopupMenuItem(value: _showCues, child: const Text('Cue-Liste')),
            ],
          ),
      ],
    ),
    body: _showsScenes
        ? SharedScenesView(
            key: _scenesView,
            scenes: _text!.scenes!,
            myRoleIds: _text!.myRoleIds,
            remarks: _remarks,
            onRemark: _story.mode == ShareMode.review ? _remark : null,
            onRefresh: _load,
            head: [_head(context), ..._above()],
          )
        : PageList(onRefresh: _load, children: _content(context)),
  );

  /// The way to the other half, and what is to know about the scenes.
  List<Widget> _above() => [
    if (_hasScenes && _hasAreas)
      FilterChips<bool>(
        padding: const EdgeInsets.only(bottom: StageSpace.m),
        options: const [
          FilterOption(true, 'Szenen', key: ValueKey('shared-scenes')),
          FilterOption(false, 'Stoffmappe', key: ValueKey('shared-areas')),
        ],
        selected: _showsScenes,
        onSelected: (scenes) => setState(() => _wantsScenes = scenes),
      ),
    if (_showsScenes) ...[
      if (_text!.isKept && _error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: StageSpace.m),
          child: NoticeBar(
            'Du liest die Kopie auf diesem Gerät.',
            key: const ValueKey('shared-kept'),
            detail: switch (_error) {
              ApiException(statusCode: 0) => 'Keine Verbindung zum Server.',
              final error => userMessage(error!),
            },
            icon: Icons.cloud_off_outlined,
            tone: NoticeTone.neutral,
          ),
        ),
      if (_story.mode == ShareMode.review)
        const PageNote(
          'Tippe auf eine Zeile, um etwas dazu anzumerken. Deine Anmerkungen '
          'liest nur, wer am Stück schreibt.',
        ),
    ],
  ];

  List<Widget> _content(BuildContext context) {
    if (_gone) {
      return [
        EmptyState(
          icon: Icons.lock_outline_rounded,
          title: 'Nicht mehr für dich freigegeben.',
          message: _isPublished
              ? 'Das Stück ist inzwischen veröffentlicht. Du findest es bei '
                    'den Drehbüchern.'
              : _story.by.isEmpty
              ? ''
              : 'Möchtest du weiterlesen, frag ${_story.by}.',
        ),
      ];
    }
    final dossier = _dossier;
    return [
      _head(context),
      ..._above(),
      if (dossier == null)
        _error == null
            ? const LoadingRows(count: 5, leading: false)
            : LoadError(message: _problem, onRetry: _retry)
      else if (dossier.sections.isEmpty)
        _hasAreas
            ? const EmptyState(
                icon: Icons.auto_stories_outlined,
                title: 'Hier steht noch nichts.',
                message:
                    'Sobald in den freigegebenen Bereichen etwas geschrieben '
                    'ist, liest du es hier.',
              )
            : const EmptyState(
                icon: Icons.auto_stories_outlined,
                title: 'Gerade ist nichts zu lesen.',
                message:
                    'Die freigegebenen Szenen liegen zurzeit in der Ablage.',
              )
      else
        for (final section in dossier.sections) ..._section(context, section),
    ];
  }

  String get _problem => switch (_error) {
    ApiException(statusCode: 0) =>
      _hasScenes
          ? 'Keine Verbindung zum Server. Die Stoffmappe lässt sich nur online '
                'lesen.'
          : 'Keine Verbindung zum Server. Freigegebene Storys lassen sich nur '
                'online lesen.',
    final error => userMessage(error!),
  };

  Widget _head(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: StageSpace.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          WholeText(
            'Von ${_story.by} für dich freigegeben',
            style: StageText.button.copyWith(color: scheme.onSurface),
          ),
          const SizedBox(height: 2),
          WholeText(
            sharedPartsText(scenes: _story.scenes, areas: _story.access.areas),
            style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  List<Widget> _section(BuildContext context, DossierSection section) => [
    Padding(
      padding: const EdgeInsets.only(top: StageSpace.l, bottom: StageSpace.xs),
      child: Semantics(
        header: true,
        child: WholeText(
          section.title,
          style: StageText.detail.copyWith(
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ),
    ),
    for (final item in section.items) _Item(item),
    const SizedBox(height: StageSpace.l),
  ];
}

/// One entry of the story, set for reading.
class _Item extends StatelessWidget {
  const _Item(this.item);
  final DossierItem item;

  static const _body = TextStyle(fontSize: 16, height: 1.5);
  static const _lead = TextStyle(
    fontSize: 18,
    height: 1.45,
    fontWeight: FontWeight.w600,
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = TextStyle(color: scheme.onSurface);
    final quiet = TextStyle(color: scheme.onSurfaceVariant);
    return switch (item) {
      DossierHeading(:final text, :final note, :final level) => Padding(
        padding: EdgeInsets.only(top: level == 1 ? StageSpace.xl : 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: WholeText(
                text,
                style: (level == 1 ? StageText.section : StageText.rowStrong)
                    .merge(ink),
              ),
            ),
            if (note.isNotEmpty)
              WholeText(note, style: StageText.note.merge(quiet)),
          ],
        ),
      ),
      DossierText(:final text, :final lead) => Padding(
        padding: const EdgeInsets.only(top: StageSpace.s),
        child: WholeText(text, style: (lead ? _lead : _body).merge(ink)),
      ),
      DossierField(:final label, :final text) => Padding(
        padding: const EdgeInsets.only(top: StageSpace.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            WholeText(label, style: StageText.chip.merge(quiet)),
            WholeText(text, style: _body.merge(ink)),
          ],
        ),
      ),
      DossierPoint(:final mark, :final title, :final note, :final text) =>
        Padding(
          padding: const EdgeInsets.only(top: StageSpace.m),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: BorderDirectional(
                start: BorderSide(color: scheme.outlineVariant, width: 2),
              ),
            ),
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: StageSpace.m),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (mark.isNotEmpty)
                    WholeText(mark, style: StageText.chip.merge(quiet)),
                  if (title.isNotEmpty)
                    WholeText(title, style: StageText.rowStrong.merge(ink)),
                  if (note.isNotEmpty)
                    WholeText(note, style: StageText.note.merge(quiet)),
                  if (text.isNotEmpty) WholeText(text, style: _body.merge(ink)),
                ],
              ),
            ),
          ),
        ),
    };
  }
}

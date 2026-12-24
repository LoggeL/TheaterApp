import 'package:flutter/material.dart';

import '../../../../../core/app_controller.dart';
import '../../../../../data/api_client.dart';
import '../../../../../shared/feedback.dart';
import '../../../../../shared/widgets.dart';
import '../../../../scripts/data/story_sharing.dart';
import '../../../domain/story/story_dossier.dart';
import 'shared_dossier.dart';
import 'sharing_frame.dart';

/// What somebody shares of their story, to be read. It always comes from the
/// server and is gone with the page.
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
  late var _story = widget.story;
  StoryDossier? _dossier;
  Object? _error;
  bool _loading = false;

  /// The owner has taken it back, or their account is gone.
  bool _gone = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final text = await widget.controller.sharedStory(
        widget.story.productionId,
      );
      if (!mounted) return;
      setState(() {
        _story = text.story;
        _dossier = sharedDossier(text);
        _error = null;
        _gone = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _gone = error is ApiException && error.code == 'not_shared';
        if (_gone) _dossier = null;
        _error = error;
      });
      // What is still there can be read on.
      if (_dossier != null) showProblem(context, sharingProblem(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _retry() {
    setState(() => _error = null);
    _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_story.title),
      actions: [
        // Pages cannot be pulled with a mouse.
        IconButton(
          tooltip: 'Aktualisieren',
          onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    body: PageList(onRefresh: _load, children: _content(context)),
  );

  List<Widget> _content(BuildContext context) {
    if (_gone) {
      return [
        EmptyState(
          icon: Icons.lock_outline_rounded,
          title: 'Nicht mehr für dich freigegeben.',
          message: _story.by.isEmpty
              ? ''
              : 'Möchtest du weiterlesen, frag ${_story.by}.',
        ),
      ];
    }
    final dossier = _dossier;
    return [
      _head(context),
      if (dossier == null)
        _error == null
            ? const LoadingRows(count: 5, leading: false)
            : LoadError(message: _problem, onRetry: _retry)
      else if (dossier.sections.isEmpty)
        const EmptyState(
          icon: Icons.auto_stories_outlined,
          title: 'Hier steht noch nichts.',
          message:
              'Sobald in den freigegebenen Bereichen etwas geschrieben ist, '
              'liest du es hier.',
        )
      else
        for (final section in dossier.sections) ..._section(context, section),
    ];
  }

  String get _problem => switch (_error) {
    ApiException(statusCode: 0) =>
      'Keine Verbindung zum Server. Freigegebene Storys lassen sich nur '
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
            storyAreasText(_story.access.areas),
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

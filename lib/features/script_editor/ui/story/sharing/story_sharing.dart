import 'package:flutter/material.dart';

import '../../../../../core/app_controller.dart';
import '../../../../../shared/feedback.dart';
import '../../../../../shared/widgets.dart';
import '../../../../casting/domain/casting.dart' show normalizeName;
import '../../../domain/planning/scene_plan.dart' show sceneName;
import '../../../domain/planning/source_memo.dart';
import '../../../domain/script_source.dart';
import '../../../state/scene_sharing.dart';
import '../../planning/planning_parts.dart' show hasKeyboard;
import '../wishes/person_label.dart' show PersonFace;
import 'cast_picker.dart';
import 'more_page.dart';
import 'release_page.dart';
import 'scene_share_page.dart';
import 'sharable_scenes.dart';
import 'share_editor.dart';
import 'sharing_frame.dart';

/// Lets the owner of the story of [productionId] choose who else sees which
/// parts of it: a sheet on phones, a dialog on wider windows. Everything goes
/// to the server at once. With [scenes] single scenes of the script can be
/// shared as well. Completes when it is closed.
Future<void> showStorySharing(
  BuildContext context,
  AppController controller, {
  required String productionId,
  required String title,
  SceneSharing? scenes,
}) => openSharing(
  context,
  _StorySharing(
    controller: controller,
    productionId: productionId,
    title: title,
    scenes: scenes,
  ),
);

/// The same for a single scene: who reads it.
Future<void> showSceneSharing(
  BuildContext context,
  AppController controller, {
  required SceneSharing scenes,
  required String sceneId,
}) async {
  var saved = false;
  await openSharing(
    context,
    _SceneSharing(
      controller: controller,
      scenes: scenes,
      sceneId: sceneId,
      onSaved: () => saved = true,
    ),
  );
  if (saved && context.mounted) showDone(context, 'Freigabe gespeichert.');
}

Widget _faceOf(AppController controller, StoryReader person) => PersonFace(
  name: person.name,
  member: controller.memberById(person.id),
  controller: controller,
  radius: 22,
);

class _SceneSharing extends StatefulWidget {
  const _SceneSharing({
    required this.controller,
    required this.scenes,
    required this.sceneId,
    required this.onSaved,
  });
  final AppController controller;
  final SceneSharing scenes;
  final String sceneId;
  final VoidCallback onSaved;

  @override
  State<_SceneSharing> createState() => _SceneSharingState();
}

class _SceneSharingState extends State<_SceneSharing> {
  StoryShares? _shares;
  Object? _error;

  SourceScene? get _scene => widget.scenes.editor.source.scenes
      .where((scene) => scene.id == widget.sceneId)
      .firstOrNull;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_error != null) setState(() => _error = null);
    try {
      final shares = await widget.scenes.load();
      if (mounted) setState(() => _shares = shares);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scene = _scene, shares = _shares;
    if (shares == null || scene == null) {
      return SharingFrame(
        title: 'Szene freigeben',
        subtitle: scene == null ? null : sceneName(scene),
        child: ListView(
          padding: SharingFrame.inset.copyWith(bottom: StageSpace.xl),
          children: [
            if (scene == null)
              const EmptyRow('Diese Szene gibt es nicht mehr.')
            else if (_error case final error?)
              LoadError(message: sharingProblem(error), onRetry: _load)
            else
              const LoadingRows(count: 3),
          ],
        ),
      );
    }
    return SceneSharePage(
      scene: scene,
      scenes: SharableScenes.of(widget.scenes.editor.source),
      shares: shares,
      unpublished: widget.scenes.editor.hasUnpublished,
      send: (people) async {
        await widget.scenes.share(people);
        widget.onSaved();
        if (context.mounted) Navigator.pop(context);
      },
      release: () async {
        final shares = await widget.scenes.release([scene.id]);
        if (mounted) setState(() => _shares = shares);
      },
      onRefused: (_) => _load(),
    );
  }
}

class _StorySharing extends StatefulWidget {
  const _StorySharing({
    required this.controller,
    required this.productionId,
    required this.title,
    required this.scenes,
  });
  final AppController controller;
  final String productionId, title;

  /// Null at a server that only shares areas of the story.
  final SceneSharing? scenes;

  @override
  State<_StorySharing> createState() => _StorySharingState();
}

/// What is in front of the shares.
enum _Step { person, actors, release, more }

class _StorySharingState extends State<_StorySharing> {
  StoryShares? _shares;
  Object? _error;

  /// Looking for somebody new or for actors, or choosing what to release.
  _Step? _step;

  /// Whose share is open.
  int? _personId;

  /// What was just done, or could not be.
  ({String text, bool failed})? _note;

  final _memo = SourceMemo(SharableScenes.of, cards: true);

  /// The scenes there are to share; null when only areas of the story are.
  SharableScenes? get _scenes => switch (widget.scenes) {
    final sharing? => _memo.of(sharing.editor.source),
    null => null,
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_error != null) setState(() => _error = null);
    try {
      final shares = switch (widget.scenes) {
        final sharing? => await sharing.load(),
        null => await widget.controller.storyShares(widget.productionId),
      };
      if (mounted) setState(() => _shares = shares);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _send(StoryReader person, StoryShare share) async {
    final shares = switch (widget.scenes) {
      final sharing? => await sharing.share({person.id: share}),
      null => await widget.controller.shareStory(
        widget.productionId,
        personId: person.id,
        areas: share.areas,
        writes: share.writes,
      ),
    };
    _done(
      shares,
      !share.isEmpty
          ? 'Freigabe für ${person.name} gespeichert.'
          : widget.scenes == null
          ? '${person.name} sieht nichts mehr von der Story.'
          : '${person.name} sieht nichts mehr davon.',
    );
  }

  Future<void> _sendActors(Map<int, StoryShare> people) async {
    final shares = await widget.scenes!.share(people);
    _done(
      shares,
      people.length == 1
          ? 'Szenen für 1 Person freigegeben.'
          : 'Szenen für ${people.length} Personen freigegeben.',
    );
  }

  Future<void> _release(Set<String> scenes) async {
    final shares = await widget.scenes!.release(scenes);
    _done(
      shares,
      scenes.length == 1
          ? 'Neuer Stand für 1 Szene freigegeben.'
          : 'Neuer Stand für ${scenes.length} Szenen freigegeben.',
    );
  }

  Future<void> _openCopy(bool open) async {
    final shares = await widget.scenes!.openCopy(open);
    if (mounted) setState(() => _shares = shares);
  }

  /// Back to the overview, which says so.
  void _done(StoryShares shares, String text) {
    if (!mounted) return;
    setState(() {
      _shares = shares;
      _personId = null;
      _step = null;
      _note = (text: text, failed: false);
    });
  }

  /// Looks what has changed; whoever is no longer there cannot stay open.
  Future<void> _refused(String message) async {
    await _load();
    final open = _personId;
    if (!mounted || open == null) return;
    if (_shares?.people.any((p) => p.id == open) ?? true) return;
    setState(() {
      _personId = null;
      _note = (text: message, failed: true);
    });
  }

  void _open(StoryReader person) => setState(() {
    _step = null;
    _personId = person.id;
    _note = null;
  });

  void _go(_Step? step) => setState(() {
    _step = step;
    _note = null;
  });

  @override
  Widget build(BuildContext context) {
    final shares = _shares, scenes = _scenes;
    if (shares == null) return _overview(null, scenes);
    final person = shares.people.where((p) => p.id == _personId).firstOrNull;
    if (person != null) {
      final production = widget.controller.productionById(widget.productionId);
      final isOpen = shares.copyIsOpen;
      return ShareEditor(
        key: ValueKey('share-editor-${person.id}'),
        person: person,
        saved: shares.of(person.id),
        scenes: scenes,
        shares: shares,
        // A server up to 0.22 does not say, and up to 0.21.0 only keeps plays
        // secret that were created here.
        isSecret: isOpen == null
            ? production != null &&
                  (production.scriptSecret || production.scriptDraft)
            : !isOpen && !shares.isPublished,
        isPrivate: isOpen == false && shares.isPublished,
        send: (share) => _send(person, share),
        onRefused: _refused,
        onClose: () => setState(() => _personId = null),
      );
    }
    return switch (_step) {
      _Step.person => _PersonSearch(
        people: shares.others.toList(),
        face: _face,
        onPicked: _open,
        onClose: () => _go(null),
      ),
      _Step.actors when scenes != null => CastPicker(
        people: shares.others.toList(),
        scenes: scenes,
        shares: shares,
        face: _face,
        send: _sendActors,
        onRefused: _refused,
        onClose: () => _go(null),
      ),
      _Step.release when scenes != null => ReleasePage(
        scenes: _releasable(shares, scenes),
        shares: shares,
        send: _release,
        onRefused: _refused,
        onClose: () => _go(null),
      ),
      _Step.more when scenes != null && shares.isPublished => MorePage(
        shares: shares,
        open: _openCopy,
        onRefused: _refused,
        onClose: () => _go(null),
      ),
      _ => _overview(shares, scenes),
    };
  }

  Widget _face(StoryReader person) => _faceOf(widget.controller, person);

  /// The shared scenes that may read differently by now. After the play was
  /// published nobody knows of one of them in particular.
  List<SourceScene> _releasable(StoryShares shares, SharableScenes scenes) => [
    for (final scene in scenes.scenes)
      if (shares.scenes.contains(scene.id) &&
          (shares.stands[scene.id]?.changed ??
              widget.scenes!.editor.hasUnpublished))
        scene,
  ];

  /// Whose it is, and who sees it.
  String _about(StoryShares? shares, SharableScenes? scenes) =>
      switch (shares?.copyIsOpen) {
        _ when scenes == null =>
          'Diese Story gehört dir. In der App sieht sie sonst niemand, '
              'auch kein Admin, außer du gibst hier etwas frei.',
        true =>
          'Am Text schreiben alle mit, die Drehbücher bearbeiten dürfen. '
              'Deine Story sieht nur, wem du sie hier freigibst.',
        false when shares!.isPublished =>
          'Veröffentlichtes lesen alle. Was du seitdem schreibst, sieht in '
              'der App sonst niemand, auch kein Admin, außer du gibst es frei.',
        _ =>
          'Was du hier schreibst, gehört dir. In der App sieht es sonst '
              'niemand, auch kein Admin, außer du gibst Szenen oder '
              'Teile der Story frei.',
      };

  Widget _overview(StoryShares? shares, SharableScenes? scenes) {
    return SharingFrame(
      title: scenes == null ? 'Story freigeben' : 'Freigeben',
      subtitle: widget.title,
      child: ListView(
        padding: SharingFrame.inset.copyWith(bottom: StageSpace.xl),
        children: [
          WholeText(
            _about(shares, scenes),
            style: const TextStyle(fontSize: 15, height: 1.4),
          ),
          const SizedBox(height: StageSpace.l),
          if (_note case final note?) ...[
            Semantics(
              liveRegion: true,
              child: NoticeBar(
                note.text,
                key: const ValueKey('share-note'),
                icon: note.failed
                    ? Icons.error_outline_rounded
                    : Icons.check_rounded,
                tone: note.failed ? NoticeTone.error : NoticeTone.neutral,
              ),
            ),
            const SizedBox(height: StageSpace.l),
          ],
          if (shares != null) ...[
            if (scenes != null) ..._stands(shares, scenes),
            if (shares.readers.isEmpty)
              const EmptyRow('Noch für niemanden freigegeben.'),
            if (scenes == null)
              RowSheet(
                children: [
                  for (final person in shares.readers)
                    _reader(person, shares.of(person.id)),
                  if (shares.others.isNotEmpty) _add(),
                ],
              )
            else ...[
              for (final mode in ShareMode.values)
                if (shares.readersAs(mode) case final readers
                    when readers.isNotEmpty) ...[
                  SectionHead(mode.plural, top: StageSpace.l),
                  RowSheet(
                    children: [
                      for (final person in readers)
                        _reader(person, shares.of(person.id), scenes),
                    ],
                  ),
                ],
              if (shares.others.isNotEmpty) ...[
                const SizedBox(height: StageSpace.l),
                RowSheet(
                  children: [
                    SheetRow(
                      key: const ValueKey('share-add-actors'),
                      icon: Icons.theater_comedy_outlined,
                      title: 'Schauspieler hinzufügen',
                      subtitle:
                          'Mehrere auf einmal, mit den Szenen ihrer Rolle',
                      onTap: () => _go(_Step.actors),
                    ),
                    _add(),
                  ],
                ),
              ],
            ],
            if (shares.people.isEmpty)
              const PageNote('Außer dir hat noch niemand Zugang zur App.'),
            if (scenes != null && shares.isPublished) ...[
              const SizedBox(height: StageSpace.l),
              RowSheet(
                children: [
                  SheetRow(
                    key: const ValueKey('share-more'),
                    icon: Icons.more_horiz_rounded,
                    title: 'Mehr',
                    onTap: () => _go(_Step.more),
                  ),
                ],
              ),
            ],
          ] else if (_error case final error?)
            LoadError(message: sharingProblem(error), onRetry: _load)
          else
            const LoadingRows(count: 3),
        ],
      ),
    );
  }

  Widget _add() => SheetRow(
    key: const ValueKey('share-add'),
    icon: Icons.person_add_outlined,
    title: 'Person hinzufügen',
    subtitle: widget.scenes == null
        ? null
        : 'Als Reviewer, Co-Autor oder Schauspieler',
    onTap: () => _go(_Step.person),
  );

  /// Whether the readers have what is written now, and the way to give it to
  /// them.
  List<Widget> _stands(StoryShares shares, SharableScenes scenes) {
    final open = _releasable(shares, scenes);
    if (open.isEmpty) return const [];
    final changed = open.where((s) => shares.stands[s.id] != null).length;
    return [
      NoticeBar(
        switch (changed) {
          0 => 'Freigegebene Szenen liest man gerade wie veröffentlicht.',
          1 => 'Eine freigegebene Szene hat sich geändert.',
          _ => '$changed freigegebene Szenen haben sich geändert.',
        },
        key: const ValueKey('share-changed'),
        detail: changed == 0
            ? 'Was du seitdem geändert hast, sieht noch niemand.'
            : 'Gelesen wird noch der alte Stand.',
        icon: Icons.history_edu_outlined,
      ),
      const SizedBox(height: StageSpace.s),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton(
          key: const ValueKey('share-release'),
          onPressed: () => _go(_Step.release),
          child: const Text('Neuen Stand freigeben'),
        ),
      ),
      const SizedBox(height: StageSpace.l),
    ];
  }

  Widget _reader(
    StoryReader person,
    StoryShare share, [
    SharableScenes? scenes,
  ]) {
    // Without the right to edit scripts they only read, whatever was meant.
    final writes = share.writes && person.editor;
    final parts = sharedPartsText(
      scenes: scenes?.count(share.scenes) ?? 0,
      areas: share.areas,
    );
    return SheetRow(
      key: ValueKey('share-${person.id}'),
      leading: _face(person),
      title: person.name,
      subtitle: scenes == null
          ? '${writes ? 'Co-Autor' : 'Liest'} · $parts'
          : share.writes
          ? '${writes ? 'Ganzer Text' : 'Darf nicht mehr mitschreiben'} · $parts'
          : parts.isEmpty
          ? 'Die Szenen liegen in der Ablage'
          : parts,
      onTap: () => _open(person),
    );
  }
}

/// Everybody the story is not shared with yet.
class _PersonSearch extends StatefulWidget {
  const _PersonSearch({
    required this.people,
    required this.face,
    required this.onPicked,
    required this.onClose,
  });
  final List<StoryReader> people;
  final Widget Function(StoryReader person) face;
  final ValueChanged<StoryReader> onPicked;
  final VoidCallback onClose;

  @override
  State<_PersonSearch> createState() => _PersonSearchState();
}

class _PersonSearchState extends State<_PersonSearch> {
  final _search = TextEditingController();
  late List<StoryReader> _found = widget.people;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _find(String query) {
    final words = normalizeName(query).split(' ');
    setState(
      () => _found = [
        for (final person in widget.people)
          if (words.every(normalizeName(person.name).contains)) person,
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) widget.onClose();
    },
    child: SharingFrame(
      title: 'Person hinzufügen',
      onBack: widget.onClose,
      header: SearchField(
        controller: _search,
        hint: StageText.isLarge(context) ? 'Suchen' : 'Name suchen',
        autofocus: hasKeyboard,
        onChanged: _find,
      ),
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          if (_found.isEmpty)
            const SliverPadding(
              padding: SharingFrame.inset,
              sliver: SliverToBoxAdapter(child: EmptyRow('Niemand gefunden.')),
            ),
          SliverRowSheet.builder(
            padding: SharingFrame.inset.copyWith(bottom: StageSpace.xl),
            itemCount: _found.length,
            itemBuilder: (_, i) => SheetRow(
              key: ValueKey('share-person-${_found[i].id}'),
              leading: widget.face(_found[i]),
              title: _found[i].name,
              subtitle: _found[i].editor
                  ? 'Kann lesen oder mitschreiben'
                  : 'Kann nur lesen',
              onTap: () => widget.onPicked(_found[i]),
            ),
          ),
        ],
      ),
    ),
  );
}

import 'package:flutter/material.dart';

import '../../../../../core/app_controller.dart';
import '../../../../../shared/widgets.dart';
import '../../../../../shared/widgets/one_line_segmented_button.dart';
import '../../../domain/free/free_text.dart' show isFree, sceneBeginnings;
import '../../../domain/planning/scene_plan.dart' show sceneName;
import '../../../domain/script_editor.dart';
import '../../../domain/script_source.dart';
import '../../../state/scene_sharing.dart';
import '../wishes/person_label.dart' show PersonFace;
import 'reviewer_picker.dart';
import 'shared_scenes_view.dart' show standText;
import 'sharing_frame.dart';

/// Lets the owner of a play choose who reads its scenes: a sheet on phones, a
/// dialog on wider windows. Everything goes to the server at once. Completes
/// when it is closed. [sceneId] is chosen from the start. A scene that is
/// written freely has to be put in order first: [onOpen] leads there.
Future<void> showSharing(
  BuildContext context,
  AppController controller, {
  required SceneSharing sharing,
  required String title,
  String? sceneId,
  ValueChanged<String>? onOpen,
}) => openSharing(
  context,
  _ShareScenes(
    controller: controller,
    sharing: sharing,
    title: title,
    sceneId: sceneId,
    onOpen: onOpen,
  ),
);

class _ShareScenes extends StatefulWidget {
  const _ShareScenes({
    required this.controller,
    required this.sharing,
    required this.title,
    required this.sceneId,
    required this.onOpen,
  });
  final AppController controller;
  final SceneSharing sharing;
  final String title;
  final String? sceneId;
  final ValueChanged<String>? onOpen;

  @override
  State<_ShareScenes> createState() => _ShareScenesState();
}

class _ShareScenesState extends State<_ShareScenes> with SharingPage {
  StoryShares? _shares;
  Object? _failed;

  /// All there is to choose from; what lies aside only as long as somebody
  /// would read it again once it is back.
  List<SourceScene> _scenes = const [];

  /// What the owner knows those without a title by; nobody else is shown it.
  Map<String, String> _begins = const {};
  String _nameOf(SourceScene scene) =>
      [sceneName(scene), ?_begins[scene.id]].join(' · ');
  late final _chosen = <String>{?widget.sceneId};

  /// Who is to read the chosen ones; until that is picked, whoever does now.
  SceneReaders? _picked;
  final _first = GlobalKey();

  /// What was just done.
  String? _done;
  bool _adding = false;

  /// Everybody reads the edition of a play that was published.
  bool get _isPublished => !widget.sharing.editor.isDraft;

  /// Whether [id] is part of the current published edition.
  bool _isScenePublished(String id) =>
      _shares?.scenes[id]?.published ??
      widget.sharing.editor.publishedSceneIds?.contains(id) ??
      _isPublished;

  @override
  void initState() {
    super.initState();
    _load().whenComplete(_showFirst);
  }

  /// Leads to the scene it was opened for.
  void _showFirst() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_first.currentContext case final row? when row.mounted) {
      Scrollable.ensureVisible(row, alignment: .3);
    }
  });

  Future<void> _load() async {
    if (_failed != null) setState(() => _failed = null);
    try {
      final shares = await widget.sharing.load();
      if (mounted) setState(() => _show(shares));
    } catch (error) {
      if (mounted) setState(() => _failed = error);
    }
  }

  void _show(StoryShares shares) {
    final source = widget.sharing.editor.source;
    _shares = shares;
    _begins = sceneBeginnings(source);
    _scenes = [
      for (final scene in source.scenes)
        if (!scene.parked || shares.scenes.containsKey(scene.id)) scene,
    ];
    final there = {for (final scene in _choosable) scene.id};
    _chosen.removeWhere((id) => !there.contains(id));
  }

  /// What is written freely has no lines to read yet. What was shared before
  /// can still be taken back.
  Iterable<SourceScene> get _choosable =>
      _scenes.where((s) => !isFree(s) || _shares!.scenes.containsKey(s.id));

  /// The server knows better by now what there is.
  @override
  void refused(String message) => _load();

  void _choose(Iterable<String> ids, bool on) => setState(() {
    on ? _chosen.addAll(ids) : _chosen.removeAll(ids);
    if (_chosen.isEmpty) _picked = null;
    _done = null;
  });

  /// Whether its readers see something else than what is written now.
  bool _isBehind(SourceScene scene) => switch (_shares!.scenes[scene.id]) {
    _ when scene.parked || isFree(scene) => false,
    null => false,
    final shared =>
      shared.changed ||
          shared.at == null &&
              (shared.published == false ||
                  shared.published == null &&
                      widget.sharing.editor.hasUnpublished),
  };

  /// Who reads all the chosen scenes now, if that is the same for them.
  SceneReaders? get _common {
    final readers = {for (final id in _chosen) _shares!.readersOf(id)};
    return readers.length == 1 ? readers.single : null;
  }

  Future<void> _save(SceneReaders readers) => run(() async {
    final chosen = [
      for (final scene in _scenes)
        if (_chosen.contains(scene.id)) scene,
    ];
    final same = _common == readers;
    // The page has just said that they read what is written now. So whoever
    // gets a scene anew does, even if it changed since this page asked.
    final anew = {
      if (readers != SceneReaders.author)
        for (final scene in chosen)
          if (same
              ? _isBehind(scene)
              : !scene.parked &&
                    !isFree(scene) &&
                    _shares!.scenes.containsKey(scene.id))
            scene.id,
    };
    final shares = await widget.sharing.share({
      for (final scene in chosen) scene.id: readers,
    }, release: anew);
    if (!mounted) return;
    final count = Fmt.count(
      same ? anew.length : chosen.length,
      'Szene',
      'Szenen',
    );
    setState(() {
      _show(shares);
      _chosen.clear();
      _picked = null;
      _done = switch (readers) {
        SceneReaders.author => '$count zurückgenommen.',
        _ when same => 'Neuer Stand für $count freigegeben.',
        SceneReaders.review => '$count für Reviewer freigegeben.',
        SceneReaders.all => '$count für das Ensemble freigegeben.',
      };
    });
  });

  Future<void> _remove(StoryPerson person) => run(() async {
    final shares = await widget.sharing.review({person.id: false});
    if (!mounted) return;
    setState(() {
      _show(shares);
      _done = '${person.name} ist nicht mehr Reviewer.';
    });
  });

  Future<void> _add(List<StoryPerson> people) async {
    final shares = await widget.sharing.review({
      for (final person in people) person.id: true,
    });
    if (!mounted) return;
    setState(() {
      _show(shares);
      _adding = false;
      _done = [
        '${Fmt.listed([for (final person in people) person.name])} '
            '${people.length == 1 ? 'ist' : 'sind'} jetzt Reviewer.',
        if (shares.scenes.isEmpty) 'Wähle noch Szenen dafür aus.',
      ].join(' ');
    });
  }

  @override
  Widget build(BuildContext context) {
    final shares = _shares;
    if (shares != null && _adding) {
      return ReviewerPicker(
        people: shares.others,
        face: _face,
        send: _add,
        onRefused: (_) => _load(),
        onClose: () => setState(() => _adding = false),
      );
    }
    return PopScope(
      canPop: !busy,
      child: SharingFrame(
        title: 'Freigeben',
        subtitle: widget.title,
        footer: shares == null
            ? null
            : _chosen.isNotEmpty
            ? _choice(context, shares)
            : _doneNote(),
        child: ListView(
          controller: scroll,
          padding: SharingFrame.inset.copyWith(bottom: StageSpace.xl),
          children: [
            ...problem(),
            const WholeText(
              'Reviewer lesen und können etwas anmerken, das Ensemble (alle '
              'in der App) liest nur. Notizen, Figuren und Stoff siehst '
              'immer nur du.',
              style: TextStyle(fontSize: 15, height: 1.4),
            ),
            const SizedBox(height: StageSpace.l),
            if (shares != null) ...[
              ..._behind(shares),
              _sceneList(context, shares),
              const SectionHead('Reviewer'),
              _reviewers(shares),
            ] else if (_failed case final error?)
              LoadError(message: sharingProblem(error), onRetry: _load)
            else
              const LoadingRows(count: 5, leading: false),
          ],
        ),
      ),
    );
  }

  Widget _face(StoryPerson person) => PersonFace(
    name: person.name,
    member: widget.controller.memberById(person.id),
    controller: widget.controller,
    radius: 22,
  );

  // --------------------------------------------------------------- Scenes

  /// Whether readers have what is written now, and the way to those scenes.
  List<Widget> _behind(StoryShares shares) {
    final behind = [
      for (final scene in _scenes)
        if (_isBehind(scene)) scene.id,
    ];
    if (behind.isEmpty) return const [];
    final changed = behind.where((id) => shares.scenes[id]!.changed).length;
    final withoutStand = behind
        .where(
          (id) =>
              !shares.scenes[id]!.changed &&
              shares.scenes[id]!.at == null &&
              shares.scenes[id]!.published == false,
        )
        .length;
    return [
      NoticeBar(
        switch ((changed, withoutStand)) {
          (0, 0) => 'Freigegebene Szenen liest man gerade wie veröffentlicht.',
          (0, 1) => 'Eine freigegebene Szene hat noch keinen Stand.',
          (0, final count) => '$count freigegebene Szenen haben noch keinen Stand.',
          (1, 0) => 'Eine freigegebene Szene hat sich geändert.',
          (final count, 0) => '$count freigegebene Szenen haben sich geändert.',
          _ =>
            '${behind.length} freigegebene Szenen haben noch nicht den '
                'aktuellen Stand.',
        },
        key: const ValueKey('share-changed'),
        icon: Icons.history_edu_outlined,
        actionLabel: 'Auswählen',
        onAction: busy
            ? null
            : () {
                _chosen.clear();
                _choose(behind, true);
              },
      ),
      const SizedBox(height: StageSpace.l),
    ];
  }

  Widget _sceneList(BuildContext context, StoryShares shares) {
    if (_scenes.isEmpty) {
      return const EmptyRow('Noch keine Szene, die du freigeben kannst.');
    }
    final choosable = [for (final scene in _choosable) scene.id];
    final all = _chosen.length == choosable.length;
    return RowSheet(
      children: [
        if (choosable.length > 1)
          SheetRow(
            key: const ValueKey('share-scenes-all'),
            leading: _Tick(_chosen.isEmpty ? false : (all ? true : null)),
            title: 'Alle Szenen',
            titleStyle: StageText.rowStrong,
            trailing: const SizedBox.shrink(),
            checked: all,
            onTap: busy ? null : () => _choose(choosable, !all),
          ),
        for (final scene in _scenes)
          KeyedSubtree(
            key: scene.id == widget.sceneId ? _first : null,
            child: _scene(context, scene, shares),
          ),
      ],
    );
  }

  Widget _scene(BuildContext context, SourceScene scene, StoryShares shares) {
    final scheme = Theme.of(context).colorScheme;
    final free = isFree(scene);
    if (free && !shares.scenes.containsKey(scene.id)) {
      final open = widget.onOpen;
      return SheetRow(
        key: ValueKey('share-scene-${scene.id}'),
        leading: Icon(Icons.edit_note_rounded, color: scheme.onSurfaceVariant),
        title: _nameOf(scene),
        subtitle:
            'Frei geschrieben, nicht dabei. Erst gliedern, dann freigeben',
        trailing: open == null
            ? const SizedBox.shrink()
            : Text(
                'Zur Szene',
                textAlign: TextAlign.end,
                style: StageText.chip.copyWith(color: scheme.primary),
              ),
        stackTrailing: true,
        onTap: busy || open == null
            ? null
            : () {
                Navigator.pop(context);
                open(scene.id);
              },
      );
    }
    final chosen = _chosen.contains(scene.id);
    final readers = shares.readersOf(scene.id);
    return SheetRow(
      key: ValueKey('share-scene-${scene.id}'),
      leading: _Tick(chosen),
      title: _nameOf(scene),
      subtitle: switch (shares.scenes[scene.id]) {
        null => null,
        _ when scene.parked => 'Liegt in der Ablage, gerade liest sie niemand',
        final shared => [
          shared.at == null && !_isScenePublished(scene.id)
              ? 'Noch kein Stand freigegeben'
              : standText(shared.at),
          if (free)
            'der freie Text ist nicht dabei'
          else if (shared.changed)
            'seitdem geändert',
        ].join(', '),
      },
      trailing: Text(
        readers.label,
        textAlign: TextAlign.end,
        style: readers == SceneReaders.author
            ? StageText.note.copyWith(color: scheme.onSurfaceVariant)
            : StageText.chip.copyWith(color: scheme.primary),
      ),
      stackTrailing: true,
      checked: chosen,
      onTap: busy ? null : () => _choose([scene.id], !chosen),
    );
  }

  // ------------------------------------------------------------ The choice

  Widget _choice(BuildContext context, StoryShares shares) {
    final common = _common, readers = _picked ?? common;
    final behind = _scenes.any((s) => _chosen.contains(s.id) && _isBehind(s));
    final anew = behind && readers != SceneReaders.author;
    final can = !busy && readers != null && (readers != common || anew);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .55,
      ),
      child: SingleChildScrollView(
        child: BottomActionBar(
          above: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OneLineSegmentedButton<SceneReaders>(
                segments: [
                  for (final readers in SceneReaders.values)
                    ButtonSegment(
                      value: readers,
                      label: Text(
                        readers.label,
                        key: ValueKey('share-to-${readers.name}'),
                      ),
                    ),
                ],
                showSelectedIcon: false,
                selected: {?readers},
                emptySelectionAllowed: readers == null,
                onSelectionChanged: busy
                    ? null
                    : (chosen) => setState(() {
                        _picked = chosen.single;
                        error = null;
                      }),
              ),
              const SizedBox(height: StageSpace.m),
              Semantics(
                liveRegion: true,
                child: WholeText(
                  _effect(shares, readers, changes: can),
                  key: const ValueKey('share-effect'),
                  style: const TextStyle(fontSize: 15, height: 1.35),
                ),
              ),
            ],
          ),
          message: busy
              ? 'Wird gespeichert …'
              : error != null
              ? 'Nicht gespeichert'
              : '${Fmt.count(_chosen.length, 'Szene', 'Szenen')} gewählt',
          action: FilledButton(
            key: const ValueKey('share-save'),
            onPressed: can ? () => _save(readers) : null,
            child: Text(
              readers == SceneReaders.author
                  ? 'Zurücknehmen'
                  : anew && readers != null && readers == common
                  ? 'Neuen Stand freigeben'
                  : 'Freigeben',
            ),
          ),
        ),
      ),
    );
  }

  /// Who reads which text of the chosen scenes afterwards, or if nothing
  /// [changes] does so now.
  String _effect(
    StoryShares shares,
    SceneReaders? readers, {
    required bool changes,
  }) {
    final nobody = shares.reviewers.isEmpty;
    final aside = _scenes
        .where((s) => _chosen.contains(s.id))
        .every((s) => s.parked);
    // They have no other text to read than they had when last in order.
    if (readers != null &&
        readers != SceneReaders.author &&
        _scenes.any((s) => _chosen.contains(s.id) && isFree(s))) {
      return _chosen.length == 1
          ? 'Man liest den letzten gegliederten Stand, bis du die Szene '
                'gliederst und neu freigibst.'
          : 'Von frei geschriebenen Szenen liest man den letzten gegliederten '
                'Stand, von den anderen den Text von jetzt.';
    }
    final allChosenPublished =
        _chosen.isNotEmpty && _chosen.every(_isScenePublished);
    final anyChosenPublished = _chosen.any(_isScenePublished);
    return switch (readers) {
      null => 'Bisher verschieden freigegeben. Wer soll sie lesen?',
      != SceneReaders.author when aside =>
        'Was in der Ablage liegt, liest gerade niemand.',
      SceneReaders.author when allChosenPublished =>
        'Alle lesen${changes ? ' dann' : ''} nur die veröffentlichte Ausgabe.',
      SceneReaders.author when anyChosenPublished =>
        'Veröffentlichte Szenen lesen alle${changes ? ' dann' : ''} in der '
            'veröffentlichten Ausgabe, die übrigen siehst nur du.',
      SceneReaders.author =>
        changes ? 'Dann siehst nur noch du sie.' : 'Bisher siehst nur du sie.',
      SceneReaders.review when nobody =>
        'Noch hast du keine Reviewer. Wen du unten hinzufügst, liest den Text '
            'von jetzt.',
      SceneReaders.review =>
        changes
            ? 'Deine Reviewer lesen dann den Text von jetzt, sonst niemand.'
            : 'Deine Reviewer lesen sie so, wie sie jetzt dastehen.',
      SceneReaders.all =>
        changes
            ? 'Alle in der App lesen dann den Text von jetzt.'
            : 'Alle in der App lesen sie so, wie sie jetzt dastehen.',
    };
  }

  Widget? _doneNote() => switch (_done) {
    null => null,
    final done => SafeArea(
      top: false,
      minimum: const EdgeInsets.all(StageSpace.l),
      child: Semantics(
        liveRegion: true,
        child: NoticeBar(
          done,
          key: const ValueKey('share-done'),
          icon: Icons.check_rounded,
          tone: NoticeTone.neutral,
        ),
      ),
    ),
  };

  // ------------------------------------------------------------- Reviewers

  Widget _reviewers(StoryShares shares) => shares.people.isEmpty
      ? const EmptyRow('Außer dir hat noch niemand Zugang zur App.')
      : RowSheet(
          children: [
            for (final person in shares.reviewers)
              SheetRow(
                key: ValueKey('reviewer-${person.id}'),
                leading: _face(person),
                title: person.name,
                trailing: IconButton(
                  key: ValueKey('reviewer-remove-${person.id}'),
                  tooltip: '${person.name} als Reviewer entfernen',
                  onPressed: busy ? null : () => _remove(person),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ),
            if (shares.others.isNotEmpty)
              SheetRow(
                key: const ValueKey('reviewer-add'),
                icon: Icons.person_add_outlined,
                title: 'Reviewer hinzufügen',
                onTap: busy
                    ? null
                    : () => setState(() {
                        _adding = true;
                        _done = null;
                      }),
              ),
          ],
        );
}

/// The box in front of a scene; null for some of them.
class _Tick extends StatelessWidget {
  const _Tick(this.on);
  final bool? on;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Icon(switch (on) {
      true => Icons.check_box_rounded,
      false => Icons.check_box_outline_blank_rounded,
      null => Icons.indeterminate_check_box_rounded,
    }, color: on == false ? scheme.onSurfaceVariant : scheme.primary);
  }
}

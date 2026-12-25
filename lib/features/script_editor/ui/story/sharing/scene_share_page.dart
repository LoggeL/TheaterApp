import 'package:flutter/material.dart';

import '../../../../../shared/widgets.dart';
import '../../../../scripts/data/story_sharing.dart';
import '../../../domain/planning/scene_plan.dart' show sceneName;
import '../../../domain/script_source.dart';
import 'shared_scenes_view.dart' show standText;
import 'sharable_scenes.dart';
import 'sharing_frame.dart';

/// Who reads one [scene]: a switch for everybody. Whoever is new reads it as
/// an actor. Nothing is sent before „Speichern“.
class SceneSharePage extends StatefulWidget {
  const SceneSharePage({
    super.key,
    required this.scene,
    required this.scenes,
    required this.shares,
    this.unpublished = false,
    required this.send,
    required this.release,
    required this.onRefused,
  });
  final SourceScene scene;
  final SharableScenes scenes;
  final StoryShares shares;

  /// Something was changed since the play was published.
  final bool unpublished;
  final Future<void> Function(Map<int, StoryShare> people) send;

  /// Lets everybody read the scene as it is now.
  final Future<void> Function() release;
  final void Function(String message) onRefused;

  @override
  State<SceneSharePage> createState() => _SceneSharePageState();
}

class _SceneSharePageState extends State<SceneSharePage> with SharingPage {
  /// What is to be different for whom.
  final _changes = <int, bool>{};

  /// Those with nothing to do with the scene are many.
  bool _all = false;

  StoryShares get _shares => widget.shares;
  String get _id => widget.scene.id;

  bool _reads(StoryReader person) => _shares.of(person.id).scenes.contains(_id);
  bool _wanted(StoryReader person) => _changes[person.id] ?? _reads(person);
  List<StoryReader> get _changed => [
    for (final person in _shares.people)
      if (_wanted(person) != _reads(person)) person,
  ];

  @override
  void refused(String message) => widget.onRefused(message);

  StoryShare _with(StoryReader person) {
    final before = _shares.of(person.id);
    // Without those that are gone.
    final scenes = before.scenes.intersection({
      ...widget.scenes.ids,
      ...widget.scenes.aside,
    });
    return (before.isEmpty ? const StoryShare(mode: ShareMode.cast) : before)
        .copyWith(
          scenes: _wanted(person)
              ? {...scenes, _id}
              : ({...scenes}..remove(_id)),
        );
  }

  void _save() => run(
    () =>
        widget.send({for (final person in _changed) person.id: _with(person)}),
  );

  void _leave() =>
      leave(() => Navigator.pop(context), written: _changed.isNotEmpty);

  @override
  Widget build(BuildContext context) {
    final readers = [
      for (final person in _shares.readers)
        if (_shares.of(person.id).mode.hasScenes) person,
    ];
    final inScene = [
      for (final person in _shares.others)
        if (widget.scenes.scenesWithAny(person.plays).contains(_id)) person,
    ];
    final rest = [
      for (final person in _shares.others)
        if (!inScene.contains(person)) person,
    ];
    final writers = _shares.readersAs(ShareMode.write);
    final changed = _changed;
    return PopScope(
      canPop: changed.isEmpty && !busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: SharingFrame(
        title: 'Szene freigeben',
        subtitle: sceneName(widget.scene),
        footer: BottomActionBar(
          message: busy
              ? 'Wird gespeichert …'
              : error != null
              ? 'Nicht gespeichert'
              : switch (_shares.people.where(_wanted).length) {
                  0 => 'Für niemanden',
                  1 => 'Für 1 Person',
                  final count => 'Für $count Personen',
                },
          action: FilledButton(
            key: const ValueKey('share-save'),
            onPressed: busy || changed.isEmpty ? null : _save,
            child: const Text('Speichern'),
          ),
        ),
        child: ListView(
          controller: scroll,
          padding: SharingFrame.inset.copyWith(bottom: StageSpace.xl),
          children: [
            ...problem(),
            ..._stand(),
            if (_shares.people.isEmpty)
              const EmptyRow('Außer dir hat noch niemand Zugang zur App.'),
            if (readers.isNotEmpty) ...[
              const SectionHead('Haben schon eine Freigabe', top: 0),
              _people(readers),
            ],
            if (inScene.isNotEmpty) ...[
              SectionHead(
                'Mit Rolle in dieser Szene',
                top: readers.isEmpty ? 0 : StageSpace.xl,
              ),
              _people(inScene),
            ],
            if (rest.isNotEmpty)
              if (_all || readers.isEmpty && inScene.isEmpty) ...[
                SectionHead(
                  'Alle anderen',
                  top: readers.isEmpty && inScene.isEmpty ? 0 : StageSpace.xl,
                ),
                _people(rest),
              ] else ...[
                const SizedBox(height: StageSpace.l),
                RowSheet(
                  leading: false,
                  children: [
                    SheetRow(
                      key: const ValueKey('share-everybody'),
                      title: 'Alle anderen zeigen',
                      onTap: () => setState(() => _all = true),
                    ),
                  ],
                ),
              ],
            if (_shares.others.isNotEmpty)
              const PageNote(
                'Wer neu ist, liest als Schauspieler nur diese Szene und '
                'bekommt eine Mitteilung ohne den Titel des Stücks.',
              ),
            if (writers.isNotEmpty)
              PageNote(
                'Den ganzen Text sehen ohnehin: '
                '${Fmt.listed([for (final p in writers) p.name])}.',
              ),
          ],
        ),
      ),
    );
  }

  /// Since when it reads as it does for those who have it.
  List<Widget> _stand() {
    if (!_shares.scenes.contains(_id)) return const [];
    final stand = _shares.stands[_id];
    // Published in between, nobody knows of a single scene.
    final changed = stand?.changed ?? widget.unpublished;
    return [
      NoticeBar(
        standText(stand?.at),
        key: const ValueKey('scene-stand'),
        detail: !changed
            ? null
            : stand == null
            ? 'Was du seitdem geändert hast, sieht noch niemand.'
            : 'Seitdem hast du die Szene geändert. Auch wer neu dazukommt, '
                  'liest noch diesen Stand.',
        icon: Icons.history_edu_outlined,
        tone: changed ? NoticeTone.accent : NoticeTone.neutral,
      ),
      if (changed) ...[
        const SizedBox(height: StageSpace.s),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton(
            key: const ValueKey('share-release'),
            onPressed: busy ? null : () => run(widget.release),
            child: const Text('Neuen Stand freigeben'),
          ),
        ),
      ],
      const SizedBox(height: StageSpace.l),
    ];
  }

  Widget _people(List<StoryReader> people) => RowSheet(
    leading: false,
    children: [
      for (final (i, person) in people.indexed)
        SwitchRow(
          tileKey: ValueKey('share-to-${person.id}'),
          title: person.name,
          subtitle: _subtitle(person),
          value: _wanted(person),
          first: i == 0,
          last: i == people.length - 1,
          onChanged: busy
              ? null
              : (on) => setState(() {
                  error = null;
                  _changes[person.id] = on;
                }),
        ),
    ],
  );

  String? _subtitle(StoryReader person) {
    final share = _shares.of(person.id);
    final roles = widget.scenes.namesOf(person.plays);
    final parts = [
      if (!share.isEmpty) share.mode.label,
      if (roles.isNotEmpty) roles,
      if (_reads(person) && !_wanted(person) && _with(person).isEmpty)
        'sieht dann nichts mehr',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

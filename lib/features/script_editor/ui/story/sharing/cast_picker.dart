import 'package:flutter/material.dart';

import '../../../../../shared/widgets.dart';
import '../../../../casting/domain/casting.dart' show normalizeName;
import '../../../../scripts/data/story_sharing.dart';
import 'scene_choice.dart';
import 'sharable_scenes.dart';
import 'sharing_frame.dart';

/// Shares scenes with several actors at once: first who, then what each of
/// them reads. Whoever has a role begins with its scenes. Nothing is sent
/// before „Freigeben“.
class CastPicker extends StatefulWidget {
  const CastPicker({
    super.key,
    required this.people,
    required this.scenes,
    required this.shares,
    required this.face,
    required this.send,
    required this.onRefused,
    required this.onClose,
  });

  /// Those who have no share yet.
  final List<StoryReader> people;
  final SharableScenes scenes;
  final StoryShares shares;
  final Widget Function(StoryReader person) face;
  final Future<void> Function(Map<int, StoryShare> people) send;
  final void Function(String message) onRefused;
  final VoidCallback onClose;

  @override
  State<CastPicker> createState() => _CastPickerState();
}

class _CastPickerState extends State<CastPicker> with SharingPage {
  final _search = TextEditingController();
  String _query = '';

  /// Whom, and the scenes of each.
  final _chosen = <int, Set<String>>{};

  /// Choosing the scenes, no longer the people.
  bool _sharing = false;

  /// Whose scenes are being chosen; [_everybody] for all of them.
  int? _open;
  static const _everybody = -1;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(CastPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Somebody or something is gone meanwhile.
    final there = {for (final person in widget.people) person.id};
    _chosen.removeWhere((id, _) => !there.contains(id));
    _chosen.updateAll((_, ids) => widget.scenes.ids.intersection(ids));
  }

  @override
  void refused(String message) => widget.onRefused(message);

  /// The roles somebody has, or else those the author imagines them in.
  List<String> _roles(StoryReader person) => person.plays.isNotEmpty
      ? person.plays
      : widget.scenes.wishesFor(person.id);

  void _toggle(StoryReader person) => setState(() {
    if (_chosen.remove(person.id) == null) {
      _chosen[person.id] = widget.scenes.scenesWithAny(_roles(person));
    }
  });

  List<StoryReader> get _people => [
    for (final person in widget.people)
      if (_chosen.containsKey(person.id)) person,
  ];

  void _back() {
    if (busy) return;
    if (_open != null) return setState(() => _open = null);
    if (_sharing) {
      return setState(() {
        _sharing = false;
        error = null;
      });
    }
    leave(widget.onClose, written: _chosen.isNotEmpty);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _back();
    },
    child: _open != null
        ? _scenesOf(_open!)
        : _sharing
        ? _summary()
        : _who(),
  );

  // ----------------------------------------------------------------- Who

  Widget _who() {
    final words = normalizeName(_query).split(' ');
    final cast = <StoryReader>[], wished = <StoryReader>[];
    final others = <StoryReader>[];
    for (final person in widget.people) {
      if (!words.every(normalizeName(person.name).contains)) continue;
      (person.plays.isNotEmpty
              ? cast
              : widget.scenes.wishesFor(person.id).isNotEmpty
              ? wished
              : others)
          .add(person);
    }
    final count = _chosen.length;
    return SharingFrame(
      key: const ValueKey('actors-who'),
      title: 'Schauspieler hinzufügen',
      onBack: _back,
      header: SearchField(
        controller: _search,
        hint: StageText.isLarge(context) ? 'Suchen' : 'Name suchen',
        autofocus: false,
        onChanged: (query) => setState(() => _query = query),
      ),
      footer: BottomActionBar(
        message: count == 0
            ? 'Noch niemand gewählt'
            : count == 1
            ? '1 Person gewählt'
            : '$count Personen gewählt',
        action: FilledButton(
          key: const ValueKey('actors-next'),
          onPressed: count == 0
              ? null
              : () => setState(() {
                  FocusManager.instance.primaryFocus?.unfocus();
                  _sharing = true;
                }),
          child: const Text('Weiter'),
        ),
      ),
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          if (cast.isEmpty && wished.isEmpty && others.isEmpty)
            const SliverPadding(
              padding: SharingFrame.inset,
              sliver: SliverToBoxAdapter(child: EmptyRow('Niemand gefunden.')),
            ),
          ..._group('Mit einer Rolle', cast, first: true),
          ..._group(
            'Deine Wunschbesetzung',
            wished,
            first: cast.isEmpty,
            note:
                'Von deinen Wünschen weiß niemand. Gibst du einer dieser '
                'Personen Szenen frei, erfährt sie aber von dem Stück.',
          ),
          ..._group(
            'Alle anderen',
            others,
            first: cast.isEmpty && wished.isEmpty,
          ),
          const SliverToBoxAdapter(child: SizedBox(height: StageSpace.xl)),
        ],
      ),
    );
  }

  List<Widget> _group(
    String title,
    List<StoryReader> people, {
    required bool first,
    String? note,
  }) => [
    if (people.isNotEmpty) ...[
      SliverPadding(
        padding: SharingFrame.inset,
        sliver: SliverToBoxAdapter(
          child: SectionHead(title, top: first ? 0 : StageSpace.xl),
        ),
      ),
      SliverRowSheet.builder(
        padding: SharingFrame.inset,
        itemCount: people.length,
        itemBuilder: (_, i) => _person(people[i]),
      ),
      if (note != null)
        SliverPadding(
          padding: SharingFrame.inset,
          sliver: SliverToBoxAdapter(child: PageNote(note)),
        ),
    ],
  ];

  Widget _person(StoryReader person) {
    final roles = _roles(person), chosen = _chosen.containsKey(person.id);
    final names = widget.scenes.namesOf(roles);
    final scenes = widget.scenes.scenesWithAny(roles).length;
    return SheetRow(
      key: ValueKey('actor-${person.id}'),
      leading: widget.face(person),
      title: person.name,
      subtitle: names.isEmpty
          ? null
          : [
              names,
              scenes == 0
                  ? 'noch in keiner Szene'
                  : Fmt.count(scenes, 'Szene', 'Szenen'),
            ].join(' · '),
      checked: chosen,
      trailing: Icon(
        chosen
            ? Icons.check_circle_rounded
            : Icons.radio_button_unchecked_rounded,
        color: chosen
            ? Theme.of(context).colorScheme.primary
            : Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      onTap: () => _toggle(person),
    );
  }

  // ---------------------------------------------------------------- What

  Widget _summary() {
    final people = _people;
    final missing = [
      for (final person in people)
        if (_chosen[person.id]!.isEmpty) person.name,
    ];
    return SharingFrame(
      key: const ValueKey('actors-what'),
      title: 'Wer liest was?',
      onBack: busy ? null : _back,
      footer: BottomActionBar(
        message: busy
            ? 'Wird freigegeben …'
            : error != null
            ? 'Nicht freigegeben'
            : missing.isEmpty
            ? 'Alle haben Szenen'
            : 'Noch ohne Szenen: ${Fmt.listed(missing)}',
        action: FilledButton(
          key: const ValueKey('share-save'),
          onPressed: busy || people.isEmpty || missing.isNotEmpty
              ? null
              : () => run(
                  () => widget.send({
                    for (final person in people)
                      person.id: StoryShare(
                        mode: ShareMode.cast,
                        scenes: _chosen[person.id]!,
                      ),
                  }),
                ),
          child: const Text('Freigeben'),
        ),
      ),
      child: ListView(
        controller: scroll,
        padding: SharingFrame.inset.copyWith(bottom: StageSpace.xl),
        children: [
          ...problem(),
          RowSheet(
            children: [
              for (final person in people)
                SheetRow(
                  key: ValueKey('actor-scenes-${person.id}'),
                  leading: widget.face(person),
                  title: person.name,
                  subtitle: _summaryOf(person),
                  onTap: busy ? null : () => setState(() => _open = person.id),
                ),
            ],
          ),
          if (people.length > 1) ...[
            const SizedBox(height: StageSpace.l),
            RowSheet(
              children: [
                SheetRow(
                  key: const ValueKey('actor-scenes-all'),
                  icon: Icons.done_all_rounded,
                  title: 'Für alle dieselben Szenen …',
                  onTap: busy ? null : () => setState(() => _open = _everybody),
                ),
              ],
            ),
          ],
          PageNote(
            '${people.length == 1 ? 'Die Person liest' : 'Alle lesen'} nur '
            'diese Szenen und ${people.length == 1 ? 'bekommt' : 'bekommen'} '
            'eine Mitteilung ohne den Titel des Stücks.',
          ),
        ],
      ),
    );
  }

  String _summaryOf(StoryReader person) {
    final ids = _chosen[person.id]!,
        names = widget.scenes.namesOf(_roles(person));
    return [
      if (names.isNotEmpty) names,
      if (ids.isEmpty)
        'Szenen wählen'
      else if (ids.length == widget.scenes.ids.length)
        'Alle Szenen'
      else
        '${ids.length == 1 ? 'Szene' : 'Szenen'} '
            '${widget.scenes.numbersOf(ids)}',
    ].join(' · ');
  }

  Widget _scenesOf(int id) {
    final person = _people.where((p) => p.id == id).firstOrNull;
    // Of all of them only what all of them read.
    final chosen = id == _everybody
        ? _chosen.values.fold({
            ...widget.scenes.ids,
          }, (all, ids) => all.intersection(ids))
        : _chosen[id] ?? const <String>{};
    return SharingFrame(
      key: const ValueKey('actors-scenes'),
      title: person?.name ?? 'Für alle',
      subtitle: person == null ? null : widget.scenes.namesOf(_roles(person)),
      onBack: _back,
      footer: BottomActionBar(
        message: chosen.isEmpty
            ? 'Keine Szene gewählt'
            : Fmt.count(chosen.length, 'Szene', 'Szenen'),
        action: FilledButton(
          key: const ValueKey('actors-done'),
          onPressed: _back,
          child: const Text('Übernehmen'),
        ),
      ),
      child: ListView(
        padding: SharingFrame.inset.copyWith(bottom: StageSpace.xl),
        children: [
          SceneChoice(
            scenes: widget.scenes,
            chosen: chosen,
            plays: person == null ? const [] : _roles(person),
            shares: widget.shares,
            onChanged: (ids) => setState(() {
              if (id != _everybody) {
                _chosen[id] = ids;
              } else {
                _chosen.updateAll((_, _) => {...ids});
              }
            }),
          ),
        ],
      ),
    );
  }
}

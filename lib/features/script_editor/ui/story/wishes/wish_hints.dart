import 'package:flutter/material.dart';

import '../../../domain/planning/script_timeline.dart' show shortTime;
import '../../../domain/script_source.dart' show SourceScene;
import '../kit/kit.dart';
import 'person_label.dart';
import 'person_picker.dart';
import 'wish_board.dart';

/// Leads to the hints where there is no room beside the list: how many there
/// are, and a tap shows them.
class HintsRow extends StatelessWidget {
  const HintsRow({
    super.key,
    required this.board,
    required this.open,
    required this.onTap,
  });
  final WishBoard board;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: StageSpace.l),
    child: RowSheet(
      children: [
        SheetRow(
          icon: Icons.people_outline_rounded,
          iconColor: StageTheme.amber,
          title: Fmt.count(
            board.clashes.length + board.changes.length,
            'Hinweis',
            'Hinweise',
          ),
          subtitle: [
            if (board.clashes.isNotEmpty)
              Fmt.count(
                board.clashes.length,
                'Überschneidung',
                'Überschneidungen',
              ),
            if (board.changes.isNotEmpty)
              Fmt.count(
                board.changes.length,
                'schneller Umzug',
                'schnelle Umzüge',
              ),
          ].join(', '),
          expanded: open,
          trailing: Icon(
            open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          onTap: onTap,
        ),
      ],
    ),
  );
}

/// Where one person would be two at once or has to change in a hurry, with
/// the way there and somebody who could take over. A sliver.
class WishHints extends StatefulWidget {
  const WishHints({super.key, required this.story, required this.board});
  final StoryDesk story;
  final WishBoard board;

  /// So many of a kind before the rest is asked for.
  static const _few = 4;

  @override
  State<WishHints> createState() => _WishHintsState();
}

class _WishHintsState extends State<WishHints> {
  bool _allClashes = false, _allChanges = false;

  @override
  Widget build(BuildContext context) {
    final board = widget.board,
        clashes = board.clashes,
        changes = board.changes;
    if (!board.hasHints) {
      return const SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHead('Hinweise', top: StageSpace.s),
            EmptyRow(
              'Niemand müsste in einer Szene zweimal auf die Bühne.',
              icon: Icons.check_rounded,
            ),
          ],
        ),
      );
    }
    return SliverMainAxisGroup(
      slivers: [
        if (clashes.isNotEmpty)
          ..._part(
            'Doppelt in einer Szene',
            [for (final clash in clashes) _clash(clash)],
            all: _allClashes,
            onAll: () => setState(() => _allClashes = !_allClashes),
            top: StageSpace.s,
          ),
        if (changes.isNotEmpty) ...[
          ..._part(
            'Schnelle Umzüge',
            [for (final change in changes) _change(change)],
            all: _allChanges,
            onAll: () => setState(() => _allChanges = !_allChanges),
            top: clashes.isEmpty ? StageSpace.s : StageSpace.xl,
          ),
        ],
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(
              top: StageSpace.m,
              bottom: StageSpace.l,
            ),
            child: Text(
              [
                if (changes.isNotEmpty) 'Zeiten sind geschätzt, ohne Umbau.',
                if (board.cast.members.isNotEmpty)
                  'Vorgeschlagen wird, wer in den Szenen der Figur frei ist '
                      'und bisher am wenigsten Text hat.',
              ].join(' '),
              style: StageText.note.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _part(
    String title,
    List<_Hint> hints, {
    required bool all,
    required VoidCallback onAll,
    required double top,
  }) {
    final shown = all ? hints : hints.take(WishHints._few).toList();
    return [
      SliverToBoxAdapter(
        child: SectionHead(title, count: hints.length, top: top),
      ),
      SliverRowSheet.builder(
        leading: false,
        itemCount: shown.length,
        itemBuilder: (context, i) => shown[i],
      ),
      if (hints.length > WishHints._few)
        SliverToBoxAdapter(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: onAll,
              child: Text(
                all ? 'Weniger zeigen' : 'Alle ${hints.length} zeigen',
              ),
            ),
          ),
        ),
    ];
  }

  _Hint _clash(WishClash clash) {
    final scenes = {
      for (final place in clash.places) place.scene.id: place,
    }.values.toList();
    final silent = {
      for (final place in clash.places)
        for (final role in place.roles)
          if (place.silent.contains(role.id)) role.name,
    };
    return _Hint(
      key: ValueKey(
        '${clash.player.key} ${clash.figures.map((f) => f.ref).join(' ')}',
      ),
      story: widget.story,
      board: widget.board,
      player: clash.player,
      text: clash.certain
          ? scenes.length == 1
                ? 'Wäre in einer Szene zweimal auf der Bühne'
                : 'Wäre in ${scenes.length} Szenen zweimal auf der Bühne'
          : 'Vielleicht zweimal auf der Bühne: ${listed(silent)} kommt nur '
                'in einer Regieanweisung vor',
      figures: clash.figures,
      scenes: [for (final p in scenes) (p.scene, p.blockId)],
    );
  }

  _Hint _change(WishChange change) {
    final first = change.first, more = change.all.length - 1;
    final time = first.time <= Duration.zero
        ? 'Keine Zeit'
        : '${shortTime(first.time)} Zeit';
    return _Hint(
      key: ValueKey(
        'change ${change.player.key} ${change.from.ref} ${change.to.ref}',
      ),
      story: widget.story,
      board: widget.board,
      player: change.player,
      text:
          '$time von ${figureName(change.from)} zu ${figureName(change.to)}'
          '${switch (more) {
            0 => '',
            1 => ', und noch ein Wechsel',
            _ => ', und noch $more Wechsel',
          }}',
      figures: [change.from, change.to],
      scenes: [
        (first.fromScene, first.fromBlockId),
        (first.toScene, first.toBlockId),
      ],
    );
  }
}

/// One of them: who, what, the ways there, and what could be done.
class _Hint extends StatelessWidget {
  const _Hint({
    super.key,
    required this.story,
    required this.board,
    required this.player,
    required this.text,
    required this.figures,
    required this.scenes,
  });
  final StoryDesk story;
  final WishBoard board;
  final Player player;
  final String text;
  final List<Figure> figures;

  /// With the line to show there.
  final List<(SourceScene, String)> scenes;

  static const _shownScenes = 6;

  /// Both alike, so that their words line up when one stands below the other.
  static const _button = Size(44, 44);
  static const _inset = EdgeInsets.symmetric(
    horizontal: StageSpace.l,
    vertical: StageSpace.s,
  );

  void _take(BuildContext context, WishSwap swap) {
    final messenger = ScaffoldMessenger.of(context);
    story.editor.takeOver(swap);
    showUndo(
      messenger,
      story.editor,
      '${swap.by.name} statt ${player.name} als '
      '${figureName(swap.cast.figure)}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final member = switch (player.personId) {
      final id? => board.cast.members.where((m) => m.id == id).firstOrNull,
      null => null,
    };
    final strong = StageText.rowStrong.copyWith(color: scheme.onSurface);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        StageSpace.l,
        StageSpace.m,
        StageSpace.l,
        StageSpace.m,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MergeSemantics(
            child: Row(
              children: [
                if (!rowsWithoutIcons(context)) ...[
                  PersonFace(
                    name: player.name,
                    member: member,
                    controller: story.controller,
                  ),
                  const SizedBox(width: StageSpace.m),
                ],
                Expanded(
                  child: WholeWords(
                    texts: [(player.name, strong), (text, quiet)],
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(player.name, style: strong),
                        const SizedBox(height: 2),
                        Text(
                          text,
                          style: quiet.copyWith(
                            color: StageTheme.amberTone.of(
                              Theme.of(context).brightness,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: StageSpace.xs),
          Wrap(
            spacing: StageSpace.s,
            children: [
              for (final figure in figures)
                RefChip(
                  place: StoryPlace(
                    ref: figure.ref,
                    label: figureName(figure),
                    figure: figure,
                  ),
                  onTap: () => story.open(figure.ref),
                ),
              for (final (scene, blockId) in scenes.take(_shownScenes))
                RefChip(
                  place: StoryPlace(
                    ref: sceneRef(scene.id),
                    // The number is enough to tell them apart.
                    label: scene.number.isEmpty
                        ? StoryBook.sceneLabel(scene)
                        : 'Szene ${scene.number}',
                    scene: scene,
                  ),
                  onTap: () => story.openBlock(blockId),
                ),
              if (scenes.length > _shownScenes)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  child: Text(
                    'und ${scenes.length - _shownScenes} weitere',
                    style: quiet,
                  ),
                ),
            ],
          ),
          ..._offer(context, quiet),
        ],
      ),
    );
  }

  List<Widget> _offer(BuildContext context, TextStyle quiet) {
    final open = board.changeable(figures);
    if (open.isEmpty) {
      return [
        const SizedBox(height: StageSpace.xs),
        Text('In der App so besetzt, das ändert sich nur dort.', style: quiet),
      ];
    }
    final swap = board.swapFor(figures);
    final figure = swap?.cast ?? open.first;
    final words = switch (swap) {
      WishSwap(wished: true) => 'Dein Ersatz wäre frei:',
      _? => 'Frei wäre:',
      null when board.cast.members.isNotEmpty =>
        'Sonst ist in diesen Szenen gerade niemand frei.',
      null => null,
    };
    return [
      if (words != null) ...[
        const SizedBox(height: StageSpace.xs),
        Text(words, style: quiet),
        const SizedBox(height: StageSpace.xs),
      ],
      Wrap(
        spacing: StageSpace.s,
        children: [
          if (swap != null)
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: _button,
                padding: _inset,
              ),
              onPressed: () => _take(context, swap),
              child: Text(
                '${swap.by.name} als ${figureName(swap.cast.figure)}',
              ),
            ),
          TextButton(
            style: TextButton.styleFrom(minimumSize: _button, padding: _inset),
            onPressed: () =>
                pickWishes(context, story: story, figure: figure.figure.ref),
            child: Text(
              swap != null
                  ? 'Selbst wählen'
                  : '${figureName(figure.figure)} anders besetzen',
            ),
          ),
        ],
      ),
    ];
  }
}

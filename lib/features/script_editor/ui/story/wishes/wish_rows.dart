import 'package:flutter/material.dart';

import '../../../../../core/app_controller.dart';
import '../kit/kit.dart';
import 'part_picker.dart';
import 'person_label.dart';
import 'person_picker.dart';
import 'wish_board.dart';

/// All characters like the cast list of a programme: who they are and, beside
/// it where there is room ([wide]), who might play them. As slivers.
List<Widget> figureRows(
  StoryDesk story,
  WishBoard board, {
  required bool wide,
}) {
  Widget rows(List<FigureCast> casts) {
    final at = {for (final (i, c) in casts.indexed) ValueKey(c.figure.ref): i};
    return SliverRowSheet.builder(
      leading: !wide,
      itemCount: casts.length,
      indexOfKey: (key) => at[key],
      itemBuilder: (context, i) => _FigureRow(
        key: ValueKey(casts[i].figure.ref),
        story: story,
        board: board,
        cast: casts[i],
        wide: wide,
      ),
    );
  }

  return [
    if (board.roles.isNotEmpty) rows(board.roles),
    if (board.ideas.isNotEmpty) ...[
      SliverToBoxAdapter(
        child: SectionHead(
          'Einfälle',
          count: board.ideas.length,
          top: board.roles.isEmpty ? 0 : StageSpace.xl,
        ),
      ),
      rows(board.ideas),
    ],
  ];
}

/// Who has which characters and how much that is, then who is still free.
List<Widget> personRows(
  StoryDesk story,
  WishBoard board, {
  required bool wide,
}) {
  final (busy, free) = board.people;
  Widget rows(List<WishPerson> people) {
    final at = {for (final (i, p) in people.indexed) ValueKey(p.player.key): i};
    return SliverRowSheet.builder(
      itemCount: people.length,
      indexOfKey: (key) => at[key],
      itemBuilder: (context, i) => _PersonRow(
        key: ValueKey(people[i].player.key),
        story: story,
        board: board,
        person: people[i],
        wide: wide,
      ),
    );
  }

  return [
    if (busy.isEmpty)
      const SliverToBoxAdapter(child: EmptyRow('Noch hat niemand eine Figur.'))
    else
      rows(busy),
    if (free.isNotEmpty) ...[
      SliverToBoxAdapter(child: SectionHead('Noch frei', count: free.length)),
      rows(free),
    ],
  ];
}

TextStyle _quiet(BuildContext context) => StageText.note.copyWith(
  color: Theme.of(context).colorScheme.onSurfaceVariant,
);

/// A line about somebody being two at once.
class _Clash extends StatelessWidget {
  const _Clash(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: StageText.note.copyWith(
      color: StageTheme.amberTone.of(Theme.of(context).brightness),
    ),
  );
}

Widget _lines(List<Widget> lines) => Column(
  mainAxisSize: MainAxisSize.min,
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    for (final (i, line) in lines.indexed) ...[
      if (i > 0) const SizedBox(height: 2),
      line,
    ],
  ],
);

/// The right half of a wide row, with the menu at its end.
class _Half extends StatelessWidget {
  const _Half({required this.child, required this.menu});
  final Widget child, menu;

  static const _width = 360.0;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: _width,
    child: Row(
      children: [
        Expanded(child: child),
        menu,
      ],
    ),
  );
}

class _FigureRow extends StatelessWidget {
  const _FigureRow({
    super.key,
    required this.story,
    required this.board,
    required this.cast,
    required this.wide,
  });
  final StoryDesk story;
  final WishBoard board;
  final FigureCast cast;
  final bool wide;

  Figure get _figure => cast.figure;

  /// How much there is to play, in a few words.
  String get _about {
    final weight = _figure.weight.isEmpty
        ? null
        : choicesOf('weight', CardKind.figure)[_figure.weight];
    final scenes = board.cast.scenesOf(_figure).length;
    return [
      ?weight,
      if (_figure.inPlay)
        scenes == 0
            ? 'Noch in keiner Szene'
            : Fmt.count(scenes, 'Szene', 'Szenen'),
    ].join(' · ');
  }

  /// Who else was named: to step in, or before somebody was cast.
  String? get _others {
    final standIns = WishBoard.standInsOf(cast);
    if (standIns.isNotEmpty) {
      return 'Ersatz: ${listed([for (final (p, _) in standIns) p.name])}';
    }
    if (!cast.isCast) return null;
    final wished = [
      for (final member in cast.wishes)
        if (member.id != cast.member?.id) member.name,
      if (_figure.guest.trim().isNotEmpty) _figure.guest.trim(),
    ];
    return wished.isEmpty ? null : 'Dein Wunsch: ${listed(wished)}';
  }

  /// Somebody plays it without any wish: cast, or named in the cast list.
  bool get _settled =>
      cast.isCast || (_figure.role?.actor.trim().isNotEmpty ?? false);

  void _leaveOpen(BuildContext context) {
    final messenger = ScaffoldMessenger.of(context);
    story.editor.wishFor(_figure.ref, const [], guest: '');
    showUndo(
      messenger,
      story.editor,
      _settled ? 'Wunsch entfernt' : '${figureName(_figure)} bleibt offen',
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final name = figureName(_figure), about = _about, others = _others;
    final clash = board.clashOf(_figure);
    final hasWish = cast.wishes.isNotEmpty || _figure.guest.trim().isNotEmpty;
    final menu = MoreMenu(
      tooltip: 'Mehr zu $name',
      items: () => [
        DeskAction(
          Icons.description_outlined,
          'Zum Bogen',
          () => story.open(_figure.ref),
        ),
        DeskAction(
          Icons.person_remove_outlined,
          _settled ? 'Wunsch entfernen' : 'Offen lassen',
          hasWish ? () => _leaveOpen(context) : null,
        ),
      ],
    );
    void pick() => pickWishes(context, story: story, figure: _figure.ref);
    final more = [
      if (others != null) Text(others, style: _quiet(context)),
      if (clash != null) _Clash(clash),
    ];
    if (wide) {
      return SheetRow(
        title: name,
        strong: true,
        subtitle: about.isEmpty ? null : about,
        trailing: _Half(
          menu: menu,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PersonLabel(
                // The others stand below by name.
                cast: FigureCast(
                  figure: _figure,
                  origin: cast.origin,
                  name: cast.name,
                  member: cast.member,
                  wishes: [?cast.member],
                ),
                controller: story.controller,
                large: true,
              ),
              if (more.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 36 + StageSpace.m),
                  child: _lines(more),
                ),
            ],
          ),
        ),
        onTap: pick,
      );
    }
    final who = cast.isOpen
        ? 'Offen'
        : '${cast.name} · ${castOriginLabel(cast.origin)}';
    return SheetRow(
      leading: rowsWithoutIcons(context)
          ? null
          : PersonFace(
              name: cast.name,
              member: cast.member,
              controller: story.controller,
              radius: 20,
            ),
      title: name,
      strong: true,
      subtitle: [who, about, ?others, ?clash].join('\n'),
      subtitleWidget: _lines([
        Text(
          who,
          style: _quiet(context).copyWith(
            fontSize: 14,
            color: cast.isOpen ? null : scheme.onSurface,
          ),
        ),
        ...more,
        if (about.isNotEmpty) Text(about, style: _quiet(context)),
      ]),
      trailing: menu,
      onTap: pick,
    );
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({
    super.key,
    required this.story,
    required this.board,
    required this.person,
    required this.wide,
  });
  final StoryDesk story;
  final WishBoard board;
  final WishPerson person;
  final bool wide;

  AppController? get _controller => story.controller;

  String get _load {
    final load = person.load;
    if (load == null) return 'Noch nicht im Text';
    final words = load.words == 0
        ? 'Ohne Text'
        : Fmt.count(load.words, 'Wort', 'Wörter');
    return load.scenes == 0
        ? 'Noch ohne Text'
        : '$words in ${Fmt.count(load.scenes, 'Szene', 'Szenen')}';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final plays = listed([for (final c in person.plays) figureName(c.figure)]);
    final standsIn = person.standsIn.isEmpty
        ? null
        : 'Ersatz für ${listed(person.standsIn.map(figureName))}';
    final clash = board.clashOfPerson(person);
    void pick() => pickParts(context, story: story, person: person);
    final face = rowsWithoutIcons(context)
        ? null
        : PersonFace(
            name: person.name,
            member: person.member,
            controller: _controller,
            radius: 20,
          );
    if (person.plays.isEmpty) {
      return SheetRow(
        leading: face,
        title: person.name,
        subtitle: standsIn,
        onTap: pick,
      );
    }
    final menu = MoreMenu(
      tooltip: 'Mehr zu ${person.name}',
      items: () => [
        DeskAction(Icons.person_add_alt_outlined, 'Figuren zuordnen', pick),
        for (final cast in person.plays)
          DeskAction(
            Icons.description_outlined,
            'Zum Bogen von ${figureName(cast.figure)}',
            () => story.open(cast.figure.ref),
          ),
      ],
    );
    final has = Text(
      plays,
      style: (wide ? StageText.row : StageText.note.copyWith(fontSize: 14))
          .copyWith(color: scheme.onSurface),
    );
    final about = [
      Text(_load, style: _quiet(context)),
      if (standsIn != null) Text(standsIn, style: _quiet(context)),
      if (clash != null) _Clash(clash),
    ];
    return SheetRow(
      leading: face,
      title: person.name,
      strong: !wide,
      subtitle: wide ? null : [plays, _load, ?standsIn, ?clash].join('\n'),
      subtitleWidget: wide ? null : _lines([has, ...about]),
      trailing: wide ? _Half(menu: menu, child: _lines([has, ...about])) : menu,
      onTap: pick,
    );
  }
}

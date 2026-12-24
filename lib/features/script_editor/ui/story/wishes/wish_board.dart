import '../../../../../core/models.dart';
import '../../../domain/planning/casting_check.dart';
import '../../../domain/script_editor.dart';
import '../../../domain/script_source.dart' show SourceScene;
import '../../../domain/story/story_book.dart';
import '../../../domain/story/story_edits.dart';
import '../../../domain/story/wish_cast.dart';

export '../../../domain/planning/casting_check.dart';
export '../../../domain/story/wish_cast.dart';

/// Somebody who plays a character as things stand, or might step in.
class WishPerson {
  WishPerson(this.player, [this.member]);
  final Player player;

  /// Null for somebody outside the app.
  final TheaterMember? member;
  String get name => player.name;

  final plays = <FigureCast>[];

  /// Wished for as well, but somebody else comes first.
  final standsIn = <Figure>[];

  /// Null while nothing they play is in the script.
  PlayerLoad? load;
}

/// One person with the same two characters in one or more scenes.
class WishClash {
  WishClash(this.player, this.figures);
  final Player player;
  final List<Figure> figures;

  /// In playing order.
  final places = <DoubleRole>[];

  /// Both speak somewhere; else one of them is only named in a direction.
  bool get certain => places.any((p) => p.certain);
}

/// One person changing between two characters in a hurry.
class WishChange {
  WishChange(this.from, this.to);
  final Figure from, to;

  /// Between the same two, the one with the least time first.
  final all = <QuickChange>[];
  QuickChange get first => all.first;
  Player get player => first.player;
}

/// Somebody who could take over a character.
class WishSwap {
  const WishSwap(this.cast, this.by, {this.wished = false});
  final FigureCast cast;
  final TheaterMember by;

  /// Already named as the one who steps in.
  final bool wished;
}

/// What the page about the wishes shows, put together from a [WishCast] once
/// after every change; what takes longer only when it is looked at.
class WishBoard {
  WishBoard(this.cast);
  final WishCast cast;

  /// The characters of the script, then those who are only an idea.
  late final roles = [
    for (final c in cast.casts)
      if (c.figure.inPlay) c,
  ];
  late final ideas = [
    for (final c in cast.casts)
      if (!c.figure.inPlay) c,
  ];

  late final int all = cast.casts.length;
  late final int named = cast.casts.where((c) => !c.isOpen).length;
  late final int settled = cast.casts.where((c) => c.isCast).length;

  // --------------------------------------------------------------- People

  /// Who plays somebody, most text first; and everybody else.
  late final (List<WishPerson> busy, List<WishPerson> free) people = () {
    final found = <String, WishPerson>{};
    for (final cast in this.cast.casts) {
      if (cast.player case final player?) {
        (found[player.key] ??= WishPerson(player, cast.member)).plays.add(cast);
      }
    }
    for (final cast in this.cast.casts) {
      for (final (player, member) in standInsOf(cast)) {
        (found[player.key] ??= WishPerson(
          player,
          member,
        )).standsIn.add(cast.figure);
      }
    }
    for (final load in cast.check.loads) {
      found[load.player.key]?.load = load;
    }
    final place = {for (final (i, key) in found.keys.indexed) key: i};
    final busy = found.values.where((p) => p.plays.isNotEmpty).toList()
      ..sort((a, b) {
        final words = (b.load?.words ?? 0).compareTo(a.load?.words ?? 0);
        return words != 0
            ? words
            : place[a.player.key]!.compareTo(place[b.player.key]!);
      });
    return (
      busy,
      [
        for (final member in cast.members)
          if (found['${member.id}'] case final person?) ...[
            if (person.plays.isEmpty) person,
          ] else
            WishPerson(playerOf(member), member),
        for (final person in found.values)
          if (person.member == null && person.plays.isEmpty) person,
      ],
    );
  }();

  static Player playerOf(TheaterMember member) =>
      Player(key: '${member.id}', name: member.name, personId: member.id);

  /// The free name on the sheet of [figure]; the same one is the same person
  /// wherever it stands.
  static Player guestOf(Figure figure) => FigureCast(
    figure: figure,
    origin: CastOrigin.guest,
    name: figure.guest.trim(),
  ).player!;

  /// Who comes after the first wish. Once somebody has been cast nobody has
  /// to step in any more.
  static List<(Player, TheaterMember?)> standInsOf(FigureCast cast) => [
    if (cast.origin == CastOrigin.wish) ...[
      for (final member in cast.wishes.skip(1)) (playerOf(member), member),
      if (cast.figure.guest.trim().isNotEmpty) (guestOf(cast.figure), null),
    ],
  ];

  // ---------------------------------------------------------------- Hints

  bool get hasHints => clashes.isNotEmpty || changes.isNotEmpty;

  /// Certain ones first, then in playing order.
  late final List<WishClash> clashes = () {
    final groups = <String, WishClash>{};
    for (final double in cast.check.doubles) {
      final ids = [for (final role in double.roles) role.id]..sort();
      (groups['${double.player.key} ${ids.join(' ')}'] ??= WishClash(
        double.player,
        [for (final role in double.roles) _figure(role.id)],
      )).places.add(double);
    }
    for (final clash in groups.values) {
      clash.places.sort((a, b) => _place(a.scene).compareTo(_place(b.scene)));
    }
    return groups.values.toList();
  }();

  /// Least time first. Where somebody is both at once there is nothing to
  /// change between, and with time enough it is not worth a word.
  late final List<WishChange> changes = () {
    final groups = <String, WishChange>{};
    for (final change in cast.check.changes) {
      if (change.time >= CastingCheck.short) continue;
      final from = _figure(change.from.id), to = _figure(change.to.id);
      final both = clashes.any(
        (c) =>
            c.certain &&
            c.player.key == change.player.key &&
            c.figures.contains(from) &&
            c.figures.contains(to),
      );
      if (both) continue;
      final ids = [change.from.id, change.to.id]..sort();
      (groups['${change.player.key} ${ids.join(' ')}'] ??= WishChange(
        from,
        to,
      )).all.add(change);
    }
    return groups.values.toList();
  }();

  Figure _figure(String roleId) => cast.book.figure(roleRef(roleId))!;
  int _place(SourceScene scene) => cast.book.sceneIndex(scene.id);

  /// Who else the player of [figure] is in the same scenes: 'In Szene 1 und
  /// 2 auch PAUL'; null when that is nobody.
  String? clashOf(Figure figure) => _notes[figure.ref];

  late final _notes = <String, String>{
    for (final cast in cast.casts)
      if ([
            for (final clash in clashes)
              if (clash.figures.contains(cast.figure)) clash,
          ]
          case final own when own.isNotEmpty)
        cast.figure.ref: _note(own, cast.figure),
  };

  String _note(List<WishClash> clashes, Figure figure) {
    final sure = clashes.where((c) => c.certain).toList();
    final others = {
      for (final clash in sure.isEmpty ? clashes : sure)
        for (final other in clash.figures)
          if (other != figure) figureName(other),
    };
    return '${inScenes(_scenes(clashes))} '
        '${sure.isEmpty ? 'vielleicht auch' : 'auch'} ${listed(others)}';
  }

  /// The same about a person: 'In Szene 1 und 2 doppelt'.
  String? clashOfPerson(WishPerson person) {
    final own = [
      for (final clash in clashes)
        if (clash.player.key == person.player.key) clash,
    ];
    if (own.isEmpty) return null;
    return '${inScenes(_scenes(own))} '
        '${own.any((c) => c.certain) ? 'doppelt' : 'vielleicht doppelt'}';
  }

  /// Only those that are certain, if any are.
  List<SourceScene> _scenes(List<WishClash> clashes) {
    final sure = clashes.any((c) => c.certain);
    final scenes = {
      for (final clash in clashes)
        for (final place in clash.places)
          if (place.certain || !sure) place.scene.id: place.scene,
    };
    return scenes.values.toList()
      ..sort((a, b) => _place(a).compareTo(_place(b)));
  }

  // ----------------------------------------------------------- Suggestions

  final _swaps = <String, (WishSwap?,)>{};

  /// Who could take over one of [figures], which one person has now: whoever
  /// was to step in anyway, else the first who is free in its scenes. Rather
  /// for the smaller part, and never for one that is cast in the app.
  WishSwap? swapFor(List<Figure> figures) =>
      (_swaps[figures.map((f) => f.ref).join(' ')] ??= (_swap(figures),)).$1;

  WishSwap? _swap(List<Figure> figures) {
    final open = changeable(figures);
    for (final figure in open) {
      for (final member in figure.wishes) {
        if (member.id != figure.member?.id &&
            cast.clashesOf(figure.figure, member.id).isEmpty) {
          return WishSwap(figure, member, wished: true);
        }
      }
    }
    for (final figure in open) {
      if (cast.freeFor(figure.figure).firstOrNull case final member?) {
        return WishSwap(figure, member);
      }
    }
    return null;
  }

  /// Those of [figures] that are not cast in the app, the smallest first.
  List<FigureCast> changeable(List<Figure> figures) {
    int weight(FigureCast cast) => switch (cast.figure.weight) {
      'small' => 0,
      'main' => 2,
      _ => 1,
    };
    final scenes = {
      for (final figure in figures) figure.ref: cast.scenesOf(figure).length,
    };
    return [
      for (final figure in figures)
        if (cast.castOf(figure.ref) case final cast? when !cast.isCast) cast,
    ]..sort((a, b) {
      final less = weight(a).compareTo(weight(b));
      return less != 0
          ? less
          : scenes[a.figure.ref]!.compareTo(scenes[b.figure.ref]!);
    });
  }
}

extension WishEdits on ScriptEditor {
  /// Puts whoever is suggested in the place of whoever has the part so far.
  /// Everybody else who was wished for stays.
  void takeOver(WishSwap swap) {
    final cast = swap.cast, by = '${swap.by.id}';
    wishFor(cast.figure.ref, [
      by,
      for (final id in cast.figure.people)
        if (id != by && id != '${cast.member?.id}') id,
    ], guest: cast.origin == CastOrigin.guest ? '' : null);
  }
}

String figureName(Figure figure) =>
    figure.name.trim().isEmpty ? 'Figur ohne Namen' : figure.name.trim();

/// 'A, B und C'.
String listed(Iterable<String> words) {
  final all = words.toList();
  return all.length < 2
      ? all.join()
      : '${all.take(all.length - 1).join(', ')} und ${all.last}';
}

/// 'In Szene 1 und 3', of many only how many.
String inScenes(List<SourceScene> scenes) {
  final numbers = [for (final scene in scenes) scene.number];
  if (numbers.length < 4 && numbers.every((n) => n.isNotEmpty)) {
    return 'In Szene ${listed(numbers)}';
  }
  return numbers.length == 1 ? 'In einer Szene' : 'In ${numbers.length} Szenen';
}

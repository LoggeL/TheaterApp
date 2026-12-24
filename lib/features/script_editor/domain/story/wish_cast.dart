import '../../../../core/models.dart';
import '../../../casting/domain/casting.dart' show normalizeName;
import '../planning/casting_check.dart';
import '../planning/source_memo.dart';
import '../planning/stage_presence.dart';
import '../script_source.dart';
import 'story_book.dart';

/// Where it comes from who plays a character; the first that says somebody
/// counts.
enum CastOrigin {
  /// Cast in the app, for everybody to see. A wish changes nothing about it.
  cast,

  /// A member the author imagines in the part.
  wish,

  /// The same, somebody who is not in the app.
  guest,

  /// The name beside the role in the cast list of the script.
  script,

  /// Nobody, and that is fine.
  open,
}

/// Who plays a character, or might.
class FigureCast {
  const FigureCast({
    required this.figure,
    this.origin = CastOrigin.open,
    this.name = '',
    this.member,
    this.wishes = const [],
  });
  final Figure figure;
  final CastOrigin origin;

  /// '' while it is open.
  final String name;

  /// The person in the app, where there is one.
  final TheaterMember? member;

  /// Everybody wished for who is still there, the favourite first; also when
  /// somebody else has been cast.
  final List<TheaterMember> wishes;

  bool get isOpen => origin == CastOrigin.open;

  /// Settled in the app, not only imagined.
  bool get isCast => origin == CastOrigin.cast;

  /// Wished for after [member].
  int get others => origin == CastOrigin.wish ? wishes.length - 1 : 0;

  Player? get player => isOpen
      ? null
      : Player(
          key: member == null ? _nameKey(name) : '${member!.id}',
          name: name,
          personId: member?.id,
        );

  /// The same outsider in two parts is one person.
  static String _nameKey(String name) {
    final plain = normalizeName(name);
    // Nothing is left of a name in other letters than ours.
    return 'name:${plain.isEmpty ? name.toLowerCase() : plain}';
  }
}

/// A character somebody has already, or is wished for.
class PersonPart {
  const PersonPart(this.cast, this.place);
  final FigureCast cast;

  /// 1 for whoever plays it as things stand, else the place among the wishes.
  final int place;

  Figure get figure => cast.figure;
  bool get plays => place == 1;
}

/// A scene in which one person would be two characters.
class SceneClash {
  const SceneClash({
    required this.scene,
    required this.other,
    required this.certain,
  });
  final SourceScene scene;

  /// The part they have there already.
  final Figure other;

  /// Both speak; else one of them is only named in a direction.
  final bool certain;
}

/// Who plays whom while the play is being written: the casting of the app
/// where there is one, else what the author wishes for. Only read here;
/// wishes are written with `wishFor` and never reach the casting.
///
/// Says nothing about who suits a part. Members who are gone count as if they
/// had never been named; the card keeps them, in case they come back.
class WishCast {
  /// [before] is what was read last: who is on stage when is taken over from
  /// it while nobody has touched the script itself.
  WishCast.of(
    this.book, {
    Iterable<TheaterMember> members = const [],
    Map<String, int> casting = const {},
    WishCast? before,
  }) : _stage = before != null && before._stage.isOf(book.source)
           ? before._stage
           : _Stage(book.source) {
    final names = {for (final m in members) m.id: normalizeName(m.name)};
    this.members = List.unmodifiable(
      members.where((m) => m.active).toList()..sort((a, b) {
        final name = names[a.id]!.compareTo(names[b.id]!);
        return name != 0 ? name : a.id.compareTo(b.id);
      }),
    );
    final byId = {for (final m in this.members) m.id: m};
    // Two people of the same name are none: nobody can say which.
    final byName = <String, TheaterMember?>{};
    for (final m in this.members) {
      byName.update(names[m.id]!, (_) => null, ifAbsent: () => m);
    }
    for (final figure in book.figures) {
      _casts[figure.ref] = _cast(figure, casting, byId, byName);
    }
  }

  final StoryBook book;
  final _Stage _stage;

  /// Everybody who is there, by name.
  late final List<TheaterMember> members;
  final _casts = <String, FigureCast>{};

  static FigureCast _cast(
    Figure figure,
    Map<String, int> casting,
    Map<int, TheaterMember> byId,
    Map<String, TheaterMember?> byName,
  ) {
    final wishes = List<TheaterMember>.unmodifiable([
      for (final id in figure.people) ?byId[int.tryParse(id)],
    ]);
    FigureCast by(CastOrigin origin, String name, [TheaterMember? member]) =>
        FigureCast(
          figure: figure,
          origin: origin,
          name: name,
          member: member,
          wishes: wishes,
        );
    if (byId[casting[figure.role?.id]] case final member?) {
      return by(CastOrigin.cast, member.name, member);
    }
    if (wishes.firstOrNull case final member?) {
      return by(CastOrigin.wish, member.name, member);
    }
    final guest = figure.guest.trim();
    if (guest.isNotEmpty) return by(CastOrigin.guest, guest);
    final actor = figure.role?.actor.trim() ?? '';
    if (actor.isEmpty) return by(CastOrigin.open, '');
    final member = byName[normalizeName(actor)];
    return by(CastOrigin.script, member?.name ?? actor, member);
  }

  /// In the order of `StoryBook.figures`.
  Iterable<FigureCast> get casts => _casts.values;

  /// Of the character a link leads to; null when it is gone.
  FigureCast? castOf(String ref) => _casts[book.figure(ref)?.ref];

  /// Two roles in one scene, quick changes and how much text everybody has,
  /// with whoever plays the roles as things stand. Characters who are only an
  /// idea have no text and are not in it.
  late final CastingCheck check = checkCasting(
    _stage.played,
    (role) => _casts[roleRef(role.id)]?.player,
  );

  /// The played scenes a character is in: speaks, or a direction names it.
  List<SourceScene> scenesOf(Figure figure) => [
    for (final scene in _stage.played.scenes)
      if (_stage.roles[scene.id]!.containsKey(figure.role?.id)) scene,
  ];

  late final Map<int, List<PersonPart>> _parts = () {
    final parts = <int, List<PersonPart>>{};
    void add(int id, FigureCast cast, int place) =>
        (parts[id] ??= []).add(PersonPart(cast, place));
    for (final cast in casts) {
      if (cast.member case final member?) add(member.id, cast, 1);
      // Whoever has been cast has the part; the wishes for it are history.
      if (cast.origin != CastOrigin.wish) continue;
      for (final (i, member) in cast.wishes.indexed.skip(1)) {
        add(member.id, cast, i + 1);
      }
    }
    return parts;
  }();

  /// The characters a person has or is wished for, except [but].
  List<PersonPart> partsOf(int personId, {Figure? but}) => [
    for (final part in _parts[personId] ?? const <PersonPart>[])
      if (part.figure.ref != but?.ref) part,
  ];

  /// Where a person would be two characters at once if they played [figure]
  /// as well, in playing order. Second wishes do not count.
  List<SceneClash> clashesOf(Figure figure, int personId) {
    final role = figure.role?.id;
    if (role == null) return const [];
    final parts = [
      for (final part in partsOf(personId, but: figure))
        if (part.plays && part.figure.inPlay) part.figure,
    ];
    if (parts.isEmpty) return const [];
    return [
      for (final scene in _stage.played.scenes)
        if (_stage.roles[scene.id]! case final there
            when there.containsKey(role))
          for (final other in parts)
            if (there[other.role!.id] case final speaks?)
              SceneClash(
                scene: scene,
                other: other,
                certain: speaks && there[role]!,
              ),
    ];
  }

  /// Who could play [figure] without being two at once: members with no part
  /// in any of its scenes, those with the least text so far first. Without
  /// those it is wished or cast with. A character in no scene yet leaves
  /// everybody free.
  List<TheaterMember> freeFor(Figure figure) {
    final cast = _casts[figure.ref];
    final taken = {cast?.member?.id, ...?cast?.wishes.map((m) => m.id)};
    final words = {
      for (final load in check.loads) ?load.player.personId: load.words,
    };
    final free = [
      for (final member in members)
        if (!taken.contains(member.id) && clashesOf(figure, member.id).isEmpty)
          member,
    ];
    final place = {for (final (i, m) in free.indexed) m.id: i};
    return free..sort((a, b) {
      final less = (words[a.id] ?? 0).compareTo(words[b.id] ?? 0);
      return less != 0 ? less : place[a.id]!.compareTo(place[b.id]!);
    });
  }
}

/// Who is on stage in which scene.
class _Stage {
  _Stage(this._source);
  final ScriptSource _source;

  /// Whether [source] has the same text; its cards do not matter.
  bool isOf(ScriptSource source) =>
      sameEntries(_source.blocks, source.blocks) &&
      sameEntries(_source.scenes, source.scenes) &&
      sameEntries(_source.roles, source.roles);

  late final ScriptSource played = _source.played;

  /// Role ids by scene, and whether they speak there.
  late final Map<String, Map<String, bool>> roles = () {
    final presence = StagePresence.of(played);
    return {
      for (final scene in played.scenes)
        scene.id: {
          for (final id in {
            ...?presence.speaking[scene.id],
            ...?presence.named[scene.id],
          })
            id: presence.speaks(scene.id, id),
        },
    };
  }();
}

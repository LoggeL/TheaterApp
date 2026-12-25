import '../../../casting/domain/casting.dart' show normalizeName;
import '../../../ensemble/domain/theater_member.dart';
import '../../../scripts/domain/line_learning.dart' show isGroupSpeaker;
import '../script_editor.dart';
import '../script_source.dart';
import '../story/story_book.dart' show Figure;
import 'casting_check.dart';
import 'ensemble_names.dart';
import 'stage_presence.dart';

/// Where it comes from who plays a part; the first that says somebody counts.
enum PartOrigin {
  /// Cast in the app.
  cast,

  /// Named beside the role in the cast list of the script.
  script,

  /// Only imagined by the author.
  wish,
}

typedef Cast = ({Player player, PartOrigin origin});

/// Who plays which role as things stand.
class EnsembleCast {
  /// [figures] bring the wishes of the author; without them there are none.
  EnsembleCast({
    this.members = const [],
    this.casting = const {},
    Iterable<Figure> figures = const [],
  }) : _wishes = {
         for (final figure in figures)
           if (figure.role case final role? when figure.hasWish)
             role.id: figure,
       };
  final List<TheaterMember> members;

  /// Person ids by role, from the app.
  final Map<String, int> casting;
  final Map<String, Figure> _wishes;

  late final _byId = {for (final m in members) m.id: m};
  late final _byName = () {
    final byName = <String, TheaterMember?>{};
    for (final m in members) {
      // Two people of the same name are none: nobody can say which.
      byName.update(normalizeName(m.name), (_) => null, ifAbsent: () => m);
    }
    return byName;
  }();

  static Player _member(TheaterMember m) =>
      Player(key: '${m.id}', name: m.name, personId: m.id);

  Player _named(String name) {
    final plain = normalizeName(name);
    final member = _byName[plain];
    if (member != null) return _member(member);
    // Nothing is left of a name in other letters than ours.
    return Player(
      key: 'name:${plain.isEmpty ? name.toLowerCase() : plain}',
      name: name,
    );
  }

  Cast? of(SourceRole role) {
    if (casting[role.id] case final id?) {
      final member = _byId[id];
      return (
        player: member == null
            ? Player(key: '$id', name: 'Unbekannte Person', personId: id)
            : _member(member),
        origin: PartOrigin.cast,
      );
    }
    final actor = role.actor.trim();
    if (actor.isNotEmpty) {
      return (player: _named(actor), origin: PartOrigin.script);
    }
    final wish = _wishes[role.id];
    if (wish == null) return null;
    for (final id in wish.people) {
      if (_byId[int.tryParse(id)] case final member?) {
        return (player: _member(member), origin: PartOrigin.wish);
      }
    }
    final guest = wish.guest.trim();
    return guest.isEmpty
        ? null
        : (player: _named(guest), origin: PartOrigin.wish);
  }
}

/// What a direction says somebody does.
class StageAction {
  const StageAction(this.blockId, this.text);
  final String blockId, text;
}

/// One role in one scene.
class ScenePart {
  ScenePart._(this.role, this.cast, this.blockId, this._first);
  final SourceRole role;
  final Cast? cast;

  /// Where it comes in.
  final String blockId;
  final int _first;

  /// Its own lines, and those it says as one of the ensemble.
  int get lines => _lines;
  int get together => _together;
  int _lines = 0, _together = 0;
  final _actions = <(int, StageAction)>[];

  /// In playing order.
  List<StageAction> get actions => [for (final (_, action) in _actions) action];

  /// Named by itself, and not only because the whole ensemble is there.
  bool get own => _own;
  bool _own = false;

  /// On stage without a word.
  bool get silent => lines == 0 && together == 0;
  bool get isWish => cast?.origin == PartOrigin.wish;

  void _act(int at, String blockId, String text) {
    // 'Ensemble 1 schläft. Kim schnarcht' once each, one sentence only once.
    if (_actions.any((a) => a.$1 == at && a.$2.text == text)) return;
    _actions.add((at, StageAction(blockId, text)));
  }
}

/// Everybody at once: 'ALLE', 'ENSEMBLE'.
class SceneGroup {
  SceneGroup._(this.name, this.blockId);
  final String name, blockId;
  int get lines => _lines;
  int _lines = 0;
  final _actions = <(int, StageAction)>[];
  List<StageAction> get actions => [for (final (_, action) in _actions) action];

  /// The parts that are in the scene only with it, where they are known.
  List<ScenePart> get parts => _parts;
  var _parts = const <ScenePart>[];
}

/// Who is in a scene, in the order they come in.
class PlanScene {
  const PlanScene(this.scene, this.parts, this.groups);
  final SourceScene scene;
  final List<ScenePart> parts;
  final List<SceneGroup> groups;
  bool get isEmpty => parts.isEmpty && groups.isEmpty;
}

/// A person, or a role nobody plays yet, and where they are on stage.
class PlanRow {
  const PlanRow({this.player, required this.roles, required this.stays});

  /// Null for a role that is still open; [roles] is only that one then.
  final Player? player;
  final List<({SourceRole role, PartOrigin? origin})> roles;
  final List<({SourceScene scene, List<ScenePart> parts})> stays;

  String get name => player?.name ?? roles.single.role.name;
  bool get isOpen => player == null;
}

/// Who the text says should play a part. Nothing of it counts before the
/// author takes it over.
class CastSuggestion {
  const CastSuggestion({
    required this.written,
    required this.people,
    required this.at,
    this.role,
    this.choices = const [],
  });

  /// The name as it stands in the text, and whom it can mean: with more than
  /// one nobody but the author knows.
  final String written;
  final List<Player> people;

  /// The first place it stands at.
  final StageAction at;

  /// The part it is written beside; null where a direction names a person
  /// without one. Then [choices] are the parts still open, and a new one.
  final SourceRole? role;
  final List<SourceRole> choices;

  bool get isClear =>
      people.length == 1 && (role != null || choices.length == 1);
  String get key => '${role?.name ?? ''}/${normalizeName(written)}';
}

/// Who plays what in which scene and what they do there, read out of the
/// text and the casting. Made anew after a change, see `SourceMemo`.
class EnsemblePlan {
  const EnsemblePlan._({
    required this.scenes,
    required this.people,
    required this.open,
    required this.doubles,
    required this.changes,
    required this.suggestions,
  });

  final List<PlanScene> scenes;

  /// By name.
  final List<PlanRow> people;

  /// The roles on stage nobody plays yet.
  final List<PlanRow> open;
  final List<DoubleRole> doubles;
  final List<QuickChange> changes;
  final List<CastSuggestion> suggestions;

  bool get isEmpty => people.isEmpty && open.isEmpty;

  /// Whether somebody is only imagined in a part.
  bool get hasWishes =>
      people.any((row) => row.roles.any((r) => r.origin == PartOrigin.wish));

  /// Every word that is not in the script already, for finding a typeface.
  Iterable<String> get names => people.map((p) => p.name);

  factory EnsemblePlan.of(ScriptSource played, EnsembleCast cast) =>
      _Planner(played, cast).plan();
}

/// Writes who plays a part into the cast list of the script; a part it does
/// not have yet is added.
void castPart(ScriptEditor editor, SourceRole role, Player player) =>
    editor.together(() {
      final id = DirectionReader.isUnlisted(role)
          ? editor.roleNamed(role.name)
          : role.id;
      editor.updateRole(id, actor: player.name);
    });

/// The order of the cast list, with the parts of one name by their number
/// where the first of them stands.
List<SourceRole> _byNumber(Iterable<SourceRole> roles) {
  final first = <String, int>{};
  final places = {
    for (final (i, role) in roles.indexed)
      role: switch (numberedName(role.name)) {
        (:final name, :final number) => (first[name] ??= i, number),
        null => (i, 0),
      },
  };
  return places.keys.toList()..sort((a, b) {
    final (x, y) = (places[a]!, places[b]!);
    return x.$1 == y.$1 ? x.$2.compareTo(y.$2) : x.$1.compareTo(y.$1);
  });
}

class _Planner {
  _Planner(this.played, this.cast) {
    casts = {for (final role in played.roles) role.id: ?cast.of(role)};
    final outside = <String, Player>{
      for (final c in casts.values)
        if (c.player.personId == null) c.player.key: c.player,
    };
    reader = DirectionReader(
      played.roles,
      PeopleNames([
        for (final m in cast.members) EnsembleCast._member(m),
        ...outside.values,
      ]),
    );
  }
  final ScriptSource played;
  final EnsembleCast cast;
  late final Map<String, Cast> casts;
  late final DirectionReader reader;

  final parts = <String, Map<String, ScenePart>>{};
  final groups = <String, Map<String, SceneGroup>>{};

  /// Role ids by block, where a line does not say them itself.
  final named = <String, Set<String>>{};

  /// Parts that are not in the cast list.
  final extra = <String, SourceRole>{};
  final suggested = <String, CastSuggestion>{};

  /// People named in a direction without a part, to be looked at last.
  final loose =
      <({int at, SourceBlock block, PersonPlace place, String action})>[];

  ScenePart _part(int at, SourceBlock block, SourceRole role) {
    if (DirectionReader.isUnlisted(role)) extra[role.id] = role;
    return (parts[block.sceneId] ??= {})[role.id] ??= ScenePart._(
      role,
      casts[role.id],
      block.id,
      at,
    );
  }

  SceneGroup _group(SourceBlock block, String name) =>
      (groups[block.sceneId] ??= {})[name] ??= SceneGroup._(name, block.id);

  EnsemblePlan plan() {
    final roles = {for (final r in played.roles) r.id: r};
    for (final role in played.roles) {
      if (reader.calledBy(role) case final called?) {
        final line = played.blocks
            .where((b) => b.roles.contains(role.id))
            .firstOrNull;
        _suggest(role, called, StageAction(line?.id ?? '', role.name));
      }
    }
    for (final (at, block) in played.blocks.indexed) {
      switch (block.kind) {
        case BlockKind.dialogue:
          for (final id in block.roles.toSet()) {
            final role = roles[id];
            if (role == null) continue;
            if (isGroupSpeaker(role.name) && !casts.containsKey(id)) {
              _group(block, roleName(role.name))._lines++;
              continue;
            }
            _part(at, block, role)
              .._own = true
              .._lines += 1;
          }
          if (block.roles.length == 1) {
            final role = roles[block.roles.single];
            if (role != null && numberedName(role.name) != null) {
              if (reader.calledAtStart(block.text) case final called?) {
                _suggest(role, called, StageAction(block.id, block.text));
              }
            }
          }
        case BlockKind.direction:
          _direction(at, block);
        default:
      }
    }
    _people();
    _wholeEnsemble();
    return _finish();
  }

  void _direction(int at, SourceBlock block) {
    if (block.text.trim().isEmpty) return;
    final reading = reader.read(block.text);
    final (:parts, groups: all, :people) = reading;
    if (parts.isEmpty && all.isEmpty && people.isEmpty) return;
    final sentences = _Sentences(block.text, [
      for (final p in parts) (p.start, p.end),
      for (final g in all) (g.start, g.end),
      for (final p in people) (p.start, p.end),
    ]);
    for (final place in parts) {
      final action = sentences.about(place.start, place.end);
      _part(at, block, place.role)
        .._own = true
        .._act(at, block.id, action);
      (named[block.id] ??= {}).add(place.role.id);
      if (place.called case final called?) {
        _suggest(
          place.role,
          called,
          StageAction(block.id, sentences.whole(place.start)),
        );
      }
    }
    for (final place in all) {
      _group(block, place.name)._actions.add((
        at,
        StageAction(block.id, sentences.about(place.start, place.end)),
      ));
    }
    for (final place in people) {
      loose.add((
        at: at,
        block: block,
        place: place,
        action: sentences.about(place.start, place.end),
      ));
    }
  }

  void _suggest(SourceRole role, Called called, StageAction at) {
    // What somebody has decided stays; a wish is no decision.
    final now = casts[role.id];
    if (now != null && now.origin != PartOrigin.wish) return;
    final before = suggested[role.id];
    var people = called.people, written = called.text;
    if (before != null) {
      // 'Kim' and further on 'Kim Beispiel'; or two that do not agree.
      final both = [
        for (final p in before.people)
          if (people.any((other) => other.key == p.key)) p,
      ];
      written = both.length == before.people.length
          ? before.written
          : both.isNotEmpty
          ? written
          : '${before.written}, $written';
      people = both.isNotEmpty ? both : [...before.people, ...people];
    }
    suggested[role.id] = CastSuggestion(
      role: role,
      written: written,
      people: people,
      at: before?.at ?? at,
    );
  }

  /// A direction that names a person means the part of the ensemble they
  /// have. Whoever has none is suggested for one.
  void _people() {
    final own = <String, List<SourceRole>>{};
    for (final role in played.roles) {
      if (casts[role.id] case (:final player, origin: _)?
          when isEnsemblePart(role.name)) {
        (own[player.key] ??= []).add(role);
      }
    }
    final waiting = {
      for (final s in suggested.values)
        for (final p in s.people) p.key,
    };
    final people = <String, CastSuggestion>{};
    for (final (:at, :block, :place, :action) in loose) {
      final player = place.people.length == 1 ? place.people.single : null;
      final has = own[player?.key];
      if (has == null) {
        if (place.people.any((p) => waiting.contains(p.key))) continue;
        people.putIfAbsent(
          player?.key ?? 'text:${normalizeName(place.text)}',
          () => CastSuggestion(
            written: place.text,
            people: place.people,
            at: StageAction(block.id, _Sentences.flat(block.text)),
          ),
        );
        continue;
      }
      final here = [
        for (final role in has)
          if (parts[block.sceneId]?[role.id]?.own ?? false) role,
      ];
      final role = here.length == 1
          ? here.single
          : has.length == 1
          ? has.single
          // Which of them it is, nobody has said.
          : SourceRole(
              id: 'unlisted:$ensembleName/${player!.key}',
              name: ensembleName,
            );
      if (!played.roles.contains(role)) {
        casts[role.id] = (player: player!, origin: casts[has.first.id]!.origin);
      }
      _part(at, block, role)
        .._own = true
        .._act(at, block.id, action);
      (named[block.id] ??= {}).add(role.id);
    }
    if (people.isEmpty) return;
    final open = [
      for (final role in _byNumber({...played.roles, ...extra.values}))
        if (numberedName(role.name)?.name == ensembleName &&
            !casts.containsKey(role.id) &&
            !suggested.containsKey(role.id))
          role,
    ];
    final name = reader.nextPart;
    final choices = [...open, SourceRole(id: 'unlisted:$name', name: name)];
    for (final MapEntry(:key, value: s) in people.entries) {
      suggested[key] = CastSuggestion(
        written: s.written,
        people: s.people,
        at: s.at,
        choices: choices,
      );
    }
  }

  /// 'ENSEMBLE' is everybody who is part of it, except who is on stage as
  /// somebody else.
  void _wholeEnsemble() {
    for (final MapEntry(key: scene, value: called) in groups.entries) {
      final here = parts[scene] ??= {};
      for (final group in called.values) {
        final members = _byNumber(reader.partsOf(group.name));
        if (members.isEmpty) continue;
        final busy = {
          for (final part in here.values)
            if (part.cast case (:final player, origin: _)?)
              if (!members.contains(part.role)) player.key,
        };
        final along = <ScenePart>[];
        for (final role in members) {
          final part = here[role.id];
          if (part == null && busy.contains(casts[role.id]?.player.key)) {
            continue;
          }
          final it =
              part ??
              (here[role.id] = ScenePart._(
                role,
                casts[role.id],
                group.blockId,
                1 << 30,
              ));
          if (DirectionReader.isUnlisted(role)) extra[role.id] = role;
          it._together += group.lines;
          for (final (at, action) in group._actions) {
            it._act(at, action.blockId, action.text);
            (named[action.blockId] ??= {}).add(role.id);
          }
          if (part == null) along.add(it);
        }
        group._parts = along;
      }
      // 'ALLE' brings nobody on stage; whoever is there anyway joins in.
      for (final group in called.values.where((g) => g.name == 'ALLE')) {
        for (final part in here.values) {
          part._together += group.lines;
          for (final (at, action) in group._actions) {
            part._act(at, action.blockId, action.text);
          }
        }
      }
    }
  }

  EnsemblePlan _finish() {
    // Lines of the whole ensemble bring its parts on stage as well.
    final groupOf = {
      for (final role in played.roles)
        if (isGroupSpeaker(role.name) && !casts.containsKey(role.id))
          role.id: roleName(role.name),
    };
    if (groupOf.isNotEmpty) {
      for (final block in played.blocks) {
        for (final id in block.roles) {
          final name = groupOf[id];
          if (name == null) continue;
          for (final role in reader.partsOf(name)) {
            if (parts[block.sceneId]?.containsKey(role.id) ?? false) {
              (named[block.id] ??= {}).add(role.id);
            }
          }
        }
      }
    }
    final all = _byNumber([...played.roles, ...extra.values]);
    final scenes = <PlanScene>[];
    final stays =
        <String, List<({SourceScene scene, List<ScenePart> parts})>>{};
    for (final scene in played.scenes) {
      final here = (parts[scene.id]?.values.toList() ?? [])
        ..sort((a, b) => a._first.compareTo(b._first));
      final byRow = <String, List<ScenePart>>{};
      for (final part in here) {
        part._actions.sort((a, b) => a.$1.compareTo(b.$1));
        final row = part.cast?.player.key ?? 'open:${part.role.id}';
        (byRow[row] ??= []).add(part);
      }
      for (final MapEntry(:key, :value) in byRow.entries) {
        (stays[key] ??= []).add((scene: scene, parts: value));
      }
      scenes.add(
        PlanScene(scene, [
          for (final part in here)
            if (part.own) part,
        ], groups[scene.id]?.values.toList() ?? const []),
      );
    }

    final rows = <String, PlanRow>{};
    final open = <PlanRow>[];
    for (final role in all) {
      final c = casts[role.id];
      if (c == null) {
        if (stays['open:${role.id}'] case final stays?) {
          open.add(PlanRow(roles: [(role: role, origin: null)], stays: stays));
        }
        continue;
      }
      final key = c.player.key;
      (rows[key] ??= PlanRow(
        player: c.player,
        roles: [],
        stays: stays[key] ?? const [],
      )).roles.add((role: role, origin: c.origin));
    }
    final names = {
      for (final row in rows.entries) row.key: normalizeName(row.value.name),
    };
    final check = checkCasting(
      ScriptSource(
        productionId: played.productionId,
        roles: all,
        scenes: played.scenes,
        blocks: played.blocks,
      ),
      (role) => casts[role.id]?.player,
      presence: StagePresence.reading(played, named),
    );
    return EnsemblePlan._(
      scenes: scenes,
      people: [
        for (final key
            in rows.keys.toList()
              ..sort((a, b) => names[a]!.compareTo(names[b]!)))
          rows[key]!,
      ],
      open: open,
      doubles: check.doubles,
      changes: check.changes,
      suggestions: suggested.values.toList(),
    );
  }
}

/// The sentences of a direction.
class _Sentences {
  _Sentences(String text, this._named) : _text = text {
    var from = 0;
    for (final m in _end.allMatches(text)) {
      if (!text.substring(m.start, m.end).contains('\n') &&
          _short.hasMatch(text.substring(from, m.start + 1))) {
        continue;
      }
      _ranges.add((from, m.end));
      from = m.end;
    }
    _ranges.add((from, text.length));
  }
  final String _text;

  /// Everybody the text names.
  final List<(int, int)> _named;
  final _ranges = <(int, int)>[];

  static final _end = RegExp(
    r'(?:[.!?…]+[)»“”"‘’]*[ \t]+(?=[\p{Lu}„»"(])|\s*\n\s*)',
    unicode: true,
  );

  /// 'z. B.', 'Dr.' and 'Kim B.' end no sentence.
  static final _short = RegExp(
    r'(?:^|[^\p{L}])(?:\p{L}|ca|evtl|bzw|usw|Nr|Dr|Hr|Fr|St|inkl|ggf)\.$',
    caseSensitive: false,
    unicode: true,
  );
  static final _spaces = RegExp(r'\s+');
  static final _goesOn = RegExp(
    r'(?:Er|Sie|Es|Dann|Danach|Dabei|Anschließend|Dort)(?!\p{L})',
    unicode: true,
  );
  static final _article = RegExp(
    r'^[(\s]*(?:(?:Der|Die|Das)\s+)?$',
    caseSensitive: false,
  );
  static final _verb = RegExp(
    r'^\s*,?\s*(\p{Ll}.*)$',
    unicode: true,
    dotAll: true,
  );
  static final _alone = RegExp(r'^\((.*)\)$', dotAll: true);

  static String flat(String text) => text.replaceAll(_spaces, ' ').trim();

  static String _bare(String text) {
    var plain = flat(text);
    if (_alone.firstMatch(plain) case final m? when !m[1]!.contains('(')) {
      plain = m[1]!.trim();
    }
    // One left open where the sentence was cut out of brackets.
    if (plain.startsWith('(') && !plain.contains(')')) {
      plain = plain.substring(1).trim();
    }
    if (plain.endsWith(')') && !plain.contains('(')) {
      plain = plain.substring(0, plain.length - 1).trim();
    }
    return plain.endsWith('.') && !plain.endsWith('..')
        ? plain.substring(0, plain.length - 1)
        : plain;
  }

  int _at(int start) => _ranges.indexWhere((r) => start < r.$2);
  bool _names((int, int) range, [int? but]) =>
      _named.any((n) => n.$1 >= range.$1 && n.$1 < range.$2 && n.$1 != but);

  /// The sentence around [start].
  String whole(int start) {
    final (from, to) = _ranges[_at(start)];
    return _bare(_text.substring(from, to));
  }

  /// What the one named from [start] to [end] does: 'trägt das Tablett
  /// herein' where the sentence begins with them, else all of it.
  String about(int start, int end) {
    final at = _at(start), range = _ranges[at];
    if (_names(range, start)) return whole(start);
    // Nobody else is in it: 'Er stolpert' goes on about them.
    var to = range.$2;
    for (final next in _ranges.skip(at + 1)) {
      if (_goesOn.matchAsPrefix(_text, next.$1) == null || _names(next)) break;
      to = next.$2;
    }
    final before = _text.substring(range.$1, start);
    final rest = _verb.firstMatch(_text.substring(end, to));
    return rest != null && _article.hasMatch(before)
        ? _bare(rest[1]!)
        : _bare(_text.substring(range.$1, to));
  }
}

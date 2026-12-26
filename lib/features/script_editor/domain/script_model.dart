import 'dart:math';

import '../../../core/json.dart';
import 'script_ops.dart';
import 'script_source.dart';

/// How an update finds out that somebody else changed the same field.
enum OpCheck {
  /// By what the field held when the change was made ([UpdateOp.was]).
  before,

  /// By the entry's `rev`, as the server does; gives new ones.
  rev,

  /// Not at all: the server has already taken the change.
  accepted,
}

/// What came of a [ScriptOp].
class OpResult {
  const OpResult({
    this.op,
    this.also = const [],
    this.reason,
    this.conflict,
    this.undo = const [],
    this.blocks = const [],
    this.structure = false,
    this.drafts = const [],
    this.notes = false,
    this.cards = false,
  });

  /// As it was applied: without what is missing and at the place actually
  /// used. Null when nothing changed.
  final ScriptOp? op;

  /// What else happened with it. The server says so in its batches; sending
  /// [op] is enough.
  final List<ScriptOp> also;

  /// Why it was refused, in the server's words: `conflict`, `missing`,
  /// `used` (a role with lines), `duplicate` (two roles of one name),
  /// `exists` or `invalid`.
  final String? reason;

  /// The part of an update that somebody else's change stands against; with
  /// [OpCheck.before] the other fields are still taken over.
  final UpdateOp? conflict;

  /// Takes the change back, in this order.
  final List<ScriptOp> undo;

  /// The blocks whose content changed.
  final List<String> blocks;

  /// Whether the order of anything, a kind, a speaker, a scene or a role
  /// changed. Of the free text of a scene only that it is there or not.
  final bool structure;

  /// The scenes whose free text changed.
  final List<String> drafts;

  /// Whether a note changed.
  final bool notes;

  /// Whether a card of the story changed.
  final bool cards;
  bool get changed => op != null;
}

const _missing = OpResult(reason: 'missing');

/// A script that can be changed in place. Changing a line costs the same
/// however long the script is.
class ScriptModel {
  ScriptModel.of(ScriptSource source)
    : productionId = source.productionId,
      seq = source.seq,
      _roles = {for (final r in source.roles) r.id: r},
      _scenes = {for (final s in source.scenes) s.id: s},
      _sceneOrder = [for (final s in source.scenes) s.id],
      _lines = {for (final s in source.scenes) s.id: []},
      _blocks = {for (final b in source.blocks) b.id: b},
      _notes = {for (final n in source.notes) n.id: n},
      _cards = {for (final c in source.cards) c.id: c},
      _gone = {},
      _merged = {},
      _deleted = {},
      _fieldRevs = {} {
    for (final b in source.blocks) {
      _lines[b.sceneId]?.add(b.id);
    }
  }
  ScriptModel._copy(ScriptModel other)
    : productionId = other.productionId,
      seq = other.seq,
      _roles = {...other._roles},
      _scenes = {...other._scenes},
      _sceneOrder = [...other._sceneOrder],
      _lines = {
        for (final e in other._lines.entries) e.key: [...e.value],
      },
      _blocks = {...other._blocks},
      _notes = {...other._notes},
      _cards = {...other._cards},
      _gone = {...other._gone},
      _merged = {...other._merged},
      _deleted = {...other._deleted},
      _fieldRevs = {
        for (final e in other._fieldRevs.entries) e.key: {...e.value},
      };

  final String productionId;
  int seq;
  final Map<String, SourceRole> _roles;
  final Map<String, SourceScene> _scenes;
  final List<String> _sceneOrder;
  final Map<String, List<String>> _lines;
  final Map<String, SourceBlock> _blocks;
  final Map<String, SourceNote> _notes;
  final Map<String, StoryCard> _cards;

  /// What stood before a block or scene when it left its place, so that
  /// something put after it still finds the nearest place.
  final Map<String, String?> _gone;

  /// Merged roles and the one each went into.
  final Map<String, String> _merged;

  /// Deleted entries as they were. With [OpCheck.rev] one that comes back
  /// goes on counting, so that nothing written before slips through.
  final Map<String, JsonMap> _deleted;

  /// With [OpCheck.rev]: when each field was last changed.
  final Map<String, Map<String, int>> _fieldRevs;

  /// With [OpCheck.rev]: the fields changed by the batch being applied; its
  /// changes never stand against each other.
  final _touched = <String>{};

  ScriptModel copy() => ScriptModel._copy(this);

  ScriptSource get source => ScriptSource(
    productionId: productionId,
    seq: seq,
    roles: List.unmodifiable(_roles.values),
    scenes: List.unmodifiable([for (final id in sceneOrder) _scenes[id]!]),
    blocks: List.unmodifiable([
      for (final scene in sceneOrder)
        for (final id in _lines[scene]!) _blocks[id]!,
    ]),
    notes: List.unmodifiable(_notes.values),
    cards: List.unmodifiable(_cards.values),
  );

  SourceBlock? block(String id) => _blocks[id];
  SourceScene? scene(String id) => _scenes[id];

  /// Whether a scene has this id, or had it.
  bool knowsScene(String id) =>
      _scenes.containsKey(id) || _deleted.containsKey(id);
  SourceRole? role(String id) => _roles[id];
  Iterable<SourceRole> get roles => _roles.values;
  SourceNote? note(String id) => _notes[id];
  Iterable<SourceNote> get noteList => _notes.values;
  StoryCard? card(String id) => _cards[id];
  Iterable<StoryCard> get cards => _cards.values;
  Iterable<SourceBlock> get blocks => _blocks.values;

  /// The scenes that are played, then the parked ones; not to be changed.
  List<String> get sceneOrder => _sceneOrder;
  Iterable<String> get playedScenes =>
      _sceneOrder.where((id) => !_scenes[id]!.parked);

  /// The ids of the blocks of [sceneId] in order; not to be changed.
  List<String> linesOf(String sceneId) => _lines[sceneId] ?? const [];

  /// The block before [id] in its scene.
  String? blockBefore(String id) {
    final lines = linesOf(_blocks[id]!.sceneId), index = lines.indexOf(id);
    return index > 0 ? lines[index - 1] : null;
  }

  OpResult apply(ScriptOp op, {OpCheck check = OpCheck.before}) => switch (op) {
    UpdateOp() => _update(op, check),
    BlockInsert() => _insertBlock(op, check),
    BlockMove() => _moveBlocks(op),
    BlockDelete() => _deleteBlocks(op),
    SceneInsert() => _insertScene(op, check),
    SceneMove() => _moveScene(op),
    SceneDelete() => _deleteScene(op),
    SceneRenumber() => _renumber(check),
    RoleInsert() => _insertRole(op, check),
    RoleMerge() => _mergeRoles(op, check),
    RoleDelete() => _deleteRole(op),
    NoteInsert() => _insertNote(op, check),
    NoteDelete() => _deleteNote(op),
    CardInsert() => _insertCard(op, check),
    CardDelete() => _deleteCard(op),
    UnknownOp() => const OpResult(reason: 'unknown'),
  };

  /// Any entry as in JSON.
  JsonMap? entry(EntryType type, String id) => switch (type) {
    EntryType.block => _blocks[id]?.toJson(),
    EntryType.scene => _scenes[id]?.toJson(),
    EntryType.role => _roles[id]?.toJson(),
    EntryType.note => _notes[id]?.toJson(),
    EntryType.card => _cards[id]?.toFullJson(),
  };

  OpResult _update(UpdateOp op, OpCheck check) {
    final before = entry(op.type, op.id);
    if (before == null) return _missing;
    final rev = intValue(before['rev']);
    final set = {...op.set};
    var expected = op.was;
    if (check != OpCheck.accepted) {
      switch (op.type) {
        case EntryType.block:
          // Only a spoken line has speakers.
          if ((set['kind'] ?? before['kind']) != BlockKind.dialogue.name) {
            if (set.containsKey('roles') ||
                (before['roles'] as List).isNotEmpty) {
              set['roles'] = <String>[];
            }
          } else if (set['roles'] case final List<Object?> wanted
              when wanted.isNotEmpty) {
            final known = _known(wanted);
            if (known.isEmpty) {
              set.remove('roles');
              if (set.isEmpty) return _missing;
            } else {
              set['roles'] = known;
            }
          }
        case EntryType.scene:
          // A parked scene has no number.
          if ((set['parked'] ?? before['parked']) == true &&
              (set.containsKey('number') || before['number'] != '')) {
            set['number'] = '';
          }
        case EntryType.role when set.containsKey('name'):
          final name = set['name'] as String;
          if (roleName(name).isEmpty) return const OpResult(reason: 'invalid');
          if (name != before['name'] && named(name, except: op.id) != null) {
            return const OpResult(reason: 'duplicate');
          }
        case EntryType.card:
          set.addAll(_followRoles(op.id, op.set));
          expected = {...expected, ..._followRoles(op.id, expected)};
        default:
      }
    }
    final against = <String>{
      if (check != OpCheck.accepted)
        // The texts last: one of them may be a whole scene.
        for (final field in set.keys)
          if ((check == OpCheck.before
                  ? expected.containsKey(field) &&
                        !sameForServer(field, before[field], expected[field])
                  : (_fieldRevs[op.id]?[field] ?? 0) > op.rev &&
                        !_touched.contains('${op.id}/$field')) &&
              !sameForServer(field, before[field], set[field]))
            field,
    };
    // What a line is and who speaks it only make sense together.
    if (against.contains('kind') || against.contains('roles')) {
      against.addAll(const ['kind', 'roles'].where(set.containsKey));
    }
    final conflict = against.isEmpty
        ? null
        : UpdateOp(
            op.type,
            op.id,
            rev: op.rev,
            set: {for (final f in against) f: set[f]},
            was: {
              for (final f in against)
                if (expected.containsKey(f)) f: expected[f],
            },
          );
    if (conflict != null && check == OpCheck.rev) {
      return OpResult(reason: 'conflict', conflict: conflict);
    }
    final changed = {
      for (final e in set.entries)
        if (!against.contains(e.key) && !sameField(before[e.key], e.value))
          e.key: e.value,
    };
    final next = switch (check) {
      OpCheck.accepted => op.rev > 0 ? op.rev : rev,
      OpCheck.rev => rev + (changed.isEmpty ? 0 : 1),
      OpCheck.before => rev,
    };
    if (changed.isEmpty) {
      if (next != rev) _put(op.type, {...before, 'rev': next});
      return OpResult(
        reason: conflict == null ? null : 'conflict',
        conflict: conflict,
      );
    }
    _put(op.type, {...before, ...changed, 'rev': next});
    if (check == OpCheck.rev) {
      changed.keys.forEach(_stamp(op.id, next));
    }
    final was = {for (final f in changed.keys) f: before[f]};
    // Parked or fetched back, a scene goes to the end of its part.
    ScriptOp? moved, back;
    if (changed.containsKey('parked') && check != OpCheck.accepted) {
      final from = _sceneOrder.indexOf(op.id);
      back = SceneMove(op.id, from == 0 ? null : _sceneOrder[from - 1]);
      _sceneOrder.removeAt(from);
      final index = changed['parked'] == true
          ? _sceneOrder.length
          : _playedCount;
      _sceneOrder.insert(index, op.id);
      moved = SceneMove(op.id, index == 0 ? null : _sceneOrder[index - 1]);
    }
    return OpResult(
      op: UpdateOp(op.type, op.id, rev: next, set: changed, was: was),
      also: [?moved],
      reason: conflict == null ? null : 'conflict',
      conflict: conflict,
      undo: [
        UpdateOp(op.type, op.id, set: was, was: changed),
        ?back,
      ],
      blocks: op.type == EntryType.block ? [op.id] : const [],
      structure: switch (op.type) {
        EntryType.block =>
          changed.containsKey('kind') || changed.containsKey('roles'),
        EntryType.note || EntryType.card => false,
        // Typing on a free page changes nothing around it.
        EntryType.scene =>
          changed.length > 1 ||
              !changed.containsKey('draft') ||
              _scenes[op.id]!.isFree != ('${was['draft']}'.trim() != ''),
        EntryType.role => true,
      },
      drafts: changed.containsKey('draft') ? [op.id] : const [],
      notes: op.type == EntryType.note,
      cards: op.type == EntryType.card,
    );
  }

  /// Remembers when a field of [id] was changed.
  void Function(String field) _stamp(String id, int rev) => (field) {
    (_fieldRevs[id] ??= {})[field] = rev;
    _touched.add('$id/$field');
  };

  /// Takes an entry out for good.
  void _drop(EntryType type, String id) {
    _deleted[id] = entry(type, id)!;
    switch (type) {
      case EntryType.block:
        _blocks.remove(id);
      case EntryType.scene:
        _scenes.remove(id);
      case EntryType.role:
        _roles.remove(id);
      case EntryType.note:
        _notes.remove(id);
      case EntryType.card:
        _cards.remove(id);
    }
  }

  /// Puts a new entry in, or one that was deleted and comes back.
  void _add(EntryType type, JsonMap json, OpCheck check) {
    final id = json['id'] as String;
    final old = check == OpCheck.rev ? _deleted[id] : null;
    if (old == null) {
      _put(type, intValue(json['rev']) > 0 ? json : {...json, 'rev': 1});
      return;
    }
    final rev = intValue(old['rev']) + 1;
    _put(type, {...json, 'rev': rev});
    for (final field in json.keys) {
      if (field == 'rev' || sameField(old[field], json[field])) continue;
      (_fieldRevs[id] ??= {})[field] = rev;
    }
  }

  void _put(EntryType type, JsonMap json) {
    final id = json['id'] as String;
    switch (type) {
      case EntryType.block:
        _blocks[id] = SourceBlock.fromJson(json);
      case EntryType.scene:
        _scenes[id] = SourceScene.fromJson(json);
      case EntryType.role:
        _roles[id] = SourceRole.fromJson(json);
      case EntryType.note:
        _notes[id] = SourceNote.fromJson(json);
      case EntryType.card:
        _cards[id] = StoryCard.fromJson(json);
    }
  }

  /// How many scenes are not parked; they stand first.
  int get _playedCount => playedScenes.length;

  /// The role [id] stands for now: itself, or the one it was merged into.
  String? _role(Object? id) {
    var now = id;
    for (var i = 0; i <= _merged.length; i++) {
      if (_roles.containsKey(now)) return now! as String;
      now = _merged[now];
    }
    return null;
  }

  /// Whatever is said of the role [from] from now on is about [into]: somebody
  /// else had added it first.
  void alias(String from, String into) {
    if (!_roles.containsKey(from) && from != into) _merged[from] = into;
  }

  /// `role` and `links` of the card [id] with the roles that others went into
  /// meanwhile, as if it had been there; like `followRoles` of the server.
  JsonMap _followRoles(String id, JsonMap fields) {
    if (_merged.isEmpty) return const {};
    String? into(String role) => _roles.containsKey(role) ? null : _role(role);
    return {
      if (fields['role'] case final String role)
        if (into(role) case final now?) 'role': _hasSheet(now, id) ? '' : now,
      if (fields['links'] case final List<Object?> links)
        'links': {
          for (final link in links)
            if ('$link'.startsWith('role:'))
              'role:${into('$link'.substring(5)) ?? '$link'.substring(5)}'
            else
              '$link',
        }.toList(),
    };
  }

  /// Whether the role has a sheet other than the card [except].
  bool _hasSheet(String role, [String? except]) => _cards.values.any(
    (c) => c.kind == CardKind.figure && c.role == role && c.id != except,
  );

  /// Those of [ids] that are roles.
  List<String> _known(Iterable<Object?> ids) =>
      {for (final id in ids) ?_role(id)}.toList();

  /// The role called [name]; the server also takes the id for a name.
  SourceRole? named(String name, {String? except}) {
    final key = roleName(name);
    SourceRole? byId;
    for (final role in _roles.values) {
      if (role.id == except) continue;
      if (roleName(role.name) == key) return role;
      if (roleName(role.id) == key) byId ??= role;
    }
    return byId;
  }

  static String _place(String? sceneId, String id) => '${sceneId ?? ''}/$id';

  /// Where in [list] something put after [after] goes; the nearest place
  /// left when that is gone, the end when it was never there.
  int _index(List<String> list, String? sceneId, String? after) {
    var anchor = after;
    for (var i = 0; i <= _gone.length; i++) {
      if (anchor == null) return 0;
      final index = list.indexOf(anchor);
      if (index >= 0) return index + 1;
      final place = _place(sceneId, anchor);
      if (!_gone.containsKey(place)) return list.length;
      anchor = _gone[place];
    }
    return list.length;
  }

  /// Where a scene goes that stands after [after]: a played one never behind
  /// a parked one, a parked one never before a played one.
  int _sceneIndex(String? after, {required bool parked}) {
    final index = _index(_sceneOrder, null, after), played = _playedCount;
    return parked ? max(index, played) : min(index, played);
  }

  /// Takes [ids] out of their scenes. Returns them in playing order with the
  /// scene and the block before each.
  List<({String id, String sceneId, String? after})> _takeOut(
    Iterable<String> ids,
  ) {
    final byScene = <String, Set<String>>{};
    for (final id in ids) {
      final block = _blocks[id];
      if (block != null) (byScene[block.sceneId] ??= {}).add(id);
    }
    final taken = <({String id, String sceneId, String? after})>[];
    for (final sceneId
        in byScene.length < 2
            ? byScene.keys.toList()
            : _sceneOrder.where(byScene.containsKey).toList()) {
      final wanted = byScene[sceneId]!, lines = _lines[sceneId]!;
      String? before, kept;
      lines.removeWhere((id) {
        final take = wanted.contains(id);
        if (take) {
          taken.add((id: id, sceneId: sceneId, after: before));
          _gone[_place(sceneId, id)] = kept;
        } else {
          kept = id;
        }
        before = id;
        return take;
      });
    }
    return taken;
  }

  /// The answer to an insert of what is [there] already: the same again is
  /// fine, anything else is not.
  OpResult? _present(ScriptOp insert, Object? there) {
    if (there == null) return null;
    final now = switch (there) {
          SourceBlock() => BlockInsert(there, null),
          SourceScene() => SceneInsert(there, null),
          SourceRole() => RoleInsert(there),
          _ => NoteInsert(there as SourceNote),
        }.fields,
        fields = insert.fields;
    return fields.keys.every(
          (f) =>
              const {'after', 'on', 'target'}.contains(f) ||
              sameField(fields[f], now[f]),
        )
        ? const OpResult()
        : const OpResult(reason: 'exists');
  }

  OpResult _insertBlock(BlockInsert op, OpCheck check) {
    final block = op.block, lines = _lines[block.sceneId];
    if (lines == null) return _missing;
    final roles = block.kind != BlockKind.dialogue
        ? const <String>[]
        : check == OpCheck.accepted
        ? block.roles
        : _known(block.roles);
    final put = sameField(roles, block.roles)
        ? block
        : block.copyWith(roles: roles);
    if (_present(BlockInsert(put, null), _blocks[block.id]) case final there?) {
      return there;
    }
    final index = _index(lines, block.sceneId, op.after);
    _add(EntryType.block, put.toJson(), check);
    lines.insert(index, block.id);
    _gone.remove(_place(block.sceneId, block.id));
    return OpResult(
      op: BlockInsert(_blocks[block.id]!, index == 0 ? null : lines[index - 1]),
      undo: [
        BlockDelete([block.id]),
      ],
      blocks: [block.id],
      structure: true,
    );
  }

  OpResult _moveBlocks(BlockMove op) {
    final target = _lines[op.sceneId];
    final ids = [
      for (final id in {...op.ids})
        if (_blocks.containsKey(id)) id,
    ];
    if (target == null || ids.isEmpty) return _missing;
    final moving = ids.toSet();
    var after = op.after;
    // Put after one of themselves: after what stands before it.
    while (after != null && moving.contains(after)) {
      final index = target.indexOf(after), place = _place(op.sceneId, after);
      // It comes from another scene: then nobody knows the place.
      if (index < 0 && !_gone.containsKey(place)) break;
      after = index > 0
          ? target[index - 1]
          : index == 0
          ? null
          : _gone[place];
    }
    final before = [...target];
    final from = _takeOut(ids);
    final index = _index(target, op.sceneId, after);
    target.insertAll(index, ids);
    for (final id in ids) {
      _gone.remove(_place(op.sceneId, id));
      final block = _blocks[id]!;
      if (block.sceneId != op.sceneId) {
        _blocks[id] = block.copyWith(sceneId: op.sceneId);
      }
    }
    if (sameField(before, target) &&
        from.every((e) => e.sceneId == op.sceneId)) {
      return const OpResult();
    }
    final undo = <ScriptOp>[];
    for (final e in from) {
      if (undo.lastOrNull case BlockMove(
        :final ids,
        :final sceneId,
        :final after,
      ) when sceneId == e.sceneId && ids.last == e.after) {
        undo.last = BlockMove([...ids, e.id], sceneId, after);
      } else {
        undo.add(BlockMove([e.id], e.sceneId, e.after));
      }
    }
    return OpResult(
      op: BlockMove(ids, op.sceneId, index == 0 ? null : target[index - 1]),
      undo: undo,
      blocks: [
        for (final e in from)
          if (e.sceneId != op.sceneId) e.id,
      ],
      structure: true,
    );
  }

  OpResult _deleteBlocks(BlockDelete op) {
    final from = _takeOut(op.ids);
    if (from.isEmpty) return _missing;
    final undo = [for (final e in from) BlockInsert(_blocks[e.id]!, e.after)];
    for (final e in from) {
      _drop(EntryType.block, e.id);
    }
    return OpResult(
      op: BlockDelete([for (final e in from) e.id]),
      undo: undo,
      blocks: [for (final e in from) e.id],
      structure: true,
    );
  }

  OpResult _insertScene(SceneInsert op, OpCheck check) {
    final scene = op.scene.parked ? op.scene.copyWith(number: '') : op.scene;
    if (_present(SceneInsert(scene, null), _scenes[scene.id])
        case final there?) {
      return there;
    }
    var index = _sceneIndex(op.after, parked: scene.parked);
    // Behind a played scene, a parked one goes to the very end.
    if (scene.parked && index == _playedCount) index = _sceneOrder.length;
    _add(EntryType.scene, scene.toJson(), check);
    _sceneOrder.insert(index, scene.id);
    _lines[scene.id] = [];
    _gone.remove(_place(null, scene.id));
    return OpResult(
      op: SceneInsert(
        _scenes[scene.id]!,
        index == 0 ? null : _sceneOrder[index - 1],
      ),
      undo: [SceneDelete(scene.id)],
      structure: true,
      drafts: [if (scene.draft.isNotEmpty) scene.id],
    );
  }

  OpResult _moveScene(SceneMove op) {
    final from = _sceneOrder.indexOf(op.id);
    if (from < 0) return _missing;
    if (op.after == op.id) return const OpResult();
    final before = from == 0 ? null : _sceneOrder[from - 1];
    _sceneOrder.removeAt(from);
    _gone[_place(null, op.id)] = before;
    final index = _sceneIndex(op.after, parked: _scenes[op.id]!.parked);
    _gone.remove(_place(null, op.id));
    _sceneOrder.insert(index, op.id);
    if (index == from) return const OpResult();
    return OpResult(
      op: SceneMove(op.id, index == 0 ? null : _sceneOrder[index - 1]),
      undo: [SceneMove(op.id, before)],
      structure: true,
    );
  }

  OpResult _deleteScene(SceneDelete op) {
    final index = _sceneOrder.indexOf(op.id);
    if (index < 0) return _missing;
    final lines = _lines.remove(op.id)!;
    final before = index == 0 ? null : _sceneOrder[index - 1];
    final scene = _scenes[op.id]!;
    final undo = <ScriptOp>[
      SceneInsert(scene, before),
      // Inserted again it would come after the other parked ones.
      if (scene.parked &&
          index == _playedCount &&
          index < _sceneOrder.length - 1)
        SceneMove(op.id, before),
    ];
    String? last;
    for (final id in lines) {
      undo.add(BlockInsert(_blocks[id]!, last));
      _drop(EntryType.block, id);
      last = id;
    }
    _sceneOrder.removeAt(index);
    _drop(EntryType.scene, op.id);
    _gone[_place(null, op.id)] = before;
    return OpResult(
      op: op,
      undo: undo,
      blocks: lines,
      structure: true,
      drafts: [if (scene.draft.isNotEmpty) scene.id],
    );
  }

  OpResult _renumber(OpCheck check) {
    final undo = <ScriptOp>[];
    for (final (i, id) in playedScenes.toList().indexed) {
      final scene = _scenes[id]!, number = '${i + 1}';
      if (scene.number == number) continue;
      final rev = scene.rev + (check == OpCheck.before ? 0 : 1);
      _scenes[id] = scene.copyWith(number: number, rev: rev);
      if (check == OpCheck.rev) _stamp(id, rev)('number');
      undo.add(
        UpdateOp(
          EntryType.scene,
          id,
          set: {'number': scene.number},
          was: {'number': number},
        ),
      );
    }
    return undo.isEmpty
        ? const OpResult()
        : OpResult(op: const SceneRenumber(), undo: undo, structure: true);
  }

  OpResult _insertRole(RoleInsert op, OpCheck check) {
    final role = op.role;
    if (_present(op, _roles[role.id]) case final there?) return there;
    if (check != OpCheck.accepted) {
      if (roleName(role.name).isEmpty) return const OpResult(reason: 'invalid');
      final taken = named(role.name);
      if (taken != null) {
        // Two people added the same role at once: what follows for the new
        // one goes to the first.
        if (roleName(taken.name) == roleName(role.name)) {
          _merged[role.id] = taken.id;
        }
        return const OpResult(reason: 'duplicate');
      }
    }
    _merged.remove(role.id);
    _add(EntryType.role, role.toJson(), check);
    return OpResult(
      op: RoleInsert(_roles[role.id]!),
      undo: [RoleDelete(role.id)],
      structure: true,
    );
  }

  OpResult _mergeRoles(RoleMerge op, OpCheck check) {
    final from = _roles[op.from], into = _roles[_role(op.into)];
    // Somebody else has merged the two already.
    if (from == null && into != null && _role(op.from) == into.id) {
      return const OpResult();
    }
    if (from == null || into == null) return _missing;
    if (from == into) return const OpResult(reason: 'invalid');
    final undo = <ScriptOp>[RoleInsert(from)], changed = <String>[];
    for (final scene in _sceneOrder) {
      for (final id in _lines[scene]!) {
        final block = _blocks[id]!;
        if (!block.roles.contains(op.from)) continue;
        final roles = {
          for (final r in block.roles) r == from.id ? into.id : r,
        }.toList();
        final rev = block.rev + (check == OpCheck.before ? 0 : 1);
        _blocks[id] = block.copyWith(roles: roles, rev: rev);
        if (check == OpCheck.rev) _stamp(id, rev)('roles');
        changed.add(id);
        undo.add(
          UpdateOp(
            EntryType.block,
            id,
            set: {'roles': block.roles},
            was: {'roles': roles},
          ),
        );
      }
    }
    _drop(EntryType.role, from.id);
    _merged[from.id] = into.id;
    // What the remaining role lacks comes with it.
    final set = {
      if (into.actor.isEmpty && from.actor.isNotEmpty) 'actor': from.actor,
      if (into.microphone.isEmpty && from.microphone.isNotEmpty)
        'microphone': from.microphone,
      if (from.description.isNotEmpty && from.description != into.description)
        'description': [
          if (into.description.isNotEmpty) into.description,
          from.description,
        ].join('\n\n'),
    };
    final filled = set.isEmpty || check == OpCheck.accepted
        ? null
        : _update(
            UpdateOp(EntryType.role, into.id, rev: into.rev, set: set),
            check,
          );
    final cards = check == OpCheck.accepted
        ? const <OpResult>[]
        : _relinkCards(from, into.id, check);
    return OpResult(
      op: RoleMerge(from.id, into.id),
      also: [?filled?.op, for (final card in cards) ?card.op],
      undo: [...undo, ...?filled?.undo, for (final card in cards) ...card.undo],
      blocks: changed,
      structure: true,
      cards: cards.isNotEmpty,
    );
  }

  /// What the story says about the role [from] now belongs to [into]. If that
  /// has a sheet already, the other one stays as a character without a role.
  List<OpResult> _relinkCards(SourceRole from, String into, OpCheck check) {
    final old = 'role:${from.id}', now = 'role:$into';
    var sheet = _hasSheet(into);
    final results = <OpResult>[];
    for (final card in [..._cards.values]) {
      final set = <String, Object?>{};
      if (card.kind == CardKind.figure && card.role == from.id) {
        set['role'] = sheet ? '' : into;
        if (sheet && card.title.isEmpty) set['title'] = from.name;
        sheet = true;
      }
      if (card.links.contains(old)) {
        set['links'] = {
          for (final link in card.links) link == old ? now : link,
        }.toList();
      }
      if (set.isEmpty) continue;
      results.add(
        _update(
          UpdateOp(EntryType.card, card.id, rev: card.rev, set: set),
          check,
        ),
      );
    }
    return results;
  }

  OpResult _deleteRole(RoleDelete op) {
    final role = _roles[op.id];
    if (role == null) return _missing;
    if (_blocks.values.any((b) => b.roles.contains(op.id))) {
      return const OpResult(reason: 'used');
    }
    _drop(EntryType.role, op.id);
    return OpResult(op: op, undo: [RoleInsert(role)], structure: true);
  }

  OpResult _insertNote(NoteInsert op, OpCheck check) {
    var note = op.note;
    if (_present(op, _notes[note.id]) case final there?) return there;
    if (check != OpCheck.accepted) {
      final target = note.on == NoteTarget.role
          ? _role(note.target)
          : note.target;
      if (target == null || !hasTarget(note.copyWith(target: target))) {
        return _missing;
      }
      if (target != note.target) note = note.copyWith(target: target);
    }
    _add(EntryType.note, note.toJson(), check);
    return OpResult(
      op: NoteInsert(_notes[note.id]!),
      undo: [NoteDelete(note.id)],
      notes: true,
    );
  }

  /// Whether what [note] is pinned to is still there.
  bool hasTarget(SourceNote note) => switch (note.on) {
    NoteTarget.block => _blocks,
    NoteTarget.scene => _scenes,
    NoteTarget.role => _roles,
  }.containsKey(note.target);

  OpResult _deleteNote(NoteDelete op) {
    final note = _notes[op.id];
    if (note == null) return _missing;
    _drop(EntryType.note, op.id);
    return OpResult(op: op, undo: [NoteInsert(note)], notes: true);
  }

  OpResult _insertCard(CardInsert op, OpCheck check) {
    final there = _cards[op.card.id];
    final card = check == OpCheck.accepted
        ? op.card
        : StoryCard.fromJson({
            ...op.card.toJson(),
            ..._followRoles(op.card.id, op.card.fields),
          });
    if (there != null) {
      // Somebody who says no more than what stands there already, is fine.
      return (check == OpCheck.accepted
              ? there.sameAs(card)
              : there.type == card.type &&
                    card.fields.entries.every(
                      (e) => sameField(e.value, there.fields[e.key]),
                    ))
          ? const OpResult()
          : const OpResult(reason: 'exists');
    }
    _add(EntryType.card, card.toFullJson(), check);
    return OpResult(
      op: CardInsert(_cards[card.id]!),
      undo: [CardDelete(card.id)],
      cards: true,
    );
  }

  OpResult _deleteCard(CardDelete op) {
    final card = _cards[op.id];
    if (card == null) return _missing;
    _drop(EntryType.card, op.id);
    return OpResult(op: op, undo: [CardInsert(card)], cards: true);
  }
}

/// An op the server's rules refuse; [current] is the entry as it is.
typedef RejectedOp = ({int index, String reason, JsonMap? current});

/// [ops] applied to [source] in order, by the rules of the server: a refused
/// one does not hold up the others.
({ScriptSource source, List<ScriptOp> applied, List<RejectedOp> rejected})
applyOps(ScriptSource source, List<ScriptOp> ops) {
  final model = ScriptModel.of(source);
  final (:applied, :rejected) = applyAll(model, ops);
  return (source: model.source, applied: applied, rejected: rejected);
}

/// [applyOps] on a [model] that goes on being used.
({List<ScriptOp> applied, List<RejectedOp> rejected}) applyAll(
  ScriptModel model,
  List<ScriptOp> ops,
) {
  final applied = <ScriptOp>[], rejected = <RejectedOp>[];
  model._touched.clear();
  for (final (index, op) in ops.indexed) {
    final result = model.apply(op, check: OpCheck.rev);
    applied.addAll([?result.op, ...result.also]);
    if (result.reason != null) {
      rejected.add((
        index: index,
        reason: result.reason!,
        current: op is UpdateOp ? model.entry(op.type, op.id) : null,
      ));
    }
  }
  return (applied: applied, rejected: rejected);
}

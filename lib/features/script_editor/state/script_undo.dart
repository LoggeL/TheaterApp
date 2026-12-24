import '../../../core/json.dart';
import '../domain/script_model.dart';
import '../domain/script_ops.dart';
import '../domain/story/story_card.dart';

/// One step of undo: what takes it back, in this order, and the block it was
/// in.
class UndoStep {
  UndoStep(this.ops, {required this.stamp, this.blockId});
  List<ScriptOp> ops;
  final String? blockId;

  /// What was written on the cards that [ops] takes away.
  Map<String, JsonMap> written = const {};

  /// How far [ForeignChanges] was when the step was made.
  final int stamp;

  /// While somebody types: the field, the last keystroke and how much has
  /// come together. Null once the step is complete.
  ({String field, DateTime at, int length, bool? growing})? typing;
}

/// What others changed while the script is open. Taking back one's own
/// changes must not take theirs with it.
class ForeignChanges {
  int stamp = 0;
  final _changed = <String, int>{}, _moved = <String, int>{};

  /// By card, what others have written there, field by field.
  final _fields = <String, Map<String, int>>{};

  bool changedSince(String id, int stamp) => (_changed[id] ?? 0) > stamp;
  bool movedSince(String id, int stamp) => (_moved[id] ?? 0) > stamp;

  void note(ScriptOp op) {
    stamp++;
    switch (op) {
      case UpdateOp(:final type, :final id, :final set):
        _changed[id] = stamp;
        if (type == EntryType.card) _wrote(id, set.keys);
      case BlockInsert(:final block):
        _changed[block.id] = _moved[block.id] = stamp;
      case BlockMove(:final ids):
        for (final id in ids) {
          _moved[id] = stamp;
        }
      case SceneMove(:final id):
        _moved[id] = stamp;
      case RoleMerge(:final into):
        _changed[into] = stamp;
      // The sheet of a role has the same id whoever begins it.
      case CardInsert(:final card):
        _changed[card.id] = stamp;
        _wrote(card.id, card.fields.keys);
      default:
    }
  }

  void _wrote(String id, Iterable<String> fields) {
    for (final field in fields) {
      (_fields[id] ??= {})[field] = stamp;
    }
  }

  /// The same from two states, when the changes between are not known.
  /// [shown] also has what was on its way.
  void compare(ScriptModel before, ScriptModel after, ScriptModel shown) {
    stamp++;
    void entry(String id, Object? was, Object? now, bool same) {
      if (was != null && now != null && !same) _changed[id] = stamp;
    }

    for (final now in after.blocks) {
      final was = before.block(now.id);
      if (was == null) continue;
      entry(now.id, was, now, sameContent(was, now));
      if (was.sceneId != now.sceneId) _moved[now.id] = stamp;
    }
    bool sameEntry(ScriptOp a, ScriptOp b) =>
        a.fields.entries.every((e) => sameField(e.value, b.fields[e.key]));
    for (final id in after.sceneOrder) {
      final was = before.scene(id), now = after.scene(id)!;
      if (was == null) continue;
      entry(
        id,
        was,
        now,
        sameEntry(SceneInsert(was, null), SceneInsert(now, null)),
      );
    }
    for (final now in after.roles) {
      final was = before.role(now.id);
      if (was == null) continue;
      entry(now.id, was, now, sameEntry(RoleInsert(was), RoleInsert(now)));
    }
    for (final now in after.cards) {
      final known = before.card(now.id), was = known ?? shown.card(now.id);
      if (was == null) continue;
      entry(now.id, was, now, was.sameAs(now));
      _wrote(now.id, [
        // What is only here was never theirs.
        for (final field in {...?known?.fields.keys, ...now.fields.keys})
          if (!sameField(was.fields[field], now.fields[field])) field,
      ]);
    }
  }

  /// What is left of [op], which takes back a change made at [since]: null
  /// when somebody else has worked on what it would remove or move. Of a card
  /// that is a sheet for all, what one has [written] there oneself goes.
  ScriptOp? allowed(
    ScriptOp op,
    int since,
    ScriptModel model, [
    Map<String, JsonMap> written = const {},
  ]) => switch (op) {
    // An update knows what it takes back (`UpdateOp.was`).
    UpdateOp() || SceneRenumber() || UnknownOp() || RoleMerge() => op,
    BlockInsert() ||
    SceneInsert() ||
    RoleInsert() ||
    NoteInsert() ||
    CardInsert() => op,
    BlockDelete(:final ids) => _some(
      ids,
      (id) => !changedSince(id, since),
      BlockDelete.new,
    ),
    BlockMove(:final ids, :final sceneId, :final after) => _some(
      ids,
      (id) => !movedSince(id, since),
      (left) => BlockMove(left, sceneId, after),
    ),
    SceneMove(:final id) => movedSince(id, since) ? null : op,
    SceneDelete(:final id) =>
      changedSince(id, since) || model.linesOf(id).isNotEmpty ? null : op,
    RoleDelete(:final id) => changedSince(id, since) ? null : op,
    NoteDelete(:final id) => changedSince(id, since) ? null : op,
    CardDelete(:final id) =>
      changedSince(id, since) ? _own(id, since, model, written[id]) : op,
  };

  ScriptOp? _own(String id, int since, ScriptModel model, JsonMap? written) {
    final now = model.card(id), others = _fields[id] ?? const {};
    if (now == null || written == null || !isSharedSheet(id)) return null;
    final empty = const StoryCard(id: '', type: '').toFullJson();
    final mine = {
      for (final MapEntry(key: field, :value) in written.entries)
        // The name and the link say whose sheet it is.
        if (empty.containsKey(field) &&
            !const {'title', 'role', 'scene'}.contains(field) &&
            (others[field] ?? 0) <= since &&
            sameField(now.fields[field], value))
          field: value,
    };
    return mine.isEmpty
        ? null
        : UpdateOp(
            EntryType.card,
            id,
            set: {for (final field in mine.keys) field: empty[field]},
            was: mine,
          );
  }

  static ScriptOp? _some(
    List<String> ids,
    bool Function(String id) test,
    ScriptOp Function(List<String> ids) make,
  ) {
    final left = ids.where(test).toList();
    return left.isEmpty ? null : make(left);
  }
}

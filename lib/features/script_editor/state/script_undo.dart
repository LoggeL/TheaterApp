import '../domain/script_model.dart';
import '../domain/script_ops.dart';

/// One step of undo: what takes it back, in this order, and the block it was
/// in.
class UndoStep {
  UndoStep(this.ops, {required this.stamp, this.blockId});
  List<ScriptOp> ops;
  final String? blockId;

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

  bool changedSince(String id, int stamp) => (_changed[id] ?? 0) > stamp;
  bool movedSince(String id, int stamp) => (_moved[id] ?? 0) > stamp;

  void note(ScriptOp op) {
    stamp++;
    switch (op) {
      case UpdateOp(:final id):
        _changed[id] = stamp;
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
      default:
    }
  }

  /// The same from two states, when the changes between are not known.
  void compare(ScriptModel before, ScriptModel after) {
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
  }

  /// What is left of [op], which takes back a change made at [since]: null
  /// when somebody else has worked on what it would remove or move.
  ScriptOp? allowed(ScriptOp op, int since, ScriptModel model) => switch (op) {
    // An update knows what it takes back (`UpdateOp.was`).
    UpdateOp() || SceneRenumber() || UnknownOp() || RoleMerge() => op,
    BlockInsert() || SceneInsert() || RoleInsert() || NoteInsert() => op,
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
  };

  static ScriptOp? _some(
    List<String> ids,
    bool Function(String id) test,
    ScriptOp Function(List<String> ids) make,
  ) {
    final left = ids.where(test).toList();
    return left.isEmpty ? null : make(left);
  }
}

/// Cleans what goes into a field: no control characters, one form of line
/// break, and none at all where a field holds a single line.
String plainText(String text, {bool line = false}) {
  final plain = text
      .replaceAll(RegExp('\r\n?'), '\n')
      .replaceAll(RegExp('[\u0000-\u0008\u000b-\u001f\u007f]'), '');
  return line ? plain.replaceAll(RegExp(r'\s*\n\s*'), ' ') : plain;
}

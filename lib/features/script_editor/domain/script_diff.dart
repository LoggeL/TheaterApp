import 'script_editor.dart';
import 'script_ops.dart';
import 'script_source.dart';

/// What changed for the ensemble from [before] to [after]: parked scenes
/// count as struck, notes and plans not at all. A block that only changed its
/// place is moved; one that changed its content is changed, wherever it
/// stands.
ScriptDiff diffScripts(ScriptSource before, ScriptSource after) {
  final old = before.played, now = after.played;
  final oldBlocks = {for (final b in old.blocks) b.id: b},
      newBlocks = {for (final b in now.blocks) b.id: b};
  final oldScenes = {for (final s in old.scenes) s.id: s},
      newScenes = {for (final s in now.scenes) s.id: s};
  final oldRoles = {for (final r in old.roles) r.id: r},
      newRoles = {for (final r in now.roles) r.id: r};

  final places = {for (final (i, b) in old.blocks.indexed) b.id: i};
  final kept = [
    for (final b in now.blocks)
      if (places.containsKey(b.id)) b,
  ];
  final inOrder = _longestRising([for (final b in kept) places[b.id]!]);
  final changed = <({SourceBlock before, SourceBlock after})>[],
      moved = <SourceBlock>[],
      roleIds = <String>{};
  void spoken(SourceBlock block) {
    if (block.kind == BlockKind.dialogue) roleIds.addAll(block.roles);
  }

  for (final (i, block) in kept.indexed) {
    final was = oldBlocks[block.id]!;
    if (!sameContent(was, block)) {
      changed.add((before: was, after: block));
      if (was.kind != block.kind ||
          was.text != block.text ||
          !sameField(was.roles, block.roles)) {
        spoken(was);
        spoken(block);
      }
    } else if (!inOrder.contains(i) ||
        // A scene that was split or joined did not move its lines.
        was.sceneId != block.sceneId &&
            oldScenes.containsKey(block.sceneId) &&
            newScenes.containsKey(was.sceneId)) {
      moved.add(block);
    }
  }
  final added = [
    for (final b in now.blocks)
      if (!oldBlocks.containsKey(b.id)) b,
  ];
  final removed = [
    for (final b in old.blocks)
      if (!newBlocks.containsKey(b.id)) b,
  ];
  added.forEach(spoken);
  removed.forEach(spoken);
  return ScriptDiff(
    added: added,
    changed: changed,
    removed: removed,
    moved: moved,
    roleIds: roleIds,
    scenes: [
      for (final s in now.scenes)
        if (oldScenes[s.id] case final was
            when was == null || was.number != s.number || was.title != s.title)
          (before: was, after: s),
      for (final s in old.scenes)
        if (!newScenes.containsKey(s.id)) (before: s, after: null),
    ],
    roles: [
      for (final r in now.roles)
        if (oldRoles[r.id] case final was
            when was == null ||
                was.name != r.name ||
                was.actor != r.actor ||
                was.microphone != r.microphone)
          (before: was, after: r),
      for (final r in old.roles)
        if (!newRoles.containsKey(r.id)) (before: r, after: null),
    ],
  );
}

/// The indexes of the longest rising sequence in [values]: what stayed in
/// order, so that the fewest blocks count as moved.
Set<int> _longestRising(List<int> values) {
  final ends = <int>[], previous = List<int?>.filled(values.length, null);
  for (var i = 0; i < values.length; i++) {
    var low = 0, high = ends.length;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      if (values[ends[middle]] < values[i]) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    if (low > 0) previous[i] = ends[low - 1];
    low == ends.length ? ends.add(i) : ends[low] = i;
  }
  final result = <int>{};
  for (int? i = ends.lastOrNull; i != null; i = previous[i]) {
    result.add(i);
  }
  return result;
}

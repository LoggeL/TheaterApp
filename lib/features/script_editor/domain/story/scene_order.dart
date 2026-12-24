import '../script_editor.dart';
import 'story_book.dart';
import 'story_edits.dart';
import 'story_rank.dart';

/// A stretch of the play: an act with its scenes in order, or, without
/// [act], what is played before the first one begins.
class PlayPart {
  PlayPart(this.act, [List<String>? scenes]) : scenes = scenes ?? [];
  final StoryCard? act;

  /// The ids of the played scenes.
  final List<String> scenes;
}

/// The play act by act. The first part is always the one without an act; it
/// is empty when the play begins with one. An act that has lost its scenes is
/// an empty part: right where it was as long as scenes follow, else at the end.
List<PlayPart> partsOf(StoryBook book) {
  final parts = [PlayPart(null)], acts = book.acts;
  var next = 0;
  for (final scene in book.scenes) {
    while (next < acts.length &&
        book.sceneIndex(acts[next].scene) <= book.sceneIndex(scene.id)) {
      parts.add(PlayPart(acts[next++]));
    }
    parts.last.scenes.add(scene.id);
  }
  return [...parts, for (final act in acts.skip(next)) PlayPart(act)];
}

/// A place for a scene: in an act (null: before the first one), behind the
/// scene [after], or without it as the first of the act.
typedef SceneSlot = ({String? act, String? after});

/// Changes of the order that leave the acts alone.
///
/// An act is stored as the scene it begins with. If that scene goes somewhere
/// else, the act must not go along, nor be lost with it: it begins with the
/// next one instead. The rule is that whatever happens to one scene, all
/// others stay in their act. Scene and acts are one step of undo.
extension SceneOrder on ScriptEditor {
  /// Puts a scene into the play at [to], from the store as well.
  void placeScene(String id, SceneSlot to) {
    if (to.after == id) return;
    final parked = story.scene(id)?.parked;
    if (parked == null) return;
    final played = [for (final scene in story.scenes) scene.id];
    _arrange(
      (parts) {
        _take(parts, id);
        _put(parts, id, to);
      },
      (after) {
        if (parked) return unparkScene(id, after: after);
        // Over the beginning of an act and nothing else.
        final at = played.indexOf(id);
        if (after == (at == 0 ? null : played[at - 1])) return;
        moveScene(id, after: after);
      },
      id: id,
    );
  }

  /// The same where only the order counts: behind the played scene [after], in
  /// its act, or without it as the first of the play.
  void orderScene(String id, {String? after}) {
    final part = partsOf(story)
        .where(
          (p) => after == null
              ? p.scenes.any((scene) => scene != id)
              : p.scenes.contains(after),
        )
        .firstOrNull;
    if (after != null && part == null) return;
    placeScene(id, (act: part?.act?.id, after: after));
  }

  /// Adds a scene at [at] and returns it.
  String addScene(SceneSlot at) => together(() {
    final parts = partsOf(story);
    // Stands in until the scene has its id.
    _put(parts, '', at);
    final id = insertScene(after: _before(parts, ''));
    for (final part in parts) {
      final index = part.scenes.indexOf('');
      if (index >= 0) part.scenes[index] = id;
    }
    _settle(parts, id);
    return id;
  });

  /// Deletes a scene.
  void removeScene(String id) =>
      _arrange((parts) => _take(parts, id), (_) => deleteScene(id), id: id);

  /// Puts a scene aside.
  void shelveScene(String id) =>
      _arrange((parts) => _take(parts, id), (_) => parkScene(id), id: id);

  void _arrange(
    void Function(List<PlayPart> parts) change,
    void Function(String? after) move, {
    required String id,
  }) => together(() {
    final parts = partsOf(story);
    change(parts);
    move(_before(parts, id));
    _settle(parts, id);
  });

  /// Lets the acts begin where [parts] says, after [moved] has gone to its
  /// place. An act nobody has touched is not written to.
  void _settle(List<PlayPart> parts, String moved) {
    final book = story;
    var begins = '';
    for (final part in parts.reversed) {
      if (part.scenes.isNotEmpty) begins = part.scenes.first;
      final act = part.act;
      if (act == null || act.scene == begins) continue;
      // Its scene was gone before: it may come back.
      final lost = book.scene(act.scene)?.parked ?? true;
      if (begins.isEmpty && lost && act.scene != moved) continue;
      updateCard(act.id, {'scene': begins});
    }
    // Two that begin with the same scene stand in the order of their places.
    final wanted = [for (final part in parts) ?part.act?.id];
    final now = story.acts;
    if (wanted.indexed.every((e) => now[e.$1].id == e.$2)) return;
    var last = '';
    for (final id in wanted) {
      final order = card(id)!.order;
      if (order.compareTo(last) > 0) {
        last = order;
      } else {
        last = rankBetween(last, '');
        updateCard(id, {'order': last});
      }
    }
  }
}

void _take(List<PlayPart> parts, String id) {
  for (final part in parts) {
    part.scenes.remove(id);
  }
}

void _put(List<PlayPart> parts, String id, SceneSlot slot) {
  final part = parts.firstWhere(
    (p) => p.act?.id == slot.act,
    orElse: () => parts.last,
  );
  final after = slot.after;
  part.scenes.insert(after == null ? 0 : part.scenes.indexOf(after) + 1, id);
}

/// What is played right before [id]; null at the beginning.
String? _before(List<PlayPart> parts, String id) {
  String? before;
  for (final scene in parts.expand((part) => part.scenes)) {
    if (scene == id) return before;
    before = scene;
  }
  return null;
}

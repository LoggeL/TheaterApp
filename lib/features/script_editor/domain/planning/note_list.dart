import '../script_source.dart';
import 'scene_plan.dart';

/// Notes that stand together: those of a scene and its lines, those on the
/// characters, or those whose place is gone.
class NoteGroup {
  const NoteGroup({
    required this.title,
    required this.notes,
    this.scene,
    this.lost = false,
  });
  final String title;
  final SourceScene? scene;
  final List<PlacedNote> notes;

  /// What the notes were pinned to has been deleted.
  final bool lost;
}

/// A note and what it is pinned to.
class PlacedNote {
  const PlacedNote(this.note, {this.block, this.scene, this.role});
  final SourceNote note;
  final SourceBlock? block;
  final SourceScene? scene;
  final SourceRole? role;
}

/// The open or done notes in the order of the play: per scene first those on
/// the scene itself, then those on its lines; after them the characters', and
/// last the ones without a place.
List<NoteGroup> arrangeNotes(ScriptSource source, {bool done = false}) {
  final notes = [
    for (final n in source.notes)
      if (n.done == done) n,
  ];
  if (notes.isEmpty) return const [];
  final at = <NoteTarget, Map<String, List<SourceNote>>>{
    for (final target in NoteTarget.values) target: {},
  };
  for (final note in notes) {
    (at[note.on]![note.target] ??= []).add(note);
  }
  final linesOf = <String, List<PlacedNote>>{};
  final placed = <String>{};
  for (final block in source.blocks) {
    for (final note in at[NoteTarget.block]![block.id] ?? const []) {
      placed.add(note.id);
      (linesOf[block.sceneId] ??= []).add(PlacedNote(note, block: block));
    }
  }
  final groups = <NoteGroup>[];
  for (final scene in source.scenes) {
    final own = [
      for (final note in at[NoteTarget.scene]![scene.id] ?? const [])
        PlacedNote(note, scene: scene),
      ...?linesOf[scene.id],
    ];
    placed.addAll(own.map((n) => n.note.id));
    if (own.isNotEmpty) {
      groups.add(NoteGroup(title: sceneName(scene), scene: scene, notes: own));
    }
  }
  final characters = [
    for (final role in source.roles)
      for (final note in at[NoteTarget.role]![role.id] ?? const [])
        PlacedNote(note, role: role),
  ];
  placed.addAll(characters.map((n) => n.note.id));
  if (characters.isNotEmpty) {
    groups.add(NoteGroup(title: 'Figuren', notes: characters));
  }
  final lost = [
    for (final note in notes)
      if (!placed.contains(note.id)) PlacedNote(note),
  ];
  if (lost.isNotEmpty) {
    groups.add(NoteGroup(title: 'Ohne Stelle', notes: lost, lost: true));
  }
  return groups;
}

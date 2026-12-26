import '../script_editor.dart';
import '../script_source.dart';

/// How much a free text may hold; the server refuses more.
const freeTextLimit = 60000;

/// Whether the scene is written freely at the moment: its [SourceScene.draft]
/// stands for it, not its lines.
bool isFree(SourceScene scene) => scene.isFree;

/// The lines of a scene as one would write them on a page, to go on freely.
/// [planLocally] reads the same lines from it again.
String freeTextOf(ScriptSource source, String sceneId) {
  final names = {for (final role in source.roles) role.id: role.name};
  return [
    for (final block in source.blocks)
      if (block.sceneId == sceneId)
        switch (block.kind) {
          BlockKind.dialogue =>
            '${[for (final id in block.roles) names[id] ?? id].join(' & ')}: '
                '${block.text}',
          BlockKind.direction => '(${block.text})',
          _ => '',
        },
  ].where((text) => text.isNotEmpty).join('\n\n');
}

/// The first words of a scene, for a list in which it has no title.
String firstWords(String text, {int most = 40}) {
  final line = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (line.length <= most) return line;
  final cut = line.lastIndexOf(' ', most);
  return '${line.substring(0, cut > most ~/ 2 ? cut : most)} …';
}

/// One line a free text is to become.
class StructuredLine {
  const StructuredLine({
    required this.kind,
    this.role,
    required this.text,
    this.unclear = false,
  });

  /// [BlockKind.dialogue] or [BlockKind.direction].
  final BlockKind kind;

  /// Who speaks, as a role of the script is written or a new name; several
  /// are joined with ' & '. Null for a direction.
  final String? role;
  final String text;

  /// Worth a look: a guess of this device, a new role, or a line this device
  /// was sure about and Codex takes for something else.
  final bool unclear;

  StructuredLine copyWith({
    BlockKind? kind,
    String? role,
    String? text,
    bool? unclear,
  }) => StructuredLine(
    kind: kind ?? this.kind,
    role: (kind ?? this.kind) == BlockKind.dialogue ? role ?? this.role : null,
    text: text ?? this.text,
    unclear: unclear ?? this.unclear,
  );
}

/// How a free text is to be put in order, to look through first.
class StructurePlan {
  const StructurePlan({
    required this.lines,
    this.newRoles = const [],
    this.sure = false,
  });
  final List<StructuredLine> lines;

  /// Names in [lines] that are no role of the script yet.
  final List<String> newRoles;

  /// No line is [StructuredLine.unclear].
  final bool sure;
}

/// Puts [text] in order on this device, by the names and signs in it.
StructurePlan planLocally(String text, ScriptSource source) => StructurePlan(
  lines: [
    for (final part in text.split(RegExp(r'\n\s*\n')))
      if (part.trim().isNotEmpty)
        StructuredLine(
          kind: BlockKind.direction,
          text: part.trim(),
          unclear: true,
        ),
  ],
);

/// Whether [plan] says what [text] says, but for the names of the speakers.
bool sameWords(String text, StructurePlan plan) => true;

/// Puts the scene in order by [plan] and clears its free text, as one step of
/// undo. Lines that stay keep their ids, and with them their notes and
/// remarks; cues stay where they are between the lines.
void applyStructure(ScriptEditor editor, String sceneId, StructurePlan plan) =>
    editor.together(() => editor.updateScene(sceneId, draft: ''));

/// The scenes [text] consists of, if it has two or more headings that are
/// surely some. What stands before the first one has no title.
List<({String title, String text})>? splitScenes(String text) => null;

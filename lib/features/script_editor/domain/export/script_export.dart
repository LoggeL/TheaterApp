import '../free/free_lines.dart';
import '../planning/note_list.dart';
import '../planning/scene_plan.dart' show sceneLabel;
import '../script_parser.dart' show directionText;
import '../script_source.dart';
import '../story/story_access.dart';
import '../story/story_book.dart';
import '../story/story_dossier.dart';
import '../story/story_text.dart';
import 'exported_text.dart';

/// What a script can be taken home as, to go on with it in other programs.
enum ExportFormat {
  word(
    'Word',
    'Word-Datei',
    'docx',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  ),
  markdown('Markdown', 'Markdown-Datei', 'md', 'text/markdown'),
  text('Text', 'Textdatei', 'txt', 'text/plain');

  const ExportFormat(this.label, this.fileLabel, this.extension, this.mimeType);
  final String label, fileLabel, extension, mimeType;
}

/// What a line of the file is, whatever that looks like in its format.
enum ExportStyle {
  title,
  subtitle,

  /// Says where the file comes from; the app knows it by that line.
  stamp,

  /// The cast, and what comes after the play.
  section,
  act,
  scene,
  setting,
  person,
  speech,
  direction,
  cue,

  // Only behind the play; [prose] also is what stands in a free text.
  note,
  topic,
  heading,
  remark,
  prose,
  field,
  point,
}

/// One paragraph. [label] is what stands out before the text: the name of who
/// speaks, the kind of a cue. Further lines of the same one follow after a
/// line break.
class ExportLine {
  const ExportLine(
    this.style,
    this.text, {
    this.label = '',
    this.notes = const [],
    this.close = false,
  });
  final ExportStyle style;

  /// Stands directly below the line before, as the author has written it.
  final bool close;
  final String label, text;

  /// What is written in the margin, where the format has one.
  final List<SourceNote> notes;
}

/// A script on its way into a file.
class ScriptExport {
  const ScriptExport({
    required this.title,
    required this.day,
    required this.lines,
  });
  final String title;
  final DateTime day;
  final List<ExportLine> lines;

  /// 'Sommerstück 2026-12-25.docx', as every system takes it.
  String fileName(ExportFormat format) {
    var name = title
        .replaceAll(
          RegExp('[\\\\/:*?"<>|\u0000-\u001f\u007f-\u009f\u200b-\u200f]+'),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
    if (name.length > 80) name = name.substring(0, cutBefore(name, 80)).trim();
    String two(int n) => '$n'.padLeft(2, '0');
    return '${name.isEmpty ? 'Drehbuch' : name} '
        '${day.year}-${two(day.month)}-${two(day.day)}.${format.extension}';
  }
}

/// How the cues are named, and what else says the same, should a role be
/// called like that.
const _cueWords = {
  BlockKind.lighting: ['LICHT', 'BELEUCHTUNG'],
  BlockKind.audio: ['TON', 'EINSPIELER'],
  BlockKind.technical: ['TECHNIK', 'BÜHNENTECHNIK'],
  BlockKind.props: ['REQUISITE', 'REQUISITEN'],
  BlockKind.microphone: ['MIKROFON', 'MIKROFONE'],
  BlockKind.direction: ['REGIE', 'ANWEISUNG'],
};

/// Puts [source] in order for a file: the cast, then the play with its acts.
/// Everything of it is read again when the text is pasted into the editor.
///
/// The [aside] is what lies in the store and the notes in the margin, the
/// [dossier] the story behind the play. Both stay out unless asked for: the
/// file may well be handed on.
ScriptExport exportScript(
  ScriptSource source, {
  required ExportFormat format,
  required String title,
  String subtitle = '',
  DateTime? day,
  bool cues = true,
  bool aside = false,
  StoryDossier? dossier,
}) {
  final today = day ?? DateTime.now();
  final lines = _Lines(
    source,
    cues: cues,
    margin: aside && format == ExportFormat.word,
  );
  lines
    ..add(ExportStyle.title, _flat(title))
    ..add(ExportStyle.subtitle, _flat(subtitle))
    ..add(ExportStyle.stamp, ExportWords.stamp(today))
    ..cast()
    ..play();
  if (aside) lines.aside();
  if (dossier != null) lines.dossier(dossier);
  return ScriptExport(title: _flat(title), day: today, lines: lines.all);
}

/// [source] without what [access] keeps from somebody. The server left that
/// out already; but a file cannot be called back, so it is asked twice.
ScriptSource visibleSource(ScriptSource source, StoryAccess access) =>
    access.hasStory
    ? source
    : ScriptSource(
        productionId: source.productionId,
        seq: source.seq,
        roles: source.roles,
        scenes: source.scenes,
        blocks: source.blocks,
        notes: source.notes,
      );

/// On one line.
String _flat(String text) =>
    _plain(text).replaceAll(RegExp(r'\s*\n\s*'), ' ').trim();

/// Without anything a file could stumble over, and with one kind of break.
String _plain(String text) => plainText(
  text.replaceAll(RegExp('\r\n?|[\u0085\u2028\u2029]'), '\n'),
).replaceAll(RegExp('[\u0080-\u009f\ufeff\ufffe\uffff]'), '');

/// Several lines as one paragraph the app knows again.
String _whole(String text) => _plain(text)
    .trim()
    .split('\n')
    .map((line) => line.trimRight())
    .join('\n${ExportWords.goesOn}');

class _Lines {
  _Lines(this.source, {required this.cues, required this.margin});
  final ScriptSource source;

  final bool cues;

  /// Whether notes go into a margin.
  final bool margin;
  final all = <ExportLine>[];

  late final _roles = {
    for (final role in source.roles) role.id: _name(role.name),
  };
  late final _taken = {for (final name in _roles.values) roleName(name)};
  late final _notes = () {
    final notes = <(NoteTarget, String), List<SourceNote>>{};
    if (margin) {
      for (final note in source.notes) {
        (notes[(note.on, note.target)] ??= []).add(note);
      }
    }
    return notes;
  }();

  /// ' – ' stands between a name and what is said about it.
  static String _name(String name) {
    final flat = _flat(name).replaceAll(' – ', ' - ');
    return flat.isEmpty ? 'OHNE NAMEN' : flat;
  }

  void add(
    ExportStyle style,
    String text, {
    String label = '',
    (NoteTarget, String)? at,
    bool close = false,
  }) {
    if (text.isEmpty && label.isEmpty) return;
    all.add(
      ExportLine(
        style,
        text,
        label: label,
        notes: _notes[at] ?? const [],
        close: close,
      ),
    );
  }

  void cast() {
    if (source.roles.isEmpty) return;
    add(ExportStyle.section, ExportWords.cast);
    for (final role in source.roles) {
      add(
        ExportStyle.person,
        _whole(role.description),
        label: _roles[role.id]!,
        at: (NoteTarget.role, role.id),
      );
    }
  }

  void play() {
    final acts = StoryBook.of(source).acts;
    for (final scene in source.scenes) {
      if (scene.parked) continue;
      for (final (i, act) in acts.indexed) {
        if (act.scene != scene.id) continue;
        add(ExportStyle.act, ExportWords.act(i + 1, _actName(i + 1, act)));
      }
      _scene(scene);
    }
  }

  /// 'Akt 2' is said already.
  static String _actName(
    int number,
    StoryCard act,
  ) => _flat(act.title).replaceFirst(
    RegExp(
      '^(?:Akt\\s*$number|$number\\.\\s*Akt)(?![\\p{L}\\d])\\s*[:.,–—-]*\\s*',
      caseSensitive: false,
      unicode: true,
    ),
    '',
  );

  late final _blocks = () {
    final blocks = <String, List<SourceBlock>>{};
    for (final block in source.blocks) {
      (blocks[block.sceneId] ??= []).add(block);
    }
    return blocks;
  }();

  void _scene(SourceScene scene) {
    add(
      ExportStyle.scene,
      ExportWords.scene(_flat(scene.number), _flat(scene.title)),
      at: (NoteTarget.scene, scene.id),
    );
    add(ExportStyle.setting, _flat(scene.setting));
    if (scene.isFree) {
      FreeLine? above;
      for (final line in freeLinesOf(scene, source.roles)) {
        final from = above == null ? 0 : above.start + above.text.length;
        add(
          ExportStyle.prose,
          _whole(line.text.replaceAll('\n${ExportWords.goesOn}', '\n')),
          close:
              above != null &&
              '\n'.allMatches(scene.draft.substring(from, line.start)).length <
                  2,
        );
        above = line;
      }
      return;
    }
    for (final block in _blocks[scene.id] ?? const <SourceBlock>[]) {
      final text = _whole(block.text), at = (NoteTarget.block, block.id);
      if (text.isEmpty) continue;
      switch (block.kind) {
        case BlockKind.dialogue:
          add(ExportStyle.speech, text, label: _speaker(block), at: at);
        case BlockKind.direction:
          add(
            ExportStyle.direction,
            directionText(text, label: _word(block.kind)),
            at: at,
          );
        default:
          if (cues) {
            add(ExportStyle.cue, text, label: _word(block.kind), at: at);
          }
      }
    }
  }

  String _speaker(SourceBlock block) => block.roles.isEmpty
      ? ExportWords.nobody
      : [for (final id in block.roles) _roles[id] ?? _name(id)].join(' & ');

  String _word(BlockKind kind) => _cueWords[kind]!.firstWhere(
    (word) => !_taken.any((name) => '$name:'.startsWith('$word:')),
    orElse: () => _cueWords[kind]!.first,
  );

  void aside() {
    final parked = [
      for (final scene in source.scenes)
        if (scene.parked) scene,
    ];
    if (parked.isNotEmpty) {
      add(ExportStyle.section, ExportWords.store);
      parked.forEach(_scene);
    }
    // What stands in the margin is not said again.
    final done = {
      for (final line in all)
        for (final note in line.notes) note.id,
    };
    final rest = [
      for (final group in [
        ...arrangeNotes(source),
        ...arrangeNotes(source, done: true),
      ])
        for (final note in group.notes)
          if (!done.contains(note.note.id)) (group, note),
    ];
    if (rest.isEmpty) return;
    add(ExportStyle.section, ExportWords.notes);
    for (final (group, note) in rest) {
      final by = noteBy(note.note);
      add(
        ExportStyle.note,
        [_plain(note.note.text).trim(), if (by.isNotEmpty) '($by)'].join('\n'),
        label: _placeOf(note, group),
      );
    }
  }

  String _placeOf(PlacedNote note, NoteGroup group) {
    if (note.role case final role?) return _roles[role.id]!;
    if (note.scene case final scene?) return sceneLabel(scene);
    final block = note.block;
    if (block == null) return group.title;
    final scene = source.scenes
        .where((s) => s.id == block.sceneId)
        .map(sceneLabel)
        .firstOrNull;
    final who = block.kind == BlockKind.dialogue
        ? _speaker(block)
        : _word(block.kind);
    return '${[?scene, who].join(', ')} „${shortened(_plain(block.text), 40)}“';
  }

  void dossier(StoryDossier dossier) {
    if (dossier.sections.isEmpty) return;
    add(ExportStyle.section, ExportWords.dossier);
    add(ExportStyle.remark, StoryDossier.remark);
    for (final section in dossier.sections) {
      add(ExportStyle.topic, _flat(section.title));
      for (final item in section.items) {
        switch (item) {
          case DossierHeading(:final text, :final note):
            add(ExportStyle.heading, _flat(text));
            add(ExportStyle.remark, _flat(note));
          case DossierText(:final text):
            for (final part in _plain(text).split('\n\n')) {
              add(ExportStyle.prose, part.trim());
            }
          case DossierField(:final label, :final text):
            add(ExportStyle.field, _plain(text).trim(), label: _flat(label));
          case DossierPoint(
            :final mark,
            :final title,
            :final note,
            :final text,
          ):
            add(
              ExportStyle.point,
              [
                [
                  if (title.isNotEmpty) _flat(title),
                  if (note.isNotEmpty) '(${_flat(note)})',
                ].join(' '),
                _plain(text).trim(),
              ].where((part) => part.isNotEmpty).join('\n'),
              label: _flat(mark),
            );
        }
      }
    }
  }
}

/// Who wrote a note and when: 'Sam, 23.12.2026, erledigt'.
String noteBy(SourceNote note) {
  final at = note.at?.toLocal();
  return [
    if (_flat(note.byName).isNotEmpty) _flat(note.byName),
    if (at != null) StoryDossier(title: '', day: at).date,
    if (note.done) 'erledigt',
  ].join(', ');
}

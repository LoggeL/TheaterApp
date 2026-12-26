import '../export/exported_text.dart';
import '../planning/source_memo.dart' show sameEntries;
import '../script_parser.dart';
import '../script_source.dart';

/// A line of a free text, as a line of the script for all that counts, sets,
/// prints or searches it. Nobody can write in it: the scene has only its
/// [SourceScene.draft].
class FreeLine extends SourceBlock {
  const FreeLine({
    required super.id,
    required super.sceneId,
    required super.kind,
    required super.text,
    super.roles,
    required this.start,
    this.lead = 0,
  });

  /// Where [text] begins in the free text.
  final int start;

  /// How much of [text] only says who speaks: 'IDA: '.
  final int lead;

  /// Nothing but a name; what it says is on the next line.
  bool get isName => lead >= text.length;
}

/// What is spoken in [block], or done.
String saidIn(SourceBlock block) =>
    block is FreeLine ? block.text.substring(block.lead) : block.text;

/// Whether [block] is only the name above a speech.
bool isNameAlone(SourceBlock block) => block is FreeLine && block.isName;

/// [source] as it reads at the moment: in a scene that is written freely the
/// lines of the page stand in place of those that were there before. Costs
/// nothing without such a scene, and otherwise only what has changed.
ScriptSource asWritten(ScriptSource source) {
  if (!source.scenes.any((scene) => scene.isFree)) return source;
  return _written[source] ??= () {
    final lines = _bySceneOf(source);
    final written = _with(source, [
      for (final scene in source.scenes)
        ...scene.isFree
            ? freeLinesOf(scene, source.roles)
            : lines[scene.id] ?? const <SourceBlock>[],
    ]);
    return _written[written] = written;
  }();
}

final _written = Expando<ScriptSource>();

/// [source] without the lines that lie beneath a free text: they are not what
/// the scene says any more.
ScriptSource withoutHidden(ScriptSource source) {
  final free = {
    for (final scene in source.scenes)
      if (scene.isFree) scene.id,
  };
  return free.isEmpty
      ? source
      : _with(source, [
          for (final block in source.blocks)
            if (!free.contains(block.sceneId)) block,
        ]);
}

ScriptSource _with(ScriptSource source, List<SourceBlock> blocks) =>
    ScriptSource(
      productionId: source.productionId,
      seq: source.seq,
      roles: source.roles,
      scenes: source.scenes,
      blocks: blocks,
      notes: source.notes,
      cards: source.cards,
    );

Map<String, List<SourceBlock>> _bySceneOf(ScriptSource source) {
  final lines = <String, List<SourceBlock>>{};
  String? sceneId;
  late List<SourceBlock> own;
  for (final block in source.blocks) {
    if (block.sceneId != sceneId) {
      own = lines[sceneId = block.sceneId] ??= [];
    }
    own.add(block);
  }
  return lines;
}

final _kept = Expando<({List<SourceRole> roles, List<FreeLine> lines})>();

/// The lines of the free text of [scene], none without one. The same objects
/// as long as it and the [roles] stay as they are.
List<FreeLine> freeLinesOf(SourceScene scene, List<SourceRole> roles) {
  if (!scene.isFree) return const [];
  final kept = _kept[scene];
  if (kept != null && sameEntries(kept.roles, roles)) return kept.lines;
  final lines = _Reader(scene, roles).read();
  _kept[scene] = (roles: roles, lines: lines);
  return lines;
}

/// Tells at a glance what the lines are, where [readFreely] thinks it over.
class _Reader {
  _Reader(this.scene, List<SourceRole> roles)
    : ids = {for (final role in roles) roleName(role.name): role.id}
        ..remove('');
  final SourceScene scene;
  final Map<String, String> ids;
  final lines = <FreeLine>[];

  static final _label = RegExp(
    r'^([^:()\[\]]{1,60}?)\s*(?:\([^()]*\)|\[[^\[\]]*\])?\s*:\s*',
  );
  static final _alone = RegExp(
    r'^([^:()\[\]]{1,60}?)\s*(?:\([^()]*\)|\[[^\[\]]*\])?\s*:?$',
  );
  static final _together = RegExp(
    r'\s*[,&+/]\s*|\s+(?:und|u\.)\s+',
    caseSensitive: false,
  );
  static final _sentence = RegExp(r'[.!?…,;]$');
  static final _twoLetters = RegExp(r'\p{L}.*\p{L}', unicode: true);

  /// Who is called [name]; null when it is no name.
  List<String>? _speakers(String name) {
    final key = roleName(name);
    if (ids[key] case final id?) return [id];
    final several = [for (final part in key.split(_together)) ?ids[part]];
    if (several.length > 1 && several.length == key.split(_together).length) {
      return several.toSet().toList();
    }
    // Written like a name, but no role yet.
    return name == key &&
            _twoLetters.hasMatch(name) &&
            !_sentence.hasMatch(name) &&
            name.split(' ').length <= 4
        ? const []
        : null;
  }

  /// What kind of cue [line] is, unless a role is called like it.
  BlockKind? _cueIn(String line) => switch (cueIn(line)) {
    final cue? when !ids.containsKey(roleName(cue.word)) => cue.kind,
    _ => null,
  };

  List<FreeLine> read() {
    final text = scene.draft;
    // Who speaks what stands below his name, until an empty line.
    List<String>? above;
    var begun = false;
    // How a direction ends that goes on over several lines.
    String? open;
    for (var at = 0; at < text.length;) {
      var end = text.indexOf('\n', at);
      if (end < 0) end = text.length;
      // Further lines of the same one are known by the space before them.
      while (end + 1 < text.length &&
          text[end + 1] == ExportWords.goesOn &&
          text.substring(at, end).trim().isNotEmpty) {
        final next = text.indexOf('\n', end + 1);
        end = next < 0 ? text.length : next;
      }
      final line = text.substring(at, end).trimRight(), start = at;
      at = end + 1;
      final whole = line.trimLeft();
      if (whole.isEmpty) {
        if (begun) above = null;
        open = null;
        continue;
      }
      void add(BlockKind kind, {int lead = 0, List<String>? roles}) =>
          lines.add(
            FreeLine(
              id: 'free-${scene.id}-${lines.length}',
              sceneId: scene.id,
              kind: kind,
              roles: roles ?? const [],
              text: line,
              start: start,
              lead: lead,
            ),
          );
      final indent = line.length - whole.length;
      if (open != null) {
        if (whole.endsWith(open)) open = null;
        add(BlockKind.direction);
        continue;
      }
      if (_label.firstMatch(whole) case final label?) {
        if (_cueIn(whole) case final cue?
            when !ids.containsKey(roleName(label[1]!))) {
          above = null;
          add(cue);
          continue;
        }
        if (_speakers(label[1]!) case final roles?) {
          final alone = label.end == whole.length;
          above = alone ? roles : null;
          begun = false;
          add(BlockKind.dialogue, lead: indent + label.end, roles: roles);
          continue;
        }
      }
      if (_alone.firstMatch(whole) case final name?) {
        if (_speakers(name[1]!) case final roles?) {
          above = roles;
          begun = false;
          add(BlockKind.dialogue, lead: line.length, roles: roles);
          continue;
        }
      }
      if (bareDirection(whole) != whole) {
        // How it is said, between the name and the speech.
        if (above == null || begun) above = null;
        add(_cueIn(whole) ?? BlockKind.direction);
        continue;
      }
      if (whole.startsWith('(') && !whole.contains(')') ||
          whole.startsWith('[') && !whole.contains(']')) {
        open = whole.startsWith('(') ? ')' : ']';
        add(BlockKind.direction);
        continue;
      }
      if (above != null) begun = true;
      add(BlockKind.dialogue, roles: above);
    }
    return lines;
  }
}

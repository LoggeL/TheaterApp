import 'free/free_lines.dart';
import 'script_editor.dart';
import 'script_source.dart';

/// What to look for.
class ScriptSearch {
  const ScriptSearch(
    this.query, {
    this.spokenOnly = false,
    this.caseSensitive = false,
    this.wholeWords = false,
  });
  final String query;

  /// Only in spoken lines, not in directions and cues.
  final bool spokenOnly, caseSensitive, wholeWords;

  /// The places in [text]. Typed quotes, apostrophes, dots and spaces also
  /// find the typographic ones.
  Iterable<Match> matchesIn(String text) {
    if (query.trim().isEmpty) return const [];
    final matches = _pattern(this).allMatches(text);
    return wholeWords
        ? matches.where(
            (m) =>
                !(m.start > 0 &&
                    _wordAt(text, m.start - 1) &&
                    _wordAt(text, m.start)) &&
                !(m.end < text.length &&
                    _wordAt(text, m.end - 1) &&
                    _wordAt(text, m.end)),
          )
        : matches;
  }

  bool looksIn(SourceBlock block) =>
      !spokenOnly || block.kind == BlockKind.dialogue;
}

RegExp _pattern(ScriptSearch search) => RegExp(
  RegExp.escape(search.query)
      .replaceAll(RegExp("['’‘]"), "['’‘]")
      .replaceAll(RegExp('["„“”»«]'), '["„“”»«]')
      .replaceAll(RegExp(r'\\\.\\\.\\\.|…'), r'(?:\.\.\.|…)')
      .replaceAll(RegExp(r'\s+'), r'\s+'),
  caseSensitive: search.caseSensitive,
  unicode: true,
);

final _wordCharacter = RegExp(r'[\p{L}\p{N}]', unicode: true);
bool _wordAt(String text, int index) => _wordCharacter.hasMatch(text[index]);

/// Where a search found something: characters [start] to [end] of the text of
/// [blockId], or of the free text of [sceneId].
class SearchHit {
  const SearchHit(
    this.blockId,
    this.start,
    this.end, {
    this.sceneId = '',
    this.parked = false,
  });

  /// Empty when it is in the free text of a scene.
  final String blockId;

  /// Only there for a place in a free text.
  final String sceneId;
  final int start, end;

  /// In a scene that is put aside.
  final bool parked;
}

/// All places in playing order, those in parked scenes last. Of a scene that
/// is written freely only its free text is looked at.
List<SearchHit> findInScript(ScriptSource source, ScriptSearch search) {
  final parked = {
    for (final s in source.scenes)
      if (s.parked) s.id,
  };
  return [
    for (final block in asWritten(source).blocks)
      if (search.looksIn(block))
        for (final m in search.matchesIn(block.text))
          hitIn(block, m.start, m.end, parked: parked.contains(block.sceneId)),
  ];
}

/// The place from [start] to [end] in the text of [block].
SearchHit hitIn(SourceBlock block, int start, int end, {bool parked = false}) =>
    block is FreeLine
    ? SearchHit(
        '',
        block.start + start,
        block.start + end,
        sceneId: block.sceneId,
        parked: parked,
      )
    : SearchHit(block.id, start, end, parked: parked);

/// Replaces the single [hit], unless its text is no longer what was found.
bool replaceHit(
  ScriptEditor editor,
  ScriptSearch search,
  SearchHit hit,
  String replacement,
) {
  if (hit.blockId.isEmpty) {
    final text = editor.draft(hit.sceneId).value;
    final there = findInScript(editor.source, search).any(
      (h) =>
          h.sceneId == hit.sceneId && h.start == hit.start && h.end == hit.end,
    );
    if (!there) return false;
    editor.updateScene(
      hit.sceneId,
      draft: text.replaceRange(hit.start, hit.end, replacement),
    );
    return true;
  }
  final block = editor.block(hit.blockId).value;
  if (block == null ||
      !search
          .matchesIn(block.text)
          .any((m) => m.start == hit.start && m.end == hit.end)) {
    return false;
  }
  editor.updateBlock(
    hit.blockId,
    text: block.text.replaceRange(hit.start, hit.end, replacement),
  );
  return true;
}

/// Replaces every place as one step of undo; returns how many.
int replaceInScript(
  ScriptEditor editor,
  ScriptSearch search,
  String replacement,
) => editor.together(() {
  final byText = <(String, String), List<SearchHit>>{};
  final hits = findInScript(editor.source, search);
  for (final hit in hits) {
    (byText[(hit.blockId, hit.sceneId)] ??= []).add(hit);
  }
  for (final MapEntry(key: (id, sceneId), value: places) in byText.entries) {
    final was = id.isEmpty
        ? editor.draft(sceneId).value
        : editor.block(id).value!.text;
    final text = StringBuffer();
    var from = 0;
    for (final hit in places) {
      text
        ..write(was.substring(from, hit.start))
        ..write(replacement);
      from = hit.end;
    }
    text.write(was.substring(from));
    id.isEmpty
        ? editor.updateScene(sceneId, draft: '$text')
        : editor.updateBlock(id, text: '$text');
  }
  return hits.length;
});

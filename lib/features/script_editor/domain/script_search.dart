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
/// [blockId].
class SearchHit {
  const SearchHit(this.blockId, this.start, this.end, {this.parked = false});
  final String blockId;
  final int start, end;

  /// In a scene that is put aside.
  final bool parked;
}

/// All places in playing order, those in parked scenes last.
List<SearchHit> findInScript(ScriptSource source, ScriptSearch search) {
  final parked = {
    for (final s in source.scenes)
      if (s.parked) s.id,
  };
  return [
    for (final block in source.blocks)
      if (search.looksIn(block))
        for (final m in search.matchesIn(block.text))
          SearchHit(
            block.id,
            m.start,
            m.end,
            parked: parked.contains(block.sceneId),
          ),
  ];
}

/// Replaces the single [hit], unless its text is no longer what was found.
bool replaceHit(
  ScriptEditor editor,
  ScriptSearch search,
  SearchHit hit,
  String replacement,
) {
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
  var count = 0;
  for (final block in editor.source.blocks) {
    if (!search.looksIn(block)) continue;
    final matches = search.matchesIn(block.text).toList();
    if (matches.isEmpty) continue;
    count += matches.length;
    final text = StringBuffer();
    var from = 0;
    for (final m in matches) {
      text
        ..write(block.text.substring(from, m.start))
        ..write(replacement);
      from = m.end;
    }
    text.write(block.text.substring(from));
    editor.updateBlock(block.id, text: '$text');
  }
  return count;
});

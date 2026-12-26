import 'dart:math';
import 'dart:typed_data';

import '../script_checks.dart' show letterDistance;
import '../script_editor.dart';
import '../script_parser.dart';
import '../script_source.dart';
import 'free_text.dart';

/// Puts the scene in order by [plan] and clears its free text, as one step of
/// undo. Lines that are the same or nearly so keep their ids, and with them
/// their notes and remarks; cues stay where they are between the lines. A plan
/// that says what the lines say changes none of them. Roles the script does
/// not have yet are added, and what is too long for one line becomes several.
///
/// Changes nothing and returns false when the plan does not say what the free
/// text says by now ([sameWords]), or has no line.
bool applyStructure(ScriptEditor editor, String sceneId, StructurePlan plan) {
  final source = editor.source;
  final scene = source.scenes.where((s) => s.id == sceneId).firstOrNull;
  if (scene == null || plan.lines.isEmpty) return false;
  if (scene.isFree && !sameWords(scene.draft, plan)) return false;
  editor.together(() {
    _Weaver(editor, source, sceneId, plan).run();
    if (scene.draft.isNotEmpty) editor.updateScene(sceneId, draft: '');
  });
  return true;
}

/// [text] in pieces that each fit into one line, cut where a paragraph ends, or
/// else a line, a sentence or at least a word.
Iterable<String> _inPieces(String text) sync* {
  var rest = text;
  while (rest.length > lineTextLimit) {
    final most = rest.substring(0, lineTextLimit);
    var end = 0;
    for (final cut in _cuts) {
      final at = most.lastIndexOf(cut);
      end = at < 0 ? 0 : cut.matchAsPrefix(most, at)!.end;
      // A few words by themselves are no better than a cut further down.
      if (end > lineTextLimit ~/ 4) break;
    }
    if (end <= 0) {
      // Never through a sign that takes two.
      end = lineTextLimit;
      if (rest.codeUnitAt(end - 1) & 0xFC00 == 0xD800) end--;
    }
    final piece = trimmedLines(rest.substring(0, end));
    if (piece.isNotEmpty) yield piece;
    rest = trimmedLines(rest.substring(end));
  }
  yield rest;
}

final _cuts = <Pattern>[
  RegExp(r'\n\s*\n'),
  '\n',
  RegExp(r'[.!?…]["”“»«’)]*\s'),
  RegExp(r'\s'),
];

/// One line as it is or is to be, for comparing.
class _Side {
  _Side(this.kind, this.speakers, this.text)
    : _names = [for (final name in speakers) roleName(name)].join('&');
  final BlockKind kind;

  /// Who speaks, as it is written.
  final List<String> speakers;
  final String text, _names;

  late final String key = '${kind.name}|$_names|$text';
  late final Map<String, int> words = () {
    final words = <String, int>{};
    for (final match in _word.allMatches(text.toLowerCase())) {
      words[match[0]!] = (words[match[0]!] ?? 0) + 1;
    }
    return words;
  }();
  late final int count = words.values.fold(0, (sum, n) => sum + n);
  static final _word = RegExp(r'[\p{L}\p{N}]+', unicode: true);

  bool speaksLike(_Side other) => kind == other.kind && _names == other._names;
}

/// A line of the scene. [read] is what the page makes of it: the same but for
/// blanks and brackets.
class _Old {
  _Old(this.block, this.own, this.read);
  final SourceBlock block;
  final _Side own;
  final _Side? read;

  bool isSame(_Side line) => line.key == own.key || line.key == read?.key;
  bool saysSame(_Side line) => line.text == own.text || line.text == read?.text;
}

class _Weaver {
  _Weaver(this.editor, this.source, this.sceneId, StructurePlan plan)
    : blocks = [
        for (final block in source.blocks)
          if (block.sceneId == sceneId) block,
      ] {
    _Side side(StructuredLine line) {
      final spoken = line.kind == BlockKind.dialogue;
      return _Side(
        line.kind,
        spoken && line.role != null
            ? speakersNamed(line.role!, source.roles)
            : const [],
        trimmedLines(line.text),
      );
    }

    wanted = [
      for (final line in plan.lines)
        if (line.text.length <= lineTextLimit)
          side(line)
        else
          for (final piece in _inPieces(trimmedLines(line.text)))
            side(line.copyWith(text: piece)),
    ];
    final roles = {for (final role in source.roles) role.id: role.name};
    final onPage = blocks.where(isOnPage).toList();
    final read = planLocally(freeTextOf(source, sceneId), source).lines;
    old = [
      for (final (i, block) in onPage.indexed)
        _Old(
          block,
          _Side(block.kind, [
            for (final id in block.roles) roles[id] ?? id,
          ], trimmedLines(block.text)),
          read.length == onPage.length ? side(read[i]) : null,
        ),
    ];
    _oldOf = List.filled(wanted.length, -1);
    _newOf = List.filled(old.length, -1);
  }

  final ScriptEditor editor;
  final ScriptSource source;
  final String sceneId;
  final List<SourceBlock> blocks;
  late final List<_Side> wanted;
  late final List<_Old> old;

  /// Which of [old] becomes which of [wanted], and back; -1 for none.
  late final List<int> _oldOf, _newOf;

  /// Those of [wanted] that were somewhere else before.
  final _moved = <int>{};

  void run() {
    _pair();
    if (_changesNothing) return;
    final others = _placeOthers();
    final gone = [
      for (final (i, line) in old.indexed)
        if (_newOf[i] < 0) line.block.id,
      ..._empty,
    ];
    if (gone.isNotEmpty) editor.deleteBlocks(gone);
    // What stays is in order already; the rest is put behind what comes
    // before it.
    var after = others[-1]?.lastOrNull;
    for (var i = 0; i < wanted.length; i++) {
      after = _put(i, after);
      after = others[i]?.lastOrNull ?? after;
    }
  }

  bool get _changesNothing {
    if (old.length != wanted.length || _moved.isNotEmpty) return false;
    for (final (i, line) in wanted.indexed) {
      if (_oldOf[i] < 0 || !old[_oldOf[i]].isSame(line)) return false;
    }
    return true;
  }

  /// Makes the line of the one it was, or a new one behind [after]. Returns
  /// its id.
  String _put(int i, String? after) {
    final line = wanted[i];
    List<String> roles() => [
      for (final name in line.speakers) editor.roleNamed(name),
    ];
    if (_oldOf[i] < 0) {
      return editor.insertBlock(
        sceneId: sceneId,
        after: after,
        kind: line.kind,
        roles: roles(),
        text: line.text,
      );
    }
    final was = old[_oldOf[i]], id = was.block.id;
    if (!was.isSame(line)) {
      editor.updateBlock(
        id,
        text: was.saysSame(line) ? null : line.text,
        kind: line.kind == was.block.kind ? null : line.kind,
        roles: switch (line.kind) {
          _ when was.own.speaksLike(line) => null,
          BlockKind.dialogue => roles(),
          BlockKind.direction => null,
          _ => was.block.roles.isEmpty ? null : const [],
        },
      );
    }
    if (_moved.contains(i)) {
      editor.moveBlocks([id], sceneId: sceneId, after: after);
    }
    return id;
  }

  // ---------------------------------------------------------------- Pairs

  void _pair() {
    var start = 0, end = old.length, stop = wanted.length;
    while (start < end && start < stop && old[start].isSame(wanted[start])) {
      _match(start, start);
      start++;
    }
    while (end > start &&
        stop > start &&
        old[end - 1].isSame(wanted[stop - 1])) {
      _match(--end, --stop);
    }
    // First the longest row of lines that are just the same.
    _bestRow(
      start,
      end,
      start,
      stop,
      (i, j) => old[i].isSame(wanted[j]) ? 1 : 0,
    );
    _betweenPairs(
      (from, end, to, stop) =>
          _bestRow(from, end, to, stop, (i, j) => _likeness(old[i], wanted[j])),
    );
    _betweenPairs(_matchByPlace);
    _matchMoved();
  }

  void _match(int from, int to) {
    _newOf[from] = to;
    _oldOf[to] = from;
  }

  /// Does [work] with the lines between any two that have found each other.
  void _betweenPairs(void Function(int from, int end, int to, int stop) work) {
    // Pairs that [work] makes come between those that are there.
    final there = [
      for (var i = 0; i < old.length; i++)
        if (_newOf[i] >= 0) (i, _newOf[i]),
      (old.length, wanted.length),
    ];
    var from = 0, to = 0;
    for (final (end, stop) in there) {
      if (end > from && stop > to) work(from, end, to, stop);
      from = end + 1;
      to = stop + 1;
    }
  }

  /// Pairs lines in order so that all together [fit] best; what fits by 0
  /// stays alone. In a very long scene a line is only looked for near the
  /// place it had.
  void _bestRow(
    int from,
    int end,
    int to,
    int stop,
    double Function(int i, int j) fit,
  ) {
    final n = end - from, m = stop - to;
    if (n <= 0 || m <= 0) return;
    final wide = n * m > 1000000 ? max(100, 500000 ~/ n) : m;
    final width = m + 1;
    final best = Float64List((n + 1) * width), fits = Float64List(n * m);
    for (var i = n - 1; i >= 0; i--) {
      final near = i * m ~/ n;
      for (var j = m - 1; j >= 0; j--) {
        var value = max(best[(i + 1) * width + j], best[i * width + j + 1]);
        if ((j - near).abs() <= wide) {
          final own = fits[i * m + j] = fit(from + i, to + j);
          if (own > 0) value = max(value, own + best[(i + 1) * width + j + 1]);
        }
        best[i * width + j] = value;
      }
    }
    for (var i = 0, j = 0; i < n && j < m;) {
      final own = fits[i * m + j], value = best[i * width + j];
      if (own > 0 && value == own + best[(i + 1) * width + j + 1]) {
        _match(from + i++, to + j++);
      } else if (value == best[(i + 1) * width + j]) {
        i++;
      } else {
        j++;
      }
    }
  }

  /// How much of the old line is in the new one, 0 when it is another.
  static double _likeness(_Old old, _Side line) {
    final was = old.own, same = was.speaksLike(line) ? .2 : .0;
    if (old.saysSame(line)) return 1.4 + same;
    if (was.count == 0 || line.count == 0) return 0;
    var common = 0;
    final (few, many) = was.words.length < line.words.length
        ? (was.words, line.words)
        : (line.words, was.words);
    for (final MapEntry(key: word, value: count) in few.entries) {
      common += min(count, many[word] ?? 0);
    }
    var like = 2 * common / (was.count + line.count);
    // Half of a line that was cut in two, or put together of two.
    if (common >= 3 && common == min(was.count, line.count)) {
      like = max(like, .5);
    }
    // Of a few short words one letter is a lot.
    if (like < .5 && was.count <= 3 && line.count <= 3) {
      final a = was.text.toLowerCase(), b = line.text.toLowerCase();
      if (letterDistance(a, b) * 3 <= max(a.length, b.length)) like = .5;
    }
    return like < .5 ? 0 : like + same;
  }

  /// As many lines as before, said by the same: they were written anew.
  void _matchByPlace(int from, int end, int to, int stop) {
    final count = end - from;
    if (count != stop - to) return;
    for (var k = 0; k < count; k++) {
      if (!old[from + k].own.speaksLike(wanted[to + k])) return;
    }
    for (var k = 0; k < count; k++) {
      _match(from + k, to + k);
    }
  }

  /// What was cut out here and put in there.
  void _matchMoved() {
    final left = [
      for (var i = 0; i < old.length; i++)
        if (_newOf[i] < 0) i,
    ];
    for (var j = 0; j < wanted.length && left.isNotEmpty; j++) {
      if (_oldOf[j] >= 0) continue;
      final line = wanted[j];
      var at = left.indexWhere((i) => old[i].isSame(line));
      if (at < 0 && line.count > 3) {
        at = left.indexWhere((i) => _likeness(old[i], line) >= .8);
      }
      if (at < 0) continue;
      _match(left.removeAt(at), j);
      _moved.add(j);
    }
  }

  // ------------------------------------------------- What is not on the page

  /// The cues, by the one of [wanted] they come after; -1 is the beginning.
  /// What stands between two lines that stay, stays between them, and as far
  /// from both as it was.
  Map<int, List<String>> _placeOthers() {
    final places = <int, List<String>>{};
    final index = {for (final (i, o) in old.indexed) o.block.id: i};
    // The last line that stayed, how many have gone since, and the cues that
    // came with them.
    var last = -1, passed = 0;
    var waiting = <({String id, int passed})>[];
    void settle(int next) {
      final added = next - last - 1;
      for (final (:id, passed: before) in waiting) {
        final behind = passed == 0 ? 0 : (before * added / passed).round();
        (places[last + behind] ??= []).add(id);
      }
      waiting = [];
      passed = 0;
      last = next;
    }

    for (final block in blocks) {
      final i = index[block.id];
      if (i == null) {
        if (!_empty.contains(block.id)) {
          waiting.add((id: block.id, passed: passed));
        }
      } else if (_newOf[i] >= 0 && !_moved.contains(_newOf[i])) {
        settle(_newOf[i]);
      } else {
        passed++;
      }
    }
    settle(wanted.length);
    return places;
  }

  /// Lines somebody began and left empty. They go once the scene is written
  /// anew, unless something hangs on them.
  late final Set<String> _empty = () {
    final noted = {
      for (final note in source.notes)
        if (note.on == NoteTarget.block) note.target,
    };
    return {
      for (final block in blocks)
        if ((block.kind == BlockKind.dialogue ||
                block.kind == BlockKind.direction) &&
            block.text.trim().isEmpty &&
            block.microphone.trim().isEmpty &&
            !noted.contains(block.id))
          block.id,
    };
  }();
}

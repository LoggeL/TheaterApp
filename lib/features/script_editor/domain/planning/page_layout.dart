import 'dart:math' as math;
import 'dart:typed_data';

import '../free/free_lines.dart';
import '../script_source.dart';
import 'page_format.dart';
import 'page_type.dart';
import 'printouts.dart' show speakersOf;
import 'scene_plan.dart' show sceneName;

export 'page_type.dart' show PageFace;

/// The script on A4 pages of a normal type, by which its author measures how
/// long it is. The screen and the printout both take the pages from here, and
/// a document for a word processor is set by the same rules:
///
/// - The heading of a scene is bold, with an empty line above it. Place and
///   time follow in italics on the next line, without a gap.
/// - 'MARTA:' stands in bold before what she says, on the same line, and the
///   text goes on below it from the left margin. What is in brackets is in
///   italics.
/// - A direction is in italics, a cue begins with 'LICHT:'; each is a
///   paragraph of its own.
/// - The gap the author chose lies between all of these, and above a heading
///   as well as its empty line. Neither stands at the top of a page.
/// - A page never ends with the heading of a scene, nor with the first line of
///   a paragraph, and never begins with the last one.
/// - What lies in the store, notes and empty lines are not there.
/// - A scene that is written freely is set as it was written, line by line;
///   its blocks are [FreeLine]s, see [inDraft] and [pageInDraft].
class ScriptPages {
  /// Costs one addition for each line of the script that is as it was when it
  /// was last set, and nothing at all for a [source] asked about again.
  factory ScriptPages.of(ScriptSource source, PageFormat format) {
    final kept = _made[source];
    return kept != null && kept.format == format
        ? kept
        : _made[source] = ScriptPages._(asWritten(source), format);
  }

  ScriptPages._(this._source, this.format) {
    final setter = _Setter(_source, format)..run();
    final empty = setter.empty;
    count = empty ? 0 : setter.page;
    length = empty ? 0 : setter.place;
    breaks = empty ? const [] : setter.breaks;
    _starts = setter.starts;
    _scenes = empty ? const {} : setter.scenes;
  }

  static final _made = Expando<ScriptPages>();

  final ScriptSource _source;
  final PageFormat format;

  /// 0 as long as nothing is written.
  late final int count;

  /// The pages with the last one only as far as it is filled: 12.4.
  late final double length;

  /// Where page 2, 3 and so on begin.
  late final List<PageBreak> breaks;

  /// Where each block begins, in pages from the top of the first one; below
  /// zero for what is not there.
  late final Float64List _starts;

  /// Where each scene begins, and where the next one does.
  late final Map<String, (double, double)> _scenes;

  late final _places = {
    for (final (i, block) in _source.blocks.indexed) block.id: i,
  };

  /// The page on which the block begins. An empty one is where it would be
  /// written; 0 for one in the store or unknown.
  int pageOf(String blockId) {
    final place = _places[blockId];
    return place == null || count == 0
        ? 0
        : math.min(count, _starts[place].floor() + 1);
  }

  /// The page with the heading of the scene, 0 for one in the store.
  int pageOfScene(String sceneId) {
    final scene = _scenes[sceneId];
    return scene == null ? 0 : scene.$1.floor() + 1;
  }

  /// The page on which the free text of a scene stands at [offset]; 0 without
  /// one, and in the store.
  int pageInDraft(String sceneId, int offset) {
    FreeLine? line;
    for (final block in _source.blocks) {
      if (block is! FreeLine || block.sceneId != sceneId) continue;
      if (line != null && block.start > offset) break;
      line = block;
    }
    if (line == null) return 0;
    return breaks
        .where((b) => b.blockId == line!.id && b.sceneId == null)
        .where((b) => b.offset > 0 && line!.start + b.offset <= offset)
        .fold(pageOf(line.id), (page, b) => math.max(page, b.page));
  }

  /// Where in which free text the page of [at] begins; null when it is not in
  /// one.
  ({String sceneId, int offset})? inDraft(PageBreak at) =>
      switch (_places[at.blockId]) {
        final place? when at.sceneId == null => switch (_source.blocks[place]) {
          final FreeLine line => (
            sceneId: line.sceneId,
            offset: line.start + at.offset,
          ),
          _ => null,
        },
        _ => null,
      };

  /// In pages. The lengths of all scenes add up to [length].
  double lengthOfScene(String sceneId) {
    final scene = _scenes[sceneId];
    return scene == null ? 0 : scene.$2 - scene.$1;
  }

  /// Every line with its place on the page, for printing.
  late final List<PageSheet> sheets = count == 0
      ? const []
      : (_Setter(_source, format, sheets: [])..run()).sheets!;

  /// Between two paragraphs, in points.
  static double gapOf(PageFormat format) => switch (format.gap) {
    ParagraphGap.none => 0,
    ParagraphGap.small => 6,
    ParagraphGap.line => lineOf(format),
  };

  /// The height of a line in points.
  static double lineOf(PageFormat format) =>
      format.size * PageType.of(format.font).natural * format.lineHeight;
}

/// The beginning of a page other than the first.
class PageBreak {
  const PageBreak(this.page, this.blockId, this.offset, [this.sceneId]);
  final int page;

  /// The page begins in this block, at [offset] of its text; 0 is before the
  /// block. When it begins with the heading of a scene, this is the first
  /// block below it: '' at the very end, where none follows.
  final String blockId;
  final int offset;

  /// The scene whose heading comes first on the page.
  final String? sceneId;

  @override
  bool operator ==(Object other) =>
      other is PageBreak &&
      other.page == page &&
      other.blockId == blockId &&
      other.offset == offset &&
      other.sceneId == sceneId;
  @override
  int get hashCode => Object.hash(page, blockId, offset, sceneId);
  @override
  String toString() =>
      'page $page at $blockId:$offset${sceneId == null ? '' : ' ($sceneId)'}';
}

/// One set page.
class PageSheet {
  PageSheet(this.scene);

  /// The scene it begins in.
  final SourceScene scene;
  final lines = <SetLine>[];
}

/// One line of a page.
class SetLine {
  const SetLine(this.top, this.runs, this.kind);

  /// In points below the margin.
  final double top;
  final List<SetRun> runs;

  /// Null in the heading of a scene.
  final BlockKind? kind;
  String get text => runs.map((r) => r.text).join();
}

/// A stretch of a line in one style.
class SetRun {
  const SetRun(this.text, this.face);
  final String text;
  final PageFace face;
}

/// What a cue begins with on the page, as it is recognised when pasted.
String cueLabel(BlockKind kind) => switch (kind) {
  BlockKind.lighting => 'LICHT',
  BlockKind.audio => 'TON',
  BlockKind.technical => 'TECHNIK',
  BlockKind.props => 'REQUISITE',
  BlockKind.microphone => 'MIKROFON',
  BlockKind.dialogue || BlockKind.direction => '',
};

final _aside = RegExp(r'\([^()]*\)|\[[^\[\]]*\]');

/// A paragraph as it stands on the page, with its styles.
class _Paragraph {
  _Paragraph(this.text, this.faces, {this.shift = 0});

  factory _Paragraph.block(SourceBlock block, String speaker) {
    final written = block.text.trim();
    if (written.isEmpty) return _Paragraph('', const []);
    final skipped = block.text.length - block.text.trimLeft().length;
    if (block.kind == BlockKind.direction) {
      return _Paragraph(written, [
        (written.length, PageFace.italic),
      ], shift: skipped);
    }
    final spoken = block.kind == BlockKind.dialogue;
    if (block is FreeLine) {
      final lead = math.max(0, block.lead - skipped);
      return _Paragraph(written, [
        if (lead > 0) (math.min(lead, written.length), PageFace.bold),
        for (final match in _aside.allMatches(written, lead)) ...[
          (match.start, PageFace.regular),
          (match.end, PageFace.italic),
        ],
        (written.length, PageFace.regular),
      ], shift: skipped);
    }
    final name = spoken ? speaker : cueLabel(block.kind);
    final lead = name.isEmpty ? '' : '$name: ', text = '$lead$written';
    return _Paragraph(text, [
      if (spoken) ...[
        if (lead.isNotEmpty) (lead.length, PageFace.bold),
        for (final match in _aside.allMatches(text, lead.length)) ...[
          (match.start, PageFace.regular),
          (match.end, PageFace.italic),
        ],
      ],
      (text.length, PageFace.regular),
    ], shift: skipped - lead.length);
  }

  factory _Paragraph.scene(SourceScene scene) {
    final name = sceneName(scene), setting = scene.setting.trim();
    final text = setting.isEmpty ? name : '$name\n$setting';
    return _Paragraph(text, [
      (name.length, PageFace.bold),
      (text.length, PageFace.italic),
    ]);
  }

  final String text;

  /// Each style up to where it ends.
  final List<(int, PageFace)> faces;

  /// From a place in [text] to the same one in what was written.
  final int shift;

  List<SetRun> runs(int from, int to) {
    final runs = <SetRun>[];
    var start = from;
    for (final (end, face) in faces) {
      if (end <= start) continue;
      final stop = math.min(end, to);
      if (stop > start) runs.add(SetRun(text.substring(start, stop), face));
      start = math.max(start, stop);
      if (start >= to) break;
    }
    return runs;
  }
}

/// Where the lines of a paragraph begin and end, as long as it, its speaker,
/// the typeface and the width stay the same.
class _Lines {
  _Lines(_Paragraph paragraph, this.speaker, this.font, this.limit)
    : _shift = paragraph.shift,
      _at = paragraph.text.isEmpty
          ? const []
          : _broken(paragraph, PageType.of(font), limit);

  static final _kept = Expando<_Lines>();

  /// [entry] is a block or a scene.
  static _Lines of(Object entry, String speaker, PageFont font, int limit) {
    final kept = _kept[entry];
    if (kept != null &&
        kept.limit == limit &&
        kept.font == font &&
        kept.speaker == speaker) {
      return kept;
    }
    return _kept[entry] = _Lines(
      _paragraphOf(entry, speaker),
      speaker,
      font,
      limit,
    );
  }

  static _Paragraph _paragraphOf(Object entry, String speaker) =>
      entry is SourceBlock
      ? _Paragraph.block(entry, speaker)
      : _Paragraph.scene(entry as SourceScene);

  final String speaker;
  final PageFont font;
  final int limit, _shift;

  /// Start and end of each line, one after the other.
  final List<int> _at;
  int get count => _at.length >> 1;

  /// Where [line] begins in what was written.
  int offsetOf(int line) => math.max(0, _at[2 * line] + _shift);

  List<List<SetRun>> runs(Object entry, int from, int to) {
    final paragraph = _paragraphOf(entry, speaker);
    return [
      for (var i = from; i < to; i++)
        paragraph.runs(_at[2 * i], _at[2 * i + 1]),
    ];
  }

  /// The last line up to [to] a page may begin with when the one before ends
  /// after [from]: two lines at least stay on either side, and a name with the
  /// first word of its text. [from] when there is none.
  int cut(int from, int to) {
    for (var i = math.min(to, count - 2); i >= from + 2; i--) {
      if (offsetOf(i) > 0) return i;
    }
    return from;
  }

  /// How many lines have to stand below the heading of a scene.
  late final int least = () {
    for (var i = 2; i <= count - 2; i++) {
      if (offsetOf(i) > 0) return i;
    }
    return count;
  }();
}

final _letter = RegExp(r'[\p{L}\d]', unicode: true);

/// Breaks [paragraph] into lines of at most [limit]: at spaces, which then
/// hang over the margin, and after a hyphen or dash inside a word. A word too
/// long for a line of its own is broken where that ends.
List<int> _broken(_Paragraph paragraph, PageType type, int limit) {
  final text = paragraph.text, faces = paragraph.faces, lines = <int>[];
  // Of the line so far: where it begins, where its last sign ends, and its
  // width with all spaces.
  var start = 0, end = 0, width = 0;
  // The last place to break it: where the next line would begin, where this
  // one would end, and what it would be rid of.
  var next = -1, nextEnd = 0, nextWidth = 0;
  var style = 0;
  bool letterAt(int i) =>
      i >= 0 && i < text.length && _letter.hasMatch(text[i]);

  var i = 0;
  while (i < text.length) {
    while (faces[style].$1 <= i) {
      style++;
    }
    var rune = text.codeUnitAt(i), after = i + 1;
    if (rune & 0xfc00 == 0xd800 && after < text.length) {
      final low = text.codeUnitAt(after);
      if (low & 0xfc00 == 0xdc00) {
        rune = 0x10000 + ((rune & 0x3ff) << 10) + (low & 0x3ff);
        after++;
      }
    }
    if (_endsLine(rune)) {
      if (rune == 0x0d && after < text.length && text[after] == '\n') after++;
      lines
        ..add(start)
        ..add(math.max(start, end));
      start = end = i = after;
      width = 0;
      next = -1;
      continue;
    }
    final wide = type.widthOf(rune, faces[style].$2);
    if (_isSpace(rune)) {
      width += wide;
      i = after;
      if (end > start) {
        next = i;
        nextEnd = end;
        nextWidth = width;
      }
      continue;
    }
    while (width + wide > limit && i > start && wide > 0) {
      lines.add(start);
      if (next > start) {
        lines.add(nextEnd);
        start = next;
        width -= nextWidth;
      } else {
        lines.add(i);
        start = i;
        width = 0;
      }
      next = -1;
    }
    width += wide;
    i = end = after;
    if (_isDash(rune) && letterAt(end - 2) && letterAt(end)) {
      next = nextEnd = end;
      nextWidth = width;
    }
  }
  if (end > start || lines.isEmpty) {
    lines
      ..add(start)
      ..add(end);
  }
  return lines;
}

bool _endsLine(int rune) =>
    rune >= 0x0a && rune <= 0x0d ||
    rune == 0x85 ||
    rune == 0x2028 ||
    rune == 0x2029;

/// Spaces a line may end at, that is all but those that hold words together.
bool _isSpace(int rune) =>
    rune == 0x20 ||
    rune == 0x09 ||
    rune >= 0x2002 && rune <= 0x200b && rune != 0x2007 ||
    rune == 0x3000;

bool _isDash(int rune) =>
    rune == 0x2d ||
    rune == 0x2f ||
    rune == 0x2010 ||
    rune == 0x2013 ||
    rune == 0x2014;

/// Puts one paragraph below the other and turns the page where it is full.
class _Setter {
  _Setter(this._source, this._format, {this.sheets})
    : _line = ScriptPages.lineOf(_format),
      _gap = ScriptPages.gapOf(_format),
      _height = _points(PageFormat.height - 2 * _format.margin),
      _limit =
          (_points(PageFormat.width - 2 * _format.margin) /
                  _format.size *
                  PageType.perEm)
              .floor();

  /// What rounding may add up to, in points.
  static const _hair = 1e-5;

  static double _points(double millimetres) => millimetres * 72 / 25.4;

  final ScriptSource _source;
  final PageFormat _format;
  final double _line, _gap, _height;
  final int _limit;
  final List<PageSheet>? sheets;

  final breaks = <PageBreak>[];
  late final starts = Float64List(_source.blocks.length);
  final scenes = <String, (double, double)>{};

  /// Whether nothing at all is written.
  bool empty = true;
  int page = 1;

  /// How far this page is filled, and whether anything is on it.
  double _y = 0;
  bool _fresh = true;
  late SourceScene _scene;

  /// In pages from the top of the first one.
  double get place => page - 1 + _y / _height;

  void run() {
    final blocks = _source.blocks,
        roles = {for (final r in _source.roles) r.id: r};
    String speaker(SourceBlock block) => switch (block.roles) {
      _ when block.kind != BlockKind.dialogue || block is FreeLine => '',
      [] => '',
      [final id] => roles[id]?.name ?? id,
      _ => speakersOf(block, roles),
    };
    _Lines linesOf(SourceBlock block) =>
        _Lines.of(block, speaker(block), _format.font, _limit);

    starts.fillRange(0, starts.length, -1);
    final order = _order();
    var at = 0;
    (String, double)? before;
    for (final scene in _source.scenes) {
      if (scene.parked) continue;
      // The first block of the scene that has text, or of a later one.
      final from = at;
      while (at < order.length && blocks[order[at]].sceneId == scene.id) {
        at++;
      }
      _Lines? first;
      var firstId = '';
      for (var i = from; i < order.length && firstId.isEmpty; i++) {
        final lines = linesOf(blocks[order[i]]);
        if (lines.count == 0) continue;
        firstId = blocks[order[i]].id;
        if (i < at) first = lines;
      }
      _scene = scene;
      final head = _Lines.of(scene, '', _format.font, _limit);
      final above = _line + _gap;
      final below = first == null ? 0 : _gap + first.least * _line;
      if (!_fresh &&
          _y + above + head.count * _line + below > _height + _hair) {
        _turn(firstId, 0, scene.id);
      }
      final start = place;
      if (before case (final id, final from)) scenes[id] = (from, start);
      before = (scene.id, start);
      _put(scene, head, above, null, firstId, scene.id);
      for (var i = from; i < at; i++) {
        final block = blocks[order[i]], lines = linesOf(block);
        if (lines.count == 0) {
          starts[order[i]] = place;
          continue;
        }
        empty = false;
        starts[order[i]] = _put(block, lines, _gap, block.kind, block.id);
      }
    }
    if (before case (final id, final from)) scenes[id] = (from, place);
  }

  /// The places of the played blocks, scene by scene. They come that way, but
  /// nothing else checks it.
  List<int> _order() {
    final blocks = _source.blocks;
    final rank = <String, int>{};
    for (final scene in _source.scenes) {
      if (!scene.parked) rank[scene.id] = rank.length;
    }
    final order = <int>[];
    var last = 0, sorted = true;
    String? sceneId;
    int? own;
    for (var i = 0; i < blocks.length; i++) {
      if (blocks[i].sceneId != sceneId) {
        sceneId = blocks[i].sceneId;
        own = rank[sceneId];
        if (own != null) {
          sorted &= own >= last;
          last = own;
        }
      }
      if (own != null) order.add(i);
    }
    if (!sorted) {
      int compare(int a, int b) {
        final by = rank[blocks[a].sceneId]! - rank[blocks[b].sceneId]!;
        return by == 0 ? a - b : by;
      }

      order.sort(compare);
    }
    return order;
  }

  /// Sets [lines], [gap] below what is there, and tells where they begin.
  /// When the page is full, the next one begins in [blockId], or with the
  /// heading of [sceneId].
  double _put(
    Object entry,
    _Lines lines,
    double gap,
    BlockKind? kind,
    String blockId, [
    String? sceneId,
  ]) {
    final count = lines.count;
    var from = 0, start = 0.0;
    while (true) {
      final top = _fresh ? 0.0 : _y + gap;
      var to = count;
      if (top + (to - from) * _line > _height + _hair) {
        final room = ((_height + _hair - top) / _line).floor();
        to = lines.cut(from, from + room);
        if (to == from) {
          if (!_fresh) {
            _turn(blockId, _offset(lines, from, sceneId), sceneId);
            continue;
          }
          // Not even a whole page holds it.
          to = from + math.max(1, math.min(room, count - from));
        }
      }
      if (from == 0) start = page - 1 + top / _height;
      if (sheets != null) _show(entry, lines, from, to, top, kind);
      _y = top + (to - from) * _line;
      _fresh = false;
      if (to == count) return start;
      from = to;
      _turn(blockId, _offset(lines, from, sceneId), sceneId);
    }
  }

  static int _offset(_Lines lines, int line, String? sceneId) =>
      line == 0 || sceneId != null ? 0 : lines.offsetOf(line);

  void _show(
    Object entry,
    _Lines lines,
    int from,
    int to,
    double top,
    BlockKind? kind,
  ) {
    if (_fresh) sheets!.add(PageSheet(_scene));
    for (final (i, runs) in lines.runs(entry, from, to).indexed) {
      sheets!.last.lines.add(SetLine(top + i * _line, runs, kind));
    }
  }

  void _turn(String blockId, int offset, [String? sceneId]) {
    page++;
    _y = 0;
    _fresh = true;
    breaks.add(PageBreak(page, blockId, offset, sceneId));
  }
}

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../../../shared/format.dart';
import '../../domain/planning/page_format.dart';
import '../../domain/planning/page_layout.dart';
import '../../domain/planning/source_memo.dart';
import 'workbench.dart';

/// A page that begins in a row of the manuscript, so many characters into
/// its text; 0 is above the row.
typedef PageStart = ({int page, int offset});

/// How long the script is on pages of paper, and where in the manuscript they
/// begin. It follows [ScriptInsight] in the pauses of writing, never a single
/// key.
class PageCount extends ChangeNotifier {
  PageCount(this._insight, {required this.format, required this.marks}) {
    _insight.addListener(_measure);
    format.addListener(_measure);
    marks.addListener(_measure);
    _read();
  }
  final ScriptInsight _insight;

  /// The type and margins the member measures by.
  final ValueNotifier<PageFormat> format;

  /// Whether the manuscript shows where pages begin.
  final ValueNotifier<bool> marks;

  /// The same as long as every line, scene and role is.
  final _script = SourceMemo((source) => source);
  ScriptPages? _pages;
  bool? _marked;
  Map<PageRow, List<PageStart>> _starts = const {};

  /// 0 as long as nothing is written.
  int get count => _pages!.count;

  /// The pages that begin in [row], none while they are not to be seen.
  List<PageStart> startsIn(PageRow row) => _starts[row] ?? const [];

  /// How long a scene is, in words; null for one that does not count.
  String? lengthOf(String sceneId) => switch (_pages!.lengthOfScene(sceneId)) {
    > 0 && final length => pageLength(length),
    _ => null,
  };

  /// The page of a place in the script, [offset] characters into a line; null
  /// for what does not count.
  int? pageAt(PageRow row, [int offset = 0]) {
    if (count == 0) return null;
    if (row.kind == RowKind.sheet) {
      final page = _pages!.pageInDraft(row.id, offset);
      if (page > 0) return page;
    }
    final first = row.kind == RowKind.line
        ? _pages!.pageOf(row.id)
        : _pages!.pageOfScene(row.id);
    if (first == 0) return null;
    return _pages!.breaks
        .where((b) => row.kind == RowKind.line && b.blockId == row.id)
        .where((b) => b.sceneId == null && b.offset > 0 && b.offset <= offset)
        .fold<int>(first, (page, b) => math.max(page, b.page));
  }

  void _measure() {
    if (_read()) notifyListeners();
  }

  /// False when all is as before: the insight also hears of what is no text,
  /// like being saved.
  bool _read() {
    final script = _script.of(_insight.editor.source);
    final pages = ScriptPages.of(script, format.value);
    if (identical(pages, _pages) && marks.value == _marked) return false;
    _pages = pages;
    _marked = marks.value;
    final starts = <PageRow, List<PageStart>>{};
    if (marks.value) {
      for (final at in pages.breaks) {
        final PageBreak(:page, :blockId, :offset, :sceneId) = at;
        if (pages.inDraft(at) case final place?) {
          (starts[PageRow(RowKind.sheet, place.sceneId)] ??= []).add((
            page: page,
            offset: place.offset,
          ));
          continue;
        }
        final row = sceneId == null
            ? PageRow(RowKind.line, blockId)
            : PageRow(RowKind.scene, sceneId);
        (starts[row] ??= []).add((page: page, offset: offset));
      }
    }
    _starts = starts;
    return true;
  }

  @override
  void dispose() {
    _insight.removeListener(_measure);
    format.removeListener(_measure);
    marks.removeListener(_measure);
    super.dispose();
  }
}

/// '38 Seiten'.
String pagesText(int count) => Fmt.count(count, 'Seite', 'Seiten');

/// A length to the tenth: '1,5 Seiten', at least '0,1 Seiten'.
String pageLength(double length) {
  final tenths = math.max(1, (length * 10).round());
  return tenths % 10 == 0
      ? pagesText(tenths ~/ 10)
      : '${Fmt.integer.format(tenths ~/ 10)},${tenths % 10} Seiten';
}

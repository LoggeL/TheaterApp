import 'package:flutter/foundation.dart';

import '../../domain/script_search.dart';
import 'line_text.dart' show TextMark;
import 'writing_desk.dart';

/// The search in the script: what is looked for and where it was found.
/// Listeners hear when the places or the current one change.
class FindState extends ChangeNotifier {
  FindState(this.desk);
  final WritingDesk desk;

  ScriptSearch _search = const ScriptSearch('');
  List<SearchHit> _hits = const [];
  Map<String, List<SearchHit>> _byLine = const {};
  int _current = -1;
  bool _open = false;

  ScriptSearch get search => _search;
  List<SearchHit> get hits => _hits;

  /// Index of the place shown now, -1 without any.
  int get current => _current;
  SearchHit? get hit =>
      _current >= 0 && _current < _hits.length ? _hits[_current] : null;
  bool get open => _open;

  /// Where one is now, to look from there for something else.
  ({String id, int offset})? get place => switch (hit) {
    null => null,
    final hit when hit.blockId.isEmpty => (id: hit.sceneId, offset: hit.start),
    final hit => (id: hit.blockId, offset: hit.start),
  };
  List<SearchHit> on(String blockId) => _byLine[blockId] ?? const [];

  /// What was found on the page of a scene written freely: in its text, or
  /// in the lines it is only shown from so far.
  List<TextMark> marksIn(String sceneId) => _hits.isEmpty
      ? const []
      : [
          for (final hit in _byLine['draft $sceneId'] ?? const <SearchHit>[])
            (start: hit.start, end: hit.end),
          if (!(desk.scene(sceneId)?.isFree ?? false))
            for (final id in desk.linesBeneath(sceneId))
              for (final hit in on(id)) ?_beneath(hit),
        ];

  /// Where the place shown now is on that page.
  TextMark? markedIn(String sceneId) => switch (hit) {
    final hit? when hit.sceneId == sceneId => (start: hit.start, end: hit.end),
    final hit? when desk.sceneOf(hit.blockId) == sceneId => _beneath(hit),
    _ => null,
  };

  TextMark? _beneath(SearchHit hit) =>
      switch (desk.offsetBeneath(hit.blockId, hit.start)) {
        null => null,
        final at => (start: at, end: at + hit.end - hit.start),
      };

  /// Starts at the line or scene [from] or the next below it; [offset] is in
  /// the text of a scene written freely.
  void look(ScriptSearch search, {String? from, int offset = 0}) {
    _open = true;
    _search = search;
    _collect();
    _current = _hits.isEmpty ? -1 : 0;
    if (from != null && _hits.isNotEmpty) {
      final start = _placeOf(from, offset);
      final next = _hits.indexWhere((h) => !_isBefore(_placeOfHit(h), start));
      if (next >= 0) _current = next;
    }
    _show();
    notifyListeners();
  }

  void step(int by) {
    if (_hits.isEmpty) return;
    _current = (_current + by) % _hits.length;
    _show();
    notifyListeners();
  }

  void replace(String replacement) {
    final hit = this.hit;
    if (hit == null) return;
    replaceHit(desk.editor, _search, hit, replacement);
    _collect();
    // The replacement may contain what is looked for: go on behind it.
    final next = _hits.indexWhere(
      (h) => h.blockId == hit.blockId && h.sceneId == hit.sceneId
          ? h.start >= hit.start + replacement.length
          : (desk.indexOf(_rowOf(h)) ?? 0) > (desk.indexOf(_rowOf(hit)) ?? 0) ||
                // Several lines may be shown on one page.
                _isBefore(_placeOfHit(hit), _placeOfHit(h)),
    );
    _current = _hits.isEmpty ? -1 : (next < 0 ? 0 : next);
    _show();
    notifyListeners();
  }

  int replaceAll(String replacement) {
    final count = replaceInScript(desk.editor, _search, replacement);
    _collect();
    _current = _hits.isEmpty ? -1 : 0;
    notifyListeners();
    return count;
  }

  /// Looks again after the script changed.
  void refresh() {
    if (!_open || _search.query.isEmpty) return;
    _collect();
    if (_current >= _hits.length) _current = _hits.length - 1;
    if (_current < 0 && _hits.isNotEmpty) _current = 0;
    notifyListeners();
  }

  void close() {
    if (!_open) return;
    _open = false;
    _hits = const [];
    _byLine = const {};
    _current = -1;
    notifyListeners();
  }

  void _collect() {
    _hits = _search.query.isEmpty
        ? const []
        : findInScript(desk.editor.source, _search);
    final byLine = <String, List<SearchHit>>{};
    for (final hit in _hits) {
      (byLine[hit.blockId.isEmpty ? 'draft ${hit.sceneId}' : hit.blockId] ??=
              [])
          .add(hit);
    }
    _byLine = byLine;
  }

  /// The row in which one sees [hit].
  PageRow _rowOf(SearchHit hit) {
    if (hit.blockId.isEmpty) return PageRow(RowKind.sheet, hit.sceneId);
    final scene = desk.sceneOf(hit.blockId);
    return scene != null && desk.isSheet(scene)
        ? PageRow(RowKind.sheet, scene)
        : PageRow(RowKind.line, hit.blockId);
  }

  /// Which row of the page [id] is in, and where in the text of that.
  (int, int) _placeOf(String id, int offset) {
    int? row(RowKind kind) => desk.indexOf(PageRow(kind, id));
    if (row(RowKind.line) case final line?) return (line, 0);
    if (row(RowKind.sheet) case final page?) return (page, offset);
    if (row(RowKind.scene) case final scene?) return (scene, 0);
    final scene = desk.sceneOf(id);
    final page = scene == null
        ? null
        : desk.indexOf(PageRow(RowKind.sheet, scene));
    return (page ?? 0, page == null ? 0 : desk.offsetBeneath(id, offset) ?? 0);
  }

  (int, int) _placeOfHit(SearchHit hit) {
    final row = _rowOf(hit);
    return (
      desk.indexOf(row) ?? 0,
      row.kind == RowKind.line
          ? 0
          : hit.blockId.isEmpty
          ? hit.start
          : _beneath(hit)?.start ?? 0,
    );
  }

  static bool _isBefore((int, int) a, (int, int) b) =>
      a.$1 < b.$1 || a.$1 == b.$1 && a.$2 < b.$2;

  void _show() {
    if (hit case final hit?) {
      final row = _rowOf(hit);
      if (desk.indexOf(row) == null) desk.shelfOpen = true;
      desk.view?.show(
        row,
        offset: row.kind == RowKind.line ? null : _placeOfHit(hit).$2,
      );
    }
  }
}

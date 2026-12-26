import 'package:flutter/foundation.dart';

import '../../domain/script_search.dart';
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
  List<SearchHit> on(String blockId) => _byLine[blockId] ?? const [];

  /// The places in the free text of a scene.
  List<SearchHit> inDraft(String sceneId) =>
      _byLine['draft $sceneId'] ?? const [];

  /// Starts at the line [from] or the next below it.
  void look(ScriptSearch search, {String? from}) {
    _open = true;
    _search = search;
    _collect();
    _current = _hits.isEmpty ? -1 : 0;
    if (from != null && _hits.isNotEmpty) {
      final start = desk.indexOf(PageRow(RowKind.line, from)) ?? 0;
      final next = _hits.indexWhere(
        (h) => (desk.indexOf(_rowOf(h)) ?? 0) >= start,
      );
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
          : (desk.indexOf(_rowOf(h)) ?? 0) > (desk.indexOf(_rowOf(hit)) ?? 0),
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

  static PageRow _rowOf(SearchHit hit) => hit.blockId.isEmpty
      ? PageRow(RowKind.scene, hit.sceneId)
      : PageRow(RowKind.line, hit.blockId);

  void _show() {
    if (hit case final hit?) {
      final row = _rowOf(hit);
      if (desk.indexOf(row) == null) desk.shelfOpen = true;
      desk.view?.show(row);
    }
  }
}

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/app_controller.dart';
import '../../../data/api_client.dart';
import '../../scripts/data/story_sharing.dart';
import '../domain/script_editor.dart';

export '../../scripts/data/story_sharing.dart';

/// Who else reads the scenes of the open script, and what the reviewers
/// remarked on it. Only its owner knows. Kept beside the script: it does not
/// belong to its text, is never undone and goes to the server at once.
class SceneSharing extends ChangeNotifier {
  SceneSharing(
    this._controller,
    this.editor, {
    this.pause = const Duration(seconds: 12),
  }) {
    _savedAt = editor.savedAt;
    _unpublished = editor.hasUnpublished;
    _edition = editor.publishedEdition;
    _partial = editor.isPartiallyPublished;
    editor.access.addListener(_accessChanged);
    editor.addListener(_saved);
    editor.structure.addListener(_arranged);
    editor.remarksVersion?.addListener(_loadRemarks);
    _accessChanged();
    _loadRemarks();
  }

  final AppController _controller;
  final ScriptEditor editor;

  /// How long after something was written the server is asked whether a shared
  /// scene reads differently now, and after a failure once more.
  final Duration pause;

  String get _id => editor.productionId;
  bool _disposed = false;

  // -------------------------------------------------------------- Shares

  StoryShares? _shares;
  DateTime? _savedAt;
  late bool _unpublished;
  int? _edition;
  bool _partial = false;
  Timer? _look;

  /// Whether the member decides who reads the scenes.
  bool get isOwner => editor.access.value.isOwner;

  /// Null until they are known.
  StoryShares? get shares => _shares;

  SceneReaders readersOf(String sceneId) =>
      _shares?.readersOf(sceneId) ?? SceneReaders.author;

  /// Whether a shared scene reads differently than its readers see it.
  bool isChanged(String sceneId) => _shares?.scenes[sceneId]?.changed ?? false;

  /// The shares as they are now, for a page that shows them: what was written
  /// last counts as a change, too.
  Future<StoryShares> load() async {
    await editor.flush();
    return _ask();
  }

  Future<StoryShares> _ask() async =>
      _adopt(await _controller.storyShares(_id));

  /// Changes who reads the [scenes]. Those nobody read so far, and those in
  /// [release], are read as they are now.
  Future<StoryShares> share(
    Map<String, SceneReaders> scenes, {
    Set<String> release = const {},
  }) async {
    // Taking something back does not depend on the text.
    if (release.isEmpty &&
        scenes.values.every((readers) => readers == SceneReaders.author)) {
      return _adopt(await _controller.changeShares(_id, scenes: scenes));
    }
    await _sendText();
    return _adopt(
      await editor.withSeq(
        (seq) => _controller.changeShares(
          _id,
          scenes: scenes,
          release: release,
          seq: seq,
        ),
      ),
    );
  }

  /// Makes people reviewers, or takes them off the list.
  Future<StoryShares> review(Map<int, bool> people) async =>
      _adopt(await _controller.changeShares(_id, reviewers: people));

  /// The server holds on to a scene as it has it: first everything that is
  /// written has to be there.
  Future<void> _sendText() async {
    await editor.flush();
    if (editor.saveState == SaveState.saved) return;
    throw const ApiException(
      'Deine letzten Änderungen am Text sind noch nicht gespeichert. Gib die '
      'Szenen frei, sobald du wieder Verbindung hast.',
      statusCode: 409,
      code: 'text_not_saved',
    );
  }

  StoryShares _adopt(StoryShares shares) {
    if (_disposed) return shares;
    _shares = shares;
    notifyListeners();
    return shares;
  }

  void _accessChanged() {
    if (isOwner) {
      if (_shares == null) unawaited(_refresh());
    } else if (_shares != null) {
      _shares = null;
      notifyListeners();
    }
  }

  void _saved() {
    final published =
        (_unpublished && !editor.hasUnpublished) ||
        editor.publishedEdition != _edition ||
        editor.isPartiallyPublished != _partial;
    _unpublished = editor.hasUnpublished;
    _edition = editor.publishedEdition;
    _partial = editor.isPartiallyPublished;
    // Then everybody reads the edition, and nothing is held on to.
    if (published && _shares != null) {
      _look ??= Timer(Duration.zero, _refresh);
      return;
    }
    if (editor.savedAt == _savedAt) return;
    _savedAt = editor.savedAt;
    if (_shares?.scenes.values.any((scene) => !scene.changed) ?? false) {
      _look ??= Timer(pause, _refresh);
    }
  }

  /// A failure shows nowhere: these are only marks beside the scenes, and the
  /// page to share them asks by itself.
  Future<void> _refresh() async {
    _look?.cancel();
    _look = null;
    if (_disposed || !isOwner) return;
    try {
      await _ask();
    } catch (_) {
      if (!_disposed && _shares == null) _look ??= Timer(pause, _refresh);
    }
  }

  // ------------------------------------------------------------- Remarks

  List<StoryRemark> _remarks = const [];
  Map<String, int> _open = const {};
  Timer? _again;
  bool _loading = false, _stale = false;

  /// Everything there is, done or not.
  List<StoryRemark> get remarks => _remarks;
  int get open => _remarks.where((remark) => !remark.done).length;

  /// The open ones on a line or on a scene itself. A remark on a line that is
  /// gone counts for its scene.
  int remarksOn(String id) => _open[id] ?? 0;

  Future<void> _loadRemarks() async {
    final version = editor.remarksVersion?.value;
    _again?.cancel();
    if (_disposed) return;
    // Nobody has remarked on anything so far.
    if (version == null || version == 0) return _show(const []);
    if (_loading) {
      _stale = true;
      return;
    }
    _loading = true;
    try {
      _show(await _controller.storyRemarks(_id));
    } catch (_) {
      if (!_disposed) _again = Timer(pause, _loadRemarks);
    } finally {
      _loading = false;
      if (_stale) {
        _stale = false;
        unawaited(_loadRemarks());
      }
    }
  }

  void _show(List<StoryRemark> remarks) {
    if (_disposed || remarks.isEmpty && _remarks.isEmpty) return;
    _remarks = List.unmodifiable(remarks);
    _open = _count();
    notifyListeners();
  }

  Map<String, int> _count() {
    final open = <String, int>{};
    for (final remark in _remarks) {
      if (remark.done) continue;
      final line = remark.blockId;
      final on = line != null && editor.block(line).value != null
          ? line
          : remark.sceneId;
      open[on] = (open[on] ?? 0) + 1;
    }
    return open;
  }

  /// A line with a remark may have gone, or come back.
  void _arranged() {
    if (_remarks.isEmpty) return;
    final open = _count();
    if (mapEquals(open, _open)) return;
    _open = open;
    notifyListeners();
  }

  /// Ticks a remark off, or opens it again. It shows at once, and goes back
  /// when the server does not take it.
  Future<void> settle(String id, {required bool done}) async {
    void mark(bool done) => _show([
      for (final remark in _remarks)
        remark.id == id ? remark.copyWith(done: done) : remark,
    ]);
    mark(done);
    try {
      await _controller.settleRemark(_id, id, done: done);
    } catch (_) {
      mark(!done);
      rethrow;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _look?.cancel();
    _again?.cancel();
    editor.access.removeListener(_accessChanged);
    editor.removeListener(_saved);
    editor.structure.removeListener(_arranged);
    editor.remarksVersion?.removeListener(_loadRemarks);
    super.dispose();
  }
}

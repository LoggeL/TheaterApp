import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/app_controller.dart';
import '../../../data/api_client.dart';
import '../../scripts/data/story_sharing.dart';
import '../domain/script_editor.dart';

export '../../scripts/data/story_sharing.dart';

/// What of the open script somebody else reads scene by scene, and what they
/// remarked on it. Kept beside the script: it does not belong to its text,
/// is never undone and goes to the server at once.
///
/// The owner sees the shares; the owner and co-authors see the remarks.
class SceneSharing extends ChangeNotifier {
  SceneSharing(
    this._controller,
    this.editor, {
    this.pause = const Duration(seconds: 12),
  }) {
    _savedAt = editor.savedAt;
    _unpublished = editor.hasUnpublished;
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
  Timer? _look;

  /// Whether the member decides who reads the scenes.
  bool get isOwner => editor.access.value.isOwner;

  /// Null until they are known.
  StoryShares? get shares => _shares;

  bool isShared(String sceneId) => _shares?.scenes.contains(sceneId) ?? false;

  /// Whether a shared scene reads differently than those see it who have it.
  bool isChanged(String sceneId) =>
      isShared(sceneId) && (_shares?.stands[sceneId]?.changed ?? false);

  /// The shares as they are now, for a page that shows them: what was written
  /// last counts as a change, too.
  Future<StoryShares> load() async {
    await editor.flush();
    return _ask();
  }

  Future<StoryShares> _ask() async =>
      _adopt(await _controller.storyShares(_id));

  /// Shares with several people at once. Everybody who has the scenes
  /// [release] reads them as they are now.
  Future<StoryShares> share(
    Map<int, StoryShare> people, {
    Set<String> release = const {},
  }) async {
    // Taking something back does not depend on the text.
    if (people.values.every((share) => share.fitting.scenes.isEmpty)) {
      return _adopt(await _controller.shareWith(_id, people));
    }
    await _sendText();
    return _adopt(
      await editor.withSeq(
        (seq) => _controller.shareWith(_id, people, release: release, seq: seq),
      ),
    );
  }

  /// Lets the readers of [scenes] see them as they are now.
  Future<StoryShares> release(Iterable<String> scenes) async {
    await _sendText();
    return _adopt(
      await editor.withSeq(
        (seq) => _controller.releaseScenes(_id, scenes, seq: seq),
      ),
    );
  }

  /// Lets all who edit scripts write along in the published play, or only
  /// those it is shared with.
  Future<StoryShares> openCopy(bool open) async {
    final shares = _adopt(await _controller.openWorkingCopy(_id, open: open));
    unawaited(_controller.refresh(silent: true));
    return shares;
  }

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
    final published = _unpublished && !editor.hasUnpublished;
    _unpublished = editor.hasUnpublished;
    // Then everybody reads the edition, and nothing is held on to.
    if (published && _shares != null) {
      _look ??= Timer(Duration.zero, _refresh);
      return;
    }
    if (editor.savedAt == _savedAt) return;
    _savedAt = editor.savedAt;
    if (_shares?.stands.values.any((stand) => !stand.changed) ?? false) {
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

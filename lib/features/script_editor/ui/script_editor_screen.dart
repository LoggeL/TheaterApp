import 'package:flutter/material.dart';

import '../../../core/account_permissions.dart';
import '../../../core/app_controller.dart';
import '../../../shared/feedback.dart';
import '../../../shared/widgets/load_state.dart';
import '../data/script_backend.dart';
import '../domain/last_place.dart';
import '../domain/script_editor.dart';
import '../domain/script_source.dart';
import '../state/script_editor_session.dart';
import 'story/story_desk.dart';
import 'workspace/editor_workspace.dart';

/// Where a play is written. Opens at [blockId], or else where the member
/// wrote on this device last. The page needs the whole window: open it with
/// `fullscreen`.
class ScriptEditorScreen extends StatefulWidget {
  const ScriptEditorScreen({
    super.key,
    required this.controller,
    required this.productionId,
    this.blockId,
    @visibleForTesting this.open,
  });
  final AppController controller;
  final String productionId;
  final String? blockId;

  /// In place of the script on the server.
  final Future<ScriptEditor> Function()? open;

  @override
  State<ScriptEditorScreen> createState() => _ScriptEditorScreenState();
}

class _ScriptEditorScreenState extends State<ScriptEditorScreen> {
  ScriptEditor? _editor;
  StoryArea? _area;

  /// The line to begin at, or the scene written freely with the place in it.
  String? _blockId;
  int _offset = 0;

  /// Which way to write was chosen last on this device.
  bool? _prefersFree;

  /// Where one is at work in a scene written freely.
  ({String sceneId, int offset})? _onSheet;

  /// The member's own play, with nothing in it but perhaps the empty line
  /// from last time: there is nothing to see but the place to write.
  bool _begins = false;
  Object? _error;

  /// The storage of the account that opened the page, also while it closes.
  late final ScriptBackend? _storage;

  bool get _allowed => widget.controller.user?.can(scriptPermission) ?? false;

  @override
  void initState() {
    super.initState();
    _storage = widget.controller.scriptBackend;
    if (_allowed) _open();
  }

  @override
  void dispose() {
    if (_editor case final ScriptEditorSession editor) {
      _keepPlace();
      // Another page may have the script open, too.
      editor.lastLine.removeListener(_lineWritten);
    }
    _editor?.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    if (_error != null) setState(() => _error = null);
    try {
      final editor =
          await (widget.open?.call() ??
              ScriptEditorSession.open(widget.controller, widget.productionId));
      final area = await _lastArea(), place = await _lastPlace();
      final prefersFree = await _lastWay();
      if (!mounted) return editor.dispose();
      final script = editor.source, blank = _isBlank(script);
      setState(() {
        _area = area;
        _blockId = widget.blockId ?? (blank ? null : place?.findIn(script));
        _offset = widget.blockId == null ? place?.offset ?? 0 : 0;
        _prefersFree = prefersFree;
        _begins = area == null && blank && _isOwn;
        _editor = editor;
      });
      if (editor is ScriptEditorSession) {
        editor.lastLine.addListener(_lineWritten);
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  bool get _isOwn =>
      widget.controller.productionById(widget.productionId)?.isOwnScript ??
      false;

  static bool _isBlank(ScriptSource script) =>
      script.cards.isEmpty &&
      script.blocks.every((b) => b.text.trim().isEmpty) &&
      !script.scenes.any((scene) => scene.isFree);

  /// Kept on the device, with the account: which page of the story was in
  /// front last.
  String get _areaKey => 'script_view:${widget.productionId}';

  Future<StoryArea?> _lastArea() async {
    try {
      final kept = await widget.controller.scriptBackend?.read(_areaKey);
      return StoryArea.values.asNameMap()[kept?['area']];
    } catch (_) {
      // Then it begins as it does the first time.
      return null;
    }
  }

  Future<void> _keepArea(StoryArea? area) async {
    try {
      final backend = widget.controller.scriptBackend;
      await (area == null
          ? backend?.remove(_areaKey)
          : backend?.write(_areaKey, {'area': area.name}));
    } catch (_) {
      // Nothing is lost with it.
    }
  }

  /// Kept in the same way: whether scenes are written freely.
  String get _wayKey => 'script_free:${widget.productionId}';

  Future<bool?> _lastWay() async {
    try {
      final kept = await _storage?.read(_wayKey);
      return kept?['free'] as bool?;
    } catch (_) {
      return null;
    }
  }

  Future<void> _keepWay(bool freely) async {
    try {
      await _storage?.write(_wayKey, {'free': freely});
    } catch (_) {
      // It is only what the next scene begins with.
    }
  }

  /// Kept in the same way: the line that was written in last.
  String get _placeKey => 'script_place:${widget.productionId}';

  Future<LastPlace?> _lastPlace() async {
    try {
      final kept = await _storage?.read(_placeKey);
      return kept == null ? null : LastPlace.fromJson(kept);
    } catch (_) {
      return null;
    }
  }

  void _lineWritten() {
    _onSheet = null;
    _keepPlace();
  }

  void _sheetWritten(({String sceneId, int offset})? at) {
    if (at == _onSheet) return;
    _onSheet = at;
    if (at != null) _keepPlace();
  }

  /// Whenever one changes over to another line, in the pauses of writing
  /// freely, and at the end.
  Future<void> _keepPlace() async {
    final editor = _editor;
    if (editor is! ScriptEditorSession) return;
    if (_isBlank(editor.source)) return;
    final place = switch ((_onSheet, editor.lastLine.value)) {
      ((:final sceneId, :final offset), _) => LastPlace.onSheet(
        sceneId,
        offset,
      ),
      (null, final line?) => LastPlace.of(editor.source, line),
      (null, null) => null,
    };
    if (place == null) return;
    try {
      await _storage?.write(_placeKey, place.toJson());
    } catch (_) {
      // Nothing is lost with it.
    }
  }

  @override
  Widget build(BuildContext context) {
    final title =
        widget.controller.productionById(widget.productionId)?.title ??
        'Drehbuch';
    if (_editor case final editor? when _allowed) {
      return EditorWorkspace(
        editor: editor,
        title: title,
        controller: widget.controller,
        blockId: _blockId,
        offset: _offset,
        begin: _begins,
        prefersFree: _prefersFree,
        onPrefersFree: _keepWay,
        onSheet: _sheetWritten,
        area: _area,
        onArea: _keepArea,
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: !_allowed
            ? Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  missingPermissionText(scriptPermission),
                  textAlign: TextAlign.center,
                ),
              )
            : _error != null
            ? LoadError(message: userMessage(_error!), onRetry: _open)
            : const CircularProgressIndicator(
                semanticsLabel: 'Drehbuch wird geladen',
              ),
      ),
    );
  }
}

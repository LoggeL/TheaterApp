import 'package:flutter/material.dart';

import '../../../core/account_permissions.dart';
import '../../../core/app_controller.dart';
import '../../../shared/feedback.dart';
import '../../../shared/widgets/load_state.dart';
import '../domain/script_editor.dart';
import '../domain/script_source.dart';
import '../state/script_editor_session.dart';
import 'story/story_desk.dart';
import 'workspace/editor_workspace.dart';

/// Where a play is written. Opens at [blockId] if given. The page needs the
/// whole window: open it with `fullscreen`.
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

  /// The member's own play, with nothing in it but perhaps the empty line
  /// from last time: there is nothing to see but the place to write.
  bool _begins = false;
  Object? _error;

  bool get _allowed => widget.controller.user?.can(scriptPermission) ?? false;

  @override
  void initState() {
    super.initState();
    if (_allowed) _open();
  }

  @override
  void dispose() {
    _editor?.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    if (_error != null) setState(() => _error = null);
    try {
      final editor =
          await (widget.open?.call() ??
              ScriptEditorSession.open(widget.controller, widget.productionId));
      final area = await _lastArea();
      if (!mounted) return editor.dispose();
      setState(() {
        _area = area;
        _begins = area == null && _isBlank(editor.source) && _isOwn;
        _editor = editor;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  bool get _isOwn =>
      widget.controller.productionById(widget.productionId)?.isOwnScript ??
      false;

  static bool _isBlank(ScriptSource script) =>
      script.cards.isEmpty && script.blocks.every((b) => b.text.trim().isEmpty);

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
        blockId: widget.blockId,
        begin: _begins,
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

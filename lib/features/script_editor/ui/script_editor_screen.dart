import 'package:flutter/material.dart';

import '../../../core/account_permissions.dart';
import '../../../core/app_controller.dart';
import '../../../shared/feedback.dart';
import '../../../shared/widgets/load_state.dart';
import '../domain/script_editor.dart';
import '../state/script_editor_session.dart';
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
      if (!mounted) return editor.dispose();
      setState(() => _editor = editor);
    } catch (error) {
      if (mounted) setState(() => _error = error);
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

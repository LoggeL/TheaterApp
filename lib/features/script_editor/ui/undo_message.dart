import 'package:flutter/material.dart';

import '../../../shared/feedback.dart';
import '../domain/script_editor.dart';

/// Confirms a change with a button that takes it back. It goes with the next
/// change, which the button would undo instead, and with the page.
void showUndo(
  ScaffoldMessengerState messenger,
  ScriptEditor editor,
  String message, {
  VoidCallback? undo,
}) {
  final after = editor.source;
  final shown = showActionMessage(
    messenger..removeCurrentSnackBar(),
    message,
    actionLabel: 'Rückgängig',
    onAction: undo ?? editor.undo,
    forPage: true,
  );
  void look() {
    if (identical(editor.source, after)) return;
    editor.removeListener(look);
    shown.close();
  }

  editor.addListener(look);
  shown.closed.whenComplete(() => editor.removeListener(look));
}

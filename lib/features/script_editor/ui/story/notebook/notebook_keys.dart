import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'notebook.dart';

/// The keys that work everywhere in the notebook, also on a page that lies
/// over it: Ctrl or Cmd+Enter begins a page, and undo is that of the script.
class NotebookKeys extends StatelessWidget {
  const NotebookKeys({super.key, required this.notebook, required this.child});
  final Notebook notebook;
  final Widget child;

  @override
  Widget build(BuildContext context) => Actions(
    actions: {
      UndoTextIntent: CallbackAction<UndoTextIntent>(
        onInvoke: (_) => notebook.editor.undo(),
      ),
      RedoTextIntent: CallbackAction<RedoTextIntent>(
        onInvoke: (_) => notebook.editor.redo(),
      ),
    },
    child: CallbackShortcuts(
      bindings: {
        for (final apple in [true, false])
          SingleActivator(
            LogicalKeyboardKey.enter,
            meta: apple,
            control: !apple,
            includeRepeats: false,
          ): notebook.begin,
      },
      child: child,
    ),
  );
}

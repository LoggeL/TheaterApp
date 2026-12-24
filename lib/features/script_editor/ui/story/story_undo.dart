import 'package:flutter/material.dart';

import '../planning/planning_parts.dart' show InlineField;
import 'story_desk.dart';

/// Undo and redo by key in the text fields below it are those of the script.
/// A view that sees to it by itself is asked first, and then alone.
class StoryUndo extends StatelessWidget {
  const StoryUndo({super.key, required this.story, required this.child});
  final StoryDesk story;
  final Widget child;

  @override
  Widget build(BuildContext context) => Actions(
    actions: {
      UndoTextIntent: _Step<UndoTextIntent>(story.undo),
      RedoTextIntent: _Step<RedoTextIntent>(story.redo),
    },
    child: child,
  );
}

class _Step<T extends Intent> extends Action<T> {
  _Step(this.step);
  final VoidCallback step;

  @override
  Object? invoke(T intent) {
    final field = focusedField;
    // A search, or a name that is still being typed.
    if (field != null &&
        !writesInScript(field) &&
        field.controller.text.isNotEmpty) {
      return callingAction?.invoke(intent);
    }
    step();
    return null;
  }
}

/// The text field with the focus.
EditableText? get focusedField => FocusManager.instance.primaryFocus?.context
    ?.findAncestorWidgetOfExactType<EditableText>();

/// Whether what is written in [field], which has the focus, is in the script
/// with every letter. Then only undoing the script takes it back.
bool writesInScript(EditableText field) =>
    field.focusNode.context?.findAncestorWidgetOfExactType<InlineField>() !=
    null;

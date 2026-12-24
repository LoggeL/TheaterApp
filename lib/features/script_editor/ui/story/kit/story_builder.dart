import 'package:flutter/material.dart';

import '../../../domain/script_editor.dart';
import '../../../domain/story/story_book.dart';
import '../../planning/planning_parts.dart';

export '../../../domain/story/story_book.dart';

/// Shows the story and keeps it up to date.
class StoryBuilder extends StatelessWidget {
  const StoryBuilder({super.key, required this.editor, required this.builder});
  final ScriptEditor editor;
  final Widget Function(BuildContext context, StoryBook book) builder;

  @override
  Widget build(BuildContext context) => SourceBuilder(
    editor: editor,
    make: StoryBook.of,
    cards: true,
    builder: builder,
  );
}

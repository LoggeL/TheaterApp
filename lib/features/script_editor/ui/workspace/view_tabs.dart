import 'package:flutter/material.dart';

import '../../domain/story/story_access.dart';
import '../planning/planning_parts.dart' show hasKeyboard;
import 'tab_line.dart';
import 'workbench.dart';

/// What is held with the number of a view to go there. Not the key of the
/// other shortcuts: with that one browsers change their tabs.
String get viewKey => appleKeys ? 'Ctrl' : 'Alt';

String? viewKeys(EditorView view) =>
    hasKeyboard ? '$viewKey+${view.index + 1}' : null;

/// The ways to look at the play, one beside the other.
class ViewTabs extends StatelessWidget {
  const ViewTabs({
    super.key,
    required this.view,
    required this.onView,
    this.access = StoryAccess.all,
  });
  final EditorView view;
  final StoryAccess access;
  final ValueChanged<EditorView> onView;

  static List<LineTab<EditorView>> tabsFor(StoryAccess access) => [
    for (final view in EditorView.openFor(access))
      LineTab(
        view,
        view.nameFor(access),
        icon: view.icon,
        keys: viewKeys(view),
      ),
  ];

  @override
  Widget build(BuildContext context) => TabLine(
    tabs: tabsFor(access),
    chosen: view,
    onChosen: onView,
    all: 'Alle Ansichten',
  );
}

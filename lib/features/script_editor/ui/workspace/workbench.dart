import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show IconData, Icons;

import '../../../../core/app_controller.dart';
import '../../domain/script_checks.dart';
import '../../domain/script_editor.dart';
import '../../domain/script_mentions.dart';
import '../../domain/script_source.dart';
import '../../domain/script_statistics.dart';
import '../desk/writing_desk.dart';
import '../manuscript/manuscript_list.dart';
import '../story/story_desk.dart';
import 'page_count.dart';

export '../desk/writing_desk.dart';

/// The ways to look at a script.
enum EditorView {
  write('Schreiben', Icons.edit_note_rounded),
  plan('Szenen', Icons.curtains_outlined),
  characters('Figuren', Icons.people_outline_rounded),
  strands('Stränge', Icons.timeline_rounded),
  notebook('Notizbuch', Icons.menu_book_rounded),
  concept('Stoff', Icons.auto_stories_outlined);

  const EditorView(this.label, this.icon);
  final String label;
  final IconData icon;

  /// The view that shows a page of the story.
  static EditorView of(StoryArea area) => switch (area) {
    StoryArea.scenes => plan,
    StoryArea.figures || StoryArea.relations || StoryArea.wishes => characters,
    StoryArea.strands || StoryArea.structure || StoryArea.timeline => strands,
    StoryArea.notebook => notebook,
    StoryArea.concept => concept,
  };

  /// The pages of the story that share it, the usual one first.
  List<StoryArea> get _areas => [
    for (final area in const [
      StoryArea.scenes,
      StoryArea.figures,
      StoryArea.relations,
      StoryArea.wishes,
      StoryArea.strands,
      StoryArea.structure,
      StoryArea.timeline,
      StoryArea.notebook,
      StoryArea.concept,
    ])
      if (of(area) == this) area,
  ];

  /// Those of them somebody with this [access] has.
  List<StoryArea> areasFor(StoryAccess access) => [
    for (final area in _areas)
      if (access.hasPage(area)) area,
  ];
  bool isOpen(StoryAccess access) =>
      this == write || areasFor(access).isNotEmpty;

  /// The views there are for somebody with this [access].
  static List<EditorView> openFor(StoryAccess access) => [
    for (final view in values)
      if (view.isOpen(access)) view,
  ];

  /// What it is called: by what is on it, should that be a single page.
  String nameFor(StoryAccess access) => switch (areasFor(access)) {
    [StoryArea.timeline] => StoryArea.timeline.label,
    _ => label,
  };
}

/// The tabs of the column on the right.
enum SideTab {
  story,
  roles,
  checks,
  notes,
  casting,
  history;

  /// Of the story only what belongs to a scene is there.
  bool isOpen(StoryAccess access) =>
      this != story || access.takesThoughts || access.opens(StoryArea.scenes);
}

/// What the parts around the manuscript share.
abstract interface class Workbench {
  ScriptEditor get editor;
  WritingDesk get desk;
  ManuscriptListController get list;
  ScriptInsight get insight;

  /// How long the script is on paper.
  PageCount get pages;

  /// The story behind the script and the ways to its pages.
  StoryDesk get story;

  /// The scene one is in on the page.
  ValueListenable<String?> get reading;

  /// The name of the play.
  String get title;

  /// Missing in tests of a single part.
  AppController? get controller;

  /// Shows the manuscript at a line or scene, with the caret in it where a
  /// keyboard is at hand.
  void openBlock(String id);
  void openScene(String id);

  /// The next line of a role from where one is.
  void openRole(String id);
}

/// Numbers and findings about the script. They follow in the pauses of
/// writing: with a long play counting takes a moment.
class ScriptInsight extends ChangeNotifier {
  ScriptInsight(this.editor) {
    editor.addListener(_later);
    editor.structure.addListener(_later);
    _count();
  }
  final ScriptEditor editor;
  static const pause = Duration(milliseconds: 900);

  late ScriptSource _source;
  late ScriptStatistics _statistics;
  List<ScriptIssue>? _issues;
  List<StaleMention>? _stale;
  Map<String, SceneStatistics> _scenes = const {};
  Map<String, RoleStatistics> _roles = const {};
  Timer? _timer;

  ScriptStatistics get statistics => _statistics;

  /// Before the first word there is nothing to find fault with.
  bool get begun => _source.blocks.any((b) => b.text.trim().isNotEmpty);

  /// Nothing is there yet, not even a plan: the editor shows less then. What
  /// has come with the first word stays, also when all is deleted again.
  bool get bare => _bare;
  bool _bare = true;
  List<ScriptIssue> get issues =>
      _issues ??= begun ? checkScript(_source) : const [];

  /// Names in directions and cues that find no role any more.
  List<StaleMention> get stale => _stale ??= editor.findStaleMentions();
  SceneStatistics? scene(String id) => _scenes[id];
  RoleStatistics? role(String id) => _roles[id];

  /// Of the role that says most.
  int get mostWords => _mostWords;
  int _mostWords = 0;

  /// Counts now if something changed since.
  void catchUp() {
    if (!(_timer?.isActive ?? false)) return;
    _timer!.cancel();
    _count();
    notifyListeners();
  }

  void _later() {
    _timer?.cancel();
    _timer = Timer(pause, () {
      _count();
      notifyListeners();
    });
  }

  void _count() {
    _source = editor.source;
    _bare = _bare && _source.cards.isEmpty && !begun;
    _statistics = ScriptStatistics.of(_source);
    _scenes = {for (final s in _statistics.scenes) s.sceneId: s};
    _roles = {for (final r in _statistics.roles) r.roleId: r};
    _mostWords = _roles.values.fold(0, (m, r) => r.words > m ? r.words : m);
    _issues = null;
    _stale = null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    editor.removeListener(_later);
    editor.structure.removeListener(_later);
    super.dispose();
  }
}

extension Publishable on ScriptEditor {
  /// There is something the ensemble does not read yet.
  bool get publishable =>
      (isDraft || hasUnpublished) && !(history?.isDeleted ?? false);
}

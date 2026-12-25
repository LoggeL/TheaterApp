import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../planning/planning.dart';
import '../story/panel/story_panel.dart';
import '../story/story_undo.dart';
import '../workspace/tab_line.dart';
import '../workspace/workbench.dart';
import 'checks_panel.dart';
import 'history_panel.dart';
import 'roles_panel.dart';

/// Everything about the script that is not its text, one tab at a time.
class SideColumn extends StatelessWidget {
  const SideColumn({
    super.key,
    required this.bench,
    required this.tab,
    required this.onTab,
    this.onOpened,
    this.onClose,
  });
  final Workbench bench;
  final SideTab tab;
  final ValueChanged<SideTab> onTab;

  /// After a place in the script was opened, for a sheet to close.
  final VoidCallback? onOpened, onClose;

  static String _label(SideTab tab) => switch (tab) {
    SideTab.story => 'Story',
    SideTab.roles => 'Rollen',
    SideTab.checks => 'Prüfung',
    SideTab.notes => 'Notizen',
    SideTab.casting => 'Besetzung',
    SideTab.history => 'Verlauf',
  };

  static IconData _icon(SideTab tab) => switch (tab) {
    SideTab.story => Icons.auto_stories_outlined,
    SideTab.roles => Icons.people_outline_rounded,
    SideTab.checks => Icons.fact_check_outlined,
    SideTab.notes => Icons.sticky_note_2_outlined,
    SideTab.casting => Icons.theater_comedy_outlined,
    SideTab.history => Icons.history_rounded,
  };

  /// How much was found, in red when it keeps the script from being
  /// published.
  (String, Color)? _findings(BuildContext context) {
    final theme = Theme.of(context), issues = bench.insight.issues;
    final count = issues.length + bench.insight.stale.length;
    if (count == 0) return null;
    return (
      '$count',
      issues.any((i) => i.blocksPublishing)
          ? theme.colorScheme.error
          : StageTheme.amberTone.of(theme.brightness),
    );
  }

  /// How many remarks of reviewers wait for an answer.
  (String, Color)? _waiting(BuildContext context) {
    final open = bench.desk.sharing?.open ?? 0;
    return open == 0
        ? null
        : ('$open', StageTheme.amberTone.of(Theme.of(context).brightness));
  }

  void _block(String id) {
    onOpened?.call();
    bench.openBlock(id);
  }

  void _scene(String id) {
    onOpened?.call();
    bench.openScene(id);
  }

  @override
  Widget build(BuildContext context) {
    final controller = bench.controller;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: StageSpace.xs),
                child: ListenableBuilder(
                  listenable: Listenable.merge([
                    bench.insight,
                    bench.desk.sharing,
                  ]),
                  builder: (context, _) => TabLine(
                    height: 48,
                    tabs: [
                      for (final other in SideTab.values)
                        if (other.isOpen(bench.editor.access.value) &&
                            (other != SideTab.casting || controller != null))
                          LineTab(
                            other,
                            _label(other),
                            icon: _icon(other),
                            badge: switch (other) {
                              SideTab.checks => _findings(context),
                              SideTab.notes => _waiting(context),
                              _ => null,
                            },
                          ),
                    ],
                    chosen: tab,
                    onChosen: onTab,
                    all: 'Alle Reiter',
                  ),
                ),
              ),
            ),
            if (onClose != null)
              IconButton(
                tooltip: 'Schließen',
                onPressed: onClose,
                icon: const Icon(Icons.close_rounded, size: 20),
              ),
          ],
        ),
        const Divider(height: 1),
        Expanded(
          child: StoryUndo(
            story: bench.story,
            child: switch (tab) {
              SideTab.story => StoryPanel(
                story: bench.story,
                scene: bench.reading,
                onOpened: onOpened,
              ),
              SideTab.roles => RolesPanel(bench: bench, onOpened: onOpened),
              SideTab.checks => ChecksPanel(bench: bench, onOpened: onOpened),
              SideTab.notes => ListenableBuilder(
                listenable: bench.desk,
                builder: (context, _) => NotesPanel(
                  editor: bench.editor,
                  sharing: bench.desk.sharing,
                  currentBlockId: bench.desk.subject.firstOrNull,
                  onOpenBlock: _block,
                  onOpenScene: _scene,
                ),
              ),
              SideTab.casting when controller != null => CastingPanel(
                editor: bench.editor,
                controller: controller,
                onOpenBlock: _block,
                onOpenScene: _scene,
              ),
              SideTab.casting => const SizedBox.shrink(),
              SideTab.history => HistoryPanel(bench: bench, onOpened: onOpened),
            },
          ),
        ),
      ],
    );
  }
}

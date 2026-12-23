import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../planning/planning.dart';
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
    SideTab.roles => 'Rollen',
    SideTab.checks => 'Prüfung',
    SideTab.notes => 'Notizen',
    SideTab.casting => 'Besetzung',
    SideTab.history => 'Verlauf',
  };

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
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: StageSpace.xs),
                child: Row(
                  children: [
                    for (final other in SideTab.values)
                      if (other != SideTab.casting || controller != null)
                        _Tab(
                          label: _label(other),
                          chosen: other == tab,
                          badge: other == SideTab.checks ? bench.insight : null,
                          onTap: () => onTab(other),
                        ),
                  ],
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
          child: switch (tab) {
            SideTab.roles => RolesPanel(bench: bench, onOpened: onOpened),
            SideTab.checks => ChecksPanel(bench: bench, onOpened: onOpened),
            SideTab.notes => ListenableBuilder(
              listenable: bench.desk,
              builder: (context, _) => NotesPanel(
                editor: bench.editor,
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
      ],
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.label,
    required this.chosen,
    required this.onTap,
    this.badge,
  });
  final String label;
  final bool chosen;
  final VoidCallback onTap;

  /// Counts what was found next to the label.
  final ScriptInsight? badge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final text = Text(
      label,
      style: StageText.chip.copyWith(
        color: chosen ? scheme.onSurface : scheme.onSurfaceVariant,
      ),
    );
    return Semantics(
      container: true,
      button: true,
      selected: chosen,
      child: InkWell(
        onTap: onTap,
        borderRadius: StageRadius.controlAll,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  width: 2,
                  color: chosen ? scheme.primary : Colors.transparent,
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Center(
                child: badge == null
                    ? text
                    : ListenableBuilder(
                        listenable: badge!,
                        builder: (context, _) {
                          final issues = badge!.issues;
                          final count = issues.length + badge!.stale.length;
                          if (count == 0) return text;
                          final urgent = issues.any((i) => i.blocksPublishing);
                          return Row(
                            children: [
                              text,
                              const SizedBox(width: 4),
                              Text(
                                '$count',
                                style: StageText.small.copyWith(
                                  color: urgent
                                      ? scheme.error
                                      : StageTheme.amberTone.of(
                                          theme.brightness,
                                        ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

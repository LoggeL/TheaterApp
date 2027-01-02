import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/format.dart';
import '../../../../shared/widgets/notice_bar.dart';
import '../../../../shared/widgets/whole_words.dart';
import '../../state/story_ai.dart';
import 'story_ai_parts.dart';

/// Displays continuity & forgotten-thread findings strictly as observations —
/// never offers auto-rewrites or creative solution proposals.
class StoryAiLogicView extends StatefulWidget {
  const StoryAiLogicView({
    super.key,
    required this.ai,
    required this.run,
    required this.actions,
  });

  final StoryAi ai;
  final StoryAiRun run;
  final StoryAiViewActions actions;

  @override
  State<StoryAiLogicView> createState() => _StoryAiLogicViewState();
}

class _StoryAiLogicViewState extends State<StoryAiLogicView> {
  bool _showDismissed = false;

  static (String label, Color Function(Brightness) color) _kindLook(
    LogicKind kind,
  ) => switch (kind) {
    LogicKind.stage => ('Auf- & Abgang', StageTheme.amberTone.of),
    LogicKind.prop => ('Requisite', StageTheme.neutralTone.of),
    LogicKind.thread => ('Offener Faden', StageTheme.amberTone.of),
    LogicKind.contradiction => ('Widerspruch', StageTheme.redTone.of),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final ai = widget.ai;
    final result = widget.run.result as LogicResult;
    final findings = result.findings;
    final dismissed = [
      for (final f in findings)
        if (ai.isDismissed(widget.run, f.id)) f,
    ];
    final visible = [
      for (final f in findings)
        if (_showDismissed || !ai.isDismissed(widget.run, f.id)) f,
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        StageSpace.l,
        StageSpace.m,
        StageSpace.l,
        StageSpace.xl,
      ),
      children: [
        if (widget.run.changed)
          const Padding(
            padding: EdgeInsets.only(bottom: StageSpace.m),
            child: NoticeBar(
              'Das Stück wurde seit diesem Lauf geändert.',
              key: ValueKey('ai-run-changed'),
              icon: Icons.history_edu_outlined,
              tone: NoticeTone.neutral,
            ),
          ),
        if (findings.isEmpty)
          const StoryAiEmptyState(
            icon: Icons.check_circle_outline_rounded,
            title: 'Keine Unstimmigkeiten gefunden',
            detail:
                'Auf- und Abgänge, Requisiten und Fäden wirken schlüssig.',
          )
        else if (visible.isEmpty)
          StoryAiEmptyState(
            icon: Icons.done_all_rounded,
            title: 'Alle Hinweise abgehakt',
            detail:
                '${Fmt.count(dismissed.length, 'Hinweis', 'Hinweise')} abgehakt.',
          )
        else
          for (final finding in visible)
            Padding(
              padding: const EdgeInsets.only(bottom: StageSpace.s),
              child: StoryAiCard(
                key: ValueKey('ai-logic-${finding.id}'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: StoryAiTag(
                            _kindLook(finding.kind).$1,
                            color: _kindLook(finding.kind).$2(theme.brightness),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: StageSpace.s),
                    WholeText(finding.title, style: StageText.rowStrong),
                    if (finding.detail.isNotEmpty) ...[
                      const SizedBox(height: StageSpace.xs),
                      WholeText(
                        finding.detail,
                        style: StageText.note.copyWith(color: scheme.onSurface),
                      ),
                    ],
                    if (finding.places.isNotEmpty) ...[
                      const SizedBox(height: StageSpace.s),
                      for (final place in finding.places)
                        StoryAiPlaceButton(
                          editor: ai.editor,
                          place: place,
                          actions: widget.actions,
                        ),
                    ],
                    const SizedBox(height: StageSpace.xs),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: ai.isDismissed(widget.run, finding.id)
                          ? TextButton(
                              onPressed: () =>
                                  ai.restoreItem(widget.run, finding.id),
                              child: const Text('Wieder öffnen'),
                            )
                          : TextButton(
                              key: ValueKey('ai-logic-dismiss-${finding.id}'),
                              style: TextButton.styleFrom(
                                minimumSize: const Size(0, 44),
                              ),
                              onPressed: () =>
                                  ai.dismissItem(widget.run, finding.id),
                              child: const Text('Abhaken'),
                            ),
                    ),
                  ],
                ),
              ),
            ),
        if (dismissed.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: StageSpace.s),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () =>
                    setState(() => _showDismissed = !_showDismissed),
                child: Text(
                  _showDismissed
                      ? 'Abgehakte ausblenden'
                      : '${Fmt.count(dismissed.length, 'Hinweis', 'Hinweise')} '
                            'abgehakt · anzeigen',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

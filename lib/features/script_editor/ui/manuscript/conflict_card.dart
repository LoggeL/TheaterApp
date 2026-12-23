import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/widgets/notice_bar.dart';
import '../../domain/script_editor.dart';
import '../../domain/script_source.dart';
import '../desk/writing_desk.dart';
import '../line_look.dart';

/// Below a line two people changed at the same time: both versions side by
/// side, one of which stays.
class ConflictCard extends StatelessWidget {
  const ConflictCard({super.key, required this.desk, required this.id});
  final WritingDesk desk;

  /// Of the line.
  final String id;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      desk.editor,
      desk.editor.block(id),
      desk.headings,
    ]),
    builder: (context, _) {
      final conflict = desk.editor.conflicts
          .where((c) => c.id == id)
          .firstOrNull;
      return conflict == null
          ? const SizedBox.shrink()
          : _card(context, conflict);
    },
  );

  static String _question(EditConflict conflict) {
    final EditConflict(:by, :byMe, :theirs) = conflict;
    if (byMe) {
      return theirs == null
          ? 'Du hast diese Zeile an anderer Stelle gelöscht und hier geändert.'
          : 'Du hast diese Zeile auch an anderer Stelle geändert. Welche '
                'Fassung bleibt?';
    }
    final who = by.isEmpty ? 'Jemand' : by;
    return theirs == null
        ? '$who hat diese Zeile gelöscht, während du sie geändert hast.'
        : '$who hat diese Zeile zur selben Zeit geändert. Welche Fassung '
              'bleibt?';
  }

  Widget _card(BuildContext context, EditConflict conflict) {
    final look = ManuscriptStyle.of(context), metrics = look.metrics;
    final theirs = conflict.theirs;
    final (:fill, :foreground) = NoticeBar.colors(
      NoticeTone.accent,
      look.brightness,
    );
    final mine = _version(
      context,
      'Deine Fassung',
      conflict.mine,
      FilledButton(
        onPressed: () =>
            desk.editor.resolveConflict(conflict.id, keepMine: true),
        child: const Text('Meine behalten'),
      ),
    );
    final other = _version(
      context,
      'Im Drehbuch',
      theirs,
      OutlinedButton(
        style: OutlinedButton.styleFrom(foregroundColor: foreground),
        onPressed: () =>
            desk.editor.resolveConflict(conflict.id, keepMine: false),
        child: Text(theirs == null ? 'Gelöscht lassen' : 'Andere übernehmen'),
      ),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        metrics.margin,
        StageSpace.s,
        metrics.margin,
        StageSpace.m,
      ),
      child: Semantics(
        container: true,
        liveRegion: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: fill,
            borderRadius: StageRadius.controlAll,
          ),
          child: Padding(
            padding: const EdgeInsets.all(StageSpace.l),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _question(conflict),
                  style: StageText.button.copyWith(color: foreground),
                ),
                const SizedBox(height: StageSpace.m),
                if (metrics.stacked) ...[
                  mine,
                  const SizedBox(height: StageSpace.l),
                  other,
                ] else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: mine),
                      const SizedBox(width: StageSpace.xl),
                      Expanded(child: other),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _version(
    BuildContext context,
    String title,
    SourceBlock? block,
    Widget button,
  ) {
    final look = ManuscriptStyle.of(context);
    final quiet = StageTheme.legible(
      look.scheme.onSurfaceVariant,
      StageTheme.selectedTint(look.brightness),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: StageText.small.copyWith(color: quiet)),
        const SizedBox(height: StageSpace.xs),
        if (block == null)
          Text('Zeile gelöscht', style: look.cue.copyWith(color: quiet))
        else ...[
          Text(
            block.kind == BlockKind.dialogue
                ? desk.speakers(block)
                : block.kind.label,
            style: look.name,
          ),
          Text(
            block.text.isEmpty ? 'Leere Zeile' : block.text,
            style: look.cue.copyWith(
              fontSize: 15,
              color: block.text.isEmpty ? quiet : null,
            ),
          ),
        ],
        const SizedBox(height: StageSpace.m),
        button,
      ],
    );
  }
}

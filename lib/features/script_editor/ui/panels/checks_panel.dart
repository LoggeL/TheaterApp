import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../../domain/script_checks.dart';
import '../../domain/script_mentions.dart';
import '../../domain/script_source.dart' show roleName;
import '../actions/edit_dialogs.dart';
import '../workspace/workbench.dart';
import 'panel_parts.dart';

/// What is worth a look before the script goes out, each with the way there.
class ChecksPanel extends StatelessWidget {
  const ChecksPanel({super.key, required this.bench, this.onOpened});
  final Workbench bench;
  final VoidCallback? onOpened;

  static ({String title, IconData icon}) _look(ScriptIssueKind kind) =>
      switch (kind) {
        ScriptIssueKind.lineWithoutRole => (
          title: 'Rolle fehlt',
          icon: Icons.person_off_outlined,
        ),
        ScriptIssueKind.emptyLine => (
          title: 'Leere Zeilen',
          icon: Icons.short_text_rounded,
        ),
        ScriptIssueKind.emptyScene => (
          title: 'Leere Szenen',
          icon: Icons.movie_creation_outlined,
        ),
        ScriptIssueKind.sameSceneNumber => (
          title: 'Doppelte Nummern',
          icon: Icons.tag_rounded,
        ),
        ScriptIssueKind.roleWithoutLines => (
          title: 'Rollen ohne Text',
          icon: Icons.person_outline_rounded,
        ),
        ScriptIssueKind.similarRoles => (
          title: 'Fast gleiche Namen',
          icon: Icons.people_outline_rounded,
        ),
        ScriptIssueKind.unusualMicrophone => (
          title: 'Ungewöhnliche Mikrofone',
          icon: Icons.mic_none_rounded,
        ),
        ScriptIssueKind.sharedMicrophone => (
          title: 'Dasselbe Mikrofon',
          icon: Icons.mic_external_on_outlined,
        ),
      };

  void _open(BuildContext context, ScriptIssue issue) {
    final desk = bench.desk;
    if (issue.blockId case final id?) {
      onOpened?.call();
      bench.openBlock(id);
      if (issue.kind == ScriptIssueKind.lineWithoutRole) desk.writeSpeaker(id);
    } else if (issue.sceneId case final id?) {
      onOpened?.call();
      bench.openScene(id);
    } else if (issue.roleIds.firstOrNull case final id?) {
      if (desk.role(id) case final role?) editRole(context, desk, role);
    }
  }

  /// Puts the name of the role in place of what stands there.
  void _fix(StaleMention mention, String name) {
    bench.insight.catchUp();
    // The text may have changed while the list stood there.
    final now = bench.insight.stale.where(
      (m) => m.hit.blockId == mention.hit.blockId && m.found == mention.found,
    );
    if (now.isEmpty) return;
    replaceMentions(bench.editor, [now.first.hit], name);
    bench.insight.catchUp();
    bench.desk.onNotice?.call(
      '${mention.found} durch ${roleName(name)} ersetzt',
      undoable: true,
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: bench.insight,
    builder: (context, _) {
      final theme = Theme.of(context), scheme = theme.colorScheme;
      final issues = bench.insight.issues, stale = bench.insight.stale;
      if (issues.isEmpty && stale.isEmpty) {
        return Padding(
          padding: const EdgeInsets.only(top: StageSpace.s),
          child: PanelNote(
            bench.insight.begun
                ? 'Nichts aufgefallen: Jede Sprechzeile hat eine Rolle, keine '
                      'Szene ist leer.'
                : 'Sobald etwas geschrieben ist, steht hier, was noch fehlt.',
          ),
        );
      }
      final byKind = <ScriptIssueKind, List<ScriptIssue>>{};
      for (final issue in issues) {
        (byKind[issue.kind] ??= []).add(issue);
      }
      final kinds = byKind.keys.toList()
        ..sort((a, b) {
          final first = byKind[a]!.first.blocksPublishing ? 0 : 1;
          final second = byKind[b]!.first.blocksPublishing ? 0 : 1;
          return first != second ? first - second : a.index - b.index;
        });
      final rows = <Widget>[
        for (final kind in kinds) ...[
          _Heading(
            icon: _look(kind).icon,
            text: '${_look(kind).title} (${byKind[kind]!.length})',
            color: byKind[kind]!.first.blocksPublishing
                ? scheme.error
                : StageTheme.amberTone.of(theme.brightness),
          ),
          if (byKind[kind]!.first.blocksPublishing)
            const PanelNote('Vor dem Veröffentlichen eine Rolle zuweisen.'),
          for (final issue in byKind[kind]!)
            _IssueRow(
              message: issue.message,
              quote: issue.blockId == null
                  ? null
                  : bench.desk.block(issue.blockId!)?.text,
              onTap: () => _open(context, issue),
            ),
        ],
        if (stale.isNotEmpty) ...[
          _Heading(
            icon: Icons.badge_outlined,
            text: 'Namen ohne Rolle (${stale.length})',
            color: StageTheme.amberTone.of(theme.brightness),
          ),
          for (final mention in stale)
            if (bench.desk.role(mention.roleId)?.name case final name?)
              _IssueRow(
                message: mention.former
                    ? '${mention.found} heißt jetzt $name.'
                    : '${mention.found}: Gemeint ist wohl $name.',
                quote: bench.desk.block(mention.hit.blockId)?.text,
                onTap: () {
                  onOpened?.call();
                  bench.openBlock(mention.hit.blockId);
                },
                fix: () => _fix(mention, name),
              ),
        ],
      ];
      return ListView(
        padding: const EdgeInsets.only(bottom: StageSpace.xl),
        children: rows,
      );
    },
  );
}

class _Heading extends StatelessWidget {
  const _Heading({required this.icon, required this.text, required this.color});
  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      StageSpace.l,
      StageSpace.m,
      StageSpace.l,
      StageSpace.xs,
    ),
    child: Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: StageSpace.s),
        Expanded(
          child: Semantics(
            header: true,
            child: Text(text, style: StageText.button),
          ),
        ),
      ],
    ),
  );
}

class _IssueRow extends StatelessWidget {
  const _IssueRow({
    required this.message,
    this.quote,
    required this.onTap,
    this.fix,
  });
  final String message;

  /// The line it is about.
  final String? quote;
  final VoidCallback onTap;

  /// Puts it right without going there.
  final VoidCallback? fix;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = quote?.trim() ?? '';
    final row = Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(42, 6, 12, 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message,
                  style: StageText.note.copyWith(color: scheme.onSurface),
                ),
                if (text.isNotEmpty)
                  Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: StageText.note.copyWith(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (fix == null) return row;
    return Row(
      children: [
        Expanded(child: row),
        TextButton(onPressed: fix, child: const Text('Ersetzen')),
        const SizedBox(width: StageSpace.xs),
      ],
    );
  }
}

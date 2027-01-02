import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/feedback.dart';
import '../../../../shared/format.dart';
import '../../../../shared/widgets/load_state.dart';
import '../../../../shared/widgets/one_line_segmented_button.dart';
import '../../domain/script_checks.dart' show sceneName;
import '../../domain/script_editor.dart';
import '../../domain/script_source.dart';
import 'diff_list.dart';
import 'plain_line.dart';

/// A state of the script from before: an edition, or a working copy that an
/// older one took the place of.
class PastScript {
  PastScript.edition(ScriptEditor editor, ScriptEdition edition)
    : title = 'Ausgabe ${edition.edition}',
      at = edition.at,
      by = edition.by,
      note = edition.note,
      partial = edition.partial,
      load = (() => editor.edition(edition.edition)),
      restore = (() => editor.restore(edition.edition));

  PastScript.backup(ScriptEditorHistory history, ScriptBackup backup)
    : title = 'Sicherung',
      at = backup.at,
      by = backup.by,
      note = '',
      partial = false,
      load = (() => history.backup(backup.backup)),
      restore = (() => history.restoreBackup(backup.backup));

  final String title, by, note;
  final DateTime at;
  final bool partial;
  final Future<ScriptSource> Function() load;
  final Future<void> Function() restore;
}

/// A state from before: to read, against the working copy or the edition
/// before, and to fetch back. Pops with true when it was fetched back.
class EditionScreen extends StatefulWidget {
  const EditionScreen({
    super.key,
    required this.editor,
    required this.past,
    this.previous,
    this.compare = false,
  });
  final ScriptEditor editor;
  final PastScript past;

  /// The edition before this one, if there is one.
  final PastScript? previous;

  /// Begins with the comparison instead of the text.
  final bool compare;

  @override
  State<EditionScreen> createState() => _EditionScreenState();
}

enum _Show { text, sinceThen, thisEdition }

class _EditionScreenState extends State<EditionScreen> {
  late _Show _show = widget.compare ? _Show.sinceThen : _Show.text;
  ScriptSource? _source, _previous;
  Object? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final source = await widget.past.load();
      if (mounted) setState(() => _source = source);
      if (widget.previous case final before?) {
        final previous = await before.load();
        if (mounted) setState(() => _previous = previous);
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _restore() async {
    final yes = await confirmAction(
      context,
      title: 'In die Arbeitsfassung holen?',
      message: widget.past.partial
          ? 'Die veröffentlichten Szenen werden auf diesen Stand '
                'zurückgesetzt. Unveröffentlichte Szenen, Ablage und Notizen '
                'bleiben erhalten, und die jetzige Arbeitsfassung bleibt als '
                'Sicherung im Verlauf. Das Ensemble merkt davon nichts, bis '
                'du veröffentlichst.'
          : 'Ihr schreibt dann an diesem Stand weiter. Die jetzige '
                'Arbeitsfassung bleibt als Sicherung im Verlauf. Das Ensemble '
                'merkt davon nichts, bis du veröffentlichst.',
      confirmLabel: 'Holen',
    );
    if (!yes || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.past.restore();
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      showProblem(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final past = widget.past, source = _source;
    final scheme = Theme.of(context).colorScheme;
    final about = [
      Fmt.dayMonthTime.format(past.at.toLocal()),
      if (past.by.isNotEmpty) past.by,
      if (past.partial) 'Teilausgabe',
    ].join(' · ');
    return Scaffold(
      appBar: AppBar(title: Text(past.title)),
      body: _error != null && source == null
          ? Center(
              child: LoadError(message: userMessage(_error!), onRetry: _load),
            )
          : source == null
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: CustomScrollView(
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.all(StageSpace.l),
                      sliver: SliverList.list(
                        children: [
                          Text(
                            about,
                            style: StageText.note.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          if (past.note.isNotEmpty) Text(past.note),
                          const SizedBox(height: StageSpace.m),
                          OneLineSegmentedButton<_Show>(
                            showSelectedIcon: false,
                            segments: [
                              const ButtonSegment(
                                value: _Show.text,
                                label: Text('Text'),
                              ),
                              const ButtonSegment(
                                value: _Show.sinceThen,
                                label: Text('Seitdem'),
                                tooltip: 'Was sich bis heute geändert hat',
                              ),
                              if (widget.previous != null)
                                ButtonSegment(
                                  value: _Show.thisEdition,
                                  label: const Text('Neu darin'),
                                  tooltip:
                                      'Verglichen mit '
                                      '${widget.previous!.title}',
                                ),
                            ],
                            selected: {_show},
                            onSelectionChanged: (s) =>
                                setState(() => _show = s.single),
                          ),
                          const SizedBox(height: StageSpace.m),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: OutlinedButton.icon(
                              onPressed: _busy ? null : _restore,
                              icon: const Icon(Icons.history_rounded, size: 18),
                              label: const Text('In die Arbeitsfassung holen'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(
                        StageSpace.l,
                        0,
                        StageSpace.l,
                        48,
                      ),
                      sliver: switch (_show) {
                        _Show.text => _Text(source: source.played),
                        _Show.sinceThen => _compare(
                          source,
                          widget.editor.source,
                        ),
                        _Show.thisEdition =>
                          _previous == null
                              ? const SliverToBoxAdapter(
                                  child: Center(
                                    child: CircularProgressIndicator(),
                                  ),
                                )
                              : _compare(_previous!, source),
                      },
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _compare(ScriptSource before, ScriptSource after) {
    final diff = widget.editor.compare(before, after);
    if (diff.isEmpty) {
      return const SliverToBoxAdapter(child: Text('Keine Unterschiede.'));
    }
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Text(diffSummary(diff).join(', '), style: StageText.button),
        ),
        DiffList(diff: diff, before: before.played, after: after.played),
      ],
    );
  }
}

/// The whole text of a source, only to read.
class _Text extends StatelessWidget {
  const _Text({required this.source});
  final ScriptSource source;

  @override
  Widget build(BuildContext context) {
    final names = {for (final role in source.roles) role.id: role.name};
    final lines = <String, List<SourceBlock>>{};
    for (final block in source.blocks) {
      (lines[block.sceneId] ??= []).add(block);
    }
    final rows = <Object>[
      for (final scene in source.scenes) ...[scene, ...?lines[scene.id]],
    ];
    return SliverList.builder(
      itemCount: rows.length,
      itemBuilder: (context, i) => switch (rows[i]) {
        final SourceScene scene => Padding(
          padding: const EdgeInsets.only(top: 28, bottom: StageSpace.s),
          child: Text(
            [
              sceneName(scene),
              if (scene.title.isNotEmpty && scene.number.isNotEmpty)
                scene.title,
            ].join(' · '),
            style: StageText.section,
          ),
        ),
        final SourceBlock block => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: PlainLine(
            kind: block.kind,
            speakers: block.roles.map((id) => names[id] ?? id).join(', '),
            text: block.text,
          ),
        ),
        _ => const SizedBox.shrink(),
      },
    );
  }
}

import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/feedback.dart';
import '../../../../shared/widgets/notice_bar.dart';
import '../../domain/script_editor.dart';
import '../../domain/script_source.dart';
import '../workspace/workbench.dart';
import '../actions/written_guard.dart';
import 'diff_list.dart';
import 'text_conflicts_dialog.dart';

/// Shows what the ensemble will find changed, and publishes it. Resolves to
/// the new edition.
Future<ScriptEdition?> showPublishDialog(
  BuildContext context,
  Workbench bench,
) {
  bench.insight.catchUp();
  return showDialog<ScriptEdition>(
    context: context,
    builder: (_) => _PublishDialog(bench: bench),
  );
}

class _PublishDialog extends StatefulWidget {
  const _PublishDialog({required this.bench});
  final Workbench bench;

  @override
  State<_PublishDialog> createState() => _PublishDialogState();
}

class _PublishDialogState extends State<_PublishDialog> {
  final _note = TextEditingController();
  ({ScriptDiff diff, ScriptSource before, ScriptSource after})? _changes;
  Object? _error;
  bool _all = false, _busy = false;

  ScriptEditor get _editor => widget.bench.editor;

  /// Nobody knows of the script but its owner, who is here, and whom they
  /// share something of it with.
  bool get _isOwnSecret {
    final play = widget.bench.controller?.productionById(_editor.productionId);
    return _editor.access.value.isOwner && (play?.scriptSecret ?? false);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  /// With [keep] the last error stays: what one sees was out of date.
  Future<void> _load({bool keep = false}) async {
    if (!keep) setState(() => _error = null);
    try {
      await _editor.flush();
      final diff = await _editor.unpublishedChanges();
      if (!mounted) return;
      final now = _editor.source;
      // Gone lines are only known to the diff; its own entries say enough.
      final gone = [
        for (final change in diff.scenes)
          if (change.after == null) change.before!,
      ];
      setState(
        () => _changes = (
          diff: diff,
          before: ScriptSource(
            productionId: now.productionId,
            roles: [
              for (final change in diff.roles)
                if (change.after == null) change.before!,
            ],
            scenes: gone,
            blocks: diff.removed,
          ),
          after: now.played,
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _publish() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final edition = await _editor.publish(note: _note.text.trim());
      if (mounted) Navigator.pop(context, edition);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error;
        });
        await _load(keep: true);
      }
    }
  }

  void _goTo(String blockId, {bool speaker = false}) {
    Navigator.pop(context);
    widget.bench.openBlock(blockId);
    if (speaker) widget.bench.desk.writeSpeaker(blockId);
  }

  Future<void> _decide() async {
    await showTextConflicts(context, _editor);
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final silent = [
      for (final issue in widget.bench.insight.issues)
        if (issue.blocksPublishing) issue,
    ];
    final conflicts = _editor.conflicts;
    final texts = [
      for (final text in _editor.textConflicts)
        // The story is never published, so its open choices can wait.
        if (text.theirs != null && text.type != EntryType.card) text,
    ];
    final changes = _changes;
    final offline = switch (_editor.saveState) {
      SaveState.offline || SaveState.failed => true,
      _ => false,
    };
    final diff = changes?.diff;
    final first = _editor.isDraft;
    final names = {
      for (final role in widget.bench.desk.roles) role.id: role.name,
    };
    final summary = diff == null ? const <String>[] : diffSummary(diff);
    final ready =
        diff != null &&
        !_busy &&
        silent.isEmpty &&
        conflicts.isEmpty &&
        texts.isEmpty &&
        !offline &&
        (first || !diff.isEmpty);
    return WrittenGuard(
      fields: [_note],
      child: AlertDialog(
        title: Text(
          first ? 'Zum ersten Mal veröffentlichen?' : 'Veröffentlichen',
        ),
        contentPadding: const EdgeInsets.fromLTRB(
          StageSpace.xl,
          StageSpace.m,
          StageSpace.xl,
          0,
        ),
        content: SizedBox(
          width: 560,
          child: CustomScrollView(
            shrinkWrap: true,
            slivers: [
              SliverList.list(
                children: [
                  if (offline)
                    const NoticeBar(
                      'Gerade fehlt die Verbindung. Dein Text ist auf diesem '
                      'Gerät sicher; veröffentlichen geht, sobald alles '
                      'gespeichert ist.',
                      icon: Icons.cloud_off_outlined,
                      tone: NoticeTone.neutral,
                    ),
                  if (silent.isNotEmpty)
                    NoticeBar(
                      silent.length == 1
                          ? 'Bei einer Zeile fehlt die Rolle.'
                          : 'Bei ${silent.length} Zeilen fehlt die Rolle.',
                      detail: 'Erst dann weiß das Ensemble, wer spricht.',
                      icon: Icons.person_off_outlined,
                      actionLabel: 'Zeigen',
                      onAction: () =>
                          _goTo(silent.first.blockId!, speaker: true),
                    ),
                  if (conflicts.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: StageSpace.s),
                      child: NoticeBar(
                        conflicts.length == 1
                            ? 'Eine Zeile wurde gleichzeitig geändert.'
                            : '${conflicts.length} Zeilen wurden gleichzeitig '
                                  'geändert.',
                        detail: 'Wähle zuerst, welche Fassung bleibt.',
                        icon: Icons.call_split_rounded,
                        actionLabel: 'Zeigen',
                        onAction: () => _goTo(conflicts.first.id),
                      ),
                    ),
                  if (texts.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: StageSpace.s),
                      child: TextConflictsBar(
                        texts: texts,
                        detail: 'Wähle zuerst, welche Fassung bleibt.',
                        onOpen: _decide,
                      ),
                    ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: StageSpace.s),
                      child: NoticeBar(
                        userMessage(_error!),
                        icon: Icons.error_outline_rounded,
                        tone: NoticeTone.error,
                        actionLabel: diff == null ? 'Erneut laden' : null,
                        onAction: diff == null ? _load : null,
                      ),
                    ),
                  if (diff == null && _error == null)
                    const Padding(
                      padding: EdgeInsets.all(StageSpace.xl),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (diff != null) ...[
                    const SizedBox(height: StageSpace.m),
                    Text(
                      first
                          ? 'Danach liest das ganze Ensemble das Stück in der '
                                'App. Bis dahin sehen es '
                                '${_isOwnSecret ? 'nur du und alle, für die du etwas freigegeben hast' : 'nur alle, die mitschreiben'}.'
                          : diff.isEmpty
                          ? 'Das Ensemble liest schon diese Fassung.'
                          : summary.join(', '),
                      style: first
                          ? null
                          : StageText.button.copyWith(color: scheme.onSurface),
                    ),
                    if (!first && diff.roleIds.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: StageSpace.xs),
                        child: Text(
                          'Neuer Text für: '
                          '${diff.roleIds.map((id) => names[id] ?? id).join(', ')}',
                          style: StageText.note.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    if (first || !diff.isEmpty) ...[
                      const SizedBox(height: StageSpace.l),
                      TextField(
                        controller: _note,
                        maxLength: 200,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          labelText: 'Notiz zu dieser Ausgabe',
                          hintText: 'z. B. Szene 3 gekürzt',
                          helperText: 'Freiwillig, steht im Verlauf',
                        ),
                      ),
                      const SizedBox(height: StageSpace.m),
                      Text(
                        'Das Ensemble bekommt keine Benachrichtigung.',
                        style: StageText.note.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (!first && !diff.isEmpty && !_all)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton.icon(
                          onPressed: () => setState(() => _all = true),
                          icon: const Icon(Icons.expand_more_rounded, size: 18),
                          label: const Text('Änderungen ansehen'),
                        ),
                      ),
                  ],
                ],
              ),
              if (!first && _all && changes != null)
                DiffList(
                  diff: changes.diff,
                  before: changes.before,
                  after: changes.after,
                  onOpenBlock: _goTo,
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: Text(
              diff != null && diff.isEmpty && !first
                  ? 'Schließen'
                  : 'Abbrechen',
            ),
          ),
          FilledButton(
            onPressed: ready ? _publish : null,
            child: Text(_busy ? 'Wird veröffentlicht' : 'Veröffentlichen'),
          ),
        ],
      ),
    );
  }
}

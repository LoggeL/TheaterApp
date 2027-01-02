import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/feedback.dart';
import '../../../../shared/format.dart';
import '../../../../shared/navigation.dart';
import '../../domain/script_editor.dart';
import '../dialogs/edition_screen.dart';
import '../workspace/workbench.dart';
import 'panel_parts.dart';

/// What the ensemble read and when: every edition, to look at, compare and
/// fetch back. Apart from them the working copies that were replaced that
/// way.
class HistoryPanel extends StatefulWidget {
  const HistoryPanel({super.key, required this.bench, this.onOpened});
  final Workbench bench;
  final VoidCallback? onOpened;

  @override
  State<HistoryPanel> createState() => _HistoryPanelState();
}

class _HistoryPanelState extends State<HistoryPanel> {
  List<ScriptEdition>? _editions;
  List<ScriptBackup> _backups = const [];
  Object? _error;
  late bool _unpublished = _editor.hasUnpublished;
  late int? _edition = _editor.publishedEdition;
  late bool _partial = _editor.isPartiallyPublished;

  ScriptEditor get _editor => widget.bench.editor;

  @override
  void initState() {
    super.initState();
    _editor.addListener(_changed);
    _load();
  }

  @override
  void dispose() {
    _editor.removeListener(_changed);
    super.dispose();
  }

  /// Published meanwhile: there is one more.
  void _changed() {
    final now = _editor.hasUnpublished;
    final edition = _editor.publishedEdition;
    final partial = _editor.isPartiallyPublished;
    final published =
        (_unpublished && !now) || edition != _edition || partial != _partial;
    if (now == _unpublished && edition == _edition && partial == _partial) {
      return;
    }
    setState(() {
      _unpublished = now;
      _edition = edition;
      _partial = partial;
    });
    if (published) _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final editions = await _editor.editions();
      final backups = await _editor.history?.backups() ?? const [];
      if (!mounted) return;
      setState(() {
        _editions = [...editions]
          ..sort((a, b) => b.edition.compareTo(a.edition));
        _backups = [...backups]..sort((a, b) => b.backup.compareTo(a.backup));
      });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _open(
    PastScript past, {
    PastScript? previous,
    bool compare = false,
  }) async {
    // What it offers to undo is not on that page.
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    final restored = await openPage<bool>(
      context,
      EditionScreen(
        editor: _editor,
        past: past,
        previous: previous,
        compare: compare,
      ),
    );
    if (restored != true || !mounted) return;
    showDone(context, '${past.title} ist zurück');
    unawaited(_load());
    widget.onOpened?.call();
  }

  @override
  Widget build(BuildContext context) {
    final editions = _editions;
    return ListView(
      padding: const EdgeInsets.fromLTRB(0, StageSpace.s, 0, StageSpace.xl),
      children: [
        PanelNote(
          _editor.isDraft
              ? _editor.access.value.isOwner
                    ? 'Noch nicht veröffentlicht: Andere sehen nur Szenen, die '
                          'du freigibst.'
                    : 'Noch nicht veröffentlicht: Nur wer Drehbücher '
                          'bearbeitet, sieht das Stück.'
              : _editor.isPartiallyPublished &&
                    _editor.publishedSceneCount > 0 &&
                    _editor.publishedSceneCount < _editor.playableSceneCount
              ? 'Veröffentlicht sind ${_editor.publishedSceneCount} von '
                    '${_editor.playableSceneCount} Szenen. Die übrigen Szenen '
                    'siehst nur du.'
              : _unpublished
              ? 'Die Arbeitsfassung ist neuer als das, was das Ensemble liest.'
              : 'Das Ensemble liest genau diese Fassung.',
        ),
        if (_error != null) ...[
          PanelNote(userMessage(_error!)),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: StageSpace.s),
              child: TextButton(
                onPressed: _load,
                child: const Text('Erneut laden'),
              ),
            ),
          ),
        ] else if (editions == null)
          const Padding(
            padding: EdgeInsets.all(StageSpace.xl),
            child: Center(child: CircularProgressIndicator()),
          )
        else
          for (final (i, edition) in editions.indexed)
            _Row(
              past: PastScript.edition(_editor, edition),
              about: edition.partial
                  ? '${Fmt.count(edition.scenes, 'Szene', 'Szenen')} · '
                        'Teilausgabe'
                  : null,
              onOpen: ({bool compare = false}) => _open(
                PastScript.edition(_editor, edition),
                previous: i + 1 < editions.length
                    ? PastScript.edition(_editor, editions[i + 1])
                    : null,
                compare: compare,
              ),
            ),
        if (_editor.history case final history? when _backups.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.fromLTRB(
              StageSpace.l,
              StageSpace.l,
              StageSpace.l,
              0,
            ),
            child: Text('Sicherungen', style: StageText.section),
          ),
          const PanelNote(
            'So sah die Arbeitsfassung aus, bevor ein älterer Stand '
            'zurückgeholt wurde.',
          ),
          for (final backup in _backups)
            _Row(
              past: PastScript.backup(history, backup),
              about: Fmt.count(backup.blocks, 'Zeile', 'Zeilen'),
              onOpen: ({bool compare = false}) =>
                  _open(PastScript.backup(history, backup), compare: compare),
            ),
        ],
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.past, required this.onOpen, this.about});
  final PastScript past;
  final void Function({bool compare}) onOpen;

  /// Where there is no note that tells it from others.
  final String? about;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final note = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    return MergeSemantics(
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            StageSpace.l,
            StageSpace.s,
            StageSpace.xs,
            StageSpace.s,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(past.title, style: StageText.button),
                    Text(
                      [
                        Fmt.dayMonthTime.format(past.at.toLocal()),
                        if (past.by.isNotEmpty) past.by,
                        ?about,
                      ].join(' · '),
                      style: note,
                    ),
                    if (past.note.isNotEmpty)
                      Text(
                        past.note,
                        style: note.copyWith(color: scheme.onSurface),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Mit heute vergleichen',
                onPressed: () => onOpen(compare: true),
                icon: const Icon(Icons.difference_outlined, size: 20),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

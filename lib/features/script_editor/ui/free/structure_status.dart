import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../../state/scene_structure.dart';

/// How far a free scene is on its way to being put in order, for its head:
/// nothing at all unless something is going on.
class StructureStatus extends StatefulWidget {
  const StructureStatus({
    super.key,
    required this.structure,
    required this.sceneId,
    required this.onStructure,
  });

  /// Null where nobody can be asked.
  final SceneStructure? structure;
  final String sceneId;

  /// As `structureScene`: shows what was found, or tries once more; by hand
  /// without asking anybody.
  final void Function({bool byHand}) onStructure;

  /// After this one says that it may take a while.
  static const patience = Duration(seconds: 30);

  @override
  State<StructureStatus> createState() => _StructureStatusState();
}

class _StructureStatusState extends State<StructureStatus> {
  /// The runs that take long. The head of a scene comes and goes while one
  /// scrolls, they do not.
  static final _long = Expando<bool>();
  Timer? _timer;
  StructureRun? _timed;

  String get sceneId => widget.sceneId;

  void _time(StructureRun? run) {
    final next = run?.state == StructureState.running ? run : null;
    if (identical(next, _timed)) return;
    _timer?.cancel();
    _timed = next;
    if (next == null || _long[next] == true) return;
    _timer = Timer(StructureStatus.patience, () {
      _long[next] = true;
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final structure = widget.structure;
    if (structure == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([
        structure,
        structure.editor.draft(sceneId),
      ]),
      builder: (context, _) {
        final run = structure.run(sceneId);
        _time(run);
        if (run == null) return const SizedBox.shrink();
        return _build(context, structure, run);
      },
    );
  }

  Widget _build(
    BuildContext context,
    SceneStructure structure,
    StructureRun run,
  ) {
    final scheme = Theme.of(context).colorScheme;
    Widget button(String label, VoidCallback onPressed) => TextButton(
      style: TextButton.styleFrom(
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: StageSpace.s),
      ),
      onPressed: onPressed,
      child: Text(label),
    );
    final onStructure = widget.onStructure;
    final again = button('Noch einmal gliedern', onStructure);
    final byHand = button('Selbst zuordnen', () => onStructure(byHand: true));
    final running = run.state == StructureState.running;
    final (text, buttons) = switch (run) {
      _ when running => (
        _long[run] == true
            ? 'Wird noch gegliedert. Lange Szenen dauern ein paar Minuten, '
                  'schreib solange in einer anderen weiter.'
            : 'Wird gegliedert',
        [button('Abbrechen', () => structure.cancel(sceneId))],
      ),
      StructureRun(state: StructureState.done)
          when structure.isOutdated(sceneId) =>
        ('Der Text hat sich seitdem geändert.', [again]),
      StructureRun(state: StructureState.done) => (
        'Fertig gegliedert',
        [button('Ansehen', onStructure)],
      ),
      StructureRun(:final reason) => switch (reason) {
        StructureFailure.words => (
          'Nicht gegliedert, denn ein Wort wäre anders geworden. Dein Text '
              'ist unverändert.',
          [again, byHand],
        ),
        StructureFailure.timeout => (
          'Das Gliedern hat zu lange gedauert. Teile die Szene in zwei, dann '
              'geht es eher.',
          [again, byHand],
        ),
        StructureFailure.offline => (
          'Zum Gliedern fehlt gerade die Verbindung.',
          [again, byHand],
        ),
        StructureFailure.tooLong => (
          'Die Szene ist zu lang, um sie in einem Zug zu gliedern. Teile sie '
              'in zwei, dann geht es.',
          [byHand],
        ),
        StructureFailure.busy => (
          'Gerade wird noch eine andere Szene gegliedert. Danach geht es '
              'hier.',
          [again],
        ),
        StructureFailure.limit => (
          'Für heute ist das Gliedern aufgebraucht. Morgen geht es wieder.',
          [byHand],
        ),
        StructureFailure.unavailable => (
          'Codex hilft gerade nicht.',
          [again, byHand],
        ),
        StructureFailure.failed || null => (
          'Das Gliedern hat nicht geklappt. Dein Text ist unverändert.',
          [again, byHand],
        ),
      },
    };
    return Row(
      children: [
        if (running)
          const Padding(
            padding: EdgeInsetsDirectional.only(start: StageSpace.s),
            child: SizedBox.square(
              dimension: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        Expanded(
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(
                container: true,
                liveRegion: true,
                child: Padding(
                  // In line with the buttons below it.
                  padding: const EdgeInsets.symmetric(horizontal: StageSpace.s),
                  child: Text(
                    text,
                    style: StageText.note.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
              ...buttons,
            ],
          ),
        ),
        if (!running)
          IconButton(
            tooltip: 'Ausblenden',
            // As high as the buttons, or the text below would move.
            style: IconButton.styleFrom(minimumSize: const Size.square(36)),
            onPressed: () => structure.cancel(sceneId),
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
      ],
    );
  }
}

import 'package:flutter/material.dart';

import '../../../domain/script_editor.dart';
import '../kit/kit.dart';
import 'panel_steps.dart' show panelSide;
import 'scene_story.dart';

/// One character of the scene: how they speak and what they want, in short,
/// and opened to write on.
class PersonRow extends StatelessWidget {
  const PersonRow({
    super.key,
    required this.editor,
    required this.person,
    required this.open,
    required this.onToggle,
    required this.onOpen,
  });
  final ScriptEditor editor;
  final PersonHere person;
  final bool open;
  final VoidCallback onToggle;

  /// Gets the link of the character.
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final figure = person.figure;
    final name = figure.name.trim().isEmpty
        ? 'Figur ohne Namen'
        : figure.name.trim();
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final voice = figure['voice'].trim(), want = figure['want'].trim();
    final short = voice.isNotEmpty
        ? voice
        : want.isNotEmpty
        ? 'Will: $want'
        : '';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          button: true,
          expanded: open,
          child: InkWell(
            onTap: onToggle,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: panelSide,
                  vertical: StageSpace.s,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text.rich(
                            TextSpan(
                              text: name,
                              children: [
                                if (person.planned)
                                  TextSpan(
                                    text: '  geplant',
                                    style: quiet.copyWith(
                                      fontStyle: FontStyle.italic,
                                    ),
                                  ),
                              ],
                            ),
                            style: StageText.button.copyWith(
                              color: scheme.onSurface,
                            ),
                          ),
                          if (!open && short.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                short,
                                maxLines: StageText.isLarge(context) ? 4 : 2,
                                overflow: TextOverflow.ellipsis,
                                style: quiet,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: StageSpace.s),
                    Icon(
                      open
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 20,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              panelSide,
              0,
              panelSide,
              StageSpace.s,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                QuietFields(
                  key: ValueKey(figure.ref),
                  kind: CardKind.figure,
                  about: name,
                  hints: const {
                    'want': 'Was will die Figur unbedingt?',
                    'voice': 'Kurz oder umständlich? Was sagt sie ständig?',
                  },
                  valueOf: (field) => figure[field],
                  onChanged: (field, text) =>
                      editor.writeFigure(figure.ref, {field: text}),
                ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(44, 44),
                      padding: const EdgeInsetsDirectional.only(end: 8),
                    ),
                    onPressed: () => onOpen(figure.ref),
                    child: Text(
                      'Zum Bogen',
                      semanticsLabel: 'Zum Bogen von $name',
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

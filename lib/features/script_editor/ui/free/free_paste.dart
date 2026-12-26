import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../../domain/free/free_text.dart';

/// Asks whether text with several [scenes], pasted into one that is written
/// freely, is to be spread over as many. Null leaves it out.
Future<bool?> showPasteScenes(
  BuildContext context,
  List<({String title, String text})> scenes,
) => showDialog<bool>(
  context: context,
  builder: (context) {
    final scheme = Theme.of(context).colorScheme;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    return AlertDialog(
      title: Text('${scenes.length} Szenen im Text'),
      scrollable: true,
      content: SizedBox(
        width: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Soll jede ihr eigenes Blatt bekommen?'),
            const SizedBox(height: StageSpace.m),
            for (final (i, (:title, :text)) in scenes.indexed) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  color: scheme.outlineVariant.withValues(alpha: .6),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: StageSpace.s),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (title.isNotEmpty) Text(title, style: StageText.row),
                    if (firstWords(text, most: 60) case final begins
                        when begins.isNotEmpty)
                      Text(begins, style: quiet),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      actionsOverflowButtonSpacing: StageSpace.xs,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Alles auf dieses Blatt'),
        ),
        FilledButton(
          autofocus: true,
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Auf Szenen verteilen'),
        ),
      ],
    );
  },
);

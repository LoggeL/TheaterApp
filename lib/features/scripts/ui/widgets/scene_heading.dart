import 'package:flutter/material.dart';

import '../../domain/script_document.dart';
import 'cue_card.dart';
import 'reader_style.dart';

/// The heading that opens a scene in the reader list.
class SceneHeading extends StatelessWidget {
  const SceneHeading({super.key, required this.scene, this.silent = false});
  final ScriptScene scene;
  final bool silent;
  static const silentLabel = 'Einsatz ohne Text';

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Semantics(
      header: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: silent
            ? CueMark(
                bar: readerAccent,
                fill: readerAccent.withValues(alpha: 0.1),
              )
            : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Without a title of its own a scene is called by its number.
            if (scene.title != 'Szene ${scene.shownNumber}') ...[
              Text(
                'SZENE ${scene.shownNumber}',
                style: TextStyle(
                  fontSize: 11,
                  letterSpacing: 1.5,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
            ],
            Text(
              scene.title,
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
            if (silent) ...[
              const SizedBox(height: 6),
              Text(
                silentLabel,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: readerAccentText(context),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

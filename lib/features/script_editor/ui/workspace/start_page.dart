import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../line_look.dart';
import '../../domain/script_source.dart';

/// A play without a scene: how it begins.
class StartPage extends StatelessWidget {
  const StartPage({
    super.key,
    required this.title,
    required this.first,
    required this.onStart,
    required this.onPaste,
    this.autofocus = true,
  });
  final String title;

  /// The title of the first scene, or the first line right away.
  final TextEditingController first;

  /// Begins with what [first] says, which may be nothing.
  final VoidCallback onStart;
  final VoidCallback onPaste;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    Widget tip(IconData icon, String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: StageSpace.m),
          Expanded(child: Text(text, style: quiet)),
        ],
      ),
    );
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(StageSpace.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: StageText.page),
              const SizedBox(height: StageSpace.s),
              Text(
                'Die erste Seite ist noch leer. Womit geht es los?',
                style: StageText.row.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w400,
                ),
              ),
              const SizedBox(height: StageSpace.xl),
              TextField(
                controller: first,
                autofocus: autofocus,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Titel der ersten Szene',
                  hintText: 'Darf auch leer bleiben',
                ),
                // The field keeps the keyboard until the page takes it over.
                onEditingComplete: onStart,
              ),
              const SizedBox(height: StageSpace.m),
              Wrap(
                spacing: StageSpace.s,
                runSpacing: StageSpace.s,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton(
                    onPressed: onStart,
                    child: const Text('Losschreiben'),
                  ),
                  TextButton.icon(
                    onPressed: onPaste,
                    icon: const Icon(Icons.content_paste_rounded, size: 18),
                    label: const Text('Vorhandenen Text einfügen'),
                  ),
                ],
              ),
              const SizedBox(height: StageSpace.xl),
              tip(
                Icons.keyboard_return_rounded,
                'Titel und Enter: Die Szene beginnt. Danach bringt jedes '
                'Enter die nächste Zeile, mit der Rolle, die dran ist.',
              ),
              tip(
                BlockKind.dialogue.icon,
                'Lieber gleich der erste Satz? „ANNA: Ist da jemand?“ geht '
                'auch hier oben. Der Doppelpunkt sagt, wer spricht.',
              ),
              tip(
                BlockKind.lighting.icon,
                'In der Szene öffnet ein Schrägstrich am Zeilenanfang Regie, '
                'Licht, Ton und neue Szenen.',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

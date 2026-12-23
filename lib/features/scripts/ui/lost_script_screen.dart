import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../script_editor/data/script_backend.dart' show LostScript;
import 'open_editor.dart';

/// Text that never got to the server because its draft was deleted before.
class LostScriptRow extends StatelessWidget {
  const LostScriptRow({
    super.key,
    required this.script,
    required this.controller,
  });
  final LostScript script;
  final AppController controller;

  @override
  Widget build(BuildContext context) => SheetRow(
    icon: Icons.edit_off_outlined,
    title: 'Ungesendeter Text aus einem gelöschten Entwurf',
    titleMaxLines: null,
    subtitle: script.title.isEmpty ? null : script.title,
    onTap: () => openPage<void>(
      context,
      LostScriptScreen(controller: controller, script: script),
    ),
  );
}

/// Text that got to the server too late: somebody else had changed the same
/// place, or deleted it. The editor of [production] asks what is to stay.
class UndecidedTextRow extends StatelessWidget {
  const UndecidedTextRow({
    super.key,
    required this.production,
    required this.controller,
  });
  final Production production;
  final AppController controller;

  @override
  Widget build(BuildContext context) => SheetRow(
    icon: Icons.call_split_rounded,
    title: 'Dein Text wurde nicht übernommen',
    titleMaxLines: null,
    subtitle: production.title,
    onTap: () => openScriptEditor(context, controller, production.id),
  );
}

/// The text to read, to copy and to delete.
class LostScriptScreen extends StatelessWidget {
  const LostScriptScreen({
    super.key,
    required this.controller,
    required this.script,
  });
  final AppController controller;
  final LostScript script;

  Future<void> _copy(BuildContext context) async {
    try {
      await Clipboard.setData(ClipboardData(text: script.text));
      if (context.mounted) showDone(context, 'Text kopiert');
    } catch (_) {
      if (context.mounted) {
        showProblem(
          context,
          'Kopieren nicht möglich. Markiere den Text und kopiere ihn von Hand.',
        );
      }
    }
  }

  Future<void> _discard(BuildContext context) async {
    final confirmed = await confirmDestructive(
      context,
      title: 'Text verwerfen?',
      message:
          'Er steht nur noch auf diesem Gerät. Das lässt sich nicht '
          'rückgängig machen.',
      confirmLabel: 'Verwerfen',
    );
    if (!confirmed) return;
    try {
      await controller.discardLostScript(script.productionId);
      if (context.mounted) Navigator.pop(context);
    } catch (e) {
      if (context.mounted) showProblem(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Ungesendeter Text')),
    body: PageList(
      children: [
        PageNote(
          'Der Entwurf ${script.title.isEmpty ? '' : 'von „${script.title}“ '}'
          'wurde gelöscht, bevor dieser Text gespeichert war. Er steht nur '
          'noch auf diesem Gerät.',
        ),
        const SizedBox(height: StageSpace.l),
        RowSheet(
          leading: false,
          children: [
            Padding(
              padding: const EdgeInsets.all(StageSpace.l),
              child: SelectableText(script.text),
            ),
          ],
        ),
        const SizedBox(height: StageSpace.l),
        Wrap(
          spacing: StageSpace.s,
          runSpacing: StageSpace.s,
          children: [
            FilledButton.icon(
              onPressed: () => _copy(context),
              icon: const Icon(Icons.copy_outlined),
              label: const Text('Kopieren'),
            ),
            TextButton.icon(
              onPressed: () => _discard(context),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Verwerfen'),
            ),
          ],
        ),
      ],
    ),
  );
}

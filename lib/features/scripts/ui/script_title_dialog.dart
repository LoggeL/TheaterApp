import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../data/api_client.dart';
import '../../../shared/feedback.dart';
import '../../../shared/widgets.dart';
import '../data/script_writing.dart';

/// Asks for another title of one of the member's own drafts, see
/// [ScriptWriting.canRename].
Future<void> changeScriptTitle(
  BuildContext context,
  AppController controller,
  Production production,
) => showDialog<void>(
  context: context,
  builder: (_) => _TitleDialog(controller: controller, production: production),
);

class _TitleDialog extends StatefulWidget {
  const _TitleDialog({required this.controller, required this.production});
  final AppController controller;
  final Production production;

  @override
  State<_TitleDialog> createState() => _TitleDialogState();
}

class _TitleDialogState extends State<_TitleDialog> {
  late final _title = TextEditingController(text: widget.production.title)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.production.title.length,
    );

  /// The play as it was when the member decided about its title.
  late Production _play = widget.production;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    if (_saving || title.isEmpty) return;
    if (title == _play.title) return Navigator.pop(context);
    setState(() {
      _saving = true;
      _error = null;
    });
    final controller = widget.controller, id = widget.production.id;
    try {
      await controller.renameScript(id, title: title, version: _play.version);
      await controller.refresh();
      if (mounted) Navigator.pop(context);
    } catch (e) {
      final stale = e is ApiException && e.code == 'version_conflict';
      if (stale) await controller.refresh();
      if (!mounted) return;
      final now = controller.productionById(id), before = _play;
      setState(() {
        _saving = false;
        _play = now ?? before;
        _error = stale && now != null
            ? 'Das Stück heißt inzwischen „${now.title}“. Noch einmal '
                  'speichern ändert den Titel.'
            : userMessage(e);
      });
      // Something else about the play had changed, such as its cast.
      if (stale &&
          _play.title == before.title &&
          _play.version != before.version) {
        await _save();
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      scrollable: true,
      title: const Text('Titel ändern'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const ValueKey('script-title'),
              controller: _title,
              // Not disabled while it is sent: the focus would go.
              readOnly: _saving,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _save(),
              decoration: const InputDecoration(labelText: 'Titel'),
            ),
            if (_error case final error?)
              Padding(
                padding: const EdgeInsets.only(top: StageSpace.m),
                child: Semantics(
                  liveRegion: true,
                  child: NoticeBar(
                    error,
                    icon: Icons.error_outline_rounded,
                    tone: NoticeTone.error,
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        ValueListenableBuilder(
          valueListenable: _title,
          builder: (context, title, _) => FilledButton(
            onPressed: _saving || title.text.trim().isEmpty ? null : _save,
            child: Text(_saving ? 'Speichert …' : 'Speichern'),
          ),
        ),
      ],
    ),
  );
}

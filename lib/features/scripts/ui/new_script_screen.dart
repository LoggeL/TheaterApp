import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../shared/feedback.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../data/script_writing.dart';
import 'open_editor.dart';

/// Asks for a title, creates the draft and goes on in the editor.
Future<void> writeNewScript(
  BuildContext context,
  AppController controller,
) async {
  final id = await openPage<String>(
    context,
    NewScriptScreen(controller: controller),
  );
  if (id == null || !context.mounted) return;
  await openScriptEditor(context, controller, id);
}

/// A new play to be written in the app. Pops with its id.
class NewScriptScreen extends StatefulWidget {
  const NewScriptScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<NewScriptScreen> createState() => _NewScriptScreenState();
}

class _NewScriptScreenState extends State<NewScriptScreen> {
  final _title = TextEditingController(), _subtitle = TextEditingController();
  final _titleField = GlobalKey();
  final _titleFocus = FocusNode();

  /// The keys of a phone lead from field to field; at a desk Enter does what
  /// the button does.
  static bool get _phone => switch (defaultTargetPlatform) {
    TargetPlatform.android || TargetPlatform.iOS => true,
    _ => false,
  };

  /// Stays the same for every attempt, so that a lost answer does not leave
  /// two plays.
  final _requestId = newScriptId();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _subtitle.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_saving) return;
    if (_title.text.trim().isEmpty) return _titleFocus.requestFocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final id = await widget.controller.createScript(
        title: _title.text.trim(),
        subtitle: _subtitle.text.trim(),
        requestId: _requestId,
      );
      await widget.controller.refresh();
      if (mounted) Navigator.pop(context, id);
    } catch (e) {
      if (mounted) setState(() => _error = userMessage(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => EditorPage(
    controller: widget.controller,
    title: 'Neues Stück',
    allowed: widget.controller.canEditScripts,
    listenable: Listenable.merge([_title, _subtitle]),
    status: () => EditorStatus(
      dirty:
          !_saving &&
          (_title.text.trim().isNotEmpty || _subtitle.text.trim().isNotEmpty),
      isNew: true,
      saving: _saving,
      missing: _title.text.trim().isEmpty
          ? EditorGap('Titel', field: _titleField, focus: _titleFocus)
          : null,
      error: _error,
    ),
    saveLabel: 'Anlegen und schreiben',
    onSave: _create,
    children: (context) => [
      EditorFields(
        children: [
          TextField(
            key: _titleField,
            controller: _title,
            focusNode: _titleFocus,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: _phone ? TextInputAction.next : TextInputAction.go,
            onSubmitted: _phone ? null : (_) => _create(),
            decoration: const InputDecoration(labelText: 'Titel'),
          ),
          TextField(
            controller: _subtitle,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => _create(),
            decoration: const InputDecoration(labelText: 'Untertitel'),
          ),
        ],
      ),
      const SizedBox(height: StageSpace.l),
      const Text(
        'Das Stück ist zuerst ein Entwurf: Nur wer Drehbücher bearbeiten darf, '
        'sieht es, bis du es zum ersten Mal veröffentlichst.',
        style: StageText.note,
      ),
    ],
  );
}

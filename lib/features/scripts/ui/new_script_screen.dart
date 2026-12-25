import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../shared/feedback.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../data/script_writing.dart';
import 'writing_actions.dart';

/// Asks for a title, creates the draft and goes on in its text.
Future<void> writeNewScript(
  BuildContext context,
  AppController controller,
) async {
  final id = await openPage<String>(
    context,
    NewScriptScreen(controller: controller),
  );
  if (id == null || !context.mounted) return;
  await goOnWriting(context, controller, id);
}

/// A new play to be written in the app. It takes a title and nothing else.
/// Pops with its id.
class NewScriptScreen extends StatefulWidget {
  const NewScriptScreen({super.key, required this.controller, this.title = ''});
  final AppController controller;

  /// What somebody has already typed elsewhere.
  final String title;

  @override
  State<NewScriptScreen> createState() => _NewScriptScreenState();
}

class _NewScriptScreenState extends State<NewScriptScreen> {
  late final _title = TextEditingController(text: widget.title);
  final _titleField = GlobalKey();
  final _titleFocus = FocusNode();

  /// Stays the same for every attempt, so that a lost answer does not leave
  /// two plays.
  final _requestId = newScriptId();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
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
    listenable: _title,
    status: () => EditorStatus(
      dirty: !_saving && _title.text.trim().isNotEmpty,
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
      TextField(
        key: _titleField,
        controller: _title,
        focusNode: _titleFocus,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.go,
        onSubmitted: (_) => _create(),
        decoration: const InputDecoration(labelText: 'Titel'),
      ),
      const SizedBox(height: StageSpace.m),
      Text(seenUntilPublished(widget.controller), style: StageText.note),
    ],
  );
}

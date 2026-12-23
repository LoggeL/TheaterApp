import 'package:flutter/material.dart';

import '../../../../core/models.dart';
import '../../../events/admin/editor_parts.dart';

/// The kinds of questions, by their name on the server.
const formFieldNames = {
  'text': 'Kurzer Text',
  'multiline': 'Langer Text',
  'choice': 'Auswahl',
  'checkbox': 'Bestätigung',
  'date': 'Datum',
};

/// The dialog that adds or changes one question of a form; pops the field.
class FormFieldEditor extends StatefulWidget {
  const FormFieldEditor({super.key, this.field, required this.newId});
  final JsonMap? field;

  /// The id of a new field.
  final String newId;

  @override
  State<FormFieldEditor> createState() => _FormFieldEditorState();
}

class _FormFieldEditorState extends State<FormFieldEditor> {
  final _form = GlobalKey<FormState>();
  late final _label = TextEditingController(
    text: textValue(widget.field?['label']),
  );
  late final _options = TextEditingController(
    text: jsonList(widget.field?['options']).join('\n'),
  );
  late String _type = textValue(widget.field?['type'], 'text');
  late bool _required = widget.field?['required'] != false;

  List<String> get _choices => _options.text
      .split('\n')
      .map((value) => value.trim())
      .where((value) => value.isNotEmpty)
      .toList();

  @override
  void dispose() {
    _label.dispose();
    _options.dispose();
    super.dispose();
  }

  void _save() {
    if (_form.currentState?.validate() != true) return;
    Navigator.pop(context, <String, dynamic>{
      'id': widget.field?['id'] ?? widget.newId,
      'type': _type,
      'label': _label.text.trim(),
      'required': _required,
      if (_type == 'choice') 'options': _choices,
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.field == null ? 'Feld hinzufügen' : 'Feld bearbeiten'),
    content: SizedBox(
      width: 460,
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _type,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Feldtyp'),
                items: [
                  for (final type in formFieldNames.entries)
                    DropdownMenuItem(value: type.key, child: Text(type.value)),
                ],
                onChanged: (value) => setState(() => _type = value ?? 'text'),
              ),
              const SizedBox(height: 18),
              TextFormField(
                controller: _label,
                decoration: const InputDecoration(
                  labelText: 'Frage oder Beschriftung',
                ),
                textCapitalization: TextCapitalization.sentences,
                maxLength: _type == 'checkbox' ? 2000 : 200,
                buildCounter: nearLimitCounter,
                minLines: 1,
                maxLines: 3,
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Bitte eine Beschriftung angeben.'
                    : null,
              ),
              if (_type == 'choice') ...[
                const SizedBox(height: 12),
                TextFormField(
                  controller: _options,
                  decoration: const InputDecoration(
                    labelText: 'Antwortmöglichkeiten',
                    helperText: 'Eine Antwort pro Zeile, mindestens zwei.',
                    alignLabelWithHint: true,
                  ),
                  minLines: 3,
                  maxLines: 8,
                  maxLength: 8040,
                  buildCounter: nearLimitCounter,
                  validator: (_) {
                    final values = _choices;
                    if (values.length < 2 || values.length > 40) {
                      return 'Bitte 2 bis 40 Antworten angeben.';
                    }
                    if (values.any((value) => value.length > 200)) {
                      return 'Eine Antwort darf höchstens 200 Zeichen haben.';
                    }
                    if (values.toSet().length != values.length) {
                      return 'Bitte jede Antwort nur einmal angeben.';
                    }
                    return null;
                  },
                ),
              ],
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Pflichtfeld'),
                subtitle: _type == 'checkbox'
                    ? const Text(
                        'Das Häkchen muss für die Abgabe gesetzt sein.',
                      )
                    : null,
                value: _required,
                onChanged: (value) => setState(() => _required = value),
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      FilledButton(onPressed: _save, child: const Text('Übernehmen')),
    ],
  );
}

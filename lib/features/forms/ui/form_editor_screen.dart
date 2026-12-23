import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/widgets.dart';
import '../../events/admin/editor_parts.dart';
import '../data/forms_api.dart';
import 'widgets/form_field_editor.dart';
import 'widgets/form_field_list.dart';

/// Edits a reusable form. Published messages keep their own frozen copy.
class FormEditorScreen extends StatefulWidget {
  const FormEditorScreen({
    super.key,
    required this.controller,
    this.template,
    this.initialDefinition,
    this.requireDescription = false,
    this.requireDeleteAfter = false,
  }) : assert(template == null || initialDefinition == null);
  final AppController controller;
  final JsonMap? template;

  /// Unsaved starting fields. Unlike [template], this has no server identity.
  final JsonMap? initialDefinition;
  final bool requireDescription;
  final bool requireDeleteAfter;

  @override
  State<FormEditorScreen> createState() => _FormEditorScreenState();
}

class _FormEditorScreenState extends State<FormEditorScreen> {
  final _titleFocus = FocusNode(),
      _descriptionFocus = FocusNode(),
      _confirmationFocus = FocusNode();

  /// Where the save bar jumps to.
  final _fieldsKey = GlobalKey(), _deleteKey = GlobalKey();
  JsonMap get _initial =>
      widget.template ?? widget.initialDefinition ?? const {};
  late final _title = TextEditingController(text: textValue(_initial['title']));
  late final _description = TextEditingController(
    text: textValue(_initial['description']),
  );
  late final _confirmation = TextEditingController(
    text: textValue(
      _initial['confirmationText'],
      'Ich bestätige die Angaben in diesem Formular.',
    ),
  );
  late final List<JsonMap> _fields = [
    for (final field in jsonList(_initial['fields'])) cloneJson(jsonMap(field)),
  ];
  late bool _signature = _initial['signatureRequired'] == true;
  late String? _deleteAfter = textValue(_initial['deleteAfter']).isEmpty
      ? null
      : textValue(_initial['deleteAfter']);
  late final _typed = Listenable.merge([_title, _description, _confirmation]);

  /// The questions as text, renewed when one changes and not while typing.
  late String _encodedFields = jsonEncode(_fields);

  /// The question removed last and where it was, to bring it back.
  (int, JsonMap)? _removed;

  /// The form as opened, to tell whether anything changed since.
  late final String _opened;
  bool _busy = false;
  bool _sessionEnded = false;

  /// Why the last attempt to save failed, and what it tried to save: the
  /// message goes once something changed.
  String? _error, _failedState;
  late final String? _owner;
  String? _saveKey, _saveBody;
  int _fieldSequence = 0;

  @override
  void initState() {
    super.initState();
    _owner = widget.controller.user?.id;
    _opened = _state;
    widget.controller.addListener(_sessionChanged);
  }

  void _sessionChanged() {
    if (_sessionEnded ||
        (widget.controller.user?.id == _owner &&
            widget.controller.hasAccess &&
            widget.controller.user?.isAdmin == true)) {
      return;
    }
    setState(() {
      _sessionEnded = true;
      _fields.clear();
      _removed = null;
      _title.clear();
      _description.clear();
      _confirmation.clear();
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_sessionChanged);
    _title.dispose();
    _description.dispose();
    _confirmation.dispose();
    _titleFocus.dispose();
    _descriptionFocus.dispose();
    _confirmationFocus.dispose();
    super.dispose();
  }

  String get _state => [
    _title.text,
    _description.text,
    _confirmation.text,
    _signature,
    _deleteAfter,
    _encodedFields,
  ].join('\u0000');

  EditorGap? _missing() {
    if (_title.text.trim().isEmpty) {
      return EditorGap('Formularname', focus: _titleFocus);
    }
    if (widget.requireDescription && _description.text.trim().isEmpty) {
      return EditorGap('Datum und Ort', focus: _descriptionFocus);
    }
    if (_fields.isEmpty) return EditorGap('ein Feld', field: _fieldsKey);
    if (_confirmation.text.trim().isEmpty) {
      return EditorGap('Bestätigung', focus: _confirmationFocus);
    }
    if (widget.requireDeleteAfter && _deleteAfter == null) {
      return EditorGap('Löschdatum der Antworten', field: _deleteKey);
    }
    return null;
  }

  EditorStatus _status() {
    final state = _state;
    return EditorStatus(
      // A starting form is not saved anywhere yet.
      dirty: !_busy && (widget.initialDefinition != null || state != _opened),
      isNew: widget.template == null,
      saving: _busy,
      missing: _missing(),
      error: _error != null && _failedState == state ? _error : null,
    );
  }

  /// Changes the questions.
  void _changeFields(VoidCallback change) => setState(() {
    _removed = null;
    change();
    _encodedFields = jsonEncode(_fields);
  });

  Future<void> _editField([int? index]) async {
    final value = await showDialog<JsonMap>(
      context: context,
      builder: (_) => FormFieldEditor(
        field: index == null ? null : _fields[index],
        newId:
            'field_${DateTime.now().microsecondsSinceEpoch}_${_fieldSequence++}',
      ),
    );
    if (value == null || !mounted || _sessionEnded) return;
    _changeFields(() {
      if (index == null) {
        _fields.add(value);
      } else {
        _fields[index] = value;
      }
    });
  }

  void _move(int from, int to) =>
      _changeFields(() => _fields.insert(to, _fields.removeAt(from)));

  void _remove(int index) => _changeFields(() {
    _removed = (index, _fields.removeAt(index));
  });

  Future<void> _chooseDeletionDate() async {
    final now = widget.controller.now;
    final first = DateTime(
      now.year,
      now.month,
      now.day,
    ).add(const Duration(days: 1));
    final last = first.add(const Duration(days: 364));
    final existing = DateTime.tryParse(_deleteAfter ?? '');
    final initial = existing == null || existing.isBefore(first)
        ? first
        : existing.isAfter(last)
        ? last
        : existing;
    final selected = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
      helpText: 'Antworten löschen am',
    );
    if (selected == null || !mounted || _sessionEnded) return;
    setState(() {
      _deleteAfter =
          '${selected.year.toString().padLeft(4, '0')}-'
          '${Fmt.two(selected.month)}-${Fmt.two(selected.day)}';
    });
  }

  Future<void> _save() async {
    final state = _state;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final body = <String, dynamic>{
        if (widget.template != null) ...{
          'id': widget.template!['id'],
          'version': widget.template!['version'],
        },
        'title': _title.text.trim(),
        'description': _description.text.trim(),
        'fields': _fields,
        'signatureRequired': _signature,
        'confirmationText': _confirmation.text.trim(),
        'deleteAfter': _deleteAfter,
      };
      final encoded = jsonEncode(body);
      if (_saveBody != encoded) {
        _saveBody = encoded;
        final random = Random.secure();
        _saveKey = List.generate(
          16,
          (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join();
      }
      final saved = await FormsApi(
        widget.controller,
      ).save(body, idempotencyKey: _saveKey);
      if (!mounted || _sessionEnded) return;
      showDone(context, 'Formular gespeichert.');
      Navigator.pop(context, saved);
    } catch (error) {
      _error = userMessage(error);
      _failedState = state;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<Widget> _editor(BuildContext context) => [
    EditorFields(
      children: [
        if (widget.template != null)
          const NoticeBar(
            'Änderungen gelten für künftige Mitteilungen.',
            detail:
                'Bereits verschickte Formulare und abgegebene Antworten '
                'bleiben erhalten.',
            icon: Icons.info_outline,
            tone: NoticeTone.neutral,
          ),
        if (widget.initialDefinition != null)
          const NoticeBar(
            'Diese Startvorlage ist frei bearbeitbar.',
            detail:
                'Prüfe die Fragen und ergänze Datum, Ort und '
                'Teilnahmebedingungen für eure Probenfreizeit, bevor du das '
                'Formular verwendest.',
            icon: Icons.info_outline,
          ),
        TextField(
          controller: _title,
          focusNode: _titleFocus,
          enabled: !_busy,
          decoration: const InputDecoration(
            label: RequiredLabel('Formularname'),
          ),
          maxLength: 160,
          buildCounter: nearLimitCounter,
          textCapitalization: TextCapitalization.sentences,
        ),
        // Needed for this form, so it does not hide among the other settings.
        if (widget.requireDescription) _descriptionField(),
      ],
    ),
    EditorFields(
      key: _fieldsKey,
      title: _fields.isEmpty ? 'Felder' : 'Felder (${_fields.length})',
      children: [
        if (_fields.isEmpty)
          Text(
            'Füge die Fragen hinzu, die deine Mitglieder beantworten sollen.',
            style: Theme.of(context).textTheme.bodySmall,
          )
        else
          FormFieldList(
            fields: _fields,
            enabled: !_busy,
            onEdit: _editField,
            onMove: _move,
            onRemove: _remove,
          ),
        if (_removed case (final index, final field))
          NoticeBar(
            'Entfernt: ${excerpt(textValue(field['label']))}',
            icon: Icons.delete_outline,
            tone: NoticeTone.neutral,
            actionLabel: 'Rückgängig',
            onAction: () => _changeFields(() => _fields.insert(index, field)),
          ),
        OutlinedButton.icon(
          onPressed: _busy || _fields.length >= 40 ? null : () => _editField(),
          icon: const Icon(Icons.add),
          label: const Text('Feld hinzufügen'),
        ),
      ],
    ),
    EditorFields(
      title: 'Abgabe',
      children: [
        TextField(
          controller: _confirmation,
          focusNode: _confirmationFocus,
          enabled: !_busy,
          decoration: const InputDecoration(
            label: RequiredLabel('Bestätigung bei der Abgabe'),
            helperText:
                'Dieser Text wird vor dem Absenden ausdrücklich bestätigt.',
            helperMaxLines: 3,
            alignLabelWithHint: true,
          ),
          minLines: 2,
          maxLines: 6,
          maxLength: 2000,
          buildCounter: nearLimitCounter,
          textCapitalization: TextCapitalization.sentences,
        ),
      ],
    ),
    // Its rows show what is typed into them.
    ListenableBuilder(
      listenable: _description,
      builder: (context, _) => _details(),
    ),
  ];

  Widget _descriptionField() => TextField(
    controller: _description,
    focusNode: _descriptionFocus,
    enabled: !_busy,
    decoration: InputDecoration(
      label: widget.requireDescription
          ? const RequiredLabel('Datum, Ort und Teilnahmebedingungen')
          : const Text('Beschreibung'),
      hintText: widget.requireDescription
          ? 'Trage hier die Angaben zu eurer Probenfreizeit ein.'
          : 'Worum geht es, und was sollen die Mitglieder wissen?',
      alignLabelWithHint: true,
    ),
    minLines: 3,
    maxLines: 8,
    maxLength: 10000,
    buildCounter: nearLimitCounter,
    textCapitalization: TextCapitalization.sentences,
  );

  Widget _details() => EditorDetails(
    children: [
      if (!widget.requireDescription)
        EditorDetail(
          icon: Icons.notes,
          title: 'Beschreibung',
          value: () => excerpt(_description.text),
          open: _description.text.isNotEmpty,
          child: _descriptionField(),
        ),
      EditorDetail(
        icon: Icons.draw_outlined,
        title: 'Unterschrift',
        value: () => _signature ? 'Erforderlich' : 'Nicht nötig',
        open: _signature,
        child: SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _signature,
          onChanged: _busy
              ? null
              : (value) => setState(() => _signature = value),
          title: const Text('Unterschrift erforderlich'),
          subtitle: const Text(
            'Mitglieder geben ihren Namen an und unterschreiben mit Finger '
            'oder Maus.',
          ),
        ),
      ),
      EditorDetail(
        key: _deleteKey,
        icon: Icons.event_busy_outlined,
        title: 'Antworten löschen am',
        value: () => _deleteAfter == null
            ? widget.requireDeleteAfter
                  ? 'Bitte ein Datum wählen'
                  : 'Spätestens nach einem Jahr'
            : _deleteAfter!.split('-').reversed.join('.'),
        open: widget.requireDeleteAfter || _deleteAfter != null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Wähle einen Termin kurz nach der Veranstaltung. Spätestens nach '
              'einem Jahr werden Antworten automatisch gelöscht.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: StageSpace.s),
            Wrap(
              spacing: StageSpace.s,
              children: [
                OutlinedButton.icon(
                  onPressed: _busy ? null : _chooseDeletionDate,
                  icon: const Icon(Icons.calendar_month),
                  label: Text(
                    _deleteAfter == null ? 'Datum wählen' : 'Datum ändern',
                  ),
                ),
                if (_deleteAfter != null)
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() => _deleteAfter = null),
                    child: const Text('Löschdatum entfernen'),
                  ),
              ],
            ),
          ],
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => _sessionEnded
      ? Scaffold(
          appBar: AppBar(title: const Text('Formular')),
          body: const Center(child: Text('Bitte das Formular erneut öffnen.')),
        )
      : EditorPage(
          controller: widget.controller,
          title: widget.template == null
              ? 'Formular erstellen'
              : 'Formular bearbeiten',
          listenable: _typed,
          status: _status,
          saveLabel: 'Formular speichern',
          onSave: _save,
          children: _editor,
        );
}

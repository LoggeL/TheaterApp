import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../app/deferred_part.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/layout/content_width.dart';
import '../../../shared/widgets.dart';
import '../../polls/ui/widgets/linked_text.dart';
import '../data/form_pdf_exporter.dart' deferred as pdf;
import '../data/forms_api.dart';
import 'widgets/signature_pad.dart';

// Numeric patterns without a locale: they need no loaded date symbols.
final _day = DateFormat('dd.MM.yyyy');
final _dayTime = DateFormat('dd.MM.yyyy, HH:mm');
final _isoDay = DateFormat('yyyy-MM-dd');

/// The PDF tools are only needed here and load on first use.
final _pdf = DeferredPart(pdf.loadLibrary);

/// Announces changed answers to the parts that depend on them (the action
/// bar, the guard against leaving), so typing or signing does not rebuild
/// the whole form.
class _Answers extends ChangeNotifier {
  void changed() => notifyListeners();
}

class FormResponseScreen extends StatefulWidget {
  const FormResponseScreen({
    super.key,
    required this.controller,
    required this.messageId,
  });
  final AppController controller;
  final String messageId;

  @override
  State<FormResponseScreen> createState() => _FormResponseScreenState();
}

class _FormResponseScreenState extends State<FormResponseScreen> {
  final _formKey = GlobalKey<FormState>();
  final _signature = SignatureController();
  final _signer = TextEditingController();
  final JsonMap _answers = {};
  final _input = _Answers();

  /// Where each required answer is on the page, by field id.
  final _places = <String, GlobalKey>{};
  static const _signerPlace = '#signer',
      _signaturePlace = '#signature',
      _confirmationPlace = '#confirmation';
  late final String? _account;
  JsonMap? _form, _submission;
  bool _loading = true, _busy = false, _confirmed = false;
  bool _addressed = false, _accepted = false, _sessionEnded = false;
  bool _closed = false;
  bool _attempted = false;
  late bool _offline = widget.controller.isOffline;
  int _submissionGeneration = 0;
  String? _error, _lastPayload, _attemptKey;
  String? _withdrawKey;

  FormsApi get _api => FormsApi(widget.controller);
  bool get _sameAccount =>
      !_sessionEnded &&
      widget.controller.hasAccess &&
      widget.controller.user?.id == _account;
  bool get _dirty =>
      !_accepted &&
      _submission == null &&
      (_answers.values.any((value) => value != '' && value != false) ||
          _confirmed ||
          _signer.text.isNotEmpty ||
          !_signature.isEmpty);

  @override
  void initState() {
    super.initState();
    _account = widget.controller.user?.id;
    widget.controller.addListener(_sessionChanged);
    _signature.addListener(_input.changed);
    _load();
  }

  void _sessionChanged() {
    final ended = !_sameAccount && !_sessionEnded;
    final offline = widget.controller.isOffline;
    if (!ended && offline == _offline) return;
    _offline = offline;
    if (ended) {
      _sessionEnded = true;
      _form = null;
      _submission = null;
      _answers.clear();
      _signer.clear();
      _signature.clear();
      _lastPayload = null;
      _attemptKey = null;
      _withdrawKey = null;
      _confirmed = false;
      _submissionGeneration = 0;
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_sessionChanged);
    _signature.removeListener(_input.changed);
    _signature.dispose();
    _signer.dispose();
    _input.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!_sameAccount) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _api.message(widget.messageId);
      if (!mounted || !_sameAccount) return;
      setState(() {
        _form = jsonMap(data['form']);
        _submission = data['mySubmission'] is Map
            ? jsonMap(data['mySubmission'])
            : null;
        _addressed = data['addressedToMe'] == true;
        _submissionGeneration = intValue(data['submissionGeneration']);
        _closed = data['closed'] == true;
        if (_closed) {
          _accepted = false;
          _answers.clear();
          _signer.clear();
          _signature.clear();
          _confirmed = false;
          _attemptKey = null;
          _lastPayload = null;
        }
        if (_submission != null) {
          _accepted = true;
          _answers.clear();
          _signer.clear();
          _signature.clear();
          _lastPayload = null;
        }
      });
    } catch (error) {
      if (mounted && _sameAccount) setState(() => _error = userMessage(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  GlobalKey _place(String id) => _places[id] ??= GlobalKey();

  /// The required answers still missing, from top to bottom.
  List<({String place, String label})> _missing() => [
    for (final field in jsonList(_form?['fields']).map(readJsonMap))
      if (field['required'] == true &&
          (field['type'] == 'checkbox'
              ? _answers[field['id']] != true
              : textValue(_answers[field['id']]).trim().isEmpty))
        (place: textValue(field['id']), label: textValue(field['label'])),
    if (_form?['signatureRequired'] == true) ...[
      if (_signer.text.trim().isEmpty)
        (place: _signerPlace, label: 'Name zur Unterschrift'),
      if (!_signature.isValid) (place: _signaturePlace, label: 'Unterschrift'),
    ],
    if (!_confirmed) (place: _confirmationPlace, label: 'Bestätigung'),
  ];

  /// Marks what is missing and brings the first of it into view.
  void _showMissing() {
    setState(() => _attempted = true);
    _formKey.currentState?.validate();
    final first = _missing().firstOrNull;
    final target = first == null ? null : _places[first.place]?.currentContext;
    if (target == null) return;
    unawaited(
      Scrollable.ensureVisible(
        target,
        alignment: .1,
        duration: const Duration(milliseconds: 250),
      ),
    );
  }

  Future<void> _submit() async {
    setState(() => _attempted = true);
    final valid = _formKey.currentState?.validate() == true;
    if (!valid || _missing().isNotEmpty) return _showMissing();
    if (!_sameAccount || !_addressed || _closed || _busy || _accepted) return;
    final payload = <String, dynamic>{
      'messageId': widget.messageId,
      'formVersion': _form!['version'],
      'submissionGeneration': _submissionGeneration,
      'answers': Map<String, dynamic>.of(_answers),
      'confirmed': true,
      'signerName': _signer.text.trim(),
      'signature': _signature.toJson,
    };
    final encoded = jsonEncode(payload);
    if (_lastPayload != encoded) {
      _lastPayload = encoded;
      _attemptKey =
          'form-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(0x7fffffff)}';
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await _api.submit(payload, idempotencyKey: _attemptKey!);
      if (!mounted || !_sameAccount) return;
      if (result['ok'] != true) {
        throw 'Die Abgabe wurde vom Server nicht bestätigt. Bitte erneut versuchen.';
      }
      setState(() => _accepted = true);
      await _load();
      if (mounted && _sameAccount) {
        showDone(context, 'Formular abgegeben.');
        // The receipt came directly from the server. A failed snapshot refresh
        // does not change the confirmed submission or persist its private data.
        widget.controller.refresh().catchError((Object _) {});
      }
    } catch (error) {
      if (mounted && _sameAccount) setState(() => _error = userMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export() async {
    if (_form == null || !_sameAccount) return;
    setState(() => _busy = true);
    try {
      if (!await _pdf.ensure(context) || !_sameAccount) return;
      await pdf.exportFormPdf(
        form: _form!,
        submission: _submission,
        answers: _answers,
        signerName: _signer.text.trim(),
        signature: _signature.toJson,
      );
    } catch (error) {
      if (mounted && _sameAccount) showProblem(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _withdraw() async {
    if (!_sameAccount || _submission == null || _busy) return;
    final confirmed = await confirmDestructive(
      context,
      title: 'Abgabe löschen?',
      message:
          'Deine Antworten und deine Unterschrift werden gelöscht. Bereits exportierte PDF-Kopien bleiben erhalten.',
      confirmLabel: 'Abgabe löschen',
    );
    if (!confirmed || !mounted || !_sameAccount || _submission == null) return;
    _withdrawKey ??=
        'withdraw-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(0x7fffffff)}';
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _api.withdraw(_submission!, idempotencyKey: _withdrawKey!);
      if (!mounted || !_sameAccount) return;
      setState(() {
        _submission = null;
        _accepted = false;
        _form = null;
        _answers.clear();
        _signature.clear();
        _signer.clear();
        _confirmed = false;
        _attempted = false;
        _attemptKey = null;
        _lastPayload = null;
        _withdrawKey = null;
      });
      showDone(context, 'Abgabe gelöscht.');
      await _load();
      widget.controller.refresh().catchError((Object _) {});
    } catch (error) {
      if (mounted && _sameAccount) setState(() => _error = userMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = Scaffold(
      appBar: AppBar(title: const Text('Formular')),
      body: _body(context),
      // In the Scaffold's own slot, so that a snack bar appears above it. The
      // keyboard covers it, which leaves small phones room for the fields.
      bottomNavigationBar: _sameAccount && _editable ? _actionBar() : null,
    );
    return ListenableBuilder(
      listenable: _input,
      builder: (context, child) =>
          DiscardGuard(dirty: _sameAccount && _dirty, child: child!),
      child: page,
    );
  }

  /// Whether the member can fill in and hand in the form right now.
  bool get _editable =>
      _form != null &&
      _submission == null &&
      !_accepted &&
      !_closed &&
      _addressed;

  Widget _body(BuildContext context) {
    if (!_sameAccount) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(StageSpace.xl),
          child: Text(
            'Bitte das Formular mit deinem Konto erneut öffnen.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final padding = pagePadding(context, top: StageSpace.s);
    if (_form == null && _loading) {
      return ListView(padding: padding, children: const [LoadingRows()]);
    }
    if (_form == null) {
      return ListView(
        padding: padding,
        children: [LoadError(message: _error ?? '', onRetry: _load)],
      );
    }
    return ListView(
      padding: padding,
      children: [
        // While editing, the action bar at hand shows the problem.
        if (_error != null && !_editable) ...[
          NoticeBar(_error!, icon: Icons.error_outline, tone: NoticeTone.error),
          const SizedBox(height: StageSpace.m),
        ],
        if (_submission != null) ...[
          FormReceipt(submission: _submission!),
          const SizedBox(height: StageSpace.xl),
          Wrap(
            spacing: StageSpace.s,
            runSpacing: StageSpace.s,
            children: [
              _exportButton(),
              TextButton.icon(
                onPressed: _busy ? null : _withdraw,
                icon: const Icon(Icons.delete_outline),
                label: const Text('Abgabe löschen'),
              ),
            ],
          ),
        ] else if (_accepted) ...[
          EmptyState(
            icon: Icons.task_alt,
            title: 'Dein Formular wurde abgegeben.',
            message:
                'Lade den Beleg, um deine gespeicherten Angaben zu sehen oder als PDF zu exportieren.',
            action: OutlinedButton(
              onPressed: _loading ? null : _load,
              child: const Text('Beleg laden'),
            ),
          ),
        ] else
          ..._questions(context),
      ],
    );
  }

  Widget _exportButton() => OutlinedButton.icon(
    onPressed: _busy ? null : _export,
    icon: const Icon(Icons.picture_as_pdf_outlined),
    label: const Text('PDF exportieren'),
  );

  /// The way to hand in the form, with what is still missing or went wrong.
  Widget _actionBar() => ListenableBuilder(
    listenable: _input,
    builder: (context, _) {
      final missing = _missing();
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_error != null)
            Padding(
              padding: EdgeInsets.all(StageSpace.page(context)),
              child: NoticeBar(
                _error!,
                icon: Icons.error_outline,
                tone: NoticeTone.error,
              ),
            ),
          BottomActionBar(
            maxWidth: 840,
            message: switch (missing.length) {
              0 when _offline => 'Zum Abgeben brauchst du Internet',
              0 => 'Alles ausgefüllt',
              // Whole questions as a label would fill the bar.
              1 when missing.first.label.length <= 40 =>
                'Noch fehlt: ${missing.first.label}',
              1 => 'Noch 1 Pflichtangabe',
              final count => 'Noch $count Pflichtangaben',
            },
            icon: missing.isNotEmpty
                ? Icons.edit_note
                : _offline
                ? Icons.cloud_off_outlined
                : Icons.check,
            onMessageTap: missing.isEmpty || _busy ? null : _showMissing,
            action: FilledButton.icon(
              key: const ValueKey('form-submit'),
              onPressed: _busy ? null : _submit,
              icon: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send_outlined),
              label: const Text('Formular abgeben'),
            ),
          ),
        ],
      );
    },
  );

  List<Widget> _questions(BuildContext context) {
    final theme = Theme.of(context);
    final note = StageText.note.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final error = StageText.note.copyWith(color: theme.colorScheme.error);
    return [
      WholeText(
        textValue(_form!['title']),
        style: theme.textTheme.headlineMedium!,
      ),
      if (textValue(_form!['description']).isNotEmpty) ...[
        const SizedBox(height: StageSpace.m),
        LinkedText(
          textValue(_form!['description']),
          style: theme.textTheme.bodyLarge,
        ),
      ],
      const SizedBox(height: StageSpace.l),
      NoticeBar(
        _closed
            ? 'Dieses Formular ist geschlossen. Die Aufbewahrungsfrist ist abgelaufen.'
            : _addressed
            ? 'Deine Abgabe sehen nur du und die Admins. Pflichtfelder sind mit * markiert.'
            : 'Dieses Formular ist an andere Personen gerichtet. Du kannst es ansehen und als PDF exportieren.',
        icon: _closed ? Icons.lock_outline : Icons.info_outline,
        tone: NoticeTone.neutral,
      ),
      if (textValue(_form!['deleteAfter']).isNotEmpty) ...[
        const SizedBox(height: StageSpace.s),
        Text(formDeletionNotice(_form!), style: note),
      ],
      const SizedBox(height: StageSpace.xl),
      if (!_closed)
        Form(
          key: _formKey,
          // After the first attempt a filled field loses its error at once.
          autovalidateMode: _attempted
              ? AutovalidateMode.onUserInteraction
              : AutovalidateMode.disabled,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final field in jsonList(
                _form!['fields'],
              ).map(readJsonMap)) ...[
                KeyedSubtree(
                  key: _place(textValue(field['id'])),
                  child: _field(field),
                ),
                const SizedBox(height: StageSpace.l),
              ],
              if (_form!['signatureRequired'] == true) ...[
                KeyedSubtree(
                  key: _place(_signerPlace),
                  child: _labeledField(
                    'Name der unterschreibenden Person *',
                    TextFormField(
                      key: const ValueKey('form-signer-name'),
                      controller: _signer,
                      enabled: _addressed && !_busy,
                      decoration: const InputDecoration(
                        hintText: 'Vor- und Nachname',
                      ),
                      maxLength: 120,
                      validator: (value) => (value ?? '').trim().isEmpty
                          ? 'Bitte deinen Namen eintragen.'
                          : null,
                      onChanged: (_) => _input.changed(),
                    ),
                  ),
                ),
                const SizedBox(height: StageSpace.m),
                SignaturePad(
                  key: _place(_signaturePlace),
                  controller: _signature,
                  enabled: _addressed && !_busy,
                ),
                if (_attempted)
                  ListenableBuilder(
                    listenable: _signature,
                    builder: (context, _) => _signature.isValid
                        ? const SizedBox.shrink()
                        : Text('Bitte im Feld unterschreiben.', style: error),
                  ),
                const SizedBox(height: StageSpace.l),
              ],
              if (_addressed) ...[
                KeyedSubtree(
                  key: _place(_confirmationPlace),
                  child: ListenableBuilder(
                    listenable: _input,
                    builder: (context, _) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CheckboxListTile(
                          key: const ValueKey('form-confirmation'),
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text(textValue(_form!['confirmationText'])),
                          value: _confirmed,
                          onChanged: _busy
                              ? null
                              : (value) {
                                  _confirmed = value == true;
                                  _input.changed();
                                },
                        ),
                        if (_attempted && !_confirmed)
                          Text(
                            'Bitte die Bestätigung ankreuzen.',
                            style: error,
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: StageSpace.s),
                Text(
                  'Für eine Korrektur kannst du die Abgabe löschen und das offene Formular erneut ausfüllen.',
                  style: note,
                ),
                if (_offline) ...[
                  const SizedBox(height: StageSpace.m),
                  const NoticeBar(
                    'Zum Abgeben brauchst du eine Internetverbindung. Deine Eingaben bleiben auf dieser Seite erhalten.',
                    icon: Icons.cloud_off_outlined,
                    tone: NoticeTone.neutral,
                  ),
                ],
              ],
            ],
          ),
        ),
      if (!_closed) const SizedBox(height: StageSpace.xl),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: _exportButton(),
      ),
      if (!_closed) ...[
        const SizedBox(height: StageSpace.xs),
        Text('Der PDF-Export gibt das Formular nicht ab.', style: note),
      ],
    ];
  }

  /// Keeps an answer; its field shows it by itself.
  void _answer(String id, Object value) {
    _answers[id] = value;
    _input.changed();
  }

  Widget _field(JsonMap field) {
    final id = textValue(field['id']);
    final required = field['required'] == true;
    final label = '${textValue(field['label'])}${required ? ' *' : ''}';
    final enabled = _addressed && !_busy;
    switch (field['type']) {
      case 'checkbox':
        return FormField<bool>(
          key: ValueKey('form-field-$id'),
          initialValue: _answers[id] == true,
          validator: (value) =>
              required && value != true ? 'Bitte bestätigen.' : null,
          builder: (state) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(label),
                value: _answers[id] == true,
                onChanged: enabled
                    ? (value) {
                        _answer(id, value == true);
                        state.didChange(value == true);
                      }
                    : null,
              ),
              if (state.hasError)
                Text(
                  state.errorText!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        );
      case 'choice':
        return _labeledField(
          label,
          DropdownButtonFormField<String>(
            key: ValueKey('form-field-$id'),
            decoration: const InputDecoration(),
            isExpanded: true,
            itemHeight: null,
            menuMaxHeight: 360,
            initialValue: _answers[id] as String?,
            items: [
              const DropdownMenuItem(value: '', child: Text('Bitte wählen')),
              for (final option in jsonList(field['options']))
                DropdownMenuItem(
                  value: option.toString(),
                  child: Text(option.toString()),
                ),
            ],
            selectedItemBuilder: (context) => [
              const Text(
                'Bitte wählen',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              for (final option in jsonList(field['options']))
                Text(
                  option.toString(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
            onChanged: enabled ? (value) => _answer(id, value ?? '') : null,
            validator: (value) => required && (value ?? '').isEmpty
                ? 'Bitte eine Auswahl treffen.'
                : null,
          ),
        );
      case 'date':
        return _labeledField(
          label,
          FormField<String>(
            key: ValueKey('form-field-$id'),
            initialValue: textValue(_answers[id]),
            validator: (value) => required && (value ?? '').isEmpty
                ? 'Bitte ein Datum wählen.'
                : null,
            builder: (state) => InkWell(
              onTap: !enabled
                  ? null
                  : () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate:
                            DateTime.tryParse(textValue(_answers[id])) ??
                            DateTime.now(),
                        firstDate: DateTime(1900),
                        lastDate: DateTime(2100, 12, 31),
                      );
                      if (picked == null || !mounted || !_sameAccount) return;
                      final value = _isoDay.format(picked);
                      _answer(id, value);
                      state.didChange(value);
                    },
              child: InputDecorator(
                decoration: InputDecoration(
                  enabled: enabled,
                  errorText: state.errorText,
                  suffixIcon: textValue(_answers[id]).isEmpty
                      ? const Icon(Icons.calendar_today_outlined)
                      : IconButton(
                          tooltip: 'Datum löschen',
                          onPressed: !enabled
                              ? null
                              : () {
                                  _answer(id, '');
                                  state.didChange('');
                                },
                          icon: const Icon(Icons.clear),
                        ),
                ),
                child: Text(formAnswerText(field, _answers[id])),
              ),
            ),
          ),
        );
      default:
        return _labeledField(
          label,
          TextFormField(
            key: ValueKey('form-field-$id'),
            initialValue: textValue(_answers[id]),
            enabled: enabled,
            decoration: const InputDecoration(),
            maxLines: field['type'] == 'multiline' ? 5 : 1,
            minLines: field['type'] == 'multiline' ? 3 : 1,
            maxLength: field['type'] == 'multiline' ? 10000 : 1000,
            validator: (value) => required && (value ?? '').trim().isEmpty
                ? 'Bitte ausfüllen.'
                : null,
            onChanged: (value) => _answer(id, value),
          ),
        );
    }
  }

  /// Questions remain fully visible on phones, including long consent-related
  /// prompts. The input's semantics keep the whole question as its label.
  Widget _labeledField(String label, Widget input) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: StageText.button),
      const SizedBox(height: StageSpace.s),
      Semantics(label: label, child: input),
    ],
  );
}

String formAnswerText(JsonMap field, Object? value) {
  if (field['type'] == 'checkbox') return value == true ? 'Ja' : 'Nein';
  final text = textValue(value);
  if (text.isEmpty) return 'Keine Angabe';
  if (field['type'] == 'date') {
    final date = DateTime.tryParse(text);
    if (date != null) return _day.format(date);
  }
  return text;
}

String formDeletionNotice(JsonMap form) {
  final raw = textValue(form['deleteAfter']);
  final date = DateTime.tryParse(raw);
  return 'Antworten werden am ${date == null ? raw : _day.format(date)} gelöscht.';
}

/// Only renders the server's immutable receipt, never the current template.
class FormReceipt extends StatelessWidget {
  const FormReceipt({super.key, required this.submission});
  final JsonMap submission;

  @override
  Widget build(BuildContext context) {
    final form = jsonMap(submission['form']);
    final answers = jsonMap(submission['answers']);
    final signature = jsonMap(submission['signature']);
    final submittedAt = DateTime.tryParse(textValue(submission['submittedAt']));
    final date = submittedAt == null
        ? textValue(submission['submittedAt'])
        : _dayTime.format(submittedAt.toLocal());
    final theme = Theme.of(context);
    final note = StageText.note.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WholeText(
          textValue(form['title']),
          style: theme.textTheme.headlineMedium!,
        ),
        const SizedBox(height: StageSpace.m),
        const StatePill('Abgegeben', icon: Icons.check_circle_outline),
        const SizedBox(height: StageSpace.s),
        Text('${textValue(submission['personName'])} · $date', style: note),
        if (textValue(form['deleteAfter']).isNotEmpty) ...[
          const SizedBox(height: StageSpace.xs),
          Text(formDeletionNotice(form), style: note),
        ],
        const SizedBox(height: StageSpace.l),
        if (textValue(form['description']).isNotEmpty) ...[
          LinkedText(textValue(form['description'])),
          const SizedBox(height: StageSpace.l),
        ],
        for (final field in jsonList(form['fields']).map(readJsonMap)) ...[
          Text(textValue(field['label']), style: note),
          const SizedBox(height: 2),
          SelectableText(
            formAnswerText(field, answers[textValue(field['id'])]),
            style: StageText.row.copyWith(color: theme.colorScheme.onSurface),
          ),
          const SizedBox(height: StageSpace.l),
        ],
        Text(
          textValue(submission['confirmationText'] ?? form['confirmationText']),
        ),
        if (textValue(submission['signerName']).isNotEmpty) ...[
          const SizedBox(height: StageSpace.l),
          Text('Unterschrieben von ${textValue(submission['signerName'])}'),
        ],
        if (jsonList(signature['strokes']).isNotEmpty) ...[
          const SizedBox(height: StageSpace.s),
          SignaturePreview(signature: signature),
        ],
        const SizedBox(height: StageSpace.l),
        Text(
          'Formularstand ${intValue(form['version'])} · Beleg ${textValue(submission['receiptId'] ?? submission['id'])}',
          style: note,
        ),
      ],
    );
  }
}

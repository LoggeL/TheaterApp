import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../events/admin/editor_parts.dart';
import '../../forms/ui/forms_admin_screen.dart';

/// Writes a message that stays in the Mitteilungen tab. Pops `true` once
/// it was published or queued.
class MessageComposerScreen extends StatefulWidget {
  const MessageComposerScreen({
    super.key,
    required this.controller,
    this.initialTitle = '',
    this.initialBody = '',
  });
  final AppController controller;

  /// Text taken over, e.g. from a push draft.
  final String initialTitle, initialBody;
  @override
  State<MessageComposerScreen> createState() => _MessageComposerScreenState();
}

class _MessageComposerScreenState extends State<MessageComposerScreen> {
  late final _title = TextEditingController(text: widget.initialTitle),
      _body = TextEditingController(text: widget.initialBody);
  final _link = TextEditingController(), _linkLabel = TextEditingController();
  late final _typed = Listenable.merge([_title, _body, _link, _linkLabel]);
  final _titleFocus = FocusNode(), _bodyFocus = FocusNode();

  /// Where the save bar jumps to.
  final _linkKey = GlobalKey(), _audienceKey = GlobalKey();
  bool _push = true, _busy = false;
  JsonMap? _selectedForm;
  String? _publicationKey, _publicationBody;

  /// Why the last attempt failed, and what it tried to publish: the message
  /// goes once something changed.
  String? _error, _failedState;
  late final String? _owner;
  Recipients _to = const Recipients();
  @override
  void initState() {
    super.initState();
    _owner = widget.controller.user?.id;
    widget.controller.addListener(_sessionChanged);
  }

  void _sessionChanged() {
    if (_selectedForm != null &&
        (widget.controller.user?.id != _owner ||
            !widget.controller.hasAccess ||
            widget.controller.user?.isAdmin != true)) {
      setState(() => _selectedForm = null);
      _publicationBody = _publicationKey = null;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_sessionChanged);
    _title.dispose();
    _body.dispose();
    _link.dispose();
    _linkLabel.dispose();
    _titleFocus.dispose();
    _bodyFocus.dispose();
    super.dispose();
  }

  String? get _linkError {
    final link = _link.text.trim();
    if (link.isEmpty) return null;
    final uri = Uri.tryParse(link);
    return uri != null &&
            (uri.scheme == 'https' || uri.scheme == 'http') &&
            uri.host.isNotEmpty &&
            !link.contains(' ')
        ? null
        : 'Bitte einen vollständigen Link mit https:// angeben.';
  }

  String get _state => jsonEncode([
    _title.text,
    _body.text,
    _link.text,
    _linkLabel.text,
    _to.toJson(),
    _push,
    _selectedForm?['id'],
    _selectedForm?['version'],
  ]);

  /// What still keeps the message from being published; [reach] is how many
  /// people get it.
  EditorStatus _status(int reach) => EditorStatus(
    dirty: _dirty && !_busy,
    isNew: true,
    saving: _busy,
    sends: true,
    missing: _title.text.trim().isEmpty
        ? EditorGap('Betreff', focus: _titleFocus)
        : _body.text.trim().isEmpty
        ? EditorGap('Nachricht', focus: _bodyFocus)
        : !_to.chosen
        ? EditorGap('Empfänger', field: _audienceKey)
        : null,
    problem: _linkError != null
        ? EditorGap('Der Link ist nicht vollständig.', field: _linkKey)
        : _to.chosen && !_to.everyone && reach == 0
        ? EditorGap('Erreicht zurzeit niemanden.', field: _audienceKey)
        : null,
    error: _error != null && _failedState == _state ? _error : null,
  );

  /// Unsaved input; text taken over from elsewhere still exists there.
  bool get _dirty =>
      _title.text != widget.initialTitle ||
      _body.text != widget.initialBody ||
      _link.text.isNotEmpty ||
      _linkLabel.text.isNotEmpty ||
      _selectedForm != null ||
      !_to.everyone;

  bool get _withPush => _push && widget.controller.pushConfigured;

  /// Everyone gets a push right away, so the reach is confirmed first.
  Future<bool> _confirmPush() {
    final count = _to.members(widget.controller).length;
    return confirmAction(
      context,
      title: count == 1
          ? 'Mitteilung an 1 Person veröffentlichen?'
          : 'Mitteilung an $count Personen veröffentlichen?',
      message: count == 1
          ? 'Die Person erhält zusätzlich einen Push.'
          : 'Alle erhalten zusätzlich einen Push.',
      confirmLabel: 'Veröffentlichen',
    );
  }

  Future<void> _send() async {
    if (_withPush && !await _confirmPush()) return;
    if (!mounted) return;
    final state = _state;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final body = <String, dynamic>{
        'action': 'message.send',
        'title': _title.text,
        'body': _body.text,
        'link': _link.text.trim(),
        'linkLabel': _linkLabel.text.trim(),
        ..._to.toJson(),
        'push': _withPush,
        if (_selectedForm != null) ...{
          'formId': _selectedForm!['id'],
          'formVersion': _selectedForm!['version'],
        },
      };
      // Freeze the selected template only after the server accepts its version.
      // Do not queue a publication that may later use an outdated form.
      final ActionResult result;
      if (_selectedForm != null) {
        final encoded = jsonEncode(body);
        if (_publicationBody != encoded) {
          _publicationBody = encoded;
          final random = Random.secure();
          _publicationKey = List.generate(
            16,
            (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
          ).join();
        }
        final data = await widget.controller.remote(
          '/actions',
          method: 'POST',
          body: body,
          idempotencyKey: _publicationKey,
        );
        result = ActionResult(ActionOutcome.synced, data);
        await widget.controller.refresh();
      } else {
        result = await widget.controller.performActionWithResult(body);
      }
      if (mounted) {
        final recipients = result.data?['recipients'];
        showDone(
          context,
          outcomeText(
            result.outcome,
            done: recipients is num
                ? recipients == 1
                      ? 'An 1 Person veröffentlicht.'
                      : 'An ${recipients.toInt()} Personen veröffentlicht.'
                : 'Mitteilung veröffentlicht.',
            queued: 'Mitteilung zur Übertragung vorgemerkt.',
          ),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      _error = userMessage(e);
      _failedState = state;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _chooseForm() async {
    final selected = await openPage<JsonMap>(
      context,
      FormsAdminScreen(controller: widget.controller, selectMode: true),
    );
    if (mounted && selected != null) setState(() => _selectedForm = selected);
  }

  List<Widget> _fields(BuildContext context) => [
    EditorFields(
      children: [
        TextField(
          controller: _title,
          focusNode: _titleFocus,
          decoration: const InputDecoration(label: RequiredLabel('Betreff')),
          maxLength: 250,
          buildCounter: nearLimitCounter,
          textCapitalization: TextCapitalization.sentences,
        ),
        TextField(
          controller: _body,
          focusNode: _bodyFocus,
          decoration: const InputDecoration(
            label: RequiredLabel('Nachricht'),
            alignLabelWithHint: true,
          ),
          minLines: 5,
          maxLines: 18,
          maxLength: 10000,
          buildCounter: nearLimitCounter,
          textCapitalization: TextCapitalization.sentences,
        ),
      ],
    ),
    EditorFields(
      key: _audienceKey,
      title: 'Empfänger',
      children: [
        AudienceField(
          controller: widget.controller,
          value: _to,
          enabled: !_busy,
          onChanged: (value) => setState(() => _to = value),
        ),
      ],
    ),
    // Its rows show what is typed into them.
    ListenableBuilder(
      listenable: _link,
      builder: (context, _) => _details(context),
    ),
  ];

  Widget _details(BuildContext context) {
    final c = widget.controller;
    final link = _link.text.trim();
    return EditorDetails(
      children: [
        EditorDetail(
          icon: Icons.notifications_active_outlined,
          title: 'Push',
          value: () => !c.pushConfigured
              ? 'Noch nicht eingerichtet'
              : _push
              ? 'An, alle Empfänger werden benachrichtigt'
              : 'Aus',
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _withPush,
            onChanged: c.pushConfigured && !_busy
                ? (v) => setState(() => _push = v)
                : null,
            title: const Text('Auch als Push benachrichtigen'),
            subtitle: Text(
              c.pushConfigured
                  ? 'Die Mitteilung bleibt zusätzlich im Reiter „Post“ zum Nachlesen.'
                  : 'Push ist noch nicht eingerichtet.',
            ),
          ),
        ),
        EditorDetail(
          key: _linkKey,
          icon: Icons.link,
          title: 'Link',
          value: () => excerpt(link, empty: 'Keiner'),
          invalid: _linkError != null,
          child: Column(
            children: [
              TextField(
                controller: _link,
                decoration: InputDecoration(
                  labelText: 'Link',
                  hintText: 'https://…',
                  errorText: _linkError,
                  errorMaxLines: 3,
                ),
                keyboardType: TextInputType.url,
                autocorrect: false,
                maxLength: 2000,
                buildCounter: nearLimitCounter,
              ),
              if (link.isNotEmpty) ...[
                const SizedBox(height: StageSpace.m),
                TextField(
                  controller: _linkLabel,
                  decoration: const InputDecoration(
                    labelText: 'Beschriftung des Links',
                    hintText: 'z. B. Zum Anmeldeformular',
                  ),
                  maxLength: 80,
                  buildCounter: nearLimitCounter,
                  textCapitalization: TextCapitalization.sentences,
                ),
              ],
            ],
          ),
        ),
        // Last, as only some servers have it.
        if (!c.isDemo && c.supports('forms'))
          EditorDetail(
            icon: Icons.description_outlined,
            title: 'Formular',
            value: () => _selectedForm == null
                ? 'Keins'
                : textValue(_selectedForm!['title']),
            child: _selectedForm == null
                ? Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _chooseForm,
                      icon: const Icon(Icons.note_add_outlined),
                      label: const Text('Formular auswählen'),
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Direkt in der App ausfüllen und abgeben. Mit Formular '
                        'wird die Mitteilung mit Verbindung veröffentlicht.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: StageSpace.s),
                      Wrap(
                        spacing: StageSpace.s,
                        children: [
                          OutlinedButton(
                            onPressed: _busy ? null : _chooseForm,
                            child: const Text('Anderes Formular'),
                          ),
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => setState(() => _selectedForm = null),
                            child: const Text('Formular entfernen'),
                          ),
                        ],
                      ),
                    ],
                  ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final reach = _to.chosen ? _to.members(widget.controller).length : 0;
    return EditorPage(
      controller: widget.controller,
      title: 'Mitteilung schreiben',
      listenable: _typed,
      status: () => _status(reach),
      // The button that sends says how many people get it.
      saveLabel: reach == 0
          ? 'Mitteilung veröffentlichen'
          : 'An ${Fmt.count(reach, 'Person', 'Personen')} senden',
      onSave: _send,
      children: _fields,
    );
  }
}

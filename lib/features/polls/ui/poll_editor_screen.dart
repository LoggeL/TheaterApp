import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/one_line_segmented_button.dart';

class PollEditorScreen extends StatefulWidget {
  const PollEditorScreen({super.key, required this.controller, this.poll});
  final AppController controller;
  final Poll? poll;
  @override
  State<PollEditorScreen> createState() => _PollEditorScreenState();
}

/// One answer in the editor.
class _Answer {
  _Answer([this.original])
    : text = TextEditingController(text: original?.label);

  /// The saved answer this one edits; null for a new one.
  final PollOption? original;
  final TextEditingController text;
  final focus = FocusNode();
  bool get empty => text.text.trim().isEmpty;

  void dispose() {
    text.dispose();
    focus.dispose();
  }
}

class _PollEditorScreenState extends State<PollEditorScreen> {
  late final TextEditingController _title, _description;
  final _titleFocus = FocusNode();
  late final List<_Answer> _answers;

  /// Counts up while something is typed; the answers come and go.
  final _typed = ValueNotifier(0);
  void _onTyped() => _typed.value++;

  final _audienceKey = GlobalKey(), _closesKey = GlobalKey();
  DateTime? _closes;
  late bool _anonymous;
  late bool _allowMultiple;

  /// Who may vote. The poll stores three lists; all of them empty mean
  /// everyone, so a selection without anybody is never saved.
  late Recipients _to;
  bool _busy = false;

  /// Announce a new poll by push (servers with `pollPush`).
  bool _push = true;

  /// Why the last attempt to save failed, and what it tried to save: the
  /// message goes once something changed.
  String? _error;
  List<Object?>? _failedState;

  bool get _canPush =>
      widget.poll == null &&
      widget.controller.supports('pollPush') &&
      widget.controller.pushConfigured;
  bool get _withPush => _canPush && _push && _to.chosen;
  bool get _fixed => (widget.poll?.totalVotes ?? 0) > 0;
  bool get _supportsPollEdits => widget.controller.supports('pollMultiSelect');
  bool get _canEditAnswers => _supportsPollEdits || !_fixed;

  @override
  void initState() {
    super.initState();
    final poll = widget.poll;
    _title = TextEditingController(text: poll?.title)..addListener(_onTyped);
    _description = TextEditingController(text: poll?.description)
      ..addListener(_onTyped);
    _answers = poll == null
        ? [_answer(), _answer()]
        : [for (final option in poll.options) _answer(option)];
    _closes = poll?.closesAt?.toLocal();
    _anonymous = poll?.anonymous ?? true;
    _allowMultiple = poll?.allowMultiple ?? false;
    _to = Recipients.fromIds(
      poll?.roleIds ?? const [],
      poll?.personIds ?? const [],
      poll?.productionIds ?? const [],
    );
    _initial = _state;
  }

  _Answer _answer([PollOption? original]) =>
      _Answer(original)..text.addListener(_onTyped);

  /// Everything that can be edited, to detect unsaved changes.
  List<Object?> get _state => [
    _title.text,
    _description.text,
    _anonymous,
    _allowMultiple,
    _closes,
    _to.everyone,
    if (!_to.everyone) ...[
      (_to.roleIds.toList()..sort()).join(','),
      (_to.personIds.toList()..sort()).join(','),
      (_to.productionIds.toList()..sort()).join(','),
    ],
    for (final a in _answers) ...[a.original?.id, a.text.text],
  ];
  late final List<Object?> _initial;

  JsonMap _payload() => {
    'title': _title.text,
    'description': _description.text,
    'anonymous': _anonymous,
    'roleIds': [if (!_to.everyone) ..._to.roleIds],
    'personIds': [if (!_to.everyone) ..._to.personIds],
    'productionIds': [if (!_to.everyone) ..._to.productionIds],
    if (_supportsPollEdits) 'allowMultiple': _allowMultiple,
    'options': [
      for (final a in _answers) {'id': ?a.original?.id, 'label': a.text.text},
    ],
    'closesAt': _closes?.toUtc().toIso8601String(),
  };

  /// A new deadline has to lie ahead; that of a poll already over may stay.
  bool get _closesInPast =>
      _closes != null &&
      !_closes!.isAfter(DateTime.now()) &&
      widget.poll?.closesAt?.isAtSameMomentAs(_closes!) != true;

  EditorGap? _missing() {
    if (_title.text.trim().isEmpty) {
      return EditorGap('Frage', focus: _titleFocus);
    }
    for (final (i, answer) in _answers.indexed) {
      if (answer.empty) {
        return EditorGap('Antwort ${i + 1}', focus: answer.focus);
      }
    }
    return _to.chosen ? null : EditorGap('Teilnehmende', field: _audienceKey);
  }

  EditorStatus _status() {
    final state = _state;
    return EditorStatus(
      dirty: !_busy && !listEquals(state, _initial),
      isNew: widget.poll == null,
      saving: _busy,
      missing: _missing(),
      problem: _closesInPast
          ? EditorGap(
              'Die Frist muss in der Zukunft liegen.',
              field: _closesKey,
            )
          : null,
      error: listEquals(state, _failedState) ? _error : null,
    );
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _titleFocus.dispose();
    for (final a in _answers) {
      a.dispose();
    }
    _typed.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    // Time may have passed since the button was drawn.
    if (_closesInPast) {
      setState(() {});
      return;
    }
    final state = _state;
    setState(() {
      _busy = true;
      _error = null;
    });
    final push = _withPush;
    try {
      final result = await widget.controller.performActionWithResult({
        'action': 'poll.save',
        'id': widget.poll?.id,
        'version': widget.poll?.version,
        ..._payload(),
        if (push) 'push': true,
      });
      if (mounted) {
        final notified = result.data?['pushQueued'];
        showDone(
          context,
          outcomeText(
            result.outcome,
            done: !push
                ? 'Abstimmung gespeichert'
                : notified == false
                ? 'Abstimmung gespeichert – ohne Push'
                : 'Abstimmung gespeichert, Benachrichtigung wird verschickt.',
            queued: push
                ? 'Abstimmung vorgemerkt, Benachrichtigung folgt nach der Übertragung.'
                : 'Abstimmung vorgemerkt – wird bei Verbindung gesendet',
          ),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      _error = userMessage(e);
      _failedState = state;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _addAnswer() {
    final answer = _answer();
    setState(() => _answers.add(answer));
    // Typing goes on in the new field.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) answer.focus.requestFocus();
    });
  }

  void _removeAnswer(_Answer answer) {
    setState(() => _answers.remove(answer));
    WidgetsBinding.instance.addPostFrameCallback((_) => answer.dispose());
  }

  void _setCloses(bool enabled) {
    final now = DateTime.now();
    setState(
      () => _closes = enabled
          ? DateTime(now.year, now.month, now.day + 7, 20)
          : null,
    );
  }

  Future<void> _pickCloseDay() async {
    final now = DateTime.now(), closes = _closes!;
    final day = await showDatePicker(
      context: context,
      initialDate: closes.isAfter(now)
          ? closes
          : now.add(const Duration(days: 7)),
      firstDate: now,
      lastDate: DateTime(2100),
    );
    if (day == null || !mounted) return;
    setState(
      () => _closes = DateTime(
        day.year,
        day.month,
        day.day,
        closes.hour,
        closes.minute,
      ),
    );
  }

  Future<void> _pickCloseTime() async {
    final closes = _closes!;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(closes),
    );
    if (time == null || !mounted) return;
    setState(
      () => _closes = DateTime(
        closes.year,
        closes.month,
        closes.day,
        time.hour,
        time.minute,
      ),
    );
  }

  Widget _answerField(int i) {
    final answer = _answers[i];
    final removable =
        _canEditAnswers &&
        _answers.length > 2 &&
        (answer.original?.votes ?? 0) == 0;
    return Row(
      key: ObjectKey(answer),
      children: [
        Expanded(
          child: TextField(
            controller: answer.text,
            focusNode: answer.focus,
            enabled: _canEditAnswers && !_busy,
            maxLength: 200,
            buildCounter: nearLimitCounter,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              label: RequiredLabel('Antwort ${i + 1}'),
            ),
          ),
        ),
        if (removable)
          IconButton(
            tooltip: 'Antwort entfernen',
            onPressed: _busy ? null : () => _removeAnswer(answer),
            icon: const Icon(Icons.close),
          ),
      ],
    );
  }

  List<Widget> _fields(BuildContext context) {
    final note = Theme.of(context).textTheme.bodySmall;
    return [
      EditorFields(
        children: [
          TextField(
            controller: _title,
            focusNode: _titleFocus,
            maxLength: 250,
            buildCounter: nearLimitCounter,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(label: RequiredLabel('Frage')),
          ),
        ],
      ),
      EditorFields(
        title: 'Antworten',
        children: [
          if (_fixed)
            Text(
              _supportsPollEdits
                  ? 'Beim Umbenennen bleiben die Stimmen bei der Antwort. '
                        'Entfernen kannst du Antworten ohne Stimmen.'
                  : 'Die Antworten bleiben nach der ersten Stimme erhalten.',
              style: note,
            ),
          for (var i = 0; i < _answers.length; i++) _answerField(i),
          if (_canEditAnswers && _answers.length < 12)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: _busy ? null : _addAnswer,
                icon: const Icon(Icons.add),
                label: const Text('Antwort hinzufügen'),
              ),
            ),
        ],
      ),
      EditorFields(
        key: _audienceKey,
        title: 'Wer darf abstimmen?',
        children: [
          AudienceField(
            controller: widget.controller,
            value: _to,
            pickerTitle: 'Teilnehmende',
            enabled: !_busy,
            onChanged: (value) => setState(() => _to = value),
          ),
        ],
      ),
      // Its rows show what is typed into them.
      ListenableBuilder(
        listenable: _description,
        builder: (context, _) => _details(note),
      ),
    ];
  }

  EditorDetails _details(TextStyle? note) {
    final several = widget.poll?.hasMultipleAnswersPerPerson == true;
    final closes = _closes;
    return EditorDetails(
      children: [
        EditorDetail(
          icon: Icons.notes,
          title: 'Beschreibung',
          value: () => excerpt(_description.text),
          open: _description.text.isNotEmpty,
          child: TextField(
            controller: _description,
            minLines: 2,
            maxLines: 6,
            maxLength: 3000,
            buildCounter: nearLimitCounter,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Beschreibung',
              alignLabelWithHint: true,
            ),
          ),
        ),
        EditorDetail(
          icon: Icons.how_to_vote_outlined,
          title: 'Abstimmungsart',
          value: () => [
            _anonymous ? 'Anonym' : 'Namentlich',
            _allowMultiple ? 'mehrere Antworten' : 'eine Antwort',
          ].join(' · '),
          open: !_anonymous || _allowMultiple,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OneLineSegmentedButton<bool>(
                segments: const [
                  ButtonSegment(
                    value: true,
                    label: Text('Anonym'),
                    icon: Icon(Icons.visibility_off_outlined),
                  ),
                  ButtonSegment(
                    value: false,
                    label: Text('Namentlich'),
                    icon: Icon(Icons.people_outline),
                  ),
                ],
                selected: {_anonymous},
                onSelectionChanged: _fixed || _busy
                    ? null
                    : (selection) =>
                          setState(() => _anonymous = selection.single),
              ),
              const SizedBox(height: StageSpace.s),
              Text(
                [
                  _anonymous
                      ? 'Nur die Stimmenzahlen werden angezeigt.'
                      : 'Alle Mitglieder sehen die Namen bei der gewählten Antwort.',
                  if (_fixed)
                    'Die Abstimmungsart bleibt nach der ersten Stimme erhalten.',
                ].join(' '),
                style: note,
              ),
              if (_supportsPollEdits)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Mehrere Antworten erlauben'),
                  subtitle: several
                      ? const Text(
                          'Es hat bereits jemand mehrere Antworten gewählt.',
                        )
                      : null,
                  value: _allowMultiple,
                  onChanged: _busy || several
                      ? null
                      : (enabled) => setState(() => _allowMultiple = enabled),
                ),
            ],
          ),
        ),
        EditorDetail(
          key: _closesKey,
          icon: Icons.schedule,
          title: 'Frist',
          value: () => closes == null
              ? 'Ohne Frist'
              : 'Bis ${Fmt.dayMonthYear.format(closes)}, ${Fmt.time(closes)}',
          open: closes != null,
          invalid: _closesInPast,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Frist festlegen'),
                value: closes != null,
                onChanged: _busy ? null : _setCloses,
              ),
              if (closes != null)
                Wrap(
                  spacing: StageSpace.s,
                  runSpacing: StageSpace.s,
                  children: [
                    OutlinedButton.icon(
                      key: const ValueKey('poll-closes-day'),
                      onPressed: _busy ? null : _pickCloseDay,
                      icon: const Icon(Icons.calendar_month),
                      label: Text(Fmt.weekdayDateYear.format(closes)),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('poll-closes-time'),
                      onPressed: _busy ? null : _pickCloseTime,
                      icon: const Icon(Icons.schedule),
                      label: Text('${Fmt.time(closes)} Uhr'),
                    ),
                  ],
                ),
            ],
          ),
        ),
        if (_canPush)
          EditorDetail(
            icon: Icons.notifications_active_outlined,
            title: 'Push',
            value: () => !_push
                ? 'Aus'
                : !_to.chosen
                ? 'An'
                : 'An, ${Fmt.count(_to.members(widget.controller).length, 'Person', 'Personen')}',
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Per Push informieren'),
              subtitle: const Text(
                'Alle, die abstimmen dürfen, bekommen eine Benachrichtigung.',
              ),
              value: _push,
              onChanged: _busy ? null : (v) => setState(() => _push = v),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => EditorPage(
    controller: widget.controller,
    title: widget.poll == null
        ? 'Abstimmung erstellen'
        : 'Abstimmung bearbeiten',
    listenable: _typed,
    status: _status,
    saveLabel: 'Speichern',
    informs: () => _withPush ? _to.members(widget.controller).length : 0,
    onSave: _save,
    children: _fields,
  );
}

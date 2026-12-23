import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../core/identity.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../events/admin/editor_parts.dart';
import 'message_composer_screen.dart';
import 'messages_screen.dart';

/// What the server knows about sending pushes.
class _Dispatch {
  _Dispatch(JsonMap data)
    : configured = data['configured'] == true,
      devices = jsonList(data['devices']).length,
      jobs = jsonList(data['jobs']).map(jsonMap).toList()
        ..sort(
          (a, b) =>
              textValue(b['createdAt']).compareTo(textValue(a['createdAt'])),
        );
  final bool configured;
  final int devices;

  /// What was sent, the latest first.
  final List<JsonMap> jobs;
}

class PushAdminScreen extends StatefulWidget {
  const PushAdminScreen({super.key, required this.controller});
  final AppController controller;
  @override
  State<PushAdminScreen> createState() => _PushAdminScreenState();
}

class _PushAdminScreenState extends State<PushAdminScreen> {
  late Future<_Dispatch> _data;
  final _title = TextEditingController(), _body = TextEditingController();
  late final _typed = Listenable.merge([_title, _body]);
  final _titleFocus = FocusNode(), _bodyFocus = FocusNode();
  final _audienceKey = GlobalKey();
  Recipients _to = const Recipients();
  bool _busy = false;

  /// How many of the pushes sent before are listed.
  static const _jobPage = 10;
  int _shownJobs = _jobPage;

  /// Why the last attempt failed, and what it tried to send: the message
  /// goes once something changed.
  String? _error, _failedState;
  @override
  void initState() {
    super.initState();
    _data = _load();
  }

  Future<_Dispatch> _load() =>
      widget.controller.remote('/admin/push').then(_Dispatch.new);

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _titleFocus.dispose();
    _bodyFocus.dispose();
    super.dispose();
  }

  void _reload() => setState(() {
    _data = _load();
  });

  String get _state => '${_title.text}\n${_body.text}\n${_to.toJson()}';

  /// What still keeps the push from being sent; [reach] is how many people
  /// get it.
  EditorStatus _status(int reach) => EditorStatus(
    dirty: _dirty && !_busy,
    isNew: true,
    saving: _busy,
    sends: true,
    missing: _title.text.trim().isEmpty
        ? EditorGap('Titel', focus: _titleFocus)
        : _body.text.trim().isEmpty
        ? EditorGap('Text', focus: _bodyFocus)
        : !_to.chosen
        ? EditorGap('Empfänger', field: _audienceKey)
        : null,
    problem: _to.chosen && !_to.everyone && reach == 0
        ? EditorGap('Erreicht zurzeit niemanden.', field: _audienceKey)
        : null,
    error: _error != null && _failedState == _state ? _error : null,
  );

  bool get _dirty =>
      _title.text.trim().isNotEmpty || _body.text.trim().isNotEmpty;

  void _clear() {
    _title.clear();
    _body.clear();
    _to = const Recipients();
  }

  /// Continues the draft as a message; once it is published, the push
  /// draft is no longer needed.
  Future<void> _writeMessage() async {
    final published = await openPage<bool>(
      context,
      MessageComposerScreen(
        controller: widget.controller,
        initialTitle: _title.text.trim(),
        initialBody: _body.text.trim(),
      ),
    );
    if (published == true && mounted) setState(_clear);
  }

  Future<void> _send() async {
    final count = _to.members(widget.controller).length;
    final confirmed = await confirmAction(
      context,
      title: count == 1
          ? 'Push an 1 Person senden?'
          : 'Push an $count Personen senden?',
      message: '„${_title.text.trim()}“\n${_body.text.trim()}',
      confirmLabel: 'Senden',
      scrollable: true,
    );
    if (!confirmed || !mounted) return;
    final state = _state;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final outcome = await widget.controller.performAction({
        'action': 'push.send',
        'title': _title.text,
        'body': _body.text,
        ..._to.toJson(),
      });
      if (!mounted) return;
      showDone(
        context,
        outcomeText(
          outcome,
          done:
              'Push an $count ${count == 1 ? 'Person' : 'Personen'} wird versendet.',
          queued: 'Push zur Übertragung vorgemerkt.',
        ),
      );
      _clear();
      _reload();
    } catch (e) {
      _error = userMessage(e);
      _failedState = state;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _test() async {
    try {
      await widget.controller.performAction({'action': 'push.test'});
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Testbenachrichtigung für deine Geräte vorgemerkt.'),
          ),
        );
      }
    } catch (e) {
      if (mounted) showProblem(context, e);
    }
  }

  List<Widget> _fields(BuildContext context) => [
    EditorFields(
      children: [
        TextField(
          controller: _title,
          focusNode: _titleFocus,
          decoration: const InputDecoration(label: RequiredLabel('Titel')),
          maxLength: 120,
          buildCounter: nearLimitCounter,
          textCapitalization: TextCapitalization.sentences,
        ),
        TextField(
          controller: _body,
          focusNode: _bodyFocus,
          decoration: const InputDecoration(
            label: RequiredLabel('Text'),
            alignLabelWithHint: true,
          ),
          minLines: 2,
          maxLines: 5,
          maxLength: 500,
          buildCounter: nearLimitCounter,
          textCapitalization: TextCapitalization.sentences,
        ),
        ListenableBuilder(
          listenable: _typed,
          builder: (context, _) =>
              _PushPreview(title: _title.text, body: _body.text),
        ),
        NoticeBar(
          'Lieber Mitteilung schreiben',
          detail:
              'Ein Push wird nicht gespeichert. Was man nachlesen können '
              'soll, gehört in eine Mitteilung.',
          icon: Icons.edit_outlined,
          tone: NoticeTone.neutral,
          onTap: _busy ? null : _writeMessage,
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
  ];

  /// The devices and what was sent before.
  List<Widget> _dispatch(BuildContext context) => [
    FutureBuilder<_Dispatch>(
      future: _data,
      builder: (context, snapshot) {
        final data = snapshot.data;
        final waiting = snapshot.connectionState == ConnectionState.waiting;
        final failed = !waiting && snapshot.hasError;
        String value(String Function(_Dispatch) text) => failed
            ? 'Nicht geladen'
            : data == null
            ? 'Wird geladen …'
            : text(data);
        Widget content(Widget Function(_Dispatch) build) => failed
            ? LoadError(
                title: 'Versandstatus nicht geladen',
                message: identityError(snapshot.error!),
                onRetry: _reload,
              )
            : data == null
            ? const LoadingRows(count: 1, leading: false)
            : build(data);
        return EditorDetails(
          title: 'Versand',
          children: [
            EditorDetail(
              icon: Icons.phonelink_ring_outlined,
              title: 'Geräte',
              value: () => value((d) => '${d.devices} registrierte Geräte'),
              child: content(_devices),
            ),
            EditorDetail(
              icon: Icons.history,
              title: 'Letzte Sendungen',
              value: () => value(
                (d) => switch (d.jobs.firstOrNull) {
                  null => 'Noch nichts gesendet',
                  final job => 'Zuletzt: ${excerpt(textValue(job['title']))}',
                },
              ),
              child: content(_history),
            ),
          ],
        );
      },
    ),
  ];

  Widget _devices(_Dispatch data) => Wrap(
    spacing: StageSpace.l,
    runSpacing: StageSpace.s,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      StatePill(
        data.configured ? 'Versand eingerichtet' : 'Einrichtung ausstehend',
        color: data.configured ? StageTheme.green : StageTheme.orange,
      ),
      TextButton.icon(
        onPressed: data.configured ? _test : null,
        icon: const Icon(Icons.notifications_active_outlined),
        label: const Text('Test an meine Geräte'),
      ),
    ],
  );

  Widget _history(_Dispatch data) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (data.jobs.isEmpty)
        const EmptyRow('Versendete Pushes erscheinen hier.'),
      for (final job in data.jobs.take(_shownJobs))
        _JobRow(controller: widget.controller, job: job),
      if (data.jobs.length > _shownJobs)
        TextButton(
          onPressed: () => setState(() => _shownJobs += _jobPage),
          child: const Text('Mehr anzeigen'),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final actions = [
      IconButton(
        tooltip: 'Aktualisieren',
        onPressed: _reload,
        icon: const Icon(Icons.refresh),
      ),
    ];
    if (!c.pushConfigured) {
      return AdminPage(
        controller: c,
        title: 'Push senden',
        actions: actions,
        children: (context) => [
          const EmptyState(
            icon: Icons.notifications_off_outlined,
            title: 'Push ist noch nicht eingerichtet',
            message:
                'Sobald der Versand eingerichtet ist, kannst du hier Pushes '
                'senden.',
          ),
          ..._dispatch(context),
        ],
      );
    }
    final reach = _to.chosen ? _to.members(c).length : 0;
    return EditorPage(
      controller: c,
      title: 'Push senden',
      actions: actions,
      listenable: _typed,
      status: () => _status(reach),
      // The button that sends says how many people get it.
      saveLabel: reach == 0
          ? 'Push senden'
          : 'An ${Fmt.count(reach, 'Person', 'Personen')} senden',
      onSave: _send,
      aside: _dispatch,
      children: _fields,
    );
  }
}

/// How the push roughly looks on a phone's lock screen.
class _PushPreview extends StatelessWidget {
  const _PushPreview({required this.title, required this.body});
  final String title, body;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: StageRadius.sheetAll,
      ),
      child: Padding(
        padding: const EdgeInsets.all(StageSpace.l),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Image.asset(
              'assets/brand/kolpingtheater-ramsen.png',
              width: 34,
              height: 34,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) =>
                  const Icon(Icons.theater_comedy, size: 34),
            ),
            const SizedBox(width: StageSpace.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Vorschau · Theater-App · jetzt',
                    style: theme.textTheme.labelSmall,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    title.trim().isEmpty ? 'Titel' : title.trim(),
                    style: theme.textTheme.titleSmall,
                  ),
                  Text(
                    body.trim().isEmpty
                        ? 'Text der Benachrichtigung'
                        : body.trim(),
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _JobRow extends StatelessWidget {
  const _JobRow({required this.controller, required this.job});
  final AppController controller;
  final JsonMap job;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, color, status) = switch (job['status']) {
      'accepted_by_provider' => (
        Icons.check_circle_outline,
        StageTheme.green,
        'Zugestellt an Versanddienst',
      ),
      'no_devices' => (
        Icons.phonelink_off,
        scheme.outline,
        'Kein registriertes Gerät',
      ),
      'failed' => (Icons.error_outline, scheme.error, 'Versand fehlgeschlagen'),
      _ => (Icons.schedule, StageTheme.orange, 'Wartet auf Versand'),
    };
    final date = dateValue(job['createdAt']);
    final recipients = jsonList(job['recipientPersonIds']).length;
    final accepted = intValue(job['accepted']);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: StageSpace.s),
      child: MergeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              icon,
              size: 20,
              color: StageTheme.accentText(color, Theme.of(context).brightness),
            ),
            const SizedBox(width: StageSpace.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(textValue(job['title']), style: StageText.row),
                  Text(
                    [
                      if (date != null) messageTime(date, controller.now),
                      if (job['manual'] == true) 'Eigener Push',
                      status,
                      if (recipients > 0)
                        'an ${Fmt.count(recipients, 'Person', 'Personen')}',
                      if (accepted > 0) Fmt.count(accepted, 'Gerät', 'Geräte'),
                    ].join(' · '),
                    style: StageText.note.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

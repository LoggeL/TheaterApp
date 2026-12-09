import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/json.dart';

/// Notices of the server (`serverNotices`): a small dialog whose text and
/// time only the server decides (`GET /notices`). Each person sees a notice
/// until they confirm it (`PUT /notices/seen`); then it never comes again,
/// on no device. The app knows no content, so a new notice needs no new
/// app version.

/// One notice as the server sends it.
class ServerNotice {
  const ServerNotice({
    required this.id,
    required this.title,
    required this.points,
    this.button,
  });

  final String id, title;

  /// Short paragraphs, shown in order.
  final List<String> points;

  /// The label of the confirming button; null: "Verstanden".
  final String? button;

  /// Null for an entry without id or title.
  static ServerNotice? fromJson(Object? raw) {
    final json = jsonMap(raw);
    final id = textValue(json['id']).trim(), title = textValue(json['title']);
    if (id.isEmpty || title.trim().isEmpty) return null;
    final button = textValue(json['button']).trim();
    return ServerNotice(
      id: id,
      title: title.trim(),
      points: [
        for (final p in jsonList(json['points']))
          if (textValue(p).trim() case final text when text.isNotEmpty) text,
      ],
      button: button.isEmpty ? null : button,
    );
  }
}

/// The caller's due notices not confirmed yet, oldest first.
Future<List<ServerNotice>> loadServerNotices(AppController controller) async {
  final data = await controller.remote('/notices');
  return [
    for (final raw in jsonList(data['notices'])) ?ServerNotice.fromJson(raw),
  ];
}

/// Confirms [id]: the server shows it to this person never again.
Future<void> confirmServerNotice(AppController controller, String id) =>
    controller.remote('/notices/seen', method: 'PUT', body: {'id': id});

/// Shows the server's notices over the signed-in shell: after the startup
/// dialogs, when the app comes back to the foreground and now and then
/// while it stays open. Never over a pushed page or another dialog; what is
/// not confirmed (offline, covered) comes again next time.
class ServerNoticeHost extends StatefulWidget {
  const ServerNoticeHost({
    super.key,
    required this.controller,
    required this.child,
    this.beforeCheck,
  });
  final AppController controller;
  final Widget child;
  final Future<void> Function()? beforeCheck;

  /// While the app stays open, it asks again after this pause.
  static const interval = Duration(minutes: 15);

  @override
  State<ServerNoticeHost> createState() => _ServerNoticeHostState();
}

class _ServerNoticeHostState extends State<ServerNoticeHost>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _ready = false, _checking = false;

  Object get _identity => (
    widget.controller.apiBaseUrl,
    widget.controller.user?.id,
    widget.controller.sessionEpoch,
  );
  bool get _foreground =>
      WidgetsBinding.instance.lifecycleState == null ||
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  bool get _eligible =>
      widget.controller.hasAccess &&
      !widget.controller.isDemo &&
      widget.controller.supports('serverNotices');
  bool get _canShow =>
      mounted && _foreground && (ModalRoute.of(context)?.isCurrent ?? false);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await widget.beforeCheck?.call();
      if (!mounted) return;
      _ready = true;
      unawaited(_check());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _timer?.cancel();
    if (state == AppLifecycleState.resumed) unawaited(_check());
  }

  void _schedule() {
    _timer?.cancel();
    if (!mounted || !_foreground) return;
    _timer = Timer(ServerNoticeHost.interval, () => unawaited(_check()));
  }

  Future<void> _check() async {
    if (!_ready || _checking || !mounted) return;
    _checking = true;
    final identity = _identity;
    bool current() => mounted && identity == _identity && _eligible;
    try {
      if (!_eligible || !_canShow) return;
      final notices = await loadServerNotices(widget.controller);
      for (final notice in notices) {
        if (!mounted || !current() || !_canShow) break;
        final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => ServerNoticeDialog(
            notice: notice,
            confirm: () async {
              if (!current()) {
                throw StateError('Die Sitzung hat sich geändert.');
              }
              await confirmServerNotice(widget.controller, notice.id);
            },
          ),
        );
        if (confirmed != true || !current()) break;
      }
    } catch (_) {
      // Offline or an older server: the notice waits for the next check.
    } finally {
      _checking = false;
      _schedule();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The compact dialog of one notice: title, its paragraphs and one button
/// that confirms it. It closes only once the server has the confirmation.
class ServerNoticeDialog extends StatefulWidget {
  const ServerNoticeDialog({
    super.key,
    required this.notice,
    required this.confirm,
  });
  final ServerNotice notice;
  final Future<void> Function() confirm;

  @override
  State<ServerNoticeDialog> createState() => _ServerNoticeDialogState();
}

class _ServerNoticeDialogState extends State<ServerNoticeDialog> {
  bool _busy = false, _failed = false;

  Future<void> _confirm() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await widget.confirm();
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final notice = widget.notice;
    final theme = Theme.of(context);
    return PopScope(
      canPop: false,
      child: AlertDialog(
        key: const ValueKey('server-notice'),
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        title: Semantics(header: true, child: Text(notice.title)),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, point) in notice.points.indexed)
                Padding(
                  padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
                  child: Text(point, style: theme.textTheme.bodyMedium),
                ),
              if (_failed) ...[
                const SizedBox(height: 12),
                Text(
                  'Bestätigung nicht gespeichert. Bitte erneut versuchen.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          FilledButton(
            key: const ValueKey('server-notice-confirm'),
            onPressed: _busy ? null : _confirm,
            child: Text(
              _busy ? 'Wird gespeichert …' : notice.button ?? 'Verstanden',
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows a server-driven [notice] in read-only info mode (for re-reading
/// already-confirmed rules from within a feature, without re-sending
/// `PUT /notices/seen`).
Future<void> showServerNoticeReadOnly(
  BuildContext context,
  ServerNotice notice,
) => showDialog<void>(
  context: context,
  builder: (dialogContext) {
    final theme = Theme.of(dialogContext);
    return AlertDialog(
      key: const ValueKey('server-notice-readonly'),
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      title: Semantics(header: true, child: Text(notice.title)),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, point) in notice.points.indexed)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
                child: Text(point, style: theme.textTheme.bodyMedium),
              ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          key: const ValueKey('server-notice-readonly-close'),
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(notice.button ?? 'Verstanden'),
        ),
      ],
    );
  },
);

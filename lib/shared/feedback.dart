import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_controller.dart';
import '../core/controller/pending_action.dart';
import '../core/identity.dart';

/// A readable German message for an error shown to the member. A plain
/// [String] is already such a message and is shown unchanged.
String userMessage(Object error) =>
    error is String ? error : identityError(error);

void showProblem(BuildContext context, Object error) => ScaffoldMessenger.of(
  context,
).showSnackBar(SnackBar(content: Text(userMessage(error))));

/// Runs [action] and reports the result in a SnackBar: [message] on success,
/// or [queuedMessage] when the action completed with [ActionOutcome.queued]
/// (the change waits for a connection). Errors show a readable German text.
Future<void> runAction<T>(
  BuildContext context,
  Future<T> Function() action, {
  String? message,
  String? queuedMessage,
}) async {
  try {
    // Commands like `respond` complete with an ActionOutcome.
    final Object? result = await action();
    final text = result is ActionOutcome && queuedMessage != null
        ? outcomeText(
            result,
            done: message ?? queuedMessage,
            queued: queuedMessage,
          )
        : message;
    if (context.mounted && text != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(userMessage(e)),
          duration: const Duration(seconds: 6),
        ),
      );
    }
  }
}

/// The confirmation for a change: [done] once the server has it, [queued]
/// while it waits in the outbox for a connection.
String outcomeText(
  ActionOutcome outcome, {
  required String done,
  required String queued,
}) => switch (outcome) {
  ActionOutcome.synced => done,
  ActionOutcome.queued => queued,
};

/// Confirms a finished action, optionally with one follow-up action; for
/// that and for [forPage] see [showActionMessage].
void showDone(
  BuildContext context,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
  bool forPage = false,
}) {
  final messenger = ScaffoldMessenger.of(context);
  if (actionLabel == null || onAction == null) {
    messenger.showSnackBar(SnackBar(content: Text(message)));
  } else {
    showActionMessage(
      messenger,
      message,
      actionLabel: actionLabel,
      onAction: onAction,
      forPage: forPage,
    );
  }
}

/// Shows [message] with a button. It goes by itself, but not before one can
/// read it and decide; with a screen reader it waits to be closed.
///
/// Another page takes it away ([ActionMessageObserver]), at the earliest
/// after a moment to undo what was done on the way out. A button that only
/// helps on this page ([forPage]) leaves with it at once.
ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showActionMessage(
  ScaffoldMessengerState messenger,
  String message, {
  required String actionLabel,
  required VoidCallback onAction,
  bool forPage = false,
}) {
  final assisted = MediaQuery.accessibleNavigationOf(messenger.context);
  final shown = _ActionMessage(
    moment: Duration(seconds: assisted ? 20 : 5),
    forPage: forPage,
  );
  final bar = messenger.showSnackBar(
    SnackBar(
      content: _ActionMessageText(shown, message),
      duration: const Duration(seconds: 10),
      persist: assisted,
      showCloseIcon: assisted,
      action: SnackBarAction(label: actionLabel, onPressed: onAction),
    ),
  );
  shown.close = bar.close;
  bar.closed.then((_) => shown.close = null);
  return bar;
}

class _ActionMessage {
  _ActionMessage({required this.moment, required this.forPage});

  /// Those on the screen; others may still wait for their turn.
  static final _showing = <_ActionMessage>{};

  /// How long it stays in any case.
  final Duration moment;
  final bool forPage;
  VoidCallback? close;

  Timer? _timer;
  bool _left = false;

  /// Every page that is open shows it.
  int _places = 0;

  void appear() {
    if (_places++ > 0) return;
    _showing.add(this);
    _timer = Timer(moment, () {
      if (_left) close?.call();
    });
  }

  void disappear() {
    if (--_places > 0) return;
    _showing.remove(this);
    _timer?.cancel();
  }

  void leave() {
    _left = true;
    if (forPage || _timer?.isActive != true) close?.call();
  }

  static void leavePage() {
    for (final message in [..._showing]) {
      message.leave();
    }
  }
}

class _ActionMessageText extends StatefulWidget {
  const _ActionMessageText(this.message, this.text);
  final _ActionMessage message;
  final String text;
  @override
  State<_ActionMessageText> createState() => _ActionMessageTextState();
}

class _ActionMessageTextState extends State<_ActionMessageText> {
  @override
  void initState() {
    super.initState();
    widget.message.appear();
  }

  @override
  void dispose() {
    widget.message.disappear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(widget.text);
}

/// Takes the messages of [showActionMessage] away when another page opens or
/// this one closes. Dialogs and sheets are part of their page.
class ActionMessageObserver extends NavigatorObserver {
  /// The same for a page that is no route, such as another section.
  void pageChanged() => _ActionMessage.leavePage();

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute) pageChanged();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute) pageChanged();
  }
}

/// Asks the member to confirm [title]. Resolves to true only when the member
/// explicitly confirms. A [destructive] action gets an error-coloured button.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'Abbrechen',
  bool scrollable = false,
  bool destructive = false,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) {
      final scheme = Theme.of(context).colorScheme;
      return AlertDialog(
        scrollable: scrollable,
        title: Text(title),
        // A long message else takes the whole width of a desktop.
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Text(message),
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, false),
            child: Text(cancelLabel),
          ),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: scheme.error,
                    foregroundColor: scheme.onError,
                  )
                : null,
            onPressed: () => Navigator.pop(context, true),
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  return confirmed == true;
}

/// Asks before an action that cannot be undone. Resolves to true only when
/// the member explicitly confirms.
Future<bool> confirmDestructive(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'Abbrechen',
  bool scrollable = false,
}) => confirmAction(
  context,
  title: title,
  message: message,
  confirmLabel: confirmLabel,
  cancelLabel: cancelLabel,
  scrollable: scrollable,
  destructive: true,
);

/// Asks before unsaved input is thrown away.
Future<bool> confirmDiscardChanges(BuildContext context) => confirmDestructive(
  context,
  title: 'Änderungen verwerfen?',
  message: 'Deine ungespeicherten Änderungen gehen dabei verloren.',
  confirmLabel: 'Verwerfen',
  cancelLabel: 'Weiter bearbeiten',
);

/// The mounted guards that currently hold unsaved input.
final _dirtyGuards = <_DiscardGuardState>{};

List<_DiscardGuardState> _activeDirtyGuards(
  NavigatorState navigator, [
  RoutePredicate? until,
]) => [
  for (final guard in _dirtyGuards)
    if (guard.route case final route?
        when route.navigator == navigator &&
            route.isActive &&
            !route.isFirst &&
            (until == null || !until(route)))
      guard,
];

/// Whether a page above the first route of [navigator] holds unsaved input.
bool hasUnsavedChanges(NavigatorState navigator) =>
    _activeDirtyGuards(navigator).isNotEmpty;

/// Goes back to the first route of [navigator]. Pages with unsaved input ask
/// first; resolves to false (and stays put) when the member keeps editing.
///
/// [Navigator.popUntil] ignores [PopScope.canPop], so every jump to a
/// section start goes through here instead.
Future<bool> popToFirst(BuildContext context, NavigatorState navigator) =>
    popBackTo(context, navigator, (route) => route.isFirst);

/// Goes back on [navigator] until [until] holds for the top route (or the
/// first one is reached), asking first like [popToFirst].
Future<bool> popBackTo(
  BuildContext context,
  NavigatorState navigator,
  RoutePredicate until,
) async {
  final guards = _activeDirtyGuards(navigator, until);
  if (guards.isNotEmpty) {
    final guard =
        guards.where((g) => g.route?.isCurrent == true).lastOrNull ??
        guards.last;
    if (!await guard.confirm(context)) return false;
  }
  if (!navigator.mounted) return false;
  navigator.popUntil((route) => route.isFirst || until(route));
  return true;
}

/// Blocks leaving a page with unsaved input until the member confirms.
///
/// By default asks with [confirmDiscardChanges]; pass [confirm] for a custom
/// prompt (e.g. pausing and confirming before leaving an active game run).
class DiscardGuard extends StatefulWidget {
  const DiscardGuard({
    super.key,
    required this.dirty,
    required this.child,
    this.confirm,
  });
  final bool dirty;
  final Widget child;
  final Future<bool> Function(BuildContext context)? confirm;

  @override
  State<DiscardGuard> createState() => _DiscardGuardState();
}

class _DiscardGuardState extends State<DiscardGuard> {
  ModalRoute<Object?>? route;
  bool _confirming = false;

  Future<bool> confirm(BuildContext context) async {
    if (_confirming) return false;
    _confirming = true;
    try {
      return await (widget.confirm ?? confirmDiscardChanges)(context);
    } finally {
      _confirming = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    _dirtyGuards.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.dirty) {
      _dirtyGuards.add(this);
    } else {
      _dirtyGuards.remove(this);
    }
    return PopScope<Object?>(
      canPop: !widget.dirty,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        if (await confirm(context) && navigator.mounted) {
          navigator.pop(result);
        }
      },
      child: widget.child,
    );
  }
}

/// Refreshes and, if that failed, offers a retry in a SnackBar.
Future<void> refreshWithFeedback(
  BuildContext context,
  AppController controller,
) async {
  await controller.refresh();
  final error = controller.error;
  if (!context.mounted || error == null) return;
  showDone(
    context,
    error,
    actionLabel: 'Erneut versuchen',
    onAction: () => refreshWithFeedback(context, controller),
    forPage: true,
  );
}

import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_controller.dart';
import '../core/device_services.dart';
import '../features/accounts/ui/accounts_admin_screen.dart';
import '../features/events/ui/event_detail_screen.dart';
import '../features/feedback/feedback.dart';
import '../features/messages/ui/message_detail_screen.dart';
import '../features/messages/ui/post_filter.dart';
import '../features/polls/ui/poll_detail_screen.dart';
import '../features/rehearsal/ui/attendance_screen.dart';
import '../features/scripts/ui/script_reader_screen.dart';
import '../features/slots/ui/slot_pool_screen.dart';
import '../shared/feedback.dart';
import '../shared/navigation.dart';
import 'shell/app_section.dart';

/// Opens notification and link targets. Targets that arrive before the
/// member has access wait until [takePending] hands them back.
class DeepLinkRouter {
  DeepLinkRouter({
    required this.controller,
    required this.navigator,
    required this.messenger,
    required this.isMounted,
  });
  final AppController controller;
  final GlobalKey<NavigatorState> navigator;
  final GlobalKey<ScaffoldMessengerState> messenger;
  final bool Function() isMounted;
  AppTarget? _pendingTarget;

  /// The play [_findPlay] looks for, unless another target came since.
  AppTarget? _sought;

  /// Time since the router (and thus the app) started.
  final _age = Stopwatch()..start();
  bool _handledAny = false;

  /// How long after the start a first link counts as the app's launch
  /// target (a notification tap that started the app).
  static const launchWindow = Duration(seconds: 10);

  bool get hasPending => _pendingTarget != null;

  /// Removes and returns the waiting target, if any.
  AppTarget? takePending() {
    final target = _pendingTarget;
    _pendingTarget = null;
    return target;
  }

  /// The attendance editor needs the event itself; a new event arrives with
  /// the first sync of a cache-first start.
  bool _awaitsFirstSync(AppTarget target) =>
      controller.firstSyncPending.value &&
      target.intent == 'checkin' &&
      controller.user?.canManageEvents == true &&
      !controller.events.any((e) => e.id == target.id);

  void _resumeAfterFirstSync() {
    final pending = controller.firstSyncPending;
    void ended() {
      if (pending.value) return;
      pending.removeListener(ended);
      final target = takePending();
      if (target != null && isMounted()) handle(target);
    }

    pending.addListener(ended);
  }

  /// Right after signing in the plays are still on their way, and a new one
  /// may have come since: an unknown play is looked for once. If there is
  /// none (any more), or the member may not see it, the list opens.
  Future<void> _findPlay(AppTarget target) async {
    _sought = target;
    try {
      await controller.refresh(silent: true);
    } catch (_) {
      // What the device knows decides.
    }
    if (!isMounted() || !identical(_sought, target)) return;
    if (!controller.hasAccess || controller.productionById(target.id) != null) {
      return handle(target);
    }
    _sought = null;
    if (navigator.currentState == null) return;
    _handledAny = true;
    _showSection(AppSection.scripts);
    messenger.currentState?.showSnackBar(
      SnackBar(
        content: Text(
          controller.isOffline
              ? 'Ohne Verbindung ist dieses Stück nicht zu finden.'
              : 'Dieses Stück gibt es nicht (mehr).',
        ),
      ),
    );
  }

  void handle(AppTarget target) {
    _sought = null;
    if (!controller.hasAccess ||
        controller.user!.mustChangePassword ||
        navigator.currentState == null) {
      _pendingTarget = target;
      return;
    }
    if (_awaitsFirstSync(target)) {
      _pendingTarget = target;
      _resumeAfterFirstSync();
      return;
    }
    _pendingTarget = null;
    if (target.kind == 'productions' &&
        controller.productionById(target.id) == null) {
      unawaited(_findPlay(target));
      return;
    }
    final checkinEvent = target.intent == 'checkin'
        ? controller.events.where((e) => e.id == target.id).firstOrNull
        : null;
    final (section, page) = switch (target.kind) {
      // The reminder to record the attendance opens the check-in; without
      // the right (or the event) just the event.
      'events'
          when checkinEvent != null &&
              controller.user?.canManageEvents == true =>
        (
          AppSection.schedule,
          AttendanceEditorScreen(controller: controller, event: checkinEvent),
        ),
      'events' => (
        AppSection.schedule,
        EventDetailScreen(
          controller: controller,
          eventId: target.id,
          // A quick answer from the notification needs no sheet.
          openDecline: target.intent == 'decline' && target.attendance == null,
        ),
      ),
      // New registrations: only admins can act on them.
      'accounts' when controller.user?.isAdmin == true => (
        AppSection.admin,
        AccountsAdminScreen(
          controller: controller,
          // The registration from the push, highlighted among the waiting.
          initialUid: target.id,
        ),
      ),
      'slots' => (
        AppSection.schedule,
        SlotPoolScreen(controller: controller, poolId: target.id),
      ),
      'messages' => (
        AppSection.messages,
        MessageTargetScreen(controller: controller, messageId: target.id),
      ),
      'polls' => (
        AppSection.messages,
        PollDetailScreen(controller: controller, pollId: target.id),
      ),
      'productions' => (
        AppSection.scripts,
        ScriptReaderScreen(controller: controller, productionId: target.id),
      ),
      'feedback' => (
        AppSection.me,
        FeedbackTicketScreen(controller: controller, ticketId: target.id),
      ),
      'admin-feedback' when controller.user?.isAdmin == true => (
        AppSection.admin,
        FeedbackTicketScreen(
          controller: controller,
          ticketId: target.id,
          admin: true,
        ),
      ),
      _ => (null, null),
    };
    if (section == null || page == null) return;
    if (target.attendance != null && target.recipientUid != null) {
      unawaited(_respondToTarget(target));
    }
    // The link that launched the app: the page appears without a
    // transition, a frame after its section, so the section's first build
    // and the page's do not share one frame on a busy startup.
    final launch = !_handledAny && _age.elapsed < launchWindow;
    _handledAny = true;
    final context = navigator.currentContext!;
    // Back from the page, Post shows what the target is part of.
    if (target.kind == 'polls') {
      postFilterOf(controller).value = PostFilter.polls;
    } else if (target.kind == 'messages') {
      postFilterOf(controller).value = PostFilter.all;
    }
    _showSection(section);
    if (!launch) {
      openPage(context, page);
      return;
    }
    WidgetsBinding.instance.endOfFrame.then((_) {
      final state = navigator.currentState;
      if (isMounted() && state != null && state.mounted) {
        openPage(state.context, page, animate: false);
      }
    });
  }

  /// One target at a time: its page opens above its section's start. A page
  /// with unsaved input stays below the target instead.
  void _showSection(AppSection section) {
    selectSection(navigator.currentContext!, section);
    final state = navigator.currentState!;
    if (!hasUnsavedChanges(state)) state.popUntil((route) => route.isFirst);
  }

  Future<void> _respondToTarget(AppTarget target) async {
    String message;
    try {
      message = await controller.respondFromNotification(
        target.id,
        target.attendance!,
        target.recipientUid!,
      );
    } catch (error) {
      message = userMessage(error);
    }
    if (isMounted()) {
      messenger.currentState?.showSnackBar(SnackBar(content: Text(message)));
    }
  }
}

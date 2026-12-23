import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../features/events/domain/event_selectors.dart';
import '../../features/messages/domain/message_selectors.dart';
import '../../features/polls/domain/poll_selectors.dart';
import '../../features/slots/domain/slot_pool.dart';

/// One section of the navigation. The visible [label] is a single short
/// word, the one the section's page has as its title. A [count] above zero
/// shows a badge that is read out as [status].
@immutable
class AppDestination {
  const AppDestination(
    this.label,
    this.icon,
    this.selectedIcon, {
    this.count = 0,
    this.status = '',
  });
  final String label;
  final IconData icon, selectedIcon;
  final int count;

  /// What [count] counts, e.g. "2 ungelesen · 1 Abstimmung offen".
  final String status;

  @override
  bool operator ==(Object other) =>
      other is AppDestination &&
      other.label == label &&
      other.icon == icon &&
      other.selectedIcon == selectedIcon &&
      other.count == count &&
      other.status == status;

  @override
  int get hashCode => Object.hash(label, icon, selectedIcon, count, status);
}

String _count(int n, String one, String many) => n == 1 ? one : '$n $many';

/// "1 neue Registrierung" for the admin entry's badge.
String registrationsLabel(int count) =>
    _count(count, '1 neue Registrierung', 'neue Registrierungen');

class _NavBadgeCache {
  const _NavBadgeCache({
    required this.version,
    required this.validFrom,
    required this.validUntil,
    required this.eventCount,
    required this.eventText,
    required this.messageCount,
    required this.messageText,
    required this.registrations,
  });
  final int version;
  final DateTime validFrom;
  final DateTime? validUntil;
  final int eventCount, messageCount, registrations;
  final String eventText, messageText;

  bool matches(int currentVersion, DateTime now) =>
      version == currentVersion &&
      !now.isBefore(validFrom) &&
      (validUntil == null || now.isBefore(validUntil!));
}

final _navBadgeCache = Expando<_NavBadgeCache>('navBadgeCache');

/// What waits in the sections, each thing in one of them: the events that
/// need an answer in Termine, everything else in Post.
_NavBadgeCache _navBadges(AppController controller) {
  final now = controller.now;
  final version = controller.dataVersion;
  final cached = _navBadgeCache[controller];
  if (cached != null && cached.matches(version, now)) return cached;

  DateTime? nextBoundary;
  void consider(DateTime? t) {
    if (t == null || !t.isAfter(now)) return;
    if (nextBoundary == null || t.isBefore(nextBoundary!)) nextBoundary = t;
  }

  final soon = now.add(responseBadgeWindow);
  var unanswered = 0;
  for (final event in controller.events) {
    if (!event.needsResponse) continue;
    final start = event.startsAt;
    if (start == null) {
      unanswered++;
      continue;
    }
    final end = event.endsAt ?? start;
    consider(end);
    consider(start.subtract(responseBadgeWindow));
    if (end.isAfter(now) && start.isBefore(soon)) unanswered++;
  }

  final allPools = slotPoolsOf(controller);
  var slots = 0;
  for (final pool in allPools) {
    for (final slot in pool.slots) {
      consider(slot.startsAt);
    }
    if (!pool.closed &&
        pool.myBooking == null &&
        invitedToSlotPool(controller, pool) &&
        pool.hasFreeSlotAt(now)) {
      slots++;
    }
  }

  final eventText = unanswered == 0
      ? ''
      : _count(
          unanswered,
          '1 offene Rückmeldung',
          'offene Rückmeldungen in den nächsten zwei Wochen',
        );

  final user = controller.user;
  var unread = 0;
  // An unread message with an open form is one thing, not two.
  var formCount = 0;
  var extraForms = 0;
  for (final m in controller.messages) {
    final isUnread = messageUnreadFor(user, m);
    if (isUnread) unread++;
    if (messageHasOpenFormFor(user, m)) {
      formCount++;
      if (!isUnread) extraForms++;
    }
  }

  var polls = 0;
  for (final p in controller.polls) {
    consider(p.closesAt);
    if (!p.isClosedAt(now) && !p.hasVoted && pollAddressesUser(controller, p)) {
      polls++;
    }
  }

  final messageText = [
    if (unread > 0) '$unread ungelesen',
    if (formCount > 0) _count(formCount, '1 Formular offen', 'Formulare offen'),
    if (polls > 0) _count(polls, '1 Abstimmung offen', 'Abstimmungen offen'),
    if (slots > 0) _count(slots, '1 Terminfinder offen', 'Terminfinder offen'),
  ].join(' · ');

  final result = _NavBadgeCache(
    version: version,
    validFrom: now,
    validUntil: nextBoundary,
    eventCount: unanswered,
    eventText: eventText,
    messageCount: unread + extraForms + polls + slots,
    messageText: messageText,
    registrations: controller.openRegistrationCount,
  );
  _navBadgeCache[controller] = result;
  return result;
}

/// The shell sections in [AppSection] order. Admin is left out where
/// [includeAdmin] is false: phones reach it from the page's head instead.
List<AppDestination> appNavigationDestinations(
  AppController controller, {
  bool includeAdmin = true,
}) {
  final badges = _navBadges(controller);
  return [
    const AppDestination('Heute', Icons.wb_sunny_outlined, Icons.wb_sunny),
    AppDestination(
      'Termine',
      Icons.calendar_month_outlined,
      Icons.calendar_month,
      count: badges.eventCount,
      status: badges.eventText,
    ),
    const AppDestination(
      'Drehbuch',
      Icons.auto_stories_outlined,
      Icons.auto_stories,
    ),
    AppDestination(
      'Post',
      Icons.mail_outline,
      Icons.mail,
      count: badges.messageCount,
      status: badges.messageText,
    ),
    const AppDestination('Ich', Icons.person_outline, Icons.person),
    if (includeAdmin && controller.user?.isAdmin == true)
      AppDestination(
        'Admin',
        Icons.admin_panel_settings_outlined,
        Icons.admin_panel_settings,
        count: badges.registrations,
        status: badges.registrations == 0
            ? ''
            : _count(
                badges.registrations,
                '1 neue Registrierung wartet auf Zuordnung',
                'neue Registrierungen warten auf Zuordnung',
              ),
      ),
  ];
}

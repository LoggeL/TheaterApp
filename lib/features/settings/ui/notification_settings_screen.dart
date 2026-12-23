import 'package:flutter/material.dart';

import '../../../app/brand.dart';
import '../../../core/app_controller.dart';
import '../../../core/controller/pending_action.dart';
import '../../../core/device_services.dart';
import '../../../shared/feedback.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/visible_listenable_builder.dart';
import '../../me/ui/widgets/page_list.dart';
import '../domain/reminder_lead_times.dart';
import 'widgets/switch_row.dart';

/// Answer of [DeviceServices.enablePush] when the operating system or browser
/// blocks notifications for the app.
const _pushBlocked =
    'Benachrichtigungen sind in den Geräteeinstellungen deaktiviert.';

bool _pushAvailable(AppController controller) =>
    !controller.isDemo && Brand.pushEnabled;
bool _pushOn(AppController controller) =>
    controller.preferences['pushEnabled'] == true;
bool _emailOn(AppController controller) =>
    controller.emailConfigured &&
    (controller.reminders['emailEnabled'] ?? false);

/// How the member is notified, in one line for the row that leads here:
/// "Push an · E-Mail aus · Vortag, 2 Stunden".
String notificationSummary(AppController controller) {
  final custom = controller.customReminderMinutes;
  final reminders = [
    if (controller.reminders['dayBefore'] ?? true) 'Vortag',
    if (controller.reminders['twoHours'] ?? true) '2 Stunden',
    if (custom != null)
      reminderLeadTimeLabel(custom).replaceFirst(' vorher', ''),
  ];
  return [
    if (!controller.isDemo)
      _pushAvailable(controller) && _pushOn(controller)
          ? 'Push an'
          : 'Push aus',
    if (controller.emailConfigured)
      _emailOn(controller) ? 'E-Mail an' : 'E-Mail aus',
    reminders.isEmpty ? 'keine Erinnerung' : reminders.join(', '),
  ].join(' · ');
}

/// One personal push switch: preference key, icon, title, hint.
typedef _PushKind = (String, IconData, String, String);

/// Everything about being notified: push and e-mail, reminders before events
/// and the kinds of push messages.
class NotificationSettingsScreen extends StatefulWidget {
  const NotificationSettingsScreen({
    super.key,
    required this.controller,
    required this.devices,
  });
  final AppController controller;
  final DeviceServices devices;
  @override
  State<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends State<NotificationSettingsScreen> {
  bool _pushBusy = false, _blocked = false;

  AppController get controller => widget.controller;

  String get _pushStatus {
    if (controller.isDemo) return 'In der Demo nicht verfügbar';
    if (!Brand.pushEnabled) return 'In dieser App-Version nicht eingerichtet';
    if (_pushBusy) return 'Wird eingerichtet …';
    final on = _pushOn(controller);
    if (_blocked && !on) {
      return 'Blockiert – erlaube Benachrichtigungen in den Geräteeinstellungen';
    }
    if (!on) return 'Aus';
    return controller.pushConfigured
        ? 'Aktiv auf diesem Gerät'
        : 'Gerät registriert · Server-Versand noch nicht aktiv';
  }

  Future<void> _setPush(bool on) async {
    setState(() => _pushBusy = true);
    try {
      if (on) {
        final message = await widget.devices.enablePush();
        if (!mounted) return;
        setState(() => _blocked = message == _pushBlocked);
        showDone(context, message);
      } else {
        await widget.devices.disablePush();
        if (mounted) showDone(context, 'Push auf diesem Gerät ausgeschaltet.');
      }
    } catch (e) {
      if (mounted) showProblem(context, e);
    } finally {
      if (mounted) setState(() => _pushBusy = false);
    }
  }

  static const _queuedReminderMessage =
      'Vorgemerkt – wird übertragen, sobald wieder eine Verbindung besteht.';

  Future<void> _saveReminder(Future<ActionOutcome> Function() action) async {
    try {
      final outcome = await action();
      if (mounted && outcome == ActionOutcome.queued) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        showDone(context, _queuedReminderMessage);
      }
    } catch (e) {
      if (mounted) showProblem(context, e);
    }
  }

  Future<void> _set(String key, bool value) => _saveReminder(
    () => controller.saveReminders({...controller.reminders, key: value}),
  );

  /// A sheet of push switches. A missing preference counts as on.
  Widget _switches(List<_PushKind> items) => RowSheet(
    children: [
      for (final (index, (key, icon, title, hint)) in items.indexed)
        SwitchRow(
          icon: icon,
          title: title,
          subtitle: hint,
          value: controller.reminders[key] ?? true,
          onChanged: (value) => _set(key, value),
          first: index == 0,
          last: index == items.length - 1,
        ),
    ],
  );

  /// A test button below the switch it belongs to, lined up with its text.
  Widget _test(
    String label, {
    Key? key,
    required IconData icon,
    required VoidCallback onPressed,
  }) => Padding(
    padding: EdgeInsetsDirectional.only(
      start: SheetRow.textEdge() - StageSpace.m,
      bottom: StageSpace.xs,
    ),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        key: key,
        icon: Icon(icon, size: 20),
        label: Text(label),
        onPressed: controller.isOffline ? null : onPressed,
      ),
    ),
  );

  Widget _hint(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(2, StageSpace.s, 2, 0),
    child: Text(
      text,
      style: StageText.note.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => VisibleListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final user = controller.user;
      final lateDeclines =
          controller.supports('lateDeclines') &&
          (user?.canManageEvents == true ||
              user?.directorProductionIds.isNotEmpty == true);
      final pushKinds = controller.supports('pushSettings');
      final adminPush = pushKinds && user?.isAdmin == true;
      final pushAvailable = _pushAvailable(controller);
      final pushOn = pushAvailable && _pushOn(controller);
      final testPush = !controller.isDemo && controller.pushConfigured;
      return Scaffold(
        appBar: AppBar(title: const Text('Benachrichtigungen')),
        body: PageList(
          children: [
            if (!controller.isDemo && !pushOn && !_emailOn(controller)) ...[
              const NoticeBar(
                'Du bekommst zurzeit weder Push noch E-Mails. Neue Termine und Änderungen siehst du nur, wenn du die App öffnest.',
                icon: Icons.notifications_off_outlined,
              ),
              const SizedBox(height: StageSpace.l),
            ],
            RowSheet(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SwitchRow(
                      icon: Icons.notifications_outlined,
                      title: 'Push auf diesem Gerät',
                      subtitle: _pushStatus,
                      value: pushOn,
                      onChanged: pushAvailable && !_pushBusy ? _setPush : null,
                      first: true,
                    ),
                    if (testPush)
                      _test(
                        'Test-Push senden',
                        key: const ValueKey('test-push-button'),
                        icon: Icons.notifications_active_outlined,
                        onPressed: () => runAction(
                          context,
                          () =>
                              controller.performAction({'action': 'push.test'}),
                          message: 'Test-Push angefordert.',
                          queuedMessage:
                              'Test-Push vorgemerkt – wird gesendet, sobald wieder eine Verbindung besteht.',
                        ),
                      ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SwitchRow(
                      icon: Icons.mail_outline,
                      title: 'Termin-E-Mails',
                      subtitle: controller.emailConfigured
                          ? 'Neue Termine, Änderungen und Erinnerungen an deine bestätigte Anmeldeadresse.'
                          : 'Der E-Mail-Versand ist noch nicht eingerichtet.',
                      value: controller.reminders['emailEnabled'] ?? false,
                      onChanged: controller.emailConfigured
                          ? (value) => _set('emailEnabled', value)
                          : null,
                      last: !controller.emailConfigured,
                    ),
                    if (controller.emailConfigured)
                      _test(
                        'Test-E-Mail an mich senden',
                        icon: Icons.forward_to_inbox_outlined,
                        onPressed: () => runAction(
                          context,
                          () => controller.performAction({
                            'action': 'email.test',
                          }),
                          message: 'Test-E-Mail angefordert.',
                        ),
                      ),
                  ],
                ),
              ],
            ),
            if (controller.isDemo)
              _hint(
                'In der Demo werden deine Einstellungen nur lokal gespeichert. Es werden keine Benachrichtigungen versendet.',
              ),
            const SectionHead('Erinnere mich'),
            RowSheet(
              leading: false,
              children: [
                for (final (index, (key, title, hint)) in const [
                  ('dayBefore', 'Am Vortag', 'Einen Tag vor einem Termin'),
                  (
                    'twoHours',
                    'Zwei Stunden vorher',
                    'Noch genug Zeit zum Losfahren',
                  ),
                  (
                    'changes',
                    'Bei Änderungen',
                    'Wenn sich Zeit oder Ort ändern oder ein Termin ausfällt',
                  ),
                ].indexed)
                  SwitchRow(
                    title: title,
                    subtitle: hint,
                    value: controller.reminders[key] ?? true,
                    onChanged: (value) => _set(key, value),
                    first: index == 0,
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    StageSpace.m,
                    StageSpace.l,
                    StageSpace.m,
                    StageSpace.m,
                  ),
                  child: _customReminder(),
                ),
              ],
            ),
            if (pushKinds) ...[
              const SectionHead('Push-Nachrichten'),
              _switches([
                ...const [
                  (
                    'eventAnnouncements',
                    Icons.event_available_outlined,
                    'Neue Termine',
                    'Wenn die Leitung Termine ankündigt oder neu einteilt',
                  ),
                  (
                    'eventRequests',
                    Icons.pending_actions_outlined,
                    'Fehlende Rückmeldung',
                    'Nachfrage, wenn deine Zu- oder Absage fehlt',
                  ),
                ],
                if (controller.supports('autoAccept'))
                  (
                    'eventPlanned',
                    Icons.how_to_reg_outlined,
                    'Eingeplant-Erinnerung',
                    'Zwei Tage vor Terminen, bei denen alle als zugesagt '
                        'gelten, mit Absage-Möglichkeit',
                  ),
                ...const [
                  (
                    'slots',
                    Icons.event_note_outlined,
                    'Terminfinder',
                    'Neue Terminfinder und Änderungen an deinem Zeitfenster',
                  ),
                  (
                    'messages',
                    Icons.campaign_outlined,
                    'Mitteilungen',
                    'Neue Mitteilungen und Erinnerungen ans Lesen',
                  ),
                  (
                    'polls',
                    Icons.how_to_vote_outlined,
                    'Abstimmungen',
                    'Neue Abstimmungen und Erinnerungen ans Abstimmen',
                  ),
                  (
                    'direct',
                    Icons.send_outlined,
                    'Pushes der Leitung',
                    'Kurznachrichten, die die Leitung direkt schickt',
                  ),
                  (
                    'feedbackReplies',
                    Icons.mark_chat_read_outlined,
                    'Antworten auf dein Feedback',
                    'Wenn die Leitung auf dein Feedback antwortet',
                  ),
                ],
              ]),
              _hint(
                'Gilt für alle deine Geräte. Die Freischaltung deines Zugangs und Test-Pushes kommen immer.',
              ),
            ],
            if (lateDeclines || adminPush) ...[
              const SectionHead('Meldungen an die Leitung'),
              _switches([
                if (lateDeclines)
                  (
                    'lateDeclines',
                    Icons.event_busy_outlined,
                    'Kurzfristige Absagen melden',
                    'Push, wenn jemand weniger als 24 Stunden vor Beginn absagt',
                  ),
                if (adminPush) ...const [
                  (
                    'adminRegistrations',
                    Icons.person_add_alt_outlined,
                    'Neue Registrierungen',
                    'Push, wenn ein neues Konto auf Zuordnung wartet',
                  ),
                  (
                    'adminFeedback',
                    Icons.feedback_outlined,
                    'Feedback',
                    'Push bei neuem Feedback und Rückmeldungen dazu',
                  ),
                ],
              ]),
            ],
          ],
        ),
      );
    },
  );

  Widget _customReminder() => DropdownButtonFormField<int?>(
    key: const ValueKey('custom-reminder'),
    initialValue: controller.customReminderMinutes,
    isExpanded: true,
    decoration: const InputDecoration(
      labelText: 'Eigene Vorlaufzeit',
      helperText: 'Zusätzliche Erinnerung zu einem selbst gewählten Zeitpunkt',
      helperMaxLines: 2,
      prefixIcon: Icon(Icons.alarm_add_outlined),
    ),
    items: [
      for (final minutes in {
        null,
        ...reminderLeadTimes,
        ?controller.customReminderMinutes,
      })
        DropdownMenuItem(
          value: minutes,
          child: Text(reminderLeadTimeLabel(minutes)),
        ),
    ],
    onChanged: (v) => _saveReminder(() => controller.saveCustomReminder(v)),
  );
}

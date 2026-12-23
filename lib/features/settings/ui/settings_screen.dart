import 'package:flutter/material.dart';

import '../../../app/platform/pwa_install.dart';
import '../../../app/platform/pwa_install_card.dart';
import '../../../core/app_controller.dart';
import '../../../core/device_services.dart';
import '../../../core/telemetry/perf_telemetry.dart';
import '../../../shared/feedback.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/one_line_segmented_button.dart';
import '../../../shared/widgets/visible_listenable_builder.dart';
import '../../auth/ui/account_providers_screen.dart';
import '../../auth/ui/password_screen.dart';
import '../../games/games.dart'
    show
        adminReleasesAvailable,
        adminSkinsAvailable,
        openAdminReleaseSchedule,
        openAdminSkinViewer;
import '../../me/ui/widgets/logout_button.dart';
import '../../me/ui/widgets/page_list.dart';
import '../../sync/ui/sync_screen.dart';
import '../data/calendar_feed.dart';
import 'calendar_feed_screen.dart';
import 'notification_settings_screen.dart';
import 'privacy_page.dart';
import 'widgets/switch_row.dart';

/// The settings: what concerns notifications has its own page, everything
/// else is one row or switch here.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.controller,
    required this.devices,
    this.perf,
    this.installation,
  });
  final AppController controller;
  final DeviceServices devices;

  /// The performance telemetry whose sending the user can switch off;
  /// [PerfTelemetry.instance] unless a test passes its own.
  final PerfTelemetry? perf;

  /// Web installation state; created on demand when omitted.
  final PwaInstallation? installation;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final PwaInstallation _installation;
  late Listenable _updates;

  AppController get controller => widget.controller;
  DeviceServices get devices => widget.devices;

  @override
  void initState() {
    super.initState();
    _installation = widget.installation ?? PwaInstallation.create();
    _updates = Listenable.merge([_installation, controller]);
  }

  @override
  void didUpdateWidget(SettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != controller) {
      _updates = Listenable.merge([_installation, controller]);
    }
  }

  @override
  void dispose() {
    if (widget.installation == null) _installation.dispose();
    super.dispose();
  }

  Future<void> _install() async {
    if (_installation.canPrompt) {
      try {
        await _installation.prompt();
      } catch (_) {
        if (mounted) {
          showDone(
            context,
            'Die Installation konnte nicht gestartet werden. Bitte nutze das Browsermenü.',
          );
        }
      }
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _installation.devicePlatform == 'ios'
          ? IosInstallSteps(embedded: _installation.embedded)
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: PwaInstallCard(installation: _installation),
              ),
            ),
    );
  }

  /// Everything about the account in one place; the demo has none.
  List<Widget> _account(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    final demo = controller.isDemo;
    final hasPassword =
        !controller.usesFirebase ||
        controller.identity?.linkedProviders.contains('password') == true;
    return [
      if (!demo && hasPassword)
        SheetRow(
          icon: Icons.lock_outline,
          title: 'Passwort ändern',
          onTap: () =>
              openPage(context, PasswordScreen(controller: controller)),
        ),
      if (controller.usesFirebase)
        SheetRow(
          icon: Icons.login_outlined,
          title: 'Anmeldearten',
          subtitle: 'Passwort, Google und Passkeys',
          onTap: () =>
              openPage(context, AccountProvidersScreen(controller: controller)),
        ),
      if (!demo)
        SheetRow(
          key: const ValueKey('delete-account'),
          icon: Icons.person_remove_outlined,
          title: 'Konto und Daten löschen',
          subtitle: 'So lässt du dein Konto löschen',
          onTap: () => openPrivacyPage(context, deletion: true),
        ),
      SheetRow(
        key: const ValueKey('logout'),
        leading: IconBlock(Icons.logout, color: error),
        title: demo ? 'Demo beenden' : 'Abmelden',
        titleStyle: StageText.row.copyWith(color: error),
        trailing: const SizedBox.shrink(),
        onTap: () => confirmLogout(context, controller),
      ),
    ];
  }

  Widget _sync(BuildContext context) => SheetRow(
    icon: Icons.sync_outlined,
    title: 'Synchronisierung',
    subtitle: controller.isDemo
        ? 'Demo · alles bleibt auf diesem Gerät'
        : controller.isOffline
        ? 'Offline'
        : remainingChanges(controller.pendingCount, controller.failedCount) ??
              'Alles übertragen',
    subtitleColor: controller.failedCount > 0
        ? Theme.of(context).colorScheme.error
        : null,
    onTap: () => openPage(context, SyncScreen(controller: controller)),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Einstellungen')),
    body: VisibleListenableBuilder(
      listenable: _updates,
      builder: (context, _) => PageList(
        children: [
          RowSheet(
            children: [
              SheetRow(
                key: const ValueKey('settings-notifications'),
                icon: Icons.notifications_outlined,
                title: 'Benachrichtigungen',
                subtitle: notificationSummary(controller),
                onTap: () => openPage(
                  context,
                  NotificationSettingsScreen(
                    controller: controller,
                    devices: devices,
                  ),
                ),
              ),
              if (calendarFeedAvailable(controller))
                SheetRow(
                  icon: Icons.event_repeat_outlined,
                  title: 'Kalender abonnieren',
                  subtitle: 'Deine Termine in Google, Apple oder Outlook',
                  onTap: () => openPage(
                    context,
                    CalendarFeedScreen(controller: controller),
                  ),
                ),
            ],
          ),
          const SectionHead('Darstellung'),
          _ThemeChoice(controller: controller),
          SectionHead(controller.isDemo ? 'Demo' : 'Konto'),
          RowSheet(children: _account(context)),
          const SectionHead('Dieses Gerät'),
          RowSheet(
            children: [
              _sync(context),
              if (_installation.available && !_installation.installed)
                SheetRow(
                  icon: Icons.install_mobile_outlined,
                  title: 'App installieren',
                  subtitle: 'Direkt über ein Symbol auf deinem Gerät',
                  onTap: _install,
                ),
              _PerfSwitch(widget.perf ?? PerfTelemetry.instance),
            ],
          ),
          // Only for admins, and only where the server offers it. Nobody else
          // sees the entries, and the server answers admins only.
          if (adminSkinsAvailable(controller)) ...[
            const SectionHead('Admin'),
            RowSheet(
              children: [
                SheetRow(
                  key: const ValueKey('admin-skin-viewer'),
                  icon: Icons.checkroom_outlined,
                  title: 'Bühnenlauf-Skins',
                  subtitle:
                      'Alle Figuren, Kulissen und Hindernis-Sets mit Status, '
                      'auch disabled, geplante und gated',
                  onTap: () => openAdminSkinViewer(context, controller),
                ),
                // The dates of the drops, changeable without a deploy.
                if (adminReleasesAvailable(controller))
                  SheetRow(
                    key: const ValueKey('admin-release-schedule'),
                    icon: Icons.event_note_outlined,
                    title: 'Release-Zeitplan',
                    subtitle:
                        'Termine der Skinpacks und Bühnen ansehen und '
                        'verschieben',
                    onTap: () => openAdminReleaseSchedule(context, controller),
                  ),
              ],
            ),
          ],
        ],
      ),
    ),
  );
}

class _ThemeChoice extends StatelessWidget {
  const _ThemeChoice({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      OneLineSegmentedButton<String>(
        key: const ValueKey('theme-mode'),
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(
            value: 'system',
            label: Text('System'),
            icon: Icon(Icons.brightness_auto_outlined),
          ),
          ButtonSegment(
            value: 'light',
            label: Text('Hell'),
            icon: Icon(Icons.light_mode_outlined),
          ),
          ButtonSegment(
            value: 'dark',
            label: Text('Dunkel'),
            icon: Icon(Icons.dark_mode_outlined),
          ),
        ],
        selected: {controller.preferences['themeMode'] as String? ?? 'system'},
        onSelectionChanged: (value) => runAction(
          context,
          () => controller.setPreference('themeMode', value.single),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(2, StageSpace.s, 2, 0),
        child: Text(
          '„System“ folgt der Einstellung deines Geräts.',
          style: StageText.note.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    ],
  );
}

/// „Leistungsdaten senden“: the performance telemetry's opt-out. It holds
/// for this installation only, since the telemetry knows no account.
class _PerfSwitch extends StatelessWidget {
  const _PerfSwitch(this.perf);
  final PerfTelemetry perf;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: perf.enabled,
    builder: (context, on, _) => SwitchRow(
      tileKey: const ValueKey('perf-telemetry'),
      icon: Icons.speed_outlined,
      title: 'Leistungsdaten senden',
      subtitle:
          'Hilft uns, Ruckler und langsame Stellen zu finden. '
          'Pseudonym, ohne Inhalte, 30 Tage gespeichert.',
      value: on,
      onChanged: perf.setEnabled,
      last: true,
    ),
  );
}

import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../core/device_services.dart';
import '../../../core/telemetry/perf_telemetry.dart';
import '../../../shared/feedback.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/one_line_segmented_button.dart';
import '../../../shared/widgets/visible_listenable_builder.dart';
import '../../games/games.dart'
    show
        adminReleasesAvailable,
        adminSkinsAvailable,
        openAdminReleaseSchedule,
        openAdminSkinViewer;
import '../../me/ui/widgets/page_list.dart';
import '../data/calendar_feed.dart';
import 'calendar_feed_screen.dart';
import 'notification_settings_screen.dart';
import 'widgets/switch_row.dart';

/// The settings: what concerns notifications has its own page, everything
/// else is one row or switch here.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.controller,
    required this.devices,
    this.perf,
  });
  final AppController controller;
  final DeviceServices devices;

  /// The performance telemetry whose sending the user can switch off;
  /// [PerfTelemetry.instance] unless a test passes its own.
  final PerfTelemetry? perf;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Einstellungen')),
    body: VisibleListenableBuilder(
      listenable: controller,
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
          const SectionHead('Dieses Gerät'),
          RowSheet(children: [_PerfSwitch(perf ?? PerfTelemetry.instance)]),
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
      first: true,
      last: true,
    ),
  );
}

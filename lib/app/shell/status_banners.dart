import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../features/me/ui/widgets/logout_button.dart';
import '../../features/sync/ui/sync_screen.dart';
import '../../shared/navigation.dart';
import '../../shared/widgets/visible_listenable_builder.dart';
import '../theme/stage_theme.dart';
import '../theme/stage_tokens.dart';

/// The one line above the navigation bar that concerns the whole app: the
/// demo with its sample data, or changes that failed. Being offline is a
/// normal state and shows as an icon in the head ([SyncStatusButton]).
class ShellNotice extends StatelessWidget {
  const ShellNotice({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) => VisibleListenableBuilder(
    listenable: controller,
    builder: (context, _) => controller.isDemo
        ? DemoBanner(controller: controller)
        : controller.isOffline || controller.failedCount > 0
        ? SyncBanner(controller: controller)
        : const SizedBox.shrink(),
  );
}

/// Marks the local demo with its sample data and offers to leave it.
class DemoBanner extends StatelessWidget {
  const DemoBanner({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final (:fill, :foreground) = StageTheme.tintedLabel(
      StageTheme.green,
      Theme.of(context).brightness,
    );
    return ColoredBox(
      color: fill,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(StageSpace.l, 0, StageSpace.xs, 0),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.science_outlined, size: 18, color: foreground),
            const SizedBox(width: StageSpace.s),
            Flexible(
              child: Text(
                'Demo · Beispieldaten, nur auf diesem Gerät',
                style: StageText.small.copyWith(color: foreground),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: foreground,
                minimumSize: const Size(44, 44),
                textStyle: StageText.chip,
              ),
              onPressed: () => confirmLeaveDemo(context, controller),
              child: const Text('Demo beenden'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Failed changes, linking to the sync page.
class SyncBanner extends StatelessWidget {
  const SyncBanner({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final failed = controller.failedCount;
    final (:fill, :foreground) = StageTheme.tintedLabel(
      StageTheme.redTone.of(Theme.of(context).brightness),
      Theme.of(context).brightness,
    );
    return Material(
      color: fill,
      child: InkWell(
        onTap: () => openPage(context, SyncScreen(controller: controller)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: StageSpace.l,
              vertical: StageSpace.s,
            ),
            child: Row(
              children: [
                Icon(Icons.error_outline, size: 20, color: foreground),
                const SizedBox(width: StageSpace.s),
                Expanded(
                  child: Text(
                    failed == 0
                        ? 'Offline · Du siehst zuletzt gespeicherte Inhalte'
                        : failed == 1
                        ? '1 Änderung braucht deine Prüfung'
                        : '$failed Änderungen brauchen deine Prüfung',
                    style: StageText.chip.copyWith(color: foreground),
                  ),
                ),
                Icon(Icons.chevron_right, size: 20, color: foreground),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The sync state for screen readers and the tooltip, e.g.
/// 'Offline · 2 Änderungen warten'.
String syncStatusLabel(AppController controller) {
  final waiting = controller.pendingCount + controller.failedCount;
  return [
    if (controller.isOffline) 'Offline',
    if (waiting == 1) '1 Änderung wartet',
    if (waiting > 1) '$waiting Änderungen warten',
    if (!controller.isOffline && waiting == 0) 'Alles synchronisiert',
  ].join(' · ');
}

/// The head's action with the sync state and the number of waiting changes. The
/// shell shows it only while offline or while changes wait.
class SyncStatusButton extends StatelessWidget {
  const SyncStatusButton({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final waiting = c.pendingCount + c.failedCount;
    return IconButton(
      tooltip: syncStatusLabel(c),
      onPressed: () => openPage(context, SyncScreen(controller: c)),
      icon: ExcludeSemantics(
        child: Badge(
          isLabelVisible: waiting > 0,
          label: Text('$waiting'),
          child: Icon(
            c.isOffline
                ? Icons.cloud_off_outlined
                : Icons.cloud_upload_outlined,
            size: 22,
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../../../core/app_controller.dart';
import '../../../../shared/feedback.dart';
import '../../../../shared/navigation.dart';
import '../../../scripts/data/unsent_script_text.dart';
import '../../../sync/ui/sync_screen.dart';

enum _LogoutChoice { stay, sync, logout }

/// Leaves the local demo after a confirmation. The demo banner and the
/// settings share it, so both name the action the same way.
Future<void> confirmLeaveDemo(
  BuildContext context,
  AppController controller,
) async {
  final confirmed = await confirmDestructive(
    context,
    title: 'Demo beenden?',
    message:
        'Die Beispieldaten und alles, was du in der Demo geändert hast, '
        'werden von diesem Gerät gelöscht.',
    confirmLabel: 'Demo beenden',
    cancelLabel: 'Hierbleiben',
  );
  // Logging out also switches push off (DeviceServices.disablePush).
  if (confirmed && context.mounted) await runAction(context, controller.logout);
}

/// Signs out after a confirmation that names what gets lost. Push devices are
/// unregistered by the controller's `beforeLogout` hook.
Future<void> confirmLogout(
  BuildContext context,
  AppController controller,
) async {
  if (controller.isDemo) return confirmLeaveDemo(context, controller);
  final unsent = controller.pendingCount + controller.failedCount;
  final canSync =
      (controller.pendingCount > 0 || controller.waitingScripts.isNotEmpty) &&
      !controller.isOffline;
  final choice = await showDialog<_LogoutChoice>(
    context: context,
    builder: (ctx) {
      final scheme = Theme.of(ctx).colorScheme;
      return AlertDialog(
        scrollable: true,
        title: const Text('Abmelden?'),
        content: Text(
          [
            unsent > 0
                ? unsent == 1
                      ? 'Eine Änderung ist noch nicht übertragen. Beim Abmelden gehen sie und die auf diesem Gerät gespeicherten Daten verloren.'
                      : '$unsent Änderungen sind noch nicht übertragen. Beim Abmelden gehen sie und die auf diesem Gerät gespeicherten Daten verloren.'
                : 'Die auf diesem Gerät gespeicherten Kontodaten und Drehbücher werden entfernt.',
            if (controller.hasUnsentScriptText)
              '${controller.unsentScriptTextName} ist noch nicht übertragen. '
                  'Er bleibt auf diesem Gerät und ist wieder da, sobald du dich '
                  'hier mit diesem Konto anmeldest.',
          ].join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, _LogoutChoice.stay),
            child: const Text('Hierbleiben'),
          ),
          if (canSync)
            TextButton(
              onPressed: () => Navigator.pop(ctx, _LogoutChoice.sync),
              child: const Text('Erst synchronisieren'),
            ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, _LogoutChoice.logout),
            child: Text(unsent > 0 ? 'Trotzdem abmelden' : 'Abmelden'),
          ),
        ],
      );
    },
  );
  if (!context.mounted) return;
  switch (choice) {
    case _LogoutChoice.logout:
      await runAction(context, controller.logout);
    case _LogoutChoice.sync:
      try {
        await sendUnsentWork(controller);
      } catch (_) {
        // The next page shows what is left.
      }
      if (!context.mounted) return;
      if (unsentWork(controller) == null) {
        showDone(context, 'Alles übertragen. Du kannst dich jetzt abmelden.');
      } else {
        await openPage(context, SyncScreen(controller: controller));
      }
    case _LogoutChoice.stay || null:
      return;
  }
}

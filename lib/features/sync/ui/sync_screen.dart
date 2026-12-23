import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../core/controller/pending_action.dart';
import '../../../shared/feedback.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/visible_listenable_builder.dart';
import '../../me/ui/widgets/page_list.dart';

/// What is still waiting after a manual sync, or null when nothing is left.
String? remainingChanges(int pending, int failed) {
  if (pending + failed == 0) return null;
  final parts = [
    if (pending > 0)
      pending == 1
          ? '1 Änderung wartet noch'
          : '$pending Änderungen warten noch',
    if (failed > 0)
      failed == 1
          ? '1 Änderung braucht deine Prüfung'
          : '$failed Änderungen brauchen deine Prüfung',
  ];
  return parts.join(' · ');
}

class SyncScreen extends StatelessWidget {
  const SyncScreen({super.key, required this.controller});
  final AppController controller;

  Future<void> _sync(BuildContext context) async {
    await controller.retryPending();
    if (!context.mounted || controller.error != null) return;
    // The fresh result replaces an older note instead of queueing behind it.
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    showDone(
      context,
      remainingChanges(controller.pendingCount, controller.failedCount) ??
          'Alles übertragen',
    );
  }

  Future<void> _discard(BuildContext context, PendingAction entry) async {
    final confirmed = await confirmDestructive(
      context,
      title: 'Änderung verwerfen?',
      message:
          '„${entry.label}“ wird nicht mehr übertragen und auf diesem Gerät gelöscht.',
      confirmLabel: 'Verwerfen',
    );
    if (!confirmed || !context.mounted) return;
    await runAction(
      context,
      () => controller.discardAction(entry.id),
      message: 'Änderung verworfen.',
    );
  }

  Widget _entry(BuildContext context, PendingAction entry) => SheetRow(
    leading: IconBlock(
      entry.failed ? Icons.error_outline : Icons.schedule_send_outlined,
      color: entry.failed
          ? Theme.of(context).colorScheme.error
          : StageTheme.orange,
    ),
    title: entry.label,
    subtitle:
        entry.lastError ??
        'Wartet auf Übertragung · ${Fmt.time(entry.createdAt)}',
    trailing: PopupMenuButton<String>(
      tooltip: 'Änderung bearbeiten',
      itemBuilder: (_) => [
        // Retrying cannot help after e.g. a passed deadline.
        if (entry.failed && entry.retryable)
          const PopupMenuItem(value: 'retry', child: Text('Erneut versuchen')),
        const PopupMenuItem(
          value: 'discard',
          child: Text('Änderung verwerfen'),
        ),
      ],
      onSelected: (choice) => choice == 'retry'
          ? runAction(context, () => controller.retryFailed(entry.id))
          : _discard(context, entry),
    ),
  );

  /// Where the member stands: the demo, offline or connected, and since when.
  Widget _state(BuildContext context) {
    if (controller.isDemo) {
      return const SheetRow(
        icon: Icons.phone_android_outlined,
        title: 'Lokale Demo',
        subtitle:
            'Alles bleibt auf diesem Gerät. Es gibt nichts zu übertragen.',
      );
    }
    final offline = controller.isOffline;
    final last = controller.lastSync;
    return SheetRow(
      leading: IconBlock(
        offline ? Icons.cloud_off : Icons.cloud_done_outlined,
        color: offline ? StageTheme.orange : StageTheme.green,
      ),
      title: offline ? 'Offline' : 'Server verbunden',
      subtitle: last == null
          ? 'Noch keine Server-Synchronisierung.'
          : 'Zuletzt aktualisiert: ${Fmt.numericDateTime.format(last.toLocal())}',
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Synchronisierung')),
    body: VisibleListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final demo = controller.isDemo;
        final outbox = controller.outbox;
        return PageList(
          children: [
            RowSheet(children: [_state(context)]),
            if (controller.error case final error?) ...[
              const SizedBox(height: StageSpace.m),
              NoticeBar(
                error,
                icon: Icons.error_outline,
                tone: NoticeTone.error,
              ),
            ],
            if (!demo) ...[
              const SizedBox(height: StageSpace.l),
              FilledButton.icon(
                onPressed: controller.busy ? null : () => _sync(context),
                icon: const Icon(Icons.sync),
                label: const Text('Jetzt synchronisieren'),
              ),
            ],
            SectionHead(
              'Ausstehende Änderungen',
              count: outbox.isEmpty ? null : outbox.length,
            ),
            if (outbox.isEmpty)
              const EmptyRow(
                'Alles auf dem aktuellen Stand.',
                icon: Icons.done_all,
              )
            else
              RowSheet(
                children: [for (final entry in outbox) _entry(context, entry)],
              ),
            const SectionHead('Ohne Internet'),
            const RowSheet(
              children: [
                SheetText(
                  'Geöffnete Drehbücher und zuletzt geladene Termine bleiben auf diesem Gerät verfügbar. Rückmeldungen werden zwischengespeichert und bei der nächsten Synchronisierung übertragen. Beim Abmelden werden diese Kontodaten entfernt.',
                ),
              ],
            ),
            if (!demo) ...[
              const SizedBox(height: StageSpace.l),
              RowSheet(
                leading: false,
                children: [
                  ExpansionTile(
                    title: const Text(
                      'Technische Details',
                      style: StageText.row,
                    ),
                    tilePadding: const EdgeInsets.symmetric(
                      horizontal: StageSpace.l,
                    ),
                    shape: const Border(),
                    collapsedShape: const Border(),
                    childrenPadding: const EdgeInsets.fromLTRB(
                      StageSpace.l,
                      0,
                      StageSpace.l,
                      StageSpace.l,
                    ),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Server', style: StageText.note),
                      SelectableText(
                        controller.apiBaseUrl,
                        style: StageText.note,
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ],
        );
      },
    ),
  );
}

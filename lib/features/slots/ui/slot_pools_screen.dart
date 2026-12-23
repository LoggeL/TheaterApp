import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../shared/layout/content_width.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/visible_listenable_builder.dart';
import '../admin/slot_pool_editor_screen.dart';
import '../domain/slot_pool.dart';
import 'slot_format.dart';
import 'slot_pool_screen.dart';

void openSlotPool(BuildContext context, AppController controller, String id) =>
    openPage(context, SlotPoolScreen(controller: controller, poolId: id));

class SlotPoolsScreen extends StatelessWidget {
  const SlotPoolsScreen({super.key, required this.controller});
  final AppController controller;
  @override
  Widget build(BuildContext context) => VisibleListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final manager = controller.user?.canManageEvents == true;
      final now = controller.now;
      final current = <SlotPool>[], done = <SlotPool>[];
      for (final pool in slotPoolsOf(controller)) {
        (pool.closed || pool.finishedAt(now) ? done : current).add(pool);
      }
      final create = manager && !controller.isDemo
          ? CreateAction(
              'Terminfinder anlegen',
              onPressed: () => openPage(
                context,
                SlotPoolEditorScreen(controller: controller),
              ),
            )
          : null;
      final button = create?.button(context);
      return Scaffold(
        appBar: AppBar(
          title: const Text('Terminfinder'),
          actions: create?.actions(context),
        ),
        floatingActionButton: button,
        body: RefreshIndicator(
          onRefresh: controller.refresh,
          child: ListView(
            padding: pagePadding(
              context,
              top: StageSpace.s,
              // Room for the button that adds one.
              bottom: button == null ? StageSpace.xxl : 96,
            ),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              if (current.isEmpty && done.isEmpty)
                EmptyState(
                  icon: Icons.edit_calendar_outlined,
                  title: 'Noch kein Terminfinder',
                  message: manager
                      ? 'Lege Zeitfenster an, z. B. für Fototermine, und lass das Ensemble selbst buchen.'
                      : 'Wenn du Zeitfenster buchen kannst, z. B. für Fototermine, erscheinen sie hier.',
                ),
              if (current.isNotEmpty) ...[
                const SectionHead('Aktuell', top: 0),
                const SizedBox(height: StageSpace.s),
                _sheet(current),
              ],
              if (done.isNotEmpty) ...[
                SectionHead(
                  'Abgeschlossen',
                  top: current.isEmpty ? 0 : StageSpace.xl,
                ),
                const SizedBox(height: StageSpace.s),
                _sheet(done),
              ],
            ],
          ),
        ),
      );
    },
  );

  Widget _sheet(List<SlotPool> pools) => RowSheet(
    children: [
      for (final pool in pools)
        _PoolRow(
          key: ValueKey('slot-pool-${pool.id}'),
          controller: controller,
          pool: pool,
        ),
    ],
  );
}

class _PoolRow extends StatelessWidget {
  const _PoolRow({super.key, required this.controller, required this.pool});
  final AppController controller;
  final SlotPool pool;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final mine = pool.mySlot;
    final choose =
        mine == null &&
        !pool.closed &&
        invitedToSlotPool(controller, pool) &&
        pool.hasFreeSlotAt(controller.now);
    Widget line(String text, [Color? color]) => Text(
      text,
      style: StageText.note.copyWith(
        color: color ?? muted,
        fontWeight: color == null ? null : FontWeight.w700,
      ),
    );
    return SheetRow(
      icon: Icons.edit_calendar_outlined,
      iconColor: pool.closed ? muted : null,
      title: pool.title,
      titleMaxLines: null,
      strong: choose,
      subtitleWidget: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          line(
            [
              slotPoolRange(pool),
              if (pool.place.isNotEmpty) pool.place,
            ].join(' · '),
          ),
          if (controller.user?.canManageEvents == true)
            line(
              '${pool.slots.fold<int>(0, (n, s) => n + s.booked)} von '
              '${pool.slots.fold<int>(0, (n, s) => n + s.capacity)} Plätzen gebucht',
            ),
          if (mine != null)
            line(
              'Dein Zeitfenster: ${slotLabel(mine)}',
              StageTheme.greenTone.of(theme.brightness),
            )
          else if (choose)
            line('Noch kein Zeitfenster gewählt', theme.colorScheme.primary),
          if (pool.closed) line('Geschlossen'),
        ],
      ),
      onTap: () => openSlotPool(context, controller, pool.id),
    );
  }
}

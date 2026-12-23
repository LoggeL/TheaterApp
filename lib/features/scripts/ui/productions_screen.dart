import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../shared/feedback.dart';
import '../../../shared/layout/breakpoints.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/visible_listenable_builder.dart';
import '../domain/current_production.dart';
import 'production_card.dart';

/// The plays with their scripts: the current one large with everything to do
/// with it, the others and the archive as rows.
class ProductionsScreen extends StatelessWidget {
  const ProductionsScreen({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    // Reading on in a script moves the place without a notification: also
    // build when the page is shown again.
    TickerMode.valuesOf(context);
    return VisibleListenableBuilder(
      listenable: controller,
      builder: (context, _) => LayoutBuilder(
        builder: (context, constraints) => _page(context, constraints.maxWidth),
      ),
    );
  }

  Widget _page(BuildContext context, double width) {
    final archived = controller.archivedProductions.length;
    final current = currentProduction(controller);
    final card = current == null
        ? null
        : ProductionCard(
            key: ValueKey('production.${current.id}'),
            production: current,
            controller: controller,
          );
    final rows = [
      for (final production in controller.activeProductions)
        if (production.id != current?.id)
          ProductionRow(
            key: ValueKey('production.${production.id}'),
            production: production,
            controller: controller,
          ),
      if (archived > 0) _ArchiveLink(controller: controller, count: archived),
    ];
    final twoColumns =
        card != null &&
        rows.isNotEmpty &&
        width - 2 * StageSpace.xl >= Breakpoints.productionsTwoColumn &&
        !StageText.isLarge(context);
    final maxWidth = twoColumns
        ? Breakpoints.wideWidth
        : Breakpoints.readableWidth;
    final side = math.max(
      StageSpace.pageForWidth(width),
      (width - maxWidth) / 2,
    );
    return StagePage(
      header: const StageHeader('Drehbücher.'),
      side: side,
      child: RefreshIndicator(
        onRefresh: () => refreshWithFeedback(context, controller),
        child: ListView(
          key: const PageStorageKey('productions'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(side, 0, side, StageSpace.xxl),
          children: [
            if (twoColumns)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 6, child: card),
                  const SizedBox(width: StageSpace.xl),
                  Expanded(
                    flex: 5,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SectionHead('Weitere Stücke', top: 0),
                        RowSheet(children: rows),
                      ],
                    ),
                  ),
                ],
              )
            else ...[
              card ?? _empty(context, archived),
              if (rows.isNotEmpty) ...[
                const SectionHead('Weitere Stücke'),
                RowSheet(children: rows),
              ],
            ],
          ],
        ),
      ),
    );
  }

  /// In place of the card without an active play.
  Widget _empty(BuildContext context, int archived) {
    if (archived > 0) return const EmptyRow('Kein aktuelles Stück.');
    final error = controller.error;
    if (error != null) {
      return LoadError(
        title: 'Drehbücher konnten nicht geladen werden.',
        message: error,
        onRetry: () => refreshWithFeedback(context, controller),
      );
    }
    if (controller.lastSync == null &&
        (controller.firstSyncPending.value || controller.isRefreshing)) {
      return const LoadingRows(count: 2);
    }
    return const EmptyState(
      icon: Icons.menu_book_outlined,
      title: 'Noch kein Drehbuch freigegeben.',
      message: 'Sobald ein Stück freigegeben ist, liest und lernst du es hier.',
    );
  }
}

/// The entry to older, archived scripts.
class _ArchiveLink extends StatelessWidget {
  const _ArchiveLink({required this.controller, required this.count});
  final AppController controller;
  final int count;

  @override
  Widget build(BuildContext context) => SheetRow(
    key: const ValueKey('production-archive-link'),
    icon: Icons.inventory_2_outlined,
    title: 'Drehbucharchiv',
    subtitle: Fmt.count(count, 'älteres Stück', 'ältere Stücke'),
    onTap: () =>
        openPage(context, ProductionArchiveScreen(controller: controller)),
  );
}

class ProductionArchiveScreen extends StatelessWidget {
  const ProductionArchiveScreen({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Drehbucharchiv')),
    body: VisibleListenableBuilder(
      listenable: controller,
      builder: (context, _) => LayoutBuilder(
        builder: (context, constraints) => _list(context, constraints.maxWidth),
      ),
    ),
  );

  Widget _list(BuildContext context, double width) {
    final productions = controller.archivedProductions;
    if (productions.isEmpty) {
      return const Center(
        child: SingleChildScrollView(
          child: EmptyState(
            icon: Icons.inventory_2_outlined,
            title: 'Das Archiv ist leer.',
            message: 'Archivierte Drehbücher erscheinen hier.',
          ),
        ),
      );
    }
    final side = math.max(
      StageSpace.pageForWidth(width),
      (width - Breakpoints.readableWidth) / 2,
    );
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, StageSpace.s, side, StageSpace.l),
          sliver: const SliverToBoxAdapter(
            child: Text(
              'Deine Rollen und Markierungen in älteren Stücken bleiben '
              'erhalten.',
              style: StageText.note,
            ),
          ),
        ),
        SliverRowSheet.builder(
          padding: EdgeInsets.fromLTRB(
            side,
            0,
            side,
            StageSpace.xxl + MediaQuery.paddingOf(context).bottom,
          ),
          itemCount: productions.length,
          itemBuilder: (context, index) => ProductionRow(
            key: ValueKey('production.${productions[index].id}'),
            production: productions[index],
            controller: controller,
          ),
        ),
      ],
    );
  }
}

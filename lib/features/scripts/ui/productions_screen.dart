import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../shared/feedback.dart';
import '../../../shared/layout/breakpoints.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/visible_listenable_builder.dart';
import '../data/script_writing.dart';
import '../data/story_sharing.dart';
import '../domain/current_production.dart';
import '../domain/production.dart';
import 'lost_script_screen.dart';
import 'new_script_screen.dart';
import 'production_card.dart';
import 'shared_stories.dart';
import 'writing_actions.dart';

/// The plays with their scripts: the current one large with everything to do
/// with it, the others, the stories others share and the archive as rows. For
/// those who write also their own, see [ScriptWriting.ownPlays].
class ProductionsScreen extends StatelessWidget {
  const ProductionsScreen({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    // Reading on in a script moves the place without a notification: also
    // build when the page is shown again.
    TickerMode.valuesOf(context);
    return SharedStoriesBuilder(
      controller: controller,
      builder: (context, shared, reload) => VisibleListenableBuilder(
        listenable: Listenable.merge([controller, controller.unsentScripts]),
        builder: (context, _) => LayoutBuilder(
          builder: (context, constraints) =>
              _page(context, constraints.maxWidth, shared, reload),
        ),
      ),
    );
  }

  Widget _page(
    BuildContext context,
    double width,
    List<SharedStory> shared,
    Future<void> Function() reloadShared,
  ) {
    final archived = controller.archivedProductions.length;
    final current = currentProduction(controller);
    final card = current == null
        ? null
        : ProductionCard(
            key: ValueKey('production.${current.id}'),
            production: current,
            controller: controller,
          );
    final writes = controller.canEditScripts;
    final own = controller.ownPlays;
    final ownIds = {for (final production in own) production.id};
    final sharedIds = {for (final story in shared) story.productionId};
    // Begun by others: a secret one only comes to whoever writes along in it.
    final begun = [
      for (final production in controller.activeProductions)
        if (production.isUnpublished && !ownIds.contains(production.id))
          production,
    ];
    final sharedRows = [
      for (final story in shared)
        SharedStoryRow(
          key: ValueKey('shared-story.${story.productionId}'),
          story: story,
          controller: controller,
          onClosed: reloadShared,
        ),
      // Until the server has said who shares it, or without a connection.
      for (final production in begun)
        if (production.scriptSecret && !sharedIds.contains(production.id))
          _draft(production),
    ];
    // Rare, and it must not get lost: above everything else.
    final unsavedRows = [
      if (writes)
        for (final id in controller.unsentScripts.value.undecided)
          if (controller.productionById(id) case final production?)
            UndecidedTextRow(
              key: ValueKey('undecided-text.$id'),
              production: production,
              controller: controller,
            ),
      for (final script in controller.unsentScripts.value.lost.values)
        LostScriptRow(
          key: ValueKey('lost-script.${script.productionId}'),
          script: script,
          controller: controller,
        ),
    ];
    final unsaved = [
      if (unsavedRows.isNotEmpty) ...[
        const SectionHead('Nicht gespeicherter Text', top: 0),
        RowSheet(children: unsavedRows),
      ],
    ];
    final mine = [
      if (writes) ...[
        const SectionHead('Meine Stücke', top: 0),
        if (own.isEmpty)
          _NoPlayYet(controller: controller)
        else
          RowSheet(
            children: [
              for (final (i, production) in own.indexed)
                OwnPlayRow(
                  key: ValueKey('own-play.${production.id}'),
                  production: production,
                  controller: controller,
                  latest: i == 0,
                ),
              SheetRow(
                key: const ValueKey('new-script'),
                icon: Icons.add_rounded,
                title: 'Neues Stück',
                onTap: () => writeNewScript(context, controller),
              ),
            ],
          ),
      ],
    ];
    final sections = [
      for (final (title, rows) in [
        ('Für dich freigegeben', sharedRows),
        (
          'Gemeinsame Entwürfe',
          [
            for (final production in begun)
              if (!production.scriptSecret) _draft(production),
          ],
        ),
        (
          'Weitere Stücke',
          [
            for (final production in controller.activeProductions)
              if (production.id != current?.id &&
                  !production.isUnpublished &&
                  !ownIds.contains(production.id))
                ProductionRow(
                  key: ValueKey('production.${production.id}'),
                  production: production,
                  controller: controller,
                ),
            if (archived > 0)
              _ArchiveLink(controller: controller, count: archived),
          ],
        ),
      ])
        if (rows.isNotEmpty)
          [SectionHead(title, top: 0), RowSheet(children: rows)],
    ];
    final twoColumns =
        card != null &&
        (unsaved.isNotEmpty || mine.isNotEmpty || sections.isNotEmpty) &&
        width - 2 * StageSpace.xl >= Breakpoints.productionsTwoColumn &&
        !StageText.isLarge(context);
    final maxWidth = twoColumns
        ? Breakpoints.wideWidth
        : Breakpoints.readableWidth;
    final side = math.max(
      StageSpace.pageForWidth(width),
      (width - maxWidth) / 2,
    );
    final play = card ?? _empty(context, archived, alone: sections.isEmpty);
    // Authors come to write, everybody else to rehearse.
    final writesFirst = own.isNotEmpty || controller.writesInSecret;
    return StagePage(
      header: const StageHeader('Drehbücher.'),
      side: side,
      child: RefreshIndicator(
        onRefresh: () => Future.wait([
          refreshWithFeedback(context, controller),
          reloadShared(),
        ]),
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
                      children: _apart([unsaved, mine, ...sections]),
                    ),
                  ),
                ],
              )
            else
              ..._apart([
                unsaved,
                if (writesFirst) mine,
                [?play],
                if (!writesFirst) mine,
                ...sections,
              ]),
          ],
        ),
      ),
    );
  }

  Widget _draft(Production production) => DraftRow(
    key: ValueKey('draft.${production.id}'),
    production: production,
    controller: controller,
  );

  /// The parts of the page below each other, with room between them.
  static List<Widget> _apart(List<List<Widget>> parts) => [
    for (final (i, part) in parts.where((p) => p.isNotEmpty).indexed) ...[
      if (i > 0) const SizedBox(height: StageSpace.xl),
      ...part,
    ],
  ];

  /// In place of the card without an active play. Null where the page has
  /// something else to say; [alone] is it without other sections.
  Widget? _empty(BuildContext context, int archived, {required bool alone}) {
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
    if (!alone || controller.canEditScripts) return null;
    return const EmptyState(
      icon: Icons.menu_book_outlined,
      title: 'Noch kein Drehbuch freigegeben.',
      message: 'Sobald ein Stück freigegeben ist, liest und lernst du es hier.',
    );
  }
}

/// Where the own plays will be: what this is, who gets to see it, and the way
/// in.
class _NoPlayYet extends StatelessWidget {
  const _NoPlayYet({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) => RowSheet(
    leading: false,
    children: [
      Padding(
        padding: const EdgeInsets.all(StageSpace.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Hier schreibst du dein eigenes Stück. '
              '${seenUntilPublished(controller)}',
            ),
            const SizedBox(height: StageSpace.l),
            FilledButton.icon(
              key: const ValueKey('new-script'),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Neues Stück'),
              onPressed: () => writeNewScript(context, controller),
            ),
          ],
        ),
      ),
    ],
  );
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

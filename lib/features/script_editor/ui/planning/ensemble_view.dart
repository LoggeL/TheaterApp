import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../core/app_controller.dart';
import '../../../../shared/layout/breakpoints.dart';
import '../../../../shared/widgets.dart';
import '../../domain/planning/ensemble_plan.dart';
import '../../domain/planning/ensemble_words.dart';
import '../../domain/planning/scene_plan.dart' show sceneName;
import '../../domain/script_editor.dart';
import '../../domain/script_source.dart';
import 'ensemble_grid.dart';
import 'ensemble_hints.dart';
import 'ensemble_suggestions.dart';

/// Who plays what in which scene and what they do there, also without a line:
/// by person or by scene, a table where there is room for one.
class EnsembleView extends StatelessWidget {
  const EnsembleView({
    super.key,
    required this.editor,
    this.controller,
    required this.plan,
    required this.passed,
    required this.byScene,
    required this.onByScene,
    required this.onOpenBlock,
    required this.onOpenScene,
  });
  final ScriptEditor editor;
  final AppController? controller;
  final EnsemblePlan plan;
  final PassedNames passed;
  final bool byScene;
  final ValueChanged<bool> onByScene;
  final ValueChanged<String> onOpenBlock, onOpenScene;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: passed,
    builder: (context, _, _) => LayoutBuilder(
      builder: (context, box) => _page(context, box, passed.open(plan).length),
    ),
  );

  Widget _page(BuildContext context, BoxConstraints box, int names) {
    final table =
        box.maxWidth >= Breakpoints.rail && !StageText.isLarge(context);
    final margin = StageSpace.pageForWidth(box.maxWidth);
    if (plan.isEmpty) {
      return const Align(
        alignment: Alignment.topCenter,
        child: EmptyState(
          icon: Icons.groups_outlined,
          title: 'Noch ist niemand auf der Bühne',
          message:
              'Wer spricht oder in einer Regieanweisung vorkommt, steht '
              'dann hier.',
        ),
      );
    }
    if (table) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              margin,
              StageSpace.m,
              margin,
              StageSpace.m,
            ),
            child: Row(
              children: [
                _choice(),
                const SizedBox(width: StageSpace.l),
                Expanded(
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: StageSpace.s,
                    children: [
                      if (hintWords(plan) case final words
                          when words.isNotEmpty)
                        TextButton.icon(
                          onPressed: () => _hints(context),
                          icon: const Icon(Icons.info_outline_rounded),
                          label: Text(words),
                        ),
                      if (names > 0)
                        OutlinedButton.icon(
                          onPressed: () => _suggestions(context),
                          icon: const Icon(Icons.person_add_alt_rounded),
                          label: Text(suggestionWords(names)),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: byScene
                ? CustomScrollView(
                    key: const PageStorageKey('ensemble-scenes'),
                    slivers: _scenes(context, margin, table: true),
                  )
                : EnsembleGrid(
                    plan: plan,
                    margin: margin,
                    onOpenBlock: onOpenBlock,
                    onOpenScene: onOpenScene,
                  ),
          ),
        ],
      );
    }
    final side = (box.maxWidth - Breakpoints.readableWidth) / 2;
    final inset = side > margin ? side : margin;
    return CustomScrollView(
      key: PageStorageKey('ensemble-list-$byScene'),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(inset, StageSpace.m, inset, 0),
          sliver: SliverList.list(
            children: [
              _choice(),
              if (_waiting(context, names) case final rows
                  when rows.isNotEmpty) ...[
                const SizedBox(height: StageSpace.s),
                RowSheet(children: rows),
              ],
            ],
          ),
        ),
        if (byScene)
          ..._scenes(context, inset, table: false)
        else
          ..._people(context, inset),
      ],
    );
  }

  Widget _choice() => FilterChips<bool>(
    options: const [
      FilterOption(false, 'Nach Person'),
      FilterOption(true, 'Nach Szene'),
    ],
    selected: byScene,
    onSelected: onByScene,
  );

  void _hints(BuildContext context) =>
      showEnsembleHints(context, plan, onOpenBlock: onOpenBlock);
  void _suggestions(BuildContext context) => showCastSuggestions(
    context,
    editor: editor,
    controller: controller,
    passed: passed,
    onOpenBlock: onOpenBlock,
  );

  List<Widget> _waiting(BuildContext context, int names) => [
    if (names > 0)
      SheetRow(
        icon: Icons.person_add_alt_rounded,
        title: suggestionWords(names),
        onTap: () => _suggestions(context),
      ),
    if (hintWords(plan) case final words when words.isNotEmpty)
      SheetRow(
        icon: Icons.info_outline_rounded,
        iconColor: StageTheme.amber,
        title: words,
        onTap: () => _hints(context),
      ),
  ];

  // --------------------------------------------------------------- lists

  List<Widget> _people(BuildContext context, double side) => [
    for (final row in plan.people)
      ..._section(
        side,
        head: _Head(row.name, note: rolesWords(row)),
        rows: [
          if (row.stays.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: StageSpace.l),
              child: EmptyRow('Kommt in keiner Szene vor.'),
            ),
          for (final (:scene, :parts) in row.stays)
            for (final part in parts) _stay(scene, part),
        ],
      ),
    if (plan.open.isNotEmpty)
      for (final (i, row) in plan.open.indexed)
        ..._section(
          side,
          title: i == 0 ? 'Noch unbesetzt' : null,
          head: _Head(row.name),
          rows: [
            for (final (:scene, :parts) in row.stays)
              for (final part in parts) _stay(scene, part, role: false),
          ],
        ),
    const SliverToBoxAdapter(child: SizedBox(height: StageSpace.xxl)),
  ];

  Widget _stay(SourceScene scene, ScenePart part, {bool role = true}) =>
      SheetRow(
        title: role
            ? '${_short(scene)} · ${castName(part.role, part.cast?.origin)}'
            : sceneName(scene),
        subtitle: doingWords(part),
        titleMaxLines: null,
        onTap: () => onOpenBlock(part.blockId),
      );

  static String _short(SourceScene scene) => scene.number.trim().isEmpty
      ? sceneName(scene)
      : 'Szene ${scene.number.trim()}';

  List<Widget> _scenes(
    BuildContext context,
    double side, {
    required bool table,
  }) => [
    for (final scene in plan.scenes)
      ..._section(
        side,
        head: _Head(sceneName(scene.scene)),
        rows: [
          if (scene.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: StageSpace.l),
              child: EmptyRow('Noch ist hier niemand.'),
            ),
          for (final part in scene.parts)
            table
                ? _Line(
                    who: playerWords(part),
                    open: part.cast == null,
                    role: part.role.name,
                    doing: doingWords(part),
                    onTap: () => onOpenBlock(part.blockId),
                  )
                : SheetRow(
                    title: part.cast == null
                        ? part.role.name
                        : '${playerWords(part)} · ${part.role.name}',
                    subtitle: part.cast == null
                        ? 'Noch offen · ${doingWords(part)}'
                        : doingWords(part),
                    titleMaxLines: null,
                    onTap: () => onOpenBlock(part.blockId),
                  ),
          for (final group in scene.groups)
            table
                ? _Line(
                    who: groupMembers(group),
                    role: group.name,
                    doing: groupWords(group),
                    onTap: () => onOpenBlock(group.blockId),
                  )
                : SheetRow(
                    title: group.name,
                    subtitle: [
                      if (group.parts.isNotEmpty) groupMembers(group),
                      groupWords(group),
                    ].join('\n'),
                    onTap: () => onOpenBlock(group.blockId),
                  ),
        ],
      ),
    const SliverToBoxAdapter(child: SizedBox(height: StageSpace.xxl)),
  ];

  static List<Widget> _section(
    double side, {
    String? title,
    required Widget head,
    required List<Widget> rows,
  }) => [
    SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: side),
      sliver: SliverToBoxAdapter(
        child: title == null
            ? head
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [SectionHead(title), head],
              ),
      ),
    ),
    SliverRowSheet.builder(
      leading: false,
      padding: EdgeInsets.symmetric(horizontal: side),
      itemCount: rows.length,
      itemBuilder: (context, i) => rows[i],
    ),
  ];
}

/// Above the rows of a person or scene.
class _Head extends StatelessWidget {
  const _Head(this.title, {this.note = ''});
  final String title, note;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        StageSpace.xs,
        StageSpace.l,
        StageSpace.xs,
        StageSpace.s,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: WholeText(
              title,
              style: StageText.rowStrong.copyWith(color: scheme.onSurface),
            ),
          ),
          if (note.isNotEmpty)
            WholeText(
              note,
              style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}

/// One line of the table by scene.
class _Line extends StatelessWidget {
  const _Line({
    required this.who,
    this.open = false,
    required this.role,
    required this.doing,
    required this.onTap,
  });
  final String who, role, doing;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = StageText.note.copyWith(color: scheme.onSurface);
    return MergeSemantics(
      child: InkWell(
        borderRadius: StageRadius.controlAll,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: StageSpace.l,
            vertical: 13,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                flex: 5,
                child: Text(
                  who,
                  style: open
                      ? text.copyWith(color: scheme.onSurfaceVariant)
                      : StageText.chip.copyWith(color: scheme.onSurface),
                ),
              ),
              const SizedBox(width: StageSpace.l),
              Expanded(flex: 4, child: Text(role, style: text)),
              const SizedBox(width: StageSpace.l),
              Expanded(flex: 11, child: Text(doing, style: text)),
            ],
          ),
        ),
      ),
    );
  }
}

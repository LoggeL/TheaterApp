import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../../domain/planning/ensemble_plan.dart';
import '../../domain/planning/ensemble_words.dart';
import '../../domain/planning/scene_plan.dart' show sceneName;
import '../../domain/script_source.dart';

/// Persons down, scenes across: who is what where, and what they do there.
/// Names and scenes stay in sight; only the rows in sight are built.
class EnsembleGrid extends StatefulWidget {
  const EnsembleGrid({
    super.key,
    required this.plan,
    required this.margin,
    required this.onOpenBlock,
    required this.onOpenScene,
  });
  final EnsemblePlan plan;
  final double margin;
  final ValueChanged<String> onOpenBlock, onOpenScene;

  @override
  State<EnsembleGrid> createState() => _EnsembleGridState();
}

class _EnsembleGridState extends State<EnsembleGrid> {
  final _across = ScrollController(), _down = ScrollController();

  static const _names = 190.0, _least = 168.0, _most = 280.0;

  @override
  void dispose() {
    _across.dispose();
    _down.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan, scheme = Theme.of(context).colorScheme;
    final scenes = [for (final s in plan.scenes) s.scene];
    final rows = <Widget>[
      for (final row in plan.people) _row(row, scenes),
      if (plan.open.isNotEmpty)
        _pinned(
          Padding(
            padding: const EdgeInsets.fromLTRB(
              StageSpace.m,
              StageSpace.xl,
              StageSpace.m,
              StageSpace.s,
            ),
            child: Semantics(
              header: true,
              child: Text(
                'Noch unbesetzt',
                style: StageText.section.copyWith(color: scheme.onSurface),
              ),
            ),
          ),
          width: 320,
        ),
      for (final row in plan.open) _row(row, scenes),
    ];
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: widget.margin),
      child: LayoutBuilder(
        builder: (context, box) {
          final cell = ((box.maxWidth - _names) / math.max(1, scenes.length))
              .clamp(_least, _most);
          return _GridWidth(
            cell: cell,
            child: Scrollbar(
              controller: _across,
              child: SingleChildScrollView(
                controller: _across,
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: math.max(box.maxWidth, _names + cell * scenes.length),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _heads(scenes),
                      Expanded(
                        child: ListView.builder(
                          controller: _down,
                          padding: const EdgeInsets.only(
                            bottom: StageSpace.xxl,
                          ),
                          itemCount: rows.length,
                          itemBuilder: (context, i) => rows[i],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Stays at the left edge however far the scenes are moved.
  Widget _pinned(Widget child, {double width = _names}) => ListenableBuilder(
    listenable: _across,
    builder: (context, child) => Transform.translate(
      offset: Offset(_across.hasClients ? _across.offset : 0, 0),
      child: child,
    ),
    child: Align(
      alignment: AlignmentDirectional.topStart,
      widthFactor: 1,
      child: SizedBox(width: width, child: child),
    ),
  );

  Widget _heads(List<SourceScene> scenes) => _Frame(
    strong: true,
    name: _pinned(const _Name('Person')),
    cells: [
      for (final (i, scene) in scenes.indexed)
        Tooltip(
          message: sceneName(scene),
          child: InkWell(
            onTap: () => widget.onOpenScene(scene.id),
            child: _SceneHead(scene, i),
          ),
        ),
    ],
  );

  Widget _row(PlanRow row, List<SourceScene> scenes) {
    final stays = {for (final stay in row.stays) stay.scene.id: stay.parts};
    return _Frame(
      name: _pinned(
        _Name(
          row.name,
          note: row.isOpen ? '' : rolesWords(row),
          apart: row.isOpen,
        ),
      ),
      cells: [
        for (final scene in scenes)
          switch (stays[scene.id]) {
            null => null,
            final parts => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, part) in parts.indexed)
                  // The last one fills the cell.
                  Flexible(
                    flex: i == parts.length - 1 ? 1 : 0,
                    fit: FlexFit.tight,
                    child: _Cell(
                      part: part,
                      role: !row.isOpen,
                      label: '${row.name}, ${sceneName(scene)}',
                      onTap: () => widget.onOpenBlock(part.blockId),
                    ),
                  ),
              ],
            ),
          },
      ],
    );
  }
}

class _GridWidth extends InheritedWidget {
  const _GridWidth({required this.cell, required super.child});
  final double cell;
  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_GridWidth>()!.cell;
  @override
  bool updateShouldNotify(_GridWidth old) => old.cell != cell;
}

/// A row as high as the fullest of its cells.
class _Frame extends StatelessWidget {
  const _Frame({required this.name, required this.cells, this.strong = false});
  final Widget name;
  final List<Widget?> cells;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final line = BorderSide(
      color: Theme.of(
        context,
      ).colorScheme.outlineVariant.withValues(alpha: strong ? 1 : .6),
    );
    final cell = _GridWidth.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(border: Border(bottom: line)),
      child: IntrinsicHeight(
        child: Stack(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(width: _EnsembleGridState._names),
                for (final child in cells)
                  Container(
                    width: cell,
                    decoration: BoxDecoration(
                      border: BorderDirectional(start: line),
                    ),
                    child: child,
                  ),
              ],
            ),
            // On top of what is moved below it.
            name,
          ],
        ),
      ),
    );
  }
}

class _Name extends StatelessWidget {
  const _Name(this.name, {this.note = '', this.apart = false});
  final String name, note;

  /// Level with cells of one line.
  final bool apart;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    return ColoredBox(
      color: theme.scaffoldBackgroundColor,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: StageSpace.m,
          vertical: apart ? 13 : 10,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name, style: StageText.chip.copyWith(color: scheme.onSurface)),
            if (note.isNotEmpty)
              Text(
                note,
                style: StageText.small.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SceneHead extends StatelessWidget {
  const _SceneHead(this.scene, this.index);
  final SourceScene scene;
  final int index;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: StageSpace.m,
        vertical: 10,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Szene ${scene.number.trim().isEmpty ? index + 1 : scene.number}',
            style: StageText.chip.copyWith(color: scheme.onSurface),
          ),
          if (scene.title.trim().isNotEmpty)
            Text(
              scene.title.trim(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: StageText.small.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
        ],
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({
    required this.part,
    required this.role,
    required this.label,
    required this.onTap,
  });
  final ScenePart part;

  /// Whether to say as what.
  final bool role;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final doing = doingWords(part);
    final name = castName(part.role, part.cast?.origin);
    return Semantics(
      button: true,
      label: '$label${role ? ', $name' : ''}, $doing',
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: part.actions.isEmpty ? '' : doing,
        excludeFromSemantics: true,
        waitDuration: const Duration(milliseconds: 500),
        constraints: const BoxConstraints(maxWidth: 360),
        child: Material(
          // Who speaks stands out from who is only there.
          color: part.lines > 0
              ? StageTheme.orange.withValues(
                  alpha: theme.brightness == Brightness.dark ? .18 : .1,
                )
              : Colors.transparent,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: StageSpace.m,
                vertical: role ? 10 : 14,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (role)
                    Text(
                      name,
                      style: StageText.chip.copyWith(color: scheme.onSurface),
                    ),
                  Text(
                    doing,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: StageText.small.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

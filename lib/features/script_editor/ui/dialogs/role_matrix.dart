import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../../domain/planning/script_timeline.dart' show playingTime;
import '../../domain/script_source.dart';
import '../workspace/workbench.dart';

/// Which role speaks how much in which scene.
Future<void> showRoleMatrix(BuildContext context, Workbench bench) {
  bench.insight.catchUp();
  return showDialog<void>(
    context: context,
    builder: (_) => _RoleMatrixDialog(bench: bench),
  );
}

class _RoleMatrixDialog extends StatefulWidget {
  const _RoleMatrixDialog({required this.bench});
  final Workbench bench;

  @override
  State<_RoleMatrixDialog> createState() => _RoleMatrixDialogState();
}

class _RoleMatrixDialogState extends State<_RoleMatrixDialog> {
  final _across = ScrollController(), _headAcross = ScrollController();

  @override
  void initState() {
    super.initState();
    _across.addListener(() => _headAcross.jumpTo(_across.offset));
  }

  @override
  void dispose() {
    _across.dispose();
    _headAcross.dispose();
    super.dispose();
  }

  void _open(String sceneId) {
    Navigator.pop(context);
    widget.bench.openScene(sceneId);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final bench = widget.bench, insight = bench.insight;
    final scenes = [
      for (final scene in bench.desk.scenes)
        if (!scene.parked) scene,
    ];
    final roles = [...bench.desk.roles]
      ..sort((a, b) {
        final (x, y) = (insight.role(a.id)?.words, insight.role(b.id)?.words);
        return (y ?? 0).compareTo(x ?? 0);
      });
    final scaler = MediaQuery.textScalerOf(context);
    final small = MediaQuery.sizeOf(context).width < 600;
    final names = scaler.scale(small ? 96 : 150).clamp(80.0, 240.0);
    final cell = scaler.scale(44).clamp(44.0, 88.0);
    final row = scaler.scale(40).clamp(40.0, 80.0);
    var most = 1;
    for (final scene in insight.statistics.scenes) {
      for (final lines in scene.linesByRole.values) {
        if (lines > most) most = lines;
      }
    }
    final line = BorderSide(color: scheme.outlineVariant.withValues(alpha: .6));
    Widget name(String text, {String? note, TextStyle? style}) => SizedBox(
      width: names,
      height: row,
      child: Padding(
        padding: const EdgeInsets.only(right: StageSpace.s),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style ?? StageText.chip,
          ),
        ),
      ),
    );
    return AlertDialog(
      title: const Text('Wer ist in welcher Szene?'),
      contentPadding: const EdgeInsets.fromLTRB(
        StageSpace.xl,
        StageSpace.m,
        StageSpace.s,
        0,
      ),
      content: SizedBox(
        width: names + cell * scenes.length + 40,
        child: roles.isEmpty || scenes.isEmpty
            ? const Text('Noch gibt es keine Szenen mit Rollen.')
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Zahlen sind Sprechzeilen. Eine Szene antippen springt '
                    'dorthin.',
                    style: StageText.note.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: StageSpace.s),
                  Row(
                    children: [
                      name('Szene', style: StageText.chip),
                      Expanded(
                        child: SingleChildScrollView(
                          controller: _headAcross,
                          scrollDirection: Axis.horizontal,
                          physics: const NeverScrollableScrollPhysics(),
                          child: Row(
                            children: [
                              for (final (i, scene) in scenes.indexed)
                                _SceneHead(
                                  width: cell,
                                  height: row,
                                  scene: scene,
                                  index: i,
                                  time: playingTime(
                                    insight.scene(scene.id)?.duration ??
                                        Duration.zero,
                                  ),
                                  onTap: () => _open(scene.id),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Column(
                            children: [
                              for (final role in roles) name(role.name),
                            ],
                          ),
                          Expanded(
                            child: Scrollbar(
                              controller: _across,
                              child: SingleChildScrollView(
                                controller: _across,
                                scrollDirection: Axis.horizontal,
                                child: Column(
                                  children: [
                                    for (final role in roles)
                                      Row(
                                        children: [
                                          for (final scene in scenes)
                                            _Cell(
                                              width: cell,
                                              height: row,
                                              border: line,
                                              lines:
                                                  insight
                                                      .scene(scene.id)
                                                      ?.linesByRole[role.id] ??
                                                  0,
                                              most: most,
                                              label:
                                                  '${role.name}, ${bench.desk.sceneName(scene)}',
                                            ),
                                        ],
                                      ),
                                    const SizedBox(height: StageSpace.m),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Schließen'),
        ),
      ],
    );
  }
}

class _SceneHead extends StatelessWidget {
  const _SceneHead({
    required this.width,
    required this.height,
    required this.scene,
    required this.index,
    required this.time,
    required this.onTap,
  });
  final double width, height;
  final SourceScene scene;
  final int index;
  final String time;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: '${scene.title.isEmpty ? 'Ohne Titel' : scene.title}, $time',
    child: InkWell(
      onTap: onTap,
      borderRadius: StageRadius.controlAll,
      child: SizedBox(
        width: width,
        height: height,
        child: Center(
          child: Text(
            scene.number.isEmpty ? '${index + 1}' : scene.number,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: StageText.chip,
          ),
        ),
      ),
    ),
  );
}

class _Cell extends StatelessWidget {
  const _Cell({
    required this.width,
    required this.height,
    required this.border,
    required this.lines,
    required this.most,
    required this.label,
  });
  final double width, height;
  final BorderSide border;
  final int lines, most;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Semantics(
      label: '$label: ${lines == 1 ? '1 Zeile' : '$lines Zeilen'}',
      excludeSemantics: true,
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          border: Border(top: border, left: border),
          color: lines == 0
              ? null
              : StageTheme.orange.withValues(
                  alpha: (dark ? .16 : .1) + (dark ? .34 : .32) * lines / most,
                ),
        ),
        alignment: Alignment.center,
        child: lines == 0
            ? null
            : Text(
                '$lines',
                style: StageText.chip.copyWith(
                  color: theme.colorScheme.onSurface,
                ),
              ),
      ),
    );
  }
}

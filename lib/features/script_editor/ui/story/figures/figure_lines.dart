import 'package:flutter/material.dart';

import '../../../domain/planning/printouts.dart';
import '../../../domain/planning/scene_plan.dart';
import '../../../domain/planning/script_timeline.dart';
import '../../../domain/script_source.dart';
import '../../planning/planning_parts.dart' show spokenSpan;
import '../kit/kit.dart';
import 'figures_memory.dart';
import 'played_cast.dart';
import 'sheet_part.dart';

/// The role in the play, below its sheet: how much it says, who it meets, and
/// all its lines in a row, to hear whether it keeps its tone. A group of
/// slivers; only the lines in view are built, and none of them again while
/// somebody writes on the sheet.
class FigureLines extends StatefulWidget {
  const FigureLines({
    super.key,
    required this.story,
    required this.character,
    required this.cast,
  });
  final StoryDesk story;
  final Character character;
  final PlayedCast cast;

  @override
  State<FigureLines> createState() => _FigureLinesState();
}

class _FigureLinesState extends State<FigureLines> {
  late final _memory = FiguresMemory.of(widget.story);

  /// Only the scenes with this other role.
  String? _with;

  /// As built last, kept until something in it changes.
  Widget? _shown;

  @override
  void didUpdateWidget(FigureLines oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.character, widget.character)) _shown = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shown = null;
  }

  void _show(VoidCallback change) => setState(() {
    change();
    _shown = null;
  });

  @override
  Widget build(BuildContext context) {
    // Colours and text size, on which all of it depends.
    Theme.of(context);
    MediaQuery.textScalerOf(context);
    return _shown ??= _build(context);
  }

  Widget _build(BuildContext context) {
    final character = widget.character;
    final partner = character.shared
        .where((s) => s.role.id == _with)
        .firstOrNull;
    final within = partner == null
        ? null
        : {for (final s in partner.scenes) s.id};
    // Headings of the scenes and the lines below them.
    final scenes = {for (final s in widget.cast.scenes) s.id: s};
    final rows = <Object>[];
    String? sceneId;
    var count = 0;
    for (final line in character.lines) {
      final scene = scenes[line.block.sceneId];
      if (scene == null || within != null && !within.contains(scene.id)) {
        continue;
      }
      if (sceneId != scene.id) rows.add(scene);
      sceneId = scene.id;
      rows.add(line);
      count++;
    }
    return SliverMainAxisGroup(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: StageSpace.s),
          sliver: SliverToBoxAdapter(
            child: _head(context, partner == null ? null : count),
          ),
        ),
        SliverList.builder(
          itemCount: rows.length,
          itemBuilder: (context, i) => switch (rows[i]) {
            final SourceScene scene => _SceneRow(
              scene: scene,
              first: i == 0,
              onOpen: () =>
                  goFrom(context, () => widget.story.openScene(scene.id)),
            ),
            final CharacterLine line => _LineRow(
              line: line,
              roles: widget.cast.roles,
              self: character.role.id,
              cue: _memory.cues,
              onOpen: () =>
                  goFrom(context, () => widget.story.openBlock(line.block.id)),
            ),
            _ => null,
          },
        ),
      ],
    );
  }

  Widget _head(BuildContext context, int? shown) {
    final scheme = Theme.of(context).colorScheme;
    final character = widget.character;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    String numbersOf(List<SourceScene> scenes) =>
        sceneNumbers(scenes, widget.cast.scenes);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetPart(
          'Im Stück',
          children: [
            Text(
              character.lines.isEmpty
                  ? 'Noch ohne Text'
                  : [
                      Fmt.count(character.lines.length, 'Zeile', 'Zeilen'),
                      Fmt.count(character.words, 'Wort', 'Wörter'),
                      Fmt.count(character.scenes.length, 'Szene', 'Szenen'),
                      '${aboutTime(character.speaking)} Sprechzeit',
                    ].join(' · '),
              style: quiet,
            ),
            if (character.silent.isNotEmpty)
              Text(
                'Ohne Text in Szene ${numbersOf(character.silent)}',
                style: quiet,
              ),
            if (character.apart.isNotEmpty && character.apart.length <= 12)
              Text(
                'Nie zusammen mit '
                '${character.apart.map((r) => r.name).join(', ')}',
                style: quiet,
              ),
          ],
        ),
        if (character.shared.isNotEmpty)
          SheetPart(
            'Gemeinsame Szenen',
            children: [
              FilterChips<String?>(
                options: [
                  const FilterOption(null, 'Alle'),
                  for (final shared in character.shared)
                    FilterOption(
                      shared.role.id,
                      '${shared.role.name}: ${numbersOf(shared.scenes)}',
                    ),
                ],
                selected: _with,
                onSelected: (id) => _show(() => _with = id),
              ),
            ],
          ),
        if (character.lines.isNotEmpty)
          SectionHead(
            'Alle Zeilen',
            count: shown,
            top: StageSpace.xxl,
            trailing: ChoiceChip(
              label: const Text('Stichworte'),
              tooltip: 'Zeigt, was vor jeder Zeile gesagt wird',
              labelStyle: StageText.chip.copyWith(color: scheme.onSurface),
              selected: _memory.cues,
              onSelected: (value) => _show(() => _memory.cues = value),
            ),
          ),
      ],
    );
  }
}

class _SceneRow extends StatelessWidget {
  const _SceneRow({
    required this.scene,
    required this.first,
    required this.onOpen,
  });
  final SourceScene scene;
  final bool first;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: first ? 0 : StageSpace.m),
    child: MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          borderRadius: StageRadius.controlAll,
          onTap: onOpen,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              heightFactor: 1,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: StageSpace.s),
                child: Text(
                  sceneName(scene),
                  style: StageText.chip.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _LineRow extends StatelessWidget {
  const _LineRow({
    required this.line,
    required this.roles,
    required this.self,
    required this.cue,
    required this.onOpen,
  });
  final CharacterLine line;
  final Map<String, SourceRole> roles;
  final String self;
  final bool cue;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final block = line.block, before = cue ? line.cue : null;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final others = [
      for (final id in block.roles)
        if (id != self) roles[id]?.name ?? id,
    ];
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          borderRadius: StageRadius.controlAll,
          onTap: onOpen,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: StageSpace.s,
                vertical: 9,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (before != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(
                        '${speakersOf(before, roles)}: ${cueWords(before.text)}',
                        style: quiet,
                      ),
                    ),
                  if (others.isNotEmpty)
                    Text('mit ${others.join(', ')}', style: quiet),
                  Text.rich(
                    spokenSpan(
                      block.text,
                      aside: TextStyle(
                        fontStyle: FontStyle.italic,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.5,
                      letterSpacing: 0,
                      color: scheme.onSurface,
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

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../domain/story/structures.dart';
import '../kit/kit.dart';
import 'arc_geometry.dart' show slopesOf;

/// What to do with a structure. [use] adds its steps, and the acts where
/// there are none; the others only change which curve the arc is held
/// against.
enum StructureChoice { use, compare, remove }

typedef StructurePick = ({StoryStructure structure, StructureChoice choice});

/// Shows the structures to begin with: a sheet on phones, a dialog on wider
/// windows. Returns null when nothing was decided.
Future<StructurePick?> pickStructure(BuildContext context, StoryBook book) {
  final size = MediaQuery.sizeOf(context);
  final picker = _StructurePicker(book: book);
  if (size.width < Breakpoints.compact) {
    return showModalBottomSheet<StructurePick>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => SizedBox(height: size.height * .88, child: picker),
    );
  }
  return showDialog<StructurePick>(
    context: context,
    builder: (_) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 680,
        height: math.min(size.height * .88, 820),
        child: Padding(
          padding: const EdgeInsets.only(top: StageSpace.l),
          child: picker,
        ),
      ),
    ),
  );
}

/// Whether using [structure] once more would add something.
bool lacksSomething(StoryBook book, StoryStructure structure) {
  final titles = {
    for (final beat in book.beats) beat.title.trim().toLowerCase(),
  };
  for (final (i, step) in structure.steps.indexed) {
    final id = ':${structure.id}:${i + 1}';
    if (!titles.contains(step.title.toLowerCase()) &&
        !book.beats.any((beat) => beat.id.endsWith(id))) {
      return true;
    }
  }
  return book.acts.isEmpty && hasRoomForActs(book, structure);
}

/// Whether there are scenes enough to say where the acts of [structure]
/// begin.
bool hasRoomForActs(StoryBook book, StoryStructure structure) =>
    book.scenes.length >= structure.acts.length * 2;

class _StructurePicker extends StatefulWidget {
  const _StructurePicker({required this.book});
  final StoryBook book;

  @override
  State<_StructurePicker> createState() => _StructurePickerState();
}

class _StructurePickerState extends State<_StructurePicker> {
  late final StoryStructure? _now = structureOf(widget.book);

  /// The one whose steps are shown.
  String? _open;

  void _done(StoryStructure structure, StructureChoice choice) =>
      Navigator.pop(context, (structure: structure, choice: choice));

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(StageSpace.xl, 0, StageSpace.m, 0),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.34,
                    child: const Text('Vorlagen', style: StageText.section),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Schließen',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              StageSpace.xl,
              0,
              StageSpace.xl,
              StageSpace.xl,
            ),
            children: [
              Text(
                'Ein Gerüst für den Anfang, keine Vorschrift. Alles, was eine '
                'Vorlage anlegt, kannst du umschreiben, verschieben und '
                'löschen.',
                style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: StageSpace.s),
              for (final (i, structure) in storyStructures.indexed) ...[
                if (i > 0) Divider(height: 1, color: scheme.outlineVariant),
                _entry(context, structure),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _entry(BuildContext context, StoryStructure structure) {
    final scheme = Theme.of(context).colorScheme;
    final open = _open == structure.id, now = _now?.id == structure.id;
    final large = StageText.isLarge(context);
    final curve = StructureCurve(structure, chosen: now);
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: structure.name),
              if (now)
                TextSpan(
                  text: '  gewählt',
                  style: StageText.small.copyWith(color: scheme.primary),
                ),
            ],
          ),
          style: StageText.rowStrong.copyWith(color: scheme.onSurface),
        ),
        const SizedBox(height: StageSpace.xs),
        Text(
          structure.about,
          style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
    return Column(
      key: ValueKey(structure.id),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          button: true,
          expanded: open,
          selected: now,
          label: '${structure.name}. ${structure.about}',
          onTap: () => _toggle(structure),
          excludeSemantics: true,
          child: InkWell(
            borderRadius: StageRadius.controlAll,
            onTap: () => _toggle(structure),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: StageSpace.l),
              child: large
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(height: 56, child: curve),
                        const SizedBox(height: StageSpace.s),
                        words,
                      ],
                    )
                  : Row(
                      children: [
                        SizedBox(width: 104, height: 56, child: curve),
                        const SizedBox(width: StageSpace.l),
                        Expanded(child: words),
                        const SizedBox(width: StageSpace.s),
                        Icon(
                          open
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          color: scheme.onSurfaceVariant,
                        ),
                      ],
                    ),
            ),
          ),
        ),
        if (open) ...[
          _Preview(structure),
          const SizedBox(height: StageSpace.l),
          _buttons(context, structure, now: now),
          const SizedBox(height: StageSpace.xl),
        ],
      ],
    );
  }

  void _toggle(StoryStructure structure) =>
      setState(() => _open = _open == structure.id ? null : structure.id);

  Widget _buttons(
    BuildContext context,
    StoryStructure structure, {
    required bool now,
  }) {
    final book = widget.book, lacks = lacksSomething(book, structure);
    final steps = Fmt.count(structure.steps.length, 'Schritt', 'Schritte');
    final adds = book.acts.isNotEmpty
        ? 'Legt $steps im Hauptstrang an. Was du schon hast, auch die Akte, '
              'bleibt.'
        : hasRoomForActs(book, structure)
        ? 'Legt $steps im Hauptstrang und '
              '${Fmt.count(structure.acts.length, 'Akt', 'Akte')} an. Was du '
              'schon hast, bleibt.'
        : 'Legt $steps im Hauptstrang an. Für die Akte sind es noch zu wenige '
              'Szenen, die kannst du später ergänzen.';
    final text = now
        ? lacks
              ? 'Etwas aus dieser Vorlage fehlt in deinem Stück. Wer es '
                    'braucht, kann es ergänzen.'
              : 'Alle Schritte stehen in deinem Stück.'
        : _now != null
        ? 'Beim Wechseln ändert sich nur die Kurve hinter deinem Bogen. '
              'Schritte und Akte bleiben, wie sie sind.'
        : adds;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          text,
          style: StageText.note.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: StageSpace.m),
        Wrap(
          spacing: StageSpace.s,
          runSpacing: StageSpace.s,
          children: [
            if (now) ...[
              if (lacks)
                FilledButton(
                  onPressed: () => _done(structure, StructureChoice.use),
                  child: const Text('Fehlendes ergänzen'),
                ),
              TextButton(
                onPressed: () => _done(structure, StructureChoice.remove),
                child: const Text('Vorlage entfernen'),
              ),
            ] else if (_now != null) ...[
              FilledButton(
                onPressed: () => _done(structure, StructureChoice.compare),
                child: const Text('Wechseln'),
              ),
              if (lacks)
                TextButton(
                  onPressed: () => _done(structure, StructureChoice.use),
                  child: const Text(
                    'Wechseln und Schritte anlegen',
                    textAlign: TextAlign.center,
                  ),
                ),
            ] else
              FilledButton(
                onPressed: () => _done(structure, StructureChoice.use),
                child: const Text('Verwenden'),
              ),
          ],
        ),
      ],
    );
  }
}

/// The steps of a structure, act by act.
class _Preview extends StatelessWidget {
  const _Preview(this.structure);
  final StoryStructure structure;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final acts = structure.acts;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, act) in acts.indexed) ...[
          Padding(
            padding: EdgeInsets.only(
              top: i == 0 ? 0 : StageSpace.m,
              bottom: StageSpace.xs,
            ),
            child: Text(
              '${i + 1}. ${act.title}',
              style: StageText.chip.copyWith(color: scheme.primary),
            ),
          ),
          for (final step in structure.steps)
            if (step.at >= act.at &&
                (i + 1 == acts.length || step.at < acts[i + 1].at))
              Padding(
                padding: const EdgeInsets.only(bottom: StageSpace.s),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${step.title}. ',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                      ),
                      TextSpan(text: step.hint),
                    ],
                  ),
                  style: quiet,
                ),
              ),
        ],
      ],
    );
  }
}

/// The curve of a structure, small, with a hairline where an act begins.
/// Says nothing to a screen reader.
class StructureCurve extends StatelessWidget {
  const StructureCurve(this.structure, {super.key, this.chosen = false});
  final StoryStructure structure;
  final bool chosen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CustomPaint(
      size: Size.infinite,
      painter: _CurvePainter(
        structure: structure,
        line: chosen ? scheme.primary : scheme.onSurfaceVariant,
        wash: (chosen ? scheme.primary : scheme.onSurface).withValues(
          alpha: .08,
        ),
        edge: scheme.onSurface.withValues(alpha: .18),
      ),
    );
  }
}

class _CurvePainter extends CustomPainter {
  _CurvePainter({
    required this.structure,
    required this.line,
    required this.wash,
    required this.edge,
  });
  final StoryStructure structure;
  final Color line, wash, edge;

  @override
  void paint(Canvas canvas, Size size) {
    const inset = 4.0;
    final width = size.width - inset * 2, height = size.height - inset * 2;
    double x(double at) => inset + width * at;
    double y(double tension) => inset + height * (5 - tension) / 4;
    for (final act in structure.acts.skip(1)) {
      final at = x(act.at).roundToDouble() + .5;
      canvas.drawLine(
        Offset(at, 0),
        Offset(at, size.height),
        Paint()..color = edge,
      );
    }
    final xs = [for (final step in structure.steps) x(step.at)],
        ys = [for (final step in structure.steps) y(step.tension)];
    final slopes = slopesOf(xs, ys);
    final path = Path()..moveTo(xs.first, ys.first);
    for (var i = 0; i + 1 < xs.length; i++) {
      final third = (xs[i + 1] - xs[i]) / 3;
      path.cubicTo(
        xs[i] + third,
        ys[i] + slopes[i] * third,
        xs[i + 1] - third,
        ys[i + 1] - slopes[i + 1] * third,
        xs[i + 1],
        ys[i + 1],
      );
    }
    canvas
      ..drawPath(
        Path.from(path)
          ..lineTo(xs.last, size.height)
          ..lineTo(xs.first, size.height)
          ..close(),
        Paint()..color = wash,
      )
      ..drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 2
          ..color = line,
      );
  }

  @override
  bool shouldRepaint(_CurvePainter old) =>
      old.structure != structure || old.line != line || old.edge != edge;
}

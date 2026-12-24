part of 'strand_list.dart';

/// Takes a step that is let go above or below [line].
class _Target extends StatefulWidget {
  const _Target({
    super.key,
    required this.list,
    required this.line,
    required this.child,
  });
  final _StrandListState list;
  final _Line line;
  final Widget child;

  @override
  State<_Target> createState() => _TargetState();
}

class _TargetState extends State<_Target> {
  bool? _before;

  /// Only another step has two sides.
  bool _sideOf(Offset position) {
    if (widget.line is! _StepLine) return false;
    final box = context.findRenderObject()! as RenderBox;
    return box.globalToLocal(position).dy < box.size.height / 2;
  }

  @override
  Widget build(BuildContext context) => DragTarget<Carried>(
    onWillAcceptWithDetails: (details) => switch (widget.line) {
      _StepLine(:final item) => item.id != details.data.id,
      _ => true,
    },
    onMove: (details) {
      final before = _sideOf(details.offset);
      if (before != _before) setState(() => _before = before);
    },
    onLeave: (_) => setState(() => _before = null),
    onAcceptWithDetails: (details) {
      final before = _sideOf(details.offset);
      setState(() => _before = null);
      widget.list._drop(details.data, widget.line, before: before);
    },
    builder: (context, over, _) => CustomPaint(
      foregroundPainter: over.isEmpty || _before == null
          ? null
          : _DropLine(
              above: _before!,
              color: Theme.of(context).colorScheme.primary,
            ),
      child: widget.child,
    ),
  );
}

class _DropLine extends CustomPainter {
  const _DropLine({required this.above, required this.color});
  final bool above;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final y = above ? 0.0 : size.height;
    canvas.drawLine(
      Offset(0, y),
      Offset(size.width - StageSpace.m, y),
      Paint()
        ..color = color
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_DropLine old) => above != old.above || color != old.color;
}

/// The thread of a strand down the left edge, with a knot at each step.
class _RailPainter extends CustomPainter {
  const _RailPainter({
    required this.color,
    this.above = true,
    this.below = true,
    this.knot,
    this.rests = false,
  });
  final Color color;
  final bool above, below;

  /// Where the step is tied to it; hollow while it has no scene.
  final double? knot;
  final bool rests;

  static const _x = 5.0;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = knot ?? size.height / 2;
    final from = above ? 0.0 : middle, to = below ? size.height : middle;
    final paint = Paint()
      ..color = color
      ..strokeWidth = rests ? 1.5 : 2;
    if (rests) {
      for (var y = from + 2; y < to; y += 7) {
        canvas.drawLine(Offset(_x, y), Offset(_x, y + 2.5), paint);
      }
    } else {
      canvas.drawLine(Offset(_x, from), Offset(_x, to), paint);
    }
    if (knot case final y?) {
      canvas.drawCircle(Offset(_x, y), 4.5, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_RailPainter old) =>
      color != old.color ||
      above != old.above ||
      below != old.below ||
      knot != old.knot ||
      rests != old.rests;
}

/// The name of a strand with its question; opens its page.
class _StrandTitle extends StatelessWidget {
  const _StrandTitle({
    required this.list,
    required this.map,
    required this.strand,
  });
  final _StrandListState list;
  final StrandMap map;

  /// '' for the steps without one.
  final String strand;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final card = map.book.card(strand), writer = list._writer;
    final writing = writer.isWriting(strand) ? writer.now : null;
    final style = StageText.section.copyWith(color: scheme.onSurface);
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final question = card?['question'].trim() ?? '';
    final color =
        card?.color ??
        (writing == null
            ? ''
            : nextColor([for (final s in map.book.strands) s.color]));
    final name = strandName(map, strand), facts = strandFacts(map, strand);
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (writing != null)
          FieldFrame(
            focus: writing.focus,
            child: InlineField(
              key: writing.field,
              value: writing.isNew ? writing.text : card?.title ?? writing.text,
              label: 'Name des Strangs',
              hint: 'Wie heißt der Strang?',
              style: style,
              focusNode: writing.focus,
              maxLength: cardFieldLimit('title'),
              onChanged: (text) => writer.change(writing, text),
              onEnter: () => list._next(writing),
            ),
          )
        else
          Text(name, style: style),
        if (question.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(question, style: quiet.copyWith(fontSize: 14)),
        ],
        if (writing == null) ...[
          const SizedBox(height: 2),
          Text(facts, style: quiet),
        ],
      ],
    );
    final body = Padding(
      padding: const EdgeInsets.symmetric(vertical: StageSpace.s),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 28,
            child: card == null && writing == null
                ? null
                : Padding(
                    padding: EdgeInsets.only(
                      top:
                          MediaQuery.textScalerOf(context).scale(10.6) -
                          5 +
                          (writing == null ? 0 : StageSpace.s),
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: StoryDot(color),
                    ),
                  ),
          ),
          Expanded(child: words),
        ],
      ),
    );
    void open() => list._desk.strand.value = strand;
    return Padding(
      padding: const EdgeInsets.only(left: _tickInset, top: StageSpace.l),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: writing != null || card == null
                ? body
                : Semantics(
                    container: true,
                    button: true,
                    label: [
                      'Strang',
                      name,
                      if (question.isNotEmpty) question,
                      facts,
                    ].join(', '),
                    onTap: open,
                    excludeSemantics: true,
                    child: InkWell(
                      borderRadius: StageRadius.controlAll,
                      onTap: open,
                      child: body,
                    ),
                  ),
          ),
          if (card != null && writing == null)
            MoreMenu(
              tooltip: 'Mehr zu $name',
              items: () => list._actions.ofStrand(
                list._map,
                card,
                onOpen: open,
                onRename: () => writer.edit(card),
                onAdd: () => writer.step(strand: strand, scene: ''),
              ),
            ),
        ],
      ),
    );
  }
}

/// Says in which scene the steps below it are told.
class _SceneMark extends StatelessWidget {
  const _SceneMark({
    required this.scene,
    required this.color,
    required this.first,
  });

  /// Null above those that have none yet.
  final SourceScene? scene;
  final String color;

  /// The thread begins below.
  final bool first;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final scene = this.scene;
    final quiet = StageText.small.copyWith(
      fontWeight: FontWeight.w500,
      color: scheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.only(left: _tickInset),
      child: CustomPaint(
        painter: first || color.isEmpty
            ? null
            : _RailPainter(
                color: StoryColor.of(color).mark(theme.brightness),
                rests: scene == null,
              ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 10, StageSpace.m, 2),
          child: Text.rich(
            scene == null
                ? const TextSpan(text: 'Noch ohne Szene')
                : TextSpan(
                    text: scene.number.isEmpty
                        ? 'Szene'
                        : 'Szene ${scene.number}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                    children: [
                      if (scene.title.isNotEmpty)
                        TextSpan(
                          text: '  ${scene.title}',
                          style: const TextStyle(fontWeight: FontWeight.w500),
                        ),
                    ],
                  ),
            style: quiet,
          ),
        ),
      ),
    );
  }
}

/// A scene above its steps; leads to its text.
class _SceneTitle extends StatelessWidget {
  const _SceneTitle({
    required this.scene,
    required this.onOpen,
    required this.onAdd,
  });
  final SourceScene? scene;
  final VoidCallback onOpen, onAdd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme, scene = this.scene;
    final words = Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (scene != null)
            Text(
              scene.number.isEmpty ? 'SZENE' : 'SZENE ${scene.number}',
              style: StageText.small.copyWith(
                letterSpacing: .6,
                fontWeight: FontWeight.w500,
                color: scheme.onSurfaceVariant,
              ),
            ),
          Text(
            scene == null
                ? 'Noch ohne Szene'
                : scene.title.isEmpty
                ? 'Ohne Titel'
                : scene.title,
            style: StageText.section.copyWith(
              color: scene?.title.isEmpty ?? false
                  ? scheme.onSurfaceVariant
                  : scheme.onSurface,
            ),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(left: _tickInset, top: StageSpace.s),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: scene == null
                ? Semantics(header: true, child: words)
                : Semantics(
                    container: true,
                    button: true,
                    label: StoryBook.sceneLabel(scene),
                    hint: 'Zum Text',
                    onTap: onOpen,
                    excludeSemantics: true,
                    child: InkWell(
                      borderRadius: StageRadius.controlAll,
                      onTap: onOpen,
                      child: words,
                    ),
                  ),
          ),
          IconButton(
            tooltip: scene == null
                ? 'Neuer Schritt ohne Szene'
                : 'Neuer Schritt in ${shortScene(scene)}',
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            onPressed: onAdd,
            icon: Icon(
              Icons.add_rounded,
              size: 20,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// One step: ticked off at the left, moved and more at the right, and opened
/// in between.
class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.list,
    required this.map,
    required this.line,
    required this.color,
    required this.strand,
  });
  final _StrandListState list;
  final StrandMap map;
  final _StepLine line;
  final String color;

  /// Its name where the steps of all strands stand together, instead of the
  /// thread.
  final String? strand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final item = line.item, card = item.card, writer = list._writer;
    final writing = writer.isWriting(item.id) ? writer.now : null;
    final told = card?.done ?? false, large = StageText.isLarge(context);
    final style = StageText.row.copyWith(
      height: 1.35,
      color: told ? scheme.onSurfaceVariant : scheme.onSurface,
    );
    final facts = _facts(context);
    final place = line.scene.isEmpty
        ? 'noch ohne Szene'
        : shortScene(map.book.scene(line.scene)!);

    final Widget text;
    if (writing != null) {
      text = Padding(
        padding: const EdgeInsets.fromLTRB(0, 3, StageSpace.m, 3),
        child: FieldFrame(
          focus: writing.focus,
          child: InlineField(
            key: writing.field,
            value: writing.isNew ? writing.text : card?.title ?? writing.text,
            label: 'Schritt, $place',
            hint: 'Was passiert?',
            style: style,
            focusNode: writing.focus,
            maxLength: cardFieldLimit('title'),
            onChanged: (text) => writer.change(writing, text),
            onEnter: () => list._next(writing),
          ),
        ),
      );
    } else {
      void open() => list._desk.beat.value = item.id;
      text = Semantics(
        container: true,
        button: true,
        label: [
          item.text,
          if (stepFacts(card) case final facts when facts.isNotEmpty) facts,
          ?strand,
          place,
        ].join(', '),
        onTap: open,
        excludeSemantics: true,
        child: InkWell(
          borderRadius: StageRadius.controlAll,
          onTap: open,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: 46,
              minWidth: double.infinity,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.text, style: style),
                  ?facts,
                ],
              ),
            ),
          ),
        ),
      );
    }

    final tick = ToldMark(
      told: told,
      title: item.text,
      onTap: card == null ? null : () => list._actions.tell(item.id),
    );
    final handle = card == null || writing != null
        ? const SizedBox(width: 44, height: 44)
        : _handle(context, card);
    final rail = strand == null;
    // The text begins behind the thread and the check mark.
    final start = rail ? 28.0 : 0.0;
    final row = large
        // Side by side nothing would be left for the text.
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  SizedBox(width: rail ? start - _tickInset : 0),
                  tick,
                  const Spacer(),
                  handle,
                ],
              ),
              Padding(
                padding: EdgeInsets.only(left: rail ? start : _tickInset),
                child: Transform.translate(
                  offset: const Offset(0, -StageSpace.s),
                  child: text,
                ),
              ),
            ],
          )
        : Stack(
            children: [
              Padding(
                padding: EdgeInsets.only(
                  left: (rail ? start : _tickInset) + 30,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: text),
                    handle,
                  ],
                ),
              ),
              Positioned(
                left: rail ? start - _tickInset : 0,
                top: 2,
                child: tick,
              ),
            ],
          );
    return Opacity(
      opacity: list._carried == item.id ? .35 : 1,
      child: !rail
          ? row
          : Padding(
              padding: const EdgeInsets.only(left: _tickInset),
              child: CustomPaint(
                painter: color.isEmpty
                    ? null
                    : _RailPainter(
                        color: StoryColor.of(color).mark(theme.brightness),
                        above: !line.first,
                        below: !line.last,
                        knot: 21,
                        rests: line.scene.isEmpty,
                      ),
                child: row,
              ),
            ),
    );
  }

  /// Moves the step along with the finger; tapped, it tells what else can be
  /// done.
  Widget _handle(BuildContext context, StoryCard card) {
    final id = card.id, now = map.placeOf(id);
    return Carry(
      what: CarriedStep(id),
      label: line.item.text,
      handle: true,
      onStart: () => list._take(id),
      onMove: list._moved,
      onEnd: list._letGo,
      child: MoreMenu(
        tooltip: 'Mehr zu ${line.item.text}, zum Verschieben ziehen',
        icon: Icons.drag_indicator,
        items: () => list._actions.ofStep(
          list._map,
          card,
          onAdd: now == null
              ? null
              : () => list._writer.step(
                  strand: now.strand,
                  scene: now.scene,
                  after: id,
                ),
          onUp: now != null && list._canShift(map, now, -1)
              ? () => list._shift(id, -1)
              : null,
          onDown: now != null && list._canShift(map, now, 1)
              ? () => list._shift(id, 1)
              : null,
        ),
      ),
    );
  }

  Widget? _facts(BuildContext context) {
    final scheme = Theme.of(context).colorScheme, card = line.item.card;
    final word = beatSteps[card?['step']];
    final more =
        card != null &&
        card.text.trim().isNotEmpty &&
        card.title.trim().isNotEmpty;
    if (word == null && strand == null && !more) return null;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: IconTheme.merge(
        data: IconThemeData(size: 15, color: scheme.onSurfaceVariant),
        child: Wrap(
          spacing: StageSpace.m,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (strand case final strand?)
              _Fact(
                mark: color.isEmpty ? null : StoryDot(color, size: 8),
                child: Text(strand, style: quiet),
              ),
            if (word != null)
              _Fact(
                mark: choiceMark('step', card!['step']),
                child: Text(word, style: quiet),
              ),
            if (more) const Icon(Icons.notes_rounded),
          ],
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({this.mark, required this.child});
  final Widget? mark;
  final Widget child;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (mark != null) ...[mark!, const SizedBox(width: 5)],
      Flexible(child: child),
    ],
  );
}

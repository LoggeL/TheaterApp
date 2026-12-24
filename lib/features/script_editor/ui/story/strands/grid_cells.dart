part of 'strand_grid.dart';

/// The thread of a strand in one cell.
enum _Thread {
  none,

  /// From the first step on.
  begin,
  through,

  /// Between two of its scenes: here the strand waits.
  rests,

  /// Tied off, or torn: the play goes on without it.
  end,
  open,

  /// All of it in one scene.
  only,
  onlyOpen,
}

/// All a cell or a name is made of, to know whether it has to be built anew.
class _CellLook {
  const _CellLook({
    required this.items,
    required this.strand,
    required this.facts,
    required this.thread,
    required this.chosen,
    required this.focused,
    required this.writing,
    required this.text,
    required this.opened,
    required this.carried,
    required this.mark,
    required this.line,
    required this.begins,
  });
  final List<_Item> items;
  final StoryCard? strand;
  final String facts;
  final _Thread thread;

  /// The step the cursor is on, '' for the cell itself.
  final String? chosen;

  /// The keys go here.
  final bool focused;
  final Writing? writing;
  final String text;
  final bool opened;
  final String? carried;

  /// Where a step would be put: before the one at this place.
  final int? mark;

  /// A strand would go above (-1) or below (1) this row.
  final int line;

  /// An act begins here.
  final bool begins;

  bool sameAs(_CellLook other) =>
      identical(strand, other.strand) &&
      facts == other.facts &&
      thread == other.thread &&
      chosen == other.chosen &&
      focused == other.focused &&
      identical(writing, other.writing) &&
      text == other.text &&
      opened == other.opened &&
      carried == other.carried &&
      mark == other.mark &&
      line == other.line &&
      begins == other.begins &&
      items.length == other.items.length &&
      items.indexed.every((e) => e.$2.sameAs(other.items[e.$1]));
}

Color _hairline(BuildContext context) => Theme.of(context).dividerTheme.color!;

/// A cell: the steps of a strand in one scene, hung up on its thread. A tap
/// beside them begins another.
class _Cell extends StatefulWidget {
  const _Cell({
    super.key,
    required this.grid,
    required this.strandId,
    required this.scene,
    required this.look,
  });
  final _StrandGridState grid;
  final String strandId;

  /// Null for the steps that have none yet.
  final SourceScene? scene;
  final _CellLook look;

  @override
  State<_Cell> createState() => _CellState();
}

class _CellState extends State<_Cell> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final look = widget.look, grid = widget.grid, metrics = grid._metrics;
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final empty = look.items.isEmpty;
    final cursor = look.chosen == '' && look.focused;
    final place = [
      look.strand == null
          ? 'ohne Strang'
          : 'Strang ${StoryBook.cardLabel(look.strand!)}',
      widget.scene == null ? 'noch ohne Szene' : shortScene(widget.scene!),
    ].join(', ');
    final tops = <double>[];
    var y = GridMetrics.top;
    for (final item in look.items) {
      tops.add(y);
      y += item.height + GridMetrics.gap;
    }
    void add() => grid._tapCell(widget.strandId, widget.scene?.id ?? '');
    final hint = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.add_rounded, size: 16, color: scheme.onSurfaceVariant),
        const SizedBox(width: 2),
        Text(
          'Schritt',
          style: metrics.small.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: CustomPaint(
        painter: _CellPainter(
          thread: look.thread,
          color: StoryColor.of(look.strand?.color).mark(theme.brightness),
          ground: scheme.surface,
          tint: widget.scene == null
              ? scheme.onSurface.withValues(alpha: .028)
              : null,
          rule: _hairline(context),
          accent: scheme.primary,
          line: look.line,
          begins: look.begins,
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: ExcludeSemantics(
                // With steps in it, their menu does the same.
                excluding: !empty,
                child: Semantics(
                  container: true,
                  button: true,
                  label: 'Neuer Schritt: $place',
                  selected: look.chosen == '',
                  onTap: add,
                  excludeSemantics: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: add,
                  ),
                ),
              ),
            ),
            if (empty && (cursor || _hovered || look.mark != null))
              Positioned(
                left: GridMetrics.side,
                right: GridMetrics.side,
                top: GridMetrics.top,
                height: 44,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: StageRadius.controlAll,
                      color: look.mark != null
                          ? scheme.primary.withValues(alpha: .08)
                          : null,
                      border: Border.all(
                        width: cursor || look.mark != null ? 2 : 1,
                        color: cursor || look.mark != null
                            ? scheme.primary
                            : scheme.outlineVariant,
                      ),
                    ),
                    child: look.mark != null
                        ? null
                        : ExcludeSemantics(child: Center(child: hint)),
                  ),
                ),
              )
            else if (!empty &&
                _hovered &&
                look.carried == null &&
                look.mark == null)
              Positioned(
                left: GridMetrics.side + GridMetrics.textLeft - 4,
                top: y - GridMetrics.gap + 3,
                child: IgnorePointer(child: ExcludeSemantics(child: hint)),
              ),
            for (final (i, item) in look.items.indexed)
              Positioned(
                key: ValueKey(item.id),
                left: GridMetrics.side,
                width: metrics.card,
                top: tops[i],
                child: _StepCard(
                  grid: grid,
                  item: item,
                  place: place,
                  scene: widget.scene,
                  look: look,
                  index: i,
                ),
              ),
            if (look.mark case final mark? when !empty)
              Positioned(
                left: GridMetrics.side,
                right: GridMetrics.side,
                top:
                    (mark < tops.length ? tops[mark] : y) -
                    GridMetrics.gap / 2 -
                    1.5,
                height: 3,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.primary,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The ground of a cell and the thread through it.
class _CellPainter extends CustomPainter {
  const _CellPainter({
    required this.thread,
    required this.color,
    required this.ground,
    required this.tint,
    required this.rule,
    required this.accent,
    required this.line,
    required this.begins,
  });
  final _Thread thread;
  final Color color, ground, rule, accent;
  final Color? tint;
  final int line;
  final bool begins;

  /// Below it hangs the first card, above its check mark.
  static const _knot = Offset(GridMetrics.side + 18, GridMetrics.thread);

  @override
  void paint(Canvas canvas, Size size) {
    if (tint case final tint?) {
      canvas.drawRect(Offset.zero & size, Paint()..color = tint);
    }
    final hair = Paint()
      ..color = rule
      ..strokeWidth = 1;
    final bottom = size.height - .5;
    canvas.drawLine(Offset(0, bottom), Offset(size.width, bottom), hair);
    if (begins) {
      canvas.drawLine(const Offset(.5, 0), Offset(.5, size.height), hair);
    }
    if (line != 0) {
      final y = line < 0 ? 1.5 : size.height - 1.5;
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        Paint()
          ..color = accent
          ..strokeWidth = 3,
      );
    }
    if (thread == _Thread.none) return;

    final y = _knot.dy, x = _knot.dx, width = size.width;
    final stroke = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    if (thread == _Thread.rests) {
      // Still there, but nothing hangs on it.
      final quiet = Paint()
        ..color = color.withValues(alpha: .7)
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round;
      for (var from = 2.0; from < width; from += 9) {
        canvas.drawLine(Offset(from, y), Offset(from + 2.5, y), quiet);
      }
      return;
    }
    if (const {_Thread.through, _Thread.end, _Thread.open}.contains(thread)) {
      canvas.drawLine(Offset(0, y), Offset(x, y), stroke);
    }
    if (const {_Thread.through, _Thread.begin}.contains(thread)) {
      canvas.drawLine(Offset(x, y), Offset(width, y), stroke);
    }
    if (const {_Thread.open, _Thread.onlyOpen}.contains(thread)) {
      final to = width * .62;
      canvas.drawLine(
        Offset(x, y),
        Offset(to, y),
        Paint()
          ..strokeWidth = 2
          ..shader = LinearGradient(
            colors: [color, color.withValues(alpha: 0)],
          ).createShader(Rect.fromLTRB(x, y - 1, to, y + 1)),
      );
    }
    canvas.drawLine(
      Offset(x, y),
      Offset(x, GridMetrics.top),
      stroke..strokeWidth = 1.5,
    );
    canvas.drawCircle(_knot, 4.5, Paint()..color = color);
    if (const {_Thread.end, _Thread.only}.contains(thread)) {
      // Tied off.
      canvas.drawCircle(
        _knot,
        7,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(_CellPainter old) =>
      thread != old.thread ||
      color != old.color ||
      tint != old.tint ||
      rule != old.rule ||
      accent != old.accent ||
      line != old.line ||
      begins != old.begins;
}

/// One step. The first tap chooses it and shows it beside the grid, the next
/// one writes on it.
class _StepCard extends StatefulWidget {
  const _StepCard({
    required this.grid,
    required this.item,
    required this.place,
    required this.scene,
    required this.look,
    required this.index,
  });
  final _StrandGridState grid;
  final _Item item;

  /// Read out behind the text.
  final String place;
  final SourceScene? scene;
  final _CellLook look;
  final int index;

  @override
  State<_StepCard> createState() => _StepCardState();
}

class _StepCardState extends State<_StepCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final grid = widget.grid, item = widget.item, look = widget.look;
    final metrics = grid._metrics, card = item.card;
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final writing = look.writing?.id == item.id ? look.writing : null;
    final chosen = look.chosen == item.id;
    final told = card?.done ?? false;
    final foot = _StrandGridState._hasFoot(card);
    final color = card == null || told
        ? scheme.onSurfaceVariant
        : scheme.onSurface;

    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (writing != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              GridMetrics.textLeft - InlineField.inset,
              GridMetrics.textTop - StageSpace.s,
              2,
              GridMetrics.textTop - StageSpace.s,
            ),
            child: InlineField(
              key: writing.field,
              value: writing.isNew ? writing.text : card?.title ?? writing.text,
              label: 'Schritt, ${widget.place}',
              hint: 'Was passiert?',
              style: metrics.step.copyWith(color: scheme.onSurface),
              focusNode: writing.focus,
              maxLength: cardFieldLimit('title'),
              onChanged: (text) => grid._writer.change(writing, text),
              onEnter: () => grid._next(writing),
              filled: false,
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(
              GridMetrics.textLeft,
              GridMetrics.textTop,
              // A field leaves this much for the caret.
              GridMetrics.textTop + 3,
              GridMetrics.textTop,
            ),
            child: Text(
              item.text,
              style: metrics.step.copyWith(color: color),
              strutStyle: GridMetrics.strutOf(metrics.step),
            ),
          ),
        if (foot)
          Transform.translate(
            offset: const Offset(0, -GridMetrics.textTop + 2),
            child: SizedBox(height: metrics.foot, child: _foot(context, card!)),
          )
        else if (metrics.fillsCorner(item.text))
          SizedBox(height: metrics.foot),
      ],
    );

    final shown = Material(
      color: theme.cardTheme.color,
      shape: RoundedRectangleBorder(
        borderRadius: StageRadius.controlAll,
        side: writing != null || chosen
            ? BorderSide(
                color: look.focused || writing != null
                    ? scheme.primary
                    : scheme.primary.withValues(alpha: .5),
                width: 2,
              )
            : BorderSide(
                color: scheme.outlineVariant.withValues(
                  alpha: _hovered ? 1 : .6,
                ),
              ),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: body,
      ),
    );

    final facts = stepFacts(card);
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Opacity(
        opacity: look.carried == item.id ? .35 : 1,
        child: Stack(
          children: [
            Carry(
              what: writing != null || card == null
                  ? null
                  : CarriedStep(item.id),
              label: item.text,
              onStart: () => grid._carry(CarriedStep(item.id)),
              onEnd: grid._stopCarrying,
              child: writing != null
                  ? shown
                  : Semantics(
                      container: true,
                      button: true,
                      selected: chosen,
                      label: [
                        item.text,
                        if (facts.isNotEmpty) facts,
                        widget.place,
                      ].join(', '),
                      onTap: () => grid._tapStep(item.id),
                      excludeSemantics: true,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => grid._tapStep(item.id),
                        child: shown,
                      ),
                    ),
            ),
            Positioned(
              left: 0,
              top: 0,
              child: ToldMark(
                told: told,
                title: item.text,
                onTap: card == null ? null : () => grid._actions.tell(item.id),
              ),
            ),
            if (card != null &&
                writing == null &&
                look.carried == null &&
                (_hovered || chosen))
              Positioned(
                right: 0,
                bottom: 0,
                child: ExcludeFocus(
                  excluding: !chosen,
                  child: MoreMenu(
                    tooltip: 'Mehr zu ${item.text}',
                    icon: Icons.more_horiz_rounded,
                    items: () => _menu(card),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<DeskAction> _menu(StoryCard card) {
    final grid = widget.grid, id = card.id;
    final map = grid._map, place = map.placeOf(id);
    if (place == null) return const [];
    final row = map.rows.indexOf(place.strand);
    final count = map.cell(place.strand, place.scene).length;
    void chosen() => grid._set(
      GridSpot.cell(map.placeOf(id)!.strand, map.placeOf(id)!.scene, id),
    );
    void push(int by) {
      chosen();
      grid._push(0, by);
    }

    return grid._actions.ofStep(
      map,
      card,
      onOpen: () {
        grid._desk.beat.value = id;
        chosen();
      },
      onAdd: () => grid._addStep(place.strand, place.scene, after: id),
      onUp: place.index == 0 && row == 0 ? null : () => push(-1),
      onDown: place.index == count - 1 && row == map.rows.length - 1
          ? null
          : () => push(1),
      onPlaced: () {
        grid._keys.requestFocus();
        final now = grid._map.placeOf(id);
        if (now != null) grid._set(GridSpot.cell(now.strand, now.scene, id));
      },
      onDelete: () =>
          grid._delete(GridSpot.cell(place.strand, place.scene, id)),
    );
  }

  /// What kind of step it is, and that there is more to read.
  Widget _foot(BuildContext context, StoryCard card) {
    final scheme = Theme.of(context).colorScheme;
    final word = beatSteps[card['step']];
    final more = card.text.trim().isNotEmpty && card.title.trim().isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(left: GridMetrics.textLeft, right: 34),
      child: IconTheme.merge(
        data: IconThemeData(size: 14, color: scheme.onSurfaceVariant),
        child: Row(
          children: [
            if (word != null) ...[
              choiceMark('step', card['step'])!,
              const SizedBox(width: StageSpace.xs),
              Flexible(
                child: Text(
                  word,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: widget.grid._metrics.small.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
            if (word != null && more) const SizedBox(width: StageSpace.s),
            if (more) const Icon(Icons.notes_rounded),
          ],
        ),
      ),
    );
  }
}

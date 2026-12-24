part of 'strand_grid.dart';

/// Above the names: begins a strand.
class _Corner extends StatelessWidget {
  const _Corner({super.key, required this.grid});
  final _StrandGridState grid;

  @override
  Widget build(BuildContext context) => _Pinned(
    right: true,
    bottom: true,
    child: Align(
      alignment: Alignment.bottomLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(StageSpace.m, 0, 0, StageSpace.xs),
        child: AddChip(
          'Strang',
          said: 'Neuer Strang',
          tooltip: 'Neuer Strang',
          onTap: grid._addStrand,
        ),
      ),
    ),
  );
}

/// The ground of what stays in place, set off by a fine line.
class _Pinned extends StatelessWidget {
  const _Pinned({
    this.left = false,
    this.right = false,
    this.bottom = false,
    this.color,
    required this.child,
  });
  final bool left, right, bottom;
  final Color? color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final line = BorderSide(color: _hairline(context));
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        border: Border(
          left: left ? line : BorderSide.none,
          right: right ? line : BorderSide.none,
          bottom: bottom ? line : BorderSide.none,
        ),
      ),
      child: child,
    );
  }
}

/// An act as a quiet bracket above its scenes; leads to where the acts are
/// arranged.
class _ActHead extends StatelessWidget {
  const _ActHead({super.key, required this.grid, required this.act});
  final _StrandGridState grid;
  final StoryCard act;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final title = StoryBook.cardLabel(act);
    void open() => grid._desk.open(cardRef(act.id));
    return Semantics(
      container: true,
      button: true,
      label: 'Akt: $title',
      onTap: open,
      excludeSemantics: true,
      child: InkWell(
        canRequestFocus: false,
        onTap: open,
        child: CustomPaint(
          painter: _BracketPainter(scheme.outlineVariant),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              StageSpace.m,
              9,
              StageSpace.s,
              0,
            ),
            child: Text(
              title,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.fade,
              style: grid._metrics.small.copyWith(
                fontWeight: FontWeight.w700,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BracketPainter extends CustomPainter {
  const _BracketPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 12) return;
    canvas.drawPath(
      Path()
        ..moveTo(4, 14)
        ..lineTo(4, 5)
        ..lineTo(size.width - 4, 5)
        ..lineTo(size.width - 4, 14),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_BracketPainter old) => color != old.color;
}

/// The number and title of a scene; leads to its text.
class _SceneHead extends StatelessWidget {
  const _SceneHead({
    super.key,
    required this.grid,
    required this.scene,
    required this.count,
    required this.target,
    required this.begins,
  });
  final _StrandGridState grid;

  /// Null above the steps that have none yet, [count] of them.
  final SourceScene? scene;
  final int count;

  /// What is carried would go here.
  final bool target;

  /// An act begins here.
  final bool begins;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme, metrics = grid._metrics;
    final scene = this.scene;
    final head = _Pinned(
      left: begins,
      bottom: true,
      color: target ? scheme.primary.withValues(alpha: .12) : null,
      child: SizedBox.expand(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            StageSpace.m,
            grid._acts.isEmpty
                ? GridMetrics.headAir
                : GridMetrics.headAirBelowActs,
            StageSpace.s,
            0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                scene == null
                    ? Fmt.count(count, 'Schritt', 'Schritte')
                    : scene.number.isEmpty
                    ? 'SZENE'
                    : 'SZENE ${scene.number}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: metrics.small.copyWith(
                  letterSpacing: scene == null ? 0 : .6,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                scene == null
                    ? 'Noch ohne Szene'
                    : scene.title.isEmpty
                    ? 'Ohne Titel'
                    : scene.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: metrics.question.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scene?.title.isEmpty ?? false
                      ? scheme.onSurfaceVariant
                      : scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (scene == null) return Semantics(container: true, child: head);
    void open() => grid._desk.openScene(scene.id);
    return Tooltip(
      message: 'Zum Text von ${shortScene(scene)}',
      excludeFromSemantics: true,
      child: Semantics(
        container: true,
        button: true,
        label: StoryBook.sceneLabel(scene),
        hint: 'Zum Text',
        onTap: open,
        excludeSemantics: true,
        child: InkWell(onTap: open, canRequestFocus: false, child: head),
      ),
    );
  }
}

/// The name of a strand with the question it asks, at the left of its row.
class _StrandName extends StatefulWidget {
  const _StrandName({
    super.key,
    required this.grid,
    required this.id,
    required this.look,
  });
  final _StrandGridState grid;

  /// '' for the steps without a strand.
  final String id;
  final _CellLook look;

  @override
  State<_StrandName> createState() => _StrandNameState();
}

class _StrandNameState extends State<_StrandName> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final grid = widget.grid, look = widget.look, metrics = grid._metrics;
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final strand = look.strand, writing = look.writing;
    final name = strand == null ? 'Ohne Strang' : StoryBook.cardLabel(strand);
    final question = strand?['question'].trim() ?? '';
    final chosen = look.chosen != null;
    final quiet = metrics.small.copyWith(color: scheme.onSurfaceVariant);
    final color = strand?.color ?? (writing == null ? '' : _colorOfNew());

    final text = Padding(
      padding: const EdgeInsets.fromLTRB(
        GridMetrics.headLeft,
        GridMetrics.headTop,
        GridMetrics.headRight,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (writing != null)
            _nameField(context, writing)
          else
            Text(
              name,
              maxLines: GridMetrics.nameLines,
              overflow: TextOverflow.ellipsis,
              style: metrics.name.copyWith(
                color: strand == null || strand.title.trim().isEmpty
                    ? scheme.onSurfaceVariant
                    : scheme.onSurface,
              ),
              strutStyle: GridMetrics.strutOf(metrics.name),
            ),
          if (question.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              question,
              maxLines: GridMetrics.questionLines,
              overflow: TextOverflow.ellipsis,
              style: metrics.question.copyWith(color: scheme.onSurfaceVariant),
              strutStyle: GridMetrics.strutOf(metrics.question),
            ),
          ],
          const SizedBox(height: 5),
          if (writing == null || !writing.isNew)
            Text(
              look.facts,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: quiet,
            ),
        ],
      ),
    );

    final ground = DecoratedBox(
      decoration: BoxDecoration(
        color: look.mark != null
            ? scheme.primary.withValues(alpha: .12)
            : look.opened || chosen && look.focused
            ? scheme.onSurface.withValues(alpha: .05)
            : null,
      ),
      child: CustomPaint(
        painter: _CellPainter(
          thread: _Thread.none,
          color: scheme.primary,
          ground: scheme.surface,
          tint: null,
          rule: _hairline(context),
          accent: scheme.primary,
          line: look.line,
          begins: false,
        ),
        foregroundPainter: chosen && look.focused
            ? _RingPainter(scheme.primary)
            : null,
        child: SizedBox.expand(
          child: Stack(
            children: [
              Positioned(
                left: 17,
                top: GridMetrics.headTop + metrics.scale * 9.5 - 5,
                child: strand == null && writing == null
                    ? const SizedBox.shrink()
                    : StoryDot(color),
              ),
              Positioned(left: 0, right: 0, top: 0, child: text),
            ],
          ),
        ),
      ),
    );
    if (writing != null) return _Pinned(right: true, child: ground);

    final said = [
      if (strand != null) 'Strang',
      name,
      if (question.isNotEmpty) question,
      look.facts,
    ].join(', ');
    return _Pinned(
      right: true,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Opacity(
          opacity: look.carried == null ? 1 : .35,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Carry(
                what: strand == null ? null : CarriedStrand(strand.id),
                label: name,
                onStart: () => grid._carry(CarriedStrand(widget.id)),
                onEnd: grid._stopCarrying,
                child: Semantics(
                  container: true,
                  button: true,
                  selected: chosen,
                  label: said,
                  onTap: () => grid._tapName(widget.id),
                  excludeSemantics: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => grid._tapName(widget.id),
                    child: ground,
                  ),
                ),
              ),
              if (strand != null && (_hovered || chosen))
                // Below the dot, where nothing is written.
                Positioned(
                  left: 0,
                  top: GridMetrics.headTop + metrics.scale * 19 - 6,
                  child: ExcludeFocus(
                    excluding: !chosen,
                    child: MoreMenu(
                      tooltip: 'Mehr zu $name',
                      icon: Icons.more_horiz_rounded,
                      items: () => _menu(strand),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _colorOfNew() =>
      nextColor([for (final s in widget.grid.widget.map.book.strands) s.color]);

  Widget _nameField(BuildContext context, Writing writing) {
    final grid = widget.grid, style = grid._metrics.name;
    // Only its text takes up room, as if it were not being written.
    return SizedBox(
      width: double.infinity,
      height: grid._metrics.nameHeight(writing.text),
      child: OverflowBox(
        alignment: Alignment.centerLeft,
        minHeight: 0,
        maxHeight: double.infinity,
        maxWidth: grid._metrics.names - GridMetrics.headLeft + 7,
        child: Transform.translate(
          offset: const Offset(-InlineField.inset, 0),
          child: InlineField(
            key: writing.field,
            value: writing.isNew
                ? writing.text
                : widget.look.strand?.title ?? writing.text,
            label: 'Name des Strangs',
            hint: 'Wie heißt er?',
            style: style.copyWith(
              color: Theme.of(context).colorScheme.onSurface,
            ),
            focusNode: writing.focus,
            maxLength: cardFieldLimit('title'),
            onChanged: (text) => grid._writer.change(writing, text),
            onEnter: () => grid._next(writing),
            // It would touch the question right below.
            filled: false,
          ),
        ),
      ),
    );
  }

  List<DeskAction> _menu(StoryCard strand) {
    final grid = widget.grid;
    return grid._actions.ofStrand(
      grid._map,
      strand,
      onOpen: () {
        grid._set(GridSpot.name(strand.id), follow: false);
        grid._desk.strand.value = strand.id;
      },
      onRename: () {
        grid._set(GridSpot.name(strand.id), follow: false);
        grid._write();
      },
      onAdd: () => grid._addStep(strand.id, ''),
      onDelete: () => grid._delete(GridSpot.name(strand.id)),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRRect(
    RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(3),
      const Radius.circular(StageRadius.control - 2),
    ),
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2,
  );

  @override
  bool shouldRepaint(_RingPainter old) => color != old.color;
}

/// Below the last strand: begins another one.
class _AddStrand extends StatelessWidget {
  const _AddStrand({super.key, required this.grid, required this.chosen});
  final _StrandGridState grid;
  final bool chosen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      button: true,
      selected: chosen,
      label: 'Neuer Strang',
      onTap: grid._addStrand,
      excludeSemantics: true,
      child: InkWell(
        canRequestFocus: false,
        onTap: grid._addStrand,
        child: CustomPaint(
          foregroundPainter: chosen ? _RingPainter(scheme.primary) : null,
          child: Row(
            children: [
              const SizedBox(width: 14),
              Icon(Icons.add_rounded, size: 16, color: scheme.primary),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  'Neuer Strang',
                  style: grid._metrics.step.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

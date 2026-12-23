part of 'scene_plan_view.dart';

enum _CardAction {
  open,
  add,
  earlier,
  later,
  moveTo,
  note,
  park,
  fetch,
  delete,
}

/// One scene to write on. Dragged by its handle; another card dropped on it
/// goes before or after it.
class _SceneCard extends StatefulWidget {
  const _SceneCard({
    super.key,
    required this.card,
    required this.editor,
    required this.title,
    required this.sideways,
    required this.dragging,
    required this.canOpen,
    required this.isFirst,
    required this.isLast,
    required this.onAction,
    required this.onEnter,
    required this.onRemoveBlank,
    required this.onDragStart,
    required this.onDragMove,
    required this.onDragEnd,
    required this.onDrop,
  });
  final PlanCard card;
  final ScriptEditor editor;
  final FocusNode title;

  /// The next card stands to the right, not below.
  final bool sideways;
  final ValueNotifier<String?> dragging;
  final bool canOpen, isFirst, isLast;
  final ValueChanged<_CardAction> onAction;
  final VoidCallback onEnter, onRemoveBlank, onDragStart, onDragEnd;
  final ValueChanged<Offset> onDragMove;
  final void Function(String id, {required bool before}) onDrop;

  @override
  State<_SceneCard> createState() => _SceneCardState();
}

class _SceneCardState extends State<_SceneCard> {
  /// Which side of this card the dragged one would go to.
  bool? _before;

  SourceScene get _scene => widget.card.scene;

  bool _sideOf(Offset position) {
    final box = context.findRenderObject()! as RenderBox;
    final local = box.globalToLocal(position);
    return widget.sideways
        ? local.dx < box.size.width / 2
        : local.dy < box.size.height / 2;
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance, key = event.logicalKey;
    final command = keys.isControlPressed || keys.isMetaPressed;
    if (command &&
        (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter)) {
      if (event is KeyDownEvent) {
        widget.onAction(_scene.parked ? _CardAction.open : _CardAction.add);
      }
      return KeyEventResult.handled;
    }
    if (keys.isAltPressed && !command && !_scene.parked) {
      if (key == LogicalKeyboardKey.arrowUp) {
        widget.onAction(_CardAction.earlier);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowDown) {
        widget.onAction(_CardAction.later);
        return KeyEventResult.handled;
      }
    }
    if (key == LogicalKeyboardKey.backspace &&
        event is KeyDownEvent &&
        widget.title.hasFocus &&
        widget.card.isBlank) {
      widget.onRemoveBlank();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => DragTarget<String>(
    onWillAcceptWithDetails: (details) => details.data != _scene.id,
    onMove: (details) {
      final before = _sideOf(details.offset);
      if (before != _before) setState(() => _before = before);
    },
    onLeave: (_) => setState(() => _before = null),
    onAcceptWithDetails: (details) {
      final before = _sideOf(details.offset);
      setState(() => _before = null);
      widget.onDrop(details.data, before: before);
    },
    builder: (context, over, _) => CustomPaint(
      foregroundPainter: over.isEmpty || _before == null || _scene.parked
          ? null
          : _DropMark(
              before: _before!,
              sideways: widget.sideways,
              color: Theme.of(context).colorScheme.primary,
            ),
      child: ValueListenableBuilder(
        valueListenable: widget.dragging,
        builder: (context, dragged, child) =>
            Opacity(opacity: dragged == _scene.id ? .35 : 1, child: child),
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: _key,
          child: FocusTraversalGroup(child: _content(context)),
        ),
      ),
    ),
  );

  Widget _content(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final scene = _scene, card = widget.card;
    final label = sceneLabel(scene);
    final large = StageText.isLarge(context);
    final status = _StatusButton(
      scene: scene,
      onChanged: (status) =>
          widget.editor.updateScene(scene.id, status: status),
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: sceneName(scene),
      child: Material(
        color: scene.parked
            ? Color.alphaBlend(
                scheme.onSurface.withValues(alpha: .03),
                scheme.surface,
              )
            : theme.cardTheme.color,
        shape: RoundedRectangleBorder(
          borderRadius: StageRadius.sheetAll,
          side: BorderSide(
            color: scheme.outlineVariant.withValues(
              alpha: scene.parked ? .9 : .5,
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, StageSpace.s),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  _Handle(
                    scene: scene,
                    onStart: widget.onDragStart,
                    onMove: widget.onDragMove,
                    onEnd: widget.onDragEnd,
                  ),
                  Expanded(
                    child: Text(
                      label.toUpperCase(),
                      semanticsLabel: label,
                      style: StageText.small.copyWith(
                        letterSpacing: .8,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (!large) status,
                  _menu(context),
                ],
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (large)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: status,
                      ),
                    InlineField(
                      key: ValueKey('plan-title-${scene.id}'),
                      value: scene.title,
                      label: 'Titel von $label',
                      hint: 'Titel',
                      focusNode: widget.title,
                      style: StageText.section.copyWith(
                        color: scheme.onSurface,
                      ),
                      onChanged: (text) =>
                          widget.editor.updateScene(scene.id, title: text),
                      onEnter: widget.onEnter,
                    ),
                    InlineField(
                      key: ValueKey('plan-setting-${scene.id}'),
                      value: scene.setting,
                      label: 'Ort und Zeit von $label',
                      hint: 'Ort und Zeit',
                      icon: Icons.place_outlined,
                      style: StageText.note.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                      onChanged: (text) =>
                          widget.editor.updateScene(scene.id, setting: text),
                      onEnter: () => FocusScope.of(context).nextFocus(),
                    ),
                    InlineField(
                      key: ValueKey('plan-summary-${scene.id}'),
                      value: scene.summary,
                      label: 'Inhalt von $label',
                      hint: 'Was passiert?',
                      lines: true,
                      minLines: 2,
                      style: StageText.note.copyWith(
                        fontSize: 15,
                        height: 1.45,
                        color: scheme.onSurface,
                      ),
                      onChanged: (text) =>
                          widget.editor.updateScene(scene.id, summary: text),
                    ),
                  ],
                ),
              ),
              if (widget.sideways) const Spacer(),
              const SizedBox(height: StageSpace.s),
              _foot(context, card),
            ],
          ),
        ),
      ),
    );
  }

  /// Who is in it, how long it is, and the way into the manuscript.
  Widget _foot(BuildContext context, PlanCard card) {
    final scheme = Theme.of(context).colorScheme;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final facts = [
      if (card.lines > 0) ...[
        playingTime(card.duration),
        Fmt.count(card.lines, 'Zeile', 'Zeilen'),
      ] else
        card.blocks > 0 ? 'Noch kein Dialog' : 'Noch kein Text',
      if (card.notes > 0) Fmt.count(card.notes, 'Notiz', 'Notizen'),
    ].join(' · ');
    final button = !widget.canOpen
        ? null
        : TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
            onPressed: () => widget.onAction(_CardAction.open),
            child: Text(
              card.blocks == 0 ? 'Schreiben' : 'Zum Text',
              semanticsLabel:
                  '${card.blocks == 0 ? 'Schreiben' : 'Zum Text'}: '
                  '${sceneName(card.scene)}',
            ),
          );
    final texts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (card.roles.isNotEmpty)
          Text(
            card.roles.map((r) => r.name).join(' · '),
            style: StageText.small.copyWith(color: scheme.onSurface),
          ),
        if (card.planned.isNotEmpty)
          Text(
            'geplant: ${card.planned.map((r) => r.name).join(' · ')}',
            style: StageText.small.copyWith(
              fontWeight: FontWeight.w400,
              fontStyle: FontStyle.italic,
              color: scheme.onSurfaceVariant,
            ),
          ),
        const SizedBox(height: 2),
        Text(facts, style: quiet),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(left: 12, right: 4),
      child: StageText.isLarge(context)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [texts, ?button],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: texts,
                  ),
                ),
                ?button,
              ],
            ),
    );
  }

  Widget _menu(BuildContext context) {
    final parked = _scene.parked;
    PopupMenuItem<_CardAction> item(
      _CardAction action,
      IconData icon,
      String text, {
      bool enabled = true,
    }) => PopupMenuItem(
      value: action,
      enabled: enabled,
      child: Row(
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: StageSpace.m),
          Flexible(child: Text(text)),
        ],
      ),
    );
    return PopupMenuButton<_CardAction>(
      tooltip: 'Mehr zu ${sceneLabel(_scene)}',
      icon: Icon(
        Icons.more_vert,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      onSelected: widget.onAction,
      itemBuilder: (_) => [
        if (widget.canOpen)
          item(_CardAction.open, Icons.notes_rounded, 'Im Manuskript zeigen'),
        if (!parked) ...[
          item(_CardAction.add, Icons.add_rounded, 'Szene dahinter anlegen'),
          item(
            _CardAction.earlier,
            Icons.arrow_upward_rounded,
            'Eine Stelle nach vorn',
            enabled: !widget.isFirst,
          ),
          item(
            _CardAction.later,
            Icons.arrow_downward_rounded,
            'Eine Stelle nach hinten',
            enabled: !widget.isLast,
          ),
        ],
        item(
          _CardAction.moveTo,
          Icons.low_priority_rounded,
          parked ? 'Zurück ins Stück …' : 'Verschieben …',
        ),
        item(_CardAction.note, Icons.sticky_note_2_outlined, 'Notiz anfügen'),
        const PopupMenuDivider(),
        if (!parked)
          item(
            _CardAction.park,
            Icons.inventory_2_outlined,
            'In die Ablage legen',
          ),
        item(_CardAction.delete, Icons.delete_outline_rounded, 'Löschen'),
      ],
    );
  }
}

/// Takes the card along: with the mouse at once, on a touch screen too, as it
/// is there for nothing else.
class _Handle extends StatelessWidget {
  const _Handle({
    required this.scene,
    required this.onStart,
    required this.onMove,
    required this.onEnd,
  });
  final SourceScene scene;
  final VoidCallback onStart, onEnd;
  final ValueChanged<Offset> onMove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: Draggable<String>(
        data: scene.id,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        onDragStarted: onStart,
        onDragUpdate: (details) => onMove(details.globalPosition),
        onDragEnd: (_) => onEnd(),
        feedback: Transform.translate(
          offset: const Offset(-22, -22),
          child: Material(
            elevation: 6,
            borderRadius: StageRadius.controlAll,
            color: Theme.of(context).cardTheme.color,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 280),
              child: Padding(
                padding: const EdgeInsets.all(StageSpace.m),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.drag_indicator, color: scheme.primary),
                    const SizedBox(width: StageSpace.s),
                    Flexible(
                      child: Text(
                        sceneName(scene),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: StageText.rowStrong.copyWith(
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        child: MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: Tooltip(
            message: 'Ziehen zum Verschieben',
            child: SizedBox.square(
              dimension: 44,
              child: Icon(
                Icons.drag_indicator,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusButton extends StatelessWidget {
  const _StatusButton({required this.scene, required this.onChanged});
  final SourceScene scene;
  final ValueChanged<SceneStatus> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), status = scene.status;
    final none = status == SceneStatus.none;
    final (:fill, :foreground) = StageTheme.tintedLabel(
      status.color,
      theme.brightness,
    );
    final color = none ? theme.colorScheme.onSurfaceVariant : foreground;
    return PopupMenuButton<SceneStatus>(
      tooltip: 'Stand setzen',
      initialValue: status,
      onSelected: onChanged,
      itemBuilder: (_) => [
        for (final option in SceneStatus.values)
          PopupMenuItem(
            value: option,
            child: Row(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: option.tone(theme.brightness),
                  ),
                  child: const SizedBox.square(dimension: 10),
                ),
                const SizedBox(width: StageSpace.m),
                Text(option.label),
              ],
            ),
          ),
      ],
      child: Semantics(
        button: true,
        label: 'Stand: ${status.label}',
        excludeSemantics: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Align(
            widthFactor: 1,
            heightFactor: 1,
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 5, 6, 5),
              decoration: BoxDecoration(
                color: none ? null : fill,
                borderRadius: StageRadius.controlAll,
                border: none
                    ? Border.all(color: theme.colorScheme.outlineVariant)
                    : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      none ? 'Stand' : status.label,
                      style: StageText.small.copyWith(color: color),
                    ),
                  ),
                  Icon(Icons.arrow_drop_down_rounded, size: 18, color: color),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The line between two cards where the dragged one goes.
class _DropMark extends CustomPainter {
  const _DropMark({
    required this.before,
    required this.sideways,
    required this.color,
  });
  final bool before, sideways;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const half = ScenePlanView._gap / 2;
    final at = before ? -half : (sideways ? size.width : size.height) + half;
    final from = sideways ? Offset(at, 0) : Offset(0, at);
    final to = sideways ? Offset(at, size.height) : Offset(size.width, at);
    canvas.drawLine(
      from,
      to,
      Paint()
        ..color = color
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_DropMark oldDelegate) =>
      oldDelegate.before != before ||
      oldDelegate.sideways != sideways ||
      oldDelegate.color != color;
}

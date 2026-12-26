part of 'scene_plan_view.dart';

enum _CardAction {
  open,

  /// Opens the sheet, or closes it; [write] takes the caret along.
  sheet,
  write,
  add,
  earlier,
  later,
  moveTo,
  note,
  share,
  beginAct,
  renameAct,
  removeAct,
  park,
  delete,
}

/// The keys that work in every field of a scene, on its card and its sheet.
KeyEventResult _cardKey(
  KeyEvent event, {
  required bool parked,
  required bool sheet,
  required ValueChanged<_CardAction> act,
}) {
  if (event is KeyUpEvent) return KeyEventResult.ignored;
  final keys = HardwareKeyboard.instance, key = event.logicalKey;
  final command = keys.isControlPressed || keys.isMetaPressed;
  if (key == LogicalKeyboardKey.enter ||
      key == LogicalKeyboardKey.numpadEnter) {
    final action = command
        ? (parked ? _CardAction.open : _CardAction.add)
        : keys.isAltPressed && sheet
        ? _CardAction.write
        : null;
    if (action == null) return KeyEventResult.ignored;
    if (event is KeyDownEvent) act(action);
    return KeyEventResult.handled;
  }
  if (!keys.isAltPressed || command || parked) return KeyEventResult.ignored;
  final by = switch (key) {
    LogicalKeyboardKey.arrowUp => _CardAction.earlier,
    LogicalKeyboardKey.arrowDown => _CardAction.later,
    _ => null,
  };
  if (by == null) return KeyEventResult.ignored;
  act(by);
  return KeyEventResult.handled;
}

/// One scene to write on. Dragged by its handle; another card dropped on it
/// goes before or after it.
class _SceneCard extends StatefulWidget {
  const _SceneCard({
    super.key,
    required this.card,
    required this.editor,
    required this.title,
    required this.looks,
    required this.dragging,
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
  final _Looks looks;
  final ValueNotifier<String?> dragging;
  final ValueChanged<_CardAction> onAction;
  final VoidCallback onEnter, onRemoveBlank, onDragStart, onDragEnd;
  final ValueChanged<Offset> onDragMove;
  final void Function(String id, {required bool before}) onDrop;

  /// The next card stands to the right, not below.
  bool get sideways => looks.sideways;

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
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.backspace &&
        widget.title.hasFocus &&
        widget.card.isBlank) {
      widget.onRemoveBlank();
      return KeyEventResult.handled;
    }
    return _cardKey(
      event,
      parked: _scene.parked,
      sheet: widget.looks.story != null,
      act: widget.onAction,
    );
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
    final story = widget.looks.story, open = widget.looks.open;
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
            color: open
                ? sheetOutline(scheme)
                : scheme.outlineVariant.withValues(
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
                    child: story == null
                        ? _CardLabel(label)
                        : Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: _SheetToggle(
                              label: label,
                              open: open,
                              onTap: () => widget.onAction(_CardAction.sheet),
                            ),
                          ),
                  ),
                  if (widget.looks.readers != SceneReaders.author)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Icon(
                        Icons.group_outlined,
                        key: ValueKey('plan-shared-${scene.id}'),
                        size: 18,
                        semanticLabel:
                            'Freigegeben: ${widget.looks.readers.label}',
                        color: scheme.onSurfaceVariant,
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
                      // Without a title it is known by how it begins.
                      hint: scene.isFree ? firstWords(scene.draft) : 'Titel',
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
              if (story != null && !story.isEmpty) _StoryLine(story),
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
        ?widget.looks.length,
        playingTime(card.duration),
        Fmt.count(card.lines, 'Zeile', 'Zeilen'),
      ] else
        card.blocks > 0 ? 'Noch kein Dialog' : 'Noch kein Text',
      if (card.notes > 0) Fmt.count(card.notes, 'Randnotiz', 'Randnotizen'),
      if (widget.looks.changed) 'seit Freigabe geändert',
    ].join(' · ');
    final planned = [
      for (final role in card.planned) role.name,
      ...?widget.looks.story?.planned,
    ];
    final button = !widget.looks.canOpen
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
        if (planned.isNotEmpty)
          Text(
            'geplant: ${planned.join(' · ')}',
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
    final parked = _scene.parked, looks = widget.looks;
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
        if (looks.canOpen)
          item(_CardAction.open, Icons.notes_rounded, 'Zum Text'),
        if (looks.story != null)
          item(
            _CardAction.sheet,
            looks.open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
            looks.open ? 'Szenenbogen schließen' : 'Szenenbogen öffnen',
          ),
        if (!parked) ...[
          item(_CardAction.add, Icons.add_rounded, 'Szene dahinter anlegen'),
          item(
            _CardAction.earlier,
            Icons.arrow_upward_rounded,
            'Eine Stelle nach vorn',
            enabled: !looks.first,
          ),
          item(
            _CardAction.later,
            Icons.arrow_downward_rounded,
            'Eine Stelle nach hinten',
            enabled: !looks.last,
          ),
        ],
        item(
          _CardAction.moveTo,
          Icons.low_priority_rounded,
          parked ? 'Zurück ins Stück …' : 'Verschieben …',
        ),
        item(_CardAction.note, Icons.sticky_note_2_outlined, 'Randnotiz …'),
        if (looks.canShare && !parked)
          item(
            _CardAction.share,
            Icons.group_add_outlined,
            'Szene freigeben …',
          ),
        if (looks.story != null && looks.acts && !parked) ...[
          const PopupMenuDivider(),
          if (looks.beginsAct) ...[
            item(_CardAction.renameAct, Icons.edit_outlined, 'Akt umbenennen'),
            item(_CardAction.removeAct, Icons.remove_rounded, 'Akt entfernen'),
          ] else
            item(
              _CardAction.beginAct,
              Icons.flag_outlined,
              'Akt hier beginnen',
            ),
        ],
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

/// „SZENE 3“, small above the title.
class _CardLabel extends StatelessWidget {
  const _CardLabel(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Text(
    label.toUpperCase(),
    semanticsLabel: label,
    style: StageText.small.copyWith(
      letterSpacing: .8,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

/// The label as a button: opens the sheet of the scene below its card.
class _SheetToggle extends StatelessWidget {
  const _SheetToggle({
    required this.label,
    required this.open,
    required this.onTap,
  });
  final String label;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: hasKeyboard ? 'Szenenbogen (Alt+Enter)' : 'Szenenbogen',
    excludeFromSemantics: true,
    child: Semantics(
      container: true,
      button: true,
      expanded: open,
      label: 'Szenenbogen von $label',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: StageRadius.controlAll,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: _CardLabel(label)),
              Icon(
                open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                size: 18,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// How tense the scene is and which strands go through it, with the steps
/// that are still to be told.
class _StoryLine extends StatelessWidget {
  const _StoryLine(this.story);
  final SceneStory story;

  /// More strands than these are only counted.
  static const _most = 4;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = StageText.small.copyWith(
      fontWeight: FontWeight.w400,
      color: scheme.onSurfaceVariant,
    );
    final word = story.level.isEmpty
        ? ''
        : choicesOf('level')[story.level] ?? '';
    Widget entry(Widget mark, String text, {String? said}) => Semantics(
      label: said,
      excludeSemantics: said != null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          mark,
          const SizedBox(width: 6),
          Flexible(child: Text(text, style: style)),
        ],
      ),
    );
    final more = story.strands.length - _most;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, StageSpace.m),
      child: Wrap(
        spacing: StageSpace.m,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (word.isNotEmpty)
            entry(
              LevelBars(story.level, height: 12),
              word,
              said: 'Spannung: $word',
            ),
          for (final strand in story.strands.take(_most))
            entry(
              StoryDot(strand.color, size: 8),
              strand.open == 0
                  ? strand.name
                  : // Holds together where the name takes the whole line.
                    '${strand.name} ·\u00a0${strand.open}\u00a0offen',
              said:
                  '${strand.name}, '
                  '${strand.open == 0 ? 'alles erzählt' : '${Fmt.count(strand.open, 'Schritt', 'Schritte')} offen'}',
            ),
          if (more > 0)
            Text('und ${Fmt.count(more, 'weiterer', 'weitere')}', style: style),
        ],
      ),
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
